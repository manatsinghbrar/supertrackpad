import AppKit

struct LauncherTile {
    private enum Target { case app(URL), shortcut(id: String) }
    private static let shortcutFolder = "SuperTrackpad"

    let name: String
    let icon: NSImage
    private let target: Target

    /// Shortcuts from the user's SuperTrackpad folder, then Dock apps in the tiles that are left.
    /// Calls back on the main thread.
    static func load(_ completion: @escaping ([LauncherTile]) -> Void) {
        DispatchQueue.global(qos: .userInteractive).async {
            let shortcuts = Shortcuts.inFolder(shortcutFolder)
            DispatchQueue.main.async {
                let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Shortcuts.app")
                let tiles = shortcuts.map { LauncherTile(name: $0.name, icon: icon, target: .shortcut(id: $0.id)) }
                completion(Array((tiles + fromDock()).prefix(Zone.launcherColumns * Zone.launcherRows)))
            }
        }
    }

    /// The first apps in the user's Dock, so rearranging the Dock chooses the favourites.
    private static func fromDock() -> [LauncherTile] {
        let items = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
        let urls = items.compactMap { item -> URL? in
            guard let tile = item["tile-data"] as? [String: Any], let file = tile["file-data"] as? [String: Any],
                  let string = file["_CFURLString"] as? String, let url = URL(string: string),
                  url.isFileURL, url.pathExtension == "app", FileManager.default.fileExists(atPath: url.path)
            else { return nil }
            return url
        }
        return urls.prefix(Zone.launcherColumns * Zone.launcherRows).map { url in
            let name = FileManager.default.displayName(atPath: url.path)
            return LauncherTile(name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                                icon: NSWorkspace.shared.icon(forFile: url.path), target: .app(url))
        }
    }

    func open() {
        switch target {
        case .shortcut(let id): Shortcuts.run(id: id)
        case .app(let url):
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error { log.error("Opening app failed: \(error.localizedDescription)") }
            }
        }
    }
}
