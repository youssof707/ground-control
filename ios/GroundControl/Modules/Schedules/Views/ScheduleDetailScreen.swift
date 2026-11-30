import SwiftUI

struct ScheduleDetailScreen: View {
    let scheduleId: String
    @State private var store = SchedulesStore.shared
    @State private var sessions = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var error: String?
    @State private var editOpen = false
    @State private var confirmDelete = false
    @State private var promptExpanded = false
    @Environment(ShellModel.self) private var shell

    private var schedule: RemoteScheduleSummary? { store.schedule(scheduleId) }

    var body: some View {
        let shell = shell
        VStack(spacing: 0) {
            topBar
            if let schedule {
                GRefreshableScroll(action: refresh) {
                    content(schedule)
                }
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

    private var topBar: some View {
        GTopBar(title: schedule?.name ?? "Scheduled job", subtitle: schedule?.timingLabel) {
            if let schedule {
                Menu {
                    if schedule.isEditable {
                        Button {
                            editOpen = true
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

    private func content(_ schedule: RemoteScheduleSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            if let error {
                GInlineError(error)
                    .transition(.opacity)
            }
            statusCard(schedule)
            latestRun(schedule)
            controlsCard(schedule)
            if schedule.isEditable {
                taskCard(schedule)
                babysitCard(schedule)
            }
        }
        .padding(Theme.Space.s3)
        .padding(.bottom, Theme.Space.s6)
        .animation(Theme.Motion.spring, value: schedule)
    }

    private func statusCard(_ schedule: RemoteScheduleSummary) -> some View {
        GCard(tone: statusBorder(schedule)) {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                HStack(spacing: Theme.Space.s2) {
                    ScheduleStatePill(schedule: schedule, pendingCount: pendingCount(schedule))
                    Spacer(minLength: 0)
                    runButton(schedule)
                }
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(alignment: .leading, spacing: Theme.Space.s2) {
                        if let status = schedule.lastStatus {
                            ScheduleStatusLine(status: status, now: context.date)
                        } else {
                            Text(schedule.running ? "Running now. Status appears when Claude reports." : "No status yet.")
                                .font(Theme.Font.sm)
                                .foregroundStyle(Theme.Color.textMute)
                        }
                        GDivider()
                        detailRow("Next run", ScheduleText.next(schedule, now: context.date))
                        detailRow("Last run", ScheduleText.last(schedule, now: context.date))
                    }
                }
                if let skip = ScheduleText.skip(schedule) {
                    Text(skip)
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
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

    @ViewBuilder
    private func latestRun(_ schedule: RemoteScheduleSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            sectionLabel("Latest run")
            if let sessionId = schedule.sessionId, let session = sessions.session(sessionId) {
                Button {
                    shell.push(.session(sessionId))
                } label: {
                    SessionRow(
                        session: session,
                        pendingCount: permissions.requests(for: sessionId).count,
                        pendingToolName: permissions.requests(for: sessionId).first?.toolName
                    )
                }
                .buttonStyle(GRowPressStyle())
                .transition(.opacity)
            } else {
                Text(schedule.sessionId == nil
                    ? "Runs show up here. Each run replaces the previous one."
                    : (schedule.running || !sessions.loaded ? "Loading the latest run" : "The last run's session is no longer on your Mac."))
                    .font(Theme.Font.md)
                    .foregroundStyle(Theme.Color.textMute)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Theme.Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.card)
                            .strokeBorder(Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline)
                    )
                    .transition(.opacity)
            }
        }
    }

    private func controlsCard(_ schedule: RemoteScheduleSummary) -> some View {
        GCard(padding: .none) {
            VStack(spacing: 0) {
                switchRow("On", detail: "Runs on its schedule while on.", isOn: schedule.enabled) { value in
                    try await store.setEnabled(schedule, enabled: value)
                }
                GDivider().padding(.leading, 14)
                switchRow(
                    "Always show status",
                    detail: "Keep it in the Mac sidebar even after you've read it.",
                    isOn: schedule.alwaysShowStatus ?? false,
                    disabled: schedule.alwaysShowStatus == nil
                ) { value in
                    try await store.setAlwaysShow(schedule, alwaysShow: value)
                }
            }
        }
    }

    private func taskCard(_ schedule: RemoteScheduleSummary) -> some View {
        GCard(title: "Task") {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                Button {
                    withAnimation(Theme.Motion.spring) { promptExpanded.toggle() }
                } label: {
                    Text(schedule.prompt ?? "")
                        .font(Theme.Font.md)
                        .foregroundStyle(Theme.Color.text)
                        .lineSpacing(2)
                        .lineLimit(promptExpanded ? nil : 4)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(promptExpanded ? "Collapses the prompt" : "Shows the full prompt")
                GDivider()
                detailRow("Folder", schedule.folderName ?? "", mono: true)
                detailRow("Model", ModelLabel.text(schedule.model, models: store.models))
                detailRow("Chime", chimeText(schedule))
            }
        }
    }

    private func babysitCard(_ schedule: RemoteScheduleSummary) -> some View {
        let config = schedule.babysit ?? .empty
        return GCard(title: "Babysitter", tone: config.isArmed ? Theme.Color.babysitBorder : nil) {
            GButton("Edit", variant: .ghost, size: .sm) { editOpen = true }
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                detailRow("Permission requests", BabysitText.gate(config.permission), tone: config.permission == .none ? nil : .babysit)
                detailRow("Questions", BabysitText.question(config.question), tone: config.question == .none ? nil : .babysit)
                detailRow("Auto-resume", config.autoResume ? "On" : "Off", tone: config.autoResume ? .babysit : nil)
            }
        }
    }

    private func switchRow(
        _ title: String,
        detail: String,
        isOn: Bool,
        disabled: Bool = false,
        onChange: @escaping (Bool) async throws -> Void
    ) -> some View {
        HStack(spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Theme.Font.make(.base, .medium))
                    .foregroundStyle(Theme.Color.text)
                Text(detail)
                    .font(Theme.Font.sm)
                    .foregroundStyle(Theme.Color.textMute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            GSwitch(isOn: isOn, disabled: disabled, error: $error, onChange: onChange)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func detailRow(_ label: String, _ value: String, mono: Bool = false, tone: GTone? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Text(label)
                .font(Theme.Font.md)
                .foregroundStyle(Theme.Color.textMute)
            Spacer(minLength: Theme.Space.s2)
            Text(value)
                .font(mono ? Theme.Font.mono(12.5) : Theme.Font.make(.md, .medium))
                .foregroundStyle(tone?.fg ?? Theme.Color.textDim)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(Theme.Font.make(.xs, .semibold))
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(Theme.Color.textMute)
            .padding(.horizontal, Theme.Space.s1)
    }

    private func chimeText(_ schedule: RemoteScheduleSummary) -> String {
        switch (schedule.chimeOnYellow ?? false, schedule.chimeOnRed ?? false) {
        case (true, true): "Yellow and red"
        case (true, false): "Yellow"
        case (false, true): "Red"
        case (false, false): "Off"
        }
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

    private func refresh() async {
        async let schedules: Void = store.load()
        async let sessionList: Void = sessions.load()
        async let requests: Void = permissions.load()
        _ = await (schedules, sessionList, requests)
    }
}

enum BabysitText {
    static func gate(_ rule: BabysitGateRule) -> String {
        switch rule {
        case .none: "Do nothing"
        case .approve: "Approve"
        case .deny: "Deny"
        }
    }

    static func question(_ rule: BabysitQuestionRule) -> String {
        switch rule {
        case .none: "Do nothing"
        case .answer: "Answer"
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
