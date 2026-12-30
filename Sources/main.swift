import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = OverlayModel()
    private lazy var panel = OverlayPanel(model: model)
    private var tracker = GestureTracker()
    private var trackpad: Trackpad?
    private var tap: InputTap?
    private let haptics = Haptics()
    private var isOpen = false
    private var statusItem: NSStatusItem?
    private let statusLine = NSMenuItem(title: "Waiting for Accessibility permission…", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")

    private var triggerItems: [NSMenuItem] = []
    private var readyTitle: String { "Hold \(TriggerKey.saved.name) to open" }

    func applicationDidFinishLaunching(_ notification: Notification) {
        addMenuBarIcon()
        if haptics == nil { log.error("Haptics unavailable") }
        trackpad = Trackpad { [weak self] touches, time in self?.handle(touches, at: time) }
        guard trackpad != nil else {
            statusLine.title = "Trackpad access is unavailable on this macOS version"
            log.error("MultitouchSupport unavailable")
            return
        }
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        startWhenPermitted()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(macDidWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func macDidWake() {
        log.notice("Mac woke: reconnecting to the trackpad")
        tap?.close()
        trackpad?.disconnect()
        haptics?.disconnect()
    }

    func applicationWillTerminate(_ notification: Notification) { tap?.close() }

    private func addMenuBarIcon() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "hand.point.up.left.fill", accessibilityDescription: "SuperTrackpad")
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(statusLine)
        menu.addItem(.separator())
        triggerItems = TriggerKey.allCases.map { key in
            let item = NSMenuItem(title: "Open with \(key.name)", action: #selector(chooseTrigger), keyEquivalent: "")
            item.target = self
            item.representedObject = key
            menu.addItem(item)
            return item
        }
        menu.addItem(.separator())
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(withTitle: "Copy Diagnostics", action: #selector(copyDiagnostics), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit SuperTrackpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        for item in triggerItems {
            item.state = item.representedObject as? TriggerKey == TriggerKey.saved ? .on : .off
        }
        // Read each time: it can also be changed in System Settings.
        switch SMAppService.mainApp.status {
        case .enabled: loginItem.state = .on
        case .requiresApproval: loginItem.state = .mixed
        default: loginItem.state = .off
        }
    }

    @objc private func chooseTrigger(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? TriggerKey else { return }
        TriggerKey.saved = key
        guard let tap else { return } // still waiting for permission; the saved key is read once granted
        tap.trigger = key
        statusLine.title = readyTitle
    }

    /// For bug reports: which parts work on this Mac. Contains nothing personal.
    @objc private func copyDiagnostics() {
        func state(_ works: Bool) -> String { works ? "available" : "unavailable" }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let report = """
            SuperTrackpad \(version)
            macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
            Trigger: \(TriggerKey.saved.name)
            Accessibility: \(AXIsProcessTrusted() ? "allowed" : "not allowed")
            Trackpad: \(state(trackpad != nil))
            Haptics: \(state(haptics != nil))
            Volume: \(state(Volume.level != nil))
            Brightness: \(state(Brightness.level != nil))
            Microphone mute: \(state(Microphone.isMuted != nil))
            """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
            log.notice("Launch at login status: \(service.status.rawValue)")
        } catch {
            log.error("Changing launch at login failed: \(error.localizedDescription)")
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    private func startWhenPermitted() {
        if AXIsProcessTrusted() {
            tap = InputTap(trigger: TriggerKey.saved, onOpen: { [weak self] in self?.open() ?? false }, onClose: { [weak self] in self?.close() })
        }
        guard tap == nil else {
            statusLine.title = readyTitle
            log.notice("Ready")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.startWhenPermitted() }
    }

    private func open() -> Bool {
        guard trackpad?.start() == true else {
            log.error("Trackpad did not start")
            statusLine.title = "Trackpad not responding. Quit and reopen SuperTrackpad"
            return false
        }
        statusLine.title = readyTitle
        tracker = GestureTracker()
        model.touches = []
        model.zone = nil
        model.snap = nil
        model.seek = nil
        model.launcherTiles = nil
        model.selectedApp = nil
        model.volume = Volume.level
        model.isMuted = Volume.isMuted
        model.isMicMuted = Microphone.isMuted
        model.brightness = Brightness.level
        isOpen = true
        panel.show()
        return true
    }

    private func close() {
        isOpen = false
        trackpad?.stop()
        panel.orderOut(nil)
    }

    private func handle(_ touches: [Touch], at time: Double) {
        guard isOpen else { return } // frames already queued when the overlay closed
        let action = tracker.update(touches, at: time)
        model.touches = touches
        if model.zone != tracker.zone { model.zone = tracker.zone }
        if model.snap != tracker.pendingSnap {
            let wasPlacing = model.snap?.isPlacement == true
            model.snap = tracker.pendingSnap
            // A placement changes many times while it is drawn, so buzz only when it appears.
            if let snap = model.snap, !(wasPlacing && snap.isPlacement) { haptics?.buzz() }
        }
        if model.seek != tracker.pendingSeek {
            if model.seek == nil { haptics?.buzz() }
            model.seek = tracker.pendingSeek
        }
        if model.selectedApp != tracker.selectedApp { model.selectedApp = tracker.selectedApp }
        if let action { perform(action) }
    }

    private func perform(_ action: Action) {
        switch action {
        case .adjustVolume(let delta):
            guard delta != 0, let current = model.volume else { return }
            let level = min(max(current + delta, 0), 1)
            if delta > 0 {
                Volume.unmute()
                model.isMuted = false
            }
            Volume.set(level)
            model.volume = level
            if level != current, level == 0 || level == 1 { haptics?.buzz() }
        case .adjustBrightness(let delta):
            guard delta != 0, let current = model.brightness else { return }
            let level = min(max(current + delta, Brightness.minimum), 1)
            Brightness.set(level)
            model.brightness = level
            if level != current, level == Brightness.minimum || level == 1 { haptics?.buzz() }
        case .media(let button):
            log.info("Media: \(String(describing: button), privacy: .public)")
            Media.press(button)
        case .toggleMicrophone:
            guard let isMuted = Microphone.isMuted else {
                log.notice("Microphone has no mute switch")
                return
            }
            Microphone.setMuted(!isMuted)
            let result = Microphone.isMuted
            model.isMicMuted = result
            log.notice("Microphone muted: \(result.map(String.init) ?? "unknown", privacy: .public)")
            if result == !isMuted { haptics?.buzz() }
        case .seek(let seconds):
            log.info("Seek: \(seconds) s")
            Media.seek(by: seconds)
        case .snap(let snap):
            log.info("Snap: \(String(describing: snap), privacy: .public)")
            WindowSnapper.perform(snap)
        case .toggleLauncher:
            guard tracker.isLauncherOpen else {
                model.launcherTiles = nil
                return
            }
            model.launcherTiles = [] // empty tiles until the list arrives
            LauncherTile.load { [weak self] tiles in
                // The launcher may have closed in the meantime.
                guard let self, isOpen, model.launcherTiles != nil else { return }
                model.launcherTiles = tiles
            }
        case .launch(let index):
            let tiles = model.launcherTiles ?? []
            model.launcherTiles = nil
            guard tiles.indices.contains(index) else { return }
            log.info("Launch: tile \(index)")
            tiles[index].open()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
