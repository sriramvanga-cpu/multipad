import SwiftUI

/// The row of open apps that a slide goes through, like the one Command-Tab shows.
///
/// macOS only opens its own for those keys, and pressing them needs permission.
final class AppSwitcher {
    private typealias CopyOrder = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopyDetail = @convention(c) (Int32, CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?

    private static let framework = "Frameworks/CoreServices.framework/Frameworks/LaunchServices"
    private static let copyOrder: CopyOrder? = privateFunction("_LSCopyApplicationArrayInFrontToBackOrder", in: framework)
    private static let copyDetail: CopyDetail? = privateFunction("_LSCopyApplicationInformationItem", in: framework)

    private let content = NSHostingView(rootView: AppRow())
    private let panel: NSPanel
    /// Empty while the row is closed.
    private var apps: [NSRunningApplication] = []

    init() {
        panel = .hud(content, size: AppRow().size, cornerRadius: 28)
        // It would otherwise fade in, and a quick slide is over before that.
        panel.animationBehavior = .none
    }

    /// Selects the next app or the one before. The first step opens the row, which starts at the
    /// app in front.
    func step(forward: Bool) {
        if apps.isEmpty { open() }
        guard !apps.isEmpty else { return }
        content.rootView.selection = (content.rootView.selection + (forward ? 1 : apps.count - 1)) % apps.count
    }

    /// Closes the row and switches to the selected app.
    func finish() {
        guard !apps.isEmpty else { return }
        panel.orderOut(nil)
        let selection = content.rootView.selection
        if selection != 0 { apps[selection].activate(options: .activateAllWindows) }
        apps = []
    }

    private func open() {
        guard let area = NSScreen.underPointer?.visibleFrame else { return }
        apps = Self.openApps()
        let row = AppRow(apps: apps.map { ($0.localizedName ?? "", $0.icon ?? NSImage()) }, widthLimit: area.width * 0.9)
        content.rootView = row
        panel.setFrame(NSRect(
            x: area.midX - row.size.width / 2, y: area.midY - row.size.height / 2, width: row.size.width, height: row.size.height
        ), display: false)
        panel.orderFrontRegardless()
    }

    /// The app in front comes first, then the one used before it, and so on.
    private static func openApps() -> [NSRunningApplication] {
        let thisLogin: Int32 = -2
        let order = (copyOrder?(thisLogin)?.takeRetainedValue() as? [AnyObject] ?? []).compactMap {
            copyDetail?(thisLogin, $0, "pid" as CFString)?.takeRetainedValue() as? pid_t
        }
        func rank(_ app: NSRunningApplication) -> Int {
            app.isActive ? -1 : order.firstIndex(of: app.processIdentifier) ?? .max
        }
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.sorted { rank($0) < rank($1) }
    }
}

struct AppRow: View {
    private static let margin = 24.0
    private static let nameHeight = 24.0

    var apps: [(name: String, icon: NSImage)] = []
    var selection = 0
    var widthLimit = 1000.0

    /// One app's share of the row. Icons shrink when there are too many for the screen.
    private var cell: Double { min(88, (widthLimit - 2 * Self.margin) / Double(max(apps.count, 1))) }
    var size: CGSize {
        CGSize(width: cell * Double(apps.count) + 2 * Self.margin, height: cell + Self.nameHeight + 1.5 * Self.margin)
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(apps.indices, id: \.self) { index in
                let isSelected = index == selection
                Image(nsImage: apps[index].icon)
                    .resizable()
                    .padding(cell * 0.09)
                    .frame(width: cell, height: cell)
                    .background(.primary.opacity(isSelected ? 0.15 : 0), in: .rect(cornerRadius: cell / 4))
                    .overlay(alignment: .bottom) {
                        if isSelected {
                            Text(apps[index].name)
                                .fontWeight(.medium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                // As wide as it can be at either end of the row.
                                .frame(width: cell + 2 * Self.margin, height: Self.nameHeight)
                                .offset(y: Self.nameHeight)
                        }
                    }
            }
        }
        .padding(.top, Self.margin)
        .frame(width: size.width, height: size.height, alignment: .top)
    }
}
