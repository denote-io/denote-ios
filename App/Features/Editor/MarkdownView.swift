import SwiftUI

/// A rendered note.
struct MarkdownView: View {
    let blocks: [MarkdownBlock]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                MarkdownBlockView(block: block)
            }
        }
        .foregroundStyle(.ink)
        .textSelection(.enabled)
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(text)
                .font(Self.headingFonts[min(level, Self.headingFonts.count) - 1])
                .bold()
                .padding(.top, level < 3 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(text).lineSpacing(4)
        case .code(let code):
            ScrollView(.horizontal) {
                Text(code)
                    .font(.callout.monospaced())
                    .padding(12)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .background(.codeFill, in: .rect(cornerRadius: 8))
        case .quote(let blocks):
            Nested(blocks: blocks)
                .foregroundStyle(.mutedInk)
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    Capsule().fill(.accent).frame(width: 3)
                }
        case .list(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Marker(marker: item.marker)
                        Nested(blocks: item.blocks)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        case .table(let header, let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                    GridRow { cells(header).bold() }
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        Divider()
                        GridRow { cells(row) }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        case .rule:
            Divider().padding(.vertical, 6)
        }
    }

    private static let headingFonts: [Font] = [.title, .title2, .title3, .headline, .subheadline, .footnote]

    private func cells(_ texts: [AttributedString]) -> some View {
        ForEach(Array(texts.enumerated()), id: \.offset) { _, text in Text(text) }
    }
}

private struct Nested: View {
    let blocks: [MarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                MarkdownBlockView(block: block)
            }
        }
    }
}

private struct Marker: View {
    let marker: MarkdownBlock.Item.Marker

    var body: some View {
        switch marker {
        case .bullet:
            Text(verbatim: "•").foregroundStyle(.accent).accessibilityHidden(true)
        case .number(let number):
            Text(verbatim: "\(number).").monospacedDigit().foregroundStyle(.mutedInk)
        case .task(let done):
            Image(systemName: done ? "checkmark.square.fill" : "square")
                .foregroundStyle(done ? .accent : .mutedInk)
                .accessibilityLabel(done ? "Done" : "To do")
        }
    }
}
