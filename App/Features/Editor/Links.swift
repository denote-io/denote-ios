import Foundation

/// Where a tapped link leads.
nonisolated enum LinkTarget: Equatable {
    /// A note in the same vault, by its vault-relative path.
    case note(String)
    /// A note link that names no note in the vault.
    case missing(String)
    /// Anything with a scheme, opened by another app.
    case external(String)
    /// A link within the open note, such as `#heading`.
    case ignored
}

/// Links inside a vault. Rendered notes carry them as `denote-note:` (wiki links, by name)
/// and `denote-path:` (relative links, by path) so that any text survives as a URL.
nonisolated enum NoteLinks {
    private static let wikiScheme = "denote-note:"
    private static let pathScheme = "denote-path:"
    private static let noteExtension = ".md"

    static func wikiURI(_ target: String) -> String { wikiScheme + encode(target) }

    /// The URL a rendered link points to, or nil when it cannot be one.
    static func url(for destination: String) -> URL? {
        let isRelative = !destination.hasPrefix(wikiScheme) && !isExternal(destination)
        return URL(string: isRelative ? pathScheme + encode(destination) : destination)
    }

    /// Whether `uri` leaves the app: it has a scheme that is not one of ours.
    static func isExternal(_ uri: String) -> Bool {
        !uri.hasPrefix(wikiScheme) && !uri.hasPrefix(pathScheme)
            && uri.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) != nil
    }

    /// Resolves a tapped `uri` in the note at `from` against the vault's `notes`.
    /// Wiki links match a path or, like Obsidian, a note name in any folder, preferring the folder of
    /// `from`. Other links without a scheme are relative to that folder, or to the vault with a leading `/`.
    static func resolve(_ uri: String, from: String, notes: [String]) -> LinkTarget {
        if uri.hasPrefix(wikiScheme) {
            let name = decode(String(uri.dropFirst(wikiScheme.count))).trimmed
            let target = String(name.drop { $0 == "/" })
            if target.isEmpty { return .ignored }
            return find(target, from: from, notes: notes).map { note($0, from: from) } ?? .missing(target)
        }
        if isExternal(uri) { return .external(uri) }

        let link = uri.hasPrefix(pathScheme) ? decode(String(uri.dropFirst(pathScheme.count))) : uri
        let path = decode(String(link.prefix { $0 != "#" && $0 != "?" }))
        if path.trimmed.isEmpty { return .ignored }
        guard let resolved = normalize(folder: path.hasPrefix("/") ? "" : from.parentPath, path: path) else {
            return .missing(path)
        }
        guard let match = [resolved, resolved + noteExtension].first(where: notes.contains) else {
            return .missing(path)
        }
        return note(match, from: from)
    }

    private static func note(_ path: String, from: String) -> LinkTarget {
        path == from ? .ignored : .note(path)
    }

    private static func find(_ target: String, from: String, notes: [String]) -> String? {
        func key(_ path: String) -> String {
            let path = path.lowercased()
            return path.hasSuffix(noteExtension) ? String(path.dropLast(noteExtension.count)) : path
        }
        /// Notes beside the open one come first, then the ones closest to the vault root.
        func rank(_ path: String) -> (Int, Int) {
            (path.parentPath == from.parentPath ? 0 : 1, path.count { $0 == "/" })
        }
        let wanted = key(target)
        return notes
            .filter { key($0) == wanted || key($0).hasSuffix("/" + wanted) }
            .min { rank($0) < rank($1) }
    }

    /// Joins `path` to `folder`, resolving `.` and `..`. Nil when it leaves the vault.
    private static func normalize(folder: String, path: String) -> String? {
        var parts: [Substring] = []
        for part in "\(folder)/\(path)".split(separator: "/") where part != "." {
            if part != ".." {
                parts.append(part)
            } else if parts.popLast() == nil {
                return nil
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    private static func encode(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? text
    }

    private static func decode(_ text: String) -> String { text.removingPercentEncoding ?? text }
}

/// Remembers whether to ask before a link leaves the app.
protocol LinkMemory: AnyObject {
    var askBeforeOpening: Bool { get set }
}

final class LinkPreferences: LinkMemory {
    private static let openDirectly = "links.open-directly"

    var askBeforeOpening: Bool {
        get { !UserDefaults.standard.bool(forKey: Self.openDirectly) }
        set { UserDefaults.standard.set(!newValue, forKey: Self.openDirectly) }
    }
}
