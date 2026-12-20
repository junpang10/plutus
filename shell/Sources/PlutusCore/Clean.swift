import Foundation
import UniformTypeIdentifiers

// Cleaning after the open panel (Gaia RFC-007 §4.1–§4.6; spec docs/specs/g7-03-clean-on-choose.md).
// Everything here is free of AppKit and WebKit: "which files were chosen, what Hermes said, what the user
// clicked" to "what the confirmation says, which files go back to the page". The app only shows the sheet.

/// How one call of `hermes clean --json` ended, as the runner saw it.
public enum HermesRun: Equatable, Sendable {
    /// The process exited by itself; its standard output (standard error is not kept).
    case exited(code: Int32, stdout: Data)
    /// Still running after the time limit; it was ended.
    case timedOut
    /// Ended by a signal, or could not be started.
    case crashed
}

/// The three buttons (RFC §4.5).
public enum Choice: Equatable, Sendable {
    case useCleaned, useOriginals, cancel
}

/// One file the user chose, and what becomes of it under "Use Cleaned".
struct Entry: Equatable, Sendable {
    enum Fate: Equatable, Sendable {
        /// Not sent, unrecognised, unreadable or skipped: the original.
        case asIs
        /// `ok`: the cleaned copy in the temporary directory.
        case cleaned(URL)
        /// `empty`: nothing to import, taken out.
        case dropped
    }

    let original: URL
    let fate: Fate
}

/// One line of the sheet, one per file sent for cleaning (RFC §4.5).
enum Line: Equatable, Sendable {
    case ok(name: String, label: String, rows: Int, counts: [String: Int], drops: [String: Int], warnings: [String])
    case empty(name: String, label: String, drops: [String: Int])
    case unrecognized(name: String)
    case unreadable(name: String)
}

/// What the sheet says, in one language.
public struct ConfirmationText: Equatable, Sendable {
    public let title: String
    public let info: String
    public let lines: [String]
    public let buttons: [String]
}

/// The sheet: either the per-file lines, or only the configuration error (RFC §4.3).
public struct Confirmation: Equatable, Sendable {
    let entries: [Entry]
    let lines: [Line]
    let configError: String?
    /// For the log: numbers and kinds only (RFC §4.9).
    public let logLine: String

    public var choices: [Choice] { configError == nil ? [.useCleaned, .useOriginals, .cancel] : [.useOriginals, .cancel] }

    public func text(_ l: Lang) -> ConfirmationText {
        let buttons = choices.map { CleanText.button($0, l) }
        if let configError {
            return ConfirmationText(title: CleanText.configTitle(l), info: CleanText.configInfo(configError, l),
                                    lines: [], buttons: buttons)
        }
        return ConfirmationText(title: CleanText.title(l), info: CleanText.info(l),
                                lines: lines.map { CleanText.line($0, l) }, buttons: buttons)
    }
}

public enum CleanFlow {
    /// What Plutus does next.
    public enum Step: Equatable, Sendable {
        /// Hand these back without asking; `notice`: show the one-line "cleaning did not work".
        case handBack([URL], notice: Bool)
        /// Show the sheet first.
        case confirm(Confirmation)
    }

    /// RFC §4.1 step 2: `.csv` in any case, and not already `.wf.csv`.
    public static func toClean(_ chosen: [URL]) -> [URL] {
        chosen.filter {
            let n = $0.lastPathComponent.lowercased()
            return n.hasSuffix(".csv") && !n.hasSuffix(".wf.csv")
        }
    }

    /// RFC §4.1 steps 2 to 6. `call` runs Hermes on the files to clean (the app: `HermesRunner.clean` into a new
    /// temporary directory); it is not called when there is nothing to clean or Hermes is not there.
    public static func run(chosen: [URL], hermesPresent: Bool, call: ([URL]) -> HermesRun) -> Step {
        let sent = toClean(chosen)
        guard !sent.isEmpty, hermesPresent else { return .handBack(chosen, notice: false) }
        return decide(chosen: chosen, sent: sent, run: call(sent))
    }

    /// RFC §4.3 as amended 2026-11-29 (spec §3.3): the standard output decides; the exit code only goes to the log.
    static func decide(chosen: [URL], sent: [URL], run: HermesRun) -> Step {
        guard case .exited(let code, let stdout) = run, let reply = Reply.parse(stdout) else {
            return .handBack(chosen, notice: true)
        }
        switch reply {
        case .config(let message):
            let entries = chosen.map { Entry(original: $0, fate: .asIs) }
            return .confirm(Confirmation(entries: entries, lines: [], configError: message,
                                         logLine: "hermes: exit \(code), files \(sent.count), config error"))
        case .results(let results):
            guard results.count == sent.count else { return .handBack(chosen, notice: true) }
            var byFile: [URL: Reply.Result] = [:]
            for (u, r) in zip(sent, results) { byFile[u] = r }
            var entries: [Entry] = []
            for u in chosen {
                switch byFile[u]?.status {
                case .ok: entries.append(Entry(original: u, fate: .cleaned(URL(fileURLWithPath: byFile[u]!.output!))))
                case .empty: entries.append(Entry(original: u, fate: .dropped))
                default: entries.append(Entry(original: u, fate: .asIs))
                }
            }
            let lines: [Line] = zip(sent, results).map { u, r in
                let name = u.lastPathComponent
                switch r.status {
                case .ok: return .ok(name: name, label: r.shownLabel, rows: r.rows, counts: r.counts, drops: r.drops,
                                     warnings: r.warnings)
                case .empty: return .empty(name: name, label: r.shownLabel, drops: r.drops)
                case .failed where r.reason.hasPrefix("unrecognized header"), .skipped: return .unrecognized(name: name)
                case .failed: return .unreadable(name: name)
                }
            }
            // RFC §4.1 step 5: nothing recognised (no ok, no empty) → as is, no sheet, no notice.
            guard results.contains(where: { $0.status == .ok || $0.status == .empty }) else {
                return .handBack(chosen, notice: false)
            }
            let n = { (s: Reply.Status) in results.filter { $0.status == s }.count }
            let rows = results.filter { $0.status == .ok }.map(\.rows).reduce(0, +)
            let log = "hermes: exit \(code), files \(sent.count), ok \(n(.ok)), empty \(n(.empty)), "
                + "failed \(n(.failed)), skipped \(n(.skipped)), rows \(rows)"
            return .confirm(Confirmation(entries: entries, lines: lines, configError: nil, logLine: log))
        }
    }

    /// RFC §4.6: what goes back to the page; nil is Cancel. "Use Cleaned" that leaves nothing is Cancel too.
    public static func handBack(_ c: Confirmation, _ choice: Choice) -> [URL]? {
        switch choice {
        case .cancel:
            return nil
        case .useOriginals:
            return c.entries.map(\.original)
        case .useCleaned:
            guard c.configError == nil else { return nil }
            let urls: [URL] = c.entries.compactMap {
                switch $0.fate {
                case .asIs: $0.original
                case .cleaned(let u): u
                case .dropped: nil
                }
            }
            return urls.isEmpty ? nil : urls
        }
    }
}

/// Hermes's `--json` reply (RFC §4.3), read strictly: anything that does not fit is "unreadable".
enum Reply: Equatable {
    enum Status: String, Equatable { case ok, empty, skipped, failed }

    struct Result: Equatable {
        let status: Status
        let reason: String
        let adapter: String?
        let label: String?
        let output: String?
        let rows: Int
        let counts: [String: Int]
        let drops: [String: Int]
        let warnings: [String]

        /// The label, or the adapter's name when the label is missing (RFC §4.8: no configuration file).
        var shownLabel: String {
            if let label, !label.isEmpty { return label }
            return adapter ?? ""
        }
    }

    case config(String)
    case results([Result])

    static func parse(_ data: Data) -> Reply? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["schema"] as? Int) == 1
        else { return nil }
        if let error = obj["error"] {
            guard error as? String == "config" else { return nil }
            return .config(obj["message"] as? String ?? "")
        }
        guard let list = obj["results"] as? [[String: Any]] else { return nil }
        var out: [Result] = []
        for r in list {
            guard let s = r["status"] as? String, let status = Status(rawValue: s) else { return nil }
            let output = r["output"] as? String
            // ok must name its cleaned file, as an absolute path (spec §3.3).
            if status == .ok { guard let output, output.hasPrefix("/") else { return nil } }
            out.append(Result(
                status: status, reason: r["reason"] as? String ?? "", adapter: r["adapter"] as? String,
                label: r["label"] as? String, output: status == .ok ? output : nil,
                rows: r["rows"] as? Int ?? 0, counts: r["counts"] as? [String: Int] ?? [:],
                drops: r["drops"] as? [String: Int] ?? [:], warnings: r["warnings"] as? [String] ?? []))
        }
        return .results(out)
    }
}

/// Runs `<hermes> clean --json --out <dir> <file>...` with a time limit (RFC §4.3). Blocking: call it off the
/// main thread.
public struct HermesRunner: Sendable {
    public let executable: URL
    public let timeout: TimeInterval
    /// Extra environment for the process (nothing by default; the Gaia command sets its own, spec §3.6).
    public init(executable: URL, timeout: TimeInterval = 10) {
        self.executable = executable
        self.timeout = timeout
    }

    /// RFC §4.2: the one place Plutus looks. No PATH, no ~/.local/bin.
    public static func location(home: URL) -> URL {
        home.appendingPathComponent(".gaia/bin/hermes")
    }

    /// There and executable (a directory does not count).
    public static func isPresent(_ u: URL) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) && !dir.boolValue
            && FileManager.default.isExecutableFile(atPath: u.path)
    }

    public func clean(_ files: [URL], out: URL) -> HermesRun {
        let p = Process()
        p.executableURL = executable
        p.arguments = ["clean", "--json", "--out", out.path] + files.map(\.path)
        p.standardInput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch { return .crashed }
        // Read while it runs, so a large reply cannot fill the pipe and stall it.
        let collected = Collected()
        let reader = DispatchSemaphore(value: 0)
        let handle = pipe.fileHandleForReading
        DispatchQueue.global().async {
            collected.data = handle.readDataToEndOfFile()
            reader.signal()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if done.wait(timeout: .now() + 1) == .timedOut { kill(p.processIdentifier, SIGKILL) }
            return .timedOut
        }
        // The process is gone; a child it left holding the pipe would keep the reader waiting, so not forever.
        guard reader.wait(timeout: .now() + 2) == .success else { return .timedOut }
        if p.terminationReason == .uncaughtSignal { return .crashed }
        return .exited(code: p.terminationStatus, stdout: collected.data)
    }
}

private final class Collected: @unchecked Sendable {
    var data = Data()
}

/// The temporary directories (RFC §4.4).
public enum CleanCache {
    public static let maxAge: TimeInterval = 24 * 3600

    public static func root(home: URL) -> URL {
        home.appendingPathComponent("Library/Caches/Plutus/hermes")
    }

    /// A new directory with a random name, only the owner may read it (and the root too).
    public static func makeRun(in root: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let dir = root.appendingPathComponent(UUID().uuidString.lowercased())
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return dir
    }

    /// At start: delete the directories last changed more than 24 hours ago. Returns what was deleted.
    @discardableResult
    public static func sweep(root: URL, now: Date) -> [URL] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys:
            [.isDirectoryKey, .contentModificationDateKey], options: [])
        else { return [] }
        var removed: [URL] = []
        for u in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey]),
                  v.isDirectory == true, let m = v.contentModificationDate,
                  now.timeIntervalSince(m) > maxAge
            else { continue }
            if (try? fm.removeItem(at: u)) != nil { removed.append(u) }
        }
        return removed
    }
}

/// Every word of the sheet and the notices, in both languages (RFC §4.5, §4.3).
public enum CleanText {
    static func title(_ l: Lang) -> String {
        l.pick("导入之前先清洗了账单", "The statements were cleaned before import")
    }

    static func info(_ l: Lang) -> String {
        l.pick("Hermes 认出了下面的账单。用清洗后的文件，还是用原文件？",
               "Hermes recognised the statements below. Use the cleaned files or the originals?")
    }

    static func configTitle(_ l: Lang) -> String {
        l.pick("Hermes 的配置有错", "Hermes's configuration has an error")
    }

    static func configInfo(_ message: String, _ l: Lang) -> String {
        let m = message.isEmpty ? l.pick("（没有说明）", "(no details)") : message
        return l.pick("\(m)\n\n这次只能用原文件。", "\(m)\n\nOnly the original files can be used this time.")
    }

    static func button(_ c: Choice, _ l: Lang) -> String {
        switch c {
        case .useCleaned: l.pick("用清洗后的", "Use Cleaned")
        case .useOriginals: l.pick("用原文件", "Use Originals")
        case .cancel: l.pick("取消", "Cancel")
        }
    }

    public static func failedNotice(_ l: Lang) -> String {
        l.pick("清洗没成功，用的是原文件", "Cleaning did not work; the original files were used")
    }

    /// "status Pending ×2，other ×1", most first, then by name.
    private static func reasons(_ d: [String: Int], _ l: Lang) -> String {
        d.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { "\($0.key) ×\($0.value)" }.joined(separator: l.pick("，", ", "))
    }

    static func line(_ line: Line, _ l: Lang) -> String {
        switch line {
        case let .ok(name, label, rows, counts, drops, warnings):
            let c = counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: l.pick("，", ", "))
            var s = l.pick("\(name) — \(label)：\(rows) 行（\(c)）", "\(name) — \(label): \(rows) rows (\(c))")
            let dropped = drops.values.reduce(0, +)
            if dropped > 0 {
                s += l.pick("\n    丢了 \(dropped) 行：\(reasons(drops, l))", "\n    dropped \(dropped) rows: \(reasons(drops, l))")
            }
            for w in warnings { s += l.pick("\n    提醒：\(w)", "\n    note: \(w)") }
            return s
        case let .empty(name, label, drops):
            let why = drops.isEmpty ? "" : l.pick("（\(reasons(drops, l))）", " (\(reasons(drops, l)))")
            return l.pick("\(name) — \(label)：没有可导入的行\(why)", "\(name) — \(label): no rows to import\(why)")
        case let .unrecognized(name):
            return l.pick("\(name)：不是认识的账单，原样导入", "\(name): not a known statement, imported as is")
        case let .unreadable(name):
            return l.pick("\(name)：读不了，原样导入", "\(name): cannot be read, imported as is")
        }
    }
}

/// Files dropped on the window (RFC-007 §4.7; spec docs/specs/g7-04-drop.md). The trial worked, so a drop that
/// holds a bank statement is caught before WKWebView hands it to the page, goes through the same flow and sheet
/// as the open panel, and what would be handed back is put into the page with a synthetic drop at the same point.
public enum DropFlow {
    /// How the flow ended for a caught drop.
    public enum Outcome: Equatable, Sendable {
        /// No sheet (nothing recognised, or Hermes failed).
        case direct(CleanFlow.Step)
        /// The sheet was shown and the user chose.
        case confirmed(Confirmation, Choice)
    }

    /// Catch the drop only when the panel would have sent something to Hermes; otherwise WKWebView keeps it.
    public static func intercepts(_ dropped: [URL], hermesPresent: Bool) -> Bool {
        hermesPresent && !CleanFlow.toClean(dropped).isEmpty
    }

    /// The files to put into the page; empty puts nothing (Cancel, or "Use Cleaned" that leaves nothing).
    public static func toPut(_ o: Outcome) -> [URL] {
        switch o {
        case .direct(.handBack(let urls, _)): urls
        case .direct(.confirm(let c)): c.entries.map(\.original)
        case .confirmed(let c, let choice): CleanFlow.handBack(c, choice) ?? []
        }
    }

    /// Run with `callAsyncJavaScript` in the page's world; arguments: `files` ([{name, type, b64}]), `x`, `y`
    /// (CSS pixels in the viewport). Builds the files, then dragenter, dragover and drop on the element at the
    /// point, as the browser would. The contents travel as arguments, never inside the source.
    public static let script = """
        const dt = new DataTransfer();
        for (const f of files) {
          const bin = atob(f.b64);
          const bytes = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
          dt.items.add(new File([bytes], f.name, {type: f.type}));
        }
        const el = document.elementFromPoint(x, y) || document.body;
        for (const t of ['dragenter', 'dragover', 'drop']) {
          el.dispatchEvent(new DragEvent(t, {bubbles: true, cancelable: true, composed: true,
                                             dataTransfer: dt, clientX: x, clientY: y}));
        }
        return dt.files.length;
        """

    /// The type a browser would give the file, from its extension.
    public static func mime(_ u: URL) -> String {
        UTType(filenameExtension: u.pathExtension.lowercased())?.preferredMIMEType ?? "application/octet-stream"
    }
}
