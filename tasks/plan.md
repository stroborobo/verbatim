# Implementation Plan: Verbatim, fix run after the build review

## Overview
Snapshot 37d704cd (spec/) plus the review findings of the session that started this run. The earlier plan
(11 tasks, all done) is replaced; its work is in git history.

## Architecture Decisions
- New `VerbatimError.loadFailed(engine, detail)`: a present model that fails to load, or any untyped engine
  error during a call (wrapped in `Recognizer.guarded`); description says what to do next; CLI exit 1.
- `modelMissing` carries an optional `language`, so the Apple download hint reads `--language <tag>`.
- `verbatim models` collects all lines, prints after every check ran; `unsupported` for an Apple language
  the engine doesn't list; exit 0.
- Whisper: tokenizer from the cache (`ModelUtilities.loadTokenizer`, no network) before the model loads; the
  word-list limit is checked there.
- Tests that need a missing model run the CLI with `CFFIXED_USER_HOME` pointing to an empty folder (models are
  looked up below the home folder); a download-failure test additionally runs under `sandbox-exec` with the
  network denied, after proving the sandbox blocks the network.

## Task List
- [ ] F1 load_failed + wrapping of engine errors (findings 1, 9) incl. tests
- [ ] F2 Apple download hint with --language (2); order of language_unsupported/model_missing tests (11)
- [ ] F3 `models`: collect, unsupported, exit 0 (3)
- [ ] F4 Whisper limit before load (5); verify no download in Whisper/CTC load paths (unverified items)
- [ ] F5 Arguments: single-dash, `--opt=value`, repeats (7)
- [ ] F6 Tests: parity explicit failure (6), CLI exit 3 and 6, SIGINT 130 (8), cancel Whisper/Apple (11); stale comment (10)
- [ ] F7 README, report

## Risks
| Risk | Impact | Mitigation |
|---|---|---|
| A test downloads models | High | temp home + network-denied sandbox, proven first |

## Open Questions
None.
