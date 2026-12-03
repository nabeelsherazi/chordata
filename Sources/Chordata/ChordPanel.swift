import AppKit
import ChordataCore

/// A floating window that shows one chord's shapes on a keyboard, plus a live row that lights up
/// whatever you're pressing so you can match it.
final class ChordPanel {
    private let panel: NSPanel
    private let heading = NSTextField(labelWithString: "")
    private let live = KeyboardView()
    private let liveCaption = NSTextField(labelWithString: "")
    private var shapeViews: [(caption: NSTextField, keys: KeyboardView)] = []

    private(set) var key: Key?
    private(set) var degree: Degree = .I

    private let targetColor = NSColor.systemBlue
    private let liveColor = NSColor.systemOrange
    private let matchColor = NSColor.systemGreen

    var isVisible: Bool { panel.isVisible }
    var panelContentView: NSView? { panel.contentView }

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 500),
                        styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.title = "Chord shapes"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        heading.font = .systemFont(ofSize: 22, weight: .bold)
        liveCaption.font = .systemFont(ofSize: 12, weight: .medium)
        liveCaption.textColor = .secondaryLabelColor

        var rows: [NSView] = [heading, sectionLabel("YOU'RE PRESSING"), live, liveCaption]
        for _ in Inversion.allCases {
            let cap = NSTextField(labelWithString: "")
            cap.font = .systemFont(ofSize: 12)
            cap.lineBreakMode = .byTruncatingTail
            let kb = KeyboardView()
            shapeViews.append((cap, kb))
            rows += [cap, kb]
        }
        let footer = NSTextField(wrappingLabelWithString:
            "Numbers under the keys are right-hand fingers: 1 = thumb, 5 = pinky. Every C is marked.")
        footer.font = .systemFont(ofSize: 11)
        footer.textColor = .tertiaryLabelColor
        footer.preferredMaxLayoutWidth = 390
        rows.append(footer)

        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.setCustomSpacing(10, after: heading)
        stack.setCustomSpacing(14, after: liveCaption)
        for (_, kb) in shapeViews { stack.setCustomSpacing(10, after: kb) }
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        panel.contentView = content
    }

    private func sectionLabel(_ s: String) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = .systemFont(ofSize: 10, weight: .semibold)
        f.textColor = .tertiaryLabelColor
        return f
    }

    /// Right-hand fingering for each voicing, bass first.
    static let fingers: [Inversion: [String]] = [.root: ["1", "3", "5"], .first: ["1", "2", "5"], .second: ["1", "3", "5"]]

    /// Keyboard marks showing one voicing of a chord.
    static func marks(_ key: Key, _ degree: Degree, _ inv: Inversion, color: NSColor) -> [Int: KeyboardView.Mark] {
        let notes = key.voicing(degree, inv)
        var marks: [Int: KeyboardView.Mark] = [:]
        for (j, o) in offsets(notes).enumerated() {
            marks[o] = .init(label: notes[j].name, finger: fingers[inv]![j], color: color)
        }
        return marks
    }

    /// Offsets on the drawn keyboard for a voicing, bass first, going up.
    static func offsets(_ notes: [SpelledNote]) -> [Int] {
        var out: [Int] = []
        for n in notes {
            var o = n.pc
            if let last = out.last { while o <= last { o += 12 } }
            out.append(o)
        }
        return out
    }

    func show(key: Key, degree: Degree, binding: ChordBinding?) {
        self.key = key
        self.degree = degree
        let name = key.chordName(degree)
        heading.stringValue = "\(name)  —  \(degree.numeral) in \(key.name) major"
        for (i, inv) in Inversion.allCases.enumerated() {
            let notes = key.voicing(degree, inv)
            shapeViews[i].keys.marks = Self.marks(key, degree, inv, color: targetColor)
            let action = binding.map { " → " + $0.action(for: inv).label } ?? ""
            let bass = inv == .root ? "" : "  (\(notes[0].name) on the bottom)"
            shapeViews[i].caption.stringValue =
                "\(inv.label.prefix(1).uppercased() + inv.label.dropFirst()):  \(notes.map(\.name).joined(separator: " "))\(bass)\(action)"
        }
        updateLive(held: [], recognised: nil)
        if !panel.isVisible {
            panel.layoutIfNeeded()
            panel.setContentSize(panel.contentView!.fittingSize)
            if let screen = NSScreen.main?.visibleFrame {
                panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 24, y: screen.maxY - 24))
            }
        }
        panel.orderFrontRegardless()
    }

    /// Light up held notes. Green when they make this chord, orange otherwise.
    func updateLive(held: Set<Int>, recognised: Triad?) {
        guard let key else { return }
        let isTarget = recognised.map { key.degree(of: $0) == degree } ?? false
        var marks: [Int: KeyboardView.Mark] = [:]
        for n in held {
            marks[KeyboardView.offset(forMIDINote: n)] =
                .init(label: key.spell(pc: n), finger: nil, color: isTarget ? matchColor : liveColor)
        }
        live.marks = marks
        if held.isEmpty {
            liveCaption.stringValue = "Press some keys on the MiniLab"
            liveCaption.textColor = .secondaryLabelColor
        } else if let r = recognised {
            if isTarget {
                liveCaption.stringValue = "✓ \(key.name(of: r)), \(r.inversion.label)"
                liveCaption.textColor = .systemGreen
            } else {
                liveCaption.stringValue = "That's \(key.name(of: r)), not \(key.chordName(degree))"
                liveCaption.textColor = .systemOrange
            }
        } else {
            liveCaption.stringValue = held.sorted().map { key.spell(pc: $0) }.joined(separator: " ")
            liveCaption.textColor = .secondaryLabelColor
        }
    }
}

extension ChordPanel {
    /// Debug: `Chordata --snapshot out.png` renders the window for ii in C with a few keys "held".
    func snapshot(to path: String) {
        let key = Key(name: "C")!
        show(key: key, degree: .ii, binding: Config.defaults.binding(.ii))
        updateLive(held: [53, 57, 62], recognised: Triad.identify([53, 57, 62]))
        guard let view = panelContentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
