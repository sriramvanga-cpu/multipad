import Foundation
import Testing

struct SettingsTests {
    @Test func startsWithMediaOnTheBottom() {
        let config = Config()
        #expect(config[.right, .forward].action == .volumeUp)
        #expect(config[.right, .tap].action == .mute)
        #expect(config[.left, .backward].action == .brightnessDown)
        #expect(config[.bottom, .tap].action == .playPause)
        #expect(config.edgesInUse == [.left, .right, .bottom], "the top edge starts empty")
    }

    @Test func survivesSaving() throws {
        var config = Config()
        config[.top, .tap] = Assignment(action: .keys, keys: KeyCombo(keyCode: 17, modifiers: 1 << 20, label: "⌘T"))
        config[.top, .forward] = Assignment(action: .command, command: "say \"hi\"", repeats: true)
        config.holdKeys = [.control, .option]
        config.stepDistance = 6.5
        let saved = try JSONEncoder().encode(config)
        #expect(try JSONDecoder().decode(Config.self, from: saved) == config)
    }
}
