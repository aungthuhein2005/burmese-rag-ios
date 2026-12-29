import Foundation

/// Permission to send questions to one online host.
/// The UserDefaults key includes the disclosure version, so a grant for older wording does not count.
public enum OnlineConsent {
    /// Bump when the in-app permission message changes in a way that needs a new Allow.
    public static let disclosureVersion = 2

    public static func defaultsKey(forHost host: String) -> String {
        "consent.v\(disclosureVersion).\(host)"
    }

    /// Key used when the alert did not mention recent chat turns.
    public static func legacyDefaultsKey(forHost host: String) -> String {
        "consent.\(host)"
    }

    public static func isGranted(forHost host: String, in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: defaultsKey(forHost: host))
    }

    public static func grant(forHost host: String, in defaults: UserDefaults) {
        defaults.set(true, forKey: defaultsKey(forHost: host))
    }
}
