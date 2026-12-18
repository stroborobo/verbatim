import FluidAudio
import Foundation
import Testing
@testable import Verbatim
@testable import VerbatimParakeet
@testable import VerbatimWhisper

private actor Log {
    var items: [String] = []
    func add(_ s: String) { items.append(s) }
}

@Suite struct CallQueueTests {
    @Test func oneAtATimeInTheOrderTheyCame() async throws {
        let queue = CallQueue(), log = Log()
        let tasks = (0..<5).map { n in
            Task {
                try await queue.run {
                    await log.add("start \(n)")
                    try await Task.sleep(for: .milliseconds(30))
                    await log.add("end \(n)")
                }
            }
            // the tasks are started one after the other
        }
        for t in tasks { try await t.value }
        let items = await log.items
        #expect(items.count == 10)
        for pair in stride(from: 0, to: 10, by: 2) { #expect(items[pair].dropFirst(6) == items[pair + 1].dropFirst(4), "\(items)") }
    }

    @Test func aWaitingCallThatIsCancelledLeavesTheLine() async throws {
        let queue = CallQueue()
        let first = Task { try await queue.run { try await Task.sleep(for: .milliseconds(300)) } }
        try await Task.sleep(for: .milliseconds(50))
        let second = Task { try await queue.run { Issue.record("a cancelled call ran") } }
        try await Task.sleep(for: .milliseconds(50))
        second.cancel()
        await #expect(throws: CancellationError.self) { try await second.value }
        try await first.value
        try await queue.run {} // the line is free again
    }
}

@Suite struct CoreFixTests {
    @Test func wordsAreClampedIntoTheFile() {
        let words = [Word(text: "a", start: -0.2, end: 0.4), Word(text: "b", start: 9.9, end: 12), Word(text: "c", start: 10.5, end: 11)]
        let out = AnyRecognizer.normalizedForTest(words, within: 10)
        #expect(out.map(\.text) == ["a", "b"])
        #expect(out[0].start == 0 && out[0].end == 0.4)
        #expect(out[1].end == 10)
    }

    @Test func engineMessageKeepsDomainAndCode() {
        let error = NSError(domain: "com.apple.coreml", code: 7, userInfo: [NSLocalizedDescriptionKey: "no luck"])
        #expect(engineMessage(error) == "no luck [com.apple.coreml 7]")
    }

    @Test func alignmentWithRepeatedWordsAndALongInput() {
        let repeated = ["ja", "ja", "ja", "nein", "ja"].enumerated().map { Word(text: $1, start: Double($0), end: Double($0) + 1) }
        let out = alignWords(original: repeated, rescored: ["ja", "ja", "Neon", "ja"])
        #expect(out.map(\.text) == ["ja", "ja", "Neon", "ja"].prefix(out.count).map { $0 })
        #expect(out.first!.start == 0 && out.last!.end == 5)
        // two hours of speech is about 20 000 words: the old table needed 3 GB for it
        let big = (0..<20_000).map { Word(text: "w\($0 % 97)", start: Double($0) * 0.3, end: Double($0) * 0.3 + 0.25) }
        var changed = big.map(\.text)
        for k in stride(from: 50, to: 20_000, by: 500) { changed[k] = "X\(k)" }
        let clock = ContinuousClock()
        let start = clock.now
        let aligned = alignWords(original: big, rescored: changed)
        #expect(aligned.map(\.text) == changed)
        #expect(clock.now - start < .seconds(5))
        #expect(alignWords(original: big, rescored: big.map(\.text)) == big)
    }
}

/// `normalized` is internal to the protocol extension; this reaches it.
enum AnyRecognizer {
    static func normalizedForTest(_ words: [Word], within length: Double) -> [Word] { Probe.normalized(words, within: length) }
    actor Probe: Recognizer {
        nonisolated let engine = Engine.parakeet
        nonisolated let queue = CallQueue()
        func recognize(samples: [Float], language: String) async throws -> [Word] { [] }
    }
}

@Suite(.serialized) struct ParakeetFixTests {
    @Test func listedTermsWithListSyntaxAreTakenAsTheyAre() async throws {
        // `Note: x` and `C#` would be an alias line and a comment in FluidAudio's list-file syntax
        let samples = try TestAudio.samples(sentence, name: "sentence")
        let r = try await ParakeetRecognizer.load(words: ["C#", "Note: x", "# not a comment", "Zorblaxon"])
        let t = try await r.transcribe(samples: samples, language: "de")
        #expect(t.words.map(\.text).joined(separator: " ").lowercased().contains("hamburg"))
    }

    @Test func aShortWholeFileGivesTheWordsItsRangeGives() async throws {
        let url = try TestAudio.speech("Ja.", name: "short")
        let duration = try AudioReader.duration(of: url)
        try #require(duration < 0.9, "the file should be short: \(duration) s")
        let r = try await ParakeetRecognizer.load()
        let whole = try await r.transcribe(file: url, language: "de")[0]
        let range = try await r.transcribe(file: url, ranges: [AskedRange(from: 0, end: .fileEnd)], language: "de")[0]
        #expect(!whole.words.isEmpty, "a short file gave no words")
        #expect(whole.words.count == range.words.count, "\(whole.words.map(\.text)) vs \(range.words.map(\.text))")
    }

    @Test func theWholeFilePathAndTheSamplesPathAgree() async throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let r = try await ParakeetRecognizer.load()
        let whole = try await r.transcribe(file: url, language: "de")[0]
        let range = try await r.transcribe(file: url, ranges: [AskedRange(from: 0, end: .fileEnd)], language: "de")[0]
        #expect(whole.words.map(\.text) == range.words.map(\.text), "\(whole.words.map(\.text)) vs \(range.words.map(\.text))")
        for (a, b) in zip(whole.words, range.words) { #expect(abs(a.start - b.start) < 0.1 && abs(a.end - b.end) < 0.1, "\(a) vs \(b)") }
    }

    @Test func concurrentCallsGiveTheWordsOfSequentialOnes() async throws {
        let s = try TestAudio.samples(sentence, name: "sentence")
        let r = try await ParakeetRecognizer.load()
        let alone = try await r.transcribe(samples: s, language: "de").words
        async let a = r.transcribe(samples: s, language: "de")
        async let b = r.transcribe(samples: s, language: "de")
        let (x, y) = try await (a, b)
        #expect(x.words == alone && y.words == alone)
    }

    @Test func loadsAndDownloadsNeverOverlap() async throws {
        let log = Log()
        async let load1: Void = ModelAccess.shared.offline { await log.add("load1+"); try await Task.sleep(for: .milliseconds(200)); #expect(ModelHub.offlineMode); await log.add("load1-") }
        async let load2: Void = ModelAccess.shared.offline { await log.add("load2+"); try await Task.sleep(for: .milliseconds(100)); #expect(ModelHub.offlineMode); await log.add("load2-") }
        try await Task.sleep(for: .milliseconds(30))
        async let download: Void = ModelAccess.shared.online { await log.add("download+"); #expect(!ModelHub.offlineMode); await log.add("download-") }
        _ = try await (load1, load2, download)
        let items = await log.items
        let d = try #require(items.firstIndex(of: "download+"))
        #expect(items.firstIndex(of: "load1-")! < d && items.firstIndex(of: "load2-")! < d, "\(items)")
    }
}

@Suite(.serialized) struct WhisperFixTests {
    @Test func concurrentCallsGiveTheWordsOfSequentialOnes() async throws {
        let s = try TestAudio.samples(sentence, name: "sentence")
        let r = try await WhisperRecognizer.load()
        let alone = try await r.transcribe(samples: s, language: "de").words
        async let a = r.transcribe(samples: s, language: "de")
        async let b = r.transcribe(samples: s, language: "de")
        let (x, y) = try await (a, b)
        #expect(x.words.map(\.text) == alone.map(\.text) && y.words.map(\.text) == alone.map(\.text))
    }
}
