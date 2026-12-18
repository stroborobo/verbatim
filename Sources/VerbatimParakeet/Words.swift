import Foundation
import Verbatim

/// A token as FluidAudio gives it: SentencePiece piece with a leading space at a word start.
struct Token: Equatable {
    var text: String
    var start: Double
    var end: Double
    var confidence: Double
}

/// FluidAudio's CLI builds words this way (its internal `WordTimingMerger`), so the words and
/// times are the same as the CLI's: a token with leading whitespace starts a word, the confidence
/// is the mean over the word's tokens. FluidAudio's public `buildWordTimings` differs (it drops
/// `<blank>` tokens, gives no confidence), so it is not used.
func mergeTokens(_ tokens: [Token]) -> [Word] {
    var words: [Word] = []
    var current = ""
    var start: Double?
    var end = 0.0
    var confidences: [Double] = []

    func flush() {
        guard !current.isEmpty, let start else { return }
        let mean = confidences.isEmpty ? 0 : confidences.reduce(0, +) / Double(confidences.count)
        words.append(Word(text: current, start: start, end: end, confidence: mean))
    }

    for token in tokens {
        if token.text.hasPrefix(" ") || token.text.hasPrefix("\n") || token.text.hasPrefix("\t") {
            flush()
            current = token.text.trimmingCharacters(in: .whitespacesAndNewlines)
            start = token.start
            end = token.end
            confidences = [token.confidence]
        } else {
            if start == nil { start = token.start }
            current += token.text
            end = token.end
            confidences.append(token.confidence)
        }
    }
    flush()
    return words
}
