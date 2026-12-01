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

struct SessionSectionHeader: View {
    let section: SessionSection
    let collapsed: Bool
    let onToggle: () -> Void
    var onNew: ((String) -> Void)?

    private var icon: String {
        switch section.kind {
        case .folder: GSymbol.folder
        case .worktree: GSymbol.branch
        case .group: GSymbol.group
        }
    }

    var body: some View {
        let tint = section.color.label
        HStack(spacing: Theme.Space.s1) {
            toggle(tint: tint)
            if let onNew, let cwd = section.cwd {
                GIconButton(GSymbol.plus, label: "New session in \(section.title)", size: .sm) { onNew(cwd) }
            }
        }
    }

    private func toggle(tint: Color) -> some View {
        Button(action: onToggle) {
            HStack(spacing: 7) {
                GIcon(GSymbol.chevronRight, size: 9)
                    .foregroundStyle(Theme.Color.textFaint)
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .frame(width: 12)
                GIcon(icon, size: 10.5, weight: .medium)
                    .foregroundStyle(tint)
                Text(section.title)
                    .font(Theme.Font.make(.sm, .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: Theme.Space.s2)
                if collapsed && section.running > 0 {
                    HStack(spacing: 5) {
                        GTypingDots(color: Theme.Color.ok)
                            .scaleEffect(0.8)
                        Text("\(section.running) running")
                            .font(Theme.Font.make(.xs, .medium))
                            .foregroundStyle(Theme.Color.ok)
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, Theme.Space.s1)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(GPressStyle(pressedOpacity: 0.6))
        .accessibilityLabel(section.title)
        .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
        .animation(Theme.Motion.spring, value: collapsed)
    }
}
