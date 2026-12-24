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

/// How an edge works.
enum EdgeMode: String, Codable, CaseIterable {
    case slide
    case twoButtons, threeButtons, fourButtons
    case apps, desktops, page

    var title: String {
        switch self {
        case .slide: "Slide"
        case .twoButtons: "2 buttons"
        case .threeButtons: "3 buttons"
        case .fourButtons: "4 buttons"
        case .apps: "App switcher"
        case .desktops: "Desktops"
        case .page: "Page jump"
        }
    }

    /// The gestures to choose an action for.
    var gestures: [Gesture] {
        switch self {
        case .slide: [.forward, .backward, .tap]
        case .twoButtons: [.button1, .button2]
        case .threeButtons: [.button1, .button2, .button3]
        case .fourButtons: [.button1, .button2, .button3, .button4]
        case .apps, .desktops: [.tap]
        case .page: []
        }
    }

    var hasButtons: Bool { gestures.contains(.button1) }

    /// Which gesture a tap is, from 0 at the left or top end of the edge to 1 at the other.
    func gesture(forTapAt position: Double) -> Gesture {
        hasButtons ? gestures[min(Int(position * Double(gestures.count)), gestures.count - 1)] : .tap
    }
}

struct KeyCombo: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var label: String

    /// How macOS moves between desktops. Arrow keys always carry the Fn flag.
    static let nextDesktop = KeyCombo(keyCode: 124, modifiers: controlArrow, label: "⌃→")
    static let previousDesktop = KeyCombo(keyCode: 123, modifiers: controlArrow, label: "⌃←")
    private static let controlArrow = UInt(CGEventFlags([.maskControl, .maskSecondaryFn, .maskNumericPad]).rawValue)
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
    ///
    /// The session's own state is wrong for a moment whenever Multipad presses other keys.
    var isDown: Bool {
        keyCodes.contains { CGEventSource.keyState(.hidSystemState, key: $0) }
    }
}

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
    /// Edges that aren't listed are for sliding. Each mode has its own gestures, so switching to
    /// another one and back loses nothing.
    var modes: [Edge: EdgeMode] = [.top: .apps]
    var holdKeys: Set<HoldKey> = [.fn]
    var edgeWidth = 15.0
    var stepDistance = 4.0

    subscript(edge: Edge, gesture: Gesture) -> Assignment {
        get { assignments[edge]?[gesture] ?? Assignment() }
        set { assignments[edge, default: [:]][gesture] = newValue }
    }

    func mode(of edge: Edge) -> EdgeMode { modes[edge] ?? .slide }

    var edgesInUse: Set<Edge> {
        Set(Edge.allCases.filter { edge in
            [.apps, .desktops, .page].contains(mode(of: edge)) || uses(edge) { $0 != .none }
        })
    }

    /// Switching desktops presses keys too.
    var pressesKeys: Bool {
        Edge.allCases.contains { edge in mode(of: edge) == .desktops || uses(edge) { $0 == .keys } }
    }

    var jumpsOnPages: Bool { Edge.allCases.contains { mode(of: $0) == .page } }

    private func uses(_ edge: Edge, where matches: (Action) -> Bool) -> Bool {
        mode(of: edge).gestures.contains { matches(self[edge, $0].action) }
    }

    /// How far a finger slides from one step to the next. Overshooting an app or a desktop is more
    /// annoying than a bit of volume, so those are further apart.
    func stepDistance(on edge: Edge, _ gesture: Gesture) -> Double {
        switch mode(of: edge) {
        case .apps: stepDistance * 2
        case .desktops: stepDistance * 5
        default: stepDistance / Double(self[edge, gesture].action.stepsPerTick)
        }
    }
}

extension Config {
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        assignments = try saved.decode([Edge: [Gesture: Assignment]].self, forKey: .assignments)
        // Version 1.0 had no modes. Give later additions a fallback too, or everyone's settings are reset.
        modes = try saved.decodeIfPresent([Edge: EdgeMode].self, forKey: .modes) ?? [:]
        holdKeys = try saved.decode(Set<HoldKey>.self, forKey: .holdKeys)
        edgeWidth = try saved.decode(Double.self, forKey: .edgeWidth)
        stepDistance = try saved.decode(Double.self, forKey: .stepDistance)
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
