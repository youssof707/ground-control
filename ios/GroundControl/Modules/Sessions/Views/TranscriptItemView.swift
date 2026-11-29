import SwiftUI

struct TranscriptItemView: View {
    let item: RemoteTranscriptItem
    let expanded: Bool
    let onToggle: () -> Void

    var body: some View {
        switch item.kind {
        case .user:
            UserBubble(text: item.text)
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

    static func spacing(previous: RemoteTranscriptItem?, current: RemoteTranscriptItem) -> CGFloat {
        guard let previous else { return 0 }
        switch (previous.kind, current.kind) {
        case (_, .user): return 22
        case (.user, _): return 18
        case (.tool, .tool), (.thinking, .tool), (.tool, .thinking): return 5
        case (_, .marker), (.marker, _): return 16
        case (_, .assistant): return 14
        default: return 10
        }
    }
}

private struct UserBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Font.base)
            .foregroundStyle(Theme.Color.text)
            .lineSpacing(4)
            .textSelection(.enabled)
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
}

private struct ThinkingRow: View {
    let text: String
    let expanded: Bool
    let onToggle: () -> Void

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

    var body: some View {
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
    }
}

private struct GCopyMenuItem: View {
    let text: String

    var body: some View {
        Button {
            UIPasteboard.general.string = text
        } label: {
            Label("Copy", systemImage: GSymbol.copy)
        }
    }
}
