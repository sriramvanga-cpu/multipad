import AppKit

extension NSPanel {
    /// A see-through window that floats over every app and space without taking the focus.
    static func overlay(size: NSSize) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Panels hide while their app is in the background, which this one always is.
        panel.hidesOnDeactivate = false
        return panel
    }
}
