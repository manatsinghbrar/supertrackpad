import Foundation

/// One line of `shortcuts list --show-identifiers`: "Name (UUID)".
struct ShortcutEntry: Equatable {
    let name: String
    let id: String

    static func parse(_ output: String) -> [ShortcutEntry] {
        output.split(separator: "\n").compactMap { line in
            guard line.hasSuffix(")"), let open = line.range(of: " (", options: .backwards) else { return nil }
            let id = String(line[open.upperBound...].dropLast())
            guard UUID(uuidString: id) != nil else { return nil }
            return ShortcutEntry(name: String(line[..<open.lowerBound]), id: id)
        }
    }
}
