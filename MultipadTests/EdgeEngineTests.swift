import Foundation
import Testing

// The app's own files are compiled into this bundle, so running the tests doesn't launch it.
struct EdgeEngineTests {
    typealias Event = EdgeEngine.Event
    typealias Point = (x: Double, y: Double)

    /// Moves a finger in a straight line at 120 frames a second, then lifts it.
    private func trace(
        _ start: Point, to end: Point? = nil, seconds: Double = 0.2,
        keyUpAt: Double = .infinity, resting: EdgeEngine.Touch? = nil,
        in engine: EdgeEngine = EdgeEngine()
    ) -> [Event] {
        var engine = engine
        let end = end ?? start
        let frames = Int(seconds * 120)
        var events: [Event] = []
        if let resting { events += engine.process([resting], at: -0.01, armed: true) }
        for frame in 0...frames {
            let progress = Double(frame) / Double(frames), time = Double(frame) / 120
            let touch = EdgeEngine.Touch(
                id: 1, x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress
            )
            events += engine.process([touch] + (resting.map { [$0] } ?? []), at: time, armed: time < keyUpAt)
        }
        return events + engine.process(resting.map { [$0] } ?? [], at: seconds + 0.008, armed: seconds < keyUpAt)
    }

    private func slide(_ edge: Edge, _ gesture: Gesture, steps: Int) -> [Event] {
        [.began] + (0..<steps).map { .step(edge, gesture, index: $0) } + [.ended]
    }

    @Test(arguments: [
        (Edge.right, Point(118, 20), Point(118, 41), Gesture.forward),
        (.right, Point(118, 41), Point(118, 20), .backward),
        (.left, Point(4, 20), Point(4, 41), .forward),
        (.left, Point(4, 41), Point(4, 20), .backward),
        (.top, Point(40, 70), Point(61, 70), .forward),
        (.top, Point(61, 70), Point(40, 70), .backward),
        (.bottom, Point(40, 4), Point(61, 4), .forward),
        (.bottom, Point(61, 4), Point(40, 4), .backward),
    ])
    func slideStepsEveryFourMillimetres(edge: Edge, start: Point, end: Point, gesture: Gesture) {
        #expect(trace(start, to: end) == slide(edge, gesture, steps: 5))
    }

    @Test func turningBackStepsTheOtherWay() {
        var engine = EdgeEngine()
        var events: [Event] = []
        for (frame, y) in [30.0, 34, 38, 34, 30].enumerated() {
            events += engine.process([.init(id: 1, x: 118, y: y)], at: Double(frame) / 120, armed: true)
        }
        #expect(events == [
            .began, .step(.right, .forward, index: 0), .step(.right, .forward, index: 1),
            .step(.right, .backward, index: 2), .step(.right, .backward, index: 3),
        ])
    }

    /// Volume moves in small steps, but an action on the way back may not.
    @Test func eachDirectionHasItsOwnStepDistance() {
        var engine = EdgeEngine()
        engine.stepDistance = { _, gesture in gesture == .forward ? 1 : 4 }
        #expect(trace((118, 20), to: (118, 41), in: engine) == slide(.right, .forward, steps: 18), "one after 4 mm, then one per mm")
        #expect(trace((118, 41), to: (118, 20), in: engine) == slide(.right, .backward, steps: 5))
    }

    @Test func quickTouchTapsEvenIfItSlipsALittle() {
        #expect(trace((61, 4), seconds: 0.1) == [.began, .tap(.bottom, at: 0.5), .ended])
        #expect(trace((61, 4), to: (63, 5), seconds: 0.1) == [.began, .tap(.bottom, at: 0.5), .ended])
    }

    @Test func tapsTellHowFarFromTheLeftOrTheTop() {
        #expect(trace((30.5, 70), seconds: 0.1) == [.began, .tap(.top, at: 0.25), .ended])
        #expect(trace((4, 18.5), seconds: 0.1) == [.began, .tap(.left, at: 0.75), .ended])
    }

    @Test func tapSurvivesTheKeyLiftingFirst() {
        #expect(trace((61, 4), seconds: 0.1, keyUpAt: 0.05) == [.began, .tap(.bottom, at: 0.5), .ended])
    }

    @Test func longPressDoesNothing() {
        #expect(trace((60, 4), seconds: 0.8) == [.began, .ended])
    }

    @Test func nothingHappensWithoutTheKeyOrOffTheEdges() {
        #expect(trace((118, 20), to: (118, 50), keyUpAt: 0) == [])
        #expect(trace((60, 37), seconds: 0.1) == [])
        #expect(trace((60, 37), to: (118, 37)) == [], "moving onto an edge is ordinary pointing")
    }

    @Test func releasingTheKeyEndsTheSlide() {
        let events = trace((118, 10), to: (118, 60), seconds: 0.5, keyUpAt: 0.25)
        #expect(events.last == .ended)
        #expect(events.filter { $0 == .ended }.count == 1)
        #expect((5...6).contains(events.count - 2))
    }

    @Test func movingInwardGivesThePointerBack() {
        #expect(trace((118, 37), to: (90, 37)) == [.began, .ended])
    }

    @Test func cornersFollowTheDirectionAndTapsTheNearestEdge() {
        #expect(trace((116, 70), to: (116, 49)) == slide(.right, .backward, steps: 5))
        #expect(trace((116, 70), to: (95, 70)) == slide(.top, .backward, steps: 5))
        #expect(trace((116, 70), seconds: 0.1) == [.began, .tap(.top, at: 116 / 122), .ended])
        #expect(trace((119, 66), seconds: 0.1) == [.began, .tap(.right, at: 1 - 66 / 74), .ended])
    }

    @Test func restingFingerDoesNotGetInTheWay() {
        let thumb = EdgeEngine.Touch(id: 9, x: 60, y: 30)
        #expect(trace((118, 20), to: (118, 41), resting: thumb) == slide(.right, .forward, steps: 5))
    }

    /// Many people keep a thumb there while another finger moves.
    @Test(arguments: [true, false])
    func thumbOnTheBottomEdgeDoesNotGetInTheWay(landedBeforeTheKey: Bool) {
        var engine = EdgeEngine()
        let thumb = EdgeEngine.Touch(id: 9, x: 60, y: 5)
        if landedBeforeTheKey { _ = engine.process([thumb], at: -1, armed: false) }
        #expect(trace((118, 20), to: (118, 41), resting: thumb, in: engine) == slide(.right, .forward, steps: 5))
        #expect(trace((118, 37), seconds: 0.1, resting: thumb, in: engine) == [.began, .tap(.right, at: 0.5), .ended])
    }

    @Test func emptyEdgesStayOrdinary() {
        var engine = EdgeEngine()
        engine.edges = [.right]
        #expect(trace((60, 70), seconds: 0.1, in: engine) == [])
        #expect(trace((116, 70), seconds: 0.1, in: engine) == [.began, .tap(.right, at: 1 - 70 / 74), .ended])
    }

    @Test func fingerAlreadyRestingMaySlideButNotTap() {
        func rest(thenSlide: Bool) -> [Event] {
            var engine = EdgeEngine()
            _ = engine.process([.init(id: 1, x: 118, y: 20)], at: 0, armed: false)
            var events = engine.process([.init(id: 1, x: 118, y: 20)], at: 0.1, armed: true)
            if thenSlide { events += engine.process([.init(id: 1, x: 118, y: 25)], at: 0.2, armed: true) }
            return events + engine.process([], at: 0.3, armed: true)
        }
        #expect(rest(thenSlide: false) == [], "the pointer stays free until it slides")
        #expect(rest(thenSlide: true) == [.began, .step(.right, .forward, index: 0), .ended])
    }

    @Test func brokenSettingsCannotHang() {
        var engine = EdgeEngine()
        engine.stepDistance = { _, _ in 0 }
        #expect(trace((118, 20), to: (118, 41), in: engine) == slide(.right, .forward, steps: 35))
    }
}
