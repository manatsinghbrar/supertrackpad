import CoreGraphics

/// What a snap did to a window, so repeating that snap can put the window back.
struct SnapRecord {
    let snap: Snap
    let original: CGRect
    let snapped: CGRect

    /// False once the user has moved or resized the window. Apps may round their size, so a small difference is fine.
    func isInPlace(_ frame: CGRect) -> Bool {
        let tolerance: CGFloat = 10
        return abs(frame.minX - snapped.minX) <= tolerance && abs(frame.minY - snapped.minY) <= tolerance
            && abs(frame.width - snapped.width) <= tolerance && abs(frame.height - snapped.height) <= tolerance
    }
}
