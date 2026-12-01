import CoreMIDI
import Foundation

/// Listens to every CoreMIDI source whose name contains `filter`, reconnecting on hot-plug.
/// Delivers MIDI 1.0 channel messages on the main queue.
final class MIDIInput {
    var filter = ""
    var onMessage: ((_ status: UInt8, _ d1: UInt8, _ d2: UInt8) -> Void)?
    var onSourcesChanged: (() -> Void)?
    private(set) var connectedNames: [String] = []

    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    private var connected: [MIDIEndpointRef] = []

    func start() {
        MIDIClientCreateWithBlock("Chordata" as CFString, &client) { [weak self] notice in
            if notice.pointee.messageID == .msgSetupChanged {
                DispatchQueue.main.async { self?.reconnect() }
            }
        }
        MIDIInputPortCreateWithProtocol(client, "Chordata In" as CFString, ._1_0, &port) { [weak self] list, _ in
            var messages: [(UInt8, UInt8, UInt8)] = []
            for packet in list.unsafeSequence() {
                let count = Int(packet.pointee.wordCount)
                withUnsafeBytes(of: packet.pointee.words) { raw in
                    let words = raw.bindMemory(to: UInt32.self)
                    var i = 0
                    while i < count {
                        let w = words[i]
                        let type = w >> 28
                        if type == 0x2 {  // MIDI 1.0 channel voice
                            messages.append((UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0x7F), UInt8(w & 0x7F)))
                        }
                        switch type {  // Universal MIDI Packet sizes, in words
                        case 0x0, 0x1, 0x2, 0x6, 0x7: i += 1
                        case 0x3, 0x4, 0x8, 0x9, 0xA: i += 2
                        case 0xB, 0xC: i += 3
                        default: i += 4
                        }
                    }
                }
            }
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async {
                for m in messages { self?.onMessage?(m.0, m.1, m.2) }
            }
        }
        reconnect()
    }

    func reconnect() {
        for src in connected { MIDIPortDisconnectSource(port, src) }
        connected = []
        connectedNames = []
        let needle = filter.lowercased()
        for i in 0..<MIDIGetNumberOfSources() {
            let src = MIDIGetSource(i)
            let name = Self.displayName(src)
            guard needle.isEmpty || name.lowercased().contains(needle) else { continue }
            if MIDIPortConnectSource(port, src, nil) == noErr {
                connected.append(src)
                connectedNames.append(name)
            }
        }
        onSourcesChanged?()
    }

    static func displayName(_ obj: MIDIObjectRef) -> String {
        var s: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(obj, kMIDIPropertyDisplayName, &s)
        return (s?.takeRetainedValue() as String?) ?? "Unknown"
    }
}
