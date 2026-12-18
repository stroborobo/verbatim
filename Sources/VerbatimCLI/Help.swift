import Verbatim

/// Version printed by `verbatim --version`.
let version = "0.1.5"

enum HelpTopic: Equatable { case general, models, download }

/// Describes what the tool already does; nothing here promises more.
func helpText(_ topic: HelpTopic) -> String {
    switch topic {
    case .general: return generalHelp
    case .models: return modelsHelp
    case .download: return downloadHelp
    }
}

private let engineLines = """
engines:
  parakeet         Parakeet TDT v3 (FluidAudio); fast; takes a word list
  whisper          Whisper large-v3-turbo (WhisperKit); takes a word list (at most \(whisperPromptLimit) prompt tokens)
  apple-speech     Apple SpeechTranscriber; no word list
  apple-dictation  Apple DictationTranscriber; takes a word list
"""

private let generalHelp = """
verbatim turns finished audio into words with start and end times, offline on this Mac, with a
recognizer you choose.

usage:
  verbatim <file> --engine <engine> [--language <bcp47>] [--range <range>]... [--words <file>]
  verbatim models [--engine <engine>] [--language <bcp47>]
  verbatim download --engine <engine> [--language <bcp47>]
  verbatim --help | -h | --version
  verbatim models --help | download --help

files: audio files in these formats, which the tests read: wav, aiff, caf, m4a (AAC), flac; any sample rate
  and channel count. Any other file is refused as unreadable audio (exit 5).

options:
  --engine <engine>     which recognizer (required, see engines below)
  --language <bcp47>    language of the audio, default de; e.g. de, en, de-DE
  --range <range>       only this part of the file; may be given several times (see ranges)
  --words <file>        terms to favour, a text file with one term per line (empty lines are ignored)
  An option is given once (--range excepted), as `--option value`; options start with two dashes.

\(engineLines)

ranges (seconds from the file's start, decimals allowed):
  FROM:TO          exactly this part, e.g. 60:90; TO must lie inside the file
  FROM:end         from FROM to the end of the file, e.g. 120:end
  FROM:TO-or-end   to TO, or to the end if the file is shorter, e.g. 60:90-or-end
  With no --range the whole file is transcribed.

output: one JSON document on stdout, written when every transcription has finished: engine, language,
  audioFile, durationSeconds, and one transcript per --range (in the order given; one for the whole file
  without --range) with its range (null for the whole file) and wordTimings (word, startTime, endTime and,
  where the engine gives one, confidence). All times are seconds from the start of the file, also for a range.

errors: one line on stderr, `verbatim: ...`, saying what is wrong and what to do; nothing on stdout.
exit codes: 0 ok; 1 any other failure (a model that fails to load, an engine that fails while recognising);
  2 usage error (unknown option, bad value, invalid range); 3 model missing; 4 word list or language
  not supported by the engine; 5 audio unreadable; 6 download failed. Ctrl-C ends the tool by the signal (status 130 in a shell), nothing on stdout, also during a download.

models are never downloaded unasked: `verbatim models` lists which are present and `verbatim download`
fetches them. Run `verbatim models --help` or `verbatim download --help` for the details.

examples:
  verbatim talk.m4a --engine parakeet
  verbatim talk.m4a --engine whisper --language en --range 60:90 --range 120:end
  verbatim talk.m4a --engine apple-dictation --words terms.txt
  verbatim models

worked example, a call with a range and the JSON it prints (shortened to two words; a transcript's `range` is
null without --range; `confidence` is left out by engines that give none):

  verbatim talk.m4a --engine parakeet --range 60:90

\(workedExampleOutput)
"""

/// The output of the example call above: made by the tool's own encoder from sample values, so the help can't
/// drift from what the tool prints. Indented to sit under the call.
private let workedExampleOutput: String = {
    let words = [Word(text: "Guten", start: 60.25, end: 60.5, confidence: 0.75), Word(text: "Tag", start: 60.5, end: 60.75, confidence: 0.5)]
    let transcript = Transcript(engine: .parakeet, language: "de", origin: .fileStart, range: TimeRange(from: 60, to: 90), words: words)
    guard let data = try? document(engine: .parakeet, language: "de", audioFile: "talk.m4a", duration: 312.5, transcripts: [transcript]) else { return "" }
    return String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).map { "  " + $0 }.joined(separator: "\n")
}()

private let modelsHelp = """
verbatim models [--engine <engine>] [--language <bcp47>]

Shows which models are present. It only reads; it never downloads. One line per engine (or only the one
given): `<engine><TAB><state>`, where state is `present`, `missing`, or `unsupported` (an Apple engine
that doesn't list the language). The Apple engines' assets depend on the language (default de). The lines
are printed after every check ran; exit 0.

\(engineLines)

example:
  verbatim models --engine whisper
"""

private let downloadHelp = """
verbatim download --engine <engine> [--language <bcp47>]

Fetches the models of one engine (for the Apple engines, the assets of the language, default de) into the
shared model folders. This is the only command that uses the network; transcribing never downloads.
What is already present is left alone, so running it again changes nothing. Progress goes to stderr; exit 0
when the models are ready, 6 when the download failed, 1 when it was cancelled.

\(engineLines)

example:
  verbatim download --engine parakeet
"""
