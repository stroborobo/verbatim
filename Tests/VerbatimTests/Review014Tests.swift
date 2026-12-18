import AVFoundation
import CoreMedia
import Foundation
import Speech
import Testing
@testable import Verbatim
@testable import VerbatimApple

@Suite struct AlignInsertionTests {
    private func words(_ spec: [(String, Double, Double)]) -> [Word] { spec.map { Word(text: $0.0, start: $0.1, end: $0.2) } }

    @Test func insertedWordsGetTheGapBeforeTheNextWord() {
        let out = alignWords(original: words([("a", 0, 1), ("b", 2, 3)]), rescored: ["a", "X", "Y", "b"])
        #expect(out.map(\.text) == ["a", "X", "Y", "b"])
        for w in out.dropFirst().dropLast() { #expect(w.end > w.start && w.start >= 1 && w.end <= 2, "\(w)") }
    }

    @Test func insertedWordsWithoutAGapOrAtTheEndStillHaveLength() {
        let touching = alignWords(original: words([("a", 0, 1), ("b", 1, 2)]), rescored: ["a", "X", "b"])
        #expect(touching[1].end > touching[1].start)
        let atEnd = alignWords(original: words([("a", 0, 1)]), rescored: ["a", "X"])
        #expect(atEnd[1].start >= 1 && atEnd[1].end > atEnd[1].start)
    }
}

@Suite struct AppleFixTests {
    @Test func textInARunWithoutATimeIsKept() {
        func timed(_ text: String, _ from: Double, _ to: Double) -> AttributedString {
            var s = AttributedString(text)
            s[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self] = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600), end: CMTime(seconds: to, preferredTimescale: 600))
            return s
        }
        let text = timed("Hallo", 0, 1) + AttributedString(" Welt ") + timed("du", 2, 3)
        let words = AppleRecognizer.words(in: text)
        #expect(words.map(\.text) == ["Hallo", "Welt", "du"])
        #expect(words[1].start >= 1 && words[1].end <= 2 && words[1].end > words[1].start, "\(words[1])")
        #expect(AppleRecognizer.words(in: AttributedString("   ")).isEmpty)
    }

    @Test func aConverterFailureIsNotTiedToOneAppleEngine() throws {
        // a converter built for other input than the buffer it gets: the conversion fails
        let target = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false))
        let wrong = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: 2, interleaved: false))
        let converter = try #require(AVAudioConverter(from: wrong, to: target))
        // the error carries no engine: `guarded` names the recognizer's own (apple-dictation stays apple-dictation)
        #expect(throws: AudioConversionError.self) {
            _ = try AppleRecognizer.buffer(ArraySlice([Float](repeating: 0.1, count: 1600)), as: target, with: converter)
        }
    }
}

@Suite struct OrderOfChecksTests {
    @Test func unreadableAudioIsReportedBeforeAMissingWordList() throws {
        let junk = TestAudio.directory.appendingPathComponent("junk.wav")
        try Data("not audio".utf8).write(to: junk)
        let r = try verbatim([junk.path, "--engine", "parakeet", "--words", "/nonexistent/words.txt"])
        #expect(r.status == 5, "status \(r.status): \(r.err)")
    }

    @Test func aFileWithoutAudioSaysSoForARange() throws {
        let empty = try TestAudio.write([], name: "no-frames.wav")
        let ranged = try verbatim([empty.path, "--engine", "parakeet", "--range", "0:end"])
        #expect(ranged.status == 2 && ranged.err.contains("no audio"), "\(ranged.status): \(ranged.err)")
    }

    @Test func helpAnywhereInACallPrintsThatCommandsHelp() throws {
        let general = try verbatim(["--help"]).out
        let models = try verbatim(["models", "--help"]).out
        let download = try verbatim(["download", "--help"]).out
        for (arguments, expected) in [
            (["x.wav", "--engine", "whisper", "--help"], general),
            (["--help", "x.wav", "--bogus"], general),
            (["models", "--engine", "nonsense", "-h"], models),
            (["download", "--language", "--help"], download),
        ] {
            let r = try verbatim(arguments)
            #expect(r.status == 0 && r.out == expected && r.err.isEmpty, "\(arguments): \(r.status) \(r.err)")
        }
    }
}
