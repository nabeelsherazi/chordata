import AppKit

/// A translucent card near the bottom of the screen that names the chord you just played.
/// Never takes focus or clicks, and shows on every Space and over full-screen apps.
final class HUD {
    private let panel: NSPanel
    private let title = NSTextField(labelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private var hideWork: DispatchWorkItem?
    private let size = NSSize(width: 420, height: 128)

    init() {
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let bg = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        bg.material = .hudWindow
        bg.state = .active
        bg.blendingMode = .behindWindow
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 20
        bg.layer?.masksToBounds = true

        title.font = .systemFont(ofSize: 46, weight: .bold)
        subtitle.font = .systemFont(ofSize: 16, weight: .medium)
        detail.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        subtitle.textColor = .labelColor
        detail.textColor = .secondaryLabelColor
        for f in [title, subtitle, detail] {
            f.alignment = .center
            f.lineBreakMode = .byTruncatingTail
        }
        let stack = NSStackView(views: [title, subtitle, detail])
        stack.orientation = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: bg.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: bg.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: bg.widthAnchor, constant: -32),
        ])
        panel.contentView = bg
    }

    func show(_ titleText: String, _ subtitleText: String, _ detailText: String = "",
              accent: NSColor = .labelColor, hold: TimeInterval = 1.6) {
        title.stringValue = titleText
        title.textColor = accent
        subtitle.stringValue = subtitleText
        detail.stringValue = detailText
        detail.isHidden = detailText.isEmpty

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.minY + vf.height * 0.14))
        }
        hideWork?.cancel()
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                self?.panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                if self?.panel.alphaValue == 0 { self?.panel.orderOut(nil) }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + hold, execute: work)
    }
}
