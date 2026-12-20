// Spec docs/specs/g7-03-clean-on-choose.md §5: group H (RFC-007 §6 G7-03, one test per case, in its order),
// group R (the real runner against tiny scripts), group K (the temporary directory), group T (the texts).
import Foundation
import XCTest
@testable import PlutusCore

private func f(_ p: String) -> URL { URL(fileURLWithPath: p) }

/// A stand-in for Hermes: records each call and answers with what the test gives it.
private final class FakeHermes: @unchecked Sendable {
    var calls: [[URL]] = []
    let answer: ([URL]) -> HermesRun
    init(_ answer: @escaping ([URL]) -> HermesRun) { self.answer = answer }
    func call(_ files: [URL]) -> HermesRun { calls.append(files); return answer(files) }
}

/// One `results` item as Hermes's --json writes it (RFC-007 §4.3).
private func item(_ path: String, _ status: String, reason: String = "", adapter: String? = "chase_card",
                  label: String? = "Chase Credit", output: String? = nil, rows: Int = 0,
                  counts: [String: Int] = [:], drops: [String: Int] = [:], warnings: [String] = []) -> [String: Any] {
    [
        "path": path, "status": status, "reason": reason, "adapter": adapter as Any, "label": label as Any,
        "output": output as Any, "rows": rows, "counts": counts, "drops": drops, "warnings": warnings,
    ]
}

private func json(_ results: [[String: Any]], schema: Int = 1) -> Data {
    var s = ["ok": 0, "empty": 0, "skipped": 0, "failed": 0]
    for r in results { if let k = r["status"] as? String { s[k, default: 0] += 1 } }
    return try! JSONSerialization.data(withJSONObject: ["schema": schema, "results": results, "summary": s])
}

private func exited(_ code: Int32, _ results: [[String: Any]], schema: Int = 1) -> HermesRun {
    .exited(code: code, stdout: json(results, schema: schema))
}

private let out = "/tmp/run"
private let chase = "/Users/x/Downloads/Chase7205_Activity.csv"
private let chaseOut = "\(out)/Chase7205_Activity.wf.csv"
private var ok7: [String: Any] { item(chase, "ok", output: chaseOut, rows: 7, counts: ["CHARGE": 5, "PAYMENT": 2]) }
private let other = "/Users/x/Downloads/other.csv"
private var unrecognized: [String: Any] {
    item(other, "failed", reason: "unrecognized header: a,b,c", adapter: nil, label: nil)
}

private func confirm(_ step: CleanFlow.Step, file: StaticString = #filePath, line: UInt = #line) -> Confirmation? {
    if case .confirm(let c) = step { return c }
    XCTFail("expected a confirmation, got \(step)", file: file, line: line)
    return nil
}

final class CleanFlowTests: XCTestCase {
    private func run(_ chosen: [String], present: Bool = true, _ hermes: FakeHermes) -> CleanFlow.Step {
        CleanFlow.run(chosen: chosen.map(f), hermesPresent: present, call: hermes.call)
    }

    func testH1PDFNotSent() {
        let h = FakeHermes { _ in XCTFail("called"); return .timedOut }
        XCTAssertEqual(run(["/d/a.pdf"], h), .handBack([f("/d/a.pdf")], notice: false))
        XCTAssertTrue(h.calls.isEmpty)
    }

    func testH2UpperCaseCSVSent() {
        let h = FakeHermes { _ in exited(1, [item("/d/a.CSV", "failed", reason: "unrecognized header: x")]) }
        _ = run(["/d/a.CSV"], h)
        XCTAssertEqual(h.calls, [[f("/d/a.CSV")]])
        XCTAssertEqual(CleanFlow.toClean([f("/d/a.CSV"), f("/d/b.Csv"), f("/d/c.csv.txt"), f("/d/csv")]),
                       [f("/d/a.CSV"), f("/d/b.Csv")])
    }

    func testH3WfCSVNotSent() {
        let h = FakeHermes { _ in XCTFail("called"); return .timedOut }
        XCTAssertEqual(run(["/d/a.wf.csv"], h), .handBack([f("/d/a.wf.csv")], notice: false))
        XCTAssertEqual(CleanFlow.toClean([f("/d/a.WF.CSV")]), [])
        XCTAssertTrue(h.calls.isEmpty)
    }

    func testH4HermesAbsent() {
        let h = FakeHermes { _ in XCTFail("called"); return .timedOut }
        XCTAssertEqual(run([chase], present: false, h), .handBack([f(chase)], notice: false))
        XCTAssertTrue(h.calls.isEmpty)
    }

    func testH5OneOK() throws {
        let h = FakeHermes { _ in exited(0, [ok7]) }
        let c = try XCTUnwrap(confirm(run([chase], h)))
        XCTAssertEqual(c.choices, [.useCleaned, .useOriginals, .cancel])
        for l in [Lang.zh, .en] {
            let lines = c.text(l).lines
            XCTAssertEqual(lines.count, 1)
            for part in ["Chase7205_Activity.csv", "Chase Credit", "7", "CHARGE 5", "PAYMENT 2"] {
                XCTAssertTrue(lines[0].contains(part), "\(l): \(lines[0]) lacks \(part)")
            }
        }
        XCTAssertEqual(CleanFlow.handBack(c, .useCleaned), [f(chaseOut)])
        XCTAssertEqual(CleanFlow.handBack(c, .useOriginals), [f(chase)])
        XCTAssertNil(CleanFlow.handBack(c, .cancel))
    }

    func testH6OKAndUnrecognized() throws {
        let h = FakeHermes { _ in exited(1, [ok7, unrecognized]) }
        let c = try XCTUnwrap(confirm(run([chase, other], h)))
        XCTAssertEqual(c.text(.zh).lines.count, 2)
        XCTAssertTrue(c.text(.zh).lines[1].contains("other.csv"))
        XCTAssertTrue(c.text(.zh).lines[1].contains("不是认识的账单，原样导入"))
        XCTAssertTrue(c.text(.en).lines[1].contains("not a known statement, imported as is"))
        XCTAssertEqual(CleanFlow.handBack(c, .useCleaned), [f(chaseOut), f(other)])
        // Chosen the other way round: the order follows the choice.
        let h2 = FakeHermes { _ in exited(1, [unrecognized, ok7]) }
        let c2 = try XCTUnwrap(confirm(run([other, chase], h2)))
        XCTAssertEqual(CleanFlow.handBack(c2, .useCleaned), [f(other), f(chaseOut)])
    }

    func testH7NoneRecognized() {
        let second = item("/d/b.csv", "failed", reason: "cannot read: bad bytes", adapter: nil, label: nil)
        let h = FakeHermes { _ in exited(1, [unrecognized, second]) }
        XCTAssertEqual(run([other, "/d/b.csv"], h), .handBack([f(other), f("/d/b.csv")], notice: false))
    }

    func testH8Drops() throws {
        let wf = item("/d/wf.csv", "ok", adapter: "wf_checking", label: "WF Checking", output: "\(out)/wf.wf.csv",
                      rows: 10, counts: ["DEPOSIT": 4, "WITHDRAWAL": 6], drops: ["status Pending": 2])
        let c = try XCTUnwrap(confirm(run(["/d/wf.csv"], FakeHermes { _ in exited(0, [wf]) })))
        XCTAssertTrue(c.text(.zh).lines[0].contains("丢了 2 行：status Pending ×2"), c.text(.zh).lines[0])
        XCTAssertTrue(c.text(.en).lines[0].contains("dropped 2 rows: status Pending ×2"), c.text(.en).lines[0])
    }

    func testH9OnlyEmpty() throws {
        let e = item("/d/p.csv", "empty", adapter: "wf_checking", label: "WF Checking", drops: ["status Pending": 3])
        let c = try XCTUnwrap(confirm(run(["/d/p.csv"], FakeHermes { _ in exited(0, [e]) })))
        XCTAssertTrue(c.text(.zh).lines[0].contains("WF Checking"))
        XCTAssertTrue(c.text(.zh).lines[0].contains("没有可导入的行"))
        XCTAssertTrue(c.text(.zh).lines[0].contains("status Pending ×3"))
        XCTAssertTrue(c.text(.en).lines[0].contains("no rows to import"))
        XCTAssertNil(CleanFlow.handBack(c, .useCleaned))
        XCTAssertEqual(CleanFlow.handBack(c, .useOriginals), [f("/d/p.csv")])
    }

    func testH10OKAndEmpty() throws {
        let e = item("/d/p.csv", "empty", adapter: "wf_checking", label: "WF Checking", drops: ["status Pending": 3])
        let c = try XCTUnwrap(confirm(run([chase, "/d/p.csv"], FakeHermes { _ in exited(0, [ok7, e]) })))
        XCTAssertEqual(CleanFlow.handBack(c, .useCleaned), [f(chaseOut)])
        XCTAssertEqual(CleanFlow.handBack(c, .useOriginals), [f(chase), f("/d/p.csv")])
    }

    func testH11OKAndPDF() throws {
        let h = FakeHermes { _ in exited(0, [ok7]) }
        let c = try XCTUnwrap(confirm(run([chase, "/d/statement.pdf"], h)))
        XCTAssertEqual(h.calls, [[f(chase)]])
        XCTAssertEqual(c.text(.zh).lines.count, 1)
        XCTAssertEqual(CleanFlow.handBack(c, .useCleaned), [f(chaseOut), f("/d/statement.pdf")])
        XCTAssertEqual(CleanFlow.handBack(c, .useOriginals), [f(chase), f("/d/statement.pdf")])
    }

    func testH12ConfigError() throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "schema": 1, "error": "config", "message": "config.toml line 3: expected '='",
        ])
        let c = try XCTUnwrap(confirm(run([chase], FakeHermes { _ in .exited(code: 2, stdout: body) })))
        XCTAssertEqual(c.choices, [.useOriginals, .cancel])
        XCTAssertTrue(c.text(.zh).lines.isEmpty)
        XCTAssertTrue(c.text(.zh).title.contains("Hermes 的配置有错"))
        XCTAssertTrue(c.text(.zh).info.contains("config.toml line 3: expected '='"))
        XCTAssertTrue(c.text(.en).title.contains("configuration has an error"))
        XCTAssertEqual(c.text(.en).buttons, ["Use Originals", "Cancel"])
        XCTAssertEqual(CleanFlow.handBack(c, .useOriginals), [f(chase)])
        XCTAssertNil(CleanFlow.handBack(c, .cancel))
    }

    private func assertNotice(_ r: HermesRun, file: StaticString = #filePath, line: UInt = #line) {
        let step = run([chase, "/d/x.pdf"], FakeHermes { _ in r })
        XCTAssertEqual(step, .handBack([f(chase), f("/d/x.pdf")], notice: true), file: file, line: line)
    }

    func testH13aUnreadableOutput() {
        assertNotice(.exited(code: 0, stdout: Data("OK  Chase7205_Activity.csv\n".utf8)))
        assertNotice(.exited(code: 0, stdout: Data()))
        assertNotice(.exited(code: 0, stdout: Data("{\"schema\":1}".utf8)))
        // An ok without an output path, or a status nobody knows.
        assertNotice(exited(0, [item(chase, "ok", rows: 7)]))
        assertNotice(exited(0, [item(chase, "weird")]))
        // Exit 2 whose output cannot be read (spec §3.3: the output decides, not the exit code).
        assertNotice(.exited(code: 2, stdout: Data("bad".utf8)))
        assertNotice(.exited(code: 1, stdout: Data("Traceback (most recent call last):\n".utf8)))
    }

    func testH13eOutputDecidesNotExitCode() throws {
        // Readable config error under another exit code: still the config sheet.
        let body = try JSONSerialization.data(withJSONObject: ["schema": 1, "error": "config", "message": "x"])
        let c = try XCTUnwrap(confirm(run([chase], FakeHermes { _ in .exited(code: 1, stdout: body) })))
        XCTAssertEqual(c.choices, [.useOriginals, .cancel])
        // Readable results under an unexpected exit code: follow the results; the code only goes to the log.
        let c2 = try XCTUnwrap(confirm(run([chase], FakeHermes { _ in exited(3, [ok7]) })))
        XCTAssertEqual(CleanFlow.handBack(c2, .useCleaned), [f(chaseOut)])
        XCTAssertTrue(c2.logLine.hasPrefix("hermes: exit 3,"), c2.logLine)
    }

    func testH13bSchema2() {
        assertNotice(exited(0, [ok7], schema: 2))
        assertNotice(.exited(code: 2, stdout: try! JSONSerialization.data(withJSONObject: [
            "schema": 2, "error": "config", "message": "x",
        ])))
    }

    func testH13cTimeout() { assertNotice(.timedOut) }

    func testH13dCrash() { assertNotice(.crashed) }

    func testH14CountMismatch() {
        let h = FakeHermes { _ in exited(0, [ok7]) }
        XCTAssertEqual(run([chase, other], h), .handBack([f(chase), f(other)], notice: true))
        XCTAssertEqual(run([chase], FakeHermes { _ in exited(0, [ok7, unrecognized]) }),
                       .handBack([f(chase)], notice: true))
    }

    func testH15SkippedIsAsIs() throws {
        // We never send a .wf.csv, but if Hermes skips something it is handed back as it is (spec §3.2).
        let s = item(other, "skipped", reason: "already cleaned", adapter: nil, label: nil)
        XCTAssertEqual(run([other], FakeHermes { _ in exited(0, [s]) }), .handBack([f(other)], notice: false))
        let c = try XCTUnwrap(confirm(run([chase, other], FakeHermes { _ in exited(0, [ok7, s]) })))
        XCTAssertEqual(CleanFlow.handBack(c, .useCleaned), [f(chaseOut), f(other)])
    }

    func testH16WarningsAndLabelFallback() throws {
        let w = item(chase, "ok", adapter: "chase_card", label: "", output: chaseOut, rows: 1, counts: ["CHARGE": 1],
                     warnings: ["card number not in the file name"])
        let c = try XCTUnwrap(confirm(run([chase], FakeHermes { _ in exited(0, [w]) })))
        XCTAssertTrue(c.text(.zh).lines[0].contains("chase_card"))
        XCTAssertTrue(c.text(.zh).lines[0].contains("card number not in the file name"))
    }

    func testH17Summary() throws {
        // What may go into a log: counts and kinds only, never a path, label, reason or warning.
        let c = try XCTUnwrap(confirm(run([chase, other], FakeHermes { _ in exited(1, [ok7, unrecognized]) })))
        XCTAssertEqual(c.logLine, "hermes: exit 1, files 2, ok 1, empty 0, failed 1, skipped 0, rows 7")
        XCTAssertFalse(c.logLine.contains("Chase"))
    }
}

final class HermesRunnerTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("g7-runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func script(_ body: String) throws -> URL {
        let u = dir.appendingPathComponent("hermes-\(UUID().uuidString)")
        try ("#!/bin/sh\n" + body + "\n").write(to: u, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        return u
    }

    func testR1Arguments() throws {
        let s = try script("printf '%s|' \"$@\"; exit 1")
        let r = HermesRunner(executable: s, timeout: 5).clean([f("/d/a b.csv"), f("/d/c.csv")], out: f("/o/x"))
        XCTAssertEqual(r, .exited(code: 1, stdout: Data("clean|--json|--out|/o/x|/d/a b.csv|/d/c.csv|".utf8)))
    }

    func testR2Timeout() throws {
        let s = try script("exec sleep 30")
        let t0 = Date()
        XCTAssertEqual(HermesRunner(executable: s, timeout: 0.5).clean([f("/d/a.csv")], out: dir), .timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(t0), 5)
    }

    func testR3Signal() throws {
        let s = try script("kill -SEGV $$")
        XCTAssertEqual(HermesRunner(executable: s, timeout: 5).clean([f("/d/a.csv")], out: dir), .crashed)
    }

    func testR4CannotStart() {
        XCTAssertEqual(HermesRunner(executable: dir.appendingPathComponent("none"), timeout: 5)
            .clean([f("/d/a.csv")], out: dir), .crashed)
    }

    func testR5LargeOutput() throws {
        // More than a pipe holds (64 KB): read while it runs, no deadlock.
        let s = try script("head -c 300000 /dev/zero | tr '\\0' 'x'; exit 0")
        guard case .exited(0, let d) = HermesRunner(executable: s, timeout: 5).clean([], out: dir) else {
            return XCTFail("not exited 0")
        }
        XCTAssertEqual(d.count, 300_000)
    }

    func testR6StderrNotKept() throws {
        let s = try script("echo secret-line >&2; printf ok")
        XCTAssertEqual(HermesRunner(executable: s, timeout: 5).clean([], out: dir),
                       .exited(code: 0, stdout: Data("ok".utf8)))
    }

    func testR7Location() {
        XCTAssertEqual(HermesRunner.location(home: f("/Users/x")).path, "/Users/x/.gaia/bin/hermes")
        XCTAssertFalse(HermesRunner.isPresent(dir.appendingPathComponent("none")))
        let plain = dir.appendingPathComponent("plain")
        FileManager.default.createFile(atPath: plain.path, contents: Data(), attributes: [.posixPermissions: 0o644])
        XCTAssertFalse(HermesRunner.isPresent(plain))
        XCTAssertTrue(HermesRunner.isPresent(try script("exit 0")))
        XCTAssertFalse(HermesRunner.isPresent(dir))
    }
}

final class CleanCacheTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("g7-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    private func mode(_ u: URL) throws -> Int {
        try (FileManager.default.attributesOfItem(atPath: u.path)[.posixPermissions] as! NSNumber).intValue & 0o777
    }

    func testK1NewDirectory0700() throws {
        let root = CleanCache.root(home: home)
        XCTAssertEqual(root.path, home.path + "/Library/Caches/Plutus/hermes")
        let a = try CleanCache.makeRun(in: root)
        let b = try CleanCache.makeRun(in: root)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.deletingLastPathComponent().standardizedFileURL, root.standardizedFileURL)
        XCTAssertEqual(try mode(a), 0o700)
        XCTAssertEqual(try mode(root), 0o700)
    }

    func testK2Sweep() throws {
        let root = CleanCache.root(home: home)
        let now = Date()
        let old = try CleanCache.makeRun(in: root)
        let young = try CleanCache.makeRun(in: root)
        let edge = try CleanCache.makeRun(in: root)
        FileManager.default.createFile(atPath: old.appendingPathComponent("a.wf.csv").path, contents: Data("x".utf8))
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-25 * 3600)], ofItemAtPath: old.path)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-23 * 3600)], ofItemAtPath: young.path)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-24 * 3600 + 60)], ofItemAtPath: edge.path)
        let removed = CleanCache.sweep(root: root, now: now)
        XCTAssertEqual(removed.map(\.lastPathComponent), [old.lastPathComponent])
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: young.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: edge.path))
    }

    func testK3SweepWithoutRoot() {
        XCTAssertEqual(CleanCache.sweep(root: CleanCache.root(home: home), now: Date()), [])
    }
}

final class CleanTextTests: XCTestCase {
    func testT1BothLanguages() throws {
        let e = item("/d/p.csv", "empty", adapter: "wf_checking", label: "WF Checking", drops: ["status Pending": 3])
        let bad = item("/d/b.csv", "failed", reason: "cannot read: bad bytes", adapter: nil, label: nil)
        let c = try XCTUnwrap(confirm(CleanFlow.run(
            chosen: [f(chase), f("/d/p.csv"), f(other), f("/d/b.csv")], hermesPresent: true,
            call: { _ in exited(1, [ok7, e, unrecognized, bad]) })))
        let zh = c.text(.zh), en = c.text(.en)
        XCTAssertEqual(zh.lines.count, 4)
        XCTAssertTrue(zh.lines[3].contains("读不了，原样导入"))
        XCTAssertTrue(en.lines[3].contains("cannot be read, imported as is"))
        XCTAssertEqual(zh.buttons, ["用清洗后的", "用原文件", "取消"])
        XCTAssertEqual(en.buttons, ["Use Cleaned", "Use Originals", "Cancel"])
        for (a, b) in [(zh.title, en.title), (zh.info, en.info)] + zip(zh.lines, en.lines).map({ ($0, $1) }) {
            XCTAssertFalse(a.isEmpty)
            XCTAssertFalse(b.isEmpty)
            XCTAssertNotEqual(a, b)
        }
    }

    func testT2Notices() {
        XCTAssertEqual(CleanText.failedNotice(.zh), "清洗没成功，用的是原文件")
        XCTAssertEqual(CleanText.failedNotice(.en), "Cleaning did not work; the original files were used")
    }
}

// Spec docs/specs/g7-04-drop.md §4: group P (drops, the trial worked; same shape as group H).
final class DropFlowTests: XCTestCase {
    func testP1PDFNotIntercepted() {
        XCTAssertFalse(DropFlow.intercepts([f("/d/a.pdf")], hermesPresent: true))
    }

    func testP2UpperCaseCSVIntercepted() {
        XCTAssertTrue(DropFlow.intercepts([f("/d/a.CSV")], hermesPresent: true))
        XCTAssertTrue(DropFlow.intercepts([f("/d/a.pdf"), f("/d/b.csv")], hermesPresent: true))
    }

    func testP3WfCSVNotIntercepted() {
        XCTAssertFalse(DropFlow.intercepts([f("/d/a.wf.csv")], hermesPresent: true))
    }

    func testP4HermesAbsentNotIntercepted() {
        XCTAssertFalse(DropFlow.intercepts([f(chase)], hermesPresent: false))
        XCTAssertFalse(DropFlow.intercepts([], hermesPresent: true))
    }

    func testP5InterceptedOK() throws {
        // After the drop is caught, the same flow and sheet as the open panel; what is put into the page is
        // what the panel would hand back.
        let c = try XCTUnwrap(confirm(CleanFlow.run(chosen: [f(chase), f("/d/x.pdf")], hermesPresent: true,
                                                    call: { _ in exited(0, [ok7]) })))
        XCTAssertEqual(DropFlow.toPut(.confirmed(c, .useCleaned)), [f(chaseOut), f("/d/x.pdf")])
        XCTAssertEqual(DropFlow.toPut(.confirmed(c, .useOriginals)), [f(chase), f("/d/x.pdf")])
        XCTAssertEqual(DropFlow.toPut(.confirmed(c, .cancel)), [])
    }

    func testP6InterceptedNothingRecognized() {
        let step = CleanFlow.run(chosen: [f(other)], hermesPresent: true, call: { _ in exited(1, [unrecognized]) })
        XCTAssertEqual(step, .handBack([f(other)], notice: false))
        XCTAssertEqual(DropFlow.toPut(.direct(step)), [f(other)])
    }

    func testP7InterceptedHermesFailed() {
        let step = CleanFlow.run(chosen: [f(chase)], hermesPresent: true, call: { _ in .timedOut })
        XCTAssertEqual(step, .handBack([f(chase)], notice: true))
        XCTAssertEqual(DropFlow.toPut(.direct(step)), [f(chase)])
    }

    func testP8EmptyOnlyCleanedIsNothing() throws {
        let e = item("/d/p.csv", "empty", adapter: "wf_checking", label: "WF Checking")
        let c = try XCTUnwrap(confirm(CleanFlow.run(chosen: [f("/d/p.csv")], hermesPresent: true,
                                                    call: { _ in exited(0, [e]) })))
        XCTAssertEqual(DropFlow.toPut(.confirmed(c, .useCleaned)), [])
    }

    func testP9Script() {
        let s = DropFlow.script
        for part in ["elementFromPoint", "DataTransfer", "'dragenter'", "'dragover'", "'drop'", "atob(", "files"] {
            XCTAssertTrue(s.contains(part), part)
        }
        // The contents travel as arguments, never inside the source.
        XCTAssertFalse(s.contains("\\(") )
    }

    func testP10Mime() {
        XCTAssertEqual(DropFlow.mime(f("/d/a.CSV")), "text/csv")
        XCTAssertEqual(DropFlow.mime(f("/d/a.pdf")), "application/pdf")
        XCTAssertEqual(DropFlow.mime(f("/d/a.zzzunknown")), "application/octet-stream")
    }
}
