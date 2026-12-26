import BurmeseRAGCore
import XCTest
@testable import LocalLLM

final class LocalModelTests: XCTestCase {
    /// Runs only when GEMMA_PATH points at the real model file (see the "Offline model test" workflow).
    func testRealModelAnswersInTheQuestionLanguage() async throws {
        guard let path = ProcessInfo.processInfo.environment["GEMMA_PATH"] else {
            throw XCTSkip("GEMMA_PATH not set")
        }
        let model = try LocalModel(path: path, useGPU: false)
        let passages = [
            Passage(text: "ဧရာဝတီမြစ်သည် မြန်မာနိုင်ငံ၏ အရှည်ဆုံး မြစ်ဖြစ်သည်။", source: "a"),
            Passage(text: "မြန်မာလူမျိုးများသည် သင်္ကြန်ပွဲတော်ကို ဧပြီလတွင် နှစ်စဉ် ကျင်းပကြသည်။", source: "b"),
        ]
        func ask(_ question: String) async throws -> String {
            let answer = try await model.generate(system: Prompt.system,
                                                  user: Prompt.user(question: question, passages: passages),
                                                  maxTokens: 120)
            print("QUESTION: \(question)\nANSWER: \(answer)")
            return answer
        }
        let burmese = try await ask("မြန်မာနိုင်ငံ၏ အရှည်ဆုံးမြစ်က ဘာလဲ။")
        XCTAssertTrue(burmese.contains("ဧရာဝတီ"), burmese)
        let english = try await ask("When is Thingyan celebrated?")
        XCTAssertTrue(english.contains("April"), english)
    }
}
