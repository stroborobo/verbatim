---
type: report
description: "verbatim --help, models --help, download --help and --version explain the tool, its files, options, engines, ranges, word list, output, errors and exit codes."
created: 2026-12-18T19:50:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: adc0b3f0faa8dc33266f6c77d3f50e4686bad603
agent: claude/claude-sonnet-5-5
---

# Result

`verbatim --help` (and `-h`), `verbatim models --help`, `verbatim download --help` and `verbatim --version` now print what the spec's Help guarantee lists, to stdout with exit 0.

Follow-up run to `reports/2026-12-18 1943 verbatim build - recognition_failed added.md`, on spec snapshot adc0b3f0. `make test` passes. The texts live in `Sources/VerbatimCLI/Help.swift`; test `CLITests.helpExplainsTheToolOnStdoutWithExit0` checks that every item of the guarantee appears (sentence, file formats, options with defaults, engines with word-list support, range forms with examples, word-list format, output, errors, exit codes, no unasked download, examples) and that all forms exit 0 with nothing on stderr. No new option, format or behaviour.

# Spec proposals

## Name the version
- Where: surface CommandLine, guarantee Help.
- Proposal: say which version `--version` prints.
- Reason: the spec says it prints "the version" without a number; built as `0.1.0`, the snapshot's version.

# Questions

None.

# Worth checking

- `--version` prints `0.1.0` (constant in `Help.swift`, to be bumped by hand); decided because the package has no other version source.
- The help is written by hand, so it can drift from the tool; the test pins the key phrases only.
