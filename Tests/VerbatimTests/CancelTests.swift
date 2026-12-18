import Foundation
import Testing
@testable import Verbatim
@testable import VerbatimParakeet

@Suite(.serialized) struct CancelTests {
    @Test func cancellingATaskEndsOnlyThatCall() async throws {
        let one = try TestAudio.samples(sentence, name: "sentence")
        let url = try TestAudio.write(Array([[Float]](repeating: one, count: 12).joined()), name: "long.wav")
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
}
