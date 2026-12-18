---
type: report
description: "A present model that fails to load now says load_failed (exit 1) instead of model_missing; models, options and Whisper's word-list limit follow the new spec; no load path can download."
created: 2026-12-18T19:45:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 37d704cd57f411205f70c3001c159276b1dfc3eb
agent: claude/claude-sonnet-5-5
---

# Result

A present model that fails to load now says `load_failed` (exit 1) instead of `model_missing`; `verbatim models`, the option parsing and Whisper's word-list limit follow the new spec; no load path can download.

Follow-up run to `reports/2026-12-18 1930 verbatim build - four engines, library and CLI built and tested.md`, on spec snapshot 37d704cd. `make test` passes: 55 tests in 13 suites. Each task is its own commit (`git log e976428..`).

Review findings, by the numbers of the review:

1. `load_failed`: new `VerbatimError.loadFailed(engine:detail:)`; Parakeet and Whisper load wrap every error after `check()` in it, with the engine's message and the next step; CLI exit 1. `model_missing` now means only that a model is absent.
2. The `model_missing` hint of the Apple engines names `--language <tag>` (the tag as asked); test `FailureTests`.
3. `verbatim models` runs every check, then prints; an Apple engine that doesn't list the language prints `unsupported`; exit 0 (test with `--language xx-XX`).
4. The Whisper tokenizer stays part of the Whisper model (`check` and `download` as before).
5. Whisper's 111-token limit is checked before the model loads: the tokenizer comes from the local cache via `ModelUtilities.loadTokenizer` (no network, since `check` made sure the files are there). Test: the refusal takes under 2 s (a warm load alone takes 3 s).
6. `ParityTests` records an issue and returns when `build/fluidaudiocli` is missing.
7. Single-dash options (`-e`, `-engine`, also as the first argument, which used to be taken as the file: exit 5), `--engine=parakeet` (suggests `--engine parakeet`) and a repeated `--engine`/`--language`/`--words` are usage errors (exit 2); `-engine` suggests `--engine`. `--range` may still repeat.
8. Ctrl-C: nothing to change. A test sends SIGINT to a running transcription: the process ends by the signal (shell status 130), stdout is empty.
9. Untyped errors from FluidAudio, WhisperKit and CoreML during a call are wrapped in `loadFailed` by `Recognizer.guarded` (cancellation still maps to `cancelled`); the CLI's last-resort catch says the error is not one verbatim knows. Tested with a recognizer that throws a plain error.
10. The stale "default weights" comment at `Parakeet.swift` is fixed.
11. Test gaps closed: CLI exit 3 (Parakeet, Whisper, also with a word list: model_missing comes before anything about the list) and exit 6 (download with the network denied, nothing left that `check` accepts); language_unsupported before model_missing for both Apple engines, buffer and file; cancel for Whisper and the two Apple engines.

The two unverified items:

- **Parakeet** could download during Load: `CustomVocabularyContext.loadWithCtcTokens` goes through `CtcModels.downloadAndLoad`, whose `load` downloads whatever FluidAudio's own readiness check (`ModelCache.incompleteFiles`, stricter than `CtcModels.modelsExist`, which `check` uses) finds incomplete. Fix: `ParakeetRecognizer.load` sets `ModelHub.offlineMode = true` while it loads (restored after), so such a case is an error reported as `load_failed`. Test `loadingNeedsNoNetwork` loads Parakeet with a word list under a sandbox that denies the network.
- **WhisperKit** with `modelFolder` set and `download: false` makes no network call (read in `WhisperKit.swift`: the download branch is not reached with a local folder; the tokenizer is found locally). Test `loadingNeedsNoNetwork` loads Whisper with a word list under the denying sandbox and succeeds.

How the missing-model tests work: the tool runs with `CFFIXED_USER_HOME` set to an empty folder (FluidAudio and WhisperKit look there for models), and the download tests run under `sandbox-exec` with `(deny network*)`, after a `curl` under the same profile has failed; if it doesn't fail, the test records an issue and does not run. Real model folders are never touched.

# Spec proposals

## Say what an engine error during a call is
- Where: `Spec (Verbatim).allium`, enum Failure and rule Load / the Transcribe rules (FailuresAreTyped).
- Proposal: either state that an error an engine throws during a call is reported as `load_failed` (as built), or add a Failure of its own (for example `recognition_failed`) with the same message and next step.
- Reason: the spec's Failure list has no case for it; `load_failed` is the closest, but its name says "load".

## Name the process-wide offline switch
- Where: rule Load, the part on downloads.
- Proposal: add a line that Load never downloads, also not for an incomplete bundle that `model_state` counts as present.
- Reason: FluidAudio decides "complete" more strictly than its public `modelsExist`; a half-written bundle is `present` for `check` but cannot be loaded offline (it becomes `load_failed`, and `download` doesn't repair it because it trusts `modelsExist`). A real repair path (delete the bundle, download again) is in the error message only.

# Questions

None.

# Worth checking

- An engine error during a call becomes `load_failed` (decision above; the spec has no better case). Could adopt: a separate Failure.
- `ModelHub.offlineMode` is process-wide and set during Parakeet's Load; a `download` running in the same process at the same moment would be refused. The command line never does both. Left as is; named in the README.
- A half-written Parakeet bundle that `check` accepts: Load fails with `load_failed` and says to delete the files and download again; `download` itself would not notice it (it uses `modelsExist`). Not changed, since `ModelCache` is internal to FluidAudio.
- An argument that starts with `-` (except a lone `-`) is always an option, so a file whose name starts with `-` needs a path like `./-x.wav`.
- The cancel tests use 100 ranges over a 70 s file and expect `cancelled` within 15 s; on a much slower Mac the time bound may need to grow.
- The SIGINT test runs a Whisper transcription of a 70 s file and interrupts after 3 s; on a machine where it finishes sooner, the test records that the tool ended early.
