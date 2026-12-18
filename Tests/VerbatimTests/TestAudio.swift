import AVFoundation
import Foundation
@testable import Verbatim

/// Where things are: the repository, the tool the test target depends on and builds.
enum TestPaths {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static var cli: URL { root.appendingPathComponent(".build/debug/VerbatimCLI") }
}

/// Test audio is made on this Mac: German speech from `say`, silence and padding in code.
enum TestAudio {
    static let directory: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("verbatim-tests", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// German speech by `say -v Anna` as a 22.05 kHz float WAV. Cached by name and text, so a second
    /// suite asking for the same speech reuses it; written to a temporary file first and renamed, so a
    /// parallel suite never sees half a file.
    static func speech(_ text: String, name: String) throws -> URL {
        // FNV-1a: stable between runs, unlike `hashValue`
        let key = String("Anna|LEF32@22050|\(text)".utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }, radix: 16)
        let wav = directory.appendingPathComponent("\(name)-\(key).wav")
        if FileManager.default.fileExists(atPath: wav.path) { return wav }
        let partial = directory.appendingPathComponent("\(UUID().uuidString).partial.wav")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        p.arguments = ["-v", "Anna", "-o", partial.path, "--data-format=LEF32@22050", text]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw VerbatimError.unreadableAudio("say failed") }
        _ = try? FileManager.default.replaceItemAt(wav, withItemAt: partial)
        if !FileManager.default.fileExists(atPath: wav.path) { try FileManager.default.moveItem(at: partial, to: wav) }
        return wav
    }

    static func samples(_ text: String, name: String) throws -> [Float] {
        try AudioReader.read(speech(text, name: name))
    }

    static func silence(seconds: Double) -> [Float] {
        [Float](repeating: 0, count: Int(seconds * Double(Defaults.sampleRate)))
    }

    /// Writes `samples` (16 kHz mono) as a file at the given rate and channel count.
    static func write(_ samples: [Float], name: String, rate: Double = 16000, channels: AVAudioChannelCount = 1) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: channels, interleaved: false)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let frames = Int(Double(samples.count) * rate / 16000)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(frames, 1)))!
        buffer.frameLength = AVAudioFrameCount(frames)
        for c in 0..<Int(channels) {
            for i in 0..<frames { buffer.floatChannelData![c][i] = samples[min(samples.count - 1, Int(Double(i) * 16000 / rate))] }
        }
        try file.write(from: buffer)
        return url
    }
}
