import AppKit

/// Draws the MiniLab's 25 keys (C to C, two octaves). Offsets are 0...24 semitones from the left C.
final class KeyboardView: NSView {
    struct Mark {
        var label: String
        var finger: String?
        var color: NSColor
    }

    var marks: [Int: Mark] = [:] { didSet { needsDisplay = true } }

    static let keyCount = 25
    var whiteWidth: CGFloat = 26 { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    static let fingerRow: CGFloat = 16
    private static let whitePCs: Set<Int> = [0, 2, 4, 5, 7, 9, 11]

    static var whiteKeyCount: Int { (0..<keyCount).filter { whitePCs.contains($0 % 12) }.count }

    override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(Self.whiteKeyCount) * whiteWidth + 1, height: 74 + Self.fingerRow)
    }

    override var isFlipped: Bool { true }

    /// Fold any MIDI note into the drawn range, keeping its pitch class.
    static func offset(forMIDINote n: Int, lowC: Int = 48) -> Int {
        var o = n - lowC
        while o < 0 { o += 12 }
        while o >= keyCount { o -= 12 }
        return o
    }

    private func whiteIndex(_ offset: Int) -> Int {
        (0..<offset).filter { Self.whitePCs.contains($0 % 12) }.count
    }

    override func draw(_ dirtyRect: NSRect) {
        let w = whiteWidth
        let keyH = bounds.height - Self.fingerRow
        let blackW = w * 0.62, blackH = keyH * 0.6

        // White keys
        for o in 0..<Self.keyCount where Self.whitePCs.contains(o % 12) {
            let r = NSRect(x: CGFloat(whiteIndex(o)) * w + 0.5, y: 0.5, width: w, height: keyH)
            let path = NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3)
            (marks[o]?.color ?? NSColor.white).setFill()
            path.fill()
            NSColor.separatorColor.withAlphaComponent(0.6).setStroke()
            path.lineWidth = 1
            path.stroke()
            if let m = marks[o] {
                label(m.label, centeredIn: NSRect(x: r.minX, y: r.maxY - 20, width: w, height: 16),
                      color: .white, bold: true)
                if let f = m.finger { label(f, centeredIn: NSRect(x: r.minX, y: keyH + 1, width: w, height: 14), color: .secondaryLabelColor, bold: true) }
            } else if o % 12 == 0 {
                // Landmark: every C is labelled so you can always find your way.
                label("C", centeredIn: NSRect(x: r.minX, y: r.maxY - 20, width: w, height: 16),
                      color: NSColor.black.withAlphaComponent(0.3), bold: false)
            }
        }
        // Black keys on top
        for o in 0..<Self.keyCount where !Self.whitePCs.contains(o % 12) {
            let x = CGFloat(whiteIndex(o)) * w - blackW / 2 + 0.5
            let r = NSRect(x: x, y: 0.5, width: blackW, height: blackH)
            let path = NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2)
            (marks[o]?.color ?? NSColor(white: 0.12, alpha: 1)).setFill()
            path.fill()
            if let m = marks[o] {
                label(m.label, centeredIn: NSRect(x: r.minX - 4, y: r.maxY - 18, width: blackW + 8, height: 14),
                      color: .white, bold: true, size: 10)
                if let f = m.finger { label(f, centeredIn: NSRect(x: r.minX - 4, y: keyH + 1, width: blackW + 8, height: 14), color: .secondaryLabelColor, bold: true) }
            }
        }
    }

    private func label(_ s: String, centeredIn r: NSRect, color: NSColor, bold: Bool, size: CGFloat = 12) {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size),
            .foregroundColor: color, .paragraphStyle: para,
        ]
        (s as NSString).draw(in: r, withAttributes: attrs)
    }
}
