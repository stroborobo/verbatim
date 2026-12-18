---
type: report
description: "Six findings of the Pi review are fixed: Apple converter errors name the right engine, inserted words keep a length, checks run in the spec's order, an empty file says it has no audio, --help works anywhere, untimed Apple text is kept."
created: 2026-12-18T21:02:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 2b136cf35b0f6d63c7b51284bb8688b0f99562b3
agent: claude/claude-sonnet-5-5
---

# Result

All six confirmed findings of the Pi review are fixed, each with a test that failed before (checked by stashing the source changes: 13 failed expectations in 7 tests) and passes now.

Follow-up run to `reports/2026-12-18 2045 verbatim build - help has a worked example.md`. `make test`: 80 tests in 21 suites pass (one run took 319 s; the machine was busy, no test failed). Version 0.1.4.

1. **Converter errors** (Apple.swift): they are `AudioConversionError` now, which `guarded` turns into `recognition_failed` of the recognizer's own engine. Test: a mismatched converter throws that type.
2. **Inserted words** (Align.swift): a run that only inserts words takes the gap before the next kept word; with no gap, or at the end, 20 ms per word after the previous word. Never zero length. New package helper `placedBetween`. Tests: gap, touching words, end of list.
3. **Order of checks** (main.swift): audio readable, ranges, language, then the word-list file, then the model. Test: junk audio plus a missing word list exits 5.
4. **File without audio**: a range on a 0-frame file is `range_invalid` saying "the file has no audio (it lasts 0 s) ... leave out --range"; without a range it is still an empty transcript, exit 0. Test with a 0-frame wav.
5. **`--help` anywhere** (Arguments.swift): `--help` or `-h` anywhere prints the help of the call's command (`models`, `download`, else general), whatever else is given, exit 0. Test with four calls including invalid ones.
6. **Untimed Apple text** (Apple.swift `words(in:)`): a run without a time keeps its words, placed between the previous word's end and the next timed run's start (same helper as 2); whitespace-only runs are skipped. Test builds an `AttributedString` with a timed, an untimed and a timed run.

# Spec proposals

None.

# Questions

None.

# Worth checking

- Whether Apple ever sends an untimed run with text is still unknown; the placement is a guess at the span, the text is no longer lost.
- Finding 3 also moves the word-list read after the language check; a bad language with a missing word list now reports the language.
