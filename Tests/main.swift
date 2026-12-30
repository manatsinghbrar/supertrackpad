import CoreGraphics

func expect(_ condition: Bool, _ name: String) {
    guard condition else { fatalError("FAILED: \(name)") }
}

/// Moves one finger through the points, lifts it, and returns every action.
func run(_ points: [(CGFloat, CGFloat)], step: Double = 0.05) -> [Action] {
    var tracker = GestureTracker()
    var time = 0.0
    var actions: [Action] = []
    for (x, y) in points {
        if let action = tracker.update([Touch(id: 1, x: x, y: y)], at: time) { actions.append(action) }
        time += step
    }
    if let action = tracker.update([], at: time) { actions.append(action) }
    expect(tracker.zone == nil, "zone clears on lift")
    return actions
}

expect(run([(0.5, 0.4), (0.2, 0.4)]) == [.snap(.left)], "swipe left")
expect(run([(0.5, 0.4), (0.8, 0.4)]) == [.snap(.right)], "swipe right")
expect(run([(0.5, 0.2), (0.5, 0.6)]) == [.snap(.maximize)], "swipe up")
expect(run([(0.5, 0.6), (0.5, 0.2)]) == [.snap(.minimize)], "swipe down")
expect(run([(0.5, 0.4), (0.52, 0.42)]) == [], "small movement does nothing")
expect(run([(0.5, 0.4), (0.2, 0.4), (0.5, 0.4)]) == [], "returning cancels a snap")

expect(run([(0.2, 0.9)]) == [.media(.previous)], "tap previous")
expect(run([(0.5, 0.9)]) == [.media(.playPause)], "tap play/pause")
expect(run([(0.8, 0.9)]) == [.media(.next)], "tap next")
expect(run([(0.5, 0.9), (0.5, 0.9)], step: 0.4) == [], "long press is not a tap")
expect(run([(0.5, 0.9), (0.5, 0.5), (0.5, 0.9)]) == [], "slide is not a tap")
expect(run([(0.3, 0.9), (0.6, 0.9)]) == [.seek(30)], "slide right seeks forward")
expect(run([(0.6, 0.9), (0.3, 0.9)]) == [.seek(-30)], "slide left seeks back")
expect(run([(0.3, 0.9), (0.6, 0.9), (0.3, 0.9)]) == [], "returning cancels a seek")

expect(run([(0.95, 0.25), (0.95, 0.75)]) == [.adjustVolume(0.5)], "slide volume")
expect(run([(0.05, 0.75), (0.05, 0.25)]) == [.adjustBrightness(-0.5)], "slide brightness")
expect(run([(0.95, 0.25), (0.5, 0.75)]) == [.adjustVolume(0.5)], "zone stays locked when finger drifts")
expect(run([(0.95, 0.5), (0.95, 0.51), (0.95, 0.5)]) == [], "a resting finger does not change volume")
expect(run([(0.05, 0.5), (0.3, 0.51)]) == [], "sideways drift does not change brightness")
expect(run([(0.95, 0.25), (0.95, 0.75), (0.95, 0.25)]) == [.adjustVolume(0.5), .adjustVolume(-0.5)], "sliding back still counts")
expect(Zone.at(x: 1, y: 1) == .volume && Zone.at(x: 0, y: 1) == .brightness, "corners belong to the edges")

var tracker = GestureTracker()
_ = tracker.update([Touch(id: 1, x: 0.95, y: 0.5)], at: 0)
let second = tracker.update([Touch(id: 2, x: 0.5, y: 0.1), Touch(id: 1, x: 0.95, y: 0.75)], at: 0.1)
expect(second == .adjustVolume(0.25), "a second finger is ignored")

// Launcher: a two-finger tap opens it, and the slower second finger must not pick an app.
var deck = GestureTracker()
let one = Touch(id: 1, x: 0.45, y: 0.4), two = Touch(id: 2, x: 0.55, y: 0.4)
func twoFingerTap(at time: Double) -> [Action?] {
    [deck.update([one], at: time), deck.update([one, two], at: time + 0.05),
     deck.update([two], at: time + 0.1), deck.update([two], at: time + 0.15), deck.update([], at: time + 0.2)]
}
expect(twoFingerTap(at: 0) == [nil, nil, .toggleLauncher, nil, nil] && deck.isLauncherOpen, "two-finger tap opens launcher")
expect(twoFingerTap(at: 1) == [nil, nil, .toggleLauncher, nil, nil] && !deck.isLauncherOpen, "second tap closes it")
_ = twoFingerTap(at: 2)
_ = deck.update([Touch(id: 3, x: 0.5, y: 0.3)], at: 3)
_ = deck.update([Touch(id: 3, x: 0.8, y: 0.1)], at: 4)
expect(deck.selectedApp == 5 && deck.pendingSnap == nil, "sliding selects a tile, not a snap")
expect(deck.update([], at: 4.1) == .launch(5) && !deck.isLauncherOpen, "lifting launches and closes")
_ = twoFingerTap(at: 5)
_ = deck.update([Touch(id: 4, x: 0.5, y: 0.3)], at: 6)
_ = deck.update([Touch(id: 4, x: 0.5, y: 0.9)], at: 7)
expect(deck.update([], at: 7.1) == nil && deck.isLauncherOpen, "lifting outside the grid launches nothing")
expect(Zone.launcherIndex(x: 0.11, y: 0.73) == 0 && Zone.launcherIndex(x: 0.89, y: 0) == 5, "tile order")

let half = SnapRecord(snap: .left, original: CGRect(x: 90, y: 90, width: 500, height: 400),
                      snapped: CGRect(x: 0, y: 25, width: 720, height: 875))
expect(half.isInPlace(CGRect(x: 0, y: 25, width: 714, height: 870)), "a rounded size still counts as snapped")
expect(!half.isInPlace(CGRect(x: 40, y: 25, width: 720, height: 875)), "a moved window is no longer snapped")
expect(!half.isInPlace(CGRect(x: 0, y: 25, width: 600, height: 875)), "a resized window is no longer snapped")
print("Gesture tests passed")
