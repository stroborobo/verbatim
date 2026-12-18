# Implementation Plan: Verbatim

## Overview
Swift package (four library products plus the `verbatim` CLI) that turns audio
into timed words with Parakeet, Whisper, Apple SpeechTranscriber and
DictationTranscriber. Spec snapshot: source commit 71db0241 (`spec/`).

## Architecture Decisions
- Targets: `Verbatim` (types, `VerbatimError`, audio reading/range handling,
  `Recognizer` protocol, no engine deps), `VerbatimParakeet`, `VerbatimWhisper`,
  `VerbatimApple`; each engine module exposes a `…Recognizer` actor plus static
  `check(language:)` / `download(language:progress:)`. `verbatim` executable links all.
  The shared module cannot name engines, so the CLI maps engine name to module.
- Audio: all engines get mono 16 kHz Float from one reader (`AudioReader`), so
  ranges, durations ("as decoded") and times behave the same everywhere.
  Range = read that part only, add `range.from` to every time.
- Buffers shorter than an engine's minimum are padded with silence; words
  starting after the real end are dropped (spec: builder's choice).
- Parakeet words: copy of FluidAudio CLI's `WordTimingMerger` (spec). Long files
  go through `AsrManager.transcribe(url)` (disk-backed path the CLI uses).
- Tests: swift-testing/XCTest in `Tests/`, audio from `say -v Anna`; missing
  model = test failure naming `verbatim download`. CLI JSON validated against the
  schema file by a small validator in the tests (no dependency).
- Entry point: `main()` in `Sources/VerbatimCLI/main.swift`, called once at the end.
- Test-first for every task: probe code only reaches Sources via a failing test.

## Task List
### Phase 1: Foundation
- [x] T1 Package skeleton, core types, errors, range validation/resolve (pure, unit tests)
- [x] T2 AudioReader: file → 16 kHz mono floats, whole/range, duration as decoded; unreadable_audio
### Checkpoint A: `swift build` + core tests green
### Phase 2: Engines (one vertical slice each: check, load, buffer, file/range)
- [x] T3 Parakeet (merger, short-buffer padding, language, check)
- [x] T4 Whisper
- [x] T5 Apple SpeechTranscriber + DictationTranscriber (assets, per-language warm-up)
### Checkpoint B: all four engines transcribe a `say` sentence and a range; many short buffers don't reload
### Phase 3: Features
- [x] T6 Word lists (parakeet boosting, whisper prompt + limit, dictation contextual strings, speech refused) + no-invented-terms test
- [x] T7 Download (all engines, progress, no partial) and check
- [x] T8 Cancellation
### Phase 4: CLI
- [x] T9 CLI: arguments (strict), transcribe JSON, models, download, exit codes, Info.plist, schema test, `make install`
### Phase 5: Yardstick
- [x] T10 Parity test vs fluidaudiocli built from pinned checkout; long-file measurements (30 min) into README
- [x] T11 README, `make test`/`clean`, report

## Risks
| Risk | Impact | Mitigation |
|---|---|---|
| Whisper cold load 154 s (estimate) | Med | warm-up at Load; measure warm |
| DictationTranscriber de assets missing | Med | install via AssetInventory (spec says builder does) |
| fluidaudiocli build slow | Med | build once into build/, cache |
| Parity ±10 ms | High | same merger, same file path |

## Open Questions
None blocking; see report.
