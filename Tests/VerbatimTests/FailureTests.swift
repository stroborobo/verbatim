import Foundation
import Testing
@testable import Verbatim

/// A recognizer whose engine fails with whatever it is told to.
private actor Failing: RecognizerEngine {
    nonisolated let engine = Engine.parakeet
    nonisolated let queue = CallQueue()
    let error: Error
    init(_ error: Error) { self.error = error }
    func recognize(samples: [Float], language: String) async throws -> [Word] { throw error }
    func transcribe(samples: [Float], language: String) async throws -> Transcript { try await runSamples(samples, language: language) }
    func transcribe(file: URL, ranges: [AskedRange], language: String) async throws -> [Transcript] { try await runFile(file, ranges: ranges, language: language) }
}

@Suite struct FailureTests {
    struct EngineProblem: LocalizedError { var errorDescription: String? { "CoreML says no" } }

    @Test func anEngineErrorBecomesARecognitionFailedWithItsMessage() async {
        let recognizer = Failing(EngineProblem())
        do {
            _ = try await recognizer.transcribe(samples: [0, 0], language: "de")
            Issue.record("expected a failure")
        } catch let error as VerbatimError {
            guard case let .recognitionFailed(engine, detail) = error else { Issue.record("wrong failure \(error)"); return }
            #expect(engine == .parakeet)
            #expect(detail.contains("CoreML says no"))
            #expect(error.description.contains("recognising") && error.description.contains("try the call again"))
        } catch { Issue.record("untyped error escaped: \(error)") }
    }

    @Test func typedFailuresPassThrough() async {
        let recognizer = Failing(VerbatimError.languageUnsupported("xx"))
        await #expect(throws: VerbatimError.languageUnsupported("xx")) {
            _ = try await recognizer.transcribe(samples: [0, 0], language: "xx")
        }
    }

    @Test func theAppleDownloadHintNamesTheLanguage() {
        let hint = VerbatimError.modelMissing(engine: .appleSpeech, detail: "speech assets for de-DE", language: "de").description
        #expect(hint.contains("verbatim download --engine apple-speech --language de"))
        #expect(!VerbatimError.modelMissing(engine: .whisper, detail: "x").description.contains("--language"))
    }
}
