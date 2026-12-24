import AppKit
import AudioToolbox

/// Carries out whatever an edge is set to do.
final class Actions {
    private typealias SendMediaCommand = @convention(c) (Int32, CFDictionary?) -> Bool
    private let sendMediaCommand: SendMediaCommand? = privateFunction("MRMediaRemoteSendCommand", in: "PrivateFrameworks/MediaRemote")

    let levelDisplay = LevelDisplay()
    private let externalDisplay = ExternalDisplay()
    private var volume = SmallSteps()
    private var waitingVolumeSteps = 0

    /// Pass `isFirst` for a tap or the first step of a slide.
    func run(_ assignment: Assignment, isFirst: Bool) {
        // Anyone can touch a locked Mac, so only volume, brightness and media work there.
        if [.keys, .shortcut, .command].contains(assignment.action), isScreenLocked { return }
        switch assignment.action {
        case .none: break
        case .volumeUp: changeVolume(by: 1)
        case .volumeDown: changeVolume(by: -1)
        case .mute: toggleMute()
        case .brightnessUp: changeBrightness(up: true, isFirst: isFirst)
        case .brightnessDown: changeBrightness(up: false, isFirst: isFirst)
        case .playPause: _ = sendMediaCommand?(2, nil)
        case .next: _ = sendMediaCommand?(4, nil)
        case .previous: _ = sendMediaCommand?(5, nil)
        case .keys: press(assignment.keys)
        case .shortcut: launch("/usr/bin/shortcuts", ["run", assignment.shortcut])
        case .command: launch("/bin/zsh", ["-lc", assignment.command])
        }
    }

    var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    // MARK: Volume

    /// Setting the volume takes a few milliseconds, so the steps of all touches that have already
    /// arrived become one change. Otherwise a fast slide would leave it behind.
    private func changeVolume(by step: Int) {
        waitingVolumeSteps += step
        DispatchQueue.main.async { [self] in
            let steps = waitingVolumeSteps
            guard steps != 0 else { return }
            waitingVolumeSteps = 0
            guard let level = volume.move(by: steps, read: { SoundOutput.volume }, write: SoundOutput.setVolume) else {
                return levelDisplay.show("speaker.slash.fill", message: "This sound output has its own volume control.")
            }
            if steps > 0 { SoundOutput.setMuted(false) }
            showVolume(level, isMuted: steps < 0 && SoundOutput.isMuted)
        }
    }

    private func toggleMute() {
        let isMuted = !SoundOutput.isMuted
        guard SoundOutput.setMuted(isMuted) else {
            return levelDisplay.show("speaker.slash.fill", message: "This sound output can't be muted.")
        }
        showVolume(SoundOutput.volume ?? 1, isMuted: isMuted)
    }

    private func showVolume(_ level: Float, isMuted: Bool) {
        levelDisplay.show(isMuted ? "speaker.slash.fill" : "speaker.wave.3.fill", level: isMuted ? 0 : level)
    }

    // MARK: Brightness

    /// Changes the screen the pointer is on.
    private func changeBrightness(up: Bool, isFirst: Bool) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let id = NSScreen.underPointer?.deviceDescription[key] as? CGDirectDisplayID else { return }
        if AppleDisplay.canChange(id) {
            showBrightness(AppleDisplay.step(id, up: up))
        } else {
            externalDisplay.step(id, up: up, isFirst: isFirst, done: showBrightness)
        }
    }

    private func showBrightness(_ level: Float?) {
        if let level {
            levelDisplay.show("sun.max.fill", level: level)
        } else {
            levelDisplay.show("sun.max.fill", message: "This screen can't be dimmed from your Mac.")
        }
    }

    // MARK: Your own

    private func press(_ keys: KeyCombo?) {
        guard let keys else {
            return levelDisplay.show("keyboard.fill", message: "Record a keyboard shortcut in Multipad's settings.")
        }
        guard CGPreflightPostEventAccess() else {
            return levelDisplay.show("keyboard.fill", message: "Multipad needs permission to press keys. See its settings.")
        }
        CGEvent.send([true, false].map { CGEvent(keyboardEventSource: nil, virtualKey: keys.keyCode, keyDown: $0) },
                     holding: CGEventFlags(rawValue: UInt64(keys.modifiers)))
    }

    /// Beeps if the program can't start or reports a failure.
    private func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.terminationHandler = { finished in
            if finished.terminationStatus != 0 { DispatchQueue.main.async { NSSound.beep() } }
        }
        do { try process.run() } catch { NSSound.beep() }
    }
}

extension CGEvent {
    /// Sends made-up events as if exactly these modifier keys were held, whatever you're holding.
    static func send(_ events: [CGEvent?], holding modifiers: CGEventFlags) {
        for event in events {
            event?.flags = modifiers
            event?.post(tap: .cgSessionEventTap)
        }
        // From here on, macOS believes that those keys are held. After Control-arrow, your next click
        // would be a right click. The state below the session still has the real keys.
        let real = CGEvent(source: nil)
        real?.type = .flagsChanged
        real?.flags = CGEventSource.flagsState(.hidSystemState)
        real?.post(tap: .cgSessionEventTap)
    }
}

extension Float {
    /// Moves along 64 small steps. One press of a volume or brightness key is four of them.
    func moved(by steps: Int) -> Float {
        min(max(((self * 64).rounded() + Float(steps)) / 64, 0), 1)
    }
}

/// Keeps small steps from getting lost. Many sound outputs round the volume, so starting over from
/// what they report could undo one step after another.
struct SmallSteps {
    private var asked: Float = 0
    private var got: Float?

    /// Returns the new level, or nil if it can't be changed.
    mutating func move(by steps: Int, read: () -> Float?, write: (Float) -> Bool) -> Float? {
        guard let current = read() else { return nil }
        // If it's no longer what the last step left behind, something else changed it.
        let level = (current == got ? asked : current).moved(by: steps)
        guard write(level) else { return nil }
        (asked, got) = (level, read())
        return level
    }
}

/// The volume of whichever sound output is in use, from 0 to 1.
enum SoundOutput {
    static var volume: Float? { read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, of: device, into: Float(0)) }
    static var isMuted: Bool { read(kAudioDevicePropertyMute, of: device, into: UInt32(0)) == 1 }

    /// Returns false if the output can't do it. Many monitors can't.
    static func setVolume(_ volume: Float) -> Bool {
        write(volume, to: kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
    }

    @discardableResult
    static func setMuted(_ isMuted: Bool) -> Bool {
        write(UInt32(isMuted ? 1 : 0), to: kAudioDevicePropertyMute)
    }

    private static var device: AudioObjectID {
        read(kAudioHardwarePropertyDefaultOutputDevice, of: AudioObjectID(kAudioObjectSystemObject),
             scope: kAudioObjectPropertyScopeGlobal, into: AudioObjectID(kAudioObjectUnknown)) ?? kAudioObjectUnknown
    }

    private static func read<T: BitwiseCopyable>(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput, into empty: T
    ) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value = empty, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<T: BitwiseCopyable>(_ value: T, to selector: AudioObjectPropertySelector) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain
        )
        var value = value
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }
}

/// Built-in screens and Apple's own monitors, through the private DisplayServices framework.
enum AppleDisplay {
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias GetLevel = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetLevel = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let framework = "PrivateFrameworks/DisplayServices"
    private static let canChangeLevel: CanChange? = privateFunction("DisplayServicesCanChangeBrightness", in: framework)
    private static let getLevel: GetLevel? = privateFunction("DisplayServicesGetBrightness", in: framework)
    private static let setLevel: SetLevel? = privateFunction("DisplayServicesSetBrightness", in: framework)

    static func canChange(_ id: CGDirectDisplayID) -> Bool { canChangeLevel?(id) ?? false }

    /// Returns the new level, or nil if it didn't work.
    static func step(_ id: CGDirectDisplayID, up: Bool) -> Float? {
        var level: Float = 0
        guard getLevel?(id, &level) == 0 else { return nil }
        level = level.moved(by: up ? 1 : -1)
        return setLevel?(id, level) == 0 ? level : nil
    }
}
