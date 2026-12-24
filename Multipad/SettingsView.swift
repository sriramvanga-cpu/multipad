import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @State private var edge = Edge.right
    @State private var shortcuts: [String] = []
    @State private var canPressKeys = CGPreflightPostEventAccess()

    private var usesKeys: Bool {
        settings.config.assignments.values.contains { $0.values.contains { $0.action == .keys } }
    }

    var body: some View {
        Form {
            Section {
                TrackpadPicture(config: settings.config, selection: $edge)
            }
            Section(edge.title) {
                ForEach(edge.gestures, id: \.self) { gesture in
                    GestureRows(
                        title: edge.title(of: gesture), canRepeat: gesture != .tap, shortcuts: shortcuts,
                        assignment: $settings.config[edge, gesture]
                    )
                }
            }
            if usesKeys && !canPressKeys {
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
            Text("Hold \(keyNames),\nthen slide along an edge or tap it.")
                .multilineTextAlignment(.center)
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
        .accessibilityValue(edge.gestures.map { "\(edge.title(of: $0)): \(config[edge, $0].action.title)" }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func symbols(on edge: Edge) -> some View {
        let layout = edge.isSide ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 26))
        return layout {
            ForEach(edge.gestures, id: \.self) { gesture in
                let action = config[edge, gesture].action
                Image(systemName: action.symbol)
                    .opacity(action == .none ? 0.4 : 1)
                    .frame(width: 22, height: 22)
            }
        }
        .frame(width: edge.isSide ? stripWidth : nil, height: edge.isSide ? nil : stripWidth)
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
            Label("Keyboard shortcuts need your permission", systemImage: "exclamationmark.triangle.fill").font(.headline)
            Text("macOS protects apps from pressing keys for you. \(steps) Everything else works without it.")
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
    var gestures: [Gesture] { isSide ? [.forward, .tap, .backward] : [.backward, .tap, .forward] }

    func title(of gesture: Gesture) -> String {
        switch gesture {
        case .forward: isSide ? "Slide up" : "Slide right"
        case .backward: isSide ? "Slide down" : "Slide left"
        case .tap: "Tap"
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
