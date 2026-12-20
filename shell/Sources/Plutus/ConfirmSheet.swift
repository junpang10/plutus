import AppKit
import os
import PlutusCore

/// The log of cleaning: counts and kinds only, never a path, a label or a line (RFC-007 §4.9).
enum CleanLog {
    static let log = Logger(subsystem: "local.gaia.Plutus", category: "hermes")
}

/// The confirmation after cleaning (RFC-007 §4.5): a sheet on the window, the words from PlutusCore.
/// The first button is the default (Return); Cancel answers Escape.
@MainActor
enum ConfirmSheet {
    static func run(_ c: Confirmation, lang: Lang, on window: NSWindow) async -> Choice {
        let t = c.text(lang)
        let a = NSAlert()
        a.alertStyle = .informational
        a.messageText = t.title
        a.informativeText = t.info
        for (i, title) in t.buttons.enumerated() {
            let b = a.addButton(withTitle: title)
            if c.choices[i] == .cancel { b.keyEquivalent = "\u{1b}" }
        }
        if !t.lines.isEmpty {
            let field = NSTextField(wrappingLabelWithString: t.lines.joined(separator: "\n"))
            field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            field.isSelectable = true
            field.preferredMaxLayoutWidth = 420
            field.setFrameSize(field.fittingSize)
            a.accessoryView = field
        }
        let r = await a.beginSheetModal(for: window)
        let i = r.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return c.choices.indices.contains(i) ? c.choices[i] : .cancel
    }
}
