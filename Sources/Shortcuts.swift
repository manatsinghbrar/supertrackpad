import Foundation

/// The user's shortcuts, through Apple's `shortcuts` command.
enum Shortcuts {
    private static let command = URL(fileURLWithPath: "/usr/bin/shortcuts")

    /// Shortcuts in the named folder; empty if there is no such folder. Blocks, so call it off the main thread.
    static func inFolder(_ name: String) -> [ShortcutEntry] {
        // For a folder that does not exist, `shortcuts list` returns every shortcut, so look the folder up first.
        guard let folders = list(["--folders"]),
              let folder = ShortcutEntry.parse(folders).first(where: { $0.name == name }),
              let shortcuts = list(["--folder-name", folder.id]) else { return [] }
        return ShortcutEntry.parse(shortcuts)
    }

    static func run(id: String) {
        let process = Process()
        process.executableURL = command
        process.arguments = ["run", id]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { process in
            if process.terminationStatus != 0 { log.error("Shortcut failed or was cancelled: \(process.terminationStatus)") }
        }
        do { try process.run() } catch { log.error("Starting shortcut failed: \(error.localizedDescription)") }
    }

    private static func list(_ arguments: [String]) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = command
        process.arguments = ["list", "--show-identifiers"] + arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            log.error("Listing shortcuts failed: \(error.localizedDescription)")
            return nil
        }
        // The launcher waits for this, so a stuck command must not hold it up.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if process.isRunning { process.terminate() } }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            log.error("Listing shortcuts failed: \(process.terminationStatus)")
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
