import AppKit
import ChordataCore

/// One screen with every shortcut: a card per chord showing where to put your fingers, then the
/// progressions.
final class SummaryPanel {
    private let panel: NSPanel
    private let columns = 4

    var isVisible: Bool { panel.isVisible }

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.title = "All shortcuts"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    func close() { panel.orderOut(nil) }

    /// Rebuilt on every show, so it always matches the current key and config.
    func show(key: Key, config: Config, padName: String) {
        let mouse = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame

        // Shrink the keyboards until the whole sheet fits on screen.
        var content = NSView()
        for width: CGFloat in [22, 19, 16] {
            content = build(key: key, config: config, padName: padName, whiteWidth: width)
            guard let screen else { break }
            let size = content.fittingSize
            if size.width <= screen.width && size.height <= screen.height - 30 { break }
        }
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        if let screen {
            panel.setFrameOrigin(NSPoint(x: screen.midX - panel.frame.width / 2, y: screen.midY - panel.frame.height / 2))
        }
        panel.orderFrontRegardless()
    }

    private func build(key: Key, config: Config, padName: String, whiteWidth: CGFloat) -> NSView {
        let cardWidth = CGFloat(KeyboardView.whiteKeyCount) * whiteWidth + 1

        var cards = Degree.allCases.map { chordCard(key, $0, config.binding($0), whiteWidth: whiteWidth) }
        cards.append(progressionCard(key, config.progressions, padName: padName, width: cardWidth))

        let rows: [NSView] = stride(from: 0, to: cards.count, by: columns).map { start in
            let row = NSStackView(views: Array(cards[start..<min(start + columns, cards.count)]))
            row.orientation = .horizontal
            row.alignment = .top
            row.spacing = 24
            return row
        }

        let heading = text("Key of \(key.name) major", size: 22, weight: .bold)
        let help = text("Play a chord to run its shortcut. Numbers under the keys are right-hand fingers: 1 = thumb, 5 = pinky. "
                        + "Press the lowest and highest keys together to close.", size: 12, color: .secondaryLabelColor)

        let stack = NSStackView(views: [heading, help] + rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 22
        stack.setCustomSpacing(4, after: heading)
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 22, bottom: 20, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        return content
    }

    /// Root position, plus any inversion that has an action of its own.
    private func chordCard(_ key: Key, _ degree: Degree, _ binding: ChordBinding?, whiteWidth: CGFloat) -> NSView {
        let width = CGFloat(KeyboardView.whiteKeyCount) * whiteWidth + 1
        var views: [NSView] = [text("\(key.chordName(degree))  ·  \(degree.numeral)", size: 17, weight: .bold)]
        let inversions = Inversion.allCases.filter { $0 == .root || binding?.inversions?[$0.rawValue] != nil }
        for inv in inversions {
            let action = binding?.action(for: inv).label
            let title = text(action ?? "nothing mapped", size: 13, weight: .semibold,
                             color: action == nil ? .tertiaryLabelColor : .labelColor, width: width)
            let notes = key.voicing(degree, inv).map(\.name).joined(separator: " ")
            let how = text("\(inv.label):  \(notes)", size: 11, color: .secondaryLabelColor, width: width)
            let keyboard = KeyboardView()
            keyboard.whiteWidth = whiteWidth
            keyboard.marks = ChordPanel.marks(key, degree, inv, color: action == nil ? .systemGray : .systemBlue)
            views += [title, how, keyboard]
        }
        return column(views, width: width)
    }

    private func progressionCard(_ key: Key, _ progressions: [ProgressionSpec], padName: String, width: CGFloat) -> NSView {
        var views: [NSView] = [text("Progressions", size: 17, weight: .bold),
                               text("Hold \(padName), play the chords, let go.", size: 11,
                                    color: .secondaryLabelColor, width: width)]
        for p in progressions {
            let names = p.degrees.map { $0.map { key.chordName($0) }.joined(separator: " → ") }
            views.append(text(p.name, size: 13, weight: .semibold, width: width))
            views.append(text(p.chords.joined(separator: " → ") + (names.map { "   (\($0))" } ?? "   (unknown numeral)"),
                              size: 12, color: .secondaryLabelColor, width: width))
        }
        if progressions.isEmpty { views.append(text("none mapped", size: 13, color: .tertiaryLabelColor)) }
        return column(views, width: width)
    }

    private func column(_ views: [NSView], width: CGFloat) -> NSView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.setCustomSpacing(8, after: views[0])
        for v in views where v is KeyboardView { stack.setCustomSpacing(10, after: v) }
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        return stack
    }

    /// A label. With `width`, long text is cut off rather than stretching its column.
    private func text(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular,
                      color: NSColor = .labelColor, width: CGFloat? = nil) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = color
        if let width {
            f.lineBreakMode = .byTruncatingTail
            f.toolTip = s
            f.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
            f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        return f
    }
}

extension SummaryPanel {
    /// Debug: `Chordata --snapshot-summary out.png [config.json]` renders the sheet in C.
    func snapshot(to path: String, config: Config) {
        show(key: Key(name: "C")!, config: config, padName: "pad 1")
        guard let view = panel.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        close()
    }
}
