import FluidAudio
import Foundation
import Verbatim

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
        let handler: ProgressHandler? = progress.map { report in
            { @Sendable p in report(DownloadProgress(fraction: p.fractionCompleted, message: "parakeet models")) }
        }
        do {
            if !AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3), version: .v3) {
                _ = try await AsrModels.download(version: .v3, progressHandler: handler)
            }
            if !CtcModels.modelsExist(at: CtcModels.defaultCacheDirectory()) {
                _ = try await CtcModels.download(progressHandler: handler)
            }
        } catch is CancellationError {
            throw VerbatimError.cancelled
        } catch {
            if Task.isCancelled { throw VerbatimError.cancelled }
            throw VerbatimError.downloadFailed("parakeet: \(error.localizedDescription)")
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

    private let manager: AsrManager
    private let boost: VocabularyBoostingSession?

    private init(manager: AsrManager, boost: VocabularyBoostingSession?) {
        self.manager = manager
        self.boost = boost
    }

    /// Loads from the shared cache, never from the network, and warms up on silence.
    /// `words`: terms to push the recognizer towards (FluidAudio's vocabulary boosting, CTC 110m, candidate weight cbw -2: with FluidAudio's defaults it inserted terms nobody said).
    public static func load(words: [String] = []) async throws -> ParakeetRecognizer {
        guard ParakeetModels.check() == .present else {
            throw VerbatimError.modelMissing(engine: .parakeet, detail: ParakeetModels.missingDetail())
        }
        let manager = AsrManager()
        // `CustomVocabularyContext.loadWithCtcTokens` goes through `CtcModels.downloadAndLoad`, which downloads
        // whatever FluidAudio finds incomplete (stricter than `check`). Load never downloads: offline mode
        // turns such a download into an error, reported as load_failed.
        let wasOffline = ModelHub.offlineMode
        ModelHub.offlineMode = true
        defer { ModelHub.offlineMode = wasOffline }
        do {
            let models = try await AsrModels.load(from: AsrModels.defaultCacheDirectory(for: .v3), version: .v3)
            try await manager.loadModels(models)
            var session: VocabularyBoostingSession?
            if !words.isEmpty {
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("verbatim-words-\(UUID().uuidString).txt")
                try words.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
                defer { try? FileManager.default.removeItem(at: file) }
                let (vocabulary, ctc) = try await CustomVocabularyContext.loadWithCtcTokens(from: file.path)
                session = try await VocabularyBoostingSession(vocabulary: vocabulary, ctcModels: ctc, thresholds: .init(cbw: -2))
            }
            let recognizer = ParakeetRecognizer(manager: manager, boost: session)
            _ = try await recognizer.recognize(samples: [Float](repeating: 0, count: Int(Defaults.warmUpSeconds * Double(Defaults.sampleRate))), language: "de")
            return recognizer
        } catch let error as VerbatimError {
            throw error
        } catch is CancellationError {
            throw VerbatimError.cancelled
        } catch {
            throw VerbatimError.loadFailed(engine: .parakeet, detail: error.localizedDescription)
        }
    }

    /// Parakeet v3 has no language input; FluidAudio's `Language` is a script filter.
    private func fluidLanguage(_ tag: String) throws -> Language {
        let primary = tag.split(separator: "-").first.map { String($0).lowercased() } ?? tag
        guard let language = Language(rawValue: primary) else {
            let valid = Language.allCases.map(\.rawValue).joined(separator: ", ")
            throw VerbatimError.languageUnsupported("\(tag) is not one of FluidAudio's languages (\(valid))")
        }
        return language
    }

    public func recognize(samples: [Float], language: String) async throws -> [Word] {
        let lang = try fluidLanguage(language)
        guard !samples.isEmpty else { return [] }
        // FluidAudio throws below its minimum length; silence is added, words after the real end are dropped by the caller.
        let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: Defaults.sampleRate)
        let padded = samples.count >= minimum ? samples : samples + [Float](repeating: 0, count: minimum - samples.count)
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(padded, decoderState: &state, language: lang)
        return await words(of: result, samples: padded)
    }

    public func recognizeWholeFile(_ url: URL, language: String) async throws -> [Word]? {
        let lang = try fluidLanguage(language)
        // Boosting needs the audio; without a word list FluidAudio's own file path (disk-backed
        // chunking for long files, the one its CLI takes) is used.
        if boost != nil { return nil }
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        do {
            let result = try await manager.transcribe(url, decoderState: &state, language: lang)
            return await words(of: result, samples: [])
        } catch ASRError.invalidAudioData {
            return []
        }
    }

    private func words(of result: ASRResult, samples: [Float]) async -> [Word] {
        let tokens = (result.tokenTimings ?? []).map {
            Token(text: $0.token, start: $0.startTime, end: $0.endTime, confidence: Double($0.confidence))
        }
        let words = mergeTokens(tokens)
        guard let boost, !samples.isEmpty,
              let out = await boost.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: samples),
              out.wasModified
        else { return words }
        return alignWords(original: words, rescored: out.text.split(separator: " ").map(String.init))
    }
}
