import Foundation

// MARK: - Basics

public let letterNames = ["C", "D", "E", "F", "G", "A", "B"]
let letterPCs = [0, 2, 4, 5, 7, 9, 11]
let majorSteps = [0, 2, 4, 5, 7, 9, 11]

@inline(__always) func mod12(_ x: Int) -> Int { ((x % 12) + 12) % 12 }

/// A note name with proper spelling (E♯ is not F, even though they sound the same).
public struct SpelledNote: Equatable, Hashable, Sendable {
    public let letter: Int      // 0...6 = C D E F G A B
    public let accidental: Int  // -2...2
    public init(letter: Int, accidental: Int) { self.letter = letter; self.accidental = accidental }

    public var pc: Int { mod12(letterPCs[letter] + accidental) }
    public var name: String {
        let acc: String
        switch accidental {
        case -2: acc = "𝄫"
        case -1: acc = "♭"
        case 1: acc = "♯"
        case 2: acc = "𝄪"
        default: acc = ""
        }
        return letterNames[letter] + acc
    }
}

public enum Quality: String, Sendable, CaseIterable {
    case major, minor, diminished
    public var intervals: (third: Int, fifth: Int) {
        switch self {
        case .major: return (4, 7)
        case .minor: return (3, 7)
        case .diminished: return (3, 6)
        }
    }
    public var suffix: String {
        switch self {
        case .major: return ""
        case .minor: return "m"
        case .diminished: return "°"
        }
    }
}

public enum Inversion: String, Sendable, CaseIterable {
    case root, first, second
    public var label: String {
        switch self {
        case .root: return "root position"
        case .first: return "1st inversion"
        case .second: return "2nd inversion"
        }
    }
    public var short: String {
        switch self {
        case .root: return "root"
        case .first: return "1st inv"
        case .second: return "2nd inv"
        }
    }
    var index: Int { Inversion.allCases.firstIndex(of: self)! }
}

public struct Triad: Equatable, Hashable, Sendable {
    public let root: Int  // pitch class 0...11
    public let quality: Quality
    public let inversion: Inversion
    public init(root: Int, quality: Quality, inversion: Inversion) {
        self.root = mod12(root); self.quality = quality; self.inversion = inversion
    }
    public var pitchClasses: Set<Int> {
        let i = quality.intervals
        return [root, mod12(root + i.third), mod12(root + i.fifth)]
    }

    /// Recognises a major/minor/diminished triad from held MIDI notes (any octave, doublings allowed).
    /// The lowest held note decides the inversion.
    public static func identify(_ notes: Set<Int>) -> Triad? {
        guard let bass = notes.min() else { return nil }
        let pcs = Set(notes.map(mod12))
        guard pcs.count == 3 else { return nil }
        for r in pcs {
            for q in Quality.allCases {
                let i = q.intervals
                let third = mod12(r + i.third), fifth = mod12(r + i.fifth)
                guard pcs == [r, third, fifth] else { continue }
                let b = mod12(bass)
                let inv: Inversion = b == r ? .root : (b == third ? .first : .second)
                return Triad(root: r, quality: q, inversion: inv)
            }
        }
        return nil
    }
}

// MARK: - Scale degrees

public enum Degree: Int, CaseIterable, Sendable {
    case I, ii, iii, IV, V, vi, vii

    public var numeral: String { ["I", "ii", "iii", "IV", "V", "vi", "vii°"][rawValue] }
    public var quality: Quality {
        [.major, .minor, .minor, .major, .major, .minor, .diminished][rawValue]
    }
    public init?(numeral: String) {
        switch numeral.trimmingCharacters(in: .whitespaces) {
        case "I": self = .I
        case "ii": self = .ii
        case "iii": self = .iii
        case "IV": self = .IV
        case "V": self = .V
        case "vi": self = .vi
        case "vii°", "viio", "vii0", "vii": self = .vii
        default: return nil
        }
    }
}

// MARK: - Keys

public struct Key: Equatable, Hashable, Sendable {
    public let tonic: SpelledNote

    public init(tonic: SpelledNote) { self.tonic = tonic }

    /// Accepts "C", "F#", "F♯", "Bb", "B♭".
    public init?(name: String) {
        let chars = Array(name.trimmingCharacters(in: .whitespaces))
        guard let first = chars.first,
              let letter = letterNames.firstIndex(of: String(first).uppercased()) else { return nil }
        var acc = 0
        for c in chars.dropFirst() {
            switch c {
            case "#", "♯": acc += 1
            case "b", "♭": acc -= 1
            default: return nil
            }
        }
        guard abs(acc) <= 1 else { return nil }
        tonic = SpelledNote(letter: letter, accidental: acc)
    }

    /// Each step adds one sharp (or removes one flat). Twelve weeks visits every major key.
    public static let circleOfFifths: [Key] =
        ["C", "G", "D", "A", "E", "B", "F♯", "D♭", "A♭", "E♭", "B♭", "F"].map { Key(name: $0)! }

    public var name: String { tonic.name }

    public var scale: [SpelledNote] {
        (0..<7).map { i in
            let letter = (tonic.letter + i) % 7
            var acc = mod12(tonic.pc + majorSteps[i]) - letterPCs[letter]
            if acc > 6 { acc -= 12 }
            if acc < -6 { acc += 12 }
            return SpelledNote(letter: letter, accidental: acc)
        }
    }

    /// Sharps/flats in key-signature order (F♯ C♯ G♯… / B♭ E♭ A♭…).
    public var accidentals: [SpelledNote] {
        let altered = scale.filter { $0.accidental != 0 }
        guard let firstAcc = altered.first else { return [] }
        let order = firstAcc.accidental > 0 ? [3, 0, 4, 1, 5, 2, 6] : [6, 2, 5, 1, 4, 0, 3]
        return altered.sorted { order.firstIndex(of: $0.letter)! < order.firstIndex(of: $1.letter)! }
    }

    public var signature: String {
        let a = accidentals
        guard let f = a.first else { return "no sharps or flats" }
        let kind = f.accidental > 0 ? "sharp" : "flat"
        return "\(a.count) \(kind)\(a.count > 1 ? "s" : ""): " + a.map(\.name).joined(separator: " ")
    }

    var prefersFlats: Bool { scale.contains { $0.accidental < 0 } }

    /// Spell any pitch class: the in-key spelling if it's in the scale, otherwise a sharp/flat
    /// matching this key's flavour.
    public func spell(pc: Int) -> String {
        let p = mod12(pc)
        if let n = scale.first(where: { $0.pc == p }) { return n.name }
        let sharps = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        let flats = ["C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"]
        return prefersFlats ? flats[p] : sharps[p]
    }

    public func chordTones(_ d: Degree) -> [SpelledNote] {
        let s = scale, r = d.rawValue
        return [s[r], s[(r + 2) % 7], s[(r + 4) % 7]]
    }

    /// Chord tones bottom-to-top for an inversion (1st inv puts the 3rd in the bass, etc.).
    public func voicing(_ d: Degree, _ inv: Inversion) -> [SpelledNote] {
        let t = chordTones(d), k = inv.index
        return Array(t[k...] + t[..<k])
    }

    public func chordName(_ d: Degree) -> String { scale[d.rawValue].name + d.quality.suffix }

    public func degree(of t: Triad) -> Degree? {
        Degree.allCases.first { scale[$0.rawValue].pc == t.root && $0.quality == t.quality }
    }

    /// The degree whose chord is built on this pitch class, if it's a note of the scale.
    public func degree(rootedOn pc: Int) -> Degree? {
        Degree.allCases.first { scale[$0.rawValue].pc == mod12(pc) }
    }

    public func name(of t: Triad) -> String {
        if let d = degree(of: t) { return chordName(d) }
        return spell(pc: t.root) + t.quality.suffix
    }

    /// Short, concrete practice prompts for the week.
    public func drills() -> [String] {
        func v(_ d: Degree, _ i: Inversion) -> String { voicing(d, i).map(\.name).joined(separator: " ") }
        let s = scale
        var out: [String] = []
        if accidentals.isEmpty {
            out.append("Key of \(name): all white keys. Learn the shapes here first.")
        } else {
            let names = accidentals.map(\.name).joined(separator: ", ")
            out.append("Key signature: \(names). Every chord this week uses \(accidentals.count == 1 ? "it" : "them").")
        }
        out.append("Same pattern in every key: I IV V are major, ii iii vi minor, vii° diminished.")
        out.append("Thumb anchor (I → IV): \(v(.I, .root))  →  \(v(.IV, .second)). Keep \(s[0].name) under your thumb.")
        out.append("Pinky anchor (I → V): \(v(.I, .root))  →  \(v(.V, .first)). Keep \(s[4].name) under your pinky.")
        out.append("Smooth ii–V–I: \(v(.ii, .root))  →  \(v(.V, .first))  →  \(v(.I, .root)). Move as few fingers as you can.")
        out.append("Listen: vii° (\(v(.vii, .root))) sounds tense. Play it, then I, and hear it resolve.")
        out.append("Relative minor: vi (\(chordName(.vi))) uses the same notes as \(name) major but sounds sadder.")
        return out
    }
}

// MARK: - Weekly key schedule

public struct KeySchedule: Sendable {
    public let startKey: Key
    public let startDate: Date
    public let changeWeekday: Int  // Calendar weekday: 1 = Sunday … 6 = Friday … 7 = Saturday

    public init(startKey: Key, startDate: Date, changeWeekday: Int) {
        self.startKey = startKey; self.startDate = startDate; self.changeWeekday = changeWeekday
    }

    public struct Position: Sendable {
        public let key: Key
        public let weekIndex: Int
        public let nextChange: Date
        public let nextKey: Key
    }

    /// The first key always gets at least a full week; after that the key moves one step around the
    /// circle of fifths on each `changeWeekday`.
    public func position(on date: Date, calendar: Calendar = .current) -> Position {
        let start = calendar.startOfDay(for: startDate)
        var first = calendar.date(byAdding: .day, value: 7, to: start)!
        while calendar.component(.weekday, from: first) != changeWeekday {
            first = calendar.date(byAdding: .day, value: 1, to: first)!
        }
        let day = calendar.startOfDay(for: date)
        var idx = 0
        if day >= first {
            let days = calendar.dateComponents([.day], from: first, to: day).day!
            idx = days / 7 + 1
        }
        let next = calendar.date(byAdding: .day, value: idx * 7, to: first)!
        let circle = Key.circleOfFifths
        let startIdx = circle.firstIndex { $0.tonic.pc == startKey.tonic.pc } ?? 0
        return Position(key: circle[(startIdx + idx) % 12], weekIndex: idx,
                        nextChange: next, nextKey: circle[(startIdx + idx + 1) % 12])
    }
}
