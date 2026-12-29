import AppKit

struct LauncherApp {
    let name: String
    let icon: NSImage
    let url: URL

    /// The first apps in the user's Dock, so rearranging the Dock chooses the favourites.
    static func fromDock() -> [LauncherApp] {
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
            return LauncherApp(name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                               icon: NSWorkspace.shared.icon(forFile: url.path), url: url)
        }
    }

    func open() {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { log.error("Opening app failed: \(error.localizedDescription)") }
        }
    }
}
