import Foundation

nonisolated enum MarkdownKind: Hashable, Sendable {
    case heading(Int)
    case bold, italic, code, link, quote, syntax
}

/// A styled range of a note's raw text, in UTF-16 units like all text views use.
nonisolated struct MarkdownSpan: Hashable, Sendable {
    let range: NSRange
    let kind: MarkdownKind
}

/// Finds structure in raw Markdown: what to style while editing, and what the preview needs rewritten.
nonisolated enum MarkdownSource {
    private static let inlineCode = regex("`[^`\\n]+`")
    private static let heading = regex("^(#{1,6}[ \\t]+).*$")
    private static let quote = regex("^>.*$")
    private static let listMarker = regex("^[ \\t]*([-*+]|\\d+[.)])(?=[ \\t])")
    private static let bold = regex(#"\*\*(?!\s)[^\n]+?(?<!\s)\*\*|__(?!\s)[^\n]+?(?<!\s)__"#)
    private static let italic = regex(
        #"(?<![*\\])\*(?![\s*])[^*\n]+?(?<![\s*\\])\*(?!\*)|(?<![\w_])_(?![\s_])[^_\n]+?(?<![\s_])_(?![\w_])"#
    )
    private static let link = regex(#"!?\[[^\]\n]*\]\([^)\n]*\)"#)
    /// A wiki link or an `![[embed]]`, which the preview shows as a link too.
    private static let wikiLink = regex(#"!?\[\[([^\]\n]+)\]\]"#)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        } catch {
            preconditionFailure("Invalid pattern \(pattern): \(error)")
        }
    }

    /// The note as the preview should parse it: without YAML front matter, and with `[[wiki links]]`,
    /// which Markdown does not know, as links named by their label.
    static func renderable(_ content: String) -> String {
        var body = content
        if let front = blocks(in: content as NSString).frontMatter {
            body = (content as NSString).substring(from: front.upperBound)
            if let newline = body.first, newline.isNewline { body.removeFirst() }
        }
        let text = body as NSString
        let literal = literalRanges(in: text)
        let result = NSMutableString(string: body)
        for match in matches(wikiLink, in: text).reversed() where !literal.covers(match.range.location) {
            let inner = text.substring(with: match.range(at: 1))
            let target = inner.prefix { $0 != "|" && $0 != "#" }
            let link = "[\(label(of: inner))](\(NoteLinks.wikiURI(String(target).trimmed)))"
            result.replaceCharacters(in: match.range, with: link)
        }
        return result as String
    }

    private static func label(of inner: String) -> String {
        let parts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        if parts.count == 2, !parts[1].trimmed.isEmpty { return parts[1].trimmed }
        var name = String(parts[0].prefix { $0 != "#" }).lastPathName.trimmed
        if name.hasSuffix(".md") { name.removeLast(3) }
        // `[[#Heading]]` links within the note: show the heading.
        return name.isEmpty ? String(parts[0].trimmed.drop { $0 == "#" }).trimmed : name
    }

    /// Ranges to style while editing raw Markdown, so its structure shows without a preview.
    static func spans(in content: String) -> [MarkdownSpan] {
        let text = content as NSString
        let blocks = blocks(in: text)
        var spans = blocks.fences.map { MarkdownSpan(range: $0, kind: .code) }
        if let front = blocks.frontMatter { spans.append(MarkdownSpan(range: front, kind: .syntax)) }

        let inline = inlineCodeRanges(in: text, outside: blocks.all)
        spans += inline.map { MarkdownSpan(range: $0, kind: .code) }
        let literal = Ranges(blocks.all + inline)

        func found(_ regex: NSRegularExpression) -> [NSTextCheckingResult] {
            matches(regex, in: text).filter { !literal.covers($0.range.location) }
        }
        for match in found(heading) {
            let marker = match.range(at: 1)
            let level = text.substring(with: marker).count { $0 == "#" }
            spans.append(MarkdownSpan(range: match.range, kind: .heading(level)))
            spans.append(MarkdownSpan(range: marker, kind: .syntax))
        }
        spans += found(quote).map { MarkdownSpan(range: $0.range, kind: .quote) }
        spans += found(listMarker).map { MarkdownSpan(range: $0.range(at: 1), kind: .syntax) }
        spans += found(bold).map { MarkdownSpan(range: $0.range, kind: .bold) }
        spans += found(italic).map { MarkdownSpan(range: $0.range, kind: .italic) }
        spans += (found(link) + found(wikiLink)).map { MarkdownSpan(range: $0.range, kind: .link) }
        return spans
    }

    private static func matches(_ regex: NSRegularExpression, in text: NSString) -> [NSTextCheckingResult] {
        regex.matches(in: text as String, range: NSRange(location: 0, length: text.length))
    }

    /// Where Markdown is literal text: front matter, fenced code and inline code.
    private static func literalRanges(in text: NSString) -> Ranges {
        let blocks = blocks(in: text).all
        return Ranges(blocks + inlineCodeRanges(in: text, outside: blocks))
    }

    private static func inlineCodeRanges(in text: NSString, outside blocks: [NSRange]) -> [NSRange] {
        let blocks = Ranges(blocks)
        return matches(inlineCode, in: text).map(\.range).filter { !blocks.covers($0.location) }
    }

    private struct Blocks {
        var frontMatter: NSRange?
        var fences: [NSRange] = []

        var all: [NSRange] { (frontMatter.map { [$0] } ?? []) + fences }
    }

    /// Reads line by line, since a regular expression over a long block can exhaust its stack.
    private static func blocks(in text: NSString) -> Blocks {
        var blocks = Blocks()
        var frontMatterIsOpen = false
        var fence: (start: Int, mark: String)?
        var start = 0
        while start < text.length {
            var next = 0
            var end = 0
            text.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: start, length: 0))
            // Longer lines cannot open or close a block that matters here.
            let line = text.substring(with: NSRange(location: start, length: min(end - start, 200)))
            let bare = line.replacing(/[ \t]+$/, with: "")
            if start == 0, bare == "---" {
                frontMatterIsOpen = true
            } else if frontMatterIsOpen, bare == "---" {
                blocks.frontMatter = NSRange(location: 0, length: end)
                frontMatterIsOpen = false
                // Fences seen so far were part of the front matter.
                blocks.fences = []
                fence = nil
            } else if let open = fence {
                if bare == open.mark {
                    blocks.fences.append(NSRange(location: open.start, length: end - open.start))
                    fence = nil
                }
            } else if line.hasPrefix("```") || line.hasPrefix("~~~") {
                fence = (start, String(line.prefix(3)))
            }
            start = next
        }
        if let open = fence {
            blocks.fences.append(NSRange(location: open.start, length: text.length - open.start))
        }
        return blocks
    }
}

/// Sorted, separate ranges with a fast membership test.
nonisolated private struct Ranges {
    private let sorted: [NSRange]

    init(_ ranges: [NSRange]) {
        sorted = ranges.sorted { $0.location < $1.location }
    }

    func covers(_ index: Int) -> Bool {
        var low = 0
        var high = sorted.count
        while low < high {
            let middle = (low + high) / 2
            if sorted[middle].upperBound <= index { low = middle + 1 } else { high = middle }
        }
        return low < sorted.count && sorted[low].contains(index)
    }
}
