import AppKit
import PlutusCore

/// Spec §3.7: Plutus, File, Edit, View, Go, Window.
@MainActor
enum MainMenu {
    static func build(lang l: Lang, target: AppDelegate) -> NSMenu {
        let main = NSMenu()

        func item(_ t: Text, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command,
                  to: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: t.s(l), action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = to
            return i
        }
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            top.submenu = m
            main.addItem(top)
            return m
        }

        _ = submenu(Text.appName.s(l), [
            item(.about, #selector(AppDelegate.showAbout(_:)), to: target),
            .separator(),
            item(.hide, #selector(NSApplication.hide(_:)), "h"),
            item(.hideOthers, #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item(.showAll, #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item(.quit, #selector(NSApplication.terminate(_:)), "q"),
        ])
        _ = submenu(Text.file.s(l), [
            item(.closeWindow, #selector(NSWindow.performClose(_:)), "w"),
        ])
        _ = submenu(Text.edit.s(l), [
            item(.undo, Selector(("undo:")), "z"),
            item(.redo, Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item(.cut, #selector(NSText.cut(_:)), "x"),
            item(.copy, #selector(NSText.copy(_:)), "c"),
            item(.paste, #selector(NSText.paste(_:)), "v"),
            item(.selectAll, #selector(NSText.selectAll(_:)), "a"),
        ])
        _ = submenu(Text.view.s(l), [
            item(.reload, #selector(AppDelegate.reloadPage(_:)), "r", to: target),
            .separator(),
            item(.actualSize, #selector(AppDelegate.actualSize(_:)), "0", to: target),
            item(.zoomIn, #selector(AppDelegate.zoomIn(_:)), "+", to: target),
            item(.zoomOut, #selector(AppDelegate.zoomOut(_:)), "-", to: target),
            hiddenZoomIn(target),
            .separator(),
            item(.fullScreen, #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        _ = submenu(Text.go.s(l), [
            item(.back, #selector(AppDelegate.goBack(_:)), "[", to: target),
            item(.forward, #selector(AppDelegate.goForward(_:)), "]", to: target),
            item(.home, #selector(AppDelegate.goHome(_:)), "h", [.command, .shift], to: target),
        ])
        let window = submenu(Text.window.s(l), [
            item(.minimize, #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(.zoom, #selector(NSWindow.performZoom(_:))),
            .separator(),
            // Spec §3.12: brings the one window back when it is closed, or to the front.
            item(.showWindow, #selector(AppDelegate.showMainWindow(_:)), WindowLife.showWindowKey, to: target),
        ])
        NSApp.windowsMenu = window
        return main
    }

    /// ⌘= also zooms in (the "+" item needs Shift on most keyboards), as in Safari.
    private static func hiddenZoomIn(_ target: AppDelegate) -> NSMenuItem {
        let i = NSMenuItem(title: "", action: #selector(AppDelegate.zoomIn(_:)), keyEquivalent: "=")
        i.target = target
        i.isHidden = true
        i.allowsKeyEquivalentWhenHidden = true
        return i
    }
}
