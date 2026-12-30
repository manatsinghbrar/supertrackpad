import Foundation

/// Looks up a function in a private framework; nil if a macOS update removed it.
func privateSymbol<T>(_ framework: String, _ name: String, as type: T.Type) -> T? {
    let path = "/System/Library/PrivateFrameworks/\(framework).framework/\(framework)"
    guard let handle = dlopen(path, RTLD_NOW), let symbol = dlsym(handle, name) else {
        log.error("\(framework, privacy: .public) has no \(name, privacy: .public)")
        return nil
    }
    return unsafeBitCast(symbol, to: type)
}

/// Raw finger positions from the private MultitouchSupport framework.
final class Trackpad {
    private typealias Device = UnsafeMutableRawPointer
    private typealias FrameCallback = @convention(c) (Device?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32

    // The C callback cannot capture context, so the handler has to be static.
    private static var onFrame: (([Touch], Double) -> Void)?

    private var device: Device?
    private let createDevice: @convention(c) () -> Device?
    private let registerCallback: @convention(c) (Device, FrameCallback) -> Void
    private let startDevice: @convention(c) (Device, Int32) -> Int32
    private let stopDevice: @convention(c) (Device) -> Int32

    /// `onFrame` is called on the main thread.
    init?(onFrame: @escaping ([Touch], Double) -> Void) {
        let framework = "MultitouchSupport"
        guard
            let create = privateSymbol(framework, "MTDeviceCreateDefault", as: (@convention(c) () -> Device?).self),
            let register = privateSymbol(framework, "MTRegisterContactFrameCallback",
                                         as: (@convention(c) (Device, FrameCallback) -> Void).self),
            let start = privateSymbol(framework, "MTDeviceStart", as: (@convention(c) (Device, Int32) -> Int32).self),
            let stop = privateSymbol(framework, "MTDeviceStop", as: (@convention(c) (Device) -> Int32).self)
        else { return nil }
        createDevice = create
        registerCallback = register
        startDevice = start
        stopDevice = stop
        Self.onFrame = onFrame
    }

    /// Connections die when the Mac sleeps, so a failed start is retried once on a new one.
    func start() -> Bool {
        if let device {
            let status = startDevice(device, 0)
            if status == 0 { return true }
            log.notice("Trackpad start failed: \(status); reconnecting")
            disconnect()
        }
        guard let fresh = createDevice() else { return false }
        registerCallback(fresh) { _, contacts, count, timestamp, _ in
            let touches = Trackpad.parse(contacts, count: Int(count))
            DispatchQueue.main.async { Trackpad.onFrame?(touches, timestamp) }
            return 0
        }
        device = fresh
        return startDevice(fresh, 0) == 0
    }

    func stop() {
        if let device { _ = stopDevice(device) }
    }

    /// Forgets the connection. It is not freed: a late frame from the driver could still use it.
    func disconnect() {
        stop()
        device = nil
    }

    // Byte layout of the undocumented MTTouch struct (64-bit).
    private static func parse(_ contacts: UnsafeMutableRawPointer?, count: Int) -> [Touch] {
        guard let contacts, count > 0 else { return [] }
        return (0..<count).compactMap { index in
            let contact = contacts + index * 96
            let state = contact.load(fromByteOffset: 20, as: Int32.self)
            guard state == 3 || state == 4 else { return nil } // landing or touching, not hovering or lifting
            let x = contact.load(fromByteOffset: 32, as: Float.self)
            let y = contact.load(fromByteOffset: 36, as: Float.self)
            guard x.isFinite, y.isFinite else { return nil }
            return Touch(id: contact.load(fromByteOffset: 16, as: Int32.self),
                         x: CGFloat(min(max(x, 0), 1)), y: CGFloat(min(max(y, 0), 1)))
        }
    }
}
