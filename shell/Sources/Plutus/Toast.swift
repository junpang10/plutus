import AppKit

/// A small line at the bottom of the window that fades after 4 seconds; a click shows the file in Finder.
/// No sheet, no focus change, no sound (spec G6-07 §3.3).
@MainActor
final class Toast {
    private let box = NSVisualEffectView()
    private let label = NSTextField(labelWithString: "")
    private var reveal: URL?
    private var hide: DispatchWorkItem?

    func install(in parent: NSView) {
        box.material = .hudWindow
        box.blendingMode = .withinWindow
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 8
        box.translatesAutoresizingMaskIntoConstraints = false
        box.alphaValue = 0
        box.isHidden = true
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        parent.addSubview(box)
        let click = NSClickGestureRecognizer(target: ClickTarget.shared, action: #selector(ClickTarget.clicked))
        box.addGestureRecognizer(click)
        ClickTarget.shared.toast = self
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
            box.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
            box.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -18),
            box.widthAnchor.constraint(lessThanOrEqualTo: parent.widthAnchor, constant: -40),
        ])
    }

    func show(_ text: String, reveal: URL?) {
        label.stringValue = text
        self.reveal = reveal
        box.isHidden = false
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; box.animator().alphaValue = 1 }
        hide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.fadeOut() }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func fadeOut() {
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.6; box.animator().alphaValue = 0 },
                                             completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.box.isHidden = true }
        })
    }

    fileprivate func clicked() {
        if let reveal { NSWorkspace.shared.activateFileViewerSelecting([reveal]) }
    }
}

@MainActor
private final class ClickTarget: NSObject {
    static let shared = ClickTarget()
    weak var toast: Toast?
    @objc func clicked() { toast?.clicked() }
}
