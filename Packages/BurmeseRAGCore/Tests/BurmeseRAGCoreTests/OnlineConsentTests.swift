import XCTest
@testable import BurmeseRAGCore

final class OnlineConsentTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "online-consent-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testLegacyConsentDoesNotCount() {
        let host = "api.openai.com"
        defaults.set(true, forKey: OnlineConsent.legacyDefaultsKey(forHost: host))
        XCTAssertFalse(OnlineConsent.isGranted(forHost: host, in: defaults))
        XCTAssertEqual(OnlineConsent.legacyDefaultsKey(forHost: host), "consent.\(host)")
        XCTAssertNotEqual(OnlineConsent.defaultsKey(forHost: host), OnlineConsent.legacyDefaultsKey(forHost: host))
    }

    func testGrantAppliesOncePerHost() {
        let openAI = "api.openai.com"
        let claude = "api.anthropic.com"
        XCTAssertFalse(OnlineConsent.isGranted(forHost: openAI, in: defaults))

        OnlineConsent.grant(forHost: openAI, in: defaults)
        XCTAssertTrue(OnlineConsent.isGranted(forHost: openAI, in: defaults))
        XCTAssertFalse(OnlineConsent.isGranted(forHost: claude, in: defaults))

        OnlineConsent.grant(forHost: claude, in: defaults)
        XCTAssertTrue(OnlineConsent.isGranted(forHost: claude, in: defaults))
        XCTAssertTrue(OnlineConsent.isGranted(forHost: openAI, in: defaults))
    }

    func testLegacyGrantStillRequiresNewConsentThenStaysGranted() {
        let host = "openrouter.ai"
        defaults.set(true, forKey: "consent.\(host)")
        XCTAssertFalse(OnlineConsent.isGranted(forHost: host, in: defaults))

        OnlineConsent.grant(forHost: host, in: defaults)
        XCTAssertTrue(OnlineConsent.isGranted(forHost: host, in: defaults))
        XCTAssertTrue(defaults.bool(forKey: "consent.\(host)"), "old value is left unused")
        XCTAssertTrue(defaults.bool(forKey: OnlineConsent.defaultsKey(forHost: host)))
    }
}
