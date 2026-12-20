import Foundation

/// The page shown instead of a blank window when Wealthfolio cannot be reached (spec G6-07 §3.6). Plain HTML,
/// nothing loaded from anywhere; Retry posts `retry` to the `plutus` message handler.
public enum ErrorPage {
    public static let handler = "plutus"
    public static let retryMessage = "retry"

    /// The errors that mean "nothing answers at 127.0.0.1:8080".
    public static func isUnreachable(domain: String, code: Int) -> Bool {
        guard domain == NSURLErrorDomain else { return false }
        return [
            NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut,
            NSURLErrorCannotFindHost, NSURLErrorNotConnectedToInternet, NSURLErrorCannotLoadFromNetwork,
        ].contains(code)
    }

    public static func html(_ l: Lang) -> String {
        let title = l.pick("连不上 Wealthfolio", "Cannot reach Wealthfolio")
        let body = l.pick(
            "Plutus 打不开 \(Site.home.absoluteString)。Wealthfolio 的服务没有在运行，或者正在重启。",
            "Plutus cannot open \(Site.home.absoluteString). The Wealthfolio service is not running, or is restarting.")
        let where_ = l.pick(
            "在 Synapse 的平台页看 Wealthfolio 的状态。",
            "See Wealthfolio's status on Synapse's Platform page.")
        let retry = l.pick("重试", "Retry")
        let auto = l.pick("服务回来之后会自动进去。", "Plutus goes in by itself once the service is back.")
        let lang = l.pick("zh-Hans", "en")
        return """
        <!doctype html>
        <html lang="\(lang)"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title)</title>
        <style>
        :root { color-scheme: light dark; --fg: #1d1d1f; --muted: #6e6e73; --bg: #f5f5f7; --btn: #1d4f5c; }
        @media (prefers-color-scheme: dark) { :root { --fg: #f5f5f7; --muted: #a1a1a6; --bg: #1c1c1e; --btn: #3b8696; } }
        html, body { height: 100%; margin: 0; }
        body { display: flex; align-items: center; justify-content: center; background: var(--bg); color: var(--fg);
               font: 15px/1.5 -apple-system, "PingFang SC", sans-serif; -webkit-user-select: text; }
        main { max-width: 460px; padding: 32px; text-align: center; }
        h1 { font-size: 22px; font-weight: 600; margin: 0 0 12px; }
        p { margin: 0 0 10px; }
        .muted { color: var(--muted); font-size: 13px; }
        button { margin: 14px 0 12px; padding: 7px 22px; font: inherit; color: #fff; background: var(--btn);
                 border: 0; border-radius: 8px; cursor: pointer; }
        </style></head>
        <body><main>
        <h1>\(title)</h1>
        <p>\(body)</p>
        <p>\(where_)</p>
        <button type="button" onclick="window.webkit.messageHandlers.plutus.postMessage('retry')">\(retry)</button>
        <p class="muted">\(auto)</p>
        </main></body></html>
        """
    }
}
