import AppKit
import SwiftUI

final class OverlayModel: ObservableObject {
    @Published var touches: [Touch] = []
    @Published var zone: Zone?
    @Published var snap: Snap?
    @Published var seek: Int?
    @Published var volume: CGFloat?
    @Published var isMuted = false
    @Published var isMicMuted: Bool? // nil when the microphone cannot be muted
    @Published var brightness: CGFloat?
    @Published var launcherTiles: [LauncherTile]? // nil while the launcher is closed
    @Published var selectedApp: Int?
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    private let gap: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let edge = size.width * Zone.edgeWidth
            let top = size.height * Zone.topHeight
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    level(model.brightness, icon: "sun.max.fill", active: model.zone == .brightness)
                        .frame(width: edge)
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            if let seek = model.seek { seekTile(seek) } else {
                                ForEach(MediaButton.allCases, id: \.self, content: mediaButton)
                                microphoneButton
                            }
                        }
                        .frame(height: top)
                        if let tiles = model.launcherTiles { launcher(tiles) } else { windowArea }
                    }
                    level(model.volume, icon: model.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", active: model.zone == .volume)
                        .frame(width: edge)
                }
                ForEach(model.touches, id: \.id) { touch in
                    Circle()
                        .fill(.white.opacity(0.85))
                        .frame(width: 22, height: 22)
                        .shadow(color: .black.opacity(0.5), radius: 4)
                        .position(x: touch.x * size.width, y: (1 - touch.y) * size.height)
                }
            }
        }
        .padding(gap)
        .foregroundStyle(.white)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.25)))
    }

    private func tile(active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 14).fill(.white.opacity(active ? 0.28 : 0.09))
    }

    private func level(_ value: CGFloat?, icon: String, active: Bool) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                tile(active: active)
                Rectangle()
                    .fill(.white.opacity(active ? 0.55 : 0.3))
                    .frame(height: proxy.size.height * (value ?? 0))
                VStack {
                    Text(value.map { "\(Int(($0 * 100).rounded()))%" } ?? "N/A")
                        .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Spacer()
                    Image(systemName: icon).font(.system(size: 18))
                }
                .shadow(color: .black.opacity(0.8), radius: 2)
                .padding(.vertical, 12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .padding(gap / 2)
    }

    private func mediaButton(_ button: MediaButton) -> some View {
        let icons: [MediaButton: String] = [
            .previous: "backward.fill", .playPause: "playpause.fill", .next: "forward.fill",
        ]
        return tile(active: model.zone == .media(button))
            .overlay(Image(systemName: icons[button] ?? "").font(.system(size: 20)))
            .padding(gap / 2)
    }

    private var microphoneButton: some View {
        tile(active: model.zone == .microphone)
            .overlay {
                if model.isMicMuted == true { RoundedRectangle(cornerRadius: 14).fill(.red.opacity(0.75)) }
            }
            .overlay {
                VStack(spacing: 4) {
                    Image(systemName: model.isMicMuted == true ? "mic.slash.fill" : "mic.fill").font(.system(size: 20))
                    Text(model.isMicMuted.map { $0 ? "Muted" : "Mic on" } ?? "N/A").font(.system(size: 11, weight: .medium))
                }
            }
            .padding(gap / 2)
    }

    private func seekTile(_ seconds: Int) -> some View {
        tile(active: true)
            .overlay {
                Label("\(abs(seconds)) s", systemImage: seconds < 0 ? "gobackward" : "goforward")
                    .font(.system(size: 18, weight: .semibold)).monospacedDigit()
            }
            .padding(gap / 2)
    }

    private func launcher(_ tiles: [LauncherTile]) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<Zone.launcherRows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<Zone.launcherColumns, id: \.self) { column in
                        launcherTile(tiles, index: row * Zone.launcherColumns + column)
                    }
                }
            }
        }
    }

    private func launcherTile(_ tiles: [LauncherTile], index: Int) -> some View {
        tile(active: tiles.indices.contains(index) && model.selectedApp == index)
            .overlay {
                if tiles.indices.contains(index) {
                    VStack(spacing: 4) {
                        Image(nsImage: tiles[index].icon).resizable().frame(width: 48, height: 48)
                        Text(tiles[index].name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(gap / 2)
    }

    private var windowArea: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                tile(active: false)
                if let snap = model.snap {
                    let size = proxy.size
                    // Minimize has no area: show a bar at the bottom.
                    let area = snap.area ?? CGRect(x: 0, y: 1 - 14 / size.height, width: 1, height: 14 / size.height)
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.accentColor.opacity(0.7))
                        .frame(width: area.width * size.width, height: area.height * size.height)
                        .offset(x: area.minX * size.width, y: area.minY * size.height)
                }
                VStack(spacing: 4) {
                    Text(caption).font(.system(size: 14, weight: .medium))
                    if model.snap == nil {
                        Text("Spread two fingers to place it").font(.system(size: 12)).opacity(0.75)
                        Text("Two-finger tap for apps and shortcuts").font(.system(size: 12)).opacity(0.75)
                    }
                }
                    .shadow(color: .black.opacity(0.8), radius: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(gap / 2)
    }

    private var caption: String {
        switch model.snap {
        case .left: return "Left half"
        case .right: return "Right half"
        case .maximize: return "Maximize"
        case .minimize: return "Minimize"
        case .place: return "Place window"
        case nil: return "Swipe to move window"
        }
    }
}

/// Floats above everything without taking focus or clicks.
final class OverlayPanel: NSPanel {
    init(model: OverlayModel) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = NSHostingView(rootView: OverlayView(model: model))
    }

    func show() {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? .main
        else { return }
        let area = screen.visibleFrame
        let width = (screen.frame.width / 3).rounded()
        let height = (width / GestureTracker.aspectRatio).rounded()
        setFrame(CGRect(x: area.midX - width / 2, y: area.minY + 16, width: width, height: height), display: true)
        orderFrontRegardless()
    }
}
