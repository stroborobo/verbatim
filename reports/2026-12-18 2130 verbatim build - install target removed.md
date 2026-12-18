---
type: report
description: "make install is gone; make build leaves the tool at build/verbatim and nothing installs it elsewhere."
created: 2026-12-18T21:30:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 7ff5ce6ba28f583e1bf6167a4ce1d34b2797fb61
agent: claude/claude-sonnet-5-5
---

# Result

The `install` target is removed: `make build` leaves the tool at `build/verbatim`, and nothing installs it elsewhere.

Follow-up run to `reports/2026-12-18 2102 verbatim build - Pi review findings fixed.md`. Version 0.1.5.

- Makefile: `install` target, `PREFIX`/`DESTDIR` and the `.PHONY` entry removed; the comment on the product name says `make build` leaves it as `build/verbatim`. The `install` commands left are the Unix `install` copying into `build/`.
- README: use example runs `make build` and `build/verbatim ...`; the product-name note and the spec commit updated. No help text or code mentioned `make install` or `~/.local/bin`.
- Checked: `make build` works, `build/verbatim --version` prints 0.1.5, the help test passes. The full suite was not re-run (no code changed besides the version string).

# Spec proposals

None.

# Questions

None.

# Worth checking

- `make test` still builds `build/fluidaudiocli`; unchanged.
