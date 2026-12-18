import Foundation
import Verbatim

/// The JSON document of "CLI output (Verbatim).schema.json": field names as FluidAudio's CLI JSON.
func document(engine: Engine, language: String, audioFile: String, duration: Double, transcripts: [Transcript]) throws -> Data {
    let items: [[String: Any]] = transcripts.map { t in
        [
            "range": t.range.map { ["from": $0.from, "to": $0.to] as [String: Any] } ?? NSNull(),
            "wordTimings": t.words.map { w -> [String: Any] in
                var o: [String: Any] = ["word": w.text, "startTime": w.start, "endTime": w.end]
                if let c = w.confidence { o["confidence"] = min(max(c, 0), 1) }
                return o
            },
        ]
    }
    let root: [String: Any] = [
        "engine": engine.rawValue, "language": language, "audioFile": audioFile,
        "durationSeconds": duration, "timesFrom": Origin.fileStart.rawValue, "transcripts": items,
    ]
    return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
}

/// Exit codes of the spec: 0 ok, 2 usage / range_invalid, 3 model_missing, 4 words/language unsupported,
/// 5 unreadable_audio, 6 download_failed, 1 anything else. Ctrl-C never gets here: the tool ends by the signal,
/// so `cancelled` (a library cancellation) maps to 1 only for completeness.
func exitCode(for error: VerbatimError) -> Int32 {
    switch error {
    case .rangeInvalid: return 2
    case .modelMissing: return 3
    case .wordsUnsupported, .languageUnsupported: return 4
    case .unreadableAudio: return 5
    case .downloadFailed: return 6
    case .loadFailed, .recognitionFailed, .cancelled: return 1
    }
}

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data("verbatim: \(message.replacingOccurrences(of: "\n", with: " "))\n".utf8))
    exit(code)
}
