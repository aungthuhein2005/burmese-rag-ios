import XCTest
@testable import BurmeseRAGCore

private struct Golden: Decodable {
    struct Case: Decodable { let text: String; let syllables, sentences, tokens: [String] }
    struct Zawgyi: Decodable { let text: String; let probability: Double }
    let cases: [Case]
    let full: String
    let chunks: [[String]]
    let zawgyi: [Zawgyi]
}

/// Compare code point by code point; Swift's `==` treats canonically equivalent strings as equal.
private func scalars(_ strings: [String]) -> [[UInt32]] { strings.map { $0.unicodeScalars.map(\.value) } }

final class CoreTests: XCTestCase {
    private func golden() throws -> Golden {
        let url = Bundle.module.url(forResource: "golden", withExtension: "json")!
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }

    func testSegmentationMatchesPython() throws {
        for c in try golden().cases {
            XCTAssertEqual(scalars(Segmenter.syllables(c.text)), scalars(c.syllables), c.text)
            XCTAssertEqual(scalars(Segmenter.sentences(c.text)), scalars(c.sentences), c.text)
            XCTAssertEqual(scalars(Segmenter.tokens(c.text)), scalars(c.tokens), c.text)
        }
    }

    func testChunksMatchPython() throws {
        let g = try golden()
        for (expected, size) in zip(g.chunks, [(220, 40), (30, 10), (12, 0)]) {
            let got = Segmenter.chunks(g.full, maxSyllables: size.0, overlap: size.1).map(\.text)
            XCTAssertEqual(scalars(got), scalars(expected))
        }
    }

    func testZawgyiDetectorMatchesPython() throws {
        for z in try golden().zawgyi {
            XCTAssertEqual(ZawgyiDetector.shared.probability(z.text), z.probability, accuracy: 0.001, z.text)
        }
    }

    func testZawgyiConversion() {
        let zawgyi = "ျမန္မာႏိုင္ငံ"
        XCTAssertEqual(scalars([Normalizer.normalize(zawgyi)]), scalars(["မြန်မာနိုင်ငံ"]))
    }

    func testSearchFindsTheRightPassage() {
        let river = Retriever.makeDocument(name: "river", text: "ဧရာဝတီမြစ်သည် အရှည်ဆုံး မြစ်ဖြစ်သည်။")!
        let food = Retriever.makeDocument(name: "food", text: "လက်ဖက်သုပ်သည် အစားအစာ ဖြစ်သည်။")!
        XCTAssertEqual(Retriever.search("ဧရာဝတီ", in: [food, river]).first?.source, "river")
        XCTAssertTrue(Retriever.search("zebra", in: [food, river]).isEmpty)
    }

    func testEnglishQuestionsAskForEnglish() {
        XCTAssertTrue(Prompt.user(question: "When?", passages: []).contains("answer in English"))
        XCTAssertFalse(Prompt.user(question: "ဘယ်တော့လဲ", passages: []).contains("answer in English"))
    }

    func testRequests() throws {
        let claude = LLMClient(provider: .claude, baseURL: Provider.claude.defaultBaseURL, apiKey: "k")
        let request = try claude.chatRequest(model: "m", system: "s", user: "u")
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "k")
        let insecure = LLMClient(provider: .custom, baseURL: "http://example.com/v1", apiKey: "k")
        XCTAssertThrowsError(try insecure.chatRequest(model: "m", system: "s", user: "u"))
    }

    func testReplyParsing() throws {
        let openAI = Data(#"{"choices":[{"message":{"content":"<think>x</think> hi"}}]}"#.utf8)
        XCTAssertEqual(try LLMClient.parseReply(openAI, provider: .openAI), "hi")
        let claude = Data(#"{"content":[{"type":"thinking","thinking":"x"},{"type":"text","text":"hi"}]}"#.utf8)
        XCTAssertEqual(try LLMClient.parseReply(claude, provider: .claude), "hi")
    }
}
