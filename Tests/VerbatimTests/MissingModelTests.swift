import Foundation
import Testing
@testable import Verbatim

/// What happens with no model, no network, or a signal. The tool runs with its home folder pointed at an
/// empty folder (FluidAudio and WhisperKit look for models below the home folder), so these tests never
/// touch the real model folders and never download: where the network could be reached, a sandbox denies it.
@Suite(.serialized) struct MissingModelTests {
    static let denyNetwork = "(version 1)(allow default)(deny network*)"

    static func emptyHome(_ name: String) throws -> [String: String] {
        let home = TestAudio.directory.appendingPathComponent("home-\(name)", isDirectory: true)
        try? FileManager.default.removeItem(at: home)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return ["CFFIXED_USER_HOME": home.path]
    }

    /// The sandbox must really block the network, or the download tests prove nothing.
    static func sandboxBlocksTheNetwork() throws -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        p.arguments = ["-p", denyNetwork, "/usr/bin/curl", "--max-time", "5", "--silent", "--output", "/dev/null", "https://huggingface.co"]
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus != 0
    }

    @Test(arguments: ["parakeet", "whisper"])
    func aMissingModelIsExit3WithTheDownloadCommand(engine: String) throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let env = try Self.emptyHome("missing-\(engine)")
        let r = try verbatim([url.path, "--engine", engine], environment: env)
        #expect(r.status == 3, "\(r.err)")
        #expect(r.out.isEmpty)
        #expect(r.err.contains("verbatim download --engine \(engine)"), "\(r.err)")
        // LoadRefused: a missing model comes before anything about the word list
        let words = TestAudio.directory.appendingPathComponent("words-missing.txt")
        try "Zorblaxon\n".write(to: words, atomically: true, encoding: .utf8)
        let withWords = try verbatim([url.path, "--engine", engine, "--words", words.path], environment: env)
        #expect(withWords.status == 3, "\(withWords.err)")
    }

    @Test(arguments: ["parakeet", "whisper"])
    func aFailedDownloadIsExit6AndLeavesNothingThatCheckAccepts(engine: String) throws {
        guard try Self.sandboxBlocksTheNetwork() else {
            Issue.record("the sandbox does not block the network here; the download test is not run so that it can't download")
            return
        }
        let env = try Self.emptyHome("download-\(engine)")
        let r = try verbatim(["download", "--engine", engine], environment: env, sandbox: Self.denyNetwork)
        #expect(r.status == 6, "\(r.err)")
        #expect(r.out.isEmpty)
        #expect(r.err.contains("download failed"), "\(r.err)")
        let after = try verbatim(["models", "--engine", engine], environment: env)
        #expect(after.out == "\(engine)\tmissing\n", "\(after.out)")
    }

    /// Load never downloads: with the network denied and the models present, both engines still load and
    /// transcribe, with a word list too (Parakeet's boosting goes through FluidAudio's download-if-needed path).
    @Test(arguments: ["parakeet", "whisper"])
    func loadingNeedsNoNetwork(engine: String) throws {
        guard try Self.sandboxBlocksTheNetwork() else {
            Issue.record("the sandbox does not block the network here; the test is not run")
            return
        }
        let url = try TestAudio.speech(sentence, name: "sentence")
        let words = TestAudio.directory.appendingPathComponent("words-offline.txt")
        try "Zorblaxon\n".write(to: words, atomically: true, encoding: .utf8)
        let r = try verbatim([url.path, "--engine", engine, "--words", words.path], sandbox: Self.denyNetwork)
        #expect(r.status == 0, "\(r.err)")
        #expect(r.out.contains("wordTimings"))
    }

    /// Ctrl-C ends the tool the way a signal does (status 130 in a shell: the process dies of SIGINT), with nothing on stdout.
    @Test func interruptEndsTheToolBySignalWithNothingOnStdout() throws {
        let one = try TestAudio.samples(sentence, name: "sentence")
        let url = try TestAudio.write(Array([[Float]](repeating: one, count: 12).joined()), name: "long.wav")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let p = Process()
        p.executableURL = root.appendingPathComponent(".build/debug/VerbatimCLI")
        p.arguments = [url.path, "--engine", "whisper"] // a call that takes a while
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try p.run()
        Thread.sleep(forTimeInterval: 3)
        #expect(p.isRunning, "the tool ended before the interrupt")
        p.interrupt()
        let o = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        #expect(p.terminationReason == .uncaughtSignal && p.terminationStatus == SIGINT, "reason \(p.terminationReason.rawValue) status \(p.terminationStatus)")
        #expect(o.isEmpty)
    }
}
