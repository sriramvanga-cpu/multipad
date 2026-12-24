import Foundation

/// Plays ticks through a trackpad's own actuator.
///
/// NSHapticFeedbackManager stays silent for an app in the background, which Multipad always is.
final class Haptics {
    private typealias GetID = @convention(c) (Trackpad.Device, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias Create = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias Open = @convention(c) (CFTypeRef, UInt32) -> Int32
    private typealias Close = @convention(c) (CFTypeRef) -> Int32
    private typealias Actuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private static let framework = "PrivateFrameworks/MultitouchSupport"
    private static let getID: GetID? = privateFunction("MTDeviceGetDeviceID", in: framework)
    private static let create: Create? = privateFunction("MTActuatorCreateFromDeviceID", in: framework)
    private static let open: Open? = privateFunction("MTActuatorOpen", in: framework)
    private static let close: Close? = privateFunction("MTActuatorClose", in: framework)
    private static let actuate: Actuate? = privateFunction("MTActuatorActuate", in: framework)

    /// One of Apple's built-in waveforms: 3 is light, 4 is medium and 6 is strong.
    private static let lightTick: Int32 = 3

    private var opened: (device: Trackpad.Device, actuator: CFTypeRef)?
    private var lastTick = 0.0
    private var closing: DispatchWorkItem?

    func tick(on device: Trackpad.Device) {
        // Ticks closer together than this blur into a buzz.
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTick > 0.05 else { return }
        lastTick = now

        if opened?.device != device {
            closeActuator()
            var id: UInt64 = 0
            _ = Self.getID?(device, &id)
            guard let actuator = Self.create?(id)?.takeRetainedValue(), Self.open?(actuator, 0) == 0 else { return }
            opened = (device, actuator)
        }
        // The other numbers mean no options, full intensity and normal length.
        if let opened { _ = Self.actuate?(opened.actuator, Self.lightTick, 0, 1, 0) }

        // While it's open, the trackpad's normal click feels different, so give it back soon.
        closing?.cancel()
        let closing = DispatchWorkItem { [weak self] in self?.closeActuator() }
        self.closing = closing
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: closing)
    }

    private func closeActuator() {
        if let opened { _ = Self.close?(opened.actuator) }
        opened = nil
    }
}
