import Inject
import SwiftUI

struct ScheduleDetailScreen: View {
    let scheduleId: String
    @State private var store = SchedulesStore.shared
    @State private var sessions = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var error: String?
    @State private var editOpen = false
    @State private var confirmDelete = false
    @Environment(ShellModel.self) private var shell

    private var schedule: RemoteScheduleSummary? { store.schedule(scheduleId) }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shell = shell
            VStack(spacing: 0) {
                topBar
                if let schedule {
                    run(schedule)
                        .transition(.opacity)
                } else if store.loaded {
                    GEmptyState(
                        icon: GSymbol.schedules,
                        title: "Scheduled job deleted",
                        message: "This scheduled job no longer exists on your Mac."
                    ) {
                        GButton("Back to schedules", icon: GSymbol.chevronLeft) { shell.back() }
                    }
                    .frame(maxHeight: .infinity)
                    .transition(.opacity)
                } else {
                    GLoadingState(label: "Loading scheduled job")
                        .frame(maxHeight: .infinity)
                        .transition(.opacity)
                }
            }
            .animation(Theme.Motion.overlay, value: schedule == nil)
            .animation(Theme.Motion.overlay, value: schedule?.sessionId)
            .animation(Theme.Motion.spring, value: error)
            .task {
                if !store.loaded { await store.load() }
                if !sessions.loaded { await sessions.load() }
                if !permissions.loaded { await permissions.load() }
            }
            .task(id: schedule?.sessionId) {
                guard let sessionId = schedule?.sessionId, sessions.session(sessionId) == nil else { return }
                await sessions.load()
            }
            .gSheet(isPresented: $editOpen, title: "Edit scheduled job") { dismiss in
                if let schedule {
                    ScheduleFormSheet(editing: schedule) { _ in dismiss() }
                }
            }
            .gConfirm(
                isPresented: $confirmDelete,
                title: "Delete \(schedule?.name ?? "scheduled job")?",
                message: "It stops running. Its last session stays on your Mac.",
                confirmLabel: "Delete"
            ) {
                guard let schedule else { return }
                try await store.remove(schedule)
                GHaptics.success()
                shell.back()
            }
        }
        .enableInjection()
    }

    private var topBar: some View {
        GTopBar(title: schedule?.name ?? "Scheduled job", subtitle: schedule?.timingLabel, divider: schedule == nil) {
            if let schedule {
                Menu {
                    if schedule.lastStatus != nil {
                        Button {
                            perform { try await store.clearStatus(schedule) }
                        } label: {
                            Label("Clear status", systemImage: "circle.slash")
                        }
                        Divider()
                    }
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete", systemImage: GSymbol.trash)
                    }
                } label: {
                    GIcon(GSymbol.ellipsis, size: 15)
                        .foregroundStyle(Theme.Color.textDim)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More")
            }
        }
    }

    @ViewBuilder
    private func run(_ schedule: RemoteScheduleSummary) -> some View {
        if let sessionId = schedule.sessionId, !isGone(sessionId, schedule: schedule) {
            SessionConversation(sessionId: sessionId, actionError: $error, backLabel: "Back to schedules") {
                card(schedule)
            }
            .id(sessionId)
        } else {
            VStack(spacing: 0) {
                card(schedule)
                if let error {
                    GInlineError(error)
                        .padding(.horizontal, Theme.Space.s3)
                        .padding(.top, Theme.Space.s2)
                        .transition(.opacity)
                }
                GEmptyState(
                    icon: GSymbol.sessions,
                    title: schedule.sessionId == nil ? "No runs yet" : "Last run is gone",
                    message: schedule.sessionId == nil
                        ? "Each run opens here. Run it now to start one."
                        : "The last run's session is no longer on your Mac."
                )
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func isGone(_ sessionId: String, schedule: RemoteScheduleSummary) -> Bool {
        sessions.loaded && !schedule.running && sessions.session(sessionId) == nil
    }

    private func card(_ schedule: RemoteScheduleSummary) -> some View {
        GCard(padding: .sm, tone: statusBorder(schedule)) {
            VStack(alignment: .leading, spacing: 10) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: Theme.Space.s2) {
                            Text(ScheduleText.next(schedule, now: context.date))
                                .font(Theme.Font.sm)
                                .foregroundStyle(Theme.Color.textMute)
                                .lineLimit(1)
                                .contentTransition(.numericText())
                            Spacer(minLength: 0)
                            runButton(schedule)
                        }
                        if let status = schedule.lastStatus {
                            ScheduleStatusLine(status: status, now: context.date)
                        }
                    }
                }
                if let skip = ScheduleText.skip(schedule) {
                    Text(skip)
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
                GDivider()
                HStack(spacing: Theme.Space.s3) {
                    toggle("On", label: "Run on schedule", isOn: schedule.enabled) { value in
                        try await store.setEnabled(schedule, enabled: value)
                    }
                    toggle(
                        "Always show",
                        label: "Always show status",
                        isOn: schedule.alwaysShowStatus ?? false,
                        disabled: schedule.alwaysShowStatus == nil
                    ) { value in
                        try await store.setAlwaysShow(schedule, alwaysShow: value)
                    }
                    Spacer(minLength: 0)
                    if schedule.isEditable {
                        GButton("Edit", icon: GSymbol.pencil, variant: .ghost, size: .sm) { editOpen = true }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Space.s3)
        .padding(.top, Theme.Space.s1)
        .padding(.bottom, Theme.Space.s3)
        .background(Theme.Color.bg)
        .overlay(alignment: .bottom) { GDivider() }
        .animation(Theme.Motion.spring, value: schedule)
    }

    private func toggle(
        _ title: String,
        label: String,
        isOn: Bool,
        disabled: Bool = false,
        onChange: @escaping (Bool) async throws -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(Theme.Font.make(.sm, .medium))
                .foregroundStyle(Theme.Color.textDim)
                .lineLimit(1)
                .fixedSize()
            GSwitch(isOn: isOn, disabled: disabled, error: $error, onChange: onChange)
                .accessibilityLabel(label)
        }
    }

    private func runButton(_ schedule: RemoteScheduleSummary) -> some View {
        ZStack {
            if schedule.running {
                GButton("Stop", icon: GSymbol.stop, variant: .danger, size: .sm, error: $error) {
                    try await haptic { try await store.stop(schedule) }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else {
                GButton("Run now", icon: GSymbol.play, variant: .primary, size: .sm, error: $error) {
                    try await haptic { try await store.run(schedule) }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(Theme.Motion.spring, value: schedule.running)
    }

    private func statusBorder(_ schedule: RemoteScheduleSummary) -> Color? {
        if pendingCount(schedule) > 0 { return Theme.Color.warnBorder }
        if schedule.running { return Theme.Color.okBorder }
        return nil
    }

    private func pendingCount(_ schedule: RemoteScheduleSummary) -> Int {
        guard let sessionId = schedule.sessionId else { return 0 }
        return permissions.requests(for: sessionId).count
    }

    private func haptic(_ work: () async throws -> Void) async throws {
        do {
            try await work()
            GHaptics.success()
        } catch {
            GHaptics.error()
            throw error
        }
    }

    private func perform(_ work: @escaping () async throws -> Void) {
        error = nil
        Task {
            do {
                try await haptic(work)
            } catch {
                self.error = GError.message(error)
            }
        }
    }
}

enum ModelLabel {
    static func text(_ value: String?, models: [RemoteModel]?) -> String {
        guard let value, !value.isEmpty else { return "Default" }
        if let match = models?.first(where: { $0.value == value }) { return match.displayName }
        return value
    }
}
