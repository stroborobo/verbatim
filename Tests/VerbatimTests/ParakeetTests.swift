import Foundation
import Testing
@testable import Verbatim
@testable import VerbatimParakeet

@Suite(.serialized) struct ParakeetTests {
    @Test func modelsArePresent() throws { try requireModel(.parakeet, ParakeetModels.check()) }

    @Test func wholeFileAndRangeTimesCountFromFileStart() async throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let r = try await ParakeetRecognizer.load()
        let whole = try await r.transcribe(file: url, language: "de")
        #expect(whole.count == 1)
        #expect(whole[0].origin == .fileStart && whole[0].range == nil)
        let text = whole[0].words.map(\.text).joined(separator: " ").lowercased()
        #expect(text.contains("spracherkennung") && text.contains("hamburg"))
        let duration = try AudioReader.duration(of: url)
        for w in whole[0].words { #expect(w.start >= 0 && w.start <= w.end && w.end <= duration + 0.5) }
        #expect(zip(whole[0].words, whole[0].words.dropFirst()).allSatisfy { $0.start <= $1.start })

        // a range from file start 2.0: every time counts from the file's start, never from the range's
        let parts = try await r.transcribe(
            file: url, ranges: [AskedRange(from: 2.0, end: .at(4.5)), AskedRange(from: 2.0, end: .atMost(1000))], language: "de")
        #expect(parts.count == 2)
        #expect(parts[0].range == TimeRange(from: 2.0, to: 4.5))
        #expect(parts[1].range?.to == duration)
        #expect(parts[0].words.allSatisfy { $0.start >= 2.0 && $0.end <= 4.5 + 0.001 })
        #expect(!parts[0].words.isEmpty)
    }

    @Test func invalidRangeRefusesTheWholeCall() async throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let r = try await ParakeetRecognizer.load()
        await expectFailure({ if case .rangeInvalid = $0 { true } else { false } }) {
            _ = try await r.transcribe(file: url, ranges: [AskedRange(from: 0, end: .at(1)), AskedRange(from: 0, end: .at(9999))], language: "de")
        }
    }

    @Test func shortAndEmptyBuffersGiveNoWordsNotErrors() async throws {
        let r = try await ParakeetRecognizer.load()
        for n in [0, 100, 1600] {
            let t = try await r.transcribe(samples: [Float](repeating: 0, count: n), language: "de")
            #expect(t.words.isEmpty && t.origin == .bufferStart)
        }
        let padded = try TestAudio.silence(seconds: 1) + TestAudio.samples(sentence, name: "sentence") + TestAudio.silence(seconds: 1)
        let t = try await r.transcribe(samples: padded, language: "de")
        #expect((t.words.first?.start ?? 0) >= 0.3) // the 1 s of silence in front counts: times start at the buffer's first sample
    }

    /// A call on a loaded recognizer costs a fraction of a load: 20 calls take far less than 20 loads (a load alone is 0.3 to 3 s).
    @Test func manyShortCallsOnOneRecognizerAreFast() async throws {
        let r = try await ParakeetRecognizer.load()
        let clock = ContinuousClock()
        let start = clock.now
        for _ in 0..<20 { _ = try await r.transcribe(samples: TestAudio.silence(seconds: 0.1), language: "de") }
        #expect(clock.now - start < .seconds(5), "20 short calls took \(clock.now - start)")
    }

    @Test func sameBufferSameWordsWhateverCameBefore() async throws {
        let s = try TestAudio.samples(sentence, name: "sentence")
        let r = try await ParakeetRecognizer.load()
        let first = try await r.transcribe(samples: s, language: "de")
        _ = try await r.transcribe(samples: TestAudio.silence(seconds: 2), language: "de")
        let second = try await r.transcribe(samples: s, language: "de")
        #expect(first.words == second.words)
    }

    @Test func unknownLanguageIsRejectedByTheEngine() async throws {
        let r = try await ParakeetRecognizer.load()
        await expectFailure({ if case .languageUnsupported = $0 { true } else { false } }) {
            _ = try await r.transcribe(samples: TestAudio.silence(seconds: 1), language: "xx")
        }
    }

    @Test func missingFileIsUnreadableAudio() async throws {
        let r = try await ParakeetRecognizer.load()
        do {
            _ = try await r.transcribe(file: URL(fileURLWithPath: "/nope.wav"), language: "de")
            Issue.record("expected unreadable_audio")
        } catch let error as VerbatimError {
            guard case .unreadableAudio = error else { Issue.record("wrong failure \(error)"); return }
        }
    }
}
