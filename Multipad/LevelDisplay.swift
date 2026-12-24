import SwiftUI

/// The small level under the menu bar that shows a change in volume or brightness.
///
/// macOS only shows its own when the real keys are pressed, and pressing those needs permission.
final class LevelDisplay {
    private let content = NSHostingView(rootView: LevelView(symbol: "", level: nil, message: ""))
    private let panel = NSPanel.overlay(size: LevelView.size)
    private var hiding: DispatchWorkItem?

    init() {
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: LevelView.size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = LevelView.size.height / 2
        background.layer?.masksToBounds = true
        content.frame = background.bounds
        background.addSubview(content)
        panel.contentView = background
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        // Fades in and out.
        panel.animationBehavior = .utilityWindow
    }

    func show(_ symbol: String, level: Float) {
        show(LevelView(symbol: symbol, level: level, message: ""), seconds: 1.2)
    }

    func show(_ symbol: String, message: String) {
        show(LevelView(symbol: symbol, level: nil, message: message), seconds: 3)
    }

    private func show(_ view: LevelView, seconds: Double) {
        guard let area = NSScreen.underPointer?.visibleFrame else { return }
        content.rootView = view
        panel.setFrameOrigin(NSPoint(x: area.maxX - panel.frame.width - 12, y: area.maxY - panel.frame.height - 12))
        panel.orderFrontRegardless()
        hiding?.cancel()
        let hiding = DispatchWorkItem { [panel] in panel.orderOut(nil) }
        self.hiding = hiding
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: hiding)
    }
}

struct LevelView: View {
    static let size = CGSize(width: 270, height: 52)

    let symbol: String
    let level: Float?
    let message: String

    var body: some View {
        HStack(spacing: 12) {
            // The speaker only changes its look at every third of the way. Passing it other values
            // costs more than everything else here, because it's drawn again for each.
            Image(systemName: symbol, variableValue: level.map { (Double($0) * 3).rounded(.up) / 3 })
                .font(.system(size: 17, weight: .medium))
                .frame(width: 26)
            if let level {
                // A ProgressView turns pale in a window that isn't in use, which this one never is.
                GeometryReader { area in
                    Capsule().fill(.quaternary)
                    Capsule().frame(width: area.size.width * Double(level))
                }
                .frame(height: 6)
            } else {
                Text(message)
                    .font(.callout)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 18)
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

extension NSScreen {
    static var underPointer: NSScreen? {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main
    }
}
