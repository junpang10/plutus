import Foundation

/// The one address Plutus shows (spec G6-07 §3.1, §3.4). Written here, at build time; nothing reads it from
/// settings, the environment or the command line.
public enum Site {
    public static let host = "127.0.0.1"
    public static let port = 8080
    public static let home = URL(string: "http://127.0.0.1:8080/")!
    public static let health = URL(string: "http://127.0.0.1:8080/api/v1/healthz")!

    public enum Kind: Equatable, Sendable {
        /// Shown in the window.
        case inside
        /// Handed to the default browser (or the system's app for the scheme).
        case outside
        /// Nothing to do (`javascript:`, no URL).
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
            let inner = url.absoluteString.dropFirst("blob:".count)
            return classify(URL(string: String(inner))) == .inside ? .inside : .outside
        case "http":
            return url.host == host && url.port == port ? .inside : .outside
        default:
            return .outside
        }
    }
}
