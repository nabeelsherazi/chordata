import AVFoundation

/// A plain General MIDI piano from the sound bank built into macOS, so the MiniLab (which has no
/// speaker) makes sound while you play.
final class PianoSound {
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private let bank = URL(fileURLWithPath:
        "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")

    init() {
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        start()
        // Restart when the output device changes (headphones in/out).
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in self?.start() }
    }

    private func start() {
        do {
            if !engine.isRunning { try engine.start() }
            try sampler.loadSoundBankInstrument(
                at: bank, program: 0,
                bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB),
                bankLSB: UInt8(kAUSampler_DefaultBankLSB))
        } catch {
            NSLog("Chordata: audio unavailable: \(error)")
        }
    }

    func noteOn(_ note: Int, velocity: Int = 90) {
        sampler.startNote(UInt8(note), withVelocity: UInt8(max(1, min(127, velocity))), onChannel: 0)
    }

    func noteOff(_ note: Int) { sampler.stopNote(UInt8(note), onChannel: 0) }

    func allOff() { for n in 0..<128 { sampler.stopNote(UInt8(n), onChannel: 0) } }

    /// Play notes together for `duration` seconds (used when you click a chord in the menu).
    func play(_ notes: [Int], after delay: TimeInterval = 0, duration: TimeInterval = 0.9) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            for (i, n) in notes.enumerated() { self.noteOn(n, velocity: 80 - i * 4) }
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                for n in notes { self.noteOff(n) }
            }
        }
    }
}
