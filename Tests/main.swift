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
expect(run([(0.4, 0.9)]) == [.media(.playPause)], "tap play/pause")
expect(run([(0.6, 0.9)]) == [.media(.next)], "tap next")
expect(run([(0.8, 0.9)]) == [.toggleMicrophone], "tap microphone")
expect(run([(0.8, 0.9), (0.5, 0.9)]) == [], "sliding from the microphone does nothing")
expect(Zone.at(x: 0.9, y: 0.9) == .microphone, "the microphone reaches the volume strip")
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

// Placement: two fingers mark opposite corners of the window.
func place(_ frames: [[Touch]], step: Double = 0.2) -> (pending: Snap?, actions: [Action], tracker: GestureTracker) {
    var tracker = GestureTracker()
    var pending: Snap?
    var actions: [Action] = []
    for (index, touches) in frames.enumerated() {
        if let action = tracker.update(touches, at: Double(index) * step) { actions.append(action) }
        if !touches.isEmpty { pending = tracker.pendingSnap ?? pending }
    }
    return (pending, actions, tracker)
}
func at(_ id: Int32, _ x: CGFloat, _ y: CGFloat) -> Touch { Touch(id: id, x: x, y: y) }
let near = [at(1, 0.45, 0.4), at(2, 0.55, 0.4)]
let topLeft = [at(1, 0.1, 0.74), at(2, 0.5, 0.37)] // corners of the top-left quarter
let quarter = Snap.place(CGRect(x: 0, y: 0, width: 0.5, height: 0.5))

let drawn = place([[near[0]], near, topLeft, []])
expect(drawn.pending == quarter && drawn.actions == [.snap(quarter)], "spreading two fingers places the window")
expect(place([[near[0]], near, topLeft, [topLeft[0]], [at(1, 0.6, 0.4)], []]).actions == [.snap(quarter)],
       "the second finger lifting first places once, and the first does not start a swipe")
expect(place([[near[0]], near, topLeft, [topLeft[1]], [at(2, 0.9, 0.4)], []]).actions == [.snap(quarter)],
       "the first finger lifting first places once")
expect(place([[near[0]], near, topLeft, near, []]).actions == [], "pinching back together cancels")
expect(place([topLeft, topLeft, topLeft, topLeft, topLeft, []]).actions == [.snap(quarter)] , "holding still also places")
expect(place([topLeft, topLeft, []], step: 0.1).actions == [.toggleLauncher], "a quick spread tap still opens the launcher")
expect(place([[near[0]], near, [near[0]], []], step: 0.05).actions == [.toggleLauncher], "either finger may lift first in a tap")
expect(place([[at(1, 0.5, 0.4)], [at(1, 0.2, 0.4)], [at(1, 0.2, 0.4), at(2, 0.8, 0.1)], []]).actions == [.snap(.left)],
       "a finger that joins a swipe is ignored")
expect(Zone.placement(at(1, 0, 0), at(2, 1, 1)) == CGRect(x: 0, y: 0, width: 1, height: 1), "corners reach the screen edges")
expect(Zone.placement(at(1, 0.5, 0.37), at(2, 0.9, 0)) == CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5), "bottom-right quarter")
expect(Zone.placement(at(1, 0.17, 0.62), at(2, 0.83, 0.12)) == CGRect(x: 0, y: 0, width: 1, height: 1), "edges are magnetic")
expect(Zone.placement(at(1, 0.24, 0.49), at(2, 0.76, 0.25)) == CGRect(x: 2.0 / 12, y: 2.0 / 6, width: 8.0 / 12, height: 2.0 / 6),
       "two steps from an edge is left alone")
expect(Zone.placement(at(1, 0.4, 0.7), at(2, 0.5, 0.1)) == nil, "too narrow is not a placement")

let half = SnapRecord(snap: .left, original: CGRect(x: 90, y: 90, width: 500, height: 400),
                      snapped: CGRect(x: 0, y: 25, width: 720, height: 875))
expect(half.isInPlace(CGRect(x: 0, y: 25, width: 714, height: 870)), "a rounded size still counts as snapped")
expect(!half.isInPlace(CGRect(x: 40, y: 25, width: 720, height: 875)), "a moved window is no longer snapped")
expect(!half.isInPlace(CGRect(x: 0, y: 25, width: 600, height: 875)), "a resized window is no longer snapped")

let idA = "0D1F2A3B-0000-4000-8000-00000000000A", idB = "0D1F2A3B-0000-4000-8000-00000000000B"
expect(ShortcutEntry.parse("Focus (work) (\(idA))\n--help (\(idB))\n")
        == [ShortcutEntry(name: "Focus (work)", id: idA), ShortcutEntry(name: "--help", id: idB)], "shortcut names keep brackets")
expect(ShortcutEntry.parse("").isEmpty && ShortcutEntry.parse("Error (not an id)\nplain").isEmpty, "other lines are not shortcuts")
print("Tests passed")
