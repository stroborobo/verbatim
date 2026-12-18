import Foundation
import Testing
@testable import Verbatim
@testable import VerbatimParakeet

/// The Yardstick: the same words with the same times (within 10 ms) as FluidAudio 0.18.3's CLI on the
/// same file. fluidaudiocli is built from the package's pinned checkout (`make build/fluidaudiocli`);
/// when it isn't there the test fails.
@Suite(.serialized) struct ParityTests {
    static let paragraph = """
    Guten Tag, das ist ein Test der Spracherkennung. Heute ist das Wetter in Hamburg sehr schön, und die Sonne scheint über der Elbe. \
    Am Nachmittag treffen wir uns im Büro, um die Ergebnisse der letzten Woche zu besprechen. Danach gehen wir gemeinsam essen. \
    Die Zahlen für das dritte Quartal sehen besser aus als erwartet, aber es gibt noch viel zu tun. \
    Bitte denken Sie daran, die Unterlagen rechtzeitig zu schicken. Vielen Dank für Ihre Geduld.
    """

    @Test func sameWordsAndTimesAsFluidAudiosCLI() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let cli = root.appendingPathComponent("build/fluidaudiocli")
        #expect(FileManager.default.isExecutableFile(atPath: cli.path), "build/fluidaudiocli is missing; run `make build/fluidaudiocli` (it builds FluidAudio's CLI from the pinned checkout)")
        guard FileManager.default.isExecutableFile(atPath: cli.path) else { return }

        let wav = try TestAudio.speech(Array(repeating: Self.paragraph, count: 8).joined(separator: " "), name: "parity")
        let duration = try AudioReader.duration(of: wav)
        #expect(duration > 180, "the parity file must last at least a few minutes, it lasts \(duration) s")

        let json = TestAudio.directory.appendingPathComponent("parity-fluidaudio.json")
        try? FileManager.default.removeItem(at: json)
        let p = Process()
        p.executableURL = cli
        p.arguments = ["transcribe", wav.path, "--model-version", "v3", "--word-timestamps", "--output-json", json.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        let theirs = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as! [String: Any]
        let reference = theirs["wordTimings"] as! [[String: Any]]

        let r = try await ParakeetRecognizer.load()
        let ours = try await r.transcribe(file: wav, language: "de")[0].words
        #expect(ours.count == reference.count, "\(ours.count) words, FluidAudio's CLI gives \(reference.count)")
        #expect(ours.map(\.text) == reference.map { $0["word"] as! String })
        let worst = zip(ours, reference).map { max(abs($0.start - ($1["startTime"] as! Double)), abs($0.end - ($1["endTime"] as! Double))) }.max() ?? 0
        #expect(worst <= 0.010, "largest time difference \(worst) s")
    }
}
