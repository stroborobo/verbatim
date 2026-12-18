import Testing
@testable import VerbatimParakeet
@testable import Verbatim

@Suite struct ParakeetWordsTests {
    @Test func tokensMergeLikeFluidAudioCLI() {
        let tokens = [
            Token(text: " G", start: 0.0, end: 0.32, confidence: 1.0),
            Token(text: "uten", start: 0.24, end: 0.4, confidence: 0.5),
            Token(text: " Tag", start: 0.4, end: 0.72, confidence: 1.0),
            Token(text: ",", start: 0.72, end: 0.88, confidence: 1.0),
        ]
        let words = mergeTokens(tokens)
        #expect(words.map(\.text) == ["Guten", "Tag,"])
        #expect(words[0].start == 0.0 && words[0].end == 0.4)
        #expect(words[0].confidence == 0.75)
        #expect(words[1].end == 0.88)
    }

    @Test func firstTokenWithoutSpaceStartsAWord() {
        let words = mergeTokens([Token(text: "Hi", start: 1, end: 2, confidence: 1)])
        #expect(words.map(\.text) == ["Hi"])
    }

    @Test func noTokensNoWords() { #expect(mergeTokens([]).isEmpty) }

    @Test func alignKeepsTimesOfEqualWordsAndSpansReplacedRuns() {
        let original = [
            Word(text: "ich", start: 0, end: 1), Word(text: "nutze", start: 1, end: 2),
            Word(text: "Dai", start: 2, end: 3), Word(text: "wa", start: 3, end: 4), Word(text: "heute", start: 4, end: 5),
        ]
        let words = alignWords(original: original, rescored: ["ich", "nutze", "Diva", "heute"])
        #expect(words.map(\.text) == ["ich", "nutze", "Diva", "heute"])
        #expect(words[2].start == 2 && words[2].end == 4)
        #expect(words[3].start == 4)
    }

    @Test func alignSplitsOneWordIntoSeveral() {
        let words = alignWords(original: [Word(text: "Diva", start: 0, end: 2)], rescored: ["Di", "va"])
        #expect(words.map(\.text) == ["Di", "va"])
        #expect(words[0].end == words[1].start)
    }
}
