import AppKit
import ChordataCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = Store()
    private let midi = MIDIInput()
    private let piano = PianoSound()
    private let hud = HUD()
    private let engine = ChordEngine()
    private var statusItem: NSStatusItem!
    private var evalWork: DispatchWorkItem?
    private var phrase: [(degree: Degree?, name: String)]?  // non-nil while the phrase pad is held
    private var timer: Timer?
    private var shownKey = ""
    private let chordPanel = ChordPanel()
    private let summary = SummaryPanel()
    private var summaryWork: DispatchWorkItem?
    private var previewWork: DispatchWorkItem?
    private var liveTitle: NSAttributedString?  // last note / chord while playing; nil = show the key
    private var revertTitleWork: DispatchWorkItem?
    private var hiddenByUs: [NSRunningApplication] = []

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.bootstrap()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateTitle()

        midi.filter = store.config.midiSource
        midi.onMessage = { [weak self] s, a, b in self?.handleMIDI(status: s, d1: a, d2: b) }
        midi.onSourcesChanged = { [weak self] in
            guard let self else { return }
            if self.midi.connectedNames.isEmpty { self.engine.reset(); self.piano.allOff() }
        }
        midi.start()

        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        if store.loadConfig() {
            if let err = store.configError {
                hud.show("⚠︎", "config.json has an error", err, accent: .systemOrange, hold: 3)
            } else {
                midi.filter = store.config.midiSource
                midi.reconnect()
                hud.show("✓", "Config reloaded", hold: 1)
            }
        }
        updateTitle()
    }

    private func updateTitle() {
        guard let button = statusItem.button else { return }
        let key = store.currentKey()
        if key.name != shownKey {
            if shownKey != "" && !store.state.paused && store.state.hud {
                hud.show(key.name + " major", "Key changed", key.signature, accent: .systemPurple, hold: 3)
            }
            shownKey = key.name
        }
        button.image = NSImage(systemSymbolName: "pianokeys", accessibilityDescription: "Chordata")
        button.image?.isTemplate = true
        button.imagePosition = .imageLeft
        if let live = liveTitle {
            button.attributedTitle = live
        } else {
            button.title = " " + key.name + (store.state.paused ? " ⏸" : "")
        }
    }

    /// Menu bar shows what you're touching: each note in orange as you press it, then the chord.
    private func setLiveTitle(_ text: String, _ color: NSColor) {
        revertTitleWork?.cancel()
        liveTitle = NSAttributedString(string: " " + text, attributes: [
            .foregroundColor: color,
            .font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize),
        ])
        updateTitle()
    }

    private func revertTitleSoon() {
        revertTitleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.liveTitle = nil; self?.updateTitle() }
        revertTitleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    // MARK: MIDI

    private var suppressed: Bool {
        store.state.paused || inMusicApp
    }

    private var inMusicApp: Bool {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return store.config.pauseWhenFrontmost.contains(id)
    }

    private func handleMIDI(status: UInt8, d1: UInt8, d2: UInt8) {
        let type = status & 0xF0
        let channel = Int(status & 0x0F) + 1
        let isOn = type == 0x90 && d2 > 0
        let isOff = type == 0x80 || (type == 0x90 && d2 == 0)
        guard isOn || isOff else { return }  // ignore aftertouch, CCs, etc.
        let note = Int(d1)
        let cfg = store.config

        if channel == cfg.phrasePad.channel {
            if note == cfg.phrasePad.note {
                isOn ? beginPhrase() : endPhrase()
            }
            return
        }
        if let kb = cfg.keyboardChannel, kb != channel { return }

        let quiet = suppressed
        if isOn {
            engine.noteOn(note, at: ProcessInfo.processInfo.systemUptime)
            if store.state.sound && !quiet { piano.noteOn(note, velocity: Int(d2)) }
            if !quiet { setLiveTitle(store.currentKey().spell(pc: note), .systemOrange) }
        } else {
            engine.noteOff(note)
            piano.noteOff(note)
            if engine.held.isEmpty { revertTitleSoon() }
        }
        if chordPanel.isVisible {
            chordPanel.updateLive(held: engine.held, recognised: Triad.identify(engine.held))
        }
        scheduleEvaluate()
        scheduleSummaryGesture()
        schedulePreview()
    }

    private func scheduleEvaluate() {
        evalWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let r = self.engine.evaluate(at: ProcessInfo.processInfo.systemUptime) else { return }
            self.landed(r)
        }
        evalWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(store.config.settleMs), execute: work)
    }

    // MARK: Root note preview

    /// Resting on one key that is the root of a mapped chord shows, in the menu bar, what playing
    /// the whole chord would do.
    private func schedulePreview() {
        previewWork?.cancel()
        guard engine.held.count == 1 else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.suppressed, self.phrase == nil,
                  self.engine.held.count == 1, let note = self.engine.held.first else { return }
            let key = self.store.currentKey()
            guard let d = key.degree(rootedOn: note), let binding = self.store.config.binding(d) else { return }
            self.setLiveTitle("\(key.chordName(d)) → \(binding.action(for: .root).label)", .systemOrange)
        }
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500), execute: work)
    }

    // MARK: Shortcut summary

    /// Lowest + highest key together opens the summary, and again closes it. They have to stay down
    /// alone for a moment, so a wide chord whose outer notes arrive first doesn't trigger it.
    private func scheduleSummaryGesture() {
        summaryWork?.cancel()
        guard engine.isHoldingOuterKeys else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.engine.isHoldingOuterKeys, !self.inMusicApp else { return }
            if self.summary.isVisible { self.summary.close() } else { self.showSummary() }
        }
        summaryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(180), execute: work)
    }

    @objc private func showSummary() {
        store.loadConfig()
        summary.show(key: store.currentKey(), config: store.config, padName: padName)
    }

    private var padName: String {
        let pad = store.config.phrasePad
        return pad.channel == 10 && (36...43).contains(pad.note) ? "pad \(pad.note - 35)" : "the phrase pad"
    }

    // MARK: Chords → actions

    private func landed(_ r: Recognition) {
        guard !suppressed else { return }
        let key = store.currentKey()
        let degree = key.degree(of: r.triad)
        let name = key.name(of: r.triad)
        let played = r.notes.map { key.spell(pc: $0) }.joined(separator: " ")
        let invText = r.triad.inversion == .root ? "" : " · " + r.triad.inversion.label
        var actionLabel = ""
        setLiveTitle(name, degree == nil ? .secondaryLabelColor : .systemGreen)

        if phrase != nil {
            phrase!.append((degree, name))
            let numerals = phrase!.map { $0.degree?.numeral ?? "?" }.joined(separator: " → ")
            showHUD(phrase!.map(\.name).joined(separator: " → "), numerals + "   (let go of the pad to run)", played)
            actionLabel = "phrase"
        } else if let d = degree, let binding = store.config.binding(d) {
            let action = binding.action(for: r.triad.inversion)
            summary.close()  // get out of the way of whatever the shortcut opens
            actionLabel = perform(action)
            showHUD(name, "\(d.numeral)\(invText)  →  \(actionLabel)", played)
        } else if let d = degree {
            showHUD(name, "\(d.numeral)\(invText)  →  nothing mapped", played)
        } else {
            showHUD(name, "not in \(key.name) major" + invText, played, accent: .secondaryLabelColor)
        }

        store.log([ISO8601DateFormatter().string(from: Date()), key.name, name, degree?.numeral ?? "",
                   r.triad.inversion.rawValue, "\(r.elapsedMs)", "\(r.wrongNotes)", actionLabel])
    }

    /// Runs an action and returns the label to show. `chordata:` commands are built in.
    private func perform(_ action: ActionSpec) -> String {
        let command = action.run.trimmingCharacters(in: .whitespaces)
        switch command {
        case "chordata:show-desktop": return toggleDesktop()
        case _ where command.hasPrefix("chordata:key "):
            return press(String(command.dropFirst("chordata:key ".count)), label: action.label)
        default:
            Shell.run(action.run)
            return action.label
        }
    }

    /// Presses a keyboard shortcut, e.g. to summon another app's global hotkey. macOS only allows
    /// this with Accessibility permission, so ask for it if it's missing.
    private func press(_ spec: String, label: String) -> String {
        guard let stroke = Keystroke(spec) else { return "unknown shortcut \"\(spec)\"" }
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else {
            return "allow Chordata in Accessibility settings, then play again"
        }
        var flags: CGEventFlags = []
        if stroke.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if stroke.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if stroke.modifiers.contains(.control) { flags.insert(.maskControl) }
        if stroke.modifiers.contains(.shift) { flags.insert(.maskShift) }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: stroke.keyCode, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
        return label
    }

    /// Hide every app to show the desktop. Play it again (before un-hiding anything yourself) to
    /// bring them all back. No permissions needed.
    private func toggleDesktop() -> String {
        let ws = NSWorkspace.shared
        let finder = ws.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }
        let visible = ws.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && $0 != finder && $0 != NSRunningApplication.current
        }
        let restorable = hiddenByUs.filter { !$0.isTerminated && $0.isHidden }
        if visible.isEmpty && !restorable.isEmpty {
            for app in restorable { app.unhide() }
            restorable.last?.activate()
            hiddenByUs = []
            return "Windows back"
        }
        finder?.activate()
        for app in visible { app.hide() }
        hiddenByUs = visible
        return "Show desktop (play again to undo)"
    }

    private func beginPhrase() {
        guard !suppressed else { return }
        phrase = []
        showHUD("…", "Phrase: play your chords, then let go of the pad", "", accent: .systemTeal, hold: 2)
    }

    private func endPhrase() {
        guard let p = phrase else { return }
        phrase = nil
        guard !p.isEmpty else { return }
        let degrees = p.compactMap(\.degree)
        let chords = p.map(\.name).joined(separator: " → ")
        if degrees.count == p.count,
           let match = store.config.progressions.first(where: { $0.degrees == degrees }) {
            summary.close()
            _ = perform(ActionSpec(label: match.name, run: match.run))
            showHUD(match.name, chords, degrees.map(\.numeral).joined(separator: " → "), accent: .systemTeal, hold: 2.2)
            store.log([ISO8601DateFormatter().string(from: Date()), store.currentKey().name, chords, "", "", "", "",
                       "progression: " + match.name])
        } else {
            showHUD("No match", chords, "Mapped: " + store.config.progressions.map { $0.chords.joined(separator: "–") }
                .joined(separator: ", "), accent: .secondaryLabelColor, hold: 2.2)
        }
    }

    private func showHUD(_ t: String, _ s: String, _ d: String, accent: NSColor = .labelColor, hold: TimeInterval = 1.6) {
        guard store.state.hud else { return }
        hud.show(t, s, d, accent: accent, hold: hold)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        store.loadConfig()
        updateTitle()
        menu.removeAllItems()
        let cfg = store.config
        let key = store.currentKey()
        let pos = store.schedule.position(on: Date())

        menu.addItem(header("Key of \(key.name) major"))
        menu.addItem(info(key.signature.prefix(1).uppercased() + key.signature.dropFirst()))
        if store.state.lockedKey != nil {
            menu.addItem(info("Locked to \(key.name). Weekly changes are paused."))
        } else {
            let f = DateFormatter()
            f.dateFormat = "EEEE, MMM d"
            menu.addItem(info("Moves to \(pos.nextKey.name) major on \(f.string(from: pos.nextChange))"))
        }
        if let err = store.configError {
            menu.addItem(info("⚠︎ config.json error: \(err). Using the last good version."))
        }

        menu.addItem(.separator())
        menu.addItem(sectionTitle("CHORDS · click to hear it and see the shape"))
        for d in Degree.allCases {
            let b = cfg.binding(d)
            let tones = key.chordTones(d).map(\.name).joined(separator: " ")
            menu.addItem(row(d.numeral, key.chordName(d), tones, b?.label ?? "-",
                             action: #selector(playChord(_:)), payload: [d.rawValue, 0]))
            for inv in [Inversion.first, .second] {
                guard let spec = b?.inversions?[inv.rawValue] else { continue }
                let v = key.voicing(d, inv).map(\.name).joined(separator: " ")
                menu.addItem(row("", "  " + inv.short, v, spec.label,
                                 action: #selector(playChord(_:)), payload: [d.rawValue, inv == .first ? 1 : 2], dim: true))
            }
        }

        menu.addItem(.separator())
        menu.addItem(sectionTitle("PROGRESSIONS · hold \(padName), play, let go"))
        for (i, p) in cfg.progressions.enumerated() {
            let names = (p.degrees ?? []).map { key.chordName($0) }.joined(separator: " ")
            menu.addItem(row(p.chords.joined(separator: "–"), "", names, p.name,
                             action: #selector(playProgression(_:)), payload: [i]))
        }

        menu.addItem(.separator())
        menu.addItem(command("Show all shortcuts (lowest + highest key)", #selector(showSummary), "/"))
        menu.addItem(command("Show chord shapes", #selector(showShapes), "k"))
        let drills = NSMenuItem(title: "This week's drills", action: nil, keyEquivalent: "")
        let dm = NSMenu()
        for line in key.drills() {
            let it = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            it.isEnabled = false
            dm.addItem(it)
        }
        drills.submenu = dm
        menu.addItem(drills)

        let practice = NSMenuItem(title: "Practice key", action: nil, keyEquivalent: "")
        let pm = NSMenu()
        let follow = NSMenuItem(title: "Follow weekly schedule", action: #selector(setKey(_:)), keyEquivalent: "")
        follow.target = self
        follow.state = store.state.lockedKey == nil ? .on : .off
        pm.addItem(follow)
        pm.addItem(.separator())
        for k in Key.circleOfFifths {
            let it = NSMenuItem(title: "\(k.name) major  ·  \(k.signature)", action: #selector(setKey(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = k.name
            it.state = store.state.lockedKey == k.name ? .on : .off
            pm.addItem(it)
        }
        practice.submenu = pm
        menu.addItem(practice)

        menu.addItem(.separator())
        menu.addItem(toggle("Piano sound", store.state.sound, #selector(toggleSound)))
        menu.addItem(toggle("Show chord names on screen", store.state.hud, #selector(toggleHUD)))
        menu.addItem(toggle("Pause shortcuts", store.state.paused, #selector(togglePause)))
        let names = midi.connectedNames
        menu.addItem(info(names.isEmpty ? "MIDI: no \"\(cfg.midiSource)\" found. Plug in the MiniLab."
                                        : "MIDI: " + names.joined(separator: ", ")))

        menu.addItem(.separator())
        menu.addItem(command("Edit shortcuts (config.json)…", #selector(editConfig), ","))
        menu.addItem(command("Open practice log", #selector(openLog), ""))
        menu.addItem(command("Quit Chordata", #selector(quit), "q"))
    }

    private func header(_ s: String) -> NSMenuItem {
        let it = NSMenuItem(title: s, action: nil, keyEquivalent: "")
        it.attributedTitle = NSAttributedString(string: s, attributes: [.font: NSFont.boldSystemFont(ofSize: 14)])
        it.isEnabled = false
        return it
    }

    private func info(_ s: String) -> NSMenuItem {
        let it = NSMenuItem(title: s, action: nil, keyEquivalent: "")
        it.isEnabled = false
        return it
    }

    private func sectionTitle(_ s: String) -> NSMenuItem {
        if #available(macOS 14.0, *) { return NSMenuItem.sectionHeader(title: s) }
        return info(s)
    }

    private func row(_ a: String, _ b: String, _ c: String, _ d: String,
                     action: Selector, payload: [Int], dim: Bool = false) -> NSMenuItem {
        let para = NSMutableParagraphStyle()
        para.tabStops = [56, 112, 210].map { NSTextTab(textAlignment: .left, location: $0) }
        let base = NSFont.menuFont(ofSize: 0)
        let s = NSMutableAttributedString()
        let main: NSColor = dim ? .secondaryLabelColor : .labelColor
        s.append(NSAttributedString(string: a + "\t", attributes: [.font: NSFont.boldSystemFont(ofSize: base.pointSize), .foregroundColor: main]))
        s.append(NSAttributedString(string: b + "\t", attributes: [.font: NSFont.boldSystemFont(ofSize: base.pointSize), .foregroundColor: main]))
        s.append(NSAttributedString(string: c + "\t", attributes: [.font: NSFont.monospacedSystemFont(ofSize: base.pointSize - 1, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor]))
        s.append(NSAttributedString(string: d, attributes: [.font: base, .foregroundColor: main]))
        s.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: s.length))
        let it = NSMenuItem(title: "\(a) \(b) \(c) \(d)", action: action, keyEquivalent: "")
        it.attributedTitle = s
        it.target = self
        it.representedObject = payload
        return it
    }

    private func toggle(_ title: String, _ on: Bool, _ sel: Selector) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        it.target = self
        it.state = on ? .on : .off
        return it
    }

    private func command(_ title: String, _ sel: Selector, _ key: String) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        it.target = self
        return it
    }

    // MARK: Menu actions

    /// MIDI notes for a chord voicing, built upward from around middle C.
    private func midiNotes(_ key: Key, _ d: Degree, _ inv: Inversion) -> [Int] {
        var out: [Int] = []
        for n in key.voicing(d, inv) {
            var m = 48 + n.pc
            if out.isEmpty { if m < 53 { m += 12 } } else { while m <= out.last! { m += 12 } }
            out.append(m)
        }
        return out
    }

    @objc private func playChord(_ sender: NSMenuItem) {
        guard let p = sender.representedObject as? [Int], let d = Degree(rawValue: p[0]) else { return }
        let inv = [Inversion.root, .first, .second][p[1]]
        let key = store.currentKey()
        piano.play(midiNotes(key, d, inv), duration: 1.2)
        chordPanel.show(key: key, degree: d, binding: store.config.binding(d))
    }

    @objc private func showShapes() {
        let key = store.currentKey()
        let d = chordPanel.key == key ? chordPanel.degree : .I
        chordPanel.show(key: key, degree: d, binding: store.config.binding(d))
    }

    @objc private func playProgression(_ sender: NSMenuItem) {
        guard let i = (sender.representedObject as? [Int])?.first, i < store.config.progressions.count,
              let degrees = store.config.progressions[i].degrees else { return }
        let key = store.currentKey()
        for (n, d) in degrees.enumerated() {
            piano.play(midiNotes(key, d, .root), after: Double(n) * 0.75, duration: 0.7)
        }
    }

    @objc private func setKey(_ sender: NSMenuItem) {
        store.state.lockedKey = sender.representedObject as? String
        updateTitle()
    }

    @objc private func toggleSound() { store.state.sound.toggle(); if !store.state.sound { piano.allOff() } }
    @objc private func toggleHUD() { store.state.hud.toggle() }
    @objc private func togglePause() { store.state.paused.toggle(); updateTitle() }
    @objc private func editConfig() { NSWorkspace.shared.open(store.configURL) }
    @objc private func openLog() { NSWorkspace.shared.activateFileViewerSelecting([store.logURL]) }
    @objc private func quit() { NSApp.terminate(nil) }
}
