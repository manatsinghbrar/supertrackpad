import AppKit

/// Watches for Right Command, and holds back pointer input while the overlay is open.
final class InputTap {
    private static let rightCommandKey: Int64 = 54
    private static let rightCommandFlag: UInt64 = 0x10 // NX_DEVICERCMDKEYMASK
    private static let modifiers: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate]
    private static let leftCommandFlag: UInt64 = 0x08 // NX_DEVICELCMDKEYMASK
    private static let buttonDowns: Set<CGEventType> = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    private static let buttonUps: Set<CGEventType> = [.leftMouseUp, .rightMouseUp, .otherMouseUp]
    private static let movement: Set<CGEventType> = [
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
    ]

    private let onOpen: () -> Bool
    private let onClose: () -> Void
    private var port: CFMachPort?
    private var isOpen = false
    private var frozenPointer = CGPoint.zero
    private var heldBackButtons: Set<Int64> = []
    private var releaseCheck: Timer?

    /// `onOpen` returns false if the overlay could not open.
    init?(onOpen: @escaping () -> Bool, onClose: @escaping () -> Void) {
        self.onOpen = onOpen
        self.onClose = onClose
        let types = Self.buttonDowns.union(Self.buttonUps).union(Self.movement).union([.flagsChanged, .keyDown])
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<InputTap>.fromOpaque(context).takeUnretainedValue()
                return tap.shouldPass(type, event) ? Unmanaged.passUnretained(event) : nil
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let port else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        releaseCheck?.invalidate()
        CGAssociateMouseAndMouseCursorPosition(1)
        onClose()
    }

    private func open(at pointer: CGPoint) {
        // Opening mid-drag would swallow the mouse-up and leave the other app dragging.
        guard !isOpen, NSEvent.pressedMouseButtons == 0, onOpen() else { return }
        isOpen = true
        frozenPointer = pointer
        CGAssociateMouseAndMouseCursorPosition(0)
        // Password fields hide key events from us, so a missed release must not leave the pointer frozen.
        releaseCheck = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            if !CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) { self?.close() }
        }
    }

    private func shouldPass(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            close()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return true
        case .flagsChanged:
            isRightCommandAlone(event.flags)
                && event.getIntegerValueField(.keyboardEventKeycode) == Self.rightCommandKey
                ? open(at: event.location) : close()
            return true
        case .keyDown:
            close()
            return true
        case _ where Self.buttonDowns.contains(type):
            if isOpen { heldBackButtons.insert(button) }
            return !isOpen
        case _ where Self.buttonUps.contains(type):
            // Also covers a click that began while open and ended after closing.
            return heldBackButtons.remove(button) == nil
        case _ where Self.movement.contains(type):
            if isOpen, type != .scrollWheel { CGWarpMouseCursorPosition(frozenPointer) }
            return !isOpen
        default:
            return true
        }
    }

    private func isRightCommandAlone(_ flags: CGEventFlags) -> Bool {
        flags.intersection(Self.modifiers) == .maskCommand
            && flags.rawValue & Self.rightCommandFlag != 0
            && flags.rawValue & Self.leftCommandFlag == 0
    }
}
