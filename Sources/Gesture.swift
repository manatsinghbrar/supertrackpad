import CoreGraphics

/// A finger on the trackpad. Coordinates run 0...1 from the bottom-left corner.
struct Touch: Equatable {
    let id: Int32
    let x: CGFloat
    let y: CGFloat
}

enum MediaButton: Int, CaseIterable { case previous, playPause, next }

enum Snap: Equatable {
    case left, right, maximize, minimize
    case place(CGRect)

    /// The part of the screen the window fills, as fractions from the top-left corner; nil for minimize.
    var area: CGRect? {
        switch self {
        case .left: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .minimize: return nil
        case .place(let area): return area
        }
    }

    var isPlacement: Bool {
        if case .place = self { return true }
        return false
    }
}

enum Zone: Equatable {
    static let edgeWidth: CGFloat = 0.10
    static let topHeight: CGFloat = 0.26
    static let launcherColumns = 3
    static let launcherRows = 2
    // Twelve columns give halves, thirds and quarters; six rows give halves and thirds.
    private static let gridColumns: CGFloat = 12
    private static let gridRows: CGFloat = 6

    case volume, brightness, media(MediaButton), microphone, window

    static func at(x: CGFloat, y: CGFloat) -> Zone {
        if x < edgeWidth { return .brightness }
        if x > 1 - edgeWidth { return .volume }
        guard y > 1 - topHeight else { return .window }
        let quarter = Int((x - edgeWidth) / (1 - 2 * edgeWidth) * 4)
        return MediaButton(rawValue: quarter).map(Zone.media) ?? .microphone
    }

    /// Launcher tile under a point, counted left to right from the top row; nil outside the middle area.
    static func launcherIndex(x: CGFloat, y: CGFloat) -> Int? {
        guard at(x: x, y: y) == .window else { return nil }
        let column = Int((x - edgeWidth) / (1 - 2 * edgeWidth) * CGFloat(launcherColumns))
        let row = Int((1 - y / (1 - topHeight)) * CGFloat(launcherRows))
        return min(row, launcherRows - 1) * launcherColumns + min(column, launcherColumns - 1)
    }

    /// The screen area with two fingers at opposite corners, the middle area standing for the whole screen.
    /// Nil when the area is narrower than a quarter of the width or shorter than a third of the height.
    static func placement(_ a: Touch, _ b: Touch) -> CGRect? {
        // Edges are magnetic: a finger one step away counts as touching, because a sliver of a gap is never wanted.
        func line(_ fraction: CGFloat, of count: CGFloat) -> CGFloat {
            let line = (fraction * count).rounded()
            return line <= 1 ? 0 : line >= count - 1 ? count : line
        }
        func column(_ x: CGFloat) -> CGFloat { line((x - edgeWidth) / (1 - 2 * edgeWidth), of: gridColumns) }
        func row(_ y: CGFloat) -> CGFloat { line(1 - y / (1 - topHeight), of: gridRows) }
        let left = min(column(a.x), column(b.x)), top = min(row(a.y), row(b.y))
        let columns = abs(column(a.x) - column(b.x)), rows = abs(row(a.y) - row(b.y))
        guard columns >= 3, rows >= 2 else { return nil }
        return CGRect(x: left / gridColumns, y: top / gridRows,
                      width: columns / gridColumns, height: rows / gridRows)
    }
}

enum Action: Equatable {
    case adjustVolume(CGFloat), adjustBrightness(CGFloat), media(MediaButton), seek(Int), snap(Snap)
    case toggleMicrophone, toggleLauncher, launch(Int)
}

/// Follows one finger from landing to lift. The zone it lands in stays active until it lifts.
/// In the middle, a second finger that joins before the first has moved places the window between them.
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
        var lastTime: Double
        var partnerStart: Touch?
        var partner: Touch?
    }
    private var stroke: Stroke?
    private var waitsForAllFingersUp = false
    private(set) var isLauncherOpen = false

    var zone: Zone? { stroke?.zone }

    /// The snap that lifting the finger now would perform.
    var pendingSnap: Snap? {
        guard !isLauncherOpen, let stroke, stroke.zone == .window else { return nil }
        if let partner = stroke.partner {
            return isTap(stroke, at: stroke.lastTime) ? nil : Zone.placement(stroke.last, partner).map(Snap.place)
        }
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
                                fingers: touches.count, lastTime: time)
            }
            return nil
        }
        let partner = current.partner.flatMap { partner in touches.first { $0.id == partner.id } }
        // A placement ends when either finger lifts, but the fingers of a tap may lift one at a time.
        let placementEnded = current.partner != nil && partner == nil && !isTap(current, at: time)
        guard let touch = touches.first(where: { $0.id == current.start.id }), !placementEnded else {
            let action = liftAction(current, at: time)
            stroke = nil
            if action == .toggleLauncher || current.partner != nil {
                waitsForAllFingersUp = !touches.isEmpty // the other finger must not start a new gesture
            }
            if action == .toggleLauncher {
                isLauncherOpen.toggle()
            } else if case .launch = action {
                isLauncherOpen = false
            }
            return action
        }
        let dy = touch.y - current.last.y
        current.travel = max(current.travel, distance(current.start, touch))
        current.last = touch
        current.lastTime = time
        current.partner = partner
        if let partner, let start = current.partnerStart {
            current.travel = max(current.travel, distance(start, partner))
        } else if current.zone == .window, !isLauncherOpen, current.travel < Self.tapDistance {
            current.partner = touches.first { $0.id != touch.id }
            current.partnerStart = current.partner
        }
        current.fingers = max(current.fingers, touches.count)
        // A resting finger jitters, which must not change a level or unmute the Mac.
        if abs(touch.y - current.start.y) >= Self.slideDistance { current.isSliding = true }
        stroke = current
        switch current.zone {
        case .volume: return current.isSliding ? .adjustVolume(dy) : nil
        case .brightness: return current.isSliding ? .adjustBrightness(dy) : nil
        case .media, .microphone, .window: return nil
        }
    }

    private func distance(_ a: Touch, _ b: Touch) -> CGFloat {
        hypot((a.x - b.x) * Self.aspectRatio, a.y - b.y)
    }

    private func isTap(_ stroke: Stroke, at time: Double) -> Bool {
        stroke.travel < Self.tapDistance && time - stroke.startTime < Self.tapDuration
    }

    private func liftAction(_ stroke: Stroke, at time: Double) -> Action? {
        let isTap = isTap(stroke, at: time)
        switch stroke.zone {
        case .media(let button): return isTap ? .media(button) : pendingSeek.map(Action.seek)
        case .microphone: return isTap ? .toggleMicrophone : nil
        case .window:
            if isTap, stroke.fingers == 2 { return .toggleLauncher }
            return isLauncherOpen ? selectedApp.map(Action.launch) : pendingSnap.map(Action.snap)
        case .volume, .brightness: return nil
        }
    }
}
