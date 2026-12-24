import Foundation

enum Edge: String, Codable, CodingKeyRepresentable, CaseIterable {
    case left, right, top, bottom

    var isSide: Bool { self == .left || self == .right }
}

enum Gesture: String, Codable, CodingKeyRepresentable, CaseIterable {
    /// Up on the sides, right along the top and bottom.
    case forward
    /// Down on the sides, left along the top and bottom.
    case backward
    case tap
    /// From the left or the top.
    case button1, button2, button3, button4
}

/// Turns finger positions into edge gestures.
///
/// Positions are millimetres from the trackpad's bottom left corner, so a slide feels the same on
/// every edge and on a trackpad of any size.
struct EdgeEngine {
    struct Touch {
        var id: Int32
        var x, y: Double
    }

    enum Event: Equatable {
        /// A finger may be starting a gesture. Hold the pointer still until `ended`.
        case began
        /// `index` counts the steps of a slide from 0, whichever way they go.
        case step(Edge, Gesture, index: Int)
        /// `at` runs from 0 at the left or top end of the edge to 1 at the other.
        case tap(Edge, at: Double)
        case ended
    }

    /// Travel that turns a touch into a slide.
    static let slideStart = 4.0
    /// Long enough to include pressing the trackpad until it clicks.
    static let longestTap = 0.5

    var size = CGSize(width: 122, height: 74)
    var edgeWidth = 15.0
    /// Travel from one step to the next.
    var stepDistance: (Edge, Gesture) -> Double = { _, _ in 4 }
    /// Edges with something assigned. Touches on the others stay ordinary.
    var edges = Set(Edge.allCases)

    private struct Finger {
        let start: Touch
        let startTime: Double
        /// The edges it landed on, nearest first. Two in a corner.
        let candidates: [Edge]
        let canTap: Bool
    }

    private struct Slide {
        let finger: Int32
        let edge: Edge
        /// Where along the edge the last step happened.
        var anchor: Double
        var steps = 1
    }

    /// Fingers on an edge that may still tap or slide. There can be several, because people rest a
    /// thumb on the bottom edge while another finger moves.
    private var waiting: [Finger] = []
    private var slide: Slide?
    private var known: Set<Int32> = []
    private var wasArmed = false

    /// True between `began` and `ended`.
    private(set) var isActive = false

    /// Handles one frame. `armed` means the key is held.
    mutating func process(_ touches: [Touch], at time: Double, armed: Bool) -> [Event] {
        var events: [Event]
        if let slide {
            events = follow(slide, touches, armed: armed)
        } else {
            if armed { notice(touches, at: time) }
            events = checkWaiting(touches, at: time, armed: armed)
        }
        known = Set(touches.map(\.id))
        wasArmed = armed

        // A finger that only rests on an edge leaves the pointer free.
        let isNowActive = slide != nil || waiting.contains { mayTap($0, at: time) }
        if isNowActive && !isActive { events.insert(.began, at: 0) }
        if isActive && !isNowActive { events.append(.ended) }
        isActive = isNowActive
        return events
    }

    /// Drops everything in progress, for example when the trackpad goes quiet.
    mutating func cancel() -> [Event] {
        waiting = []
        slide = nil
        defer { isActive = false }
        return isActive ? [.ended] : []
    }

    private func mayTap(_ finger: Finger, at time: Double) -> Bool {
        finger.canTap && time - finger.startTime <= Self.longestTap
    }

    /// Remembers fingers that landed on an edge, or were resting on one when the key went down.
    private mutating func notice(_ touches: [Touch], at time: Double) {
        for touch in touches where !waiting.contains(where: { $0.start.id == touch.id }) {
            let landed = !known.contains(touch.id), candidates = edges(near: touch)
            guard landed || !wasArmed, !candidates.isEmpty else { continue }
            // One that was already resting may slide but not tap, because it could lift for any reason.
            waiting.append(Finger(start: touch, startTime: time, candidates: candidates, canTap: landed))
        }
    }

    /// Looks for the first finger to tap or slide. The others are then out of the running.
    private mutating func checkWaiting(_ touches: [Touch], at time: Double, armed: Bool) -> [Event] {
        let fingers = waiting
        waiting = []
        for finger in fingers {
            guard let touch = touches.first(where: { $0.id == finger.start.id }) else {
                guard mayTap(finger, at: time) else { continue }
                waiting = []
                let edge = finger.candidates[0], start = finger.start
                return [.tap(edge, at: edge.isSide ? 1 - start.y / size.height : start.x / size.width)]
            }
            let dx = touch.x - finger.start.x, dy = touch.y - finger.start.y
            guard hypot(dx, dy) >= Self.slideStart else {
                // The key and the finger often lift together, so a tap survives losing the key.
                if armed || mayTap(finger, at: time) { waiting.append(finger) }
                continue
            }
            let isVertical = abs(dy) > abs(dx)
            guard armed, let edge = finger.candidates.first(where: { $0.isSide == isVertical }) else { continue }
            let isForward = isVertical ? dy > 0 : dx > 0
            let anchor = position(of: finger.start, along: edge) + (isForward ? Self.slideStart : -Self.slideStart)
            waiting = []
            return [.step(edge, isForward ? .forward : .backward, index: 0)]
                + follow(Slide(finger: touch.id, edge: edge, anchor: anchor), touches, armed: armed)
        }
        return []
    }

    private mutating func follow(_ current: Slide, _ touches: [Touch], armed: Bool) -> [Event] {
        slide = nil
        guard armed, let touch = touches.first(where: { $0.id == current.finger }) else { return [] }
        let position = position(of: touch, along: current.edge), isForward = position > current.anchor
        let gesture = isForward ? Gesture.forward : .backward
        // Saved settings could hold anything, and a distance of zero would never finish.
        let distance = max(stepDistance(current.edge, gesture), 0.5)
        var current = current
        var events: [Event] = []
        while abs(position - current.anchor) >= distance {
            current.anchor += isForward ? distance : -distance
            events.append(.step(current.edge, gesture, index: current.steps))
            current.steps += 1
        }
        slide = current
        return events
    }

    private func position(of touch: Touch, along edge: Edge) -> Double {
        edge.isSide ? touch.y : touch.x
    }

    private func edges(near touch: Touch) -> [Edge] {
        func distance(_ edge: Edge) -> Double {
            switch edge {
            case .left: touch.x
            case .right: size.width - touch.x
            case .bottom: touch.y
            case .top: size.height - touch.y
            }
        }
        return edges.filter { distance($0) <= edgeWidth }.sorted { distance($0) < distance($1) }
    }
}
