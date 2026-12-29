import Foundation

/// Drives the trackpad's haptic motor directly: macOS ignores NSHapticFeedbackManager from background apps.
final class Haptics {
    private typealias Pointer = UnsafeMutableRawPointer
    private static let framework = "MultitouchSupport"
    private static let strongPattern: Int32 = 6

    private var actuator: Pointer? // used only on `queue`
    private let connect: () -> Pointer?
    private let actuate: @convention(c) (Pointer, Int32, UInt32, Float, Float) -> Int32
    private let queue = DispatchQueue(label: "local.supertrackpad.haptics", qos: .userInteractive)

    init?() {
        let framework = Self.framework
        guard
            let createDevice = privateSymbol(framework, "MTDeviceCreateDefault", as: (@convention(c) () -> Pointer?).self),
            let getID = privateSymbol(framework, "MTDeviceGetDeviceID",
                                      as: (@convention(c) (Pointer, UnsafeMutablePointer<UInt64>) -> Int32).self),
            let create = privateSymbol(framework, "MTActuatorCreateFromDeviceID",
                                       as: (@convention(c) (UInt64) -> Pointer?).self),
            let open = privateSymbol(framework, "MTActuatorOpen", as: (@convention(c) (Pointer) -> Int32).self),
            let actuate = privateSymbol(framework, "MTActuatorActuate",
                                        as: (@convention(c) (Pointer, Int32, UInt32, Float, Float) -> Int32).self)
        else { return nil }
        self.actuate = actuate
        connect = {
            var id: UInt64 = 0
            guard let device = createDevice(), getID(device, &id) == 0,
                  let actuator = create(id), open(actuator) == 0 else { return nil }
            return actuator
        }
    }

    /// Connections die when the Mac sleeps; the next buzz makes a new one.
    func disconnect() {
        queue.async { [self] in actuator = nil }
    }

    /// Three quick ticks that feel like one firm buzz; a single tick was too weak to notice.
    func buzz() {
        queue.async { [self] in
            if actuator == nil { actuator = connect() }
            guard let actuator else {
                log.error("Haptics did not connect")
                return
            }
            for tick in 0..<3 {
                if tick > 0 { usleep(25_000) }
                let status = actuate(actuator, Self.strongPattern, 0, 0, 2)
                guard status == 0 else {
                    log.error("Haptic failed: \(status); reconnecting next time")
                    self.actuator = nil
                    return
                }
            }
        }
    }
}
