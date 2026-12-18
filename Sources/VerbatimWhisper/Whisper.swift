import Foundation
import Verbatim
import WhisperKit

/// Everything that ties this package to WhisperKit 1.1.1's internals, in one place (read from its source;
/// a WhisperKit update may move any of it): the model, where it caches files, and the tokenizer it loads for it.
enum WhisperKitLayout {
    /// A folder of the Hugging Face repo argmaxinc/whisperkit-coreml.
    static let variant = "openai_whisper-large-v3-v20240930_turbo_632MB"
    /// The tokenizer WhisperKit detects for that model: the files of openai/whisper-large-v3.
    static let tokenizerVariant = ModelVariant.largev3
    static let tokenizerRepo = "openai/whisper-large-v3"

    /// WhisperKit's default download base is `~/Documents/huggingface`.
    static var base: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("huggingface", isDirectory: true)
    }
    static var modelFolder: URL { base.appendingPathComponent("models/argmaxinc/whisperkit-coreml").appendingPathComponent(variant) }
    static var tokenizerFolder: URL { base.appendingPathComponent("models").appendingPathComponent(tokenizerRepo) }
}

/// Where Whisper's models lie and whether they are all there.
public enum WhisperModels {
    static var base: URL { WhisperKitLayout.base }
    static var modelFolder: URL { WhisperKitLayout.modelFolder }
    static var tokenizerFolder: URL { WhisperKitLayout.tokenizerFolder }

    static func missing() -> [String] {
        let fm = FileManager.default
        var missing: [String] = []
        // a bundle counts only with its weights: an interrupted download leaves bundles without them
        for name in ["AudioEncoder.mlmodelc", "MelSpectrogram.mlmodelc", "TextDecoder.mlmodelc"]
        where !fm.fileExists(atPath: modelFolder.appendingPathComponent(name).appendingPathComponent("coremldata.bin").path)
            || !fm.fileExists(atPath: modelFolder.appendingPathComponent(name).appendingPathComponent("weights").path) {
            missing.append(name)
        }
        for name in ["config.json", "generation_config.json"] where !fm.fileExists(atPath: modelFolder.appendingPathComponent(name).path) {
            missing.append(name)
        }
        for name in ["tokenizer.json", "config.json"] where !fm.fileExists(atPath: tokenizerFolder.appendingPathComponent(name).path) {
            missing.append("tokenizer/\(name)")
        }
        return missing
    }

    /// present when the large-v3-turbo model and its tokenizer are on disk. Reads only.
    public static func check() -> Verbatim.ModelState { missing().isEmpty ? .present : .missing }
}

extension WhisperModels {
    /// Fetches only what `check` reports missing into WhisperKit's shared cache; what is there stays untouched.
    public static func download(progress: DownloadProgressHandler? = nil) async throws {
        guard check() == .missing else { return }
        do {
            if !missing().allSatisfy({ $0.hasPrefix("tokenizer/") }) {
                _ = try await WhisperKit.download(variant: WhisperKitLayout.variant, downloadBase: base) { p in
                    progress?(DownloadProgress(fraction: p.fractionCompleted, message: "whisper model"))
                }
            }
            if !missing().isEmpty {
                // the call WhisperKit makes when it loads the model: fetches the tokenizer files, nothing else
                _ = try await ModelUtilities.loadTokenizer(for: WhisperKitLayout.tokenizerVariant, tokenizerFolder: base)
            }
        } catch {
            throw VerbatimError.from(error) { .downloadFailed("whisper: \($0)") }
        }
        guard check() == .present else { throw VerbatimError.downloadFailed("whisper: still incomplete after the download: \(missing().joined(separator: ", "))") }
    }
}

/// Whisper large-v3-turbo through WhisperKit, loaded once.
public actor WhisperRecognizer: RecognizerEngine {
    public nonisolated let engine = Engine.whisper
    package nonisolated let queue = CallQueue()

    /// WhisperKit keeps at most this many prompt tokens (half the context, minus one).
    public static let maxPromptTokens = Constants.maxTokenContext / 2 - 1

    private let pipe: WhisperKit
    /// The word list as prompt tokens, nil without one.
    private let prompt: [Int]?

    private init(pipe: WhisperKit, prompt: [Int]?) {
        self.pipe = pipe
        self.prompt = prompt
    }

    /// Loads from the shared cache, never from the network, and warms up on silence.
    /// `words` become the prompt (text that came before), joined by ", "; a list that doesn't fit is refused.
    public static func load(words: [String] = []) async throws -> WhisperRecognizer {
        guard WhisperModels.check() == .present else {
            throw VerbatimError.modelMissing(engine: .whisper, detail: WhisperModels.missing().joined(separator: ", "))
        }
        do {
            // The limit is checked before the model loads (minutes on a first load): the tokenizer comes from
            // the local cache (`check` made sure its files are there, so there is no network call).
            let prompt = words.isEmpty ? nil : try await tokens(for: words)
            let pipe = try await WhisperKit(WhisperKitConfig(
                downloadBase: WhisperModels.base, modelFolder: WhisperModels.modelFolder.path,
                tokenizerFolder: WhisperModels.base, verbose: false, download: false))
            let recognizer = WhisperRecognizer(pipe: pipe, prompt: prompt)
            _ = try await recognizer.decode(samples: Defaults.warmUpSamples, language: "de", usingPrompt: false)
            return recognizer
        } catch {
            throw VerbatimError.from(error) { .loadFailed(engine: .whisper, detail: $0) }
        }
    }

    /// The language part of the tag, or language_unsupported; cheap, so a caller can ask before the model loads.
    public static func validate(language: String) throws -> String {
        let primary = primaryLanguage(language)
        guard Constants.languageCodes.contains(primary) else {
            throw VerbatimError.languageUnsupported("Whisper has no language \"\(language)\" (it knows: \(Constants.languageCodes.sorted().joined(separator: ", ")))")
        }
        return primary
    }

    /// The words as prompt tokens; a list that doesn't fit is `words_unsupported`, never cut.
    static func tokens(for words: [String]) async throws -> [Int] {
        let tokenizer = try await ModelUtilities.loadTokenizer(for: WhisperKitLayout.tokenizerVariant, tokenizerFolder: WhisperModels.base)
        let begin = tokenizer.specialTokens.specialTokenBegin
        let tokens = tokenizer.encode(text: " " + words.joined(separator: ", ")).filter { $0 < begin }
        guard tokens.count <= maxPromptTokens else {
            throw VerbatimError.wordsUnsupported("the word list needs \(tokens.count) prompt tokens, Whisper takes at most \(maxPromptTokens); shorten the list")
        }
        return tokens
    }

    private func decode(samples: [Float], language: String, usingPrompt: Bool = true) async throws -> [Word] {
        let primary = try Self.validate(language: language)
        guard !samples.isEmpty else { return [] }
        let timed = try await pipe.transcribe(
            audioArray: samples,
            decodeOptions: DecodingOptions(language: primary, detectLanguage: false, skipSpecialTokens: true, wordTimestamps: true))
        let words = timed.flatMap(\.allWords).compactMap { w -> Word? in
            let text = w.word.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : Word(text: text, start: Double(w.start), end: Double(w.end), confidence: Double(w.probability))
        }
        guard usingPrompt, let prompt else { return words }
        // WhisperKit 1.1.1 computes wrong word times when a prompt is set (the alignment rows don't skip the
        // prompt tokens: every word lands at the end of the window). So the prompt decides the text and the
        // times come from a decode without it; equal words keep their times, a changed run takes its span.
        let prompted = try await pipe.transcribe(
            audioArray: samples,
            decodeOptions: DecodingOptions(language: primary, detectLanguage: false, skipSpecialTokens: true, wordTimestamps: false, promptTokens: prompt))
        let text = prompted.map(\.text).joined(separator: " ").split(whereSeparator: \.isWhitespace).map(String.init)
        return alignWords(original: words, rescored: text)
    }

    public func transcribe(samples: [Float], language: String) async throws -> Transcript {
        try await runSamples(samples, language: language)
    }

    public func transcribe(file: URL, ranges: [AskedRange], language: String) async throws -> [Transcript] {
        try await runFile(file, ranges: ranges, language: language)
    }

    // Package-internal: the public surface is `transcribe`, which adds ranges, times, order and error mapping.
    package func recognize(samples: [Float], language: String) async throws -> [Word] {
        try await decode(samples: samples, language: language)
    }
}
