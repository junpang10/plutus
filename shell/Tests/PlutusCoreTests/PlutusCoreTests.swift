// Spec docs/specs/g6-07-plutus-app.md §7.1: groups S, D, A, E, L.
import Foundation
import XCTest
@testable import PlutusCore

private func u(_ s: String) -> URL { URL(string: s)! }

// The repository's packages/wealthfolio/upstream.toml, from this file's place.
private let repoUpstream = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("upstream.toml")

final class SiteTests: XCTestCase {
    func testS1Inside() {
        XCTAssertEqual(Site.classify(u("http://127.0.0.1:8080/")), .inside)
        XCTAssertEqual(Site.classify(u("http://127.0.0.1:8080/activities/import?x=1#a")), .inside)
    }
    func testS2NoSlash() { XCTAssertEqual(Site.classify(u("http://127.0.0.1:8080")), .inside) }
    func testS3Blob() { XCTAssertEqual(Site.classify(u("blob:http://127.0.0.1:8080/0b2c-11")), .inside) }
    func testS4PageOwn() {
        for s in ["about:blank", "about:srcdoc", "data:text/plain,x"] {
            XCTAssertEqual(Site.classify(u(s)), .inside, s)
        }
    }
    func testS5Outside() {
        for s in ["https://wealthfolio.app/", "https://github.com/x"] {
            XCTAssertEqual(Site.classify(u(s)), .outside, s)
        }
    }
    func testS6OtherHostPortScheme() {
        for s in ["http://localhost:8080/", "http://127.0.0.1:8081/", "http://127.0.0.1/", "https://127.0.0.1:8080/"] {
            XCTAssertEqual(Site.classify(u(s)), .outside, s)
        }
    }
    func testS7Mailto() { XCTAssertEqual(Site.classify(u("mailto:a@b.c")), .outside) }
    func testS8Javascript() {
        XCTAssertEqual(Site.classify(u("javascript:void(0)")), .ignore)
        XCTAssertEqual(Site.classify(nil), .ignore)
    }
    // Gaia RFC-015 §5 (SEC-08): only http, https and mailto leave the window; a foreign blob and every other
    // scheme are ignored.
    func testS9ForeignBlob() { XCTAssertEqual(Site.classify(u("blob:https://example.com/x")), .ignore) }
    func testS11OtherSchemesIgnored() {
        for s in [
            "file:///etc/passwd", "smb://server/share", "afp://server/x", "ftp://example.com/x",
            "x-apple.systempreferences:com.apple.preference.security", "facetime://a@b.c", "tel:123",
            "sms:123", "ssh://host", "vnc://host", "itms-services://?action=download-manifest",
            "zoommtg://x", "FILE:///tmp/x",
        ] {
            XCTAssertEqual(Site.classify(u(s)), .ignore, s)
        }
    }
    func testS12OutsideSchemesCaseInsensitive() {
        for s in ["HTTPS://example.com/", "MailTo:a@b.c", "HTTP://example.com/"] {
            XCTAssertEqual(Site.classify(u(s)), .outside, s)
        }
    }
    func testS10Home() {
        XCTAssertEqual(Site.home.absoluteString, "http://127.0.0.1:8080/")
        XCTAssertEqual(Site.classify(Site.home), .inside)
    }
}

final class DownloadNameTests: XCTestCase {
    private func name(_ s: String, _ taken: [String]) -> String? {
        DownloadName.unique(s, exists: { taken.contains($0) })
    }
    func testD1() { XCTAssertEqual(name("a.csv", []), "a.csv") }
    func testD2() { XCTAssertEqual(name("a.csv", ["a.csv"]), "a-2.csv") }
    func testD3() { XCTAssertEqual(name("a.csv", ["a.csv", "a-2.csv"]), "a-3.csv") }
    func testD4() {
        XCTAssertEqual(name("wealthfolio-export_2026-11-27.zip", ["wealthfolio-export_2026-11-27.zip"]),
                       "wealthfolio-export_2026-11-27-2.zip")
    }
    func testD5() { XCTAssertEqual(name("README", ["README"]), "README-2") }
    func testD6() { XCTAssertEqual(name("../../etc/passwd", []), "passwd") }
    func testD7() { XCTAssertEqual(name(".hidden.csv", []), "hidden.csv") }
    func testD8() {
        for s in ["", "/", "..", "  "] { XCTAssertEqual(name(s, []), "download", s) }
    }
    func testD9() { XCTAssertEqual(name("a.tar.gz", ["a.tar.gz"]), "a.tar-2.gz") }
    func testD10() {
        let taken = Set(["a.csv"] + (2...9999).map { "a-\($0).csv" })
        XCTAssertNil(DownloadName.unique("a.csv", exists: { taken.contains($0) }))
    }
    func testD11() { XCTAssertEqual(name("a\nb:c.csv", []), "ab-c.csv") }
}

final class AboutTests: XCTestCase {
    private func repo() throws -> Upstream {
        Upstream.parse(try String(contentsOf: repoUpstream, encoding: .utf8))
    }
    func testA1RepositoryFile() throws {
        let up = try repo()
        XCTAssertEqual(up.version, "3.14.0")
        XCTAssertEqual(up.commit, "f6b68c2515c666d6e576215373118621af8c91e0")
        XCTAssertEqual(up.source, "https://github.com/wealthfolio/wealthfolio")
    }
    func testA2Chinese() throws {
        XCTAssertEqual(About.lines(try repo(), .zh), [
            "Forked from Wealthfolio",
            "上游版本 3.14.0（提交 f6b68c2515c6）",
            "许可证 AGPL-3.0；源码在 github.com/junpang10/plutus，也随包在 source/ 里",
            "Wealthfolio is a trademark of Teymz Inc.",
        ])
    }
    func testA3English() throws {
        XCTAssertEqual(About.lines(try repo(), .en), [
            "Forked from Wealthfolio",
            "Upstream version 3.14.0 (commit f6b68c2515c6)",
            "Licence AGPL-3.0; source at github.com/junpang10/plutus and in source/ of the package",
            "Wealthfolio is a trademark of Teymz Inc.",
        ])
    }
    func testA4Link() {
        XCTAssertEqual(About.link.absoluteString, "https://wealthfolio.app")
        XCTAssertEqual(About.linkText, "Wealthfolio")
        XCTAssertTrue(About.lines(Upstream(), .zh)[0].hasSuffix(About.linkText))
    }
    func testA5Missing() {
        XCTAssertEqual(About.lines(Upstream.parse(""), .zh)[1], "上游版本未知")
        XCTAssertEqual(About.lines(Upstream.parse("version = \"3.13.1\"\n"), .en)[1], "Upstream version unknown")
        XCTAssertEqual(About.lines(Upstream.parse(""), .en).count, 4)
    }
    func testA6Comments() {
        let up = Upstream.parse("""
        # version = "x"
        version = "1.2.3"  # trailing
        commit = 'abcdef0123456789'
          repo="https://e.x/y"
        node_sha256 = "zz"
        """)
        XCTAssertEqual(up.version, "1.2.3")
        XCTAssertEqual(up.commit, "abcdef0123456789")
        XCTAssertEqual(up.source, "https://e.x/y")
    }
}

final class ErrorPageTests: XCTestCase {
    func testE1Chinese() {
        let h = ErrorPage.html(.zh)
        for s in ["连不上 Wealthfolio", "在 Synapse 的平台页看 Wealthfolio 的状态", "重试", "http://127.0.0.1:8080/"] {
            XCTAssertTrue(h.contains(s), s)
        }
    }
    func testE2English() {
        let h = ErrorPage.html(.en)
        for s in ["Cannot reach Wealthfolio", "Synapse", "Platform", "Retry"] { XCTAssertTrue(h.contains(s), s) }
    }
    func testE3NoExternalResources() {
        for l in [Lang.zh, .en] {
            let h = ErrorPage.html(l)
            XCTAssertFalse(h.contains("<script src"))
            XCTAssertFalse(h.contains("<link"))
            XCTAssertFalse(h.contains("<img"))
            XCTAssertFalse(h.contains("https://"))
            XCTAssertEqual(h.components(separatedBy: "http://").count - 1,
                           h.components(separatedBy: "http://127.0.0.1:8080/").count - 1)
        }
    }
    func testE4Retry() {
        XCTAssertEqual(ErrorPage.handler, "plutus")
        for l in [Lang.zh, .en] {
            XCTAssertTrue(ErrorPage.html(l).contains("window.webkit.messageHandlers.plutus.postMessage('retry')"))
        }
    }
    func testE5WhichErrors() {
        let ns = NSURLErrorDomain
        for c in [NSURLErrorCannotConnectToHost, NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost,
                  NSURLErrorCannotFindHost, NSURLErrorNotConnectedToInternet, NSURLErrorCannotLoadFromNetwork] {
            XCTAssertTrue(ErrorPage.isUnreachable(domain: ns, code: c), "\(c)")
        }
        XCTAssertFalse(ErrorPage.isUnreachable(domain: ns, code: NSURLErrorCancelled))
        XCTAssertFalse(ErrorPage.isUnreachable(domain: "WebKitErrorDomain", code: 102))
    }
}

final class LangTests: XCTestCase {
    func testL1() {
        for p in [["zh-Hans-CN"], ["zh-Hant"], ["zh"], ["zh-Hans", "en"]] { XCTAssertEqual(Lang.from(preferred: p), .zh) }
    }
    func testL2() {
        for p in [["en-US"], ["ja"], [], ["en", "zh-Hans"]] { XCTAssertEqual(Lang.from(preferred: p), .en) }
    }
    func testL3EveryTextBothLanguages() {
        let same: Set<Text> = [.appName, .showWindow]
        for t in Text.allCases {
            XCTAssertFalse(t.s(.zh).isEmpty, "\(t)")
            XCTAssertFalse(t.s(.en).isEmpty, "\(t)")
            if !same.contains(t) { XCTAssertNotEqual(t.s(.zh), t.s(.en), "\(t)") }
        }
        XCTAssertEqual(Text.appName.s(.zh), "Plutus")
    }
    func testL4Toast() {
        XCTAssertEqual(Text.saved("a-2.csv", .zh), "已存到「下载」：a-2.csv")
        XCTAssertEqual(Text.saved("a-2.csv", .en), "Saved to Downloads: a-2.csv")
        XCTAssertTrue(Text.saveFailed("x", .zh).contains("x"))
    }
}

// Spec §3.12 (2026-11-27 patch): closing the window does not quit; W group.
final class WindowLifeTests: XCTestCase {
    func testW1ClosingTheWindowDoesNotQuit() {
        XCTAssertFalse(WindowLife.terminatesAfterLastWindowClosed)
    }
    func testW2ReopenWhenThePageIsShownAndHealthy() {
        XCTAssertEqual(WindowLife.onShow(healthy: true, showingError: false), .keep)
    }
    func testW3ReopenWhenThePageIsShownButUnreachable() {
        XCTAssertEqual(WindowLife.onShow(healthy: false, showingError: false), .showError)
    }
    func testW4ReopenOnTheErrorPage() {
        XCTAssertEqual(WindowLife.onShow(healthy: true, showingError: true), .retry)
        XCTAssertEqual(WindowLife.onShow(healthy: false, showingError: true), .keep)
    }
    func testW5WindowMenuItem() {
        XCTAssertEqual(Text.showWindow.s(.zh), "Plutus")
        XCTAssertEqual(Text.showWindow.s(.en), "Plutus")
        XCTAssertEqual(WindowLife.showWindowKey, "1")
    }
}

// Downloads finished while the window is closed (spec §3.3): kept, shown once when it opens.
final class PendingNoticeTests: XCTestCase {
    func testN1NothingPending() {
        var p = PendingNotices()
        XCTAssertNil(p.take(.zh))
    }
    func testN2OneFile() {
        var p = PendingNotices()
        p.saved("a.csv")
        XCTAssertEqual(p.take(.zh), "已存到「下载」：a.csv")
        XCTAssertNil(p.take(.zh), "shown once")
    }
    func testN3SeveralFiles() {
        var p = PendingNotices()
        p.saved("a.csv")
        p.saved("a-2.csv")
        p.saved("b.zip")
        XCTAssertEqual(p.take(.zh), "已存到「下载」：3 个文件，最后一个是 b.zip")
        p.saved("a.csv")
        p.saved("b.zip")
        XCTAssertEqual(p.take(.en), "Saved to Downloads: 2 files, the last one b.zip")
    }
    func testN4FailureKeptToo() {
        var p = PendingNotices()
        p.failed("disk full")
        XCTAssertEqual(p.take(.en), "Could not save: disk full")
        p.saved("a.csv")
        p.failed("x")
        XCTAssertEqual(p.take(.zh), "已存到「下载」：a.csv；没能存下：x")
    }
}

// The About panel's text once (spec §3.8, 2026-11-27 patch).
final class AboutOnceTests: XCTestCase {
    func testA7NoCopyrightLineInInfoPlist() throws {
        let plist = repoUpstream.deletingLastPathComponent().appendingPathComponent("shell/Info.plist.in")
        let text = try String(contentsOf: plist, encoding: .utf8)
        XCTAssertFalse(text.contains("NSHumanReadableCopyright"))
    }
    func testA8EachLineOnce() {
        for l in [Lang.zh, .en] {
            let all = About.lines(Upstream(version: "1", commit: "abc"), l).joined(separator: "\n")
            XCTAssertEqual(all.components(separatedBy: "Forked from").count - 1, 1)
            XCTAssertEqual(all.components(separatedBy: "Teymz Inc.").count - 1, 1)
        }
    }
}
