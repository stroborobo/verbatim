import AVFoundation
import CoreMedia
import Foundation
import Speech
import Verbatim

/// Whether the system's speech assets for a language are installed, and how to install them.
public enum AppleModels {
    static func module(_ engine: Engine, locale: Locale) -> any SpeechModule {
        switch engine {
        case .appleDictation:
            return DictationTranscriber(locale: locale, preset: .timeIndexedLongDictation)
        default:
            return SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        }
    }

    /// The locale for a language tag: the engine's own list decides, never a list of ours. A tag without
    /// a region ("de") takes the engine's locale for that language: the system's region first, then the
    /// language's own country (de-DE), then the first by name. A language the engine doesn't list is
    /// language_unsupported.
    static func locale(_ engine: Engine, _ language: String) async throws -> Locale {
        let supported = engine == .appleDictation ? await DictationTranscriber.supportedLocales : await SpeechTranscriber.supportedLocales
        let asked = Locale(identifier: language)
        if let exact = supported.first(where: { $0.identifier(.bcp47) == asked.identifier(.bcp47) }) { return exact }
        if asked.region == nil, let code = asked.language.languageCode {
            let same = supported.filter { $0.language.languageCode == code }.sorted { $0.identifier(.bcp47) < $1.identifier(.bcp47) }
            if let system = Locale.current.region, let hit = same.first(where: { $0.region == system }) { return hit }
            if let own = same.first(where: { $0.region?.identifier.lowercased() == code.identifier.lowercased() }) { return own }
            if let first = same.first { return first }
        }
        let names = supported.map { $0.identifier(.bcp47) }.sorted().joined(separator: ", ")
        throw VerbatimError.languageUnsupported("\(engine.rawValue) does not support \"\(language)\" (it supports: \(names))")
    }

    /// language_unsupported when the engine doesn't list the language; reads only.
    public static func validate(_ apple: AppleEngine, language: String) async throws { _ = try await locale(apple.engine, language) }

    /// present when the speech assets for `language` are installed. Reads only. A language the engine
    /// doesn't support throws language_unsupported.
    public static func check(_ apple: AppleEngine, language: String) async throws -> ModelState {
        let engine = apple.engine
        let locale = try await locale(engine, language)
        // installedLocales is system-wide; AssetInventory.status says "supported" for assets
        // that are installed but not yet reserved by this process.
        let installed = engine == .appleDictation ? await DictationTranscriber.installedLocales : await SpeechTranscriber.installedLocales
        return installed.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) } ? .present : .missing
    }

    /// Installs the speech assets for `language` through AssetInventory (system-managed); nothing if installed.
    public static func download(_ apple: AppleEngine, language: String, progress: DownloadProgressHandler? = nil) async throws {
        let engine = apple.engine
        let locale = try await locale(engine, language)
        do {
            guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module(engine, locale: locale)]) else { return }
            let fractions = request.progress
            let watcher = Task {
                while !Task.isCancelled {
                    progress?(DownloadProgress(fraction: fractions.fractionCompleted, message: "\(engine.rawValue) assets for \(language)"))
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
            defer { watcher.cancel() }
            try await request.downloadAndInstall()
            progress?(DownloadProgress(fraction: 1, message: "\(engine.rawValue) assets for \(language) installed"))
        } catch {
            throw VerbatimError.from(error) { .downloadFailed("\(engine.rawValue) assets for \(language): \($0)") }
        }
    }
}

/// A failed conversion of samples for the analyzer; the call reports it as recognition_failed.
struct AudioConversionError: Error, LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// Apple's SpeechTranscriber or DictationTranscriber, one language per call (the analyzer is set up per call).
public actor AppleRecognizer: RecognizerEngine {
    public nonisolated let engine: Engine
    private let apple: AppleEngine
    package nonisolated let queue = CallQueue()
    private let words: [String]
    /// What a language tag resolved to once its assets were found installed (a missing asset is looked up again).
    private var resolved: [String: (locale: Locale, format: AVAudioFormat)] = [:]
    private var warmedUp: Set<String> = []

    private init(_ apple: AppleEngine, words: [String]) {
        self.apple = apple
        self.engine = apple.engine
        self.words = words
    }

    /// The system frameworks are always there; the per-language assets are checked at each transcription,
    /// and the warm-up (it needs a language) happens on the first call for each language.
    /// `words` (contextual strings) work for apple_dictation only; apple_speech refuses them.
    public static func load(_ apple: AppleEngine, words: [String] = []) throws -> AppleRecognizer {
        if apple == .speech, !words.isEmpty {
            throw VerbatimError.wordsUnsupported("apple-speech takes no word list (its model ignores contextual strings); use apple-dictation, whisper or parakeet")
        }
        return AppleRecognizer(apple, words: words)
    }

    /// Locale and audio format for a tag, in the order of the spec: language_unsupported, then model_missing.
    private func resolve(_ language: String) async throws -> (locale: Locale, format: AVAudioFormat) {
        if let known = resolved[language] { return known }
        let locale = try await AppleModels.locale(engine, language)
        guard try await AppleModels.check(apple, language: language) == .present else {
            throw VerbatimError.modelMissing(engine: engine, detail: "speech assets for \(locale.identifier(.bcp47))", language: language)
        }
        let module = AppleModels.module(engine, locale: locale)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw VerbatimError.loadFailed(engine: engine, detail: "the system gives no audio format for \(locale.identifier(.bcp47))")
        }
        resolved[language] = (locale, format)
        return (locale, format)
    }

    public func transcribe(samples: [Float], language: String) async throws -> Transcript {
        try await runSamples(samples, language: language)
    }

    public func transcribe(file: URL, ranges: [AskedRange], language: String) async throws -> [Transcript] {
        try await runFile(file, ranges: ranges, language: language)
    }

    // Package-internal: the public surface is `transcribe`, which adds ranges, times, order and error mapping.
    package func recognize(samples: [Float], language: String) async throws -> [Word] {
        let (locale, format) = try await resolve(language)
        if warmedUp.insert(locale.identifier(.bcp47)).inserted {
            do { _ = try await run(samples: Defaults.warmUpSamples, locale: locale, format: format) } catch {
                warmedUp.remove(locale.identifier(.bcp47))
                throw error
            }
        }
        guard !samples.isEmpty else { return [] }
        return try await run(samples: samples, locale: locale, format: format)
    }

    /// One analyzer per call, so every call starts fresh.
    private func run(samples: [Float], locale: Locale, format: AVAudioFormat) async throws -> [Word] {
        let module = AppleModels.module(engine, locale: locale)
        let analyzer = SpeechAnalyzer(modules: [module])
        if !words.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = words
            try await analyzer.setContext(context)
        }
        let converter = try Self.converter(to: format)

        guard let collector = Self.collector(of: module) else {
            throw VerbatimError.loadFailed(engine: engine, detail: "the analyzer module is neither SpeechTranscriber nor DictationTranscriber")
        }
        // Whatever ends the call, the analyzer and the collector end with it.
        return try await withTaskCancellationHandler {
            do {
                let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
                try await analyzer.start(inputSequence: stream)
                // Fed in pieces of 30 s, as a stream would be: one buffer of half an hour makes the analyzer
                // return only a fraction of the words. Each piece is converted just before it is fed.
                for start in stride(from: 0, to: samples.count, by: Self.pieceSamples) {
                    try Task.checkCancellation()
                    let piece = samples[start..<min(start + Self.pieceSamples, samples.count)]
                    continuation.yield(AnalyzerInput(buffer: try Self.buffer(piece, as: format, with: converter)))
                }
                continuation.finish()
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                return try await collector.value
            } catch {
                collector.cancel()
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            collector.cancel()
        }
    }

    static let pieceSamples = 30 * Defaults.sampleRate

    /// Collects the words of a module's results as they arrive; nil for a module of another kind. The two
    /// transcribers have distinct result types, so each gets its own loop.
    private static func collector(of module: any SpeechModule) -> Task<[Word], Error>? {
        if let module = module as? SpeechTranscriber {
            return Task {
                var out: [Word] = []
                for try await r in module.results { out += words(in: r.text) }
                return out
            }
        }
        if let module = module as? DictationTranscriber {
            return Task {
                var out: [Word] = []
                for try await r in module.results { out += words(in: r.text) }
                return out
            }
        }
        return nil
    }

    /// One word per run with a time range; a run holding several words shares its span between them. Text
    /// in a run without a time is never dropped: it takes the span between its neighbours (a run of only
    /// whitespace has no words and is skipped).
    static func words(in text: AttributedString) -> [Word] {
        let runs = text.runs.map { run in
            (parts: String(text[run.range].characters).split(whereSeparator: \.isWhitespace).map(String.init),
             range: run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self].map { (from: $0.start.seconds, to: $0.end.seconds) })
        }.filter { !$0.parts.isEmpty }
        var out: [Word] = []
        for (k, run) in runs.enumerated() {
            if let range = run.range {
                out += spreadWords(run.parts, from: range.from, to: range.to, confidence: nil)
            } else {
                let from = out.last?.end ?? 0
                let next = runs[(k + 1)...].lazy.compactMap(\.range).first?.from
                out += placedBetween(run.parts, from: from, to: next, confidence: nil)
            }
        }
        return out
    }

    /// nil when the analyzer takes 16 kHz mono float as it is.
    static func converter(to format: AVAudioFormat) throws -> AVAudioConverter? {
        let from = AudioReader.format
        if format.commonFormat == from.commonFormat, format.sampleRate == from.sampleRate, format.channelCount == from.channelCount { return nil }
        guard let converter = AVAudioConverter(from: from, to: format) else {
            throw AudioConversionError(message: "cannot convert 16 kHz mono samples to \(format)")
        }
        return converter
    }

    /// 16 kHz mono samples into the format the analyzer wants.
    static func buffer(_ samples: ArraySlice<Float>, as format: AVAudioFormat, with converter: AVAudioConverter?) throws -> AVAudioPCMBuffer {
        guard let input = AVAudioPCMBuffer(pcmFormat: AudioReader.format, frameCapacity: AVAudioFrameCount(max(samples.count, 1))) else {
            throw AudioConversionError(message: "no memory for an audio buffer of \(samples.count) samples")
        }
        input.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        guard let converter else { return input }
        let capacity = AVAudioFrameCount(Double(samples.count) * format.sampleRate / Double(Defaults.sampleRate)) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw AudioConversionError(message: "no memory for an audio buffer of \(capacity) frames")
        }
        var given = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return input
        }
        if let error { throw AudioConversionError(message: engineMessage(error)) }
        if status == .error { throw AudioConversionError(message: "the audio converter failed without saying why") }
        return output
    }
}
