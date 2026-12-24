import CoreGraphics
import Testing

struct PageJumpTests {
    @Test func theOuterSixthsAreTheVeryTopAndBottom() {
        #expect([0, 0.16, 0.5, 0.84, 1].map(PageJump.spot) == [0, 0, 0.5, 1, 1])
        #expect(PageJump.spot(forTapAt: 0.25) == 0.125)
    }

    /// A page of 3000 points in a window of 1000, which starts 100 below the top of the screen.
    @Test func measuresHowFarToScroll() {
        let view = CGRect(x: 0, y: 100, width: 800, height: 1000)
        func distance(to spot: Double, scrolled: Double) -> Double? {
            let texts = [0.0, 1200, 2980].map { CGRect(x: 10, y: 100 + $0 - scrolled, width: 8, height: 20) }
            return PageJump.distance(to: spot, texts: texts, view: view)
        }
        #expect(distance(to: 0.5, scrolled: 0) == -1000, "half of the 2000 that don't fit")
        #expect(distance(to: 0.5, scrolled: 1000) == 0)
        #expect(distance(to: 0.25, scrolled: 2000) == 1500)
        #expect(PageJump.distance(to: 0.5, texts: [], view: view) == nil)
        #expect(PageJump.distance(to: 0.5, texts: [CGRect(x: 0, y: 200, width: 8, height: 20)], view: view) == nil, "it all fits")
    }
}
