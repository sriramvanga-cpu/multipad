import AppKit

/// Reads finger positions from every trackpad through the private MultitouchSupport framework.
///
/// Everything is static because the framework's callback can't carry any context.
enum Trackpad {
    typealias Device = UnsafeMutableRawPointer

    /// Called on the main thread for every frame, with positions in millimetres.
    static var onFrame: ((Device, CGSize, [EdgeEngine.Touch], Double) -> Void)?

    private typealias Callback = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (Device, Callback) -> Bool
    private typealias Start = @convention(c) (Device, Int32) -> Int32
    private typealias Stop = @convention(c) (Device) -> Int32
    private typealias GetFamily = @convention(c) (Device, UnsafeMutablePointer<Int32>) -> Int32
    private typealias GetSize = @convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32

    private static let framework = "PrivateFrameworks/MultitouchSupport"
    private static let createList: CreateList? = privateFunction("MTDeviceCreateList", in: framework)
    private static let register: Register? = privateFunction("MTRegisterContactFrameCallback", in: framework)
    private static let unregister: Register? = privateFunction("MTUnregisterContactFrameCallback", in: framework)
    private static let startDevice: Start? = privateFunction("MTDeviceStart", in: framework)
    private static let stopDevice: Stop? = privateFunction("MTDeviceStop", in: framework)
    private static let getFamily: GetFamily? = privateFunction("MTDeviceGetFamilyID", in: framework)
    private static let getSize: GetSize? = privateFunction("MTDeviceGetSensorSurfaceDimensions", in: framework)

    /// Magic Mouse and Touch Bar report touches too.
    private static let notTrackpads: Set<Int32> = [112, 113, 176]

    /// Owns the device objects, so it has to outlive their use.
    private static var list: CFArray?
    private static var sizes: [Device: CGSize] = [:]
    private static var wakeObserver: NSObjectProtocol?

    // shortcut: a trackpad connected later is only found after sleep or a relaunch, watch
    // IOKit's AppleMultitouchDevice notifications if people ask for it.
    /// Starts listening to every connected trackpad.
    static func start() {
        stop()
        // Trackpads stop reporting after sleep, and only new device objects bring them back.
        wakeObserver = wakeObserver ?? NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { start() }
        }
        guard let register, let startDevice, let getFamily, let getSize,
              let devices = createList?()?.takeRetainedValue() else { return }
        list = devices
        for index in 0..<CFArrayGetCount(devices) {
            guard let raw = CFArrayGetValueAtIndex(devices, index) else { continue }
            let device = Device(mutating: raw)
            var family: Int32 = 0, width: Int32 = 0, height: Int32 = 0
            _ = getFamily(device, &family)
            _ = getSize(device, &width, &height)
            guard !notTrackpads.contains(family), width > 0, height > 0 else { continue }
            sizes[device] = CGSize(width: Double(width) / 100, height: Double(height) / 100)
            _ = register(device, callback)
            _ = startDevice(device, 0)
        }
    }

    private static func stop() {
        for device in sizes.keys {
            _ = unregister?(device, callback)
            _ = stopDevice?(device)
        }
        sizes = [:]
        list = nil
    }

    /// Runs on the framework's own thread. The data is only valid during the call.
    private static let callback: Callback = { device, data, count, time, _ in
        guard let device else { return 0 }
        var touches: [EdgeEngine.Touch] = []
        for index in 0..<(data == nil ? 0 : Int(count)) {
            // One contact is 96 bytes: id at 16, state at 20, position from 0 to 1 at 32 and 36.
            let contact = data! + index * 96
            let state = contact.load(fromByteOffset: 20, as: Int32.self)
            // 3 is landing and 4 is touching. Other states are hovering or lifting.
            guard state == 3 || state == 4 else { continue }
            touches.append(.init(
                id: contact.load(fromByteOffset: 16, as: Int32.self),
                x: Double(contact.load(fromByteOffset: 32, as: Float.self)),
                y: Double(contact.load(fromByteOffset: 36, as: Float.self))
            ))
        }
        DispatchQueue.main.async { [touches] in
            guard let size = sizes[device] else { return }
            onFrame?(device, size, touches.map { .init(id: $0.id, x: $0.x * size.width, y: $0.y * size.height) }, time)
        }
        return 0
    }
}
