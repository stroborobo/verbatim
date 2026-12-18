// Whisper large-v3-turbo on one file: default chunking vs `chunkingStrategy: .vad`, wall time and word differences.
// usage: vad <audio file> ; prints one line per mode and the first differences.
import Foundation
import WhisperKit

func main() async throws {
    let file = CommandLine.arguments[1]
    let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("huggingface")
    let folder = base.appendingPathComponent("models/argmaxinc/whisperkit-coreml/openai_whisper-large-v3-v20240930_turbo_632MB")
    let pipe = try await WhisperKit(WhisperKitConfig(downloadBase: base, modelFolder: folder.path, tokenizerFolder: base, verbose: false, download: false))
    var results: [(String, [(String, Float, Float)])] = []
    for (name, strategy) in [("default", ChunkingStrategy.none), ("vad", .vad)] {
        let t0 = Date()
        let r = try await pipe.transcribe(audioPath: file, decodeOptions: DecodingOptions(language: "de", detectLanguage: false, skipSpecialTokens: true, wordTimestamps: true, chunkingStrategy: strategy))
        let words = r.flatMap(\.allWords).map { ($0.word.trimmingCharacters(in: .whitespaces), $0.start, $0.end) }
        print("\(name): \(String(format: "%.1f", Date().timeIntervalSince(t0))) s, \(words.count) words")
        results.append((name, words))
    }
    let a = results[0].1, b = results[1].1
    let diff = b.map(\.0).difference(from: a.map(\.0))
    print("word differences (Myers): \(diff.count)")
    var shifts: [Float] = []
    for (x, y) in zip(a, b) where x.0 == y.0 { shifts.append(abs(x.1 - y.1)) }
    shifts.sort()
    if !shifts.isEmpty { print("start-time shift of equal words: median \(shifts[shifts.count / 2]) s, p95 \(shifts[shifts.count * 95 / 100]) s, max \(shifts.last!) s") }
}
try await main()
