import AppKit
import ChordataCore

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    ChordPanel().snapshot(to: CommandLine.arguments[i + 1])
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot-summary"), i + 1 < CommandLine.arguments.count {
    let custom = i + 2 < CommandLine.arguments.count
        ? try? Config.decode(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i + 2]))) : nil
    app.appearance = NSAppearance(named: .aqua)
    SummaryPanel().snapshot(to: CommandLine.arguments[i + 1], config: custom ?? .defaults)
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.run()
