import XCTest
@testable import ChordataCore

final class TheoryTests: XCTestCase {
    func testIdentifyInversions() {
        XCTAssertEqual(Triad.identify([60, 64, 67]), Triad(root: 0, quality: .major, inversion: .root))
        XCTAssertEqual(Triad.identify([64, 67, 72]), Triad(root: 0, quality: .major, inversion: .first))
        XCTAssertEqual(Triad.identify([55, 60, 64, 72]), Triad(root: 0, quality: .major, inversion: .second))
        XCTAssertEqual(Triad.identify([62, 65, 69]), Triad(root: 2, quality: .minor, inversion: .root))
        XCTAssertEqual(Triad.identify([59, 62, 65]), Triad(root: 11, quality: .diminished, inversion: .root))
        XCTAssertNil(Triad.identify([60, 64]))
        XCTAssertNil(Triad.identify([60, 64, 67, 71]))  // Cmaj7 is not a triad
        XCTAssertNil(Triad.identify([60, 64, 68]))      // augmented not handled
    }

    func testScalesSpelledProperly() {
        XCTAssertEqual(Key(name: "F#")!.scale.map(\.name), ["F♯", "G♯", "A♯", "B", "C♯", "D♯", "E♯"])
        XCTAssertEqual(Key(name: "Db")!.scale.map(\.name), ["D♭", "E♭", "F", "G♭", "A♭", "B♭", "C"])
        XCTAssertEqual(Key(name: "D")!.signature, "2 sharps: F♯ C♯")
        XCTAssertEqual(Key(name: "Eb")!.signature, "3 flats: B♭ E♭ A♭")
        XCTAssertEqual(Key(name: "C")!.signature, "no sharps or flats")
    }

    func testDegrees() {
        let g = Key(name: "G")!
        XCTAssertEqual(g.chordName(.vii), "F♯°")
        XCTAssertEqual(g.degree(of: Triad(root: 2, quality: .major, inversion: .first)), .V)
        XCTAssertNil(g.degree(of: Triad(root: 2, quality: .minor, inversion: .root)))  // Dm not in G
        XCTAssertEqual(Key(name: "C")!.voicing(.IV, .second).map(\.name), ["C", "F", "A"])
        XCTAssertEqual(Key(name: "C")!.voicing(.V, .first).map(\.name), ["B", "D", "G"])
    }

    func testDegreeRootedOnNote() {
        let g = Key(name: "G")!
        XCTAssertEqual(g.degree(rootedOn: 55), .I)    // G in any octave
        XCTAssertEqual(g.degree(rootedOn: 69), .ii)   // A
        XCTAssertEqual(g.degree(rootedOn: 66), .vii)  // F♯
        XCTAssertNil(g.degree(rootedOn: 65))          // F isn't in G major
    }

    func testEngineFiresOncePerChordAndOnLegatoChange() {
        let e = ChordEngine()
        e.noteOn(60, at: 0); e.noteOn(64, at: 0.01)
        XCTAssertNil(e.evaluate(at: 0.02))
        e.noteOn(67, at: 0.03)
        let r = e.evaluate(at: 0.08)
        XCTAssertEqual(r?.triad, Triad(root: 0, quality: .major, inversion: .root))
        XCTAssertEqual(r?.elapsedMs, 80)
        XCTAssertNil(e.evaluate(at: 0.2))  // still holding: no repeat
        // Voice-lead to F/C: keep C, move E→F and G→A
        e.noteOff(64); e.noteOff(67); e.noteOn(65, at: 0.5); e.noteOn(69, at: 0.5)
        XCTAssertEqual(e.evaluate(at: 0.55)?.triad, Triad(root: 5, quality: .major, inversion: .second))
        // Release everything; same chord again fires again
        e.noteOff(60); e.noteOff(65); e.noteOff(69)
        e.noteOn(61, at: 1); e.noteOff(61)  // stray note, released
        e.noteOn(60, at: 1.1); e.noteOn(65, at: 1.1); e.noteOn(66, at: 1.1); e.noteOff(66); e.noteOn(69, at: 1.12)
        let again = e.evaluate(at: 1.2)
        XCTAssertNotNil(again)
        XCTAssertEqual(again?.wrongNotes, 1)  // the F♯ slip
    }

    func testOuterKeys() {
        let e = ChordEngine()
        e.noteOn(48, at: 0)
        XCTAssertFalse(e.isHoldingOuterKeys)
        e.noteOn(72, at: 0.01)
        XCTAssertTrue(e.isHoldingOuterKeys)
        e.reset()
        e.noteOn(60, at: 1); e.noteOn(84, at: 1)  // octave buttons shifted up
        XCTAssertTrue(e.isHoldingOuterKeys)
        e.reset()
        e.noteOn(48, at: 2); e.noteOn(60, at: 2)  // one octave is not enough
        XCTAssertFalse(e.isHoldingOuterKeys)
        e.reset()
        // Letting go of a wide chord leaves the two Cs down for a moment
        e.noteOn(48, at: 3); e.noteOn(64, at: 3); e.noteOn(67, at: 3); e.noteOn(72, at: 3)
        e.noteOff(64); e.noteOff(67)
        XCTAssertFalse(e.isHoldingOuterKeys)
    }

    func testScheduleGivesFirstKeyAFullWeek() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func d(_ s: String) -> Date { let f = ISO8601DateFormatter(); return f.date(from: s + "T12:00:00Z")! }
        let s = KeySchedule(startKey: Key(name: "C")!, startDate: d("2026-12-01"), changeWeekday: 6)
        XCTAssertEqual(s.position(on: d("2026-12-04"), calendar: cal).key.name, "C")   // first Friday: too soon
        XCTAssertEqual(s.position(on: d("2026-12-10"), calendar: cal).key.name, "C")
        XCTAssertEqual(s.position(on: d("2026-12-11"), calendar: cal).key.name, "G")
        XCTAssertEqual(s.position(on: d("2026-12-18"), calendar: cal).key.name, "D")
        XCTAssertEqual(s.position(on: d("2026-12-01"), calendar: cal).nextKey.name, "G")
    }

    func testKeystrokeParsing() {
        XCTAssertEqual(Keystroke("option+s")?.keyCode, 1)
        XCTAssertEqual(Keystroke("option+s")?.modifiers, [.option])
        XCTAssertEqual(Keystroke("Cmd + Shift + Space")?.modifiers, [.command, .shift])
        XCTAssertNil(Keystroke("hyper+s"))
        XCTAssertNil(Keystroke("option+"))
        XCTAssertNil(Keystroke(""))
    }

    func testDefaultConfigParses() {
        let c = Config.defaults
        XCTAssertEqual(c.binding(.vii)?.label, "Lock screen")
        XCTAssertEqual(c.binding(.I)?.run, "chordata:show-desktop")
        XCTAssertEqual(c.binding(.ii)?.action(for: .first).label, "Incognito window")
        XCTAssertEqual(c.binding(.ii)?.action(for: .second).label, "Chrome")
        XCTAssertEqual(c.progressions.first?.degrees, [.ii, .V, .I])
    }
}
