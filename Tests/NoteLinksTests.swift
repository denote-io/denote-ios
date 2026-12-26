import Foundation
import Testing
@testable import Denote

struct NoteLinksTests {
    private let notes = [
        "Ideas.md", "Plan.md", "Projects/a.md", "Projects/Garden plan.md", "Projects/Plan.md", "Projects/b.md",
    ]

    private func resolve(_ uri: String, from: String = "Projects/a.md") -> LinkTarget {
        NoteLinks.resolve(uri, from: from, notes: notes)
    }

    @Test(arguments: [
        ("garden plan", "Projects/Garden plan.md"),
        ("Projects/Plan", "Projects/Plan.md"),
        ("projects/b.md", "Projects/b.md"),
        ("Plan", "Plan.md"),
    ])
    func aWikiLinkFindsANoteByPathOrByNameInAnyFolder(name: String, note: String) {
        #expect(resolve(NoteLinks.wikiURI(name), from: "Ideas.md") == .note(note))
    }

    @Test func aWikiLinkPrefersTheNoteInTheSameFolder() {
        #expect(resolve(NoteLinks.wikiURI("Plan")) == .note("Projects/Plan.md"))
    }

    @Test func aWikiLinkToNoNoteIsMissing() {
        #expect(resolve(NoteLinks.wikiURI("Nowhere")) == .missing("Nowhere"))
    }

    @Test(arguments: [
        ("b.md", "Projects/b.md"),
        ("./b", "Projects/b.md"),
        ("../Ideas.md", "Ideas.md"),
        ("/Ideas.md", "Ideas.md"),
        ("Garden%20plan.md#Beds", "Projects/Garden plan.md"),
        ("Garden plan.md", "Projects/Garden plan.md"),
    ])
    func aRelativeLinkResolvesFromTheNotesFolder(link: String, note: String) throws {
        #expect(resolve(link) == .note(note))
        let rendered = try #require(NoteLinks.url(for: link))
        #expect(resolve(rendered.absoluteString) == .note(note), "also as the URL a rendered link carries")
    }

    @Test func aRelativeLinkOutsideTheVaultIsMissing() {
        #expect(resolve("../../x.md") == .missing("../../x.md"))
        #expect(resolve("c.md") == .missing("c.md"))
    }

    @Test(arguments: ["https://example.com/a?b=1", "mailto:someone@example.com"])
    func linksWithASchemeAreExternal(link: String) {
        #expect(resolve(link) == .external(link))
        #expect(NoteLinks.url(for: link)?.absoluteString == link)
    }

    @Test(arguments: ["#Tasks", "a.md#Tasks", "", NoteLinks.wikiURI("")])
    func linksWithinTheSameNoteAreIgnored(link: String) {
        #expect(resolve(link) == .ignored)
    }
}
