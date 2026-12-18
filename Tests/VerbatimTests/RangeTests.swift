import Testing
@testable import Verbatim

@Suite struct RangeTests {
    @Test func atMustLieInsideFile() throws {
        #expect(try resolve(AskedRange(from: 1, end: .at(2)), duration: 10) == TimeRange(from: 1, to: 2))
        #expect(throws: VerbatimError.self) { try resolve(AskedRange(from: 1, end: .at(11)), duration: 10) }
        #expect(throws: VerbatimError.self) { try resolve(AskedRange(from: 2, end: .at(2)), duration: 10) }
    }
    @Test func fileEndAndAtMost() throws {
        #expect(try resolve(AskedRange(from: 3, end: .fileEnd), duration: 10) == TimeRange(from: 3, to: 10))
        #expect(try resolve(AskedRange(from: 3, end: .atMost(99)), duration: 10) == TimeRange(from: 3, to: 10))
        #expect(try resolve(AskedRange(from: 3, end: .atMost(5)), duration: 10) == TimeRange(from: 3, to: 5))
        #expect(throws: VerbatimError.self) { try resolve(AskedRange(from: 3, end: .atMost(3)), duration: 10) }
    }
    @Test func fromMustBeInsideFile() {
        #expect(throws: VerbatimError.self) { try resolve(AskedRange(from: -1, end: .fileEnd), duration: 10) }
        #expect(throws: VerbatimError.self) { try resolve(AskedRange(from: 10, end: .fileEnd), duration: 10) }
        #expect(throws: VerbatimError.self) { try resolve(AskedRange(from: .nan, end: .fileEnd), duration: 10) }
    }
    @Test func firstInvalidRangeIsNamedWithDuration() {
        do {
            _ = try resolveAll([AskedRange(from: 0, end: .at(1)), AskedRange(from: 50, end: .fileEnd)], duration: 10)
            Issue.record("expected range_invalid")
        } catch let error as VerbatimError {
            #expect(error.description.contains("range 2"))
            #expect(error.description.contains("10"))
        } catch { Issue.record("wrong error \(error)") }
    }
    @Test func everyFailureSaysWhatToDo() {
        for e in [VerbatimError.modelMissing(engine: .whisper, detail: "x"), .wordsUnsupported("x"),
                  .languageUnsupported("x"), .unreadableAudio("x"),
                  .downloadFailed("x"), .loadFailed(engine: .whisper, detail: "x"), .recognitionFailed(engine: .whisper, detail: "x"), .cancelled] {
            #expect(e.description.count > 20)
        }
        #expect(VerbatimError.modelMissing(engine: .whisper, detail: "x").description.contains("verbatim download --engine whisper"))
    }
}
