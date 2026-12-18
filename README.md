# verbatim

Turns finished audio into words with start and end times, offline on the Mac, with a recognizer
you choose: Parakeet TDT v3 (FluidAudio 0.18.3), Whisper large-v3-turbo (WhisperKit 1.1.1),
Apple SpeechTranscriber, Apple DictationTranscriber. A Swift package (macOS 26, Apple silicon)
with four library products and the command line tool `verbatim`.

Built from spec snapshot `spec/`, source commit `7ff5ce6ba28f583e1bf6167a4ce1d34b2797fb61`
(first built from `71db0241e6f51fb6ca7ecba2a1aee1b944c7806f`; later runs brought it to newer snapshots).

## Status

All rules of the spec are implemented and tested (`make test`). Not done by hand: the
Yardstick's check on a real two-hour recording (stays manual, per the spec).

## Use

```
make build                        # builds the tool as build/verbatim; nothing installs it elsewhere
build/verbatim models                   # which models are present (never downloads)
build/verbatim download --engine whisper
build/verbatim talk.m4a --engine parakeet --range 60:90 --range 120:end --words terms.txt
```

Library: add the package by path or git URL and link only the products you need.

| product | holds |
|---|---|
| `Verbatim` | types, `VerbatimError`, `AudioReader`, the `Recognizer` protocol; no engine |
| `VerbatimParakeet` | `ParakeetRecognizer`, `ParakeetModels` |
| `VerbatimWhisper` | `WhisperRecognizer`, `WhisperModels` |
| `VerbatimApple` | `AppleRecognizer` (both Apple engines), `AppleModels` |

```swift
let r = try await ParakeetRecognizer.load(words: ["Stroborobo"])      // loads once, warms up
let t = try await r.transcribe(file: url, ranges: [AskedRange(from: 60, end: .atMost(90))], language: "de")
let b = try await r.transcribe(samples: samples16kMonoFloat, language: "de")   // times from the buffer's first sample
```

Times of a file always count from the file's start, also for a range; a buffer's from its first
sample (`Transcript.origin` says which). Cancelling the task cancels the call
(`VerbatimError.cancelled`) and leaves the recognizer loaded.

The command line tool's product is named `VerbatimCLI` in the package (a product `verbatim` collides
with the library product `Verbatim` on a case-insensitive file system); `make build` leaves it as
`build/verbatim`.

## Tests

`make test` runs everything on this Mac. Tests that need a model fail when it is missing (the
message names the `verbatim download` command); tests never download. The parity test needs
`build/fluidaudiocli`, which `make test` builds from the pinned FluidAudio checkout.

Tests of a missing model (exit 3) and of a failed download (exit 6) run the tool with
`CFFIXED_USER_HOME` pointing at an empty folder, so FluidAudio and WhisperKit look there for models; the
download test also runs under `sandbox-exec` with the network denied, after a `curl` under the same
profile has shown that the sandbox blocks the network (otherwise the test records an issue and doesn't run).

## Measurements (2026-12-18, M-series Mac, release build, generated German speech of 33 min 54 s)

| engine | time | words | note |
|---|---|---|---|
| Parakeet (whole file, FluidAudio's disk-backed path) | 4.9 s | 5628 | about 2 h in 18 s (extrapolated); Yardstick asks for at most a minute |
| SpeechTranscriber | 23.6 s | 5629 | finishes |
| DictationTranscriber | 27.8 s | 6162 | finishes; more words than the others (it splits numbers and compounds differently) |

Tool: `probe/measure`. Parity with FluidAudio's CLI on a generated 3.7 min file: same word
sequence, largest time difference within 10 ms (test `ParityTests`).
Whisper's first load compiles its CoreML models once (154 s in a debug build); later loads take a few seconds.

## Findings

- FluidAudio's CLI builds words with its own internal merger, not the public `buildWordTimings`;
  `Sources/VerbatimParakeet/Words.swift` copies it, which makes the parity hold.
- Parakeet throws below 0.5 s of audio; Verbatim pads with silence and drops words after the real end.
- Parakeet's vocabulary boosting with FluidAudio's default weights replaced a said phrase by a listed,
  unsaid term in the test ("sehr schön" became "Zorblaxon"); `cbw: -2` fixes that and still boosts a said term.
- WhisperKit 1.1.1 gives wrong word times when a prompt is set (every word at the window's end). With a
  word list Verbatim decodes twice: with the prompt for the text, without for the times, and aligns them.
- Whisper takes at most 111 prompt tokens in WhisperKit 1.1.1; a longer word list is refused at load,
  before the model loads: the tokenizer comes from the local cache (`ModelUtilities.loadTokenizer`).
- Load never downloads. Whisper: `WhisperKit(... modelFolder:, download: false)` uses the folder and the tokenizer
  from the cache (read in WhisperKit 1.1.1, and shown by a test that loads with the network denied).
  Parakeet: FluidAudio's `CustomVocabularyContext.loadWithCtcTokens` calls `CtcModels.downloadAndLoad`, which
  downloads what its own load-readiness check finds incomplete (stricter than `CtcModels.modelsExist`, which
  `check` uses). So `ParakeetRecognizer.load` switches `ModelHub.offlineMode` on while it loads: a
  half-written bundle becomes `load_failed`, never a download. `ModelHub.offlineMode` is process-wide, so
  `ModelAccess` (one actor) lets loads run side by side and downloads run side by side, but never a load and a
  download at the same time: the later one waits.
- A Parakeet word list is handed to FluidAudio as `CustomVocabularyTerm`s built in memory (CTC tokenizer from the
  cache), not as a list file: in a file `Note: x` is an alias line, `#` a comment, a first `{` JSON.
- One call at a time runs on a recognizer (`CallQueue`): an actor lets a second call in at every `await`, and
  WhisperKit's pipeline is a non-Sendable class that keeps state while it decodes.
- The Apple analyzer returns only about a tenth of the words when given half an hour as one buffer;
  Verbatim feeds it in pieces of 30 s.
- `AssetInventory.status` says `supported` for installed assets outside the process that installed them;
  `installedLocales` is system-wide, so the check uses that.
- FluidAudio mirrors its log to stderr; the command line tool switches that off so an error stays one line.

## Entscheidungen

Decisions on points the spec leaves open (Decision rules); "could adopt" = the spec may take it over.

- Package layout: a `Recognizer` protocol (an actor) in `Verbatim`; engine modules expose
  `…Recognizer.load` and `…Models.check/download`; the command line maps engine names to modules. Could adopt.
- The command line product is `VerbatimCLI`, installed as `verbatim` (case-insensitive file system).
- A language tag without a region for an Apple engine ("de", the command line's default) takes the
  engine's locale for that language: the system's region, then the language's own country (de-DE), then the first by name.
- An Apple language the engine doesn't list is `language_unsupported`, also in `check` and `download`
  (the spec's order would give `model_missing`, which a download cannot fix).
- Whisper's model counts as present with its tokenizer files (`models/openai/whisper-large-v3`); WhisperKit
  fetches them while loading, so a load would otherwise use the network.
- Parakeet word-list thresholds: `cbw: -2`, other values FluidAudio's defaults (see Findings); the spec now says so.
- `load_failed`: a model that is present but fails to load (word-list step, warm-up, CoreML, also a bundle
  FluidAudio finds incomplete) carries the engine's message and the next step (delete the model files and run
  `verbatim download` again). `recognition_failed`: any error FluidAudio, WhisperKit or CoreML throws during
  a transcription, with its message and what to do next. Both exit 1.
- `verbatim --help`, `models --help`, `download --help` and `--version` (prints the version of the spec snapshot, 0.1.5; a test compares it with the spec's `-- version:` line) are in `Sources/VerbatimCLI/Help.swift`. The help ends with a worked example: a call with a `--range` and the JSON it prints, two words long, produced by the tool's own encoder from sample values and checked against the output schema by a test.
- `verbatim models` runs every check, then prints; an Apple engine that doesn't list the language prints
  `unsupported`; exit 0.
- Options: a single dash, `--opt=value` and a repeated `--engine`/`--language`/`--words` are usage errors (exit 2).
  `--range` may repeat.
- Ctrl-C: the tool has no handler, the default action ends it by SIGINT (shell status 130) with nothing on stdout (tested).
- Buffers below an engine's minimum are padded with silence (the spec leaves how to the builder).
- A Parakeet word list is applied per segment: FluidAudio decodes the file on its disk-backed path, and the CTC
  rescoring then reads about 60 s of audio at a time (a segment ends at the first pause of 0.25 s after 60 s, at
  the latest at a word start after 90 s; a word never spans two segments). Memory no longer grows with the file
  (numbers under Measurements). The spotter sees a segment instead of the file, so a rescored term may differ at
  a place or two from the unsegmented result; no word is lost or doubled (test).
- Parakeet takes no word-list term shorter than 3 characters (FluidAudio would skip it silently):
  `words_unsupported`, drop the term or use another engine.
- Library surface: `Recognizer` (`engine`, `transcribe` for buffers and files) is public; the engines'
  hooks (`recognize`, `recognizeWholeFile`, the call queue) and the shared helpers are `package` access.
  `VerbatimApple` takes an `AppleEngine` (`.speech`, `.dictation`), so another engine can't be passed.
- The libraries build with Swift's complete strict concurrency checking (language mode 5 stays: FluidAudio and
  WhisperKit are not clean). `unsafeFlags` (the executable's Info.plist) don't stop the library products from
  being used as a versioned, path or `--package-path` dependency (`probe/consumer`).
- JSON numbers are written as the engines give them, without rounding.
- Real downloads are not tested (they would fetch models that are already there); tests check that
  `check` reads only and `download` of present models changes nothing.

## Measurements of the 0.1.2 run (generated German speech, 5 and 10 min, 3-term word list, release build, `/usr/bin/time -l`)

| | wall | peak RSS |
|---|---|---|
| Parakeet, word list, whole file read into memory (0.1.1), 5 min | 2.9 s | 176 MB |
| same, 10 min | 5.3 s | 221 MB |
| Parakeet, word list, per segment (0.1.2), 5 min | 3.4 s | 158 MB |
| same, 10 min | 5.4 s | 167 MB |
| Parakeet without a word list, 5 min / 10 min | 1.0 s / 1.7 s | 142 MB / 162 MB |

Growth from 5 to 10 min: +45 MB before, +9 MB after.

Whisper with `chunkingStrategy: .vad` (not adopted; `probe/vad`), 10 min: 31.8 s against 36.8 s (14 % faster), 26 of
1650 words differ, equal words start up to 0.26 s apart (median 0, 95th percentile 0.1 s).

## License

The code in this repository is under the [ISC License](LICENSE).

Dependencies (all in `Package.resolved`; the package builds against them, it contains none of their code):

| package | license |
|---|---|
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | Apache-2.0 |
| [WhisperKit](https://github.com/argmaxinc/WhisperKit) | MIT |
| [swift-argument-parser](https://github.com/apple/swift-argument-parser) | Apache-2.0 (a dependency of FluidAudio's own tools) |

Models: none is part of this repository. `verbatim download` fetches them at runtime into the tools' own
caches; each keeps its own license, so check it before you redistribute a model or build a product on one:

| model | used by | license (from its model card) |
|---|---|---|
| [FluidInference/parakeet-tdt-0.6b-v3-coreml](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml) (a Core ML conversion of [NVIDIA's Parakeet TDT 0.6b v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)) | `parakeet` | CC-BY-4.0 |
| [FluidInference/parakeet-ctc-110m-coreml](https://huggingface.co/FluidInference/parakeet-ctc-110m-coreml) | `parakeet` with `--words` | CC-BY-4.0 |
| [argmaxinc/whisperkit-coreml](https://huggingface.co/argmaxinc/whisperkit-coreml), folder `openai_whisper-large-v3-v20240930_turbo_632MB` (a Core ML conversion of OpenAI's Whisper large-v3-turbo) | `whisper` | MIT |
| [openai/whisper-large-v3](https://huggingface.co/openai/whisper-large-v3) (tokenizer files only) | `whisper` | Apache-2.0 |
| Apple's speech assets (SpeechTranscriber, DictationTranscriber), installed through the system | `apple-speech`, `apple-dictation` | no separate license found: they come with macOS and fall under Apple's software license for it |

The Parakeet models need an attribution to NVIDIA and FluidInference where you redistribute them (CC-BY-4.0).

## Probes

`probe/README.md`.
