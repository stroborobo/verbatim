import Foundation
import Testing
@testable import Verbatim
@testable import VerbatimApple

@Suite(.serialized) struct AppleTests {
    @Test(arguments: [AppleEngine.speech, AppleEngine.dictation])
    func assetsArePresent(engine: AppleEngine) async throws {
        try requireModel(engine.engine, try await AppleModels.check(engine, language: "de-DE"))
    }

    @Test(arguments: [AppleEngine.speech, AppleEngine.dictation])
    func fileRangeAndBuffers(engine: AppleEngine) async throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let r = try AppleRecognizer.load(engine)
        let whole = try await r.transcribe(file: url, language: "de-DE")
        let text = whole[0].words.map(\.text).joined(separator: " ").lowercased()
        #expect(text.contains("spracherkennung") && text.contains("hamburg"), "\(text)")
        #expect(whole[0].words.allSatisfy { $0.start <= $0.end && $0.confidence == nil })

        let part = try await r.transcribe(file: url, ranges: [AskedRange(from: 2.0, end: .at(4.5))], language: "de-DE")
        #expect(!part[0].words.isEmpty && part[0].words.allSatisfy { $0.start >= 2.0 && $0.end <= 4.5 + 0.001 })

        for n in [0, 1600] {
            let t = try await r.transcribe(samples: [Float](repeating: 0, count: n), language: "de-DE")
            #expect(t.words.isEmpty)
        }
        let silent = try await r.transcribe(samples: TestAudio.silence(seconds: 2), language: "de-DE")
        #expect(silent.words.isEmpty)
        let again = try await r.transcribe(samples: TestAudio.samples(sentence, name: "sentence"), language: "de-DE")
        #expect(again.origin == .bufferStart && !again.words.isEmpty)
    }

    @Test(arguments: [AppleEngine.speech, AppleEngine.dictation])
    func aLongBufferLosesNoWords(engine: AppleEngine) async throws {
        // 8 x 16 words, longer than the 30 s pieces the analyzer is fed in: a single huge buffer gave about a tenth
        let one = try TestAudio.samples(sentence, name: "sentence")
        let long = Array([[Float]](repeating: one + TestAudio.silence(seconds: 1), count: 14).joined())
        #expect(Double(long.count) / 16000 > 60)
        let t = try await AppleRecognizer.load(engine).transcribe(samples: long, language: "de-DE")
        #expect(t.words.count >= 14 * 16 * 9 / 10, "\(t.words.count) words")
    }

    @Test func speechTranscriberRefusesWordLists() {
        do {
            _ = try AppleRecognizer.load(.speech, words: ["x"])
            Issue.record("expected words_unsupported")
        } catch let error as VerbatimError {
            guard case .wordsUnsupported = error else { Issue.record("wrong failure \(error)"); return }
        } catch { Issue.record("\(error)") }
    }

    /// language_unsupported comes before model_missing: the assets of a locale the engine doesn't list can't be downloaded.
    @Test(arguments: [AppleEngine.speech, AppleEngine.dictation])
    func unsupportedLanguageIsLanguageUnsupported(engine: AppleEngine) async throws {
        let r = try AppleRecognizer.load(engine)
        do {
            _ = try await r.transcribe(samples: TestAudio.silence(seconds: 1), language: "xx-XX")
            Issue.record("expected language_unsupported")
        } catch let error as VerbatimError {
            guard case .languageUnsupported = error else { Issue.record("wrong failure \(error)"); return }
        }
        let url = try TestAudio.write(TestAudio.silence(seconds: 1), name: "silence-xx.wav")
        do {
            _ = try await r.transcribe(file: url, language: "xx-XX")
            Issue.record("expected language_unsupported")
        } catch let error as VerbatimError {
            guard case .languageUnsupported = error else { Issue.record("wrong failure \(error)"); return }
        }
    }
}
