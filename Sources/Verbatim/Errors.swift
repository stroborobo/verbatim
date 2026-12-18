import Foundation

/// Every way a call can fail. `description` says what is wrong and what to do next.
public enum VerbatimError: Error, CustomStringConvertible, Equatable, Sendable {
    case modelMissing(engine: Engine, detail: String, language: String? = nil)
    case loadFailed(engine: Engine, detail: String)
    case recognitionFailed(engine: Engine, detail: String)
    case wordsUnsupported(String)
    case languageUnsupported(String)
    case unreadableAudio(String)
    case rangeInvalid(String)
    case downloadFailed(String)
    case cancelled

    public var description: String {
        switch self {
        case let .modelMissing(engine, detail, language):
            let tag = language.map { " --language \($0)" } ?? ""
            return "model for \(engine.rawValue) is missing (\(detail)); download it with `verbatim download --engine \(engine.rawValue)\(tag)` or the library's `download` call, then retry"
        case let .recognitionFailed(engine, detail):
            return "\(engine.rawValue) failed while recognising: \(detail); try the call again, and if it keeps failing with the same audio, report this message"
        case let .loadFailed(engine, detail):
            return "\(engine.rawValue) failed to load or run its model: \(detail); if the model files are damaged, delete them and run `verbatim download --engine \(engine.rawValue)` again, otherwise report this message"
        case let .wordsUnsupported(why):
            return "word list not supported: \(why); drop the word list or use another engine"
        case let .languageUnsupported(why):
            return "language not supported: \(why); pick a language the engine supports"
        case let .unreadableAudio(why):
            return "audio unreadable: \(why); check the path and that the file is an audio format macOS can decode"
        case let .rangeInvalid(why):
            return "range invalid: \(why)"
        case let .downloadFailed(why):
            return "download failed: \(why); check the network and run the download again"
        case .cancelled:
            return "cancelled; the recognizer stays loaded, call again to continue"
        }
    }
}

/// The range forms need the file's duration; every failure names the range and the duration.
func rangeFailure(_ index: Int, _ asked: AskedRange, _ duration: Double, _ problem: String) -> VerbatimError {
    .rangeInvalid("range \(index + 1) (from \(asked.from)) \(problem); the file lasts \(duration) s; use 0 <= FROM < \(duration) and TO within the file, or `end` / `TO-or-end`")
}

/// `valid` and `resolve` of the spec in one: the range actually used, or range_invalid.
package func resolve(_ asked: AskedRange, duration: Double, index: Int = 0) throws -> TimeRange {
    guard duration > 0 else {
        throw VerbatimError.rangeInvalid("range \(index + 1) (from \(asked.from)): the file has no audio (it lasts 0 s), so no range can be used; leave out --range")
    }
    guard asked.from.isFinite, asked.from >= 0, asked.from < duration else {
        throw rangeFailure(index, asked, duration, "starts outside the file")
    }
    switch asked.end {
    case .fileEnd:
        return TimeRange(from: asked.from, to: duration)
    case let .at(to):
        guard to.isFinite, asked.from < to else { throw rangeFailure(index, asked, duration, "ends before it starts") }
        guard to <= duration else { throw rangeFailure(index, asked, duration, "ends past the file's end") }
        return TimeRange(from: asked.from, to: to)
    case let .atMost(to):
        guard to.isFinite, asked.from < to else { throw rangeFailure(index, asked, duration, "ends before it starts") }
        return TimeRange(from: asked.from, to: min(to, duration))
    }
}

/// All ranges are checked before any is recognised: the first invalid one refuses the call.
package func resolveAll(_ ranges: [AskedRange], duration: Double) throws -> [TimeRange] {
    try ranges.enumerated().map { try resolve($1, duration: duration, index: $0) }
}

/// What an engine's error says, with its domain and code where it is an NSError: the message alone
/// ("The operation couldn't be completed") often says nothing.
package func engineMessage(_ error: Error) -> String {
    let ns = error as NSError
    let text = error.localizedDescription
    return ns.domain == NSCocoaErrorDomain && ns.code == 0 ? text : "\(text) [\(ns.domain) \(ns.code)]"
}

extension VerbatimError {
    /// One mapping for every call that can fail inside an engine: cancellation (of the task or of the
    /// engine) is `cancelled`, a failure already typed stays, anything else becomes what `wrap` makes of
    /// the engine's message.
    package static func from(_ error: Error, wrap: (String) -> VerbatimError) -> VerbatimError {
        if error is CancellationError || Task.isCancelled { return .cancelled }
        if let typed = error as? VerbatimError { return typed }
        return wrap(engineMessage(error))
    }
}
