import CoreGraphics
import Foundation

enum Action: String, Codable, CaseIterable {
    case none
    case volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown
    case playPause, next, previous
    case keys, shortcut, command

    var title: String {
        switch self {
        case .none: "Nothing"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        case .brightnessUp: "Brightness up"
        case .brightnessDown: "Brightness down"
        case .playPause: "Play or pause"
        case .next: "Next track"
        case .previous: "Previous track"
        case .keys: "Keyboard shortcut"
        case .shortcut: "Apple Shortcut"
        case .command: "Shell command"
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.dotted"
        case .volumeUp: "speaker.wave.3.fill"
        case .volumeDown: "speaker.wave.1.fill"
        case .mute: "speaker.slash.fill"
        case .brightnessUp: "sun.max.fill"
        case .brightnessDown: "sun.min.fill"
        case .playPause: "playpause.fill"
        case .next: "forward.fill"
        case .previous: "backward.fill"
        case .keys: "keyboard.fill"
        case .shortcut: "square.2.layers.3d.fill"
        case .command: "terminal.fill"
        }
    }

    /// Volume and brightness follow the finger. The rest fire once per slide unless told to repeat.
    var alwaysRepeats: Bool {
        switch self {
        case .volumeUp, .volumeDown, .brightnessUp, .brightnessDown: true
        default: false
        }
    }

    /// Volume and brightness move in small steps, and a tick for each would be a buzz.
    var stepsPerTick: Int { alwaysRepeats ? 4 : 1 }
}

struct KeyCombo: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var label: String
}

/// What one gesture does. Details stay filled in when the action changes, so switching back and
/// forth in settings loses nothing.
struct Assignment: Codable, Equatable {
    var action = Action.none
    var keys: KeyCombo?
    var shortcut = ""
    var command = ""
    var repeats = false
}

enum HoldKey: String, Codable, CaseIterable {
    case fn, control, option, command

    private var keyCodes: [CGKeyCode] {
        switch self {
        case .fn: [63]
        case .control: [59, 62]
        case .option: [58, 61]
        case .command: [55, 54]
        }
    }

    /// Reads the key itself. Arrow keys and Page Up and Down also set the "fn" modifier flag.
    var isDown: Bool {
        keyCodes.contains { CGEventSource.keyState(.combinedSessionState, key: $0) }
    }
}

// shortcut: saved settings from before a new field was added won't decode and are reset, write
// init(from:) with defaults before adding one.
struct Config: Codable, Equatable {
    var assignments: [Edge: [Gesture: Assignment]] = [
        .right: [
            .forward: Assignment(action: .volumeUp),
            .backward: Assignment(action: .volumeDown),
            .tap: Assignment(action: .mute),
        ],
        .left: [
            .forward: Assignment(action: .brightnessUp),
            .backward: Assignment(action: .brightnessDown),
        ],
        .bottom: [
            .forward: Assignment(action: .next),
            .backward: Assignment(action: .previous),
            .tap: Assignment(action: .playPause),
        ],
    ]
    var holdKeys: Set<HoldKey> = [.fn]
    var edgeWidth = 15.0
    var stepDistance = 4.0

    subscript(edge: Edge, gesture: Gesture) -> Assignment {
        get { assignments[edge]?[gesture] ?? Assignment() }
        set { assignments[edge, default: [:]][gesture] = newValue }
    }

    var edgesInUse: Set<Edge> {
        Set(Edge.allCases.filter { edge in
            Gesture.allCases.contains { self[edge, $0].action != .none }
        })
    }
}

final class Settings: ObservableObject {
    private static let key = "config"

    @Published var config: Config {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(config), forKey: Self.key) }
    }

    init() {
        let saved = UserDefaults.standard.data(forKey: Self.key)
        config = saved.flatMap { try? JSONDecoder().decode(Config.self, from: $0) } ?? Config()
    }
}
