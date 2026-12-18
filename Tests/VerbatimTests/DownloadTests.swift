import Foundation
import Testing
import Verbatim
import VerbatimApple
import VerbatimParakeet
import VerbatimWhisper

/// Models lie in the shared caches on this Mac, so a download must do nothing at all: no network, no
/// change. (A real download is not tested: it would fetch a model that is already there, twice.)
@Suite(.serialized) struct DownloadTests {
    func snapshot(_ dir: URL) -> [String: Date] {
        var out: [String: Date] = [:]
        let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])
        while let url = e?.nextObject() as? URL {
            out[url.path] = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
        return out
    }

    var caches: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent("Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3"),
                home.appendingPathComponent("Library/Application Support/FluidAudio/Models/parakeet-ctc-110m-coreml"),
                home.appendingPathComponent("Documents/huggingface/models/argmaxinc/whisperkit-coreml"),
                home.appendingPathComponent("Documents/huggingface/models/openai/whisper-large-v3")]
    }

    @Test func checkChangesNothing() throws {
        // a snapshot of a folder that isn't there proves nothing
        for dir in caches { try #require(FileManager.default.fileExists(atPath: dir.path), "\(dir.path) is missing") }
        let before = caches.map(snapshot)
        _ = ParakeetModels.check(); _ = WhisperModels.check()
        #expect(caches.map(snapshot) == before)
    }

    @Test func downloadOfPresentModelsIsANoOp() async throws {
        try requireModel(.parakeet, ParakeetModels.check())
        try requireModel(.whisper, WhisperModels.check())
        for dir in caches { try #require(FileManager.default.fileExists(atPath: dir.path), "\(dir.path) is missing") }
        let before = caches.map(snapshot)
        let clock = ContinuousClock()
        let start = clock.now
        let reports = Reports()
        try await ParakeetModels.download { reports.add($0) }
        try await WhisperModels.download { reports.add($0) }
        try await AppleModels.download(.appleSpeech, language: "de-DE") { reports.add($0) }
        try await AppleModels.download(.appleDictation, language: "de-DE") { reports.add($0) }
        #expect(clock.now - start < .seconds(10))
        #expect(caches.map(snapshot) == before)
        #expect(reports.count == 0, "something was downloaded: \(reports.count) progress reports")
    }

    @Test func appleDownloadOfAnUnsupportedLanguageIsLanguageUnsupported() async {
        do {
            try await AppleModels.download(.appleSpeech, language: "xx-XX")
            Issue.record("expected language_unsupported")
        } catch let error as VerbatimError {
            guard case .languageUnsupported = error else { Issue.record("wrong failure \(error)"); return }
        } catch { Issue.record("\(error)") }
    }
}

final class Reports: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [DownloadProgress] = []
    func add(_ p: DownloadProgress) { lock.lock(); items.append(p); lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return items.count }
}
