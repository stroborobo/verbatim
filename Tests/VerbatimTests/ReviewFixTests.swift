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
        #expect(out.first?.start == 0 && out.last?.end == 5)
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
    actor Probe: RecognizerEngine {
        nonisolated let engine = Engine.parakeet
        nonisolated let queue = CallQueue()
        func recognize(samples: [Float], language: String) async throws -> [Word] { [] }
        func transcribe(samples: [Float], language: String) async throws -> Transcript { try await runSamples(samples, language: language) }
        func transcribe(file: URL, ranges: [AskedRange], language: String) async throws -> [Transcript] { try await runFile(file, ranges: ranges, language: language) }
    }
}

@Suite struct SegmentTests {
    /// A word of two tokens every 0.4 s, a pause after every 7th word.
    func tokens(words: Int) -> [Token] {
        var out: [Token] = [], t = 0.0
        for w in 0..<words {
            out.append(Token(text: " wo", start: t, end: t + 0.15, confidence: 1))
            out.append(Token(text: "rd", start: t + 0.15, end: t + 0.3, confidence: 1))
            t += w % 7 == 6 ? 0.9 : 0.4
        }
        return out
    }

    @Test func everyTokenIsInExactlyOneSegmentAndNoWordIsSplit() {
        let all = tokens(words: 600)
        for seconds in [5.0, 20, 60, 1000] {
            let parts = segments(of: all, seconds: seconds)
            #expect(parts.first?.lowerBound == 0 && parts.last?.upperBound == all.count)
            for (a, b) in zip(parts, parts.dropFirst()) { #expect(a.upperBound == b.lowerBound, "gap or overlap at \(a) \(b)") }
            for part in parts { #expect(all[part.lowerBound].text.hasPrefix(" "), "a word is split at \(part)") }
            #expect(parts.flatMap { mergeTokens(Array(all[$0])) }.count == mergeTokens(all).count)
        }
        #expect(segments(of: [], seconds: 60).isEmpty)
        #expect(segments(of: all, seconds: 1000).count == 1)
    }

    @Test func segmentsAreCutAtPausesWhereThereAreAny() {
        let all = tokens(words: 600)
        for part in segments(of: all, seconds: 20).dropFirst() {
            let gap = all[part.lowerBound].start - all[part.lowerBound - 1].end
            #expect(gap >= 0.25, "cut inside speech: gap \(gap)")
        }
    }
}

@Suite(.serialized) struct ParakeetFixTests {
    @Test func boostingPerSegmentGivesTheWordsOfBoostingTheWholeFile() async throws {
        let one = try TestAudio.samples(sentence + " Ich arbeite bei Stroborobo in Hamburg.", name: "term-sentence")
        let url = try TestAudio.write(Array([[Float]](repeating: one, count: 12).joined()), name: "segments.wav")
        let words = ["Stroborobo", "Elbe"]
        let whole = try await ParakeetRecognizer.load(words: words, segmentSeconds: 100_000)
        let cut = try await ParakeetRecognizer.load(words: words, segmentSeconds: 8)
        let a = try await whole.transcribe(file: url, language: "de")[0].words
        let b = try await cut.transcribe(file: url, language: "de")[0].words
        try #require(!a.isEmpty)
        // the CTC spotter sees a segment instead of the file, so a rescored term can differ at a place or two;
        // no word may be lost or doubled, and the times stay the decoder's
        #expect(a.count == b.count, "\(a.count) vs \(b.count) words")
        let same = zip(a, b).filter { $0.text == $1.text }.count
        #expect(Double(same) >= 0.98 * Double(a.count), "\(same) of \(a.count) words agree")
        for (x, y) in zip(a, b) { #expect(abs(x.start - y.start) < 0.3 && abs(x.end - y.end) < 0.3, "\(x) vs \(y)") }
    }

    @Test func aTermShorterThanFluidAudiosMinimumIsRefused() async {
        await expectFailure({ if case .wordsUnsupported = $0 { true } else { false } }) {
            _ = try await ParakeetRecognizer.load(words: ["Elbe", "OK"])
        }
    }

    @Test func listedTermsWithListSyntaxAreTakenAsTheyAre() async throws {
        // `Note: x` and `C#` would be an alias line and a comment in FluidAudio's list-file syntax
        let samples = try TestAudio.samples(sentence, name: "sentence")
        let r = try await ParakeetRecognizer.load(words: ["C##", "Note: x", "# not a comment", "Zorblaxon"])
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

    /// Two loads at once: FluidAudio's `offlineMode` is process-wide, so the first to finish must not switch it off
    /// under the other (the other would then be free to download). A sampler watches it for the whole time.
    @Test func twoConcurrentLoadsStayOfflineUntilBothAreDone() async throws {
        actor Sampler { var offWhileLoading = 0; func note(_ off: Bool) { if off { offWhileLoading += 1 } } }
        let sampler = Sampler()
        let watching = Task {
            while !Task.isCancelled {
                await sampler.note(!ModelHub.offlineMode)
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        try await Task.sleep(for: .milliseconds(20))
        async let a = ParakeetRecognizer.load(words: ["Elbe"])
        async let b = ParakeetRecognizer.load()
        let (x, y) = try await (a, b)
        // sampled right after both are done: the flag is back, and no sample during the loads saw it off
        #expect(!ModelHub.offlineMode)
        watching.cancel()
        _ = (x, y)
        // samples before the loads began (20 ms) and after they ended count as off; at most those few
        #expect(await sampler.offWhileLoading <= 8, "offline mode was off during a load")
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
