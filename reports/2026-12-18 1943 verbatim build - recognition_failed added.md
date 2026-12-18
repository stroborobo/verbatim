---
type: report
description: "An error an engine throws during a transcription now says recognition_failed (exit 1) with the engine's message and a next step; load_failed stays for Load."
created: 2026-12-18T19:43:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 326d9d029c14b8b218926814ec78c227ee3d106d
agent: claude/claude-sonnet-5-5
---

# Result

An error an engine throws during a transcription now says `recognition_failed` (exit 1) with the engine's message and a next step; `load_failed` stays for Load.

Follow-up run to `reports/2026-12-18 1945 verbatim build - review findings fixed, load never downloads.md`, on spec snapshot 326d9d02. `make test` passes (55 tests in 13 suites).

- New `VerbatimError.recognitionFailed(engine:detail:)`; `Recognizer.guarded` wraps untyped engine errors in it (cancellation still maps to `cancelled`); CLI exit 1. Tests: `FailureTests` (a recognizer throwing a plain error), `RangeTests.everyFailureSaysWhatToDo`.
- "Load never downloads, also not for an incomplete bundle": already as built (`ModelHub.offlineMode` during Load, the bundle case is `load_failed` saying to delete the files and download again); no code change.
- README decisions updated.

# Spec proposals

None.

# Questions

None.

# Worth checking

- The `recognition_failed` message says to try again and to report it if it persists; the spec asks only for "a next step".
