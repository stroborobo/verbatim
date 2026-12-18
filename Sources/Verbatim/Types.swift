import Foundation

/// The recognizers Verbatim can drive.
public enum Engine: String, CaseIterable, Sendable {
    case parakeet
    case whisper
    case appleSpeech = "apple-speech"
    case appleDictation = "apple-dictation"
}

/// The two engines of Apple's Speech framework: what `VerbatimApple` takes, so a non-Apple engine can't be passed.
public enum AppleEngine: CaseIterable, Sendable {
    case speech
    case dictation

    public var engine: Engine { self == .speech ? .appleSpeech : .appleDictation }

    /// nil for an engine that isn't Apple's.
    public init?(_ engine: Engine) {
        switch engine {
        case .appleSpeech: self = .speech
        case .appleDictation: self = .dictation
        case .parakeet, .whisper: return nil
        }
    }
}

/// What the times of a transcript count from. A file's times always count from
/// the file's start, also for a range; a buffer's from its first sample.
public enum Origin: String, Sendable {
    case fileStart = "file-start"
    case bufferStart = "buffer-start"
}

public enum ModelState: String, Sendable {
    case present
    case missing
}

/// One recognised word.
public struct Word: Equatable, Sendable {
    public var text: String
    /// Seconds from the transcript's `origin`.
    public var start: Double
    /// Seconds from the transcript's `origin`.
    public var end: Double
    /// 0 to 1; nil where the recognizer gives none.
    public var confidence: Double?

    public init(text: String, start: Double, end: Double, confidence: Double? = nil) {
        self.text = text
        self.start = start
        self.end = end
        self.confidence = confidence
    }
}

/// A part of a file as transcribed, in seconds from the file's start.
public struct TimeRange: Equatable, Sendable {
    public var from: Double
    public var to: Double
    public init(from: Double, to: Double) {
        self.from = from
        self.to = to
    }
}

/// How a requested range ends.
public enum RangeEnd: Equatable, Sendable {
    /// Exactly at this second; past the file's end is `range_invalid`.
    case at(Double)
    /// At the file's end.
    case fileEnd
    /// At this second or at the file's end, whichever comes first.
    case atMost(Double)
}

/// A part of a file as asked for; `from` counts in seconds from the file's start.
public struct AskedRange: Equatable, Sendable {
    public var from: Double
    public var end: RangeEnd
    public init(from: Double, end: RangeEnd) {
        self.from = from
        self.end = end
    }
}

public struct Transcript: Equatable, Sendable {
    public var engine: Engine
    /// BCP 47, as asked for.
    public var language: String
    /// What every time in `words` and `range` counts from.
    public var origin: Origin
    /// The part of the file actually transcribed, seconds from the file's start;
    /// nil for a whole file and for a buffer.
    public var range: TimeRange?
    /// In the order spoken, ascending `start`.
    public var words: [Word]

    public init(engine: Engine, language: String, origin: Origin, range: TimeRange?, words: [Word]) {
        self.engine = engine
        self.language = language
        self.origin = origin
        self.range = range
        self.words = words
    }
}

public enum Defaults {
    /// Buffers: mono 32-bit float at this rate.
    public static let sampleRate = 16000
    /// Silence decoded at load.
    package static let warmUpSeconds = 1.0
    /// The warm-up's silence.
    package static var warmUpSamples: [Float] { [Float](repeating: 0, count: Int(warmUpSeconds * Double(sampleRate))) }
}

/// "de-DE" -> "de": the language part of a BCP 47 tag, lower case.
package func primaryLanguage(_ tag: String) -> String {
    tag.split(separator: "-").first.map { String($0).lowercased() } ?? tag.lowercased()
}

/// Progress of a model download: `fraction` in 0...1, `message` a short line for people.
public struct DownloadProgress: Sendable {
    public var fraction: Double
    public var message: String
    public init(fraction: Double, message: String) {
        self.fraction = fraction
        self.message = message
    }
}

public typealias DownloadProgressHandler = @Sendable (DownloadProgress) -> Void
