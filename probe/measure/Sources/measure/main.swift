// Measures how long the engines take on a long generated file (README: Measurements).
// usage: measure <wav> <parakeet|apple-speech|apple-dictation> [timeout-seconds]
import Foundation
import Verbatim
import VerbatimApple
import VerbatimParakeet

func main() async {
    let args = CommandLine.arguments
    let url = URL(fileURLWithPath: args[1])
    let engine = args[2]
    let limit = args.count > 3 ? Double(args[3])! : 1800
    let duration = (try? AudioReader.duration(of: url)) ?? 0
    let clock = ContinuousClock()
    let work = Task { () -> String in
        let recognizer: any Recognizer = engine == "parakeet" ? try await ParakeetRecognizer.load()
            : try AppleRecognizer.load(engine == "apple-speech" ? .appleSpeech : .appleDictation)
        let start = clock.now
        let t = try await recognizer.transcribe(file: url, language: "de-DE")[0]
        let took = clock.now - start
        return "\(engine): audio \(Int(duration)) s, took \(took), words \(t.words.count), last word ends at \(t.words.last?.end ?? 0) s"
    }
    let timer = Task { try await Task.sleep(for: .seconds(limit)); work.cancel() }
    do { print(try await work.value) } catch { print("\(engine): audio \(Int(duration)) s, did not finish: \(error)") }
    timer.cancel()
}
await main()
