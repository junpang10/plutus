import Foundation

/// Chinese when the first preferred language is Chinese, else English (spec G6-07 §3.11).
public enum Lang: Equatable, Sendable {
    case zh, en

    public static func from(preferred: [String]) -> Lang {
        preferred.first?.lowercased().hasPrefix("zh") == true ? .zh : .en
    }

    public static var current: Lang { from(preferred: Locale.preferredLanguages) }

    public func pick(_ zh: String, _ en: String) -> String { self == .zh ? zh : en }
}

/// Every word of the menus and the toast (spec G6-07 §3.7, §3.3).
public enum Text: CaseIterable, Hashable, Sendable {
    case appName
    case about, hide, hideOthers, showAll, quit
    case file, closeWindow
    case edit, undo, redo, cut, copy, paste, selectAll
    case view, reload, actualSize, zoomIn, zoomOut, fullScreen
    case go, back, forward, home
    case window, minimize, zoom
    case openPanelTitle, ok, cancel
    case showWindow

    public func s(_ l: Lang) -> String {
        switch self {
        case .appName: "Plutus"
        case .about: l.pick("关于 Plutus", "About Plutus")
        case .hide: l.pick("隐藏 Plutus", "Hide Plutus")
        case .hideOthers: l.pick("隐藏其他", "Hide Others")
        case .showAll: l.pick("全部显示", "Show All")
        case .quit: l.pick("退出 Plutus", "Quit Plutus")
        case .file: l.pick("文件", "File")
        case .closeWindow: l.pick("关闭窗口", "Close Window")
        case .edit: l.pick("编辑", "Edit")
        case .undo: l.pick("撤销", "Undo")
        case .redo: l.pick("重做", "Redo")
        case .cut: l.pick("剪切", "Cut")
        case .copy: l.pick("拷贝", "Copy")
        case .paste: l.pick("粘贴", "Paste")
        case .selectAll: l.pick("全选", "Select All")
        case .view: l.pick("显示", "View")
        case .reload: l.pick("重新载入", "Reload")
        case .actualSize: l.pick("实际大小", "Actual Size")
        case .zoomIn: l.pick("放大", "Zoom In")
        case .zoomOut: l.pick("缩小", "Zoom Out")
        case .fullScreen: l.pick("进入全屏", "Enter Full Screen")
        case .go: l.pick("前往", "Go")
        case .back: l.pick("后退", "Back")
        case .forward: l.pick("前进", "Forward")
        case .home: l.pick("首页", "Home")
        case .window: l.pick("窗口", "Window")
        case .minimize: l.pick("最小化", "Minimize")
        case .zoom: l.pick("缩放", "Zoom")
        case .openPanelTitle: l.pick("选择文件", "Choose a File")
        case .ok: l.pick("好", "OK")
        case .cancel: l.pick("取消", "Cancel")
        // The window's own name in 「窗口」, the same in both languages.
        case .showWindow: "Plutus"
        }
    }

    public static func saved(_ name: String, _ l: Lang) -> String {
        l.pick("已存到「下载」：\(name)", "Saved to Downloads: \(name)")
    }

    public static func saveFailed(_ why: String, _ l: Lang) -> String {
        l.pick("没能存下：\(why)", "Could not save: \(why)")
    }
}
