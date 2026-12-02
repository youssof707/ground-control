import Inject
import SwiftUI

struct SessionSection: Identifiable, Hashable {
    enum Kind: String, Hashable { case folder, worktree, group }

    let id: String
    let kind: Kind
    let title: String
    let color: RemoteSectionColor
    let sessions: [RemoteSessionSummary]

    var running: Int { sessions.filter(\.isRunning).count }

    var cwd: String? {
        let folders = Set(sessions.map(\.cwd))
        guard folders.count == 1, let only = folders.first, !only.isEmpty else { return nil }
        return only
    }

    static func build(_ sessions: [RemoteSessionSummary]) -> [SessionSection] {
        var folders: [String: [RemoteSessionSummary]] = [:]
        var worktrees: [String: (RemoteSessionWorktree, [RemoteSessionSummary])] = [:]
        var groups: [String: (RemoteSessionGroup, [RemoteSessionSummary])] = [:]
        for session in sessions {
            if let group = session.group {
                groups[group.id, default: (group, [])].1.append(session)
            } else if let worktree = session.worktree {
                worktrees[worktree.id, default: (worktree, [])].1.append(session)
            } else {
                folders[session.cwd, default: []].append(session)
            }
        }
        var distinct = Set(folders.keys)
        for (worktree, _) in worktrees.values { distinct.insert(worktree.baseDir) }
        let hidePrefix = distinct.count <= 1

        struct Bucket {
            let section: SessionSection
            let sortKey: String
            let tieKey: String
        }
        var buckets: [Bucket] = folders.map { cwd, list in
            let name = folderName(cwd)
            return Bucket(
                section: SessionSection(
                    id: "cwd:" + cwd,
                    kind: .folder,
                    title: name.isEmpty ? "No folder" : name,
                    color: .gray,
                    sessions: list
                ),
                sortKey: name,
                tieKey: cwd
            )
        }
        buckets += worktrees.values.map { worktree, list in
            let full = "\(folderName(worktree.baseDir)): \(worktree.name)"
            return Bucket(
                section: SessionSection(
                    id: "wt:" + worktree.id,
                    kind: .worktree,
                    title: hidePrefix ? worktree.name : full,
                    color: worktree.color,
                    sessions: list
                ),
                sortKey: full,
                tieKey: worktree.id
            )
        }
        buckets.sort { a, b in
            let byName = a.sortKey.localizedStandardCompare(b.sortKey)
            if byName != .orderedSame { return byName == .orderedAscending }
            if a.section.kind != b.section.kind { return a.section.kind == .folder }
            return a.tieKey < b.tieKey
        }
        let grouped = groups.values
            .sorted { a, b in
                a.0.createdAt != b.0.createdAt ? a.0.createdAt > b.0.createdAt : a.0.id > b.0.id
            }
            .map { group, list in
                SessionSection(id: "group:" + group.id, kind: .group, title: group.name, color: group.color, sessions: list)
            }
        return buckets.map(\.section) + grouped
    }

    static func folderName(_ path: String) -> String {
        let trimmed = path.hasSuffix("/") && path.count > 1 ? String(path.dropLast()) : path
        return trimmed.split(separator: "/").last.map(String.init) ?? trimmed
    }
}

extension RemoteSectionColor {
    var label: Color {
        switch self {
        case .blue: Theme.Color.info
        case .red: Theme.Color.danger
        case .gray: Theme.Color.textMute
        }
    }
}

struct SectionCard<Content: View>: View {
    @ViewBuilder let content: Content

    @ObserveInjection var inject
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.Color.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.Color.borderSoft, lineWidth: 1)
            )
        .enableInjection()
    }
}

struct SectionCardHeader: View {
    let title: String
    let count: Int
    let collapsed: Bool
    let tone: GTone?
    let onToggle: () -> Void
    var newLabel: String?
    var onNew: (() -> Void)?

    @ObserveInjection var inject
    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            toggle
            if !collapsed, let onNew, let newLabel {
                GIconButton(GSymbol.plus, label: newLabel, size: .sm) { onNew() }
                    .transition(.opacity)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, collapsed || onNew == nil ? 16 : 6)
        .frame(minHeight: 50)
        .background(Theme.Color.surface)
        .animation(Theme.Motion.spring, value: collapsed)
        .enableInjection()
    }

    private var toggle: some View {
        Button(action: onToggle) {
            HStack(spacing: 10) {
                GIcon(GSymbol.chevronRight, size: 10, weight: .semibold)
                    .foregroundStyle(Theme.Color.textMute)
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .frame(width: 11)
                Text(title)
                    .font(Theme.Font.of(15, .semibold))
                    .foregroundStyle(Theme.Color.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                countChip
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(GPressStyle(pressedOpacity: 0.6))
        .accessibilityLabel(title)
        .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
    }

    private var countChip: some View {
        let tinted = collapsed ? tone : nil
        return Text("\(count)")
            .font(Theme.Font.make(.sm, .semibold))
            .foregroundStyle(tinted?.fg ?? Theme.Color.textMute)
            .monospacedDigit()
            .frame(minWidth: 22)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tinted?.soft ?? Theme.Color.surfaceHi, in: Capsule())
            .contentTransition(.numericText(value: Double(count)))
    }
}
