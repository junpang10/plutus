import AppKit
import PlutusCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let lang = Lang.current
    private var window: BrowserWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // RFC-007 §4.4: the temporary directories of cleaning older than 24 hours go at start.
        let root = CleanCache.root(home: FileManager.default.homeDirectoryForCurrentUser)
        Task.detached(priority: .background) { CleanCache.sweep(root: root, now: Date()) }
        NSApp.mainMenu = MainMenu.build(lang: lang, target: self)
        let w = BrowserWindowController(lang: lang)
        window = w
        w.showWindow(nil)
        NSApp.activate()
    }

    // Spec §3.12 (2026-11-27): closing the window does not quit; ⌘Q does.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        WindowLife.terminatesAfterLastWindowClosed
    }

    // A click on the Dock icon, or the app opened again from outside (Finder, Synapse's Open): the one window
    // comes back (or to the front). Always the main window, even when only the About panel is open.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.bringBack()
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: menu actions that are not the responder chain's

    @objc func showAbout(_ sender: Any?) {
        let upstream = Upstream.load(Bundle.main.url(forResource: "upstream", withExtension: "toml"))
        let lines = About.lines(upstream, lang)
        let credits = NSMutableAttributedString()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ]
        for (i, line) in lines.enumerated() {
            let a = NSMutableAttributedString(string: line + (i < lines.count - 1 ? "\n" : ""), attributes: base)
            if i == 0, let r = line.range(of: About.linkText, options: .backwards) {
                a.addAttribute(.link, value: About.link, range: NSRange(r, in: line))
            }
            credits.append(a)
        }
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: Text.appName.s(lang),
            .credits: credits,
        ])
    }

    // 「窗口 › Plutus」 (⌘1).
    @objc func showMainWindow(_ sender: Any?) { window?.bringBack() }

    // The page commands act on the window, so they bring it back first when it is closed.
    @objc func reloadPage(_ sender: Any?) { window?.bringBack(); window?.reload() }
    @objc func goBack(_ sender: Any?) { window?.bringBack(); window?.goBack() }
    @objc func goForward(_ sender: Any?) { window?.bringBack(); window?.goForward() }
    @objc func goHome(_ sender: Any?) { window?.bringBack(); window?.goHome() }
    @objc func actualSize(_ sender: Any?) { window?.bringBack(); window?.setZoom(1) }
    @objc func zoomIn(_ sender: Any?) { window?.bringBack(); window?.zoom(by: 1.1) }
    @objc func zoomOut(_ sender: Any?) { window?.bringBack(); window?.zoom(by: 1 / 1.1) }
}
