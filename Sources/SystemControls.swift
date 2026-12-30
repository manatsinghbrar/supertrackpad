import AppKit
import AudioToolbox
import os

let log = Logger(subsystem: "local.supertrackpad", category: "app")

private func audioAddress(_ selector: AudioObjectPropertySelector,
                          _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

private func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
    var address = audioAddress(selector, kAudioObjectPropertyScopeGlobal)
    var id = AudioDeviceID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
    return status == noErr && id != kAudioObjectUnknown ? id : nil
}

/// Volume of the current default output. `level` is nil when the device has no software volume.
enum Volume {
    private static var device: AudioDeviceID? { defaultDevice(kAudioHardwarePropertyDefaultOutputDevice) }

    static var level: CGFloat? {
        guard let device else { return nil }
        var address = audioAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        var settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return CGFloat(value)
    }

    static func set(_ level: CGFloat) {
        guard let device else { return }
        var address = audioAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        var value = Float32(level)
        let status = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        if status != noErr { log.error("Setting volume failed: \(status)") }
    }

    static var isMuted: Bool {
        guard let device else { return false }
        var address = audioAddress(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr && muted != 0
    }

    /// Sliding up on a muted Mac should make sound, as the volume key does.
    static func unmute() {
        guard let device else { return }
        var address = audioAddress(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        guard AudioObjectHasProperty(device, &address) else { return }
        var muted: UInt32 = 0
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muted)
    }
}

/// The Mac's default microphone, for every app that records from it.
enum Microphone {
    private static var device: AudioDeviceID? { defaultDevice(kAudioHardwarePropertyDefaultInputDevice) }

    /// Nil when the microphone has no mute switch, as with an iPhone's.
    static var isMuted: Bool? {
        guard let device else { return nil }
        var address = audioAddress(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
        var settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr else { return nil }
        return muted != 0
    }

    /// Read `isMuted` afterwards: the change can fail, and nobody should be told they are muted when they are not.
    static func setMuted(_ isMuted: Bool) {
        guard let device else { return }
        var address = audioAddress(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
        var value: UInt32 = isMuted ? 1 : 0
        let status = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        if status != noErr { log.error("Muting the microphone failed: \(status)") }
    }
}

/// Built-in display brightness, through the private DisplayServices framework.
enum Brightness {
    /// Zero turns the backlight off, which would hide the overlay too.
    static let minimum: CGFloat = 0.03

    private static let getBrightness = privateSymbol("DisplayServices", "DisplayServicesGetBrightness",
        as: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
    private static let setBrightness = privateSymbol("DisplayServices", "DisplayServicesSetBrightness",
        as: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)

    private static var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var level: CGFloat? {
        var value: Float = 0
        guard let display, let getBrightness, getBrightness(display, &value) == 0 else { return nil }
        return CGFloat(value)
    }

    static func set(_ level: CGFloat) {
        guard let display, let setBrightness else { return }
        let status = setBrightness(display, Float(level))
        if status != 0 { log.error("Setting brightness failed: \(status)") }
    }
}

enum Media {
    /// Sends the same events as the keyboard's media keys.
    static func press(_ button: MediaButton) {
        let key: Int // NX_KEYTYPE_* values from IOKit's ev_keymap.h
        switch button {
        case .playPause: key = 16
        case .next: key = 17
        case .previous: key = 18
        }
        for state in [0xA, 0xB] { // key down, key up
            NSEvent.otherEvent(with: .systemDefined, location: .zero,
                               modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                               timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                               data1: (key << 16) | (state << 8), data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
    }

    private static let seekQueue = DispatchQueue(label: "local.supertrackpad.seek", qos: .userInitiated)

    // macOS 15.4+ hides the playback position from third-party apps, but not from Apple's osascript.
    private static let seekScript = """
        function run(argv) {
            ObjC.import('Foundation');
            $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework').load;
            ObjC.bindFunction('MRMediaRemoteSetElapsedTime', ['void', ['double']]);
            const item = $.NSClassFromString('MRNowPlayingRequest').localNowPlayingItem;
            if (item.isNil()) throw new Error('nothing is playing');
            const value = key => item.nowPlayingInfo.valueForKey('kMRMediaRemoteNowPlayingInfo' + key);
            const elapsed = value('ElapsedTime'), stamp = value('Timestamp');
            const rate = value('PlaybackRate'), duration = value('Duration');
            if (elapsed.isNil()) throw new Error('the player reports no position');
            // The position was measured at `stamp`; add what has played since.
            const sinceStamp = stamp.isNil() || rate.isNil() ? 0 : -stamp.timeIntervalSinceNow * rate.doubleValue;
            const end = duration.isNil() || !(duration.doubleValue > 0) ? Infinity : duration.doubleValue;
            const now = Math.min(elapsed.doubleValue + sinceStamp, end);
            $.MRMediaRemoteSetElapsedTime(Math.max(0, Math.min(now + Number(argv[0]), end - 1)));
            $.NSThread.sleepForTimeInterval(0.1); // let the request leave before this process exits
        }
        """

    /// Moves the current track or video; does nothing if no player reports a position.
    static func seek(by seconds: Int) {
        seekQueue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-l", "JavaScript", "-e", seekScript, "--", String(seconds)]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 { log.notice("Seek skipped: no seekable media") }
            } catch {
                log.error("Seek failed: \(error.localizedDescription)")
            }
        }
    }
}

enum WindowSnapper {
    // shortcut: closed windows stay listed until quit; prune them if that ever adds up.
    private static var records: [AXUIElement: SnapRecord] = [:]

    /// Repeating the last snap on a window that has not moved since puts it back.
    static func perform(_ snap: Snap) {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // A hung app must not hang us: our event tap runs on this thread.
        AXUIElementSetMessagingTimeout(element, 0.3)
        guard let value = attribute(kAXFocusedWindowAttribute, of: element),
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            log.notice("Snap skipped: no focused window")
            return
        }
        let window = value as! AXUIElement
        AXUIElementSetMessagingTimeout(window, 0.3)
        if attribute("AXFullScreen", of: window) as? Bool == true {
            log.notice("Snap skipped: window is full screen")
            return
        }
        if snap == .minimize {
            check(AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue))
            return
        }
        guard let current = frame(of: window) else { return }
        let record = records[window].flatMap { $0.isInPlace(current) ? $0 : nil }
        if let record, record.snap == snap {
            log.info("Snap repeated: restoring the window")
            move(window, to: record.original)
            records[window] = nil
            return
        }
        guard let target = target(for: snap, windowFrame: current) else { return }
        move(window, to: target)
        records[window] = SnapRecord(snap: snap, original: record?.original ?? current,
                                     snapped: frame(of: window) ?? target)
    }

    private static func move(_ window: AXUIElement, to target: CGRect) {
        // Size twice: macOS can limit the first resize to what fits at the old position.
        setSize(target.size, of: window)
        var origin = target.origin
        if let position = AXValueCreate(.cgPoint, &origin) {
            check(AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position))
        }
        setSize(target.size, of: window)
    }

    /// Target in Accessibility coordinates, whose origin is the top-left of the primary screen.
    private static func target(for snap: Snap, windowFrame: CGRect) -> CGRect? {
        guard let part = snap.area, let primary = NSScreen.screens.first else { return nil }
        let areas = NSScreen.screens.map { screen -> (full: CGRect, visible: CGRect) in
            (flip(screen.frame, primary.frame.maxY), flip(screen.visibleFrame, primary.frame.maxY))
        }
        func overlap(_ rect: CGRect) -> CGFloat {
            let common = rect.intersection(windowFrame)
            return common.isNull ? 0 : common.width * common.height
        }
        guard let area = areas.max(by: { overlap($0.full) < overlap($1.full) })?.visible else { return nil }
        return CGRect(x: area.minX + part.minX * area.width, y: area.minY + part.minY * area.height,
                      width: part.width * area.width, height: part.height * area.height)
    }

    private static func flip(_ rect: CGRect, _ primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        guard let position = attribute(kAXPositionAttribute, of: window), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(kAXSizeAttribute, of: window), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &frame.size) else { return nil }
        return frame
    }

    private static func setSize(_ size: CGSize, of window: AXUIElement) {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return }
        check(AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value))
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func check(_ error: AXError) {
        if error != .success { log.error("Window change failed: \(error.rawValue)") }
    }
}
