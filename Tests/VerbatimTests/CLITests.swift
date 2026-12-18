import Foundation
import Testing
@testable import Verbatim

/// Runs the built `verbatim` tool as a person would.
struct Run { var status: Int32; var out: String; var err: String; var signalled = false }

/// `environment` is added to the tool's; `sandbox` is a sandbox-exec profile the tool runs under.
func verbatim(_ arguments: [String], environment: [String: String] = [:], sandbox: String? = nil) throws -> Run {
    let p = Process()
    let tool = TestPaths.cli
    #expect(FileManager.default.isExecutableFile(atPath: tool.path), "\(tool.path) is missing: build the tests with `swift build --build-tests` (the test target depends on VerbatimCLI)")
    if let sandbox {
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        p.arguments = ["-p", sandbox, tool.path] + arguments
    } else {
        p.executableURL = tool
        p.arguments = arguments
    }
    p.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    try p.run()
    // both pipes are drained at the same time: a tool that fills one while the other is waited on would block
    nonisolated(unsafe) var o = Data(), e = Data()
    let group = DispatchGroup()
    for (pipe, isOut) in [(out, true), (err, false)] {
        group.enter()
        DispatchQueue.global().async {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if isOut { o = data } else { e = data }
            group.leave()
        }
    }
    group.wait()
    p.waitUntilExit()
    // a crash (SIGTRAP, SIGILL) must never pass for an expected exit code
    #expect(p.terminationReason == .exit, "\(arguments) ended by signal \(p.terminationStatus): \(String(decoding: e, as: UTF8.self))")
    return Run(status: p.terminationStatus, out: String(decoding: o, as: UTF8.self), err: String(decoding: e, as: UTF8.self),
               signalled: p.terminationReason == .uncaughtSignal)
}

let schema: [String: Any] = {
    guard let data = try? Data(contentsOf: TestPaths.root.appendingPathComponent("spec/files/CLI output (Verbatim).schema.json")),
          let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { fatalError("spec/files/CLI output (Verbatim).schema.json can't be read") }
    return json
}()

@Suite(.serialized) struct CLITests {
    @Test(arguments: ["parakeet", "whisper", "apple-speech", "apple-dictation"])
    func outputValidatesAgainstTheSchema(engine: String) throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let r = try verbatim([url.path, "--engine", engine, "--range", "2:4.5", "--range", "0:end", "--range", "1:99-or-end"])
        #expect(r.status == 0, "\(r.err)")
        let json = try JSONSerialization.jsonObject(with: Data(r.out.utf8))
        #expect(JSONSchema.validate(json, against: schema).isEmpty, "\(JSONSchema.validate(json, against: schema))")
        let doc = try #require(json as? [String: Any])
        #expect(doc["engine"] as? String == engine && doc["language"] as? String == "de")
        let transcripts = try #require(doc["transcripts"] as? [[String: Any]])
        #expect(transcripts.count == 3)
        #expect(transcripts[0]["range"] as? [String: Double] == ["from": 2, "to": 4.5])
    }

    @Test func wholeFileHasNullRange() throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let r = try verbatim([url.path, "--engine", "parakeet"])
        let doc = try #require(JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [String: Any])
        #expect(JSONSchema.validate(doc, against: schema).isEmpty)
        let transcripts = try #require(doc["transcripts"] as? [[String: Any]])
        #expect(transcripts.first?["range"] is NSNull)
    }

    @Test func wordListFile() throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let words = TestAudio.directory.appendingPathComponent("words.txt")
        try "Zorblaxon\n\nQuindelfratz\n".write(to: words, atomically: true, encoding: .utf8)
        for engine in ["parakeet", "whisper", "apple-dictation"] {
            let r = try verbatim([url.path, "--engine", engine, "--words", words.path])
            #expect(r.status == 0 && !r.out.lowercased().contains("zorblaxon"), "\(engine): \(r.err)")
        }
        let refused = try verbatim([url.path, "--engine", "apple-speech", "--words", words.path])
        #expect(refused.status == 4 && refused.out.isEmpty && refused.err.hasPrefix("verbatim: "))
    }

    @Test func exitCodesAndNoHalfOutput() throws {
        let url = try TestAudio.speech(sentence, name: "sentence")
        let cases: [([String], Int32)] = [
            ([url.path, "--engine", "parakeet", "--range", "0:9999"], 2),     // range_invalid
            ([url.path, "--engine", "parakeet", "--range", "x"], 2),
            ([url.path, "--engine", "parakeet", "--bogus"], 2),
            ([url.path], 2),
            ([url.path, "--engine", "parakete"], 2),
            ([url.path, "-e", "parakeet"], 2),                                 // single dash is no option, not a file
            ([url.path, "-engine", "parakeet"], 2),
            (["-x", "--engine", "parakeet"], 2),                               // was taken as the file: exit 5
            ([url.path, "--engine=parakeet"], 2),
            ([url.path, "--engine", "parakeet", "--engine", "whisper"], 2),     // a repeat is no silent override
            ([url.path, "--engine", "parakeet", "--language", "de", "--language", "en"], 2),
            ([url.path, "--engine", "parakeet", "--words", "a", "--words", "b"], 2),
            (["/nonexistent.wav", "--engine", "parakeet"], 5),
            ([url.path, "--engine", "parakeet", "--language", "xx"], 4),
            ([url.path, "--engine", "apple-speech", "--language", "xx-XX"], 4),
        ]
        for (arguments, code) in cases {
            let r = try verbatim(arguments)
            #expect(r.status == code, "\(arguments): got \(r.status): \(r.err)")
            #expect(r.out.isEmpty, "\(arguments) wrote to stdout")
            #expect(r.err.hasPrefix("verbatim: ") && r.err.split(separator: "\n").count == 1, "\(arguments): \(r.err)")
        }
        #expect(try verbatim([url.path, "--engine", "parakete"]).err.contains("did you mean `parakeet`"))
        #expect(try verbatim([url.path, "-engine", "parakeet"]).err.contains("did you mean `--engine`"))
        #expect(try verbatim([url.path, "--engine=parakeet"]).err.contains("`--engine parakeet`"))
        #expect(try verbatim([url.path, "--engine", "parakeet", "--engine", "whisper"]).err.contains("given twice"))
        // a second --range is a second range
        #expect(try verbatim([url.path, "--engine", "parakeet", "--range", "0:1", "--range", "1:2"]).status == 0)
        #expect(try verbatim([url.path, "--engine", "whisper", "--langauge", "de"]).err.contains("did you mean `--language`"))
    }

    @Test func modelsSaysUnsupportedForALanguageAnAppleEngineDoesNotList() throws {
        let r = try verbatim(["models", "--language", "xx-XX"])
        #expect(r.status == 0, "\(r.err)")
        #expect(r.out == "parakeet\tpresent\nwhisper\tpresent\napple-speech\tunsupported\napple-dictation\tunsupported\n")
    }

    @Test func modelsListsOneLinePerEngineAndNeverDownloads() throws {
        let r = try verbatim(["models"])
        #expect(r.status == 0)
        let lines = r.out.split(separator: "\n").map(String.init)
        #expect(lines.count == 4)
        for (line, engine) in zip(lines, Engine.allCases) { #expect(line == "\(engine.rawValue)\tpresent", "\(line)") }
        #expect(try verbatim(["models", "--engine", "whisper"]).out == "whisper\tpresent\n")
        #expect(try verbatim(["models", "--engine", "apple-dictation", "--language", "de-DE"]).out == "apple-dictation\tpresent\n")
    }

    @Test func downloadOfPresentModelsSucceedsQuickly() throws {
        // every model is present, and the network is denied: a download that wanted the network would fail
        let present = try verbatim(["models"]).out
        try #require(present == "parakeet\tpresent\nwhisper\tpresent\napple-speech\tpresent\napple-dictation\tpresent\n", "\(present)")
        for engine in ["parakeet", "whisper", "apple-speech", "apple-dictation"] {
            let r = try verbatim(["download", "--engine", engine], sandbox: MissingModelTests.denyNetwork)
            #expect(r.status == 0, "\(engine): \(r.err)")
        }
        #expect(try verbatim(["download"]).status == 2)
    }

    @Test func helpExplainsTheToolOnStdoutWithExit0() throws {
        for arguments in [["--help"], ["-h"], ["models", "--help"], ["download", "--help"], ["download", "-h"]] {
            let r = try verbatim(arguments)
            #expect(r.status == 0 && r.err.isEmpty && !r.out.isEmpty, "\(arguments): \(r.err)")
        }
        let general = try verbatim(["--help"]).out
        for needed in ["audio into words with start and end times", "offline", "wav, aiff, caf, m4a (AAC), flac", "any sample rate", "refused as unreadable audio (exit 5)",
                       "--engine", "--language", "default de", "--range", "--words", "parakeet", "whisper", "apple-speech",
                       "apple-dictation", "no word list", "FROM:TO-or-end", "60:90", "one term per line",
                       "JSON document on stdout", "seconds from the start of the file", "one line on stderr",
                       "exit codes", "never downloaded unasked", "verbatim models", "verbatim download", "examples"] {
            #expect(general.contains(needed), "help lacks `\(needed)`")
        }
        // the worked example: the JSON under the call is a document of the output schema, for that call
        let lines = general.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let open = try #require(lines.firstIndex { $0 == "  {" })
        let close = try #require(lines.firstIndex { $0 == "  }" })
        let example = try JSONSerialization.jsonObject(with: Data(lines[open...close].joined(separator: "\n").utf8))
        #expect(JSONSchema.validate(example, against: schema).isEmpty, "\(JSONSchema.validate(example, against: schema))")
        let shown = try #require(example as? [String: Any])
        let transcripts = try #require(shown["transcripts"] as? [[String: Any]])
        #expect(transcripts.count == 1 && transcripts[0]["range"] as? [String: Double] == ["from": 60, "to": 90])
        #expect((transcripts[0]["wordTimings"] as? [[String: Any]])?.count == 2)
        #expect(lines[..<open].contains("  verbatim talk.m4a --engine parakeet --range 60:90"))
        #expect(try verbatim(["models", "--help"]).out.contains("never downloads"))
        #expect(try verbatim(["download", "--help"]).out.contains("only command that uses the network"))
        // the version is the spec's
        let spec = try String(contentsOf: TestPaths.root.appendingPathComponent("spec/files/Spec (Verbatim).allium"), encoding: .utf8)
        let line = try #require(spec.split(separator: "\n").first { $0.hasPrefix("-- version: ") })
        #expect(try verbatim(["--version"]).out == "\(line.dropFirst("-- version: ".count))\n")
    }

    /// The help lists exactly the formats this test reads: German speech from `say`, converted by `afconvert`.
    @Test func helpListsExactlyTheFormatsThatAreRead() throws {
        let source = try TestAudio.speech(sentence, name: "sentence")
        let candidates: [(ext: String, file: String, data: String)] = [
            ("wav", "WAVE", "LEI16@22050"), ("aiff", "AIFF", "BEI16@22050"), ("caf", "caff", "LEI16@22050"),
            ("m4a", "m4af", "aac"), ("mp3", "MPG3", ".mp3"), ("flac", "flac", "flac"),
        ]
        let duration = try AudioReader.duration(of: source)
        var read: [String] = [], notRead: [String] = []
        for c in candidates {
            let out = TestAudio.directory.appendingPathComponent("format.\(c.ext)")
            try? FileManager.default.removeItem(at: out)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
            p.arguments = ["-f", c.file, "-d", c.data, source.path, out.path]
            p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0, let d = try? AudioReader.duration(of: out), abs(d - duration) < 0.3,
                  let samples = try? AudioReader.read(out), !samples.isEmpty else { notRead.append(c.ext); continue }
            let r = try verbatim([out.path, "--engine", "parakeet"])
            #expect(r.status == 0 && r.out.lowercased().contains("spracherkennung"), "\(c.ext): \(r.err)")
            read.append(c.ext)
        }
        let help = try verbatim(["--help"]).out
        let line = help.split(separator: "\n").first { $0.hasPrefix("files:") }.map(String.init) ?? ""
        for ext in read { #expect(line.contains(ext), "help doesn't list \(ext), which is read") }
        for ext in notRead { #expect(!line.contains(ext), "help lists \(ext), which no test reads (afconvert or AVAudioFile refused it)") }
        // anything else is unreadable_audio
        let text = TestAudio.directory.appendingPathComponent("not-audio.wav")
        try "this is not audio".write(to: text, atomically: true, encoding: .utf8)
        #expect(try verbatim([text.path, "--engine", "parakeet"]).status == 5)
    }

    @Test func infoPlistIsEmbedded() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/otool")
        p.arguments = ["-s", "__TEXT", "__info_plist", TestPaths.cli.path]
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        #expect(text.contains("Contents of (__TEXT,__info_plist) section") && text.split(separator: "\n").count > 3)
    }
}
