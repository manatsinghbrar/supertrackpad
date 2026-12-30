import CoreGraphics
import Foundation

/// The key that opens the overlay while held.
enum TriggerKey: String, CaseIterable {
    case rightCommand, rightOption

    private static let defaultsKey = "triggerKey"

    static var saved: TriggerKey {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(TriggerKey.init) ?? .rightCommand }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    var name: String { self == .rightCommand ? "Right ⌘" : "Right ⌥" }
    var keyCode: Int64 { self == .rightCommand ? 54 : 61 }
    var modifier: CGEventFlags { self == .rightCommand ? .maskCommand : .maskAlternate }
    /// NX_DEVICERCMDKEYMASK, NX_DEVICERALTKEYMASK
    var rightFlag: UInt64 { self == .rightCommand ? 0x10 : 0x40 }
    /// NX_DEVICELCMDKEYMASK, NX_DEVICELALTKEYMASK
    var leftFlag: UInt64 { self == .rightCommand ? 0x08 : 0x20 }
}
