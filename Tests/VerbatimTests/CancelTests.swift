import Foundation
import Testing
@testable import Verbatim
@testable import VerbatimParakeet
@testable import VerbatimWhisper
@testable import VerbatimApple

@Suite(.serialized) struct CancelTests {
    @Test func cancellingATaskEndsOnlyThatCall() async throws {
        let one = try TestAudio.samples(sentence, name: "sentence")
        let url = try TestAudio.write(Array([[Float]](repeating: one, count: 12).joined()), name: "long-cancel.wav")
        let r = try await ParakeetRecognizer.load()
        let many = (0..<40).map { AskedRange(from: Double($0), end: .at(Double($0) + 5)) }

        let doomed = Task { try await r.transcribe(file: url, ranges: many, language: "de") }
        let other = Task { try await r.transcribe(samples: one, language: "de") }
        try await Task.sleep(for: .milliseconds(700))
        doomed.cancel()
        let clock = ContinuousClock()
        let start = clock.now
        do {
            _ = try await doomed.value
            Issue.record("expected cancelled")
        } catch let error as VerbatimError {
            #expect(error == .cancelled)
        }
        #expect(clock.now - start < .seconds(10)) // ends soon: 40 ranges would take longer
        let kept = try await other.value // the other call on the same recognizer is not affected
        #expect(!kept.words.isEmpty)
        let after = try await r.transcribe(samples: one, language: "de") // recognizer still loaded and usable
        #expect(after.words == kept.words)
    }

    /// The same for the other engines: the cancelled call fails with `cancelled` soon, the recognizer stays usable.
    @Test(arguments: [Engine.whisper, Engine.appleSpeech, Engine.appleDictation])
    func cancellingATaskEndsOnlyThatCallOnEveryEngine(engine: Engine) async throws {
        let one = try TestAudio.samples(sentence, name: "sentence")
        let url = try TestAudio.write(Array([[Float]](repeating: one, count: 12).joined()), name: "long-cancel.wav")
        let language = engine == .whisper ? "de" : "de-DE"
        let r: any Recognizer = engine == .whisper ? try await WhisperRecognizer.load() : try AppleRecognizer.load(try #require(AppleEngine(engine)))
        let many = (0..<100).map { AskedRange(from: Double($0 % 60), end: .atMost(Double($0 % 60) + 5)) }

        let doomed = Task { try await r.transcribe(file: url, ranges: many, language: language) }
        try await Task.sleep(for: .milliseconds(1500))
        doomed.cancel()
        let clock = ContinuousClock()
        let start = clock.now
        do {
            _ = try await doomed.value
            Issue.record("expected cancelled")
        } catch let error as VerbatimError {
            #expect(error == .cancelled)
        }
        #expect(clock.now - start < .seconds(15), "100 ranges would take much longer")
        let after = try await r.transcribe(samples: one, language: language) // still loaded and usable
        #expect(!after.words.isEmpty)
    }
}
