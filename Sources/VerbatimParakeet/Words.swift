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

/// Puts the words of a rescored text (after vocabulary boosting) back onto the times of the words
/// the decoder gave: equal words keep their own times; a changed run takes the span of the run it
/// replaced, its new words sharing that span in order.
func align(original: [Word], rescored: [String]) -> [Word] {
    let n = original.count, m = rescored.count
    // longest common subsequence of exactly equal words
    var table = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
    for i in stride(from: n - 1, through: 0, by: -1) {
        for j in stride(from: m - 1, through: 0, by: -1) {
            table[i][j] = original[i].text == rescored[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
        }
    }
    var out: [Word] = []
    var i = 0, j = 0
    var lastEnd = original.first?.start ?? 0

    func emitRun(_ old: ArraySlice<Word>, _ new: ArraySlice<String>) {
        guard !new.isEmpty else { return }
        let from = old.first?.start ?? lastEnd
        let to = old.last?.end ?? lastEnd
        let step = (to - from) / Double(new.count)
        for (k, text) in new.enumerated() {
            let confidence = old.isEmpty ? nil : old.compactMap(\.confidence).max()
            out.append(Word(text: text, start: from + step * Double(k), end: from + step * Double(k + 1), confidence: confidence))
        }
        lastEnd = to
    }

    while i < n || j < m {
        if i < n, j < m, original[i].text == rescored[j] {
            out.append(original[i]); lastEnd = original[i].end; i += 1; j += 1
            continue
        }
        // a differing run: up to the next common word
        var di = i, dj = j
        while (di < n || dj < m), !(di < n && dj < m && original[di].text == rescored[dj] && table[di][dj] == table[i][j]) {
            if di < n, table[di][dj] == table[di + 1][dj] || dj >= m { di += 1 } else if dj < m { dj += 1 } else { break }
            if di < n && dj < m && original[di].text == rescored[dj] { break }
        }
        emitRun(original[i..<di], rescored[j..<dj])
        i = di; j = dj
    }
    return out
}
