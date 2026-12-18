import Foundation
import Testing
@testable import Verbatim
@testable import VerbatimWhisper

@Suite(.serialized) struct WhisperTests {
    @Test func modelsArePresent() throws { try requireModel(.whisper, WhisperModels.check()) }

    @Test func fileRangeAndBuffers() async throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let r = try await WhisperRecognizer.load()
        let whole = try await r.transcribe(file: url, language: "de")
        let text = whole[0].words.map(\.text).joined(separator: " ").lowercased()
        #expect(text.contains("spracherkennung") && text.contains("hamburg"))
        #expect(whole[0].words.allSatisfy { $0.start <= $0.end && ($0.confidence ?? 0) <= 1 })

        let part = try await r.transcribe(file: url, ranges: [AskedRange(from: 2.0, end: .at(4.5))], language: "de")
        #expect(part[0].range == TimeRange(from: 2.0, to: 4.5))
        #expect(!part[0].words.isEmpty && part[0].words.allSatisfy { $0.start >= 2.0 && $0.end <= 4.5 + 0.001 })

        for n in [0, 1600] {
            let t = try await r.transcribe(samples: [Float](repeating: 0, count: n), language: "de")
            #expect(t.words.isEmpty)
        }
        let silent = try await r.transcribe(samples: TestAudio.silence(seconds: 3), language: "de")
        #expect(silent.words.isEmpty)
    }

    @Test func unknownLanguageIsRejectedByTheEngine() async throws {
        let r = try await WhisperRecognizer.load()
        do {
            _ = try await r.transcribe(samples: TestAudio.silence(seconds: 1), language: "xx")
            Issue.record("expected language_unsupported")
        } catch let error as VerbatimError {
            guard case .languageUnsupported = error else { Issue.record("wrong failure \(error)"); return }
        }
    }
}
