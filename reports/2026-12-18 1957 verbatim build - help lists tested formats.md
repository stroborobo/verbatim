---
type: report
description: "The help lists the audio formats a test actually reads (wav, aiff, caf, m4a, flac) and says other files are refused as unreadable audio; mp3 is not listed."
created: 2026-12-18T19:57:00+01:00
via: autoforge
project: verbatim
operation: implement
spec-commit: 41e3fe2205b950a97bb9e1b543caff5bd4070168
agent: claude/claude-sonnet-5-5
---

# Result

The help lists the audio formats a test actually reads (wav, aiff, caf, m4a with AAC, flac) and says any other file is refused as unreadable audio (exit 5); mp3 is not listed.

Follow-up run to `reports/2026-12-18 1950 verbatim build - cli help added.md` (that report is final; this one covers the addition to it), on spec snapshot 41e3fe22. `make test` passes.

- Test `CLITests.helpListsExactlyTheFormatsThatAreRead`: German speech from `say`, converted by `afconvert` into wav, aiff, caf, m4a (AAC), mp3, flac; each result that `afconvert` produces and `AVAudioFile`/`AudioReader` reads (duration within 0.3 s of the source) is also transcribed through the tool (Parakeet, finds "Spracherkennung"). The test then checks that the help's `files:` line names exactly the formats that were read and none that were not. A text file named `.wav` gives exit 5.
- Result on this Mac: wav, aiff, caf, m4a, flac read; mp3 not (macOS's `afconvert` has no MP3 encoder, so no mp3 test file can be made here), hence mp3 is not in the help.

# Spec proposals

## mp3 cannot be tested here
- Where: surface CommandLine, guarantee Help.
- Proposal: drop mp3 from the list of formats the test generates, or name a source for an mp3 test file.
- Reason: `afconvert -f MPG3` fails ("ExtAudioFileSetProperty 'cfmt' failed"); macOS decodes mp3 but doesn't encode it. The help therefore doesn't promise mp3, although the tool may well read an mp3 file.

# Questions

None.

# Worth checking

- The help's formats come from this Mac's macOS; on another macOS version the test may find a different set and fail until the help line is updated (it fails loudly, by design).
