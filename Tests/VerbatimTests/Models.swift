import Testing
import Verbatim
import VerbatimParakeet

/// A test that needs a model fails when the model is missing, never skips: a skipped test looks green.
/// Tests never download.
func requireModel(_ engine: Engine, _ state: ModelState) throws {
    try #require(state == .present, "model for \(engine.rawValue) is missing; run `verbatim download --engine \(engine.rawValue)` (tests never download)")
}

let sentence = "Guten Tag, das ist ein Test der Spracherkennung. Heute ist das Wetter in Hamburg sehr schön."

/// A call that must fail with a Verbatim failure of one kind, not any.
func expectFailure(_ matches: (VerbatimError) -> Bool, _ body: () async throws -> Void) async {
    do {
        try await body()
        Issue.record("expected a failure")
    } catch let error as VerbatimError {
        #expect(matches(error), "wrong failure \(error)")
    } catch { Issue.record("untyped error escaped: \(error)") }
}
