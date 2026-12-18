import Foundation
import Verbatim
import VerbatimApple
import VerbatimParakeet
import VerbatimWhisper

/// The command line is the one place that knows all four engine modules.
func check(_ engine: Engine, language: String) async throws -> ModelState {
    switch engine {
    case .parakeet: return ParakeetModels.check()
    case .whisper: return WhisperModels.check()
    case .appleSpeech, .appleDictation: return try await AppleModels.check(engine, language: language)
    }
}

func download(_ engine: Engine, language: String, progress: @escaping DownloadProgressHandler) async throws {
    switch engine {
    case .parakeet: try await ParakeetModels.download(progress: progress)
    case .whisper: try await WhisperModels.download(progress: progress)
    case .appleSpeech, .appleDictation: try await AppleModels.download(engine, language: language, progress: progress)
    }
}

func load(_ engine: Engine, words: [String]) async throws -> any Recognizer {
    switch engine {
    case .parakeet: return try await ParakeetRecognizer.load(words: words)
    case .whisper: return try await WhisperRecognizer.load(words: words)
    case .appleSpeech, .appleDictation: return try AppleRecognizer.load(engine, words: words)
    }
}
