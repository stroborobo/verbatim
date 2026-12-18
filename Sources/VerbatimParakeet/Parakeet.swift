import FluidAudio
import Foundation
import Verbatim

/// FluidAudio's `ModelHub.offlineMode` is one switch for the whole process. A load needs it on (so that a
/// bundle FluidAudio finds incomplete is an error and not a download), a download needs it off. Loads run
/// side by side, downloads too; a load and a download never overlap: the later one waits.
actor ModelAccess {
    static let shared = ModelAccess()
    private var loads = 0, downloads = 0
    /// What `offlineMode` was before the first of the running calls, put back when the last one ends: the
    /// flag is process-wide and belongs to the caller's own FluidAudio use as well.
    private var before: Bool?

    private func enter(offline: Bool) {
        if before == nil { before = ModelHub.offlineMode }
        ModelHub.offlineMode = offline
    }

    private func leave() {
        guard loads + downloads == 0, let before else { return }
        ModelHub.offlineMode = before
        self.before = nil
    }

    // TODO(perf): polling every 50 ms; fine while loads and downloads last seconds or longer and rarely meet
    func offline<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        while downloads > 0 { try await Task.sleep(for: .milliseconds(50)) }
        loads += 1
        enter(offline: true)
        defer { loads -= 1; leave() }
        return try await body()
    }

    func online<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        while loads > 0 { try await Task.sleep(for: .milliseconds(50)) }
        downloads += 1
        enter(offline: false)
        defer { downloads -= 1; leave() }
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
        @Sendable func handler(_ name: String) -> ProgressHandler? {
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
public actor ParakeetRecognizer: RecognizerEngine {
    public nonisolated let engine = Engine.parakeet
    package nonisolated let queue = CallQueue()

    private let manager: AsrManager
    private let boost: VocabularyBoostingSession?
    /// Boosting rescores a stretch of about this many seconds at a time (see `segments`).
    let segmentSeconds: Double

    private init(manager: AsrManager, boost: VocabularyBoostingSession?, segmentSeconds: Double) {
        self.manager = manager
        self.boost = boost
        self.segmentSeconds = segmentSeconds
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
        try await load(words: words, segmentSeconds: 60)
    }

    static func load(words: [String], segmentSeconds: Double) async throws -> ParakeetRecognizer {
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
                    let shortest = CustomVocabularyContext(terms: []).minTermLength
                    let terms = try words.map { word -> CustomVocabularyTerm in
                        // FluidAudio skips shorter terms without a word; a term lost silently is refused
                        guard word.count >= shortest else {
                            throw VerbatimError.wordsUnsupported("parakeet takes no term shorter than \(shortest) characters (\"\(word)\"); drop it or use whisper or apple-dictation")
                        }
                        let ids = tokenizer.encode(word)
                        guard !ids.isEmpty else {
                            throw VerbatimError.wordsUnsupported("parakeet's CTC model has no tokens for \"\(word)\"; drop the term or reword it")
                        }
                        return CustomVocabularyTerm(text: word, weight: termWeight, ctcTokenIds: ids)
                    }
                    session = try await VocabularyBoostingSession(
                        vocabulary: CustomVocabularyContext(terms: terms), ctcModels: ctc, thresholds: .init(cbw: boostingWeight))
                }
                let recognizer = ParakeetRecognizer(manager: manager, boost: session, segmentSeconds: segmentSeconds)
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

    public func transcribe(samples: [Float], language: String) async throws -> Transcript {
        try await runSamples(samples, language: language)
    }

    public func transcribe(file: URL, ranges: [AskedRange], language: String) async throws -> [Transcript] {
        try await runFile(file, ranges: ranges, language: language)
    }

    // Package-internal: the public surface is `transcribe`, which adds ranges, times, order and error mapping.
    package func recognize(samples: [Float], language: String) async throws -> [Word] {
        let lang = try Self.validate(language: language)
        guard !samples.isEmpty else { return [] }
        // FluidAudio throws below its minimum length; silence is added, words after the real end are dropped by the caller.
        let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: Defaults.sampleRate)
        let padded = samples.count >= minimum ? samples : samples + [Float](repeating: 0, count: minimum - samples.count)
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(padded, decoderState: &state, language: lang)
        return try await words(of: result) { range in
            let from = min(Int(range.from * Double(Defaults.sampleRate)), padded.count)
            return Array(padded[from..<min(Int(range.to * Double(Defaults.sampleRate)) + 1, padded.count)])
        }
    }

    package func recognizeWholeFile(_ url: URL, language: String) async throws -> [Word]? {
        let lang = try Self.validate(language: language)
        // FluidAudio's own file path (disk-backed chunking for long files, the one its CLI takes); boosting
        // then reads the audio back one segment at a time.
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        do {
            let result = try await manager.transcribe(url, decoderState: &state, language: lang)
            return try await words(of: result) { try AudioReader.read(url, range: $0) }
        } catch ASRError.invalidAudioData {
            // too short for FluidAudio's file path: the padded samples path takes it, as it does a range of it
            return nil
        }
    }

    /// The words of a decode. With a word list, the text is rescored segment by segment against the CTC
    /// spotter, which needs the segment's audio (`audio` gives it, times in seconds from the decoded audio's start):
    /// the spotter's memory then grows with a segment, not with the file.
    private func words(of result: ASRResult, audio: @Sendable (TimeRange) throws -> [Float]) async throws -> [Word] {
        let timings = result.tokenTimings ?? []
        let tokens = timings.map { Token(text: $0.token, start: $0.startTime, end: $0.endTime, confidence: Double($0.confidence)) }
        guard let boost, !timings.isEmpty else { return mergeTokens(tokens) }
        var out: [Word] = []
        for range in segments(of: tokens, seconds: segmentSeconds) {
            let part = Array(timings[range])
            let words = mergeTokens(Array(tokens[range]))
            // the segment's audio with a little room, and its tokens on the segment's own clock
            guard let first = part.first, let last = part.last else { continue }
            let from = max(first.startTime - 0.5, 0)
            let to = last.endTime + 0.5
            let samples = try audio(TimeRange(from: from, to: to))
            guard !samples.isEmpty else { out += words; continue }
            let local = part.map { TokenTiming(token: $0.token, tokenId: $0.tokenId, startTime: $0.startTime - from, endTime: $0.endTime - from, confidence: $0.confidence) }
            let text = words.map(\.text).joined(separator: " ")
            guard boost.hasCTCRescoringCandidates(text: text, tokenTimings: local),
                  let rescored = await boost.rescore(text: text, tokenTimings: local, audioSamples: samples),
                  rescored.wasModified
            else { out += words; continue }
            out += alignWords(original: words, rescored: rescored.text.split(whereSeparator: \.isWhitespace).map(String.init))
        }
        return out
    }
}

/// Cuts a decode into stretches of about `seconds`, at the first gap between words (0.25 s or more) after
/// that much, and in any case at a word start after 1.5 times as much. Every token lies in exactly one
/// stretch and a word is never split; the ranges are indices into `tokens`.
func segments(of tokens: [Token], seconds: Double, gap: Double = 0.25) -> [Range<Int>] {
    guard !tokens.isEmpty else { return [] }
    var out: [Range<Int>] = []
    var first = 0
    for i in 1..<tokens.count where tokens[i].text.first?.isWhitespace == true { // a word starts here
        let length = tokens[i].start - tokens[first].start
        let silence = tokens[i].start - tokens[i - 1].end
        if (length >= seconds && silence >= gap) || length >= seconds * 1.5 {
            out.append(first..<i)
            first = i
        }
    }
    out.append(first..<tokens.count)
    return out
}
