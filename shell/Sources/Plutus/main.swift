// Plutus: one window, one WKWebView, http://127.0.0.1:8080/ (Gaia RFC-006 §14; spec docs/specs/g6-07-plutus-app.md).
import AppKit
import PlutusCore

// `Plutus --print-about [zh|en]`: the About lines on standard output, no window (build.sh's check, spec §3.8).
let args = CommandLine.arguments
if args.count >= 2, args[1] == "--print-about" {
    let lang: Lang = args.count >= 3 ? (args[2] == "zh" ? .zh : .en) : .current
    let upstream = Upstream.load(Bundle.main.url(forResource: "upstream", withExtension: "toml"))
    print(About.lines(upstream, lang).joined(separator: "\n"))
    exit(upstream.version == nil ? 1 : 0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
