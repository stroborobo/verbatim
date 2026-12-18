import Foundation

/// Puts the words of a rescored text (after vocabulary boosting) back onto the times of the words
/// the decoder gave: equal words keep their own times; a changed run takes the span of the run it
/// replaced, its new words sharing that span in order.
public func alignWords(original: [Word], rescored: [String]) -> [Word] {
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

/// `parts` as words that share the span `from`...`to` in equal steps, in order.
public func spreadWords(_ parts: [String], from: Double, to: Double, confidence: Double?) -> [Word] {
    guard !parts.isEmpty else { return [] }
    let step = (to - from) / Double(parts.count)
    return parts.enumerated().map { k, text in
        Word(text: text, start: from + step * Double(k), end: from + step * Double(k + 1), confidence: confidence)
    }
}
