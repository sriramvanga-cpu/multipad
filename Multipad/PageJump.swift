import AppKit

/// Moves whatever is under the pointer to a place on its page, from 0 at the top to 1 at the bottom.
///
/// Mac apps and Safari let other apps move their scroll bars. Browsers and apps built on Chrome
/// don't, so there Multipad measures the page and scrolls.
final class PageJump {
    private static let symbol = "doc.text.fill"
    /// What VoiceOver sets. It makes an app built on Chrome tell where text outside the window is.
    private static let measuringAttribute = "AXEnhancedUserInterface"

    private let pointer: Pointer
    private let display: LevelDisplay
    private var current: Task<Void, Error>?
    /// When Multipad last asked an app to tell where its text is.
    private var measuring: [AXUIElement: Date] = [:]
    private var stopping: Timer?

    init(pointer: Pointer, display: LevelDisplay) {
        self.pointer = pointer
        self.display = display
        // An app that hangs would otherwise hold up Multipad for six seconds per question.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
    }

    /// The outer sixths of an edge stand for the very top and bottom, so nobody has to aim.
    static func spot(forTapAt position: Double) -> Double { min(max(position * 1.5 - 0.25, 0), 1) }

    func jump(to spot: Double) {
        current?.cancel()
        current = Task { try await go(to: spot) }
    }

    /// Measuring costs an app a little speed, so it doesn't go on forever.
    func stopMeasuring() {
        if !NSWorkspace.shared.isVoiceOverEnabled {
            for app in measuring.keys { app.set(Self.measuringAttribute, false as CFBoolean) }
        }
        measuring = [:]
    }

    @MainActor private func go(to spot: Double) async throws {
        guard AXIsProcessTrusted() else {
            return display.show(Self.symbol, message: "Multipad needs permission to scroll. See its settings.")
        }
        guard let place = CGEvent(source: nil)?.location, let app = Self.app(at: place) else { return }
        // Browsers only describe their pages after someone has asked them something, and take a moment.
        _ = app.role
        let start = Date()
        var isWaiting = false
        while Date().timeIntervalSince(start) < 3 {
            let elements = app.elements(at: place)
            for element in elements {
                if let bar = element[kAXVerticalScrollBarAttribute], (bar as! AXUIElement).set(kAXValueAttribute, spot as CFNumber) { return }
            }
            if spot == 0 || spot == 1 {
                try await scroll(by: spot == 0 ? 1_000_000 : -1_000_000)
                // The next jump may be to the middle.
                if app.elements(at: place).contains(where: \.isWebPage) { startMeasuring(app) }
                return
            }
            if let distance = Self.distance(to: spot, among: elements, x: place.x) {
                startMeasuring(app, again: false)
                return try await scroll(by: distance)
            }
            if elements.contains(where: \.isWebPage) {
                startMeasuring(app)
                if !isWaiting { display.show(Self.symbol, message: "Getting this page ready…") }
                isWaiting = true
            } else if Date().timeIntervalSince(start) > 1 {
                break
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        display.show(Self.symbol, message: "Only the top and bottom work here.")
    }

    private func startMeasuring(_ app: AXUIElement, again: Bool = true) {
        // Chrome takes two seconds, and starts over when it's asked again in the meantime.
        if again, Date().timeIntervalSince(measuring[app] ?? .distantPast) > 3 {
            measuring[app] = Date()
            app.set(Self.measuringAttribute, true as CFBoolean)
        }
        stopping?.invalidate()
        stopping = .scheduledTimer(withTimeInterval: 600, repeats: false) { [weak self] _ in self?.stopMeasuring() }
    }

    @MainActor private func scroll(by distance: Double) async throws {
        try await pointer.uncover()
        CGEvent.send([CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
            wheel1: Int32(min(max(distance, -1_000_000), 1_000_000)), wheel2: 0, wheel3: 0
        )], holding: [])
    }

    /// The app whose window is under the pointer. Asking macOS what is there would only find the
    /// pointer's shield.
    private static func app(at place: CGPoint) -> AXUIElement? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let window = windows.first { window in
            guard window[kCGWindowLayer as String] as? Int == 0, let bounds = window[kCGWindowBounds as String] else { return false }
            return CGRect(dictionaryRepresentation: bounds as! CFDictionary)?.contains(place) ?? false
        }
        return (window?[kCGWindowOwnerPID as String] as? pid_t).map(AXUIElementCreateApplication)
    }

    /// How far the web page among these elements has to move down, or nil if the app doesn't tell.
    private static func distance(to spot: Double, among elements: [AXUIElement], x: Double) -> Double? {
        for (depth, page) in elements.enumerated() where page.isWebPage {
            let view = page.frame
            // Neighbours such as a sidebar scroll by themselves and may be longer than the page.
            var others: Set<AXUIElement> = []
            for (element, parent) in zip(elements[..<depth], elements[1...]) {
                for sibling in parent.children where sibling != element {
                    let box = sibling.frame
                    if box.height > view.height / 2, x < box.minX || x > box.maxX { others.formUnion(sibling.texts) }
                }
            }
            let texts = page.texts.filter { !others.contains($0) }
            // Finding each one takes time, and a hundred are enough. A notice may float at the very end.
            let some = stride(from: 0, to: texts.count, by: max(texts.count / 100, 1)).map { texts[$0] } + texts.suffix(5)
            if let distance = distance(to: spot, texts: some.compactMap(\.place), view: view) { return distance }
        }
        return nil
    }

    static func distance(to spot: Double, texts: [CGRect], view: CGRect) -> Double? {
        guard let top = texts.map(\.minY).min(), let bottom = texts.map(\.maxY).max() else { return nil }
        let hidden = bottom - top - view.height
        return hidden > 0 ? view.minY - spot * hidden - top : nil
    }
}

private extension AXUIElement {
    subscript(name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }

    @discardableResult
    func set(_ name: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(self, name as CFString, value) == .success
    }

    func ask(_ name: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(self, name as CFString, parameter, &value) == .success ? value : nil
    }

    var role: String? { self[kAXRoleAttribute] as? String }
    var isWebPage: Bool { role == "AXWebArea" }
    var children: [AXUIElement] { self[kAXChildrenAttribute] as? [AXUIElement] ?? [] }
    var frame: CGRect { Self.rect(self["AXFrame"]) }

    /// The element at a place in this app and everything around it, from the inside out.
    func elements(at place: CGPoint) -> [AXUIElement] {
        var element: AXUIElement?
        AXUIElementCopyElementAtPosition(self, Float(place.x), Float(place.y), &element)
        guard let element else { return [] }
        return sequence(first: element) { inner in inner[kAXParentAttribute].map { $0 as! AXUIElement } }.prefix(500).map { $0 }
    }

    /// Every piece of text in a web page, in reading order.
    var texts: [AXUIElement] {
        let search: [String: Any] = ["AXSearchKey": "AXStaticTextSearchKey", "AXDirection": "AXDirectionNext", "AXResultsLimit": 100_000]
        return ask("AXUIElementsForSearchPredicate", search as CFDictionary) as? [AXUIElement] ?? []
    }

    /// Where a text in a web page starts, even if it's scrolled out of view.
    var place: CGRect? {
        var start = CFRange(location: 0, length: 1)
        let box = Self.rect(ask("AXBoundsForRange", AXValueCreate(.cfRange, &start)!))
        return box.height > 0 ? box : nil
    }

    private static func rect(_ value: CFTypeRef?) -> CGRect {
        var rect = CGRect.zero
        if let value { AXValueGetValue(value as! AXValue, .cgRect, &rect) }
        return rect
    }
}
