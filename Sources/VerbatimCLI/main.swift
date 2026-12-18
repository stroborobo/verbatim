import Foundation
import Synchronization
import Verbatim

/// One term per line; empty lines ignored.
func readWords(_ path: String) throws -> [String] {
    let text: String
    do { text = try String(contentsOfFile: path, encoding: .utf8) } catch {
        throw UsageError(message: "cannot read the word list `\(path)` (\(engineMessage(error))); give a text file with one term per line")
    }
    return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

/// Remembers the last percentage shown, so a progress line is printed only when it changes.
final class Last: Sendable {
    private let value = Mutex(-1)
    func changed(to new: Int) -> Bool { value.withLock { old in defer { old = new }; return new != old } }
}

func run(_ command: Command) async throws {
    switch command {
    case let .help(topic):
        print(helpText(topic))
    case .version:
        print(version)
    case let .models(engine, language):
        // Every check runs before anything is printed: a failing check leaves no partial output.
        var lines: [String] = []
        for e in engine.map({ [$0] }) ?? Engine.allCases {
            let state: String
            do { state = try await check(e, language: language).rawValue }
            catch VerbatimError.languageUnsupported { state = "unsupported" } // an Apple engine that doesn't list the language
            lines.append("\(e.rawValue)\t\(state)")
        }
        print(lines.joined(separator: "\n"))
    case let .download(engine, language):
        let last = Last()
        try await download(engine, language: language) { p in
            let percent = Int(p.fraction * 100)
            guard last.changed(to: percent) else { return }
            FileHandle.standardError.write(Data("verbatim: \(p.message) \(percent) %\n".utf8))
        }
        FileHandle.standardError.write(Data("verbatim: \(engine.rawValue) is ready\n".utf8))
    case let .transcribe(file, engine, language, ranges, wordsFile):
        let url = URL(fileURLWithPath: file)
        // unreadable audio and invalid ranges fail before a model is loaded
        let duration = try AudioReader.duration(of: url)
        _ = try resolveAll(ranges, duration: duration)
        try await validate(engine, language: language)
        let words = try wordsFile.map(readWords) ?? []
        let recognizer = try await load(engine, words: words)
        let transcripts = try await recognizer.transcribe(file: url, ranges: ranges, language: language)
        // stdout gets the whole document or nothing
        FileHandle.standardOutput.write(try document(engine: engine, language: language, audioFile: file, duration: duration, transcripts: transcripts))
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
}

func main() async {
    silenceEngineLogs()
    do {
        let command = try parse(Array(CommandLine.arguments.dropFirst()))
        try await run(command)
    } catch let error as UsageError {
        fail(error.message, code: 2)
    } catch let error as VerbatimError {
        fail(error.description, code: exitCode(for: error))
    } catch {
        fail("unexpected error: \(error.localizedDescription); this is not a failure verbatim knows, please report it", code: 1)
    }
}

await main()
