import Verbatim
import VerbatimApple

func main() async {
    for engine in [Engine.appleSpeech, .appleDictation] {
        do {
            print(engine.rawValue, "before:", try await AppleModels.check(engine, language: "de-DE"))
            try await AppleModels.download(engine, language: "de-DE") { p in print("  \(Int(p.fraction * 100)) % \(p.message)") }
            print(engine.rawValue, "after:", try await AppleModels.check(engine, language: "de-DE"))
        } catch { print(engine.rawValue, "error:", error) }
    }
}
await main()
