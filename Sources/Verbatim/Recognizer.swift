import Foundation

/// A recognizer loaded into memory, ready for many transcriptions. Engines implement
/// `recognize`; reading, ranges, times and cancellation are shared here.
public protocol Recognizer: Actor {
    nonisolated var engine: Engine { get }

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
        let words = try await guarded { try await self.recognize(samples: samples, language: language) }
        let length = Double(samples.count) / Double(Defaults.sampleRate)
        return Transcript(engine: engine, language: language, origin: .bufferStart, range: nil,
                          words: Self.normalized(words, within: length))
    }

    /// One transcript per range, in the order asked, or one for the whole file when `ranges` is empty.
    /// All ranges are checked before any is recognised. Times count from the file's start.
    public func transcribe(file: URL, ranges: [AskedRange] = [], language: String) async throws -> [Transcript] {
        let duration = try AudioReader.duration(of: file)
        let resolved = try resolveAll(ranges, duration: duration)
        return try await guarded {
            if resolved.isEmpty {
                if let words = try await self.recognizeWholeFile(file, language: language) {
                    return [Transcript(engine: self.engine, language: language, origin: .fileStart, range: nil,
                                       words: Self.normalized(words, within: nil))]
                }
                let samples = try AudioReader.read(file)
                let words = try await self.recognize(samples: samples, language: language)
                return [Transcript(engine: self.engine, language: language, origin: .fileStart, range: nil,
                                   words: Self.normalized(words, within: Double(samples.count) / Double(Defaults.sampleRate)))]
            }
            var transcripts: [Transcript] = []
            for range in resolved {
                try Task.checkCancellation()
                let samples = try AudioReader.read(file, range: range)
                let words = try await self.recognize(samples: samples, language: language)
                let shifted = Self.normalized(words, within: Double(samples.count) / Double(Defaults.sampleRate))
                    .map { Word(text: $0.text, start: $0.start + range.from, end: $0.end + range.from, confidence: $0.confidence) }
                transcripts.append(Transcript(engine: self.engine, language: language, origin: .fileStart,
                                              range: range, words: shifted))
            }
            return transcripts
        }
    }

    /// Cancellation of the task is `Failed(cancelled)`, whichever layer noticed it.
    func guarded<T>(_ body: () async throws -> T) async throws -> T {
        do {
            try Task.checkCancellation()
            return try await body()
        } catch is CancellationError {
            throw VerbatimError.cancelled
        } catch let error as VerbatimError {
            throw error
        } catch {
            if Task.isCancelled { throw VerbatimError.cancelled }
            // An engine's own error (FluidAudio, WhisperKit, CoreML) is no Verbatim failure yet: wrap it, keep its message.
            throw VerbatimError.recognitionFailed(engine: engine, detail: error.localizedDescription)
        }
    }

    /// Ascending, never past `length` (a word starting after the audio ended is dropped), end >= start.
    static func normalized(_ words: [Word], within length: Double?) -> [Word] {
        var out = words.filter { length == nil || $0.start < length! }
        out.sort { $0.start < $1.start }
        return out.map { word in
            var w = word
            if let length { w.end = min(w.end, length) }
            w.end = max(w.end, w.start)
            return w
        }
    }
}
