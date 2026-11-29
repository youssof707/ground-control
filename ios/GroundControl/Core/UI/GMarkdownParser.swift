import Foundation
import Markdown

struct MDItem {
    let checkbox: Bool?
    let blocks: [MDBlock]
}

struct MDTable {
    let header: [AttributedString]
    let rows: [[AttributedString]]
    let alignments: [Int]
}

indirect enum MDBlock {
    case paragraph(AttributedString)
    case heading(Int, AttributedString)
    case quote([MDBlock])
    case code(String?, String)
    case list(ordered: Bool, start: Int, items: [MDItem])
    case rule
    case table(MDTable)
    case html(String)
}

enum GMarkdownParser {
    static func parse(_ source: String) -> [MDBlock] {
        let document = Document(parsing: source)
        return blocks(document.children)
    }

    private static func blocks(_ children: some Sequence<Markup>) -> [MDBlock] {
        var out: [MDBlock] = []
        for child in children {
            switch child {
            case let p as Paragraph:
                out.append(.paragraph(inline(p.children)))
            case let h as Heading:
                out.append(.heading(h.level, inline(h.children)))
            case let q as BlockQuote:
                out.append(.quote(blocks(q.children)))
            case let c as CodeBlock:
                var code = c.code
                if code.hasSuffix("\n") { code.removeLast() }
                out.append(.code(c.language, code))
            case let l as OrderedList:
                out.append(.list(ordered: true, start: Int(l.startIndex), items: items(l.listItems)))
            case let l as UnorderedList:
                out.append(.list(ordered: false, start: 1, items: items(l.listItems)))
            case is ThematicBreak:
                out.append(.rule)
            case let t as Markdown.Table:
                out.append(.table(table(t)))
            case let h as HTMLBlock:
                out.append(.html(h.rawHTML.trimmingCharacters(in: .whitespacesAndNewlines)))
            default:
                let nested = child.childCount == 0 ? [] : blocks(child.children)
                if nested.isEmpty {
                    let text = child.format().trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { out.append(.paragraph(AttributedString(text))) }
                } else {
                    out.append(contentsOf: nested)
                }
            }
        }
        return out
    }

    private static func items(_ list: some Sequence<ListItem>) -> [MDItem] {
        list.map { item in
            let box: Bool? = item.checkbox.map { $0 == .checked }
            return MDItem(checkbox: box, blocks: blocks(item.children))
        }
    }

    private static func table(_ t: Markdown.Table) -> MDTable {
        let header = Array(t.head.cells).map { inline($0.children) }
        let rows = Array(t.body.rows).map { row in Array(row.cells).map { inline($0.children) } }
        let alignments = t.columnAlignments.map { a -> Int in
            switch a {
            case .center: 1
            case .right: 2
            default: 0
            }
        }
        return MDTable(header: header, rows: rows, alignments: alignments)
    }

    private struct Style {
        var intent: InlinePresentationIntent = []
        var link: URL?
    }

    static func inline(_ children: some Sequence<Markup>) -> AttributedString {
        var out = AttributedString()
        append(children, Style(), &out)
        return out
    }

    private static func run(_ text: String, _ style: Style) -> AttributedString {
        var s = AttributedString(text)
        if !style.intent.isEmpty { s.inlinePresentationIntent = style.intent }
        if let link = style.link { s.link = link }
        return s
    }

    private static func append(_ children: some Sequence<Markup>, _ style: Style, _ out: inout AttributedString) {
        for child in children {
            switch child {
            case let t as Markdown.Text:
                out += run(t.string, style)
            case is SoftBreak:
                out += run(" ", style)
            case is LineBreak:
                out += run("\n", style)
            case let e as Emphasis:
                var next = style
                next.intent.insert(.emphasized)
                append(e.children, next, &out)
            case let s as Strong:
                var next = style
                next.intent.insert(.stronglyEmphasized)
                append(s.children, next, &out)
            case let s as Strikethrough:
                var next = style
                next.intent.insert(.strikethrough)
                append(s.children, next, &out)
            case let c as InlineCode:
                var next = style
                next.intent.insert(.code)
                out += run(c.code, next)
            case let l as Markdown.Link:
                var next = style
                if let dest = l.destination, let url = URL(string: dest) { next.link = url }
                append(l.children, next, &out)
            case let i as Markdown.Image:
                var next = style
                if let src = i.source, let url = URL(string: src) { next.link = url }
                let alt = i.plainText
                out += run(alt.isEmpty ? (i.source ?? "image") : alt, next)
            case let h as InlineHTML:
                out += run(h.rawHTML, style)
            default:
                if child.childCount == 0 {
                    out += run(child.format(), style)
                } else {
                    append(child.children, style, &out)
                }
            }
        }
    }
}
