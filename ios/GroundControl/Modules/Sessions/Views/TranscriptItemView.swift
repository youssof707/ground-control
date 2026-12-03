import Inject
import SwiftUI

struct TranscriptItemView: View {
    let item: RemoteTranscriptItem
    let expanded: Bool
    let onToggle: () -> Void

    @ObserveInjection var inject
    var body: some View {
        Group {
            switch item.kind {
            case .user:
                UserBubble(text: item.text, images: item.images ?? [])
            case .assistant:
                GMarkdown(item.text)
                    .textSelection(.enabled)
            case .thinking:
                ThinkingRow(text: item.text, expanded: expanded, onToggle: onToggle)
            case .tool:
                ToolRow(item: item, expanded: expanded, onToggle: onToggle)
            case .marker:
                MarkerRow(text: item.text)
            case .unknown:
                EmptyView()
            }
        }
        .enableInjection()
    }

    static func spacing(previous: RemoteTranscriptKind?, current: RemoteTranscriptKind) -> CGFloat {
        guard let previous else { return 0 }
        switch (previous, current) {
        case (_, .user): return 22
        case (.user, _): return 18
        case (.tool, .tool), (.thinking, .tool), (.tool, .thinking): return 5
        case (_, .marker), (.marker, _): return 16
        case (_, .assistant): return 14
        default: return 10
        }
    }
}

enum TranscriptUnit: Identifiable, Hashable {
    case item(RemoteTranscriptItem)
    case run(id: String, items: [RemoteTranscriptItem])

    var id: String {
        switch self {
        case .item(let item): item.id
        case .run(let id, _): id
        }
    }

    var kind: RemoteTranscriptKind {
        switch self {
        case .item(let item): item.kind
        case .run: .tool
        }
    }

    static func build(_ items: [RemoteTranscriptItem]) -> [TranscriptUnit] {
        var units: [TranscriptUnit] = []
        var pending: [RemoteTranscriptItem] = []
        func flush() {
            guard let first = pending.first else { return }
            if pending.contains(where: { $0.kind == .tool }) {
                units.append(.run(id: "run:" + first.id, items: pending))
            } else {
                units.append(contentsOf: pending.map(TranscriptUnit.item))
            }
            pending = []
        }
        for item in items {
            if item.kind == .tool || item.kind == .thinking {
                pending.append(item)
            } else {
                flush()
                units.append(.item(item))
            }
        }
        flush()
        return units
    }
}

struct ToolRunView: View {
    let items: [RemoteTranscriptItem]
    let expanded: Bool
    let isExpanded: (String) -> Bool
    let onToggle: () -> Void
    let onToggleItem: (String) -> Void

    private var calls: Int {
        items.filter { $0.kind == .tool && !$0.failedResultOnly }.count
    }

    private var failures: Int {
        items.filter { $0.kind == .tool && $0.failed }.count
    }

    private var toolNames: String {
        var seen = Set<String>()
        var names: [String] = []
        for item in items where item.kind == .tool && !item.failedResultOnly {
            let name = item.toolName ?? "Tool"
            if seen.insert(name).inserted { names.append(name) }
        }
        return names.count <= 3 ? names.joined(separator: ", ") : names.prefix(3).joined(separator: ", ") + ", …"
    }

    private var thinking: Bool {
        items.contains { $0.kind == .thinking }
    }

    private var preview: String {
        [toolNames, thinking ? "thinking" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let count = max(calls, 1)
            let label = count == 1 ? "1 tool call" : "\(count) tool calls"
            VStack(alignment: .leading, spacing: 5) {
                Button(action: onToggle) {
                    HStack(spacing: 7) {
                        GIcon(GSymbol.chevronRight, size: 8.5)
                            .foregroundStyle(Theme.Color.textFaint)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: 12)
                        Text(label)
                            .font(Theme.Font.mono(11.5))
                            .foregroundStyle(Theme.Color.textMute)
                            .lineLimit(1)
                            .layoutPriority(1)
                            .contentTransition(.numericText(value: Double(count)))
                        if !toolNames.isEmpty {
                            separator
                            Text(toolNames)
                                .font(Theme.Font.mono(11.5))
                                .foregroundStyle(Theme.Color.textFaint)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if thinking {
                            separator
                            Text("thinking")
                                .font(Theme.Font.mono(11.5))
                                .foregroundStyle(Theme.Color.textFaint)
                                .lineLimit(1)
                                .fixedSize()
                                .layoutPriority(1)
                        }
                        if failures > 0 {
                            Text(failures == 1 ? "1 failed" : "\(failures) failed")
                                .font(Theme.Font.mono(11.5))
                                .foregroundStyle(Theme.Color.danger)
                                .lineLimit(1)
                                .fixedSize()
                                .layoutPriority(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(GPressStyle(pressedOpacity: 0.6))
                .accessibilityLabel(preview.isEmpty ? label : "\(label), \(preview)")
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .animation(Theme.Motion.spring, value: count)
                if expanded {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            TranscriptItemView(item: item, expanded: isExpanded(item.id)) { onToggleItem(item.id) }
                                .padding(.top, index > 0 ? TranscriptItemView.spacing(previous: items[index - 1].kind, current: item.kind) : 0)
                        }
                    }
                    .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .enableInjection()
    }

    private var separator: some View {
        Text("·")
            .font(Theme.Font.mono(11.5))
            .foregroundStyle(Theme.Color.textFaint)
            .fixedSize()
            .layoutPriority(1)
    }
}

private struct UserBubble: View {
    let text: String
    let images: [RemoteImageAttachment]

    private static let imageMarker = "[Image]"

    private var imageCount: Int {
        text.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces) == Self.imageMarker }.count
    }

    private var prose: String {
        text.components(separatedBy: "\n")
            .filter { $0.trimmingCharacters(in: .whitespaces) != Self.imageMarker }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let count = imageCount
            let prose = prose
            VStack(alignment: .trailing, spacing: 6) {
                if !images.isEmpty {
                    ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                        TranscriptImage(attachment: image)
                    }
                } else if count > 0 {
                    HStack(spacing: 5) {
                        GIcon(GSymbol.photo, size: 10, weight: .medium)
                        Text(count == 1 ? "1 image" : "\(count) images")
                            .font(Theme.Font.make(.sm, .medium))
                    }
                    .foregroundStyle(Theme.Color.textDim)
                    .accessibilityElement(children: .combine)
                }
                if !prose.isEmpty {
                    Text(prose)
                        .font(Theme.Font.base)
                        .foregroundStyle(Theme.Color.text)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.Color.surfaceHi, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card)
                    .strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline)
            )
            .padding(.leading, 44)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .enableInjection()
    }
}

private struct TranscriptImage: View {
    let attachment: RemoteImageAttachment

    private static let maxSide: CGFloat = 220

    @State private var image: UIImage?
    @State private var failed = false

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: Self.maxSide, maxHeight: Self.maxSide)
                } else {
                    shape
                        .fill(Theme.Color.surface)
                        .frame(width: 120, height: 120)
                        .overlay {
                            if failed {
                                GIcon(GSymbol.photo, size: 16)
                                    .foregroundStyle(Theme.Color.textFaint)
                            } else {
                                GSpinner(size: 13)
                            }
                        }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .accessibilityElement()
            .accessibilityLabel("Attached image")
            .task {
                image = await Self.decode(attachment.data, edge: Self.maxSide * 3)
                failed = image == nil
            }
        }
        .enableInjection()
    }

    private static func decode(_ base64: String, edge: CGFloat) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let data = Data(base64Encoded: base64), let source = UIImage(data: data),
                  source.size.width > 0, source.size.height > 0 else { return nil }
            let scale = min(1, edge / max(source.size.width, source.size.height))
            let size = CGSize(width: (source.size.width * scale).rounded(), height: (source.size.height * scale).rounded())
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                source.draw(in: CGRect(origin: .zero, size: size))
            }
        }.value
    }
}

private struct ThinkingRow: View {
    let text: String
    let expanded: Bool
    let onToggle: () -> Void

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onToggle) {
                HStack(spacing: 6) {
                    GIcon(GSymbol.sparkle, size: 10, weight: .medium)
                    Text("Thinking")
                        .font(Theme.Font.make(.sm, .medium))
                    GIcon(expanded ? GSymbol.chevronUp : GSymbol.chevronDown, size: 8.5)
                }
                .foregroundStyle(Theme.Color.textMute)
                .frame(minHeight: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(GPressStyle())
            .contextMenu {
                GCopyMenuItem(text: text)
            }
            if expanded {
                Text(text)
                    .font(Theme.Font.of(13))
                    .italic()
                    .foregroundStyle(Theme.Color.textMute)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Theme.Color.border).frame(width: 2)
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .enableInjection()
    }
}

private struct ToolRow: View {
    let item: RemoteTranscriptItem
    let expanded: Bool
    let onToggle: () -> Void

    private var hasDetail: Bool {
        !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var copyText: String {
        hasDetail ? item.text : [item.toolName, item.toolSummary].compactMap { $0 }.joined(separator: " ")
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let failed = item.failed
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
            VStack(alignment: .leading, spacing: 0) {
                Button(action: { if hasDetail { onToggle() } }) {
                    HStack(spacing: 7) {
                        GIcon(failed ? "xmark.octagon" : ToolRow.icon(item.toolName), size: 10, weight: .medium)
                            .foregroundStyle(failed ? Theme.Color.danger : Theme.Color.textMute)
                            .frame(width: 14)
                        Text(item.toolName ?? "Tool")
                            .font(Theme.Font.mono(11.5, .semibold))
                            .foregroundStyle(failed ? Theme.Color.danger : Theme.Color.textDim)
                            .lineLimit(1)
                            .layoutPriority(1)
                        if let summary = item.toolSummary, !summary.isEmpty {
                            Text(summary)
                                .font(Theme.Font.mono(11.5))
                                .foregroundStyle(failed ? Theme.Color.danger.opacity(0.8) : Theme.Color.textMute)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                        if hasDetail {
                            GIcon(expanded ? GSymbol.chevronUp : GSymbol.chevronDown, size: 8)
                                .foregroundStyle(Theme.Color.textFaint)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(GPressStyle(pressedOpacity: hasDetail ? 0.6 : 1))
                .contentShape(.contextMenuPreview, shape)
                .contextMenu {
                    GCopyMenuItem(text: copyText)
                }
                if expanded && hasDetail {
                    GDivider()
                    GFitScroll(maxHeight: 240, indicators: true) {
                        Text(item.text)
                            .font(Theme.Font.mono(11))
                            .foregroundStyle(failed ? Theme.Color.danger : Theme.Color.textDim)
                            .lineSpacing(2)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(10)
                    }
                }
            }
            .background(failed ? Theme.Color.dangerSoft : Theme.Color.surfaceLow, in: shape)
            .overlay(shape.strokeBorder(failed ? Theme.Color.dangerBorder : Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline))
            .clipShape(shape)
        }
        .enableInjection()
    }

    static func icon(_ name: String?) -> String {
        switch name ?? "" {
        case "Bash", "BashOutput", "KillShell": GSymbol.terminal
        case "Read", "NotebookRead": GSymbol.doc
        case "Edit", "MultiEdit", "Write", "NotebookEdit": GSymbol.pencil
        case "Grep", "Glob": GSymbol.search
        case "WebFetch", "WebSearch": GSymbol.globe
        case "TodoWrite": GSymbol.checklist
        case "Task", "Agent": GSymbol.person
        default: GSymbol.wrench
        }
    }
}

private struct MarkerRow: View {
    let text: String

    @ObserveInjection var inject
    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Rectangle().fill(Theme.Color.borderSoft).frame(height: Theme.Layout.hairline)
            Text(text)
                .font(Theme.Font.make(.xs))
                .foregroundStyle(Theme.Color.textFaint)
                .multilineTextAlignment(.center)
                .layoutPriority(1)
            Rectangle().fill(Theme.Color.borderSoft).frame(height: Theme.Layout.hairline)
        }
        .frame(maxWidth: .infinity)
        .enableInjection()
    }
}

private struct GCopyMenuItem: View {
    let text: String

    @ObserveInjection var inject
    var body: some View {
        Button {
            UIPasteboard.general.string = text
        } label: {
            Label("Copy", systemImage: GSymbol.copy)
        }
        .enableInjection()
    }
}
