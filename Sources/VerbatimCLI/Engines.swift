import Foundation
import Verbatim
import VerbatimApple
import VerbatimParakeet
import VerbatimWhisper

/// FluidAudio logs to stderr as well; the command line reports errors in one line itself.
func silenceEngineLogs() { ParakeetModels.silenceConsoleLog() }

/// The command line is the one place that knows all four engine modules.
func check(_ engine: Engine, language: String) async throws -> ModelState {
    switch engine {
    case .parakeet: return ParakeetModels.check()
    case .whisper: return WhisperModels.check()
    case .appleSpeech: return try await AppleModels.check(.speech, language: language)
    case .appleDictation: return try await AppleModels.check(.dictation, language: language)
    }
}

func download(_ engine: Engine, language: String, progress: @escaping DownloadProgressHandler) async throws {
    switch engine {
    case .parakeet: try await ParakeetModels.download(progress: progress)
    case .whisper: try await WhisperModels.download(progress: progress)
    case .appleSpeech: try await AppleModels.download(.speech, language: language, progress: progress)
    case .appleDictation: try await AppleModels.download(.dictation, language: language, progress: progress)
    }
}

func load(_ engine: Engine, words: [String]) async throws -> any Recognizer {
    switch engine {
    case .parakeet: return try await ParakeetRecognizer.load(words: words)
    case .whisper: return try await WhisperRecognizer.load(words: words)
    case .appleSpeech: return try AppleRecognizer.load(.speech, words: words)
    case .appleDictation: return try AppleRecognizer.load(.dictation, words: words)
    }
}

/// language_unsupported before a model is loaded (a Whisper load takes minutes the first time).
func validate(_ engine: Engine, language: String) async throws {
    switch engine {
    case .parakeet: _ = try ParakeetRecognizer.validate(language: language)
    case .whisper: _ = try WhisperRecognizer.validate(language: language)
    case .appleSpeech: try await AppleModels.validate(.speech, language: language)
    case .appleDictation: try await AppleModels.validate(.dictation, language: language)
    }
}

/// What the help says about Whisper's word list.
let whisperPromptLimit = WhisperRecognizer.maxPromptTokens
