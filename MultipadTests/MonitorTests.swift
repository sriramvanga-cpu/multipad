import Testing

struct MonitorTests {
    /// A monitor's answer that its brightness is 75 out of 100. The last byte is unused.
    private let answer: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x4B, 0x8B, 0x00]

    private func changing(_ index: Int, to byte: UInt8) -> [UInt8] {
        var changed = answer
        changed[index] = byte
        return changed
    }

    @Test func readsBrightness() throws {
        let reply = try #require(Monitor.decode(answer))
        #expect(reply.current == 75)
        #expect(reply.maximum == 100)
    }

    @Test func acceptsTheLengthSomeLGMonitorsSend() {
        #expect(Monitor.decode(changing(1, to: 0x51))?.current == 75)
    }

    @Test func rejectsAnythingElse() {
        #expect(Monitor.decode(changing(9, to: 0x4C)) == nil, "damaged on the way")
        #expect(Monitor.decode(changing(3, to: 0x01)) == nil, "monitor says it can't do this")
        #expect(Monitor.decode([UInt8](repeating: 0, count: 12)) == nil, "no answer")
        #expect(Monitor.decode([]) == nil)
    }
}
