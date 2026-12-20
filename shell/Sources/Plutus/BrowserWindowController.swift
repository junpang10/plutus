import AppKit
import os
import PlutusCore
import WebKit

/// The one window (spec G6-07 §3): the web view, the policies for inside and outside addresses, the open
/// panel, downloads into ~/Downloads, the error page and its health probe, the toast.
@MainActor
final class BrowserWindowController: NSWindowController, NSWindowDelegate {
    private let lang: Lang
    private let webView: DropWebView
    private let toast = Toast()
    private let downloads: Downloads
    private var showingError = false
    /// The inside address that failed, for Retry.
    private var failedURL: URL?
    private var probe: Timer?
    /// Download notices while the window is closed (spec §3.3, §3.12).
    private var pending = PendingNotices()
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.timeoutIntervalForRequest = 2
        return URLSession(configuration: c)
    }()
    private let bridge = Bridge()
    /// Spec G13-04: no page loads before the update-check rule is in place (or failed to compile).
    private var rulesSettled = false
    private var queued: URL?
    private static let log = Logger(subsystem: "local.gaia.Plutus", category: "rules")

    init(lang: Lang) {
        self.lang = lang
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Plutus"
        config.preferences.isElementFullscreenEnabled = true
        config.userContentController.add(bridge, name: ErrorPage.handler)
        webView = DropWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = false
        downloads = Downloads(lang: lang)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = Text.appName.s(lang)
        window.minSize = NSSize(width: 640, height: 480)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.tabbingMode = .disallowed
        // Spec §3.12: closing only hides it; the web view, its page and sign-in stay. Our own 「窗口 › Plutus」
        // item stands for it in the Window menu, so the system's list does not show it twice.
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.center()
        // Spec §3.5: position and size remembered in Plutus's own UserDefaults.
        window.setFrameAutosaveName("PlutusMainWindow")

        let content = NSView()
        webView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(webView)
        toast.install(in: content)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            webView.topAnchor.constraint(equalTo: content.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        super.init(window: window)
        window.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        bridge.owner = self
        webView.onDrop = { [weak self] urls, point in self?.caught(urls, at: point) ?? false }
        downloads.onSaved = { [weak self] url in
            guard let self else { return }
            if self.isShown { self.toast.show(Text.saved(url.lastPathComponent, lang), reveal: url) }
            else { self.pending.saved(url.lastPathComponent) }
        }
        downloads.onFailed = { [weak self] why in
            guard let self else { return }
            if self.isShown { self.toast.show(Text.saveFailed(why, lang), reveal: nil) } else { self.pending.failed(why) }
        }
        load(Site.home)
        installRules()
    }

    /// Gaia RFC-013 §6: block upstream's update check, then load what was asked for. A rule that does not compile
    /// never keeps the page from loading: one line to the system log, and the page loads as before.
    private func installRules() {
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: UpdateCheck.identifier, encodedContentRuleList: UpdateCheck.ruleList()
        ) { list, error in
            MainActor.assumeIsolated {
                if let list {
                    self.webView.configuration.userContentController.add(list)
                } else {
                    Self.log.error("update-check rule not installed: \(error?.localizedDescription ?? "no list", privacy: .public)")
                }
                self.rulesSettled = true
                if let url = self.queued {
                    self.queued = nil
                    self.load(url)
                }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: the window's life (spec §3.12)

    /// On screen (not closed, not in the Dock as a minimized window).
    var isShown: Bool { window?.isVisible == true && window?.isMiniaturized == false }

    /// Dock icon, opened again from outside, 「窗口 › Plutus」: the same window with the same page; when it was
    /// closed, a health check decides whether the page stays or the error page shows; kept notices are shown.
    func bringBack() {
        guard let window else { return }
        let wasShown = isShown
        if window.isMiniaturized { window.deminiaturize(nil) }
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        guard !wasShown else { return }
        if let line = pending.take(lang) { toast.show(line, reveal: nil) }
        checkHealth { [weak self] healthy in
            guard let self else { return }
            switch WindowLife.onShow(healthy: healthy, showingError: self.showingError) {
            case .keep: if self.showingError { self.startProbe() }
            case .showError: self.showError(for: self.webView.url)
            case .retry: self.retry()
            }
        }
    }

    // MARK: commands

    func load(_ url: URL) {
        guard rulesSettled else { queued = url; return }
        webView.load(URLRequest(url: url))
    }

    func reload() {
        if showingError { retry() } else { webView.reload() }
    }

    func goBack() { if webView.canGoBack { webView.goBack() } }
    func goForward() { if webView.canGoForward { webView.goForward() } }
    func goHome() { load(Site.home) }

    func setZoom(_ z: CGFloat) { webView.pageZoom = min(3, max(0.5, z)) }
    func zoom(by f: CGFloat) { setZoom(webView.pageZoom * f) }

    func retry() {
        load(failedURL ?? Site.home)
    }

    // MARK: the error page (spec §3.6)

    fileprivate func showError(for url: URL?) {
        if let url, Site.classify(url) == .inside, url.scheme == "http" { failedURL = url }
        showingError = true
        webView.loadHTMLString(ErrorPage.html(lang), baseURL: nil)
        startProbe()
    }

    private func leftErrorPage() {
        showingError = false
        probe?.invalidate()
        probe = nil
    }

    private func startProbe() {
        guard probe == nil else { return }
        probe = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHealth() }
        }
    }

    private func checkHealth() {
        checkHealth { [weak self] ok in
            guard ok, let self, self.showingError else { return }
            self.retry()
        }
    }

    /// GET /api/v1/healthz, 2 seconds at most; `done` on the main actor with whether it was 200.
    private func checkHealth(_ done: @escaping @MainActor (Bool) -> Void) {
        var request = URLRequest(url: Site.health)
        request.timeoutInterval = 2
        session.dataTask(with: request) { _, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            Task { @MainActor in done(ok) }
        }.resume()
    }

    fileprivate func handle(message: String) {
        if message == ErrorPage.retryMessage { retry() }
    }

    // MARK: NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        // Spec §3.12: the frame is saved now, not at quit; no checks while nobody looks (bringBack checks).
        window?.saveFrame(usingName: "PlutusMainWindow")
        probe?.invalidate()
        probe = nil
    }
}

// MARK: - navigation (spec §3.4)

extension BrowserWindowController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        if action.shouldPerformDownload { return (.download, preferences) }
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        switch Site.classify(action.request.url) {
        case .inside:
            return (.allow, preferences)
        case .ignore:
            return (.cancel, preferences)
        case .outside:
            // The error page itself is loaded with loadHTMLString (about:blank); everything else outside
            // goes to the browser when it is the main frame, and nowhere when it is a frame.
            if mainFrame, let url = action.request.url { NSWorkspace.shared.open(url) }
            return (.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async
        -> WKNavigationResponsePolicy
    {
        if let http = response.response as? HTTPURLResponse,
           let cd = http.value(forHTTPHeaderField: "Content-Disposition"), cd.lowercased().hasPrefix("attachment")
        {
            return .download
        }
        return response.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        downloads.track(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        downloads.track(download)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // The error page is about:blank; anything committed from the site means we are back.
        if Site.classify(webView.url) == .inside, webView.url?.scheme == "http" { leftErrorPage() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        let e = error as NSError
        guard ErrorPage.isUnreachable(domain: e.domain, code: e.code) else { return }
        let url = (e.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? webView.url
        showError(for: url)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - new windows, panels (spec §3.2, §3.4)

extension BrowserWindowController: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = action.request.url else { return nil }
        switch Site.classify(url) {
        case .inside where url.scheme == "http": load(url)
        case .outside: NSWorkspace.shared.open(url)
        default: break
        }
        return nil
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.title = Text.openPanelTitle.s(lang)
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        guard let window else { return panel.runModal() == .OK ? panel.urls : nil }
        let r = await panel.beginSheetModal(for: window)
        guard r == .OK else { return nil }
        return await clean(panel.urls, in: window)
    }

    /// RFC-007 §4.1 steps 2 to 7 (spec g7-03 §3): Hermes cleans the chosen bank statements into a temporary
    /// directory, the user confirms, and the cleaned or the original files go back to the page.
    private func clean(_ chosen: [URL], in window: NSWindow) async -> [URL]? {
        switch await cleanStep(chosen) {
        case .handBack(let urls, _):
            return urls
        case .confirm(let c):
            let choice = await ConfirmSheet.run(c, lang: lang, on: window)
            return CleanFlow.handBack(c, choice)
        }
    }

    private var hermes: URL { HermesRunner.location(home: FileManager.default.homeDirectoryForCurrentUser) }

    /// Runs Hermes off the main thread; logs and shows the notice (counts and kinds only, RFC §4.9).
    private func cleanStep(_ chosen: [URL]) async -> CleanFlow.Step {
        let hermes = hermes
        let present = HermesRunner.isPresent(hermes)
        let root = CleanCache.root(home: FileManager.default.homeDirectoryForCurrentUser)
        let step = await Task.detached {
            CleanFlow.run(chosen: chosen, hermesPresent: present) { files in
                guard let dir = try? CleanCache.makeRun(in: root) else { return .crashed }
                return HermesRunner(executable: hermes).clean(files, out: dir)
            }
        }.value
        switch step {
        case .handBack(_, let notice):
            if notice {
                CleanLog.log.notice("hermes: no usable reply, originals handed back")
                toast.show(CleanText.failedNotice(lang), reveal: nil)
            }
        case .confirm(let c):
            CleanLog.log.notice("\(c.logLine, privacy: .public)")
        }
        return step
    }

    // MARK: drops (RFC-007 §4.7, spec g7-04)

    /// Called by the web view for a drop of files; true when Plutus takes it over (the page gets nothing now).
    fileprivate func caught(_ urls: [URL], at point: CGPoint) -> Bool {
        guard DropFlow.intercepts(urls, hermesPresent: HermesRunner.isPresent(hermes)), let window else { return false }
        let zoom = webView.pageZoom
        let css = CGPoint(x: point.x / zoom, y: point.y / zoom)
        Task { @MainActor in
            let outcome: DropFlow.Outcome
            switch await cleanStep(urls) {
            case .confirm(let c): outcome = .confirmed(c, await ConfirmSheet.run(c, lang: lang, on: window))
            case let step: outcome = .direct(step)
            }
            await put(DropFlow.toPut(outcome), at: css)
        }
        return true
    }

    /// The synthetic drop: the files' bytes go to the page as arguments of DropFlow.script.
    private func put(_ urls: [URL], at p: CGPoint) async {
        guard !urls.isEmpty else { return }
        let files: [[String: String]] = urls.compactMap { u in
            guard let d = try? Data(contentsOf: u) else { return nil }
            return ["name": u.lastPathComponent, "type": DropFlow.mime(u), "b64": d.base64EncodedString()]
        }
        if files.count < urls.count { CleanLog.log.error("drop: \(urls.count - files.count) file(s) could not be read") }
        guard !files.isEmpty else { return }
        do {
            _ = try await webView.callAsyncJavaScript(DropFlow.script, arguments: ["files": files, "x": p.x, "y": p.y],
                                                      contentWorld: .page)
        } catch {
            CleanLog.log.error("drop: the page did not take the files")
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: Text.ok.s(lang))
        if let window { _ = await a.beginSheetModal(for: window) } else { a.runModal() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: Text.ok.s(lang))
        a.addButton(withTitle: Text.cancel.s(lang))
        let r: NSApplication.ModalResponse
        if let window { r = await a.beginSheetModal(for: window) } else { r = a.runModal() }
        return r == .alertFirstButtonReturn
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        let a = NSAlert()
        a.messageText = prompt
        let field = NSTextField(string: defaultText ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        a.accessoryView = field
        a.addButton(withTitle: Text.ok.s(lang))
        a.addButton(withTitle: Text.cancel.s(lang))
        let r: NSApplication.ModalResponse
        if let window { r = await a.beginSheetModal(for: window) } else { r = a.runModal() }
        return r == .alertFirstButtonReturn ? field.stringValue : nil
    }
}

/// The error page's Retry (a separate object: the content controller keeps its handlers strongly).
@MainActor
private final class Bridge: NSObject, WKScriptMessageHandler {
    weak var owner: BrowserWindowController?

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        // Only the error page (about:blank, loaded by Plutus) may ask; the site cannot reach this.
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.scheme != "http",
              let body = message.body as? String else { return }
        owner?.handle(message: body)
    }
}


/// The web view, with drops of files offered to Plutus first (RFC-007 §4.7; the trial in spec g7-04 §2).
@MainActor
final class DropWebView: WKWebView {
    /// The dropped files and the point in the view's own coordinates (top-left origin); true takes the drop over.
    var onDrop: (([URL], CGPoint) -> Bool)?

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                          options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let v = convert(sender.draggingLocation, from: nil)
        let point = CGPoint(x: v.x, y: isFlipped ? v.y : bounds.height - v.y)
        if !urls.isEmpty, let onDrop, onDrop(urls, point) {
            // The page saw dragenter and dragover; let it end its drag state as if the drag left.
            super.draggingExited(sender)
            return true
        }
        return super.performDragOperation(sender)
    }
}
