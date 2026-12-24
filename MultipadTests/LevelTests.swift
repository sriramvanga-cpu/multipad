import Testing

struct LevelTests {
    @Test func fourSmallStepsMakeOnePressOfTheVolumeKey() {
        #expect(Float(0.5).moved(by: 1) == 0.515625)
        #expect(Float(0.5).moved(by: -4) == 0.4375)
        #expect(Float(0.48).moved(by: 1) == 0.5, "joins the nearest step first")
        #expect(Float(0.99).moved(by: 4) == 1)
        #expect(Float(0.01).moved(by: -4) == 0)
    }

    /// The Mac's own speakers don't round, so only this test covers the outputs that do.
    @Test func smallStepsAddUpOnOutputsThatRoundThem() {
        var output: Float = 0.5, level = SmallSteps()
        func step(_ steps: Int) -> Float? {
            level.move(by: steps, read: { output }, write: { output = ($0 * 10).rounded() / 10; return true })
        }
        for _ in 0..<8 { _ = step(1) }
        #expect(output == 0.6)
        for _ in 0..<8 { _ = step(-1) }
        #expect(output == 0.5)

        output = 0.2
        #expect(step(1) == 0.21875, "starts over when something else changed the volume")
        #expect(level.move(by: 1, read: { nil }, write: { _ in true }) == nil)
        #expect(level.move(by: 1, read: { 0.2 }, write: { _ in false }) == nil)
    }
}
