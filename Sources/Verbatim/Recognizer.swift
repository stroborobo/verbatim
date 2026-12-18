import Foundation

/// A recognizer loaded into memory, ready for many transcriptions. Engines implement
/// `recognize`; reading, ranges, times and cancellation are shared here.
public protocol Recognizer: Actor {
    nonisolated var engine: Engine { get }

    /// One call at a time runs on a recognizer: its engine keeps state while it decodes.
    nonisolated var queue: CallQueue { get }

    /// Words of mono 16 kHz samples, times in seconds from the first sample. Every call starts fresh.
    func recognize(samples: [Float], language: String) async throws -> [Word]

    /// An engine's own path for a whole file (Parakeet: FluidAudio's disk-backed chunking),
    /// times from the file's start. nil: the engine has none, the samples are read instead.
    func recognizeWholeFile(_ url: URL, language: String) async throws -> [Word]?
}

extension Recognizer {
    public func recognizeWholeFile(_ url: URL, language: String) async throws -> [Word]? { nil }

    /// Words of a buffer: mono, 16 kHz, 32-bit float. Times count from the buffer's first sample.
    public func transcribe(samples: [Float], language: String) async throws -> Transcript {
        let engine = self.engine
        let words = try await guarded { try await self.recognize(samples: samples, language: language) }
        let length = Double(samples.count) / Double(Defaults.sampleRate)
        return Transcript(engine: engine, language: language, origin: .bufferStart, range: nil,
                          words: Self.normalized(words, within: length))
    }

    /// One transcript per range, in the order asked, or one for the whole file when `ranges` is empty.
    /// All ranges are checked before any is recognised. Times count from the file's start.
    public func transcribe(file: URL, ranges: [AskedRange] = [], language: String) async throws -> [Transcript] {
        let duration = try await readDuration(file)
        let resolved = try resolveAll(ranges, duration: duration)
        let engine = self.engine
        return try await guarded {
            if resolved.isEmpty {
                if let words = try await self.recognizeWholeFile(file, language: language) {
                    return [Transcript(engine: engine, language: language, origin: .fileStart, range: nil,
                                       words: Self.normalized(words, within: duration))]
                }
                let samples = try await readSamples(file, range: nil)
                let words = try await self.recognize(samples: samples, language: language)
                return [Transcript(engine: engine, language: language, origin: .fileStart, range: nil,
                                   words: Self.normalized(words, within: Double(samples.count) / Double(Defaults.sampleRate)))]
            }
            var transcripts: [Transcript] = []
            for range in resolved {
                try Task.checkCancellation()
                let samples = try await readSamples(file, range: range)
                let words = try await self.recognize(samples: samples, language: language)
                let shifted = Self.normalized(words, within: Double(samples.count) / Double(Defaults.sampleRate))
                    .map { Word(text: $0.text, start: $0.start + range.from, end: $0.end + range.from, confidence: $0.confidence) }
                transcripts.append(Transcript(engine: engine, language: language, origin: .fileStart,
                                              range: range, words: shifted))
            }
            return transcripts
        }
    }

    /// Runs `body` as the recognizer's only running call. Cancellation (of the task or of the engine) is
    /// `cancelled`, whichever layer noticed it; an error of the engine itself is `recognition_failed`.
    func guarded<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        let engine = self.engine
        do {
            return try await queue.run {
                try Task.checkCancellation()
                return try await body()
            }
        } catch {
            throw VerbatimError.from(error) { .recognitionFailed(engine: engine, detail: $0) }
        }
    }

    /// Ascending, from 0, never past `length` (a word starting after the audio ended is dropped), end >= start.
    static func normalized(_ words: [Word], within length: Double) -> [Word] {
        words.filter { $0.start < length }
            .sorted { $0.start < $1.start }
            .map { word in
                var w = word
                w.start = max(w.start, 0)
                w.end = max(min(w.end, length), w.start)
                return w
            }
    }
}

// Off the recognizer's actor: decoding a long file takes seconds and shouldn't block it.
func readSamples(_ url: URL, range: TimeRange?) async throws -> [Float] { try AudioReader.read(url, range: range) }
func readDuration(_ url: URL) async throws -> Double { try AudioReader.duration(of: url) }
