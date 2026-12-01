import SwiftUI

struct SchedulesScreen: View {
    @State private var store = SchedulesStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var newOpen = false
    @State private var actionError: String?
    @State private var pendingDelete: RemoteScheduleSummary?
    @State private var editing: RemoteScheduleSummary?
    @AppStorage("schedules.collapsedGroups") private var collapsedRaw = ""
    @Environment(ShellModel.self) private var shell

    private enum Phase: Hashable { case loading, failed, empty, list }

    private var phase: Phase {
        if !store.loaded && store.schedules.isEmpty { return .loading }
        if store.error != nil && store.schedules.isEmpty { return .failed }
        return store.schedules.isEmpty ? .empty : .list
    }

    var body: some View {
        let shell = shell
        VStack(spacing: 0) {
            GTopBar(title: "Schedules") {
                HStack(spacing: Theme.Space.s1) {
                    GConnectionDot()
                        .padding(.trailing, Theme.Space.s1)
                    GIconButton(GSymbol.gear, label: "Settings") { shell.push(.settings) }
                    GButton("New", icon: GSymbol.plus, variant: .primary, size: .sm) { newOpen = true }
                }
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(Theme.Motion.overlay, value: phase)
        }
        .task {
            if !store.loaded { await store.load() }
        }
        .gSheet(isPresented: $newOpen, title: "New scheduled job") { dismiss in
            ScheduleFormSheet(editing: nil) { schedule in
                dismiss()
                shell.push(.schedule(schedule.id))
            }
        }
        .gSheet(isPresented: editingBinding, title: "Edit scheduled job") { dismiss in
            if let editing {
                ScheduleFormSheet(editing: editing) { _ in dismiss() }
            }
        }
        .gConfirm(
            isPresented: deleteBinding,
            title: "Delete \(pendingDelete?.name ?? "scheduled job")?",
            message: "It stops running. Its last session stays on your Mac.",
            confirmLabel: "Delete"
        ) {
            guard let schedule = pendingDelete else { return }
            try await store.remove(schedule)
            GHaptics.success()
        }
    }

    private var editingBinding: Binding<Bool> {
        Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private var collapsed: Set<String> {
        Set(collapsedRaw.split(separator: "\n").map(String.init))
    }

    private func toggleGroup(_ id: String) {
        var next = collapsed
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        GHaptics.light()
        withAnimation(Theme.Motion.spring) {
            collapsedRaw = next.sorted().joined(separator: "\n")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            GLoadingState(label: "Loading schedules")
                .transition(.opacity)
        case .failed:
            GEmptyState(icon: GSymbol.warning, title: "Couldn't load schedules", message: store.error, tone: .danger) {
                GButton("Try again", icon: GSymbol.refresh) { await store.load() }
            }
            .transition(.opacity)
        case .empty:
            GRefreshableScroll(action: { await store.load() }) {
                GEmptyState(
                    icon: GSymbol.schedules,
                    title: "No scheduled jobs",
                    message: "Run a prompt on a timer: once, every few minutes, daily or on chosen weekdays."
                ) {
                    GButton("New scheduled job", icon: GSymbol.plus, variant: .primary) { newOpen = true }
                }
                .padding(.top, 120)
            }
            .transition(.opacity)
        case .list:
            list
                .transition(.opacity)
        }
    }

    private var list: some View {
        let sections = ScheduleSection.build(store.schedules)
        let collapsed = collapsed
        let order = sections.flatMap { section in
            ["s:" + section.id] + (collapsed.contains(section.id) ? [] : section.schedules.map { "r:" + $0.id })
        }
        return GRefreshableScroll(action: { await store.load() }) {
            LazyVStack(alignment: .leading, spacing: Theme.Space.s2) {
                if let error = store.error ?? actionError {
                    GInlineError(error)
                }
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    if let group = section.group {
                        let folded = collapsed.contains(section.id)
                        ScheduleGroupHeader(group: group, count: section.schedules.count, collapsed: folded) {
                            toggleGroup(section.id)
                        }
                        .padding(.top, index > 0 ? Theme.Space.s3 : 0)
                        .transition(.opacity)
                        if !folded {
                            ForEach(section.schedules) { row($0) }
                        }
                    } else {
                        ForEach(section.schedules) { row($0) }
                    }
                }
            }
            .padding(.horizontal, Theme.Space.s3)
            .padding(.top, Theme.Space.s3)
            .padding(.bottom, Theme.Space.s6)
            .animation(Theme.Motion.list, value: order)
            .animation(Theme.Motion.spring, value: store.error ?? actionError)
        }
    }

    private func row(_ schedule: RemoteScheduleSummary) -> some View {
        Button {
            shell.push(.schedule(schedule.id))
        } label: {
            ScheduleRow(schedule: schedule, pendingCount: pendingCount(schedule))
        }
        .buttonStyle(GRowPressStyle())
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Theme.Radius.card))
        .contextMenu {
            if schedule.running {
                Button(role: .destructive) {
                    perform { try await store.stop(schedule) }
                } label: {
                    Label("Stop", systemImage: GSymbol.stop)
                }
            } else {
                Button {
                    perform { try await store.run(schedule) }
                } label: {
                    Label("Run now", systemImage: GSymbol.play)
                }
            }
            Button {
                perform { try await store.setEnabled(schedule, enabled: !schedule.enabled) }
            } label: {
                Label(schedule.enabled ? "Pause" : "Resume", systemImage: schedule.enabled ? "pause" : GSymbol.play)
            }
            if schedule.isEditable {
                Button {
                    editing = schedule
                } label: {
                    Label("Edit", systemImage: GSymbol.pencil)
                }
            }
            if schedule.lastStatus != nil {
                Button {
                    perform { try await store.clearStatus(schedule) }
                } label: {
                    Label("Clear status", systemImage: "circle.slash")
                }
            }
            Divider()
            Button(role: .destructive) {
                pendingDelete = schedule
            } label: {
                Label("Delete", systemImage: GSymbol.trash)
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        actionError = nil
        Task {
            do {
                try await work()
                GHaptics.success()
            } catch {
                GHaptics.error()
                actionError = GError.message(error)
            }
        }
    }

    private func pendingCount(_ schedule: RemoteScheduleSummary) -> Int {
        guard let sessionId = schedule.sessionId else { return 0 }
        return permissions.requests(for: sessionId).count
    }
}

struct ScheduleSection: Identifiable {
    let id: String
    let group: RemoteSessionGroup?
    let schedules: [RemoteScheduleSummary]

    static func build(_ schedules: [RemoteScheduleSummary]) -> [ScheduleSection] {
        var order: [String] = []
        var groups: [String: RemoteSessionGroup] = [:]
        var members: [String: [RemoteScheduleSummary]] = [:]
        for schedule in schedules {
            let id = schedule.group.map { "group:" + $0.id } ?? "ungrouped"
            if members[id] == nil {
                order.append(id)
                groups[id] = schedule.group
            }
            members[id, default: []].append(schedule)
        }
        let built = order.map { ScheduleSection(id: $0, group: groups[$0], schedules: members[$0] ?? []) }
        return built.filter { $0.group == nil } + built.filter { $0.group != nil }
    }
}

struct ScheduleGroupHeader: View {
    let group: RemoteSessionGroup
    let count: Int
    let collapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        let tint = group.color.label
        Button(action: onToggle) {
            HStack(spacing: 7) {
                GIcon(GSymbol.chevronRight, size: 9)
                    .foregroundStyle(Theme.Color.textFaint)
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .frame(width: 12)
                GIcon(GSymbol.group, size: 10.5, weight: .medium)
                    .foregroundStyle(tint)
                Text(group.name)
                    .font(Theme.Font.make(.sm, .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(count)")
                    .font(Theme.Font.mono(11))
                    .foregroundStyle(Theme.Color.textFaint)
                    .contentTransition(.numericText(value: Double(count)))
                Spacer(minLength: Theme.Space.s2)
            }
            .padding(.horizontal, Theme.Space.s1)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(GPressStyle(pressedOpacity: 0.6))
        .accessibilityLabel("\(group.name), \(count == 1 ? "1 scheduled job" : "\(count) scheduled jobs")")
        .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
        .animation(Theme.Motion.spring, value: collapsed)
    }
}

struct ScheduleRow: View {
    let schedule: RemoteScheduleSummary
    var pendingCount: Int

    var body: some View {
        let needsYou = pendingCount > 0
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: Theme.Space.s3) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(schedule.name)
                        .font(Theme.Font.make(.base, .semibold))
                        .foregroundStyle(schedule.enabled ? Theme.Color.text : Theme.Color.textDim)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(schedule.timingLabel)
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textDim)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ScheduleStatePill(schedule: schedule, pendingCount: pendingCount)
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 6) {
                    if let status = schedule.lastStatus {
                        ScheduleStatusLine(status: status, now: context.date)
                    }
                    HStack(spacing: 6) {
                        GIcon(schedule.enabled ? GSymbol.clock : "pause.circle", size: 10, weight: .medium)
                            .foregroundStyle(Theme.Color.textFaint)
                        Text(ScheduleText.next(schedule, now: context.date))
                            .font(Theme.Font.sm)
                            .foregroundStyle(Theme.Color.textMute)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                        if let folder = schedule.folderName {
                            Text("·")
                                .font(Theme.Font.sm)
                                .foregroundStyle(Theme.Color.textFaint)
                            Text(folder)
                                .font(Theme.Font.mono(11.5))
                                .foregroundStyle(Theme.Color.textMute)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                        if schedule.babysit?.isArmed == true {
                            GIcon(GSymbol.babysit, size: 10.5, weight: .medium)
                                .foregroundStyle(Theme.Color.babysit)
                                .accessibilityLabel("Babysitter on")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(
                    needsYou ? Theme.Color.warnBorder : (schedule.running ? Theme.Color.okBorder : Theme.Color.border),
                    lineWidth: Theme.Layout.hairline
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .animation(Theme.Motion.spring, value: schedule.running)
        .animation(Theme.Motion.spring, value: schedule.enabled)
        .animation(Theme.Motion.spring, value: schedule.lastStatus)
        .animation(Theme.Motion.spring, value: pendingCount)
    }
}

struct ScheduleStatePill: View {
    let schedule: RemoteScheduleSummary
    var pendingCount: Int

    var body: some View {
        Group {
            if pendingCount > 0 {
                GPill(pendingCount == 1 ? "1 request" : "\(pendingCount) requests", tone: .warn, icon: GSymbol.warning)
            } else if schedule.running {
                GPill("running", tone: .ok, spinning: true)
            } else if !schedule.enabled {
                GPill("paused", tone: .muted)
            } else {
                GPill("on", tone: .accent, dot: true)
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.85)))
    }
}

struct ScheduleStatusLine: View {
    let status: RemoteScheduleStatus
    let now: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            GDot(color: ScheduleText.tone(status.color).fg)
                .frame(width: 10)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(status.line)
                .font(Theme.Font.sm)
                .foregroundStyle(Theme.Color.textDim)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(RelativeTime.past(status.date, now: now))
                .font(Theme.Font.xs)
                .foregroundStyle(Theme.Color.textMute)
                .fixedSize()
        }
    }
}

enum ScheduleText {
    static func tone(_ color: ScheduleStatusColor) -> GTone {
        switch color {
        case .green: .ok
        case .yellow: .warn
        case .red: .danger
        }
    }

    static func next(_ schedule: RemoteScheduleSummary, now: Date) -> String {
        if !schedule.enabled { return "Paused" }
        if let next = schedule.nextRunDate { return "Next \(RelativeTime.future(next, now: now))" }
        return "No upcoming run"
    }

    static func last(_ schedule: RemoteScheduleSummary, now: Date) -> String {
        guard let last = schedule.lastRunDate else { return "Hasn't run yet" }
        return RelativeTime.past(last, now: now)
    }

    static func skip(_ schedule: RemoteScheduleSummary) -> String? {
        if let error = schedule.lastError, !error.isEmpty { return error }
        switch schedule.lastSkipReason {
        case "busy": return "Skipped the last run because the previous one was still going."
        case "usageLimit": return "Skipped the last run because of the usage limit."
        default: return nil
        }
    }
}
