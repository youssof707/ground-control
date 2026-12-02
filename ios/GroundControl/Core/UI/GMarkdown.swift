import Inject
import SwiftUI

struct GMarkdown: View {
    let source: String
    var size: CGFloat = 14
    var color: Color = Theme.Color.text

    init(_ source: String, size: CGFloat = 14, color: Color = Theme.Color.text) {
        self.source = source
        self.size = size
        self.color = color
    }

    @ObserveInjection var inject
    var body: some View {
        GMarkdownBlocks(blocks: parsed, spacing: 12, size: size, color: color)
            .frame(maxWidth: .infinity, alignment: .leading)
        .enableInjection()
    }

    private var parsed: [MDBlock] {
        GMarkdownCache.blocks(for: source)
    }
}

@MainActor
enum GMarkdownCache {
    private final class Entry {
        let blocks: [MDBlock]
        init(_ blocks: [MDBlock]) { self.blocks = blocks }
    }

    private static let cache: NSCache<NSString, Entry> = {
        let c = NSCache<NSString, Entry>()
        c.countLimit = 400
        return c
    }()

    static func blocks(for source: String) -> [MDBlock] {
        let key = source as NSString
        if let hit = cache.object(forKey: key) { return hit.blocks }
        let parsed = GMarkdownParser.parse(source)
        cache.setObject(Entry(parsed), forKey: key)
        return parsed
    }
}

private struct GMarkdownBlocks: View {
    let blocks: [MDBlock]
    var spacing: CGFloat
    var size: CGFloat
    var color: Color

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                GMarkdownBlockView(block: block, size: size, color: color)
            }
        }
        .enableInjection()
    }
}

private func styled(_ source: AttributedString, size: CGFloat) -> AttributedString {
    var out = source
    for run in source.runs {
        let range = run.range
        if run.link != nil {
            out[range].foregroundColor = Theme.Color.accent
            out[range].underlineStyle = .single
        }
        if let intent = run.inlinePresentationIntent, intent.contains(.code) {
            out[range].font = Theme.Font.mono(size - 1.5)
            out[range].foregroundColor = Theme.Color.text
            out[range].backgroundColor = Theme.Color.surfaceHi
        }
    }
    return out
}

private struct GMarkdownBlockView: View {
    let block: MDBlock
    let size: CGFloat
    let color: Color

    @ObserveInjection var inject
    var body: some View {
        Group {
            switch block {
            case .paragraph(let text):
                Text(styled(text, size: size))
                    .font(Theme.Font.of(size))
                    .foregroundStyle(color)
                    .lineSpacing(size * 0.36)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tint(Theme.Color.accent)
            case .heading(let level, let text):
                Text(styled(text, size: size))
                    .font(headingFont(level))
                    .foregroundStyle(level >= 4 ? Theme.Color.textDim : Theme.Color.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            case .quote(let inner):
                HStack(alignment: .top, spacing: Theme.Space.s3) {
                    RoundedRectangle(cornerRadius: 1).fill(Theme.Color.border).frame(width: 3)
                    GMarkdownBlocks(blocks: inner, spacing: Theme.Space.s2, size: size, color: Theme.Color.textDim)
                }
                .fixedSize(horizontal: false, vertical: true)
            case .code(let language, let code):
                GCodeBlock(language: language, code: code)
            case .list(let ordered, let start, let items):
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            marker(ordered: ordered, number: start + index, item: item)
                            GMarkdownBlocks(blocks: item.blocks, spacing: 6, size: size, color: color)
                        }
                    }
                }
            case .rule:
                Rectangle().fill(Theme.Color.border).frame(height: Theme.Layout.hairline).padding(.vertical, 6)
            case .table(let table):
                GTableBlock(table: table, size: size)
            case .html(let raw):
                Text(raw)
                    .font(Theme.Font.mono(12))
                    .foregroundStyle(Theme.Color.textMute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .enableInjection()
    }

    @ViewBuilder
    private func marker(ordered: Bool, number: Int, item: MDItem) -> some View {
        if let checked = item.checkbox {
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(checked ? Theme.Color.accent : Theme.Color.surfaceLow)
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(checked ? Theme.Color.accent : Theme.Color.borderStrong, lineWidth: 1)
                if checked { GIcon(GSymbol.check, size: 8).foregroundStyle(Theme.Color.accentInk) }
            }
            .frame(width: 14, height: 14)
            .offset(y: 2)
        } else if ordered {
            Text("\(number).")
                .font(Theme.Font.of(size))
                .foregroundStyle(Theme.Color.textMute)
                .frame(minWidth: 18, alignment: .trailing)
        } else {
            Circle()
                .fill(Theme.Color.textMute)
                .frame(width: 4, height: 4)
                .frame(width: 18)
                .offset(y: -2)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: Theme.Font.of(size + 4, .semibold)
        case 2: Theme.Font.of(size + 2, .semibold)
        case 3: Theme.Font.of(size, .semibold)
        default: Theme.Font.of(size - 1, .semibold)
        }
    }
}

struct GCodeBlock: View {
    let language: String?
    let code: String

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text(language?.isEmpty == false ? language! : "code")
                        .font(Theme.Font.mono(11, .medium))
                        .foregroundStyle(Theme.Color.textMute)
                        .padding(.leading, Theme.Space.s3)
                    Spacer(minLength: 0)
                    GCopyIconButton(label: "Copy code", text: code)
                }
                .frame(height: 30)
                .overlay(alignment: .bottom) { GDivider() }
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(code)
                        .font(Theme.Font.mono(12))
                        .foregroundStyle(Theme.Color.text)
                        .lineSpacing(3)
                        .fixedSize(horizontal: true, vertical: true)
                        .padding(Theme.Space.s3)
                        .textSelection(.enabled)
                }
            }
            .background(Theme.Color.surfaceLow, in: shape)
            .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .clipShape(shape)
        }
        .enableInjection()
    }
}

private struct GTableBlock: View {
    let table: MDTable
    let size: CGFloat

    private func alignment(_ column: Int) -> Alignment {
        guard column < table.alignments.count else { return .leading }
        switch table.alignments[column] {
        case 1: return .center
        case 2: return .trailing
        default: return .leading
        }
    }

    private func cell(_ text: AttributedString, column: Int, header: Bool) -> some View {
        Text(styled(text, size: size))
            .font(header ? Theme.Font.of(size - 2, .semibold) : Theme.Font.of(size - 1))
            .foregroundStyle(header ? Theme.Color.textDim : Theme.Color.text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: alignment(column))
            .background(header ? Theme.Color.surfaceHi : Color.clear)
            .overlay(Rectangle().strokeBorder(Theme.Color.border, lineWidth: 0.5))
    }

    @ObserveInjection var inject
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(table.header.enumerated()), id: \.offset) { column, text in
                        cell(text, column: column, header: true)
                    }
                }
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, text in
                            cell(text, column: column, header: false)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.sm).strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
        }
        .enableInjection()
    }
}

struct GCopyIconButton: View {
    let label: String
    let text: String
    @State private var copied = false
    @State private var timer: Task<Void, Never>?

    init(label: String = "Copy", text: String) {
        self.label = label
        self.text = text
    }

    @ObserveInjection var inject
    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            timer?.cancel()
            timer = Task {
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { copied = false }
            }
        } label: {
            GIcon(copied ? GSymbol.check : GSymbol.copy, size: 11)
                .foregroundStyle(copied ? Theme.Color.ok : Theme.Color.textMute)
                .frame(minWidth: 34, minHeight: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(GPressStyle())
        .animation(Theme.Motion.fast, value: copied)
        .accessibilityLabel(copied ? "Copied" : label)
        .onDisappear { timer?.cancel() }
        .enableInjection()
    }
}
