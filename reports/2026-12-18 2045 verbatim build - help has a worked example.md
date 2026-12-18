---
type: report
description: "verbatim --help ends with a worked example: a call with a --range and the JSON it prints, two words long."
created: 2026-12-18T20:45:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 1fec3ef39d338bd4243c11f290627f932742fe52
agent: claude/claude-sonnet-5-5
---

# Result

`verbatim --help` ends with a worked example: the call `verbatim talk.m4a --engine parakeet --range 60:90` and, right below it, the JSON it prints, shortened to two words.

Follow-up run to `reports/2026-12-18 2034 verbatim build - open review items done.md`. `make test` passes: 73 tests in 18 suites. Version is 0.1.3.

- The JSON comes from the tool's own `document(...)` encoder, fed with sample values (`Help.swift`, `workedExampleOutput`), so it can't drift from the real output. The values are exactly representable (60.25, 0.75), so the numbers print short.
- Test (`helpExplainsTheToolOnStdoutWithExit0`): it cuts the JSON out of the help, validates it against `CLI output (Verbatim).schema.json`, and checks it matches the call (one transcript, range 60 to 90, two words) and that the call line precedes it.
- Output stays one JSON document at the end; nothing else changed. README updated.

# Spec proposals

None.

# Questions

None.

# Worth checking

- The example's call is a Parakeet one with confidence on both words; the help text says engines without a confidence leave it out. The example doesn't show a call without `--range` (`"range": null`); the text says it in words.
