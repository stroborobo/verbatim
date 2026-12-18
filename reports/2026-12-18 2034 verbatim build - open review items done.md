---
type: report
description: "A Parakeet word list no longer reads the whole file into memory, the library surface is smaller and typed, Parakeet refuses terms FluidAudio would drop, and the libraries build under complete strict concurrency."
created: 2026-12-18T20:34:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: f48cdfa28187f5bd5c1706d3001dc8025f230332
agent: claude/claude-sonnet-5-5
---

# Result

A Parakeet word list is now rescored per segment of about 60 s instead of from one in-memory copy of the file, Parakeet refuses terms under 3 characters instead of dropping them silently, and the public library surface is smaller and typed.

Follow-up run to `reports/2026-12-18 2030 verbatim build - review 0.1.1 fixes.md`, on spec snapshot f48cdfa2 (only the version changed to 0.1.2). `make test` passes: 73 tests in 18 suites. Commits: `git log b6e30af..`.

Items of your list:

1. **C3 done.** Measured on generated speech (`say -v Anna`, 5 and 10 min), 3-term word list, release build, `/usr/bin/time -l`:

   | | wall | peak RSS |
   |---|---|---|
   | before, 5 min | 2.9 s | 176 MB |
   | before, 10 min | 5.3 s | 221 MB |
   | after, 5 min | 3.4 s | 158 MB |
   | after, 10 min | 5.4 s | 167 MB |

   Growth from 5 to 10 min: +45 MB before, +9 MB after (not faster than linear). A segment ends at the first pause of 0.25 s or more after 60 s, at the latest at a word start after 90 s; a word never spans two segments (`segments(of:seconds:)`, unit tests). Test `boostingPerSegmentGivesTheWordsOfBoostingTheWholeFile` compares an 8 s segmentation with the unsegmented result on a 12-fold repeated sentence: same word count (none lost or doubled), at least 98 % equal words, times within 0.3 s. The words are not always identical: the CTC spotter sees a segment, so a rescored term can differ at a place or two (a false "Elbe" in one, a missed "Stroborobo" in the other). This is the cost of segmenting; I could not remove it.
2. **C7 measured, not adopted** (`probe/vad`): Whisper turbo on 10 min: 36.8 s default against 31.8 s with `chunkingStrategy: .vad` (14 % faster), 1650 words both, 26 word differences (1.6 %), start times of equal words differ by median 0 s, 95th percentile 0.1 s, max 0.26 s.
3. **A8 done**: `AppleEngine` (`.speech`, `.dictation`) in core; `AppleRecognizer.load`, `AppleModels.check/download/validate` take it. The CLI maps its four engines explicitly.
4. **D1 done**: `Recognizer` is public with `engine` and `transcribe` only (`transcribe(file:language:)` convenience included). `RecognizerEngine` (`queue`, `recognize`, `recognizeWholeFile`, `runSamples`, `runFile`, `guarded`, `normalized`), `CallQueue`, `alignWords`, `spreadWords`, `resolve`, `resolveAll`, `engineMessage`, `VerbatimError.from`, `primaryLanguage`, `Defaults.warmUpSamples`, `AudioReader.format` are `package`. Each engine's public type forwards `transcribe` to `runSamples`/`runFile` (two 3-line methods each).
5. **D4 done**: `WhisperKitLayout` holds variant, tokenizer variant, tokenizer repo and paths, marked as WhisperKit 1.1.1 internals. The tokenizer download uses `ModelUtilities.loadTokenizer`, the exact call WhisperKit's own `loadTokenizerIfNeeded` makes (read in its source; the pipeline only adds the model folder to the local search paths), so it fetches nothing more and no longer builds the full pipeline.
6. **D7, D8 done**: word-list read error kept with its cause; `Origin.fileStart.rawValue`; `Last` built on `Mutex`; `silenceEngineLogs()` in Engines.swift; `Engine.allCases` was already used. Dead bits: Apple `words` parameter of `module`, the two collector closures behind one `collector(of:)` (the two loops stay, their result types differ), Whisper's `promptTokens` var and static of the same name (prompt is a `let` now, the static is `tokens(for:)`), `first!`/`last!` in Parakeet. Splitting on any whitespace was already done in both engines in the 0.1.1 run.
7. **D9 checked, no fix needed**: a throwaway consumer package built against the repo as a git dependency with `from: "0.1.2"` (tagged local clone), as a path dependency (kept as `probe/consumer`), with library products only, and `swift build --package-path` from `/tmp` relinked the CLI with its Info.plist still embedded. SwiftPM only rejects `unsafeFlags` for targets the consumer builds; the CLI target isn't one. Comment added in Package.swift.
8. **D10 done**: `StrictConcurrency` on the three library targets plus the Apple one (`enableExperimentalFeature`, not an unsafe flag; language mode stays 5 because FluidAudio and WhisperKit aren't clean). It reported a few warnings (handler not `@Sendable`, unneeded `await`, an unused value, a key path in Apple's attribute scope); all fixed, build is warning-free.
9. **B7 done**: no `!`, `as!`, `try!` left in Tests or Sources (`#require`/`as?`).
10. **A1 partly**: new test `twoConcurrentLoadsStayOfflineUntilBothAreDone` (a sampler watches `ModelHub.offlineMode` while two loads run). It found a real flaw: the flag stayed on after loads. `ModelAccess` now puts the caller's previous value back when the last load/download ends. The deny-network sandbox form is not possible in the test process (a sandbox applies to a process; the test process can't enter one, and spawning the test runner inside it is fragile): the "load never downloads" property under a denied network stays covered by the CLI tests of earlier runs.
11. **minTermLength done**: a Parakeet term shorter than FluidAudio's 3 characters is `words_unsupported` at load, with the next step (drop it or use another engine); test `aTermShorterThanFluidAudiosMinimumIsRefused`. FluidAudio gives no way to lower the limit through its public API, so the refusal is the fix.

Also: the version printed by `--version` is 0.1.2 (test compares it with the spec's `-- version:` line); the "many short calls" test bound moved from 3 s to 5 s (it flaked at 3.7 s with the suites running in parallel); README updated (decisions, measurements).

# Spec proposals

## Parakeet word list is rescored per segment
- Where: the Parakeet word-list rule.
- Proposal: say that a word list is rescored per segment (about 60 s) and that the result may differ slightly from rescoring the whole file; and that Parakeet refuses terms shorter than 3 characters (`words_unsupported`).
- Reason: both are visible behaviour; the second is FluidAudio's own limit.

# Questions

None.

# Worth checking

- The CTC spotter's segment-vs-file difference above: acceptable for the memory gain? An alternative is a larger segment (the constant is `ParakeetRecognizer.load(words:segmentSeconds:)`'s default of 60).
- Not done: D12 (probes stay, per the repo rule), the 2 h run (per Bo), the deny-network form of the A1 test (reason above).
- 5 and 10 min with a 3-term list is a light word list; a long list makes the spotter's per-segment cost grow, not memory.
