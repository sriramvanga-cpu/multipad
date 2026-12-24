import CoreGraphics
import Foundation
import IOKit

/// Dims monitors over DDC/CI, the control channel inside the video cable.
///
/// macOS has no public way to do this. The messages, their timing, and the way to find the cable
/// behind a screen come from m1ddc (MIT license, copyright 2021 waydabber):
/// https://github.com/waydabber/m1ddc
final class ExternalDisplay {
    private let queue = DispatchQueue(label: "ExternalDisplay")
    /// The last monitor used, or nil in place of it if it didn't answer. Only touched on `queue`.
    private var last: (id: CGDirectDisplayID, monitor: Monitor?)?

    private var waitingSteps = 0
    private var mustRead = false
    private var isBusy = false

    /// Moves the brightness one step, then passes the new level to `done`, or nil if the monitor
    /// doesn't answer.
    ///
    /// Monitors are slow, so steps that arrive while one is on its way are sent together.
    /// Pass `isFirst` for the first step of a slide to notice changes made with the monitor's buttons.
    func step(_ id: CGDirectDisplayID, up: Bool, isFirst: Bool, done: @escaping (Float?) -> Void) {
        waitingSteps += up ? 1 : -1
        mustRead = mustRead || isFirst
        if !isBusy { send(to: id, done) }
    }

    private func send(to id: CGDirectDisplayID, _ done: @escaping (Float?) -> Void) {
        let steps = waitingSteps, mustRead = mustRead
        waitingSteps = 0
        self.mustRead = false
        isBusy = true
        queue.async { [self] in
            if mustRead || last?.id != id { last = (id, Monitor(id)) }
            let level = last?.monitor?.change(by: steps)
            DispatchQueue.main.async { [self] in
                isBusy = false
                done(level)
                if waitingSteps != 0 { send(to: id, done) }
            }
        }
    }
}

/// One monitor's brightness, which DDC calls control 0x10.
struct Monitor {
    private typealias CreateInfo = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private typealias CreateService = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let createInfo: CreateInfo? = privateFunction("CoreDisplay_DisplayCreateInfoDictionary", in: "Frameworks/CoreDisplay")
    private static let createService: CreateService? = privateFunction("IOAVServiceCreateWithService", in: "Frameworks/IOKit")
    private static let readBytes: Transfer? = privateFunction("IOAVServiceReadI2C", in: "Frameworks/IOKit")
    private static let writeBytes: Transfer? = privateFunction("IOAVServiceWriteI2C", in: "Frameworks/IOKit")

    private static let hostAddress: UInt8 = 0x51

    private let service: CFTypeRef
    private let chipAddress: UInt32
    private var level: Float = 0
    private var maximum: Float = 100

    /// Finds the monitor and reads its brightness. Takes a moment, so keep it off the main thread.
    init?(_ id: CGDirectDisplayID) {
        guard let (service, chipAddress) = Self.cable(behind: id) else { return nil }
        self.service = service
        self.chipAddress = chipAddress
        guard let reply = read() else { return nil }
        maximum = Float(reply.maximum)
        level = Float(reply.current) / maximum
    }

    /// Moves by a number of steps, and returns the new level if the monitor took it.
    mutating func change(by steps: Int) -> Float? {
        level = level.moved(by: steps)
        let value = UInt16((level * maximum).rounded())
        return send([0x84, 0x03, 0x10, UInt8(value >> 8), UInt8(value & 0xFF)]) ? level : nil
    }

    private func send(_ message: [UInt8]) -> Bool {
        // The checksum also covers the monitor's address, 0x6E.
        var bytes = message + [message.reduce(0x6E ^ Self.hostAddress, ^)]
        // Some monitors miss the first copy.
        return (0..<2).allSatisfy { _ in
            usleep(10_000)
            return Self.writeBytes?(service, chipAddress, UInt32(Self.hostAddress), &bytes, UInt32(bytes.count)) == kIOReturnSuccess
        }
    }

    private func read() -> (current: UInt16, maximum: UInt16)? {
        for _ in 0..<4 {
            var reply = [UInt8](repeating: 0, count: 12)
            if send([0x82, 0x01, 0x10]) {
                usleep(50_000)
                if Self.readBytes?(service, chipAddress, UInt32(Self.hostAddress), &reply, 12) == kIOReturnSuccess,
                   let values = Self.decode(reply) {
                    return values
                }
            }
            usleep(50_000)
        }
        return nil
    }

    /// Returns nil for anything but a sound answer about brightness.
    static func decode(_ reply: [UInt8]) -> (current: UInt16, maximum: UInt16)? {
        // Some LG monitors repeat the host address where the length, 0x88, belongs.
        guard reply.count >= 11, reply[0] == 0x6E, reply[1] == 0x88 || reply[1] == hostAddress,
              reply[2] == 0x02, reply[3] == 0, reply[4] == 0x10,
              reply[2..<10].reduce(0x50 ^ 0x6E ^ 0x88, ^) == reply[10] else { return nil }
        let maximum = UInt16(reply[6]) << 8 | UInt16(reply[7])
        let current = UInt16(reply[8]) << 8 | UInt16(reply[9])
        return maximum > 0 ? (current, maximum) : nil
    }

    /// Walks the hardware tree to the screen's entry. The cable's entry comes after it.
    private static func cable(behind id: CGDirectDisplayID) -> (service: CFTypeRef, chipAddress: UInt32)? {
        guard let info = createInfo?(id)?.takeRetainedValue() as? [String: Any],
              let path = info["IODisplayLocation"] as? String else { return nil }
        let screen = IORegistryEntryCopyFromPath(kIOMainPortDefault, path as CFString)
        guard screen != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(screen) }

        var entries = io_iterator_t()
        guard IORegistryCreateIterator(
            kIOMainPortDefault, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &entries
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(entries) }

        var isPastScreen = false
        while case let entry = IOIteratorNext(entries), entry != IO_OBJECT_NULL {
            defer { IOObjectRelease(entry) }
            if IOObjectConformsTo(entry, "IOMobileFramebuffer") != 0 {
                isPastScreen = IOObjectIsEqualTo(entry, screen) != 0
            } else if isPastScreen, IOObjectConformsTo(entry, "DCPAVServiceProxy") != 0,
                      property("Location", of: entry) == "External",
                      let service = createService?(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                var parent = io_registry_entry_t()
                IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
                defer { IOObjectRelease(parent) }
                // The HDMI port of some Macs goes through a converter chip with its own address.
                return (service, property("EPICProviderClass", of: parent) == "AppleDCPMCDP29XX" ? 0xB7 : 0x37)
            }
        }
        return nil
    }

    private static func property(_ name: String, of entry: io_registry_entry_t) -> String? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    }
}
