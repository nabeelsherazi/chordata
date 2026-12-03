import Foundation

public struct ActionSpec: Codable, Sendable {
    public var label: String
    public var run: String
    public init(label: String, run: String) { self.label = label; self.run = run }
}

/// A keyboard shortcut written like "option+s" or "cmd+shift+space".
public struct Keystroke: Equatable, Sendable {
    public enum Modifier: Sendable { case command, option, control, shift }
    public let keyCode: UInt16  // macOS virtual key code (US layout)
    public let modifiers: Set<Modifier>

    private static let keyCodes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
        "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40,
        "n": 45, "m": 46, "space": 49,
    ]
    private static let modifierNames: [String: Modifier] = [
        "cmd": .command, "command": .command, "opt": .option, "option": .option, "alt": .option,
        "ctrl": .control, "control": .control, "shift": .shift,
    ]

    public init?(_ spec: String) {
        var parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.popLast(), let code = Self.keyCodes[last] else { return nil }
        let mods = parts.compactMap { Self.modifierNames[$0] }
        guard mods.count == parts.count else { return nil }
        keyCode = code
        modifiers = Set(mods)
    }
}

public struct ChordBinding: Codable, Sendable {
    public var label: String
    public var run: String
    /// Optional variants keyed by "first" / "second" (inversion). Root position uses label/run.
    public var inversions: [String: ActionSpec]?

    public func action(for inv: Inversion) -> ActionSpec {
        inversions?[inv.rawValue] ?? ActionSpec(label: label, run: run)
    }
}

public struct ProgressionSpec: Codable, Sendable {
    public var name: String
    public var chords: [String]  // Roman numerals, e.g. ["ii", "V", "I"]
    public var run: String

    public var degrees: [Degree]? {
        let d = chords.compactMap(Degree.init(numeral:))
        return d.count == chords.count ? d : nil
    }
}

public struct PadSpec: Codable, Sendable {
    public var channel: Int  // 1...16
    public var note: Int
}

public struct ScheduleSpec: Codable, Sendable {
    public var startKey: String
    public var startDate: String  // yyyy-MM-dd
    public var changeDay: String  // "friday"
}

public struct Config: Codable, Sendable {
    public var chords: [String: ChordBinding]
    public var progressions: [ProgressionSpec]
    public var schedule: ScheduleSpec
    public var phrasePad: PadSpec
    public var keyboardChannel: Int?
    public var midiSource: String
    public var pauseWhenFrontmost: [String]
    public var settleMs: Int

    public func binding(_ d: Degree) -> ChordBinding? {
        chords.first { Degree(numeral: $0.key) == d }?.value
    }

    public func makeSchedule() -> KeySchedule {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let days = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        return KeySchedule(
            startKey: Key(name: schedule.startKey) ?? Key(name: "C")!,
            startDate: f.date(from: schedule.startDate) ?? Date(),
            changeWeekday: (days.firstIndex(of: schedule.changeDay.lowercased()) ?? 5) + 1)
    }

    public static func decode(_ data: Data) throws -> Config {
        try JSONDecoder().decode(Config.self, from: data)
    }

    /// Replaced with the install date when config.json is first written.
    public static let startDatePlaceholder = "__TODAY__"

    public static var defaults: Config { try! decode(Data(defaultText.utf8)) }

    /// Written to ~/.config/chordata/config.json on first run. Hand-ordered so it reads top to bottom.
    public static let defaultText = #"""
{
  "_help": "Chords are scale degrees, so they follow the key as it changes each week. Commands run in zsh. Inversion variants fire when that note is in the bass. Progressions fire when you hold the phrase pad, play the chords, then let go. Saved changes load within a couple of seconds. Built-ins: \"chordata:show-desktop\" hides every app; play it again to bring them back. \"chordata:key option+s\" presses a keyboard shortcut (needs Accessibility permission).",

  "chords": {
    "I":    { "label": "Show desktop",     "run": "chordata:show-desktop" },
    "ii":   { "label": "Chrome",           "run": "open -a 'Google Chrome'",
              "inversions": { "first": { "label": "Incognito window", "run": "open -na 'Google Chrome' --args --incognito" } } },
    "iii":  { "label": "Claude",           "run": "open -a Claude" },
    "IV":   { "label": "Terminal",         "run": "open -a Terminal" },
    "V":    { "label": "Play / pause",     "run": "osascript -e 'tell application \"Spotify\" to playpause'",
              "inversions": { "first": { "label": "Next track", "run": "osascript -e 'tell application \"Spotify\" to next track'" } } },
    "vi":   { "label": "Daily note",       "run": "~/.config/chordata/scripts/daily-note.sh" },
    "vii°": { "label": "Lock screen",      "run": "pmset displaysleepnow" }
  },

  "progressions": [
    { "name": "Work mode", "chords": ["ii", "V", "I"],
      "run": "~/.config/chordata/scripts/daily-note.sh; open -a 'Google Chrome'; osascript -e 'tell application \"Spotify\" to play'" },
    { "name": "Wind down", "chords": ["I", "V", "vi", "IV"],
      "run": "osascript -e 'tell application \"Spotify\" to pause'; ~/.config/chordata/scripts/daily-note.sh" }
  ],

  "schedule": { "startKey": "C", "startDate": "__TODAY__", "changeDay": "friday" },

  "phrasePad": { "channel": 10, "note": 36 },
  "keyboardChannel": 1,
  "midiSource": "Minilab3 MIDI",
  "pauseWhenFrontmost": ["com.apple.logic10", "com.apple.garageband10", "com.apple.mainstage3"],
  "settleMs": 45
}
"""#
}

/// Things you flip from the menu bar (kept apart from config.json so your edits there stay put).
public struct AppState: Codable, Sendable {
    public var paused = false
    public var sound = true
    public var hud = true
    public var lockedKey: String?
    public init() {}
}
