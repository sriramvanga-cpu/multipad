import ServiceManagement
import SwiftUI

@main
struct MultipadApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("Multipad", systemImage: "rectangle.and.hand.point.up.left.fill") {
            Button("Settings…") { delegate.showSettings() }.keyboardShortcut(",")
            Divider()
            Button("Quit Multipad") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings()
    private let pointer = Pointer()
    private let haptics = Haptics()
    private let actions = Actions()
    /// Each trackpad has its own size and its own fingers.
    private var engines: [Trackpad.Device: EdgeEngine] = [:]
    private var silence: Timer?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Trackpad.onFrame = { [self] in follow($0, $1, $2, $3) }
        Trackpad.start()

        let defaults = UserDefaults.standard
        // Only once, so turning it off in System Settings lasts.
        if !defaults.bool(forKey: "addedToLogin"), Bundle.main.bundlePath.hasPrefix("/Applications/"),
           (try? SMAppService.mainApp.register()) != nil {
            defaults.set(true, forKey: "addedToLogin")
        }
        if !defaults.bool(forKey: "hasLaunched") {
            defaults.set(true, forKey: "hasLaunched")
            showSettings()
        }
    }

    /// The way back in when the menu bar icon is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        pointer.release()
    }

    func showSettings() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(settings: settings)))
            window.title = "Multipad"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            // It would open at its smallest size, and centre itself before knowing even that.
            window.setContentSize(NSSize(width: 540, height: 660))
            window.center()
            self.window = window
        }
        // The newer activate() is refused on the first launch, which leaves the window behind others.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func follow(_ device: Trackpad.Device, _ size: CGSize, _ touches: [EdgeEngine.Touch], _ time: Double) {
        let config = settings.config
        var engine = engines[device] ?? EdgeEngine()
        engine.size = size
        engine.edgeWidth = config.edgeWidth
        engine.stepDistance = { config.stepDistance / Double(config[$0, $1].action.stepsPerTick) }
        engine.edges = config.edgesInUse
        // A mouse button that is already down means a click or a drag, so leave that alone.
        let armed = config.holdKeys.contains(where: \.isDown) && (engine.isActive || NSEvent.pressedMouseButtons == 0)
        let events = engine.process(touches, at: time, armed: armed)
        engines[device] = engine
        for event in events { handle(event, on: device) }

        if engine.isActive {
            pointer.keepStill()
            // Give the pointer back if the trackpad stops reporting mid-gesture, for example because
            // it disconnected.
            silence?.invalidate()
            silence = .scheduledTimer(withTimeInterval: 1, repeats: false) { [self] _ in
                for event in engines[device]?.cancel() ?? [] { handle(event, on: device) }
            }
        }
    }

    private func handle(_ event: EdgeEngine.Event, on device: Trackpad.Device) {
        switch event {
        case .began:
            pointer.hold()
        case .step(let edge, let gesture, let index):
            let assignment = settings.config[edge, gesture]
            if index == 0 || assignment.action.alwaysRepeats || assignment.repeats {
                run(assignment, step: index, on: device)
            }
        case .tap(let edge):
            let assignment = settings.config[edge, .tap]
            // As much as a slide does from one tick to the next.
            for index in 0..<assignment.action.stepsPerTick { run(assignment, step: index, on: device) }
        case .ended:
            pointer.release()
        }
    }

    private func run(_ assignment: Assignment, step index: Int, on device: Trackpad.Device) {
        guard assignment.action != .none else { return }
        if index % assignment.action.stepsPerTick == 0 { haptics.tick(on: device) }
        actions.run(assignment, isFirst: index == 0)
    }
}
