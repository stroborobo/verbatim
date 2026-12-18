---
type: report
description: "The repo has an ISC LICENSE and a README License section for dependencies and downloaded models; a check for files that shouldn't go public found two things to look at."
created: 2026-12-18T21:47:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 7ff5ce6ba28f583e1bf6167a4ce1d34b2797fb61
agent: claude/claude-sonnet-5-5
---

# Result

The repo has an ISC `LICENSE` (copy of diva's, `Copyright (c) 2026 Bo`) and a README "License" section; nothing was pushed and no remote was added.

Follow-up run to `reports/2026-12-18 2130 verbatim build - install target removed.md`; no spec change, version stays 0.1.5, no code changed, so no tests were run. Commit `2b6f956`.

- **Dependencies** (from the checkouts' LICENSE files): FluidAudio Apache-2.0, WhisperKit MIT, swift-argument-parser Apache-2.0. These are all of `Package.resolved`.
- **Models** (from the model cards, read through the Hugging Face API): Parakeet TDT 0.6b v3 Core ML (FluidInference) CC-BY-4.0, Parakeet CTC 110m Core ML CC-BY-4.0, whisperkit-coreml (the large-v3-turbo folder) MIT, openai/whisper-large-v3 tokenizer files Apache-2.0. The README says no model is in the repo and that CC-BY needs attribution on redistribution.
- **Not found**: Apple's speech assets have no separate license; the README says they come with macOS under Apple's software license (stated as such, not quoted). Also not checked: the license of the original `nvidia/parakeet-ctc-110m` (the API said unauthorised; the Core ML card says CC-BY-4.0).

# Spec proposals

None.

# Questions

None.

# Worth checking

Public-repo check (82 tracked files; `build/`, `.build/`, `probe/out/` and `.DS_Store` are ignored; no audio, secrets or built files tracked):

- `.claude/settings.json` holds the absolute path `/Users/bo/src/stroborobo/agent-skills` (the plugin marketplace). Harmless but personal; it is an Autoforge part (hash in `.autoforge.json`), so I left it.
- Every commit is authored `Bo <bo@kbct.de>`: the address becomes public with the history.
- `spec/`, `reports/`, `tasks/`, `probe/`, `CLAUDE.md`, `.claude/`, `.autoforge.json` are process files; kept as asked. Reports contain no personal data beyond the above.
