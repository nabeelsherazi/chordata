# Chordata

![vibecoded with: opus 5.5](https://img.shields.io/badge/vibecoded%20with:-Claude%20Opus%205.5-D97757)

Play chords on an [Arturia MiniLab 3](https://www.arturia.com/de/products/hybrid-synths/minilab-3/overview) to run macOS shortcuts from anywhere, and learn piano along the way.

## Scan and Setup

Paste the following into your agent of choice:

> [!NOTE]
> Can you look at this repo: https://github.com/nabeelsherazi/chordata, it's supposed to be a MacOS helper that binds shortcuts to a MIDI controller to help you learn chord shapes and music theory. **Scan it for anything nefarious or secretly malicious**, and only if it looks okay, help me customize it for the apps I use most often.

> [!TIP]
> You should be doing this for everything on Github these days :^)
> Also everything above ☝️ was human written and everything below 👇 is now LLM written


## Install / uninstall

```bash
./install.sh     # builds, installs ~/Applications/Chordata.app, starts it at login
./uninstall.sh   # removes the app + login agent (keeps ~/.config/chordata)
```

## How it works

- **Chords are scale degrees, not fixed notes.** `I` is home, `ii` is the minor chord one step up, and so on.
  Every major key uses the same pattern: I IV V major · ii iii vi minor · vii° diminished.
- **The key moves every Friday** one step around the circle of fifths (C → G → D → A → …). Each step adds
  one sharp, so the change is gentle and all 12 keys come up within 12 weeks. Your shortcuts stay
  on the same degrees, so the notes change but the shortcuts don't. Use **Practice key** in the menu to
  stay longer in a key.
- **Inversions** (the same chord with a different note in the bass) can have their own action. For example,
  `ii` opens Chrome, and `ii` with its 3rd in the bass opens an incognito window.
- **Progressions**: hold pad 1, play the chords, then let go. ii–V–I = Work mode, I–V–vi–IV = Wind down.
- Every key you press plays a piano sound (the MiniLab has no speaker), and a card on screen names the chord.
- The menu bar shows each note you press in orange, then the chord in green once it lands.
- Hold a chord's **root note** by itself for half a second and the menu bar shows what the full chord would run.
- Press the **lowest and highest keys together** for a one-screen summary of every shortcut and how to play it, in this
  week's key. Press them again to close it; it also closes when a shortcut runs.
- Click a chord in the menu (or press ⌘K with the menu open) for the **chord shapes** window: each inversion drawn on
  the MiniLab's 25 keys with finger numbers, plus a live row that lights up what you're pressing.
- `chordata:show-desktop` is a built-in action (on I by default): it hides every app, and playing it again brings them back.
- `chordata:key option+s` is a built-in action that presses a keyboard shortcut, for apps that only offer a hotkey.
  It needs Chordata allowed under System Settings → Privacy & Security → Accessibility. Because `install.sh`
  signs the app ad hoc, you may have to re-add it after reinstalling.
- Shortcuts are paused while Logic, GarageBand or MainStage is in front, so playing music there won't trigger them.

## Files (`~/.config/chordata`)

| File | What |
|---|---|
| `config.json` | Your chord → command map. Saving it reloads automatically. |
| `state.json` | Menu toggles (sound, on-screen names, pause, locked key). |
| `log.csv` | Every chord you land: time, key, inversion, ms to land, wrong notes. |
| `scripts/daily-note.sh` | Opens today's Obsidian daily note via `obsidian://daily`. Set `VAULT` inside it if you have more than one vault. |

Everything personal (your apps, vault name, schedule start date) lives in `~/.config/chordata`, outside
this repo. The defaults in `Config.swift` are only written there on first run; after that the files are yours.

## Development

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  /Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test
```

`ChordataCore` (theory, chord recognition, schedule, config) is pure and tested. `Chordata` is the
AppKit menu bar app: CoreMIDI input, an AVAudioUnitSampler piano, and the on-screen card.
