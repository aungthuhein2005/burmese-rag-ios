import XCTest
@testable import BurmeseRAGCore

final class AnswerMarkdownTests: XCTestCase {
    /// Gemini-style answer from the Ask tab: a bullet whose bold label ends in punctuation.
    private let geminiExample = "*   **အသုံးပြုရန် အခြေခံအချက် -** n8n ..."

    func testGeminiBulletExampleRendersBoldWithoutMarkers() {
        let blocks = AnswerMarkdown.parse(geminiExample)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].kind, .bullet(level: 0))
        XCTAssertEqual(blocks[0].spans, [
            AnswerSpan(text: "အသုံးပြုရန် အခြေခံအချက် -", isBold: true),
            AnswerSpan(text: " n8n ...", isBold: false),
        ])
        XCTAssertEqual(AnswerMarkdown.displayText(geminiExample), "• အသုံးပြုရန် အခြေခံအချက် - n8n ...")
        XCTAssertFalse(AnswerMarkdown.displayText(geminiExample).contains("**"))
        XCTAssertFalse(AnswerMarkdown.displayText(geminiExample).contains("*   "))
    }

    func testBoldNumberedAndNestedLists() {
        let source = """
        Intro **bold** line.

        * parent
          * child **အရေးကြီး**
            * grandchild
        * sibling

        1. first
        2. second
           1. nested numbered
        """
        let blocks = AnswerMarkdown.parse(source)
        XCTAssertEqual(blocks.map(\.kind), [
            .paragraph,
            .bullet(level: 0),
            .bullet(level: 1),
            .bullet(level: 2),
            .bullet(level: 0),
            .numbered(level: 0, number: 1),
            .numbered(level: 0, number: 2),
            .numbered(level: 1, number: 1),
        ])
        XCTAssertEqual(blocks[0].spans, [
            AnswerSpan(text: "Intro ", isBold: false),
            AnswerSpan(text: "bold", isBold: true),
            AnswerSpan(text: " line.", isBold: false),
        ])
        XCTAssertEqual(blocks[2].spans, [
            AnswerSpan(text: "child ", isBold: false),
            AnswerSpan(text: "အရေးကြီး", isBold: true),
        ])
        let displayed = AnswerMarkdown.displayText(source)
        XCTAssertTrue(displayed.contains("• parent"), displayed)
        XCTAssertTrue(displayed.contains("    • child အရေးကြီး"), displayed)
        XCTAssertTrue(displayed.contains("        • grandchild"), displayed)
        XCTAssertTrue(displayed.contains("1. first"), displayed)
        XCTAssertTrue(displayed.contains("    1. nested numbered"), displayed)
        XCTAssertFalse(displayed.contains("**"), displayed)
    }

    func testLineBreaksAndParagraphsAreKept() {
        let source = "ပထမ စာကြောင်း\nဒုတိယ စာကြောင်း\n\nနောက် စာပိုဒ်"
        XCTAssertEqual(AnswerMarkdown.parse(source).map(\.kind), [.paragraph, .paragraph])
        XCTAssertEqual(AnswerMarkdown.parse(source)[0].plainText, "ပထမ စာကြောင်း\nဒုတိယ စာကြောင်း")
        XCTAssertEqual(AnswerMarkdown.displayText(source), "ပထမ စာကြောင်း\nဒုတိယ စာကြောင်း\n\nနောက် စာပိုဒ်")
    }

    func testCitationsStayPlainText() {
        let source = "အဖြေဖြစ်သည် [4] နှင့် [3][4]။ **ကိုးကား [1]**"
        let displayed = AnswerMarkdown.displayText(source)
        XCTAssertTrue(displayed.contains("[4]"), displayed)
        XCTAssertTrue(displayed.contains("[3][4]"), displayed)
        XCTAssertTrue(displayed.contains("[1]"), displayed)
        XCTAssertFalse(displayed.contains("**"), displayed)
        XCTAssertEqual(AnswerMarkdown.parse(source)[0].plainText, "အဖြေဖြစ်သည် [4] နှင့် [3][4]။ ကိုးကား [1]")
    }

    func testBoldClosesNextToBurmeseLettersAndPunctuation() {
        let adjacent = "စာ**အရေးကြီး**စာ"
        XCTAssertEqual(AnswerMarkdown.parse(adjacent)[0].spans, [
            AnswerSpan(text: "စာ", isBold: false),
            AnswerSpan(text: "အရေးကြီး", isBold: true),
            AnswerSpan(text: "စာ", isBold: false),
        ])

        // CommonMark will not close `**` when it is preceded by punctuation and followed by a letter.
        let afterPunctuation = "**စာသား။**နောက်တစ်ခု"
        XCTAssertEqual(AnswerMarkdown.parse(afterPunctuation)[0].spans, [
            AnswerSpan(text: "စာသား။", isBold: true),
            AnswerSpan(text: "နောက်တစ်ခု", isBold: false),
        ])

        let label = "**အသုံးပြုရန် အခြေခံအချက် -**n8n"
        XCTAssertEqual(AnswerMarkdown.parse(label)[0].spans, [
            AnswerSpan(text: "အသုံးပြုရန် အခြေခံအချက် -", isBold: true),
            AnswerSpan(text: "n8n", isBold: false),
        ])
    }

    func testUnclosedBoldKeepsAllText() {
        let source = "hello **world နှင့် မြန်မာ"
        XCTAssertEqual(AnswerMarkdown.displayText(source), source)
        XCTAssertEqual(AnswerMarkdown.parse(source)[0].plainText, source)
        XCTAssertTrue(AnswerMarkdown.parse(source)[0].spans.allSatisfy { !$0.isBold })

        let onlyMarker = "**"
        XCTAssertEqual(AnswerMarkdown.displayText(onlyMarker), onlyMarker)
    }

    func testStreamingPrefixesKeepBurmeseText() {
        for length in 1...geminiExample.count {
            let prefix = String(geminiExample.prefix(length))
            let displayed = AnswerMarkdown.displayText(prefix)
            for scalar in prefix.unicodeScalars where (0x1000...0x109F).contains(scalar.value) {
                XCTAssertTrue(displayed.unicodeScalars.contains(scalar), "lost \(scalar) in \(displayed) from \(prefix)")
            }
            XCTAssertTrue(displayed.contains("n8n") || !prefix.contains("n8n"), displayed)
        }
        XCTAssertEqual(AnswerMarkdown.displayText("*   **အသုံးပြုရန်"), "• **အသုံးပြုရန်")
    }

    func testSavedMarkdownAnswerRoundTripsUnchanged() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "chats-md-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let thread = ChatThread(
            title: "n8n",
            turns: [ChatTurn(question: "n8n ဆိုတာ ဘာလဲ", answer: geminiExample, sources: [])])
        try ChatStore.save([thread], to: url)
        let loaded = ChatStore.load(from: url)
        XCTAssertEqual(loaded.first?.turns.first?.answer, geminiExample)
        XCTAssertEqual(AnswerMarkdown.displayText(loaded.first?.turns.first?.answer ?? ""),
                       "• အသုံးပြုရန် အခြေခံအချက် - n8n ...")
    }

    func testDashAndParenLists() {
        let source = "- one\n+ two\n1) three"
        XCTAssertEqual(AnswerMarkdown.parse(source).map(\.kind), [
            .bullet(level: 0), .bullet(level: 0), .numbered(level: 0, number: 1),
        ])
        XCTAssertEqual(AnswerMarkdown.displayText(source), "• one\n• two\n1. three")
    }
}
