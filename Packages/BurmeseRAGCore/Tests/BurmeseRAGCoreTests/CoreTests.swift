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

    func testSaltBottleQueryRanksBurmeseDocumentAndRejectsSample() {
        let sampleText = "ဧရာဝတီမြစ်သည် မြန်မာနိုင်ငံ၏ အရှည်ဆုံး မြစ်ဖြစ်သည်။ ပုဂံကို ၂၀၁၉ ခုနှစ်တွင် ကမ္ဘာ့အမွေအနှစ်စာရင်းသို့ ထည့်သွင်းခဲ့သည်။"
        let sample = Retriever.makeDocument(name: "Sample", text: sampleText)!
        let storyName = "ဆားပုလင်းနှင်းမောင်နှင့်_မမင်းဖြူမှန်မှန်ပြော.pdf"
        let story = Retriever.makeDocument(
            name: storyName,
            text: "ဆားပုလင်းနှင်းမောင်နှင့် မမင်းဖြူတို့သည် တစ်ဦးကိုတစ်ဦး မှန်မှန်ပြောကြသည်။ ဆားပုလင်းသည် ဇာတ်ကောင်တစ်ဦး ဖြစ်သည်။")!
        XCTAssertEqual(Retriever.search("ဆားပုလင်း", in: [sample, story]).first?.source, storyName)
        XCTAssertTrue(Retriever.search("ဆားပုလင်း", in: [sample]).isEmpty)
        XCTAssertFalse(Retriever.noMatchMessage(in: [sample]).contains("[1] Sample"))
        XCTAssertTrue(Retriever.noMatchMessage(in: [sample, story]).contains("Sample"))
    }

    func testTitleMatchContributesToRetrieval() {
        let sample = Retriever.makeDocument(name: "Sample", text: "ပုဂံကို ကမ္ဘာ့အမွေအနှစ်စာရင်းသို့ ထည့်သွင်းခဲ့သည်။")!
        let titled = Document(
            id: UUID(),
            name: "ဆားပုလင်းနှင်းမောင်နှင့်_မမင်းဖြူမှန်မှန်ပြော.pdf",
            passages: ["ဤစာမျက်နှာတွင် အခြားအကြောင်းအရာသာ ပါသည်။"],
            myanmarRatio: 0.9,
            quality: .good)
        XCTAssertEqual(Retriever.search("ဆားပုလင်း", in: [sample, titled]).first?.source, titled.name)
    }

    func testPDFWhitespaceRepairJoinsSplitSyllables() {
        let broken = "ဆ ာ း ပ ု လ င ် း န ှ င ် ့"
        let repaired = TextRepair.repairExtractedText(broken)
        XCTAssertFalse(repaired.contains(" "))
        XCTAssertTrue(repaired.contains("ဆားပုလင်း"), repaired)
        let document = Retriever.makeDocument(name: "pdf", text: "ဆ ာ း ပ ု လ င ် း သည် ဇာတ်ကောင် ဖြစ်သည်။")!
        XCTAssertTrue(document.passages.joined().contains("ဆားပုလင်း"), document.passages.joined())
        XCTAssertEqual(Retriever.search("ဆားပုလင်း", in: [document]).first?.source, "pdf")
    }

    func testLowQualityExtractionIsFlagged() {
        XCTAssertEqual(TextQuality.assess("lorem ipsum dolor sit amet and more latin letters here",
                                          name: "ဆားပုလင်း.pdf"), .unreadable)
        XCTAssertGreaterThan(TextQuality.myanmarRatio("ဆားပုလင်းနှင်းမောင်"), 0.9)
        let english = Retriever.makeDocument(name: "notes.txt", text: "The river is the longest river in the country and people live beside it.")!
        XCTAssertEqual(english.quality, .lowMyanmar)
        XCTAssertLessThan(english.myanmarPercent, 35)
    }

    func testWinEncodedPdfTextIsUnreadableAndExcludedFromSearch() {
        let garbled = """
        vdkufajymwm[m r½dk;bl;As? olYpum;u ]wpfyGJwpfrf; awGUMuao;wmaygh} \
        qdkwJh t"dyÜm,frsKd; jzpfaew,f? owdawmhxm,&r,fAsKdU}} [k uREkfyfu \
        ajymvdkuf&m . . . ]]rpdk;&drfygeJYtdkifyD? udkqdwfzGm;vdkvlrsKd;[m awmxJu
        """
        let name = "ဆားပုလင်းနှင်းမောင်နှင့်_မမင်းဖြူမှန်မှန်ပြော.pdf"
        XCTAssertTrue(TextQuality.looksLikeLegacyAsciiMyanmar(garbled))
        XCTAssertEqual(TextQuality.assess(garbled, name: name), .unreadable)
        XCTAssertEqual(TextQuality.assess(garbled, name: "story.pdf"), .unreadable)
        XCTAssertFalse(TextQuality.looksLikeLegacyAsciiMyanmar(
            "The river is the longest river in the country and people live beside it."))

        let document = Document(id: UUID(), name: name, passages: [garbled], myanmarRatio: 0, quality: .good)
        XCTAssertTrue(document.readablePassages.isEmpty)
        XCTAssertTrue(Retriever.search("ဆားပုလင်း", in: [document.reassessed()]).isEmpty)
        XCTAssertTrue(Retriever.noMatchMessage(in: [document.reassessed()]).contains("Unreadable passages"))
    }

    func testLegacyDocumentDecoding() throws {
        let json = """
        [{"id":"00000000-0000-0000-0000-000000000001","name":"Sample","passages":["ပုဂံကို ထည့်သွင်းခဲ့သည်။"]}]
        """
        let documents = try JSONDecoder().decode([Document].self, from: Data(json.utf8))
        XCTAssertEqual(documents.first?.name, "Sample")
        XCTAssertEqual(documents.first?.passages.count, 1)
        XCTAssertGreaterThan(documents.first?.myanmarRatio ?? 0, 0.5)
        XCTAssertEqual(documents.first?.quality, .good)
    }

    func testSavedUnreadableDocumentIsReassessedOnDecode() throws {
        let json = """
        [{"id":"00000000-0000-0000-0000-000000000002","name":"ဆားပုလင်းနှင်းမောင်နှင့်_မမင်းဖြူမှန်မှန်ပြော.pdf","passages":["vdkufajymwm[m r½dk;bl;As? olYpum;u ]wpfyGJwpfrf; awGUMuao;wmaygh} qdkwJh tdyÜm,frsKd; jzpfaew,f?"],"myanmarRatio":0.9,"quality":"good"}]
        """
        let documents = try JSONDecoder().decode([Document].self, from: Data(json.utf8))
        XCTAssertEqual(documents.first?.quality, .unreadable)
        XCTAssertEqual(documents.first?.myanmarRatio ?? 1, 0, accuracy: 0.001)
        XCTAssertTrue(documents.first?.readablePassages.isEmpty ?? false)
    }

    func testPassagePreviewKeepsBurmeseBoundaries() {
        let text = "ဆားပုလင်းနှင်းမောင်နှင့် မမင်းဖြူတို့သည် တစ်ဦးကိုတစ်ဦး မှန်မှန်ပြောကြသည်။ ဆားပုလင်းသည် ဇာတ်ကောင်တစ်ဦး ဖြစ်သည်။ နောက်ထပ် စာကြောင်းများလည်း ပါသည်။"
        XCTAssertTrue(PassagePreview.needsExpansion(text, limit: 8))
        let preview = PassagePreview.collapsed(text, limit: 8)
        XCTAssertTrue(preview.hasSuffix("…"), preview)
        XCTAssertFalse(preview.contains("\u{FFFD}"))
        let body = String(preview.dropLast())
        XCTAssertTrue(text.hasPrefix(body), preview)
        XCTAssertEqual(scalars(Segmenter.syllables(body)), scalars(Array(Segmenter.syllables(text).prefix(8))))
        XCTAssertEqual(PassagePreview.collapsed("တိုတောင်းသော စာ"), "တိုတောင်းသော စာ")
        let kinzi = "မင်္ဂလာပါ ကမ္ဘာ နောက်ထပ် စာသား အများကြီး ပါသည်။ ဒီမှာ ဆက်ရန်။"
        let cut = PassagePreview.collapsed(kinzi, limit: 2)
        XCTAssertEqual(scalars(Segmenter.syllables(String(cut.dropLast()))),
                       scalars(Array(Segmenter.syllables(kinzi).prefix(2))), cut)
        XCTAssertFalse(cut.unicodeScalars.contains(where: { $0.value == 0xFFFD }))
    }

    func testFollowUpRetrievalUsesRecentTurns() {
        let story = Retriever.makeDocument(
            name: "story",
            text: "ဆားပုလင်းနှင်းမောင်သည် ဇာတ်လိုက် ဖြစ်သည်။ သူသည် မမင်းဖြူနှင့် တွေ့သည်။")!
        let other = Retriever.makeDocument(name: "food", text: "လက်ဖက်သုပ်သည် အစားအစာ ဖြစ်သည်။")!
        let history = [ChatTurn(question: "ဆားပုလင်းက ဘယ်သူလဲ", answer: "ဆားပုလင်းနှင်းမောင် ဖြစ်သည်။", sources: [])]
        XCTAssertTrue(Retriever.isFollowUp("သူက ဘယ်သူလဲ"))
        XCTAssertEqual(Retriever.search("သူက ဘယ်သူလဲ", in: [other, story], history: history).first?.source, "story")
        let prompt = Prompt.user(question: "သူက ဘယ်သူလဲ", passages: story.passages.map { Passage(text: $0, source: story.name) },
                                 history: history)
        XCTAssertTrue(prompt.contains("Previous conversation:"))
        XCTAssertTrue(prompt.contains("ဆားပုလင်းက ဘယ်သူလဲ"))
    }

    func testChatThreadPersistenceRenameAndDelete() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "chats-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var thread = ChatThread(title: ChatThread.title(from: "ဆားပုလင်းက ဘယ်သူလဲ"))
        thread.turns = [ChatTurn(question: "ဆားပုလင်းက ဘယ်သူလဲ", answer: "ဇာတ်လိုက်",
                                 sources: [Passage(text: "ဆားပုလင်း", source: "story")])]
        try ChatStore.save([thread], to: url)
        var loaded = ChatStore.load(from: url)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].id, thread.id)
        XCTAssertEqual(loaded[0].title, thread.title)
        XCTAssertEqual(loaded[0].turns.first?.question, "ဆားပုလင်းက ဘယ်သူလဲ")
        XCTAssertEqual(loaded[0].turns.first?.sources.first?.source, "story")

        loaded = ChatStore.renaming(loaded, id: thread.id, title: "Salt bottle")
        try ChatStore.save(loaded, to: url)
        XCTAssertEqual(ChatStore.load(from: url).first?.title, "Salt bottle")

        loaded = ChatStore.deleting(loaded, id: thread.id)
        try ChatStore.save(loaded, to: url)
        XCTAssertTrue(ChatStore.load(from: url).isEmpty)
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
