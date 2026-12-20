import Foundation

/// The window's life (spec G6-07 §3.12, the owner's decision of 2026-11-27): closing the window does not quit;
/// the app stays in the Dock with its web view (same page, same sign-in) until ⌘Q.
public enum WindowLife {
    public static let terminatesAfterLastWindowClosed = false
    /// 「窗口 › Plutus」 is ⌘1 (⌘0 is Actual Size).
    public static let showWindowKey = "1"

    public enum OnShow: Equatable, Sendable {
        /// Show the window as it was, nothing reloaded.
        case keep
        /// The site page was showing but nothing answers now: the error page.
        case showError
        /// The error page was showing and the service is back: go in.
        case retry
    }

    /// What to do when the window comes back, from a health check made just then.
    public static func onShow(healthy: Bool, showingError: Bool) -> OnShow {
        switch (healthy, showingError) {
        case (true, false), (false, true): .keep
        case (false, false): .showError
        case (true, true): .retry
        }
    }
}

/// Download notices that came while the window was closed (spec §3.3): kept, and shown once, as one line,
/// when the window opens. No window, sound or Dock bounce for them.
public struct PendingNotices: Sendable {
    private var saved: [String] = []
    private var failures: [String] = []

    public init() {}

    public mutating func saved(_ name: String) { saved.append(name) }
    public mutating func failed(_ why: String) { failures.append(why) }

    public var isEmpty: Bool { saved.isEmpty && failures.isEmpty }

    /// The line to show, then nothing is pending; nil when nothing was.
    public mutating func take(_ l: Lang) -> String? {
        defer { saved = []; failures = [] }
        var parts: [String] = []
        if saved.count == 1 {
            parts.append(Text.saved(saved[0], l))
        } else if let last = saved.last {
            parts.append(l.pick("已存到「下载」：\(saved.count) 个文件，最后一个是 \(last)",
                                "Saved to Downloads: \(saved.count) files, the last one \(last)"))
        }
        if let why = failures.last { parts.append(Text.saveFailed(why, l)) }
        return parts.isEmpty ? nil : parts.joined(separator: l.pick("；", "; "))
    }
}
