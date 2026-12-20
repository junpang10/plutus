import Foundation

/// Gaia RFC-013 §6 (spec G13-04): Plutus's web view blocks the page's request to upstream's update check, so
/// upstream's "New update available" dialog never shows in the window (upgrades go through Synapse). The upstream
/// source is not changed: the page's start-up check fails silently, and the About page's "Check for updates"
/// shows that the check failed.
public enum UpdateCheck {
    /// The compiled list's name in WebKit's rule list store.
    public static let identifier = "PlutusBlockUpstreamUpdateCheck"

    /// WebKit's `url-filter` for `Site.checkUpdate`: the escaped address, optionally followed by a query string.
    public static var urlFilter: String {
        "^" + escape(Site.checkUpdate.absoluteString) + "(\\?.*)?$"
    }

    /// The content rule list, as JSON for `WKContentRuleListStore`: one rule, `block`.
    public static func ruleList() -> String {
        let rules: [[String: [String: String]]] = [
            ["trigger": ["url-filter": urlFilter], "action": ["type": "block"]]
        ]
        let data = try! JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    /// Backslash before every character that means something in WebKit's regular expressions.
    static func escape(_ s: String) -> String {
        var out = ""
        for c in s {
            if "\\^$.*+?()[]{}|".contains(c) { out.append("\\") }
            out.append(c)
        }
        return out
    }
}
