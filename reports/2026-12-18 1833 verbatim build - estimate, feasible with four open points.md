---
type: report
description: "Estimate: the four engines can be driven as the spec says; found a word-merge parity trap, a short-buffer error in Parakeet, and missing German DictationTranscriber assets."
created: 2026-12-18T18:33:00+01:00
via: autoforge
project: verbatim
operation: estimate
spec-commit: 2efcbb56fa12bde15174f25b7e5fecc5b3006240
agent: claude/claude-sonnet-5-5
---

# Result

Tried FluidAudio 0.18.3, WhisperKit 1.1.1 and the Apple speech framework together in one package on a generated German sentence; the build is feasible as specified.

Lives in `probe/engines/` (one line per finding in `probe/README.md`). Seen:

- Both dependencies build together under Swift 6.4, language mode 5, in about 25 s.
- Parakeet loads from the shared cache with no network (`AsrModels.load(from: defaultCacheDirectory)`), file and sample transcription work, `language: .german` is accepted.
- Whisper loads from the shared cache folder with `download: false`; the remembered default base `~/Documents/huggingface` is correct (the model folder is there). Word timestamps work. First load took 154 s (debug build, not measured again warm); the Yardstick says nothing about load time, but the README measurement should include a cold and a warm load.
- SpeechTranscriber de-DE works with per-word times (`audioTimeRange`).
- DictationTranscriber de-DE: assets are not installed on this Mac (status `supported`). The spec says only the two caches were checked; I did not download.
- Not tried: the 2-hour parity run, vocabulary boosting, Apple word lists, cancellation, the embedded Info.plist.

# Spec proposals

## Say which word merger defines parity
- Where: Yardstick (parity with `fluidaudiocli`), TranscribeFile.
- Proposal: name that the words are built the way FluidAudio's CLI does it (its internal `WordTimingMerger`: new word at a token with leading whitespace, confidence averaged), to be copied into Verbatim, not the library's public `buildWordTimings`.
- Reason: the two differ (boundary markers, dropped `<blank>` tokens, no confidence). Using the public one risks different words or times from the CLI.

## Short buffers: say they are padded
- Where: TranscribeBuffer.
- Proposal: state that Verbatim pads a buffer to the engine's minimum with silence, and drops words that start after the buffer's end.
- Reason: Parakeet throws `invalidAudioData` for 0, 800 and 1600 samples (0.5 s works), so "gives no words, not an error" needs this; padding is my reading of how to meet it (see Worth checking).

# Questions

## German DictationTranscriber assets are missing
From: Platform, Yardstick ("four recognizers"), Testing. `AssetInventory.status` says `supported`, not `installed`, for de-DE; SpeechTranscriber is installed.
- [ ] A: Bo installs the German dictation assets before the build (tests then run on all four).
- [ ] B: Tests for apple_dictation skip loudly until installed; the build does not download them.

## Whisper confidence
From: CLI output schema, `confidence`. WhisperKit gives a probability per word; SpeechTranscriber gives none in the runs I looked at.
- [ ] A: Whisper: WhisperKit's word probability as is; Apple: absent. Parakeet: average over tokens like the CLI.
- [ ] B: Another rule per engine (the README says how).

# Worth checking

- Repo hygiene: added `.build/` to `.gitignore` and `rm -rf probe/engines/.build probe/out` to `make clean` (the rules require clean to remove probe build output).
- Reading, not decided by the spec: a range for Parakeet is read as samples from the file and the range start added to every time; the spec's "same path as the CLI" only holds for whole files (long ones go through FluidAudio's disk-backed chunking).
- Speculative: Whisper's first-load time (154 s) may be a debug-build or first-compile effect; the spec's "warm-up at Load" covers it either way.
