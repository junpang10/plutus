import Foundation

/// The pinned upstream, from the upstream.toml that build.sh copies into Contents/Resources (spec G6-07 §3.8).
public struct Upstream: Equatable, Sendable {
    public var version: String?
    public var commit: String?
    public var source: String?

    public init(version: String? = nil, commit: String? = nil, source: String? = nil) {
        self.version = version
        self.commit = commit
        self.source = source
    }

    /// `key = "value"` lines (or single quotes) at the top level; comments and other keys ignored.
    public static func parse(_ text: String) -> Upstream {
        var v: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") || line.hasPrefix("[") { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let rest = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard let q = rest.first, q == "\"" || q == "'" else { continue }
            let body = rest.dropFirst()
            guard let end = body.firstIndex(of: q) else { continue }
            if v[key] == nil { v[key] = String(body[..<end]) }
        }
        return Upstream(version: v["version"], commit: v["commit"], source: v["repo"])
    }

    public static func load(_ url: URL?) -> Upstream {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return Upstream() }
        return parse(text)
    }
}

/// The About panel's lines (spec G6-07 §3.8). The first and the last are the given English in both languages.
public enum About {
    public static let link = URL(string: "https://wealthfolio.app")!
    public static let linkText = "Wealthfolio"

    public static func lines(_ u: Upstream, _ l: Lang) -> [String] {
        let upstream: String
        if let v = u.version, let c = u.commit, !v.isEmpty, !c.isEmpty {
            let short = String(c.prefix(12))
            upstream = l.pick("上游版本 \(v)（提交 \(short)）", "Upstream version \(v) (commit \(short))")
        } else {
            upstream = l.pick("上游版本未知", "Upstream version unknown")
        }
        return [
            "Forked from \(linkText)",
            upstream,
            l.pick("许可证 AGPL-3.0；源码在 github.com/junpang10/plutus，也随包在 source/ 里",
                   "Licence AGPL-3.0; source at github.com/junpang10/plutus and in source/ of the package"),
            "Wealthfolio is a trademark of Teymz Inc.",
        ]
    }
}
