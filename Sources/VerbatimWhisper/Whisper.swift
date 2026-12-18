import Foundation
import Verbatim
import WhisperKit

/// Where Whisper's models lie and whether they are all there.
public enum WhisperModels {
    static let variant = "openai_whisper-large-v3-v20240930_turbo_632MB"

    /// WhisperKit's default download base is `~/Documents/huggingface`.
    static var base: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("huggingface", isDirectory: true)
    }

    static var modelFolder: URL {
        base.appendingPathComponent("models/argmaxinc/whisperkit-coreml").appendingPathComponent(variant)
    }

    /// The tokenizer WhisperKit loads for this model (the openai/whisper-large-v3 files), so a load never needs the network.
    static var tokenizerFolder: URL { base.appendingPathComponent("models/openai/whisper-large-v3") }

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
                _ = try await WhisperKit.download(variant: variant, downloadBase: base) { p in
                    progress?(DownloadProgress(fraction: p.fractionCompleted, message: "whisper model"))
                }
            }
            if !missing().isEmpty {
                // WhisperKit fetches the tokenizer while loading a model that lies on disk
                _ = try await WhisperKit(WhisperKitConfig(downloadBase: base, modelFolder: modelFolder.path, tokenizerFolder: base, verbose: false, download: false))
            }
        } catch is CancellationError {
            throw VerbatimError.cancelled
        } catch {
            if Task.isCancelled { throw VerbatimError.cancelled }
            throw VerbatimError.downloadFailed("whisper: \(error.localizedDescription)")
        }
        guard check() == .present else { throw VerbatimError.downloadFailed("whisper: still incomplete after the download: \(missing().joined(separator: ", "))") }
    }
}

/// Whisper large-v3-turbo through WhisperKit, loaded once.
public actor WhisperRecognizer: Recognizer {
    public nonisolated let engine = Engine.whisper

    /// WhisperKit keeps at most this many prompt tokens (half the context, minus one).
    static let maxPromptTokens = Constants.maxTokenContext / 2 - 1

    private let pipe: WhisperKit
    private var promptTokens: [Int]?

    private init(pipe: WhisperKit) { self.pipe = pipe }

    /// Loads from the shared cache, never from the network, and warms up on silence.
    /// `words` become the prompt (text that came before), joined by ", "; a list that doesn't fit is refused.
    public static func load(words: [String] = []) async throws -> WhisperRecognizer {
        guard WhisperModels.check() == .present else {
            throw VerbatimError.modelMissing(engine: .whisper, detail: WhisperModels.missing().joined(separator: ", "))
        }
        do {
            // The limit is checked before the model loads (minutes on a first load): the tokenizer comes from
            // the local cache (`check` made sure its files are there, so there is no network call).
            let prompt = words.isEmpty ? nil : try await promptTokens(for: words)
            let pipe = try await WhisperKit(WhisperKitConfig(
                downloadBase: WhisperModels.base, modelFolder: WhisperModels.modelFolder.path,
                tokenizerFolder: WhisperModels.base, verbose: false, download: false))
            let recognizer = WhisperRecognizer(pipe: pipe)
            _ = try await recognizer.decode(samples: [Float](repeating: 0, count: Int(Defaults.warmUpSeconds * Double(Defaults.sampleRate))), language: "de")
            await recognizer.setPrompt(prompt)
            return recognizer
        } catch let error as VerbatimError {
            throw error
        } catch is CancellationError {
            throw VerbatimError.cancelled
        } catch {
            throw VerbatimError.loadFailed(engine: .whisper, detail: error.localizedDescription)
        }
    }

    /// The words as prompt tokens; a list that doesn't fit is `words_unsupported`, never cut.
    static func promptTokens(for words: [String]) async throws -> [Int] {
        let tokenizer = try await ModelUtilities.loadTokenizer(for: .largev3, tokenizerFolder: WhisperModels.base)
        let begin = tokenizer.specialTokens.specialTokenBegin
        let tokens = tokenizer.encode(text: " " + words.joined(separator: ", ")).filter { $0 < begin }
        guard tokens.count <= maxPromptTokens else {
            throw VerbatimError.wordsUnsupported("the word list needs \(tokens.count) prompt tokens, Whisper takes at most \(maxPromptTokens); shorten the list")
        }
        return tokens
    }

    private func setPrompt(_ tokens: [Int]?) { promptTokens = tokens }

    private func decode(samples: [Float], language: String) async throws -> [Word] {
        let primary = language.split(separator: "-").first.map { String($0).lowercased() } ?? language
        guard Constants.languageCodes.contains(primary) else {
            throw VerbatimError.languageUnsupported("Whisper has no language \"\(language)\" (it knows: \(Constants.languageCodes.sorted().joined(separator: ", ")))")
        }
        guard !samples.isEmpty else { return [] }
        let timed = try await pipe.transcribe(
            audioArray: samples,
            decodeOptions: DecodingOptions(language: primary, detectLanguage: false, skipSpecialTokens: true, wordTimestamps: true))
        let words = timed.flatMap(\.allWords).compactMap { w -> Word? in
            let text = w.word.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : Word(text: text, start: Double(w.start), end: Double(w.end), confidence: Double(w.probability))
        }
        guard let promptTokens else { return words }
        // WhisperKit 1.1.1 computes wrong word times when a prompt is set (the alignment rows don't skip the
        // prompt tokens: every word lands at the end of the window). So the prompt decides the text and the
        // times come from a decode without it; equal words keep their times, a changed run takes its span.
        let prompted = try await pipe.transcribe(
            audioArray: samples,
            decodeOptions: DecodingOptions(language: primary, detectLanguage: false, skipSpecialTokens: true, wordTimestamps: false, promptTokens: promptTokens))
        let text = prompted.map(\.text).joined(separator: " ").split(whereSeparator: \.isWhitespace).map(String.init)
        return alignWords(original: words, rescored: text)
    }

    public func recognize(samples: [Float], language: String) async throws -> [Word] {
        try await decode(samples: samples, language: language)
    }
}
