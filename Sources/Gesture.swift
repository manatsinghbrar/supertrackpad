import CoreGraphics

/// A finger on the trackpad. Coordinates run 0...1 from the bottom-left corner.
struct Touch: Equatable {
    let id: Int32
    let x: CGFloat
    let y: CGFloat
}

enum MediaButton: Int, CaseIterable { case previous, playPause, next }
enum Snap: Equatable { case left, right, maximize, minimize }

enum Zone: Equatable {
    static let edgeWidth: CGFloat = 0.10
    static let topHeight: CGFloat = 0.26
    static let launcherColumns = 3
    static let launcherRows = 2

    case volume, brightness, media(MediaButton), window

    static func at(x: CGFloat, y: CGFloat) -> Zone {
        if x < edgeWidth { return .brightness }
        if x > 1 - edgeWidth { return .volume }
        guard y > 1 - topHeight else { return .window }
        let third = Int((x - edgeWidth) / (1 - 2 * edgeWidth) * 3)
        return .media(MediaButton(rawValue: min(third, 2)) ?? .next)
    }

    /// Launcher tile under a point, counted left to right from the top row; nil outside the middle area.
    static func launcherIndex(x: CGFloat, y: CGFloat) -> Int? {
        guard at(x: x, y: y) == .window else { return nil }
        let column = Int((x - edgeWidth) / (1 - 2 * edgeWidth) * CGFloat(launcherColumns))
        let row = Int((1 - y / (1 - topHeight)) * CGFloat(launcherRows))
        return min(row, launcherRows - 1) * launcherColumns + min(column, launcherColumns - 1)
    }
}

enum Action: Equatable {
    case adjustVolume(CGFloat), adjustBrightness(CGFloat), media(MediaButton), seek(Int), snap(Snap)
    case toggleLauncher, launch(Int)
}

/// Follows one finger from landing to lift. The zone it lands in stays active until it lifts.
struct GestureTracker {
    static let aspectRatio: CGFloat = 1.55
    private static let swipeDistance: CGFloat = 0.2
    private static let tapDistance: CGFloat = 0.08
    private static let tapDuration = 0.5
    private static let slideDistance: CGFloat = 0.03
    private static let seekSecondsPerWidth: CGFloat = 100

    private struct Stroke {
        let zone: Zone, start: Touch, startTime: Double
        var last: Touch
        var travel: CGFloat = 0
        var fingers: Int
        var isSliding = false
    }
    private var stroke: Stroke?
    private var waitsForAllFingersUp = false
    private(set) var isLauncherOpen = false

    var zone: Zone? { stroke?.zone }

    /// The snap that lifting the finger now would perform.
    var pendingSnap: Snap? {
        guard !isLauncherOpen, let stroke, stroke.zone == .window else { return nil }
        let dx = (stroke.last.x - stroke.start.x) * Self.aspectRatio
        let dy = stroke.last.y - stroke.start.y
        guard max(abs(dx), abs(dy)) >= Self.swipeDistance else { return nil }
        if abs(dx) > abs(dy) { return dx < 0 ? .left : .right }
        return dy > 0 ? .maximize : .minimize
    }

    /// Seconds that lifting the finger now would seek; negative is back.
    var pendingSeek: Int? {
        guard let stroke, case .media = stroke.zone else { return nil }
        let dx = stroke.last.x - stroke.start.x
        guard abs(dx) * Self.aspectRatio >= Self.tapDistance else { return nil }
        return Int((dx * Self.seekSecondsPerWidth).rounded())
    }

    /// The launcher tile that lifting the finger now would open.
    var selectedApp: Int? {
        guard isLauncherOpen, let stroke, stroke.zone == .window else { return nil }
        return Zone.launcherIndex(x: stroke.last.x, y: stroke.last.y)
    }

    mutating func update(_ touches: [Touch], at time: Double) -> Action? {
        if waitsForAllFingersUp {
            waitsForAllFingersUp = !touches.isEmpty
            return nil
        }
        guard var current = stroke else {
            if let first = touches.first {
                stroke = Stroke(zone: .at(x: first.x, y: first.y), start: first, startTime: time, last: first,
                                fingers: touches.count)
            }
            return nil
        }
        guard let touch = touches.first(where: { $0.id == current.start.id }) else {
            let action = liftAction(current, at: time)
            stroke = nil
            if action == .toggleLauncher {
                isLauncherOpen.toggle()
                waitsForAllFingersUp = !touches.isEmpty // the second finger must not start a new gesture
            } else if case .launch = action {
                isLauncherOpen = false
            }
            return action
        }
        let dy = touch.y - current.last.y
        let distance = hypot((touch.x - current.start.x) * Self.aspectRatio, touch.y - current.start.y)
        current.travel = max(current.travel, distance)
        current.last = touch
        current.fingers = max(current.fingers, touches.count)
        // A resting finger jitters, which must not change a level or unmute the Mac.
        if abs(touch.y - current.start.y) >= Self.slideDistance { current.isSliding = true }
        stroke = current
        switch current.zone {
        case .volume: return current.isSliding ? .adjustVolume(dy) : nil
        case .brightness: return current.isSliding ? .adjustBrightness(dy) : nil
        case .media, .window: return nil
        }
    }

    private func liftAction(_ stroke: Stroke, at time: Double) -> Action? {
        let isTap = stroke.travel < Self.tapDistance && time - stroke.startTime < Self.tapDuration
        switch stroke.zone {
        case .media(let button): return isTap ? .media(button) : pendingSeek.map(Action.seek)
        case .window:
            if isTap, stroke.fingers == 2 { return .toggleLauncher }
            return isLauncherOpen ? selectedApp.map(Action.launch) : pendingSnap.map(Action.snap)
        case .volume, .brightness: return nil
        }
    }
}
