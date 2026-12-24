import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @State private var edge = Edge.right
    @State private var shortcuts: [String] = []
    @State private var canPressKeys = CGPreflightPostEventAccess()
    @State private var canFindPages = AXIsProcessTrusted()

    private var lacksPermission: Bool {
        settings.config.pressesKeys && !canPressKeys || settings.config.jumpsOnPages && !canFindPages
    }

    private var mode: Binding<EdgeMode> {
        Binding { settings.config.mode(of: edge) } set: {
            settings.config.modes[edge] = $0
            // Shows macOS's own question.
            if $0 == .desktops && !canPressKeys { CGRequestPostEventAccess() }
            if $0 == .page && !canFindPages {
                AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
            }
        }
    }

    var body: some View {
        Form {
            Section {
                TrackpadPicture(config: settings.config, selection: $edge)
            }
            Section(edge.title) {
                Picker(selection: mode) {
                    ForEach(EdgeMode.allCases, id: \.self) { Text($0.title) }
                } label: {
                    Text("Mode")
                    if let help = edge.help(for: mode.wrappedValue) { Text(help) }
                }
                ForEach(edge.gestures(in: mode.wrappedValue), id: \.self) { gesture in
                    GestureRows(
                        title: edge.title(of: gesture, in: mode.wrappedValue),
                        canRepeat: [.forward, .backward].contains(gesture), shortcuts: shortcuts,
                        assignment: $settings.config[edge, gesture]
                    )
                }
            }
            if lacksPermission {
                Section { PermissionHelp() }
            }
            Section("All edges") {
                LabeledContent("Hold any of these") {
                    HStack(spacing: 14) {
                        ForEach(HoldKey.allCases, id: \.self, content: holdKeyToggle)
                    }
                }
                slider("Edge width", $settings.config.edgeWidth, in: 8...25)
                slider("Slide distance per tick", $settings.config.stepDistance, in: 2...10)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540)
        .frame(minHeight: 420, maxHeight: .infinity)
        // Either may have changed while another app was in front.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            canPressKeys = CGPreflightPostEventAccess()
            canFindPages = AXIsProcessTrusted()
            Task { shortcuts = await installedShortcuts() }
        }
    }

    private func holdKeyToggle(_ key: HoldKey) -> some View {
        Toggle(key.title, isOn: Binding {
            settings.config.holdKeys.contains(key)
        } set: { isOn in
            if isOn { settings.config.holdKeys.insert(key) } else { settings.config.holdKeys.remove(key) }
        })
        .toggleStyle(.checkbox)
        // Without any key, Multipad would never react.
        .disabled(settings.config.holdKeys == [key])
        .help(settings.config.holdKeys == [key] ? "Tick another key before turning this one off." : "")
    }

    private func slider(_ title: String, _ value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range) { Text(title) }.labelsHidden().frame(width: 200)
                Text("\(value.wrappedValue, specifier: "%.0f") mm").monospacedDigit().frame(width: 46, alignment: .trailing)
            }
        }
    }
}

/// A drawing of the trackpad whose edges are buttons.
private struct TrackpadPicture: View {
    private static let pointsPerMillimetre = 3.0

    let config: Config
    @Binding var selection: Edge

    private var stripWidth: Double { config.edgeWidth * Self.pointsPerMillimetre }
    private var keyNames: String {
        HoldKey.allCases.filter(config.holdKeys.contains).map(\.title).formatted(.list(type: .or))
    }

    var body: some View {
        ZStack {
            Text("Hold \(keyNames),\nthen slide along an edge or tap it.\nClick one here to change it.")
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.secondary)
                .padding(stripWidth + 12)
            ForEach(Edge.allCases, id: \.self, content: strip)
        }
        .frame(width: 122 * Self.pointsPerMillimetre, height: 74 * Self.pointsPerMillimetre)
        .clipShape(.rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator) }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private func strip(_ edge: Edge) -> some View {
        let shape = EdgeStrip(edge: edge, width: stripWidth), isSelected = edge == selection
        return Button { selection = edge } label: {
            shape
                .fill(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                .overlay { shape.stroke(.background, lineWidth: 2) }
                .overlay(alignment: edge.alignment) { symbols(on: edge) }
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(edge.title)
        .accessibilityValue(description(of: edge))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func description(of edge: Edge) -> String {
        let mode = config.mode(of: edge)
        return ([mode.title] + edge.gestures(in: mode).map { "\(edge.title(of: $0, in: mode)): \(config[edge, $0].action.title)" })
            .joined(separator: ", ")
    }

    private func symbols(on edge: Edge) -> some View {
        let mode = config.mode(of: edge), isSide = edge.isSide
        let symbols = mode.symbols(around: edge.gestures(in: mode).map { config[edge, $0].action.symbol })
        // Where to tap matters for these, so they show it.
        let isSpread = mode.hasButtons || mode == .page
        let spacing = isSpread ? 0.0 : isSide ? 14 : 26
        return (isSide ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))) {
            ForEach(symbols.indices, id: \.self) { index in
                if mode.hasButtons && index > 0 {
                    Rectangle().fill(.background).frame(width: isSide ? nil : 2, height: isSide ? 2 : nil)
                }
                Image(systemName: symbols[index])
                    .opacity(symbols[index] == Action.none.symbol ? 0.4 : 1)
                    .frame(width: 22, height: 22)
                    .frame(maxWidth: isSpread && !isSide ? .infinity : nil, maxHeight: isSpread && isSide ? .infinity : nil)
                    // Keeps the outer ones out of the corners.
                    .padding(isSide ? .top : .leading, isSpread && index == 0 ? stripWidth / 2 : 0)
                    .padding(isSide ? .bottom : .trailing, isSpread && index == symbols.count - 1 ? stripWidth / 2 : 0)
            }
        }
        .frame(width: isSide ? stripWidth : nil, height: isSide ? nil : stripWidth)
    }
}

/// One side of a picture frame. The corners split where a tap switches to the other edge.
private struct EdgeStrip: Shape {
    let edge: Edge
    let width: Double

    func path(in outer: CGRect) -> Path {
        let inner = outer.insetBy(dx: width, dy: width)
        func corners(_ rect: CGRect) -> (CGPoint, CGPoint) {
            switch edge {
            case .left: (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.minX, y: rect.maxY))
            case .right: (CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY))
            case .top: (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY))
            case .bottom: (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY))
            }
        }
        return Path { path in
            path.addLines([corners(outer).0, corners(outer).1, corners(inner).1, corners(inner).0])
            path.closeSubpath()
        }
    }
}

/// Picks what one gesture does. Some actions add a row for their details.
private struct GestureRows: View {
    let title: String
    let canRepeat: Bool
    let shortcuts: [String]
    @Binding var assignment: Assignment

    var body: some View {
        Picker(title, selection: $assignment.action) {
            ForEach(Action.allCases, id: \.self) { action in
                Label(action.title, systemImage: action.symbol)
            }
        }
        Group {
            switch assignment.action {
            case .keys:
                LabeledContent("Keys") { KeyRecorder(keys: $assignment.keys) }
            case .shortcut:
                Picker("Shortcut", selection: $assignment.shortcut) {
                    // Keeps a shortcut that was renamed or deleted visible instead of showing nothing.
                    if !shortcuts.contains(assignment.shortcut) {
                        Text(assignment.shortcut.isEmpty ? "Choose one" : assignment.shortcut).tag(assignment.shortcut)
                    }
                    ForEach(shortcuts, id: \.self) { Text($0) }
                }
            case .command:
                LabeledContent("Command") {
                    TextField("Command", text: $assignment.command, prompt: Text(verbatim: "open ~/Downloads"), axis: .vertical)
                        .labelsHidden()
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                }
            default:
                EmptyView()
            }
            if canRepeat && assignment.action != .none && !assignment.action.alwaysRepeats {
                Toggle("Repeat while sliding", isOn: $assignment.repeats)
            }
        }
        .padding(.leading, 16)
    }
}

/// A button that records the next key combination. Escape cancels.
private struct KeyRecorder: View {
    @Binding var keys: KeyCombo?
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? keys?.label ?? "Record…" : "Press the keys…") {
            if monitor == nil { start() } else { stop() }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            stop()
            let combo = KeyCombo(event)
            if combo.label != "⎋" {
                keys = combo
                // Shows macOS's own question the first time.
                if !CGPreflightPostEventAccess() { CGRequestPostEventAccess() }
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct PermissionHelp: View {
    private var steps: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return switch (version.majorVersion, version.minorVersion) {
        case (..<27, _): "In Privacy & Security, open Accessibility and turn on Multipad."
        case (27, ..<3): "In Privacy & Security, open Device Control and Data Access and turn on Multipad."
        default: "In Privacy & Security, open System & App Protection Override. Click +, add Multipad and confirm the warnings."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Keyboard shortcuts, desktops and page jumps need permission", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
            Text("macOS protects apps from pressing keys and scrolling for you. \(steps) Everything else works without it.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open System Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
        }
    }
}

/// The names in the Shortcuts app, in its own order.
private func installedShortcuts() async -> [String] {
    await Task.detached {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["list"]
        process.standardOutput = output
        guard (try? process.run()) != nil else { return [] }
        let names = output.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: names, as: UTF8.self).split(separator: "\n").map(String.init)
    }.value
}

private extension Edge {
    var title: String {
        switch self {
        case .left: "Left edge"
        case .right: "Right edge"
        case .top: "Top edge"
        case .bottom: "Bottom edge"
        }
    }

    var alignment: Alignment {
        switch self {
        case .left: .leading
        case .right: .trailing
        case .top: .top
        case .bottom: .bottom
        }
    }

    /// From top to bottom on the sides, and from left to right along the top and bottom.
    func gestures(in mode: EdgeMode) -> [Gesture] {
        guard mode == .slide else { return mode.gestures }
        return isSide ? [.forward, .tap, .backward] : [.backward, .tap, .forward]
    }

    func title(of gesture: Gesture, in mode: EdgeMode) -> String {
        switch gesture {
        case .forward: isSide ? "Slide up" : "Slide right"
        case .backward: isSide ? "Slide down" : "Slide left"
        case .tap: "Tap"
        case .button1: isSide ? "Top" : "Left"
        case mode.gestures.last: isSide ? "Bottom" : "Right"
        case .button2 where mode == .fourButtons: isSide ? "Upper middle" : "Left middle"
        case .button3 where mode == .fourButtons: isSide ? "Lower middle" : "Right middle"
        default: "Middle"
        }
    }

    func help(for mode: EdgeMode) -> String? {
        switch mode {
        case .slide, .twoButtons, .threeButtons, .fourButtons:
            nil
        case .apps:
            "Slide \(isSide ? "down or up" : "right or left") through your open apps, and lift your finger to switch."
        case .desktops:
            "Slide \(isSide ? "down or up" : "right or left") to move between desktops and full-screen apps."
        case .page:
            isSide ? "Tap the top for the top of a page, the bottom for its bottom, or anywhere in between."
                : "Tap the left end for the top of a page, the right end for its bottom, or anywhere in between."
        }
    }
}

private extension EdgeMode {
    /// What an edge shows, from its left or top end to the other. The actions are in the middle.
    func symbols(around actions: [String]) -> [String] {
        switch self {
        case .slide, .twoButtons, .threeButtons, .fourButtons: actions
        case .apps: ["chevron.left.square.fill"] + actions + ["chevron.right.square.fill"]
        case .desktops: ["rectangle.lefthalf.inset.filled.arrow.left"] + actions + ["rectangle.righthalf.inset.filled.arrow.right"]
        case .page: ["arrow.up.to.line", "doc.text.fill", "arrow.down.to.line"]
        }
    }
}

private extension HoldKey {
    var title: String {
        switch self {
        case .fn: "Fn"
        case .control: "Control"
        case .option: "Option"
        case .command: "Command"
        }
    }
}

private extension KeyCombo {
    init(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        // Arrow and function keys always carry the Fn flag, so it only means something on other keys.
        let fn = event.specialKey == nil && modifiers.contains(.function) ? "Fn " : ""
        self.init(
            keyCode: event.keyCode, modifiers: modifiers.rawValue,
            label: fn + symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + Self.name(of: event)
        )
    }

    private static func name(of event: NSEvent) -> String {
        switch event.specialKey {
        case .leftArrow: "←"
        case .rightArrow: "→"
        case .upArrow: "↑"
        case .downArrow: "↓"
        case .home: "↖"
        case .end: "↘"
        case .pageUp: "⇞"
        case .pageDown: "⇟"
        case .delete: "⌫"
        case .deleteForward: "⌦"
        case .tab, .backTab: "⇥"
        case .carriageReturn: "↩"
        case .enter: "⌤"
        case let key? where (NSF1FunctionKey...NSF35FunctionKey).contains(Int(key.unicodeScalar.value)):
            "F\(Int(key.unicodeScalar.value) - NSF1FunctionKey + 1)"
        default:
            switch event.keyCode {
            case 49: "Space"
            case 53: "⎋"
            default: event.charactersIgnoringModifiers?.uppercased() ?? "?"
            }
        }
    }
}
