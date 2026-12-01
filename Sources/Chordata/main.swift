import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    ChordPanel().snapshot(to: CommandLine.arguments[i + 1])
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.run()
