import Foundation
import Testing
@testable import Denote

struct MarkdownSourceTests {
    private func span(_ start: Int, _ end: Int, _ kind: MarkdownKind) -> MarkdownSpan {
        MarkdownSpan(range: NSRange(location: start, length: end - start), kind: kind)
    }

    @Test func hidesFrontMatterInTheRenderedNote() {
        let note = "---\ntitle: Ideas\ntags: [a, b]\n---\n# Ideas\n\nBody"
        #expect(MarkdownSource.renderable(note) == "# Ideas\n\nBody")
        let windows = note.replacingOccurrences(of: "\n", with: "\r\n")
        #expect(MarkdownSource.renderable(windows) == "# Ideas\r\n\r\nBody")
    }

    @Test(arguments: [
        "Intro\n\n---\n\nMore",
        "---\nnot closed",
        "Use `[[Note]]` to link.\n\n```\n[[Raw]]\n```",
    ])
    func leavesOtherTextAlone(note: String) {
        #expect(MarkdownSource.renderable(note) == note)
    }

    @Test func turnsWikiLinksIntoLinksNamedByTheirLabel() {
        let note = "See [[Projects/Garden plan.md]] and [[Ideas|my ideas]] or ![[Daily#Tasks]] and [[#Beds]]."
        #expect(MarkdownSource.renderable(note) == "See [Garden plan](denote-note:Projects%2FGarden%20plan.md) and "
            + "[my ideas](denote-note:Ideas) or [Daily](denote-note:Daily) and [Beds](denote-note:).")
    }

    @Test func marksHeadingsAndTheirHashes() {
        let spans = MarkdownSource.spans(in: "## Plan\ntext")
        #expect(spans.contains(span(0, 7, .heading(2))))
        #expect(spans.contains(span(0, 3, .syntax)))
        #expect(MarkdownSource.spans(in: "#tag").isEmpty)
    }

    @Test func marksBoldItalicAndInlineCode() {
        let spans = MarkdownSource.spans(in: "a **bold** b *it* c `code`")
        #expect(spans.contains(span(2, 10, .bold)))
        #expect(spans.contains(span(13, 17, .italic)))
        #expect(spans.contains(span(20, 26, .code)))
    }

    @Test func doesNotStyleMarkdownInsideCode() {
        #expect(MarkdownSource.spans(in: "`**not bold**`") == [span(0, 14, .code)])
        let fenced = MarkdownSource.spans(in: "```kotlin\n# not a heading\n```\nafter")
        #expect(fenced == [span(0, 29, .code)])
    }

    @Test func marksLinksWikiLinksQuotesAndListMarkers() {
        let spans = MarkdownSource.spans(in: "- [site](https://x.y) [[Note]]\n> quoted")
        #expect(spans.contains(span(0, 1, .syntax)))
        #expect(spans.contains(span(2, 21, .link)))
        #expect(spans.contains(span(22, 30, .link)))
        #expect(spans.contains(span(31, 39, .quote)))
    }

    @Test func marksFrontMatterAsSyntax() {
        #expect(MarkdownSource.spans(in: "---\ntitle: x\n---\nbody") == [span(0, 16, .syntax)])
    }

    @Test(arguments: ["**open\n# \n`tick\n```\nunclosed", "👩‍🌾 **bold** 🌱", "---\n```\n---\n[[a]]", ""])
    func spansStayInsideTheText(text: String) {
        for span in MarkdownSource.spans(in: text) {
            #expect(span.range.location >= 0 && span.range.upperBound <= (text as NSString).length)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func readsALongFencedBlock() {
        let code = String(repeating: "let x = 1\n", count: 50_000)
        let spans = MarkdownSource.spans(in: "```\n\(code)```\n# After")
        #expect(spans.count { $0.kind == .code } == 1)
        #expect(spans.contains { $0.kind == .heading(1) })
    }
}

struct MarkdownBlockTests {
    private func plain(_ text: AttributedString) -> String { String(text.characters) }

    @Test func parsesTheStructureOfANote() async throws {
        let blocks = await MarkdownBlock.parse(note: """
        # Garden

        Water *daily*.

        - [x] seeds
        - [ ] soil

        3. third

        > quoted

        ```swift
        let a = 1
        ```

        | Bed | Crop |
        | --- | --- |
        | 1 | Peas |

        ---
        """)
        #expect(blocks.count == 8)
        guard case .heading(1, let title) = blocks[0], case .paragraph(let text) = blocks[1],
              case .list(let tasks) = blocks[2], case .list(let numbers) = blocks[3],
              case .quote = blocks[4], case .code("let a = 1") = blocks[5],
              case .table(let header, let rows) = blocks[6], case .rule = blocks[7]
        else {
            Issue.record("Unexpected blocks: \(blocks)")
            return
        }
        #expect(plain(title) == "Garden")
        #expect(text.runs.contains { $0.inlinePresentationIntent == .emphasized })
        #expect(tasks.map(\.marker) == [.task(done: true), .task(done: false)])
        #expect(numbers.map(\.marker) == [.number(3)])
        #expect(header.map(plain) == ["Bed", "Crop"])
        #expect(rows.map { $0.map(plain) } == [["1", "Peas"]])
    }

    @Test func linksCarryWhereTheyLead() async throws {
        let blocks = await MarkdownBlock.parse(
            note: "[[Garden plan]] [b](../b.md) [site](https://example.com) https://example.org/x"
        )
        guard case .paragraph(let text) = try #require(blocks.first) else {
            Issue.record("Not a paragraph")
            return
        }
        #expect(text.runs.compactMap(\.link?.absoluteString) == [
            "denote-note:Garden%20plan", "denote-path:..%2Fb.md", "https://example.com", "https://example.org/x",
        ])
    }

    @Test func dropsHTMLTagsAndCommentsButKeepsText() async {
        let blocks = await MarkdownBlock.parse(note: "a <mark>b</mark><br>c\n\n<!-- hidden -->")
        #expect(blocks.count == 1)
        guard case .paragraph(let text)? = blocks.first else {
            Issue.record("Not a paragraph")
            return
        }
        #expect(plain(text) == "a b\nc")
    }
}
