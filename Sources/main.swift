import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let readyTitle = "Hold Right ⌘ to open"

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
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(withTitle: "Quit SuperTrackpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        // Read each time: it can also be changed in System Settings.
        switch SMAppService.mainApp.status {
        case .enabled: loginItem.state = .on
        case .requiresApproval: loginItem.state = .mixed
        default: loginItem.state = .off
        }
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
            tap = InputTap(onOpen: { [weak self] in self?.open() ?? false }, onClose: { [weak self] in self?.close() })
        }
        guard tap == nil else {
            statusLine.title = Self.readyTitle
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
        statusLine.title = Self.readyTitle
        tracker = GestureTracker()
        model.touches = []
        model.zone = nil
        model.snap = nil
        model.seek = nil
        model.launcherApps = nil
        model.selectedApp = nil
        model.volume = Volume.level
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
            model.snap = tracker.pendingSnap
            if model.snap != nil { haptics?.buzz() }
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
            if delta > 0 { Volume.unmute() }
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
        case .seek(let seconds):
            log.info("Seek: \(seconds) s")
            Media.seek(by: seconds)
        case .snap(let snap):
            log.info("Snap: \(String(describing: snap), privacy: .public)")
            WindowSnapper.perform(snap)
        case .toggleLauncher:
            model.launcherApps = tracker.isLauncherOpen ? LauncherApp.fromDock() : nil
        case .launch(let index):
            let apps = model.launcherApps ?? []
            model.launcherApps = nil
            guard apps.indices.contains(index) else { return }
            log.info("Launch: tile \(index)")
            apps[index].open()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
