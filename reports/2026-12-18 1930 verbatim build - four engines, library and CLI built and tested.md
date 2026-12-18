---
type: report
description: "Verbatim 0.1.0 is built: library in four products and the verbatim tool transcribe files, ranges and buffers with Parakeet, Whisper and both Apple engines; word lists, download, cancel and parity with FluidAudio's CLI pass 46 tests."
created: 2026-12-18T19:30:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 71db0241e6f51fb6ca7ecba2a1aee1b944c7806f
agent: claude/claude-sonnet-5-5
---

# Result

Verbatim 0.1.0 transcribes files (whole or ranges) and buffers with Parakeet, Whisper, SpeechTranscriber and DictationTranscriber, as a Swift package in four products plus the `verbatim` command line tool; `make test` runs 46 tests green on this Mac.

What works (plan in `tasks/plan.md`, all eleven tasks done, one commit each):

- Library: `Verbatim` (types, `VerbatimError`, `AudioReader`, `Recognizer` protocol), `VerbatimParakeet`, `VerbatimWhisper`, `VerbatimApple`. Models load once from the shared caches, never download; checks read only.
- Yardstick: Parakeet gives the same word sequence and times within 10 ms as `fluidaudiocli` 0.18.3 built from the pinned checkout (test `ParityTests`, 3.7 min file). 33 min 54 s of audio take 4.9 s with Parakeet (release build), so two hours take well under a minute. Many 0.1 s calls on one recognizer do not reload.
- Ranges work with all four engines; times count from the file's start. Invalid ranges refuse the whole call.
- Word lists: Parakeet (CTC boosting), Whisper (prompt), DictationTranscriber (contextual strings); SpeechTranscriber refuses them. A test with invented terms finds none in the output for any engine.
- Command line: `verbatim <file> --engine …`, `models`, `download`; strict options with suggestions; JSON validated against the schema in tests for all four engines; exit codes 0/1/2/3/4/5/6; nothing on stdout on error; Info.plist embedded.
- Measured (README): SpeechTranscriber 23.6 s and DictationTranscriber 27.8 s on the 34 min file; both finish. Answers the spec's open question (DictationTranscriber suits long audio, when fed in 30 s pieces).
- Not done: the manual check on a real two-hour recording (spec: stays manual); a real model download (would re-download models already present; tests check only that downloads of present models are no-ops and that `check` reads only). The Apple German assets for DictationTranscriber were installed via `probe/assets` as the spec asks.
- Where: `Sources/`, `Tests/VerbatimTests/`, `README.md` (Entscheidungen, Measurements, Findings), `probe/` (`README.md` lines per item).

# Spec proposals

## Parakeet word list: not "default weights" (required)
- Where: rule Load, "FluidAudio's vocabulary boosting with the CTC 110m model and its default weights".
- Proposal: say "cbw -2, other values FluidAudio's defaults".
- Reason: with the defaults the Testing rule "a word list adds no terms that weren't said" fails: "sehr schön." became the listed invented term "Zorblaxon." (CTC-vs-CTC multi-word replacement). cbw 0 and -1 still do it, -3 stops real boosts ("Strobo-Robo" stays), -2 is the loosest value that passes both. Promise beats the decided means (Decision rules, order 1 over 3).

## Name the CLI product differently from the library product
- Where: Delivery ("`make install` puts the command line tool `verbatim`"), Platform.
- Proposal: say the package's executable product is `VerbatimCLI` and `make install` installs it as `verbatim`.
- Reason: SwiftPM product `verbatim` and library product `Verbatim` collide on a case-insensitive file system (error "Could not find target named 'verbatim-product'"); the target directories collide too.

## Say that Whisper's word list is limited to 111 prompt tokens and costs a second decode
- Where: rule Load (whisper word list).
- Proposal: name the limit (WhisperKit 1.1.1: half of 224 context tokens minus one = 111) and that a list needs a second decode for word times.
- Reason: WhisperKit 1.1.1 computes wrong word times when a prompt is set (every word at the window's end). Verbatim decodes with the prompt for the text and without for the times and aligns the two; cost is double decode time for Whisper with a word list. Simpler if the spec accepts Whisper word lists without word times, or drops Whisper from word lists until WhisperKit fixes it.

## Order of Failure for an unsupported Apple language
- Where: TranscribeRefused (model_missing before language_unsupported), Check, Download.
- Proposal: say a language the engine doesn't list is language_unsupported before the assets are looked at.
- Reason: `model_missing` for such a language tells the caller to download assets that cannot be installed.

## Say that Apple engines need a language with a region, or how "de" resolves
- Where: Commands (`--language` defaults to `de`), Apple engines.
- Proposal: say a tag without region takes the engine's locale for that language (system region, then de-DE, then first by name).
- Reason: SpeechTranscriber and DictationTranscriber list `de-DE`, `de-AT`, `de-CH`, not `de`.

## Feed the Apple analyzer in pieces
- Where: rule TranscribeFile ("each engine's own handling of long audio is used where it has one").
- Proposal: note that the Apple analyzer has none: given 34 min as one buffer it returned 528 of about 5600 words, silently. Verbatim feeds 30 s pieces.
- Reason: a silent loss is what Failure forbids; a test covers it (`aLongBufferLosesNoWords`).

# Questions

None.

# Worth checking

- Whole file with a Parakeet word list is read as samples, not through FluidAudio's disk-backed path, because boosting needs the audio; for a 2 h file that is about 460 MB of floats. The Yardstick's two-hour run has no word list.
- Buffers below 0.5 s are padded with silence for Parakeet (FluidAudio throws below that); words after the real end are dropped.
- `Transcript.language` is the tag as asked ("de"), also where the Apple engine used `de-DE`.
- WhisperKit's default model-cache folder and tokenizer files (`models/openai/whisper-large-v3`) count as part of Whisper's "present" state, so a load never needs the network; its bundles count only with `coremldata.bin` and `weights`.
- `make clean` leaves `.build/checkouts` and `.build/repositories` (fetched sources) so a rebuild needs no network, and removes the build products and `build/`.
- FluidAudio's stderr log mirroring is switched off by the command line tool only (`ParakeetModels.silenceConsoleLog()`); a library caller keeps FluidAudio's default.
- The tests of the CLI run `.build/debug/VerbatimCLI`; `make test` builds it first.
