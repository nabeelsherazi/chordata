import Foundation

/// A chord the player just landed.
public struct Recognition: Sendable {
    public let triad: Triad
    public let notes: [Int]       // held MIDI notes, low to high
    public let elapsedMs: Int     // from first note (or previous chord, when changing legato) to landing
    public let wrongNotes: Int    // notes pressed along the way that aren't in the chord
}

/// Tracks held keys and decides when a chord has "landed".
///
/// The app calls `evaluate` a few tens of milliseconds after the last key change, so a chord whose
/// notes arrive slightly apart is read as one chord. A chord fires once per hold; changing to a
/// different chord (or inversion) without lifting every finger fires again, which is what lets
/// voice-leading work.
public final class ChordEngine {
    public private(set) var held: Set<Int> = []
    private var segmentNotes: Set<Int> = []
    private var segmentStart: TimeInterval?
    private var lastFired: Triad?

    public init() {}

    public func noteOn(_ note: Int, at t: TimeInterval) {
        if segmentStart == nil { segmentStart = t }
        held.insert(note)
        segmentNotes.insert(note)
    }

    public func noteOff(_ note: Int) {
        held.remove(note)
        if held.isEmpty { reset() }
    }

    public func reset() {
        held = []; segmentNotes = []; segmentStart = nil; lastFired = nil
    }

    /// True when only the two outermost keys of the 25-key keyboard are down: two notes exactly two
    /// octaves apart, whatever the octave buttons are set to. Any other key pressed since the hands
    /// were last lifted rules it out, so letting go of a wide chord doesn't count.
    public var isHoldingOuterKeys: Bool {
        guard held.count == 2, segmentNotes == held, let low = held.min(), let high = held.max() else { return false }
        return high - low == 24
    }

    public func evaluate(at t: TimeInterval) -> Recognition? {
        guard let triad = Triad.identify(held), triad != lastFired else { return nil }
        lastFired = triad
        let pcs = triad.pitchClasses
        let wrong = segmentNotes.filter { !pcs.contains(mod12($0)) }.count
        let ms = Int(((t - (segmentStart ?? t)) * 1000).rounded())
        segmentStart = t
        segmentNotes = held
        return Recognition(triad: triad, notes: held.sorted(), elapsedMs: ms, wrongNotes: wrong)
    }
}
