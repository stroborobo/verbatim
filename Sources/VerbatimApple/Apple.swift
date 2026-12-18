import AVFoundation
import CoreMedia
import Foundation
import Speech
import Verbatim

/// Whether the system's speech assets for a language are installed, and how to install them.
public enum AppleModels {
    static func module(_ engine: Engine, locale: Locale, words: [String] = []) -> any SpeechModule {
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

    /// present when the speech assets for `language` are installed. Reads only. A language the engine
    /// doesn't support throws language_unsupported.
    public static func check(_ engine: Engine, language: String) async throws -> ModelState {
        let locale = try await locale(engine, language)
        // installedLocales is system-wide; AssetInventory.status says "supported" for assets
        // that are installed but not yet reserved by this process.
        let installed = engine == .appleDictation ? await DictationTranscriber.installedLocales : await SpeechTranscriber.installedLocales
        return installed.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) } ? .present : .missing
    }

    /// Installs the speech assets for `language` through AssetInventory (system-managed); nothing if installed.
    public static func download(_ engine: Engine, language: String, progress: DownloadProgressHandler? = nil) async throws {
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
        } catch is CancellationError {
            throw VerbatimError.cancelled
        } catch {
            throw VerbatimError.downloadFailed("\(engine.rawValue) assets for \(language): \(error.localizedDescription)")
        }
    }
}

/// Apple's SpeechTranscriber or DictationTranscriber, one language per call (the analyzer is set up per call).
public actor AppleRecognizer: Recognizer {
    public nonisolated let engine: Engine
    private let words: [String]
    private var warmedUp: Set<String> = []

    private init(engine: Engine, words: [String]) {
        self.engine = engine
        self.words = words
    }

    /// The system frameworks are always there; the per-language assets are checked at each transcription,
    /// and the warm-up (it needs a language) happens on the first call for each language.
    /// `words` (contextual strings) work for apple_dictation only; apple_speech refuses them.
    public static func load(_ engine: Engine, words: [String] = []) throws -> AppleRecognizer {
        guard engine == .appleSpeech || engine == .appleDictation else {
            throw VerbatimError.modelMissing(engine: engine, detail: "not an Apple engine")
        }
        if engine == .appleSpeech, !words.isEmpty {
            throw VerbatimError.wordsUnsupported("apple-speech takes no word list (its model ignores contextual strings); use apple-dictation, whisper or parakeet")
        }
        return AppleRecognizer(engine: engine, words: words)
    }

    public func recognize(samples: [Float], language: String) async throws -> [Word] {
        let locale = try await AppleModels.locale(engine, language)
        guard try await AppleModels.check(engine, language: language) == .present else {
            throw VerbatimError.modelMissing(engine: engine, detail: "speech assets for \(locale.identifier(.bcp47))", language: language)
        }
        if !warmedUp.contains(language) {
            _ = try await run(samples: [Float](repeating: 0, count: Int(Defaults.warmUpSeconds * Double(Defaults.sampleRate))), locale: locale)
            warmedUp.insert(language)
        }
        guard !samples.isEmpty else { return [] }
        return try await run(samples: samples, locale: locale)
    }

    private func run(samples: [Float], locale: Locale) async throws -> [Word] {
        let module = AppleModels.module(engine, locale: locale)
        let analyzer = SpeechAnalyzer(modules: [module])
        if !words.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = words
            try await analyzer.setContext(context)
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw VerbatimError.modelMissing(engine: engine, detail: "no audio format for \(locale.identifier(.bcp47))")
        }
        // Fed in pieces of 30 s, as a stream would be: one buffer of half an hour makes the analyzer
        // return only a fraction of the words.
        let piece = 30 * Defaults.sampleRate
        let buffers = try stride(from: 0, to: samples.count, by: piece).map {
            try Self.buffer(Array(samples[$0..<min($0 + piece, samples.count)]), as: format)
        }

        let collector: Task<[Word], Error>
        if let module = module as? SpeechTranscriber {
            collector = Task { var out: [Word] = []; for try await r in module.results { out += Self.words(in: r.text) }; return out }
        } else if let module = module as? DictationTranscriber {
            collector = Task { var out: [Word] = []; for try await r in module.results { out += Self.words(in: r.text) }; return out }
        } else {
            throw VerbatimError.modelMissing(engine: engine, detail: "unknown module")
        }
        do {
            let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
            try await analyzer.start(inputSequence: stream)
            for buffer in buffers { continuation.yield(AnalyzerInput(buffer: buffer)) }
            continuation.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            return try await collector.value
        } catch is CancellationError {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw VerbatimError.cancelled
        } catch {
            collector.cancel()
            throw error
        }
    }

    /// One word per run with a time range; a run holding several words shares its span between them.
    static func words(in text: AttributedString) -> [Word] {
        var out: [Word] = []
        for run in text.runs {
            guard let range = run.audioTimeRange else { continue }
            let parts = String(text[run.range].characters).split(whereSeparator: \.isWhitespace).map(String.init)
            guard !parts.isEmpty else { continue }
            let start = range.start.seconds, end = range.end.seconds
            let step = (end - start) / Double(parts.count)
            for (i, part) in parts.enumerated() {
                out.append(Word(text: part, start: start + step * Double(i), end: start + step * Double(i + 1), confidence: nil))
            }
        }
        return out
    }

    /// 16 kHz mono samples into the format the analyzer wants.
    static func buffer(_ samples: [Float], as format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let input = AVAudioPCMBuffer(pcmFormat: AudioReader.format, frameCapacity: AVAudioFrameCount(max(samples.count, 1)))!
        input.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        guard let converter = AVAudioConverter(from: AudioReader.format, to: format) else {
            throw VerbatimError.unreadableAudio("cannot convert samples to \(format)")
        }
        let capacity = AVAudioFrameCount(Double(samples.count) * format.sampleRate / Double(Defaults.sampleRate)) + 64
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)!
        var given = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return input
        }
        if let error { throw VerbatimError.unreadableAudio(error.localizedDescription) }
        return output
    }
}
