// Spec docs/specs/g13-export-and-update-check.md (Gaia RFC-013 §6, §10), group U: the content rule that blocks
// upstream's update check.
import Foundation
import XCTest
@testable import PlutusCore

final class UpdateCheckTests: XCTestCase {
    private func rules() throws -> [[String: [String: String]]] {
        let data = Data(UpdateCheck.ruleList().utf8)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [[String: [String: String]]])
    }

    private func filter() throws -> NSRegularExpression {
        let f = try XCTUnwrap(try rules().first?["trigger"]?["url-filter"])
        // WebKit's url-filter is a subset of JavaScript's syntax; NSRegularExpression reads it the same way.
        return try NSRegularExpression(pattern: f, options: [.caseInsensitive])
    }

    private func blocks(_ s: String) throws -> Bool {
        let r = try filter()
        return r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    func testU1ValidJSONOneBlockRule() throws {
        let r = try rules()
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0]["action"], ["type": "block"])
        XCTAssertEqual(r[0]["trigger"]?.keys.sorted(), ["url-filter"])
    }

    func testU2AddressFromSite() throws {
        XCTAssertEqual(Site.checkUpdate.absoluteString, "\(Site.origin)/api/v1/app/check-update")
        XCTAssertEqual(Site.origin, "http://\(Site.host):\(Site.port)")
        XCTAssertEqual(Site.home.absoluteString, "\(Site.origin)/")
        XCTAssertEqual(Site.health.absoluteString, "\(Site.origin)/api/v1/healthz")
        let f = UpdateCheck.urlFilter
        XCTAssertEqual(f, "^http://127\\.0\\.0\\.1:\(Site.port)/api/v1/app/check-update(\\?.*)?$")
    }

    func testU3BlocksTheCheck() throws {
        let o = Site.origin
        XCTAssertTrue(try blocks("\(o)/api/v1/app/check-update"))
        XCTAssertTrue(try blocks("\(o)/api/v1/app/check-update?force=true"))
        XCTAssertTrue(try blocks("\(o)/api/v1/app/check-update?currentVersion=3.14.0&target=web"))
    }

    func testU4LeavesTheRest() throws {
        let o = Site.origin
        for s in [
            "\(o)/api/v1/app/info",
            "\(o)/api/v1/settings/auto-update-enabled",
            "\(o)/api/v1/addons/store/check-update",
            "\(o)/api/v1/app/check-update-later",
            "\(o)/",
            "\(o)/settings/about",
            "http://127.0.0.1:9999/api/v1/app/check-update",
            "https://wealthfolio.app/releases/web-docker/aarch64/3.14.0",
            "http://127x0x0x1:\(Site.port)/api/v1/app/check-update",
        ] {
            XCTAssertFalse(try blocks(s), s)
        }
    }

    func testU5Escape() {
        XCTAssertEqual(UpdateCheck.escape("a.b?c(d)"), "a\\.b\\?c\\(d\\)")
    }
}
