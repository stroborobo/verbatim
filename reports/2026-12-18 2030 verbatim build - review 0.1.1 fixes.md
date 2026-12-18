---
type: report
description: "Calls on one recognizer run one at a time, Parakeet word lists are taken as written, Apple cleans up on every error, alignment no longer needs gigabytes, and the tests check what they claim."
created: 2026-12-18T20:30:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 851d06ad4678cab1386d5f4c4b0913c2469e3630
agent: claude/claude-sonnet-5-5
---

# Result

Calls on one recognizer now run one at a time, Parakeet word lists are taken as written, Apple cleans up on every error, word alignment no longer needs gigabytes, and the tests check what they claim; about half of the review's maintainability items and the 2-hour measurements are left (list below).

Follow-up run to `reports/2026-12-18 1957 verbatim build - help lists tested formats.md`, on spec snapshot 851d06ad (version 0.1.1). `make test` passes: 68 tests in 17 suites. Commits: `git log 3090e1a..`.

Done, by the review's numbers:

- **A1, A2** Parakeet: the word list is built in memory as `CustomVocabularyTerm`s (CTC tokenizer from the cache), no list file: `C#`, `Note: x`, `# x` are taken as written (test `listedTermsWithListSyntaxAreTakenAsTheyAre`; a term with no CTC tokens is `words_unsupported`). `ModelHub.offlineMode` is behind `ModelAccess`: loads share it, downloads share it, a load and a download never overlap (test `loadsAndDownloadsNeverOverlap`). The 2-loads-under-sandbox form of the test was not written; the gate is tested directly.
- **A3** a short whole file (under FluidAudio's minimum) now takes the padded-samples path like its range (test; I did not run it against the old code).
- **A4** `normalized` clamps start at 0 and, for a whole file, the end at the file's duration; test `wordsAreClampedIntoTheFile`.
- **A5** failed buffer allocation or a converter `.error` without an NSError is an error now (AudioReader: `unreadable_audio`; Apple: `recognition_failed`), no silent truncation.
- **A6** one mapping, `VerbatimError.from(_:wrap:)`, for download, load and call errors in all engines: cancellation (task or engine) is always `cancelled`.
- **A7** Apple: analyzer `cancelAndFinishNow` on every error path; the collector is cancelled with the caller (`withTaskCancellationHandler`).
- **A8** partly: a non-Apple engine given to `AppleRecognizer.load` is `load_failed`, and "no audio format" / "unknown module" are `load_failed`, no longer `model_missing` (exit 3). An `AppleEngine` type was not added (see below).
- **A9** help text and code now say Ctrl-C ends the tool by the signal, also during a download; `exitCode(for: .cancelled)` stays 1 only for library cancellation.
- **A10** `CallQueue` (new, `Sources/Verbatim/CallQueue.swift`): one call at a time per recognizer, in order; a waiting call that is cancelled leaves the line. Tests: queue order and cancel, two concurrent calls on Parakeet and Whisper give the words of sequential ones.
- **B1** `requireModel` is `try #require` now; the download tests require their cache folders to exist and that no progress was reported; the CLI download test runs under the deny-network sandbox after `models` shows everything present. **B2** the CLI helper fails a run that ended by a signal. **B3** `expectFailure` matches the case. **B4** the boosted term must appear (and not without the list). **B5** the "do not reload" test is a time bound on 20 calls (3 s). **B6** snapshots now include CTC 110m and the Whisper tokenizer folder. **B8** fixtures: written to a temp file and renamed, name plus a stable hash of text, no shared `long.wav`. **B9** one `TestPaths`; the helper fails loudly when the binary is missing (the test target depends on `VerbatimCLI`, so `swift build --build-tests` builds it). **B10** test: whole-file words equal a `0:end` range's, times within 0.1 s. **B11** both pipes are drained concurrently.
- **C1** `alignWords` uses Swift's Myers `difference`; 20 000 words with changes align in milliseconds (test), the old table needed about 3 GB. **C2** the CTC spotter runs only when `hasCTCRescoringCandidates` says so. **C4** file reading happens off the recognizer's actor. **C5** AudioReader reuses its input buffer. **C6** Apple: locale, format and install check are cached per language tag (a missing asset is looked up again), warm-up keyed by the resolved locale, one converter per call, none when the formats match, pieces converted just before they are fed.
- **D2** helpers in core: `engineMessage` (keeps NSError domain and code), `VerbatimError.from`, `primaryLanguage`, `Defaults.warmUpSamples`, `spreadWords`. **D3** `boostingWeight` and `termWeight` named with their reason; Help interpolates `WhisperRecognizer.maxPromptTokens`; the version is checked against the spec's `-- version:` line (0.1.1). **D5** Parakeet download progress names each model. **D6** `verbatim` checks the language before a model loads (Whisper first load takes minutes). **D11** Makefile comment on the FluidAudio checkout; `probe/out/` in `.gitignore`. **D13** README no longer states a test count.

# Spec proposals

None.

# Questions

None.

# Worth checking

Not done, with the reason:

- **C3** (disk-backed Parakeet with a word list, per-segment rescoring, 2-hour measurement): not started; it is a design change plus a 2 h measurement run, and the Yardstick's 2 h check stays manual. With a word list a whole file is still read into memory.
- **C7** Whisper VAD / concurrent decode measurement: not run.
- **A8** `AppleEngine` type: the public `load(_ engine: Engine)` stays; a wrong engine is now a typed `load_failed`, not unrepresentable.
- **D1** (`package` access, hiding `recognize` from the public surface), **D4** (Whisper identity struct, tokenizer download without a pipeline), **D7** (CLI small items), **D8** (dead bits), **D9** (throwaway consumer, `unsafeFlags` check), **D10** (strict concurrency): not done; each touches the public API or needs a separate experiment. D9 matters most: `unsafeFlags` makes the package unusable as a versioned dependency; the README still describes adding it by path or git URL.
- **D12** delete `probe/engines` and `probe/assets`: not done: the project rules say nothing tried is thrown away, and probes stay committed.
- **B7** force unwraps in tests: only those in the touched helpers were replaced.
- A1's test for two concurrent loads under the sandbox, and the failing-before runs for A3: not written/run.
- `minTermLength` 3 in FluidAudio's vocabulary context still silently skips terms shorter than three characters; not changed.
- `Task.sleep` polling (50 ms) in `ModelAccess`, marked `TODO(perf)`.
