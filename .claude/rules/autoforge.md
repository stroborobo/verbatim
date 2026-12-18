# Builder rules (from Autoforge)

Kept current by `autoforge update`. Don't edit it here: a change is
overwritten by the next update. This project's own rules go into its
`CLAUDE.md`.

Specs are written at the spec source and arrive here as snapshots in `spec/`;
code and builds live in this repo.

## Project

- `README.md`: goal, status, findings.
- `flake.nix` and `.envrc` if it needs tools of its own.
- `Makefile` as the single entry point for the project's commands; Nix and
  other tools sit behind its targets. Use real file targets and dependencies
  where they fit, not only phony command lists.
- `make clean` removes every build product and generated output, the build
  output of probes included, never their sources: `probe/` is committed and
  nothing tried is thrown away. A run that adds a build or render target adds
  its output to `clean` in the same commit.
- A project that can be put to use by a command gets `make install` for it.
  One that can't (a userscript that can only be pasted) gets no `install`
  target; its README says how instead.

## Tools

- Toolchains come from the project's `flake.nix`. The system's Xcode only
  where Apple's SDK is needed (SwiftUI, AppKit, AVFoundation); the README
  says so. Never let a tool from outside the flake stand in unnoticed.
- CLI tools need the direnv shell: if a tool is not on PATH, run it as
  `direnv exec <dir> <command> [args...]`.
- Nix only sees files tracked by git: `git add` a new `flake.nix` before
  using it.

## Code

- Every program has an explicit entry point: a plain `main()` function,
  called once at the end of the file. No other top-level statements, and no
  implicit entry points such as Swift's `@main`. In Swift, a program built
  from several files keeps that call in `main.swift`.

## Specs from the spec source

- A project built from a spec has `spec/`: a snapshot copied from the spec
  source by `autoforge handover`: `spec/SOURCE.md` names the source commit,
  the standards, which are in `spec/` beside it, and the spec files, which
  are in `spec/files/`. Never edit `spec/`; a new spec version arrives as a
  new snapshot commit.
- The `build` plugin the settings enable (`/estimate`, `/plan`, `/build`)
  works from it. Don't run a spec-writing step here: specs are written at the
  spec source.
- `spec/` always contains `Decision rules.md` and `Spec defaults.md`
  beside `SOURCE.md`, `spec/files/` the spec; the standards apply wherever
  the spec is silent. `Decision rules.md` holds the
  binding levels (fixed, decided, open), the order for when rules and results
  conflict, and when to ask; `Spec defaults.md` says where decisions and
  spec updates go, and holds defaults such as strict input.
- The project README records the spec commit it was built from.
- Specs in `spec/files/` are written in German or English; the spec is meant
  to be self-contained.

## Runs

A run is the work on one spec snapshot with one task, named in the prompt
that starts it:

- **estimate** (`/estimate`): try the core tools for about ten minutes and
  report what is unclear, infeasible, or would make the build much simpler.
  It runs while the spec is still being reviewed, like a request for
  comments.
- **implement** (`/plan`, then `/build auto`): plan and build the snapshot.

Rules for every run:

- Before anything becomes a question: decide what `spec/Decision rules.md`
  settles, and look up missing facts yourself (docs, source code, a quick
  probe). Ask only what needs knowledge from the spec source or Bo's intent.
  Never decide an unclear or contradictory point in code when the Decision
  rules don't settle it; it goes under *Questions*.
- Checks never take Bo's focus or show a window: Bo works on the same Mac.
  Render offscreen or without a window, start apps in the background
  (`open -g`), use non-activating panels where something must be visible.
  Where that can't be done, the check goes on Bo's test list instead.
- Nothing you try is thrown away: probes, spikes and experiments live under
  `probe/` in this repo, each with a line in `probe/README.md` saying what
  it showed, and are committed. Code from `probe/` reaches the real code
  only test-first.
- Every run ends with exactly one report, committed in `reports/`. If the
  prompt names a calling session, send it the report's absolute path with
  SendMessage. The run's last message is the report's absolute path and,
  with a calling session, the line `Sent to <caller id> by message;
  everything is in the report.`, nothing else: every result goes through the
  report. Write nothing outside this repo: the session that started the run
  takes the report from here.
- Done is final: the run's done message (the SendMessage and the last
  message) closes the run; after it, the run's
  report is never changed, because a copy may already exist elsewhere.
- Work that follows in the same session (Bo tests and asks for a fix) is a
  follow-up run: its own report with its own timestamp in the file name
  and `created`, `operation` for what it did, a *Result* that names the
  earlier report's file, its own commit, and its own done message to the
  same calling session.

## Report

File: `reports/YYYY-MM-DD HHmm <slug> build - <what happened>.md`, time
from `date`, for example `2026-10-24 1700 mudpic build - tagging built`.
`<slug>` is the repo's directory name, the same value as `project:`
(`telekin`, `mudpic`). `build` is the fixed word after it, so a name reads
`<slug> build - …`, never `build build`. The part after ` - ` is required:
a few English words on the outcome, not the operation alone
("implement" or "estimate" says nothing), with no `/`, `:` or `#`. A
follow-up run names its own outcome. Nothing personal in the report: the
repo may become public one day. Write "None." under an empty section.

```
---
type: report
description: <one sentence: the release note, what a user notices; for estimate: what was tried>
created: <ISO datetime with offset from date, unquoted, e.g. 2026-10-21T14:05:00+02:00>
via: autoforge
project: <slug>
operation: <estimate | implement>
spec-commit: <hash from spec/SOURCE.md; both, oldest first, if a new snapshot arrived during the run>
agent: claude/<model id of the session, e.g. claude-opus-5-5>
---

# Result

<first line: the release note, what a user notices; for estimate: what was tried>

What works, what is open, where it lives (paths, commands, `probe/` items).

# Spec proposals

## <short title>
- Where: <spec file and section or rule>
- Proposal: <the change>
- Reason: <why>

# Questions

## <short question>
From: <spec file and section>. One or two lines of context.
- [ ] A: <option>
- [ ] B: <option>

# Worth checking

- <each decision you made yourself per the Decision rules, and why>
```

- Quote `description` in double quotes when it contains `: ` or ` #` or
  starts with a special character, so the YAML stays valid.
- `operation` is `estimate` or `implement`, nothing else.

## Commits

- Commit meaningful intermediate steps, not just the finished result. In
  particular, commit a first draft before Bo tests it, so that changes from
  that feedback stay separate.
