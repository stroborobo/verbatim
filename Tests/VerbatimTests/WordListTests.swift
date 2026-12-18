import Foundation
import Testing
@testable import Verbatim
@testable import VerbatimParakeet
@testable import VerbatimWhisper
@testable import VerbatimApple

/// A word list adds no terms that weren't said (a known risk of vocabulary boosting). The terms are
/// invented words, so no recognizer produces them by chance.
@Suite(.serialized) struct WordListTests {
    static let invented = ["Zorblaxon", "Quindelfratz", "Vrimmelstok", "Plorpendax"]

    func said() throws -> [Float] { try TestAudio.samples(sentence, name: "sentence") }

    func contains(_ transcript: Transcript) -> Bool {
        let text = transcript.words.map(\.text).joined(separator: " ").lowercased()
        return Self.invented.contains { text.contains($0.lowercased()) }
    }

    @Test func parakeetAddsNoUnsaidTerms() async throws {
        let samples = try said()
        let plain = try await ParakeetRecognizer.load()
        let boosted = try await ParakeetRecognizer.load(words: Self.invented)
        let a = try await plain.transcribe(samples: samples, language: "de")
        let b = try await boosted.transcribe(samples: samples, language: "de")
        #expect(!contains(a) && !contains(b), "\(b.words.map(\.text))")
        #expect(b.words.map(\.text).joined(separator: " ").lowercased().contains("hamburg"))
        // the file path with a list goes through the samples (boosting needs the audio)
        let f = try await boosted.transcribe(file: TestAudio.speech(sentence, name: "sentence"), language: "de")
        #expect(!contains(f[0]) && !f[0].words.isEmpty)
    }

    @Test func parakeetBoostsASaidTerm() async throws {
        // a rare spelling the plain model can't know: said as a German word list entry
        let samples = try TestAudio.samples("Ich arbeite bei Stroborobo in Hamburg.", name: "term")
        let boosted = try await ParakeetRecognizer.load(words: ["Stroborobo"])
        let t = try await boosted.transcribe(samples: samples, language: "de")
        #expect(!t.words.isEmpty)
        let text = t.words.map(\.text).joined(separator: " ").lowercased()
        #expect(text.contains("stroborobo"), "the listed term is missing from: \(text)")
        let plain = try await ParakeetRecognizer.load().transcribe(samples: samples, language: "de")
        #expect(!plain.words.map(\.text).joined(separator: " ").lowercased().contains("stroborobo"), "the plain model already says it; pick a harder term")
        #expect(zip(t.words, t.words.dropFirst()).allSatisfy { $0.start <= $1.start })
    }

    @Test func whisperAddsNoUnsaidTermsAndRefusesATooLongList() async throws {
        let samples = try said()
        let boosted = try await WhisperRecognizer.load(words: Self.invented)
        let b = try await boosted.transcribe(samples: samples, language: "de")
        #expect(!contains(b), "\(b.words.map(\.text))")
        #expect(b.words.map(\.text).joined(separator: " ").lowercased().contains("hamburg"))
        // WhisperKit's own word times are wrong with a prompt (all at the window's end); ours are not
        #expect((b.words.first?.start ?? 99) < 2 && (b.words.last?.end ?? 99) < 8, "\(b.words.map { ($0.text, $0.start) })")
        let tooMany = (0..<400).map { "Wort\($0)" }
        // refused before the model loads: a warm load alone takes about 3 s, the tokenizer far less
        let clock = ContinuousClock()
        let start = clock.now
        defer { #expect(clock.now - start < .seconds(2), "the limit was checked after the model loaded") }
        do {
            _ = try await WhisperRecognizer.load(words: tooMany)
            Issue.record("expected words_unsupported")
        } catch let error as VerbatimError {
            guard case let .wordsUnsupported(why) = error else { Issue.record("wrong failure \(error)"); return }
            #expect(why.contains("111"))
        }
    }

    @Test func dictationAddsNoUnsaidTerms() async throws {
        let samples = try said()
        let boosted = try AppleRecognizer.load(.dictation, words: Self.invented)
        let b = try await boosted.transcribe(samples: samples, language: "de-DE")
        #expect(!contains(b) && !b.words.isEmpty, "\(b.words.map(\.text))")
    }
}
