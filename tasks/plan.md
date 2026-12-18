# Implementation Plan: Verbatim, run 0.1.2 (the items the 0.1.1 run left open)

## Overview
Snapshot f48cdfa2 (only the version changed). Everything the 0.1.1 report listed as not done, except the 2 h
measurement (Bo: 5 and 10 min are enough) and D12 (probes stay).

## Architecture Decisions
- Parakeet with a word list: FluidAudio's disk-backed decode, then CTC rescoring per ~60 s segment.
- `Recognizer` public (transcribe only); `RecognizerEngine` and the helpers `package`.
- `AppleEngine` type for the Apple modules; `WhisperKitLayout` marks the WhisperKit 1.1.1 internals.

## Task List
- [x] 1 C3 per-segment rescoring, measured at 5 and 10 min; border test
- [x] 2 C7 Whisper VAD measured (probe/vad), not adopted
- [x] 3 A8 AppleEngine, D1 package access, D4 WhisperKitLayout, D7/D8 small items
- [x] 4 D9 consumer package, D10 strict concurrency
- [x] 5 B7 force unwraps, A1 concurrent-load test, minimum term length
- [x] 6 README, report
