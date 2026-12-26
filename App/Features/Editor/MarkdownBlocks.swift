import Foundation
import Markdown
import SwiftUI

/// A note parsed into what the preview draws.
nonisolated indirect enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, AttributedString)
    case paragraph(AttributedString)
    case code(String)
    case quote([MarkdownBlock])
    case list([Item])
    case table(header: [AttributedString], rows: [[AttributedString]])
    case rule

    nonisolated struct Item: Equatable, Sendable {
        nonisolated enum Marker: Equatable, Sendable {
            case bullet
            case number(Int)
            case task(done: Bool)
        }

        let marker: Marker
        let blocks: [MarkdownBlock]
    }

    /// Parses a note off the main thread.
    @concurrent
    static func parse(note: String) async -> [MarkdownBlock] {
        blocks(in: Document(parsing: MarkdownSource.renderable(note)))
    }

    private static func blocks(in parent: any Markup) -> [MarkdownBlock] {
        parent.children.flatMap(block)
    }

    private static func block(_ markup: any Markup) -> [MarkdownBlock] {
        switch markup {
        case let heading as Heading:
            return [.heading(level: heading.level, InlineText.text(of: heading))]
        case let paragraph as Paragraph:
            return [.paragraph(InlineText.text(of: paragraph))]
        case let code as CodeBlock:
            return [.code(code.code.trimmingCharacters(in: .newlines))]
        case let quote as BlockQuote:
            return [.quote(blocks(in: quote))]
        case let list as UnorderedList:
            return [.list(list.listItems.map { item($0, marker: .bullet) })]
        case let list as OrderedList:
            return [.list(list.listItems.enumerated().map { offset, entry in
                item(entry, marker: .number(Int(list.startIndex) + offset))
            })]
        case let table as Markdown.Table:
            return [.table(
                header: table.head.cells.map(InlineText.text),
                rows: table.body.rows.map { $0.cells.map(InlineText.text) }
            )]
        case is ThematicBreak:
            return [.rule]
        case let html as HTMLBlock:
            let text = InlineText.withoutTags(html.rawHTML).trimmed
            return text.isEmpty ? [] : [.paragraph(AttributedString(text))]
        default:
            return blocks(in: markup)
        }
    }

    private static func item(_ item: ListItem, marker: Item.Marker) -> Item {
        let marker = item.checkbox.map { Item.Marker.task(done: $0 == .checked) } ?? marker
        return Item(marker: marker, blocks: blocks(in: item))
    }
}

/// Turns inline Markdown into styled text.
nonisolated private enum InlineText {
    private static let bareLinks = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func text(of parent: any Markup) -> AttributedString {
        children(of: parent, intent: [], link: nil)
    }

    static func withoutTags(_ html: String) -> String {
        html.replacing(/<!--[\s\S]*?-->|<[^>]*>/, with: "")
    }

    private static func children(
        of parent: any Markup,
        intent: InlinePresentationIntent,
        link: URL?
    ) -> AttributedString {
        parent.children.reduce(into: AttributedString()) { result, child in
            result += inline(child, intent: intent, link: link)
        }
    }

    private static func inline(
        _ markup: any Markup,
        intent: InlinePresentationIntent,
        link: URL?
    ) -> AttributedString {
        switch markup {
        case let text as Markdown.Text:
            let styled = styled(text.string, intent: intent, link: link)
            return link == nil ? linkingAddresses(in: text.string, styled) : styled
        case is Emphasis:
            return children(of: markup, intent: intent.union(.emphasized), link: link)
        case is Strong:
            return children(of: markup, intent: intent.union(.stronglyEmphasized), link: link)
        case is Strikethrough:
            return children(of: markup, intent: intent.union(.strikethrough), link: link)
        case let code as InlineCode:
            var text = styled(code.code, intent: intent.union(.code), link: link)
            text.backgroundColor = Color("CodeFill")
            return text
        case let target as Markdown.Link:
            return children(of: target, intent: intent, link: target.destination.flatMap(NoteLinks.url))
        case let image as Markdown.Image:
            let name = image.plainText.isEmpty ? image.source?.lastPathName ?? "" : image.plainText
            return styled("[Image: \(name)]", intent: intent.union(.emphasized), link: link)
        case is SoftBreak:
            return AttributedString(" ")
        case is LineBreak:
            return AttributedString("\n")
        case let html as InlineHTML:
            return AttributedString(html.rawHTML.lowercased().hasPrefix("<br") ? "\n" : "")
        default:
            return children(of: markup, intent: intent, link: link)
        }
    }

    private static func styled(_ string: String, intent: InlinePresentationIntent, link: URL?) -> AttributedString {
        var text = AttributedString(string)
        if !intent.isEmpty { text.inlinePresentationIntent = intent }
        if let link { text.link = link }
        return text
    }

    /// Makes web addresses written without Markdown tappable, as other Markdown apps do.
    private static func linkingAddresses(in string: String, _ styled: AttributedString) -> AttributedString {
        guard string.contains("://"), let bareLinks else { return styled }
        var text = styled
        for match in bareLinks.matches(in: string, range: NSRange(string.startIndex..., in: string)) {
            guard let url = match.url, let found = Range(match.range, in: string),
                  string[found].contains("://"), let range = Range(found, in: text)
            else { continue }
            text[range].link = url
        }
        return text
    }
}
