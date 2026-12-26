import Foundation

/// Vault-relative paths, always separated by `/`.
nonisolated extension String {
    /// The folder part, empty at the vault root.
    var parentPath: String {
        lastIndex(of: "/").map { String(self[..<$0]) } ?? ""
    }

    var lastPathName: String {
        lastIndex(of: "/").map { String(self[index(after: $0)...]) } ?? self
    }

    /// This folder joined with `name`; the empty folder is the vault root.
    func appendingPath(_ name: String) -> String {
        isEmpty ? name : "\(self)/\(name)"
    }

    /// Whether the app opens the file: Markdown and plain text.
    var isTextFileName: Bool {
        let name = lowercased()
        return [".md", ".markdown", ".txt"].contains(where: name.hasSuffix)
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
