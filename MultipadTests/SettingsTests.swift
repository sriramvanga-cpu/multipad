import Foundation
import Testing

struct SettingsTests {
    @Test func startsWithSomethingOnEveryEdge() {
        let config = Config()
        #expect(config[.right, .forward].action == .volumeUp)
        #expect(config[.right, .tap].action == .mute)
        #expect(config[.left, .backward].action == .brightnessDown)
        #expect(config[.bottom, .tap].action == .playPause)
        #expect(config.mode(of: .top) == .apps)
        #expect(config.edgesInUse == Set(Edge.allCases))
        #expect(!config.pressesKeys && !config.jumpsOnPages, "nothing needs permission until you choose it")
    }

    @Test func survivesSaving() throws {
        var config = Config()
        config[.top, .tap] = Assignment(action: .keys, keys: KeyCombo(keyCode: 17, modifiers: 1 << 20, label: "⌘T"))
        config[.top, .forward] = Assignment(action: .command, command: "say \"hi\"", repeats: true)
        config[.right, .button4] = Assignment(action: .mute)
        config.modes = [.right: .fourButtons, .bottom: .page]
        config.holdKeys = [.control, .option]
        config.stepDistance = 6.5
        let saved = try JSONEncoder().encode(config)
        #expect(try JSONDecoder().decode(Config.self, from: saved) == config)
    }

    /// Saved by version 1.0, which only had slides and taps.
    @Test func keepsSettingsFromBeforeThereWereModes() throws {
        let saved = Data(#"""
            {"assignments": {"top": {"tap": {"action": "keys", "keys": {"keyCode": 17, "modifiers": 1048576, "label": "⌘T"},
            "shortcut": "", "command": "", "repeats": false}}}, "holdKeys": ["control"], "edgeWidth": 12, "stepDistance": 6}
            """#.utf8)
        let config = try JSONDecoder().decode(Config.self, from: saved)
        #expect(config[.top, .tap].keys?.label == "⌘T")
        #expect(config[.right, .forward].action == .none, "edges they had emptied stay empty")
        #expect(config.holdKeys == [.control] && config.edgeWidth == 12 && config.stepDistance == 6)
        #expect(Edge.allCases.allSatisfy { config.mode(of: $0) == .slide })
    }

    @Test func tapsPickTheButtonUnderTheFinger() {
        #expect([0, 0.33, 0.34, 0.66, 0.67, 1].map(EdgeMode.threeButtons.gesture) == [.button1, .button1, .button2, .button2, .button3, .button3])
        #expect([0.49, 0.5].map(EdgeMode.twoButtons.gesture) == [.button1, .button2])
        #expect([0, 1].map(EdgeMode.fourButtons.gesture) == [.button1, .button4])
        #expect(EdgeMode.slide.gesture(forTapAt: 0.9) == .tap)
    }

    /// What another mode left behind must not hold the pointer or ask for permission.
    @Test func onlyTheCurrentModeCounts() {
        var config = Config()
        config[.top, .tap] = Assignment(action: .keys)
        #expect(config.pressesKeys)
        config.modes[.top] = .twoButtons
        #expect(!config.pressesKeys && !config.edgesInUse.contains(.top))
        config[.top, .button3] = Assignment(action: .mute)
        #expect(!config.edgesInUse.contains(.top), "there is no third button")
        config.modes[.top] = .desktops
        #expect(config.pressesKeys && config.edgesInUse.contains(.top))
        config.modes[.top] = .page
        #expect(!config.pressesKeys && config.jumpsOnPages && config.edgesInUse.contains(.top))
    }

    @Test func appsAndDesktopsAreFurtherApart() {
        var config = Config()
        #expect(config.stepDistance(on: .right, .forward) == 1, "volume moves in quarter ticks")
        #expect(config.stepDistance(on: .bottom, .forward) == 4)
        #expect(config.stepDistance(on: .top, .forward) == 8)
        config.modes[.right] = .desktops
        #expect(config.stepDistance(on: .right, .forward) == 20)
    }
}
