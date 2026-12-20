import Foundation

/// The one address Plutus shows (spec G6-07 §3.1, §3.4). Written here, at build time; nothing reads it from
/// settings, the environment or the command line.
public enum Site {
    public static let host = "127.0.0.1"
    public static let port = 8080
    /// Every address below is made from `host` and `port`, so the dev build's one edit of `port` moves them all
    /// (shell/build.sh --dev; spec G13-04).
    public static let origin = "http://\(host):\(port)"
    public static let home = URL(string: "\(origin)/")!
    public static let health = URL(string: "\(origin)/api/v1/healthz")!
    /// Upstream's update check (Gaia RFC-013 §6), blocked in the window by `UpdateCheck`.
    public static let checkUpdate = URL(string: "\(origin)/api/v1/app/check-update")!

    public enum Kind: Equatable, Sendable {
        /// Shown in the window.
        case inside
        /// Handed to the default browser (`http`, `https`) or the mail app (`mailto`).
        case outside
        /// Nothing to do: `javascript:`, no URL, and every other scheme (`file:`, `smb:`, app schemes…; Gaia
        /// RFC-015 §5, SEC-08: a page must not make the Mac open them).
        case ignore
    }

    public static func classify(_ url: URL?) -> Kind {
        guard let url, let scheme = url.scheme?.lowercased() else { return .ignore }
        switch scheme {
        case "javascript":
            return .ignore
        case "about", "data":
            return .inside
        case "blob":
            // blob:http://127.0.0.1:8080/<uuid>: the origin is what follows "blob:".
            // A foreign blob cannot be opened anywhere else either (RFC-015 §5).
            let inner = url.absoluteString.dropFirst("blob:".count)
            return classify(URL(string: String(inner))) == .inside ? .inside : .ignore
        case "http":
            return url.host == host && url.port == port ? .inside : .outside
        case "https", "mailto":
            return .outside
        default:
            return .ignore
        }
    }
}
