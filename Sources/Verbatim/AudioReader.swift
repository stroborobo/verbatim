import AVFoundation
import Foundation

/// Reads any audio file macOS can decode as mono 32-bit float at `Defaults.sampleRate`.
public enum AudioReader {
    package static let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: Double(Defaults.sampleRate), channels: 1, interleaved: false)!

    private static func open(_ url: URL) throws -> AVAudioFile {
        do { return try AVAudioFile(forReading: url) } catch {
            throw VerbatimError.unreadableAudio("\(url.path): \(error.localizedDescription)")
        }
    }

    /// Length of the whole file in seconds as decoded: sample frames divided by the sample rate.
    public static func duration(of url: URL) throws -> Double {
        let file = try open(url)
        return Double(file.length) / file.processingFormat.sampleRate
    }

    /// The samples of the whole file, or of `range` (seconds from the file's start).
    /// Reads in chunks, so a long file never needs the input format in memory at once.
    public static func read(_ url: URL, range: TimeRange? = nil) throws -> [Float] {
        let file = try open(url)
        let rate = file.processingFormat.sampleRate
        let first = range.map { AVAudioFramePosition(($0.from * rate).rounded()) } ?? 0
        let last = range.map { min(AVAudioFramePosition(($0.to * rate).rounded()), file.length) } ?? file.length
        guard last > first else { return [] }
        file.framePosition = first
        var remaining = last - first
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format) else {
            throw VerbatimError.unreadableAudio("\(url.path): cannot convert \(file.processingFormat) to mono 16 kHz")
        }
        let chunk: AVAudioFrameCount = 1 << 18
        var out: [Float] = []
        out.reserveCapacity(Int(Double(remaining) * Double(Defaults.sampleRate) / rate) + 64)
        // one input and one output buffer for the whole read
        guard let target = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16),
              let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk)
        else { throw VerbatimError.unreadableAudio("\(url.path): no memory for the read buffers") }
        var readError: Error?
        var finished = false
        while !finished {
            var status: AVAudioConverterOutputStatus = .haveData
            var convertError: NSError?
            target.frameLength = 0
            status = converter.convert(to: target, error: &convertError) { _, inputStatus in
                if remaining <= 0 { inputStatus.pointee = .endOfStream; return nil }
                let want = AVAudioFrameCount(min(AVAudioFramePosition(chunk), remaining))
                let buffer = input
                do { try file.read(into: buffer, frameCount: want) } catch {
                    readError = error
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                if buffer.frameLength == 0 { inputStatus.pointee = .endOfStream; return nil }
                remaining -= AVAudioFramePosition(buffer.frameLength)
                inputStatus.pointee = .haveData
                return buffer
            }
            if let readError { throw VerbatimError.unreadableAudio("\(url.path): \(engineMessage(readError))") }
            if let convertError { throw VerbatimError.unreadableAudio("\(url.path): \(engineMessage(convertError))") }
            if status == .error { throw VerbatimError.unreadableAudio("\(url.path): the audio converter failed without saying why") }
            if target.frameLength > 0 {
                out.append(contentsOf: UnsafeBufferPointer(start: target.floatChannelData![0], count: Int(target.frameLength)))
            }
            finished = status == .endOfStream || target.frameLength == 0
            try Task.checkCancellation()
        }
        return out
    }
}
