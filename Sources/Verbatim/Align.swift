import Foundation

/// Puts the words of a rescored text (after vocabulary boosting) back onto the times of the words
/// the decoder gave: equal words keep their own times; a changed run takes the span of the run it
/// replaced, its new words sharing that span in order.
package func alignWords(original: [Word], rescored: [String]) -> [Word] {
    let n = original.count, m = rescored.count
    // Myers' difference of exactly equal words: time and memory grow with the number of changes, not with
    // the product of the lengths (a two-hour file has about 20 000 words)
    var removed = Set<Int>(), inserted = Set<Int>()
    for change in rescored.difference(from: original.map(\.text)) {
        switch change {
        case let .remove(offset, _, _): removed.insert(offset)
        case let .insert(offset, _, _): inserted.insert(offset)
        }
    }
    var out: [Word] = []
    out.reserveCapacity(m)
    var i = 0, j = 0
    var lastEnd = original.first?.start ?? 0

    func emitRun(_ old: ArraySlice<Word>, _ new: ArraySlice<String>, next: Word?) {
        guard !new.isEmpty else { return }
        let confidence = old.compactMap(\.confidence).max()
        if let first = old.first, let last = old.last {
            out += spreadWords(Array(new), from: first.start, to: last.end, confidence: confidence)
            lastEnd = last.end
        } else {
            // only inserted: the words go into the gap before the next kept word
            out += placedBetween(Array(new), from: lastEnd, to: next?.start, confidence: confidence)
            lastEnd = out.last?.end ?? lastEnd
        }
    }

    while i < n || j < m {
        if i < n, j < m, !removed.contains(i), !inserted.contains(j) {
            out.append(original[i]); lastEnd = original[i].end; i += 1; j += 1
            continue
        }
        // a differing run: the removed words here and the inserted ones, up to the next common word
        var di = i, dj = j
        while di < n, removed.contains(di) { di += 1 }
        while dj < m, inserted.contains(dj) { dj += 1 }
        emitRun(original[i..<di], rescored[j..<dj], next: di < n ? original[di] : nil)
        i = di; j = dj
    }
    return out
}

/// `parts` as words in the gap from `from` to `to` (the next word's start), never of zero length: where there is
/// no gap, they follow `from` at 20 ms each.
package func placedBetween(_ parts: [String], from: Double, to: Double?, confidence: Double?) -> [Word] {
    let end = to.flatMap { $0 > from ? $0 : nil } ?? from + 0.02 * Double(parts.count)
    return spreadWords(parts, from: from, to: end, confidence: confidence)
}

/// `parts` as words that share the span `from`...`to` in equal steps, in order.
package func spreadWords(_ parts: [String], from: Double, to: Double, confidence: Double?) -> [Word] {
    guard !parts.isEmpty else { return [] }
    let step = (to - from) / Double(parts.count)
    return parts.enumerated().map { k, text in
        Word(text: text, start: from + step * Double(k), end: from + step * Double(k + 1), confidence: confidence)
    }
}
