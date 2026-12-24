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

    /// An overlay that looks like macOS's own, such as the one for the volume.
    static func hud(_ content: NSView, size: NSSize, cornerRadius: CGFloat) -> NSPanel {
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = cornerRadius
        background.layer?.masksToBounds = true
        content.frame = background.bounds
        content.autoresizingMask = [.width, .height]
        background.addSubview(content)
        let panel = overlay(size: size)
        panel.contentView = background
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        return panel
    }
}
