import AppKit

/// Holds the pointer still during a gesture, and catches the click macOS makes out of a tap.
///
/// Blocking that click with an event tap would need the user's permission. A small invisible window
/// under the pointer simply receives it instead of whatever is below.
final class Pointer {
    /// macOS sends the click a moment after the finger lifts.
    private static let clickDelay = 0.4

    private let shield = NSPanel.overlay(size: NSSize(width: 60, height: 60))
    private var position = CGPoint.zero
    private var hiding: DispatchWorkItem?
    private var hasCaughtClick = false

    init() {
        // Setting this, even to its default, makes a fully clear window catch clicks.
        shield.ignoresMouseEvents = false
        // It would go on catching clicks while macOS fades it out.
        shield.animationBehavior = .none
        // With the click caught, there is nothing left to wait for.
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [unowned self] event in
            if event.window === shield {
                hasCaughtClick = true
                hiding?.perform()
            }
            return event
        }
    }

    func hold() {
        hiding?.cancel()
        hasCaughtClick = false
        position = CGEvent(source: nil)?.location ?? .zero
        let mouse = NSEvent.mouseLocation
        shield.setFrameOrigin(NSPoint(x: mouse.x - shield.frame.width / 2, y: mouse.y - shield.frame.height / 2))
        shield.orderFrontRegardless()
        CGAssociateMouseAndMouseCursorPosition(0)
        keepStill()
    }

    /// Puts the pointer back. Call this on every touch update, because disconnecting the pointer
    /// from the trackpad isn't enough for an app in the background.
    func keepStill() {
        CGWarpMouseCursorPosition(position)
    }

    func release() {
        CGAssociateMouseAndMouseCursorPosition(1)
        let hiding = DispatchWorkItem { [shield] in shield.orderOut(nil) }
        self.hiding = hiding
        // Pressing the trackpad until it clicks sends the click before the finger lifts.
        DispatchQueue.main.asyncAfter(deadline: .now() + (hasCaughtClick ? 0 : Self.clickDelay), execute: hiding)
    }

    /// Waits until the shield is out of the way, because it would catch scrolling too.
    @MainActor func uncover() async throws {
        while shield.isVisible { try await Task.sleep(for: .milliseconds(10)) }
        // It takes macOS a moment to notice.
        try await Task.sleep(for: .milliseconds(50))
    }
}
