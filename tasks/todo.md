# Tasks
Acceptance and verification per task: see plan.md. Verification for all: `make test` (focused: `swift test --filter <Name>`) and `swift build`.

- [ ] T1 core types/errors/ranges — AC: valid/resolve per spec rules incl. at, file_end, at_most; Failure descriptions say what to do
- [ ] T2 AudioReader — AC: any format/rate → 16k mono; range read; duration=frames/rate; unreadable → unreadable_audio
- [ ] Checkpoint A
- [ ] T3 Parakeet — AC: say-sentence words; range times from file start; 0.1 s buffer no error; no reload across calls
- [ ] T4 Whisper — same AC
- [ ] T5 Apple (both) — same AC; missing language assets → model_missing
- [ ] Checkpoint B
- [ ] T6 Word lists — AC: speech+words → words_unsupported; too long Whisper list refused; invented terms never appear
- [ ] T7 Download/check — AC: check never downloads; download fetches only missing
- [ ] T8 Cancellation — AC: cancelled task throws cancelled, recognizer still works
- [ ] T9 CLI — AC: JSON validates against schema; exit codes; strict options; stdout empty on error
- [ ] T10 Parity + long-file measurement
- [ ] T11 README, Makefile, report
