import Inject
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

    @ObserveInjection var inject
    var body: some View {
        Group {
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
        .enableInjection()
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
            LazyVStack(alignment: .leading, spacing: 10) {
                if let error = store.error ?? actionError {
                    GInlineError(error)
                        .padding(.horizontal, Theme.Space.s1)
                }
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    if let group = section.group {
                        let folded = collapsed.contains(section.id)
                        ScheduleGroupHeader(group: group, count: section.schedules.count, collapsed: folded) {
                            toggleGroup(section.id)
                        }
                        .padding(.top, index > 0 ? 10 : 0)
                        .transition(.opacity)
                        if !folded {
                            ForEach(section.schedules) { row($0) }
                        }
                    } else {
                        ForEach(section.schedules) { row($0) }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, Theme.Space.s3)
            .padding(.bottom, Theme.Space.s6)
            .animation(Theme.Motion.list, value: order)
            .animation(Theme.Motion.spring, value: store.error ?? actionError)
        }
    }

    private func row(_ schedule: RemoteScheduleSummary) -> some View {
        ZStack(alignment: .topTrailing) {
            card(schedule)
            GSwitch(isOn: schedule.enabled, error: $actionError) { enabled in
                try await store.setEnabled(schedule, enabled: enabled)
                GHaptics.success()
            }
            .scaleEffect(ScheduleRow.switchScale)
            .frame(width: ScheduleRow.switchSize.width, height: ScheduleRow.switchSize.height)
            .padding(.trailing, ScheduleRow.inset - 2)
            .padding(.top, ScheduleRow.topInset)
            .accessibilityLabel(schedule.enabled ? "Pause \(schedule.name)" : "Resume \(schedule.name)")
        }
        .transition(.opacity)
    }

    private func card(_ schedule: RemoteScheduleSummary) -> some View {
        Button {
            shell.push(.schedule(schedule.id))
        } label: {
            ScheduleRow(
                schedule: schedule,
                pendingCount: pendingCount(schedule),
                pendingToolName: schedule.sessionId.flatMap { permissions.requests(for: $0).first?.toolName }
            )
        }
        .buttonStyle(GRowPressStyle(radius: ScheduleRow.radius))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: ScheduleRow.radius, style: .continuous))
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

    @ObserveInjection var inject
    var body: some View {
        Group {
            let tint = group.color.label
            Button(action: onToggle) {
                HStack(spacing: 8) {
                    GIcon(GSymbol.chevronRight, size: 9, weight: .semibold)
                        .foregroundStyle(Theme.Color.textMute)
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                        .frame(width: 11)
                    Text(group.name)
                        .font(Theme.Font.make(.xs, .semibold))
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(count)")
                        .font(Theme.Font.make(.xs, .semibold))
                        .foregroundStyle(Theme.Color.textMute)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(count)))
                    Spacer(minLength: Theme.Space.s2)
                }
                .padding(.horizontal, 6)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(GPressStyle(pressedOpacity: 0.6))
            .accessibilityLabel("\(group.name), \(count == 1 ? "1 scheduled job" : "\(count) scheduled jobs")")
            .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
            .animation(Theme.Motion.spring, value: collapsed)
        }
        .enableInjection()
    }
}

struct ScheduleRow: View {
    static let radius: CGFloat = 16
    static let inset: CGFloat = 16
    static let topInset: CGFloat = 13
    static let switchScale: CGFloat = 0.8
    static let switchSize = CGSize(width: 41, height: 25)

    let schedule: RemoteScheduleSummary
    var pendingCount: Int
    var pendingToolName: String?

    private var needsYou: Bool { pendingCount > 0 }

    private var stroke: Color {
        if needsYou { return Theme.Color.warnBorder }
        if schedule.running { return Theme.Color.okBorder }
        return Theme.Color.borderSoft
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 7) {
                        header(now: context.date)
                        meta
                    }
                    .padding(.horizontal, Self.inset)
                    .padding(.top, Self.topInset)
                    .padding(.bottom, schedule.lastStatus == nil ? 14 : 12)
                    if let status = schedule.lastStatus {
                        ScheduleStatusLine(status: status, now: context.date)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.Color.surfaceLow)
                            .overlay(alignment: .top) { GDivider() }
                            .transition(.opacity)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    Theme.Color.surface
                    if needsYou { Theme.Color.warn.opacity(0.06) }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(stroke, lineWidth: 1))
            .opacity(schedule.enabled ? 1 : 0.7)
            .contentShape(shape)
            .animation(Theme.Motion.spring, value: schedule.running)
            .animation(Theme.Motion.spring, value: schedule.enabled)
            .animation(Theme.Motion.spring, value: schedule.lastStatus)
            .animation(Theme.Motion.spring, value: pendingCount)
        }
        .enableInjection()
    }

    private func header(now: Date) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.s2) {
            Text(schedule.name)
                .font(Theme.Font.of(15, .semibold))
                .foregroundStyle(schedule.enabled ? Theme.Color.text : Theme.Color.textDim)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(minHeight: Self.switchSize.height, alignment: .leading)
            state(now: now)
            Spacer(minLength: Theme.Space.s2)
            Color.clear
                .frame(width: Self.switchSize.width, height: Self.switchSize.height)
        }
    }

    @ViewBuilder
    private func state(now: Date) -> some View {
        if needsYou {
            GPill(waitingLabel, tone: .warn, dot: true)
                .fixedSize()
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        } else if schedule.running {
            GPill("Running", tone: .ok, dot: true, pulse: true)
                .fixedSize()
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        } else if schedule.enabled, let next = schedule.nextRunDate {
            let label = RelativeTime.future(next, now: now)
            Text(label)
                .font(Theme.Font.sm)
                .foregroundStyle(Theme.Color.textMute)
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(Theme.Motion.spring, value: label)
                .fixedSize()
                .accessibilityLabel("Next run \(label)")
            .transition(.opacity)
        }
    }

    private var meta: some View {
        HStack(spacing: 6) {
            Text(schedule.timingLabel)
                .font(Theme.Font.sm)
                .foregroundStyle(Theme.Color.textMute)
                .lineLimit(1)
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
        }
    }

    private var waitingLabel: String {
        guard let pendingToolName else { return "Needs input" }
        if pendingToolName == "ExitPlanMode" { return "Planning complete" }
        return "Needs input"
    }
}

struct ScheduleStatusLine: View {
    let status: RemoteScheduleStatus
    let now: Date

    @ObserveInjection var inject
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
        .enableInjection()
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
