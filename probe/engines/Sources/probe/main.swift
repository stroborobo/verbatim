import AVFoundation
import FluidAudio
import Foundation
import Speech
import WhisperKit

func read16k(_ url: URL, from: Double = 0, to: Double? = nil) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let sr = file.processingFormat.sampleRate
    file.framePosition = AVAudioFramePosition(from * sr)
    let end = to.map { AVAudioFramePosition($0 * sr) } ?? file.length
    let n = AVAudioFrameCount(end - file.framePosition)
    let inb = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: n)!
    try file.read(into: inb, frameCount: n)
    let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    let conv = AVAudioConverter(from: file.processingFormat, to: fmt)!
    let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(Double(n) * 16000 / sr) + 64)!
    var given = false
    conv.convert(to: out, error: nil) { _, st in
        if given { st.pointee = .noDataNow; return nil }; given = true; st.pointee = .haveData; return inb }
    return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
}

func main() async {
    let path = CommandLine.arguments[1]
    let url = URL(fileURLWithPath: path)
    let clock = ContinuousClock()
    do {
        // --- Parakeet
        let t0 = clock.now
        let mgr = AsrManager()
        // loadModels from cache dir, no download
        let dir = AsrModels.defaultCacheDirectory(for: .v3)
        print("parakeet dir exists:", AsrModels.modelsExist(at: dir, version: .v3), dir.path)
        let models = try await AsrModels.load(from: dir, version: .v3)
        try await mgr.loadModels(models)
        print("parakeet load", clock.now - t0)
        var st = TdtDecoderState.make(decoderLayers: await mgr.decoderLayerCount)
        let r = try await mgr.transcribe(url, decoderState: &st, language: .german)
        print("PK file:", r.text)
        for t in (r.tokenTimings ?? []).prefix(6) { print("  tok", t.token.debugDescription, t.startTime, t.endTime, t.confidence) }
        // range 1.0..3.0 as samples
        let s = try read16k(url, from: 1.0, to: 3.0)
        var st2 = TdtDecoderState.make(decoderLayers: await mgr.decoderLayerCount)
        let r2 = try await mgr.transcribe(s, decoderState: &st2, language: .german)
        print("PK range 1-3 (times from range start):", r2.text, r2.tokenTimings?.first.map { "\($0.startTime)" } ?? "")
        // tiny buffers
        for n in [0, 800, 1600, 8000] {
            var s3 = TdtDecoderState.make(decoderLayers: await mgr.decoderLayerCount)
            do { let x = try await mgr.transcribe([Float](repeating: 0, count: n), decoderState: &s3); print("PK \(n) samples ->", x.text.debugDescription) }
            catch { print("PK \(n) samples error:", error) }
        }
    } catch { print("parakeet error:", error) }
    do {
        // --- Whisper, local folder only, no download
        let t0 = clock.now
        let folder = NSString(string: "~/Documents/huggingface/models/argmaxinc/whisperkit-coreml/openai_whisper-large-v3-v20240930_turbo_632MB").expandingTildeInPath
        let pipe = try await WhisperKit(WhisperKitConfig(modelFolder: folder, verbose: false, download: false))
        print("whisper load", clock.now - t0)
        let s = try read16k(url)
        let opts = DecodingOptions(language: "de", detectLanguage: false, skipSpecialTokens: true, wordTimestamps: true)
        let res = try await pipe.transcribe(audioArray: s, decodeOptions: opts)
        print("WH:", res.map(\.text).joined())
        for w in res.flatMap({ $0.allWords }).prefix(5) { print("  word", w.word.debugDescription, w.start, w.end, w.probability) }
        print("tokenizer after transcribe:", pipe.tokenizer != nil)
        let e = try await pipe.transcribe(audioArray: [Float](repeating: 0, count: 800), decodeOptions: opts)
        print("WH 800 samples ->", e.map(\.text))
    } catch { print("whisper error:", error) }
    // --- Apple
    for dictation in [false, true] {
        do {
            let locale = Locale(identifier: "de-DE")
            let module: any SpeechModule = dictation ? DictationTranscriber(locale: locale, preset: .timeIndexedLongDictation)
                : SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
            let req = try await AssetInventory.assetInstallationRequest(supporting: [module])
            print(dictation ? "DT" : "ST", "assets missing (request non-nil):", req != nil)
            let status = await AssetInventory.status(forModules: [module])
            print("  status", status)
            if req == nil {
                let analyzer = SpeechAnalyzer(modules: [module])
                let file = try AVAudioFile(forReading: url)
                async let results: [String] = {
                    var o: [String] = []
                    if let m = module as? SpeechTranscriber { for try await r in m.results { for run in r.text.runs { o.append("\(String(r.text[run.range].characters)) \(run.audioTimeRange.map { "\($0.start.seconds)-\($0.end.seconds)" } ?? "nil")") } } }
                    if let m = module as? DictationTranscriber { for try await r in m.results { for run in r.text.runs { o.append("\(String(r.text[run.range].characters)) \(run.audioTimeRange.map { "\($0.start.seconds)-\($0.end.seconds)" } ?? "nil")") } } }
                    return o
                }()
                if let last = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: last) } else { await analyzer.cancelAndFinishNow() }
                print("  runs:", try await results.prefix(8))
            }
        } catch { print("apple error dictation=\(dictation):", error) }
    }
}
await main()
