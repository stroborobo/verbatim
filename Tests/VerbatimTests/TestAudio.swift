import AVFoundation
import Foundation
@testable import Verbatim

/// Test audio is made on this Mac: German speech from `say`, silence and padding in code.
enum TestAudio {
    static let directory: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("verbatim-tests", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// German speech by `say -v Anna`, cached by text, written as a 44.1 kHz stereo-capable WAV.
    static func speech(_ text: String, name: String) throws -> URL {
        let wav = directory.appendingPathComponent("\(name).wav")
        if FileManager.default.fileExists(atPath: wav.path) { return wav }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        p.arguments = ["-v", "Anna", "-o", wav.path, "--data-format=LEF32@22050", text]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw VerbatimError.unreadableAudio("say failed") }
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
