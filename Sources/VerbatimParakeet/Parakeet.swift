import FluidAudio
import Foundation
import Verbatim

/// FluidAudio's `ModelHub.offlineMode` is one switch for the whole process. A load needs it on (so that a
/// bundle FluidAudio finds incomplete is an error and not a download), a download needs it off. Loads run
/// side by side, downloads too; a load and a download never overlap: the later one waits.
actor ModelAccess {
    static let shared = ModelAccess()
    private var loads = 0, downloads = 0

    // TODO(perf): polling every 50 ms; fine while loads and downloads last seconds or longer and rarely meet
    func offline<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        while downloads > 0 { try await Task.sleep(for: .milliseconds(50)) }
        loads += 1
        ModelHub.offlineMode = true
        defer { loads -= 1 }
        return try await body()
    }

    func online<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        while loads > 0 { try await Task.sleep(for: .milliseconds(50)) }
        downloads += 1
        ModelHub.offlineMode = false
        defer { downloads -= 1 }
        return try await body()
    }
}

/// Where Parakeet's models lie and whether they are all there.
public enum ParakeetModels {
    /// FluidAudio mirrors its log lines to stderr; a command line tool whose errors are one line
    /// ("verbatim: ...") switches that off. The lines still go to the unified log.
    public static func silenceConsoleLog() { AppLogger.mirrorsToConsole = false }

    /// present when the TDT v3 model and the CTC 110m model (for word lists) are on disk. Reads only.
    public static func check() -> ModelState {
        let tdt = AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3), version: .v3)
        let ctc = CtcModels.modelsExist(at: CtcModels.defaultCacheDirectory())
        return tdt && ctc ? .present : .missing
    }

    /// Fetches only what `check` would report missing, into FluidAudio's shared cache; what is there stays
    /// untouched. FluidAudio only counts complete model bundles as present, so a failed or cancelled
    /// download leaves nothing `check` would accept.
    public static func download(progress: DownloadProgressHandler? = nil) async throws {
        func handler(_ name: String) -> ProgressHandler? {
            progress.map { report in { @Sendable p in report(DownloadProgress(fraction: p.fractionCompleted, message: name)) } }
        }
        do {
            try await ModelAccess.shared.online {
                if !AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3), version: .v3) {
                    _ = try await AsrModels.download(version: .v3, progressHandler: handler("parakeet-tdt-0.6b-v3"))
                }
                if !CtcModels.modelsExist(at: CtcModels.defaultCacheDirectory()) {
                    _ = try await CtcModels.download(progressHandler: handler("parakeet-ctc-110m"))
                }
            }
        } catch {
            throw VerbatimError.from(error) { .downloadFailed("parakeet: \($0)") }
        }
        guard check() == .present else { throw VerbatimError.downloadFailed("parakeet: models are still incomplete after the download: \(missingDetail())") }
    }

    static func missingDetail() -> String {
        var parts: [String] = []
        if !AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3), version: .v3) { parts.append("parakeet-tdt-0.6b-v3") }
        if !CtcModels.modelsExist(at: CtcModels.defaultCacheDirectory()) { parts.append("parakeet-ctc-110m-coreml") }
        return parts.joined(separator: ", ")
    }
}

/// Parakeet TDT v3 through FluidAudio, loaded once.
public actor ParakeetRecognizer: Recognizer {
    public nonisolated let engine = Engine.parakeet
    public nonisolated let queue = CallQueue()

    private let manager: AsrManager
    private let boost: VocabularyBoostingSession?

    private init(manager: AsrManager, boost: VocabularyBoostingSession?) {
        self.manager = manager
        self.boost = boost
    }

    /// Candidate weight for vocabulary boosting: with FluidAudio's default the rescoring inserted listed
    /// terms nobody said ("sehr schön" became "Zorblaxon"); 0 and -1 still did, -3 stopped real boosts.
    static let boostingWeight: Float = -2

    /// FluidAudio's weight for a term of a plain list.
    private static let termWeight: Float = 10

    /// Loads from the shared cache, never from the network, and warms up on silence.
    /// `words`: terms to push the recognizer towards (FluidAudio's vocabulary boosting, CTC 110m). They are
    /// handed over as they are, not through FluidAudio's list-file syntax (where `:` and a leading `#` mean
    /// something); a term the CTC tokenizer can't encode is refused.
    public static func load(words: [String] = []) async throws -> ParakeetRecognizer {
        guard ParakeetModels.check() == .present else {
            throw VerbatimError.modelMissing(engine: .parakeet, detail: ParakeetModels.missingDetail())
        }
        do {
            // Offline: FluidAudio's loaders download what they find incomplete (stricter than `check`);
            // here that is an error, load_failed, never a download.
            return try await ModelAccess.shared.offline {
                let manager = AsrManager()
                let models = try await AsrModels.load(from: AsrModels.defaultCacheDirectory(for: .v3), version: .v3)
                try await manager.loadModels(models)
                var session: VocabularyBoostingSession?
                if !words.isEmpty {
                    let directory = CtcModels.defaultCacheDirectory()
                    let ctc = try await CtcModels.load(from: directory)
                    let tokenizer = try await CtcTokenizer.load(from: directory)
                    let terms = try words.map { word -> CustomVocabularyTerm in
                        let ids = tokenizer.encode(word)
                        guard !ids.isEmpty else {
                            throw VerbatimError.wordsUnsupported("parakeet's CTC model has no tokens for \"\(word)\"; drop the term or reword it")
                        }
                        return CustomVocabularyTerm(text: word, weight: termWeight, ctcTokenIds: ids)
                    }
                    session = try await VocabularyBoostingSession(
                        vocabulary: CustomVocabularyContext(terms: terms), ctcModels: ctc, thresholds: .init(cbw: boostingWeight))
                }
                let recognizer = ParakeetRecognizer(manager: manager, boost: session)
                _ = try await recognizer.recognize(samples: Defaults.warmUpSamples, language: "de")
                return recognizer
            }
        } catch {
            throw VerbatimError.from(error) { .loadFailed(engine: .parakeet, detail: $0) }
        }
    }

    /// Parakeet v3 has no language input; FluidAudio's `Language` is a script filter. language_unsupported
    /// for a tag whose language FluidAudio doesn't know; cheap, so a caller can ask before the model loads.
    public static func validate(language tag: String) throws -> Language {
        guard let language = Language(rawValue: primaryLanguage(tag)) else {
            let valid = Language.allCases.map(\.rawValue).joined(separator: ", ")
            throw VerbatimError.languageUnsupported("\(tag) is not one of FluidAudio's languages (\(valid))")
        }
        return language
    }

    public func recognize(samples: [Float], language: String) async throws -> [Word] {
        let lang = try Self.validate(language: language)
        guard !samples.isEmpty else { return [] }
        // FluidAudio throws below its minimum length; silence is added, words after the real end are dropped by the caller.
        let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: Defaults.sampleRate)
        let padded = samples.count >= minimum ? samples : samples + [Float](repeating: 0, count: minimum - samples.count)
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(padded, decoderState: &state, language: lang)
        return await words(of: result, samples: padded)
    }

    public func recognizeWholeFile(_ url: URL, language: String) async throws -> [Word]? {
        let lang = try Self.validate(language: language)
        // Boosting needs the audio; without a word list FluidAudio's own file path (disk-backed
        // chunking for long files, the one its CLI takes) is used.
        if boost != nil { return nil }
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        do {
            let result = try await manager.transcribe(url, decoderState: &state, language: lang)
            return await words(of: result, samples: [])
        } catch ASRError.invalidAudioData {
            // too short for FluidAudio's file path: the padded samples path takes it, as it does a range of it
            return nil
        }
    }

    private func words(of result: ASRResult, samples: [Float]) async -> [Word] {
        let tokens = (result.tokenTimings ?? []).map {
            Token(text: $0.token, start: $0.startTime, end: $0.endTime, confidence: Double($0.confidence))
        }
        let words = mergeTokens(tokens)
        guard let boost, !samples.isEmpty,
              await boost.hasCTCRescoringCandidates(text: result.text, tokenTimings: result.tokenTimings ?? []),
              let out = await boost.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: samples),
              out.wasModified
        else { return words }
        return alignWords(original: words, rescored: out.text.split(separator: " ").map(String.init))
    }
}
