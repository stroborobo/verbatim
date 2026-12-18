import Foundation
import Verbatim

/// A usage error (exit 2): said on stderr in one line, with a suggestion where one is close.
struct UsageError: Error { var message: String }

enum Command: Equatable {
    case transcribe(file: String, engine: Engine, language: String, ranges: [AskedRange], wordsFile: String?)
    case models(engine: Engine?, language: String)
    case download(engine: Engine, language: String)
    case help
}

let usage = """
usage:
  verbatim <file> --engine <engine> [--language <bcp47>] [--range <range>]... [--words <file>]
  verbatim models [--engine <engine>] [--language <bcp47>]
  verbatim download --engine <engine> [--language <bcp47>]
engines: parakeet, whisper, apple-speech, apple-dictation
ranges (seconds from the file's start): FROM:TO, FROM:end, FROM:TO-or-end
"""

/// Edit distance, for "did you mean".
func distance(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    var row = Array(0...b.count)
    for i in 1...max(a.count, 1) where !a.isEmpty {
        var previous = row[0]
        row[0] = i
        for j in 1...max(b.count, 1) where !b.isEmpty {
            let current = row[j]
            row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
            previous = current
        }
    }
    return row[b.count]
}

func suggestion(for word: String, in candidates: [String]) -> String {
    guard let best = candidates.min(by: { distance(word, $0) < distance(word, $1) }), distance(word, best) <= max(2, word.count / 3) else { return "" }
    return ": did you mean `\(best)`?"
}

func parseEngine(_ name: String) throws -> Engine {
    guard let engine = Engine(rawValue: name) else {
        let names = Engine.allCases.map(\.rawValue)
        throw UsageError(message: "unknown engine `\(name)`\(suggestion(for: name, in: names)) (engines: \(names.joined(separator: ", ")))")
    }
    return engine
}

/// FROM:TO (ends at), FROM:end (file end), FROM:TO-or-end (at most), seconds as decimals.
func parseRange(_ text: String) throws -> AskedRange {
    let bad = UsageError(message: "bad --range `\(text)`: use FROM:TO, FROM:end or FROM:TO-or-end, in seconds, e.g. 60:90, 60:end, 60:90-or-end")
    let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 2, let from = Double(parts[0]), from.isFinite else { throw bad }
    if parts[1] == "end" { return AskedRange(from: from, end: .fileEnd) }
    if parts[1].hasSuffix("-or-end") {
        guard let to = Double(parts[1].dropLast("-or-end".count)), to.isFinite else { throw bad }
        return AskedRange(from: from, end: .atMost(to))
    }
    guard let to = Double(parts[1]), to.isFinite else { throw bad }
    return AskedRange(from: from, end: .at(to))
}

func parse(_ arguments: [String]) throws -> Command {
    var args = arguments
    if args.isEmpty { throw UsageError(message: "no arguments; see `verbatim --help`") }
    if args == ["--help"] || args == ["-h"] { return .help }
    var subcommand: String?
    if args[0] == "models" || args[0] == "download" { subcommand = args.removeFirst() }

    var file: String?
    var engine: Engine?
    var language: String?
    var ranges: [AskedRange] = []
    var wordsFile: String?
    var given: Set<String> = []
    var allowed = ["--engine", "--language"]
    if subcommand == nil { allowed += ["--range", "--words"] }

    var i = 0
    func value(for option: String) throws -> String {
        i += 1
        guard i < args.count else { throw UsageError(message: "option `\(option)` needs a value") }
        return args[i]
    }
    while i < args.count {
        let arg = args[i]
        if arg.hasPrefix("-"), arg != "-" {
            // `--engine=parakeet` and `-e`: the value is a separate argument, options start with two dashes
            let name = arg.split(separator: "=", maxSplits: 1).first.map(String.init) ?? arg
            if arg.hasPrefix("--"), name != arg, allowed.contains(name) {
                throw UsageError(message: "`\(arg)`: give the value as a separate argument, as in `\(name) \(arg.dropFirst(name.count + 1))`")
            }
            guard arg.hasPrefix("--"), allowed.contains(arg) else {
                let dashed = arg.hasPrefix("--") ? arg : "-" + arg
                let hint = suggestion(for: dashed, in: allowed)
                let known = ["--range", "--words"].contains(arg) ? " (not for `verbatim \(subcommand ?? "")`)" : ""
                let single = arg.hasPrefix("--") ? "" : " (options start with two dashes)"
                throw UsageError(message: "unknown option `\(arg)`\(single)\(known)\(hint)")
            }
            if arg != "--range", given.contains(arg) {
                throw UsageError(message: "option `\(arg)` is given twice; give it once")
            }
            given.insert(arg)
            switch arg {
            case "--engine": engine = try parseEngine(try value(for: arg))
            case "--language": language = try value(for: arg)
            case "--range": ranges.append(try parseRange(try value(for: arg)))
            default: wordsFile = try value(for: arg)
            }
        } else if subcommand == nil, file == nil {
            file = arg
        } else {
            throw UsageError(message: "unexpected argument `\(arg)`; see `verbatim --help`")
        }
        i += 1
    }
    let lang = language ?? "de"
    switch subcommand {
    case "models": return .models(engine: engine, language: lang)
    case "download":
        guard let engine else { throw UsageError(message: "`verbatim download` needs --engine <engine>") }
        return .download(engine: engine, language: lang)
    default:
        guard let file else { throw UsageError(message: "no audio file given; see `verbatim --help`") }
        guard let engine else { throw UsageError(message: "--engine <engine> is required (parakeet, whisper, apple-speech, apple-dictation)") }
        return .transcribe(file: file, engine: engine, language: lang, ranges: ranges, wordsFile: wordsFile)
    }
}
