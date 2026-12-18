import Foundation
import Testing
@testable import Verbatim

@Suite struct AudioReaderTests {
    // 3 s of a ramp so a wrong offset shows in the values
    let ramp: [Float] = (0..<48000).map { Float($0) / 48000 }

    @Test func convertsRateAndChannels() throws {
        let url = try TestAudio.write(ramp, name: "ramp-44k-stereo.wav", rate: 44100, channels: 2)
        #expect(abs(try AudioReader.duration(of: url) - 3.0) < 0.001)
        let samples = try AudioReader.read(url)
        #expect(abs(samples.count - 48000) < 64)
        #expect(abs(samples[samples.count / 2] - 0.5) < 0.02)
    }

    @Test func readsOnlyTheRange() throws {
        let url = try TestAudio.write(ramp, name: "ramp-16k.wav")
        let part = try AudioReader.read(url, range: TimeRange(from: 1, to: 2))
        #expect(abs(part.count - 16000) < 64)
        #expect(abs(part[0] - Float(1) / 3) < 0.01)
    }

    @Test func rangeEndPastFileIsCut() throws {
        let url = try TestAudio.write(ramp, name: "ramp-16k-b.wav")
        let part = try AudioReader.read(url, range: TimeRange(from: 2.5, to: 99))
        #expect(abs(part.count - 8000) < 64)
    }

    @Test func unreadableFileIsTyped() {
        let missing = URL(fileURLWithPath: "/nonexistent/x.wav")
        #expect(throws: VerbatimError.self) { try AudioReader.duration(of: missing) }
        let junk = TestAudio.directory.appendingPathComponent("junk.wav")
        try? Data("not audio".utf8).write(to: junk)
        #expect(throws: VerbatimError.self) { try AudioReader.read(junk) }
    }
}
