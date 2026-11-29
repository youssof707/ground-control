import SwiftUI

struct SchedulesScreen: View {
    @State private var store = SchedulesStore.shared
    @Environment(\.gOpenSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            GTopBar(title: "Schedules") {
                HStack(spacing: Theme.Space.s1) {
                    GConnectionDot()
                        .padding(.trailing, Theme.Space.s1)
                    GIconButton(GSymbol.gear, label: "Settings") { openSettings() }
                }
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            if !store.loaded { await store.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !store.loaded && store.schedules.isEmpty {
            GLoadingState(label: "Loading schedules")
        } else if let error = store.error, store.schedules.isEmpty {
            GEmptyState(icon: GSymbol.warning, title: "Couldn't load schedules", message: error, tone: .danger) {
                GButton("Try again", icon: GSymbol.refresh) { await store.load() }
            }
        } else if store.schedules.isEmpty {
            GRefreshableScroll(action: { await store.load() }) {
                GEmptyState(
                    icon: GSymbol.schedules,
                    title: "No scheduled jobs",
                    message: "Create a scheduled job in Ground Control on your Mac and it will show up here."
                )
                .padding(.top, 120)
            }
        } else {
            GRefreshableScroll(action: { await store.load() }) {
                LazyVStack(spacing: Theme.Space.s2) {
                    if let error = store.error {
                        GInlineError(error)
                    }
                    ForEach(store.schedules) { schedule in
                        ScheduleRow(schedule: schedule)
                    }
                }
                .padding(.horizontal, Theme.Space.s3)
                .padding(.top, Theme.Space.s3)
                .padding(.bottom, Theme.Space.s6)
            }
        }
    }
}

private struct ScheduleRow: View {
    let schedule: RemoteScheduleSummary
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: Theme.Space.s2) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: Theme.Space.s2) {
                        Text(schedule.name)
                            .font(Theme.Font.make(.base, .semibold))
                            .foregroundStyle(schedule.enabled ? Theme.Color.text : Theme.Color.textDim)
                            .lineLimit(2)
                        if schedule.running {
                            GPill("running", tone: .ok, spinning: true)
                        }
                    }
                    Text(schedule.timingLabel)
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textDim)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                GSwitch(isOn: schedule.enabled, error: $error) { enabled in
                    try await SchedulesStore.shared.setEnabled(schedule, enabled: enabled)
                }
                .padding(.top, -6)
                .padding(.trailing, -4)
                .accessibilityLabel("Enabled")
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 6) {
                    nextRun(now: context.date)
                    if let status = schedule.lastStatus {
                        lastStatus(status, now: context.date)
                    } else if let last = schedule.lastRunDate {
                        meta(GSymbol.clock, "Last ran \(RelativeTime.past(last, now: context.date))")
                    } else {
                        meta(GSymbol.clock, "Hasn't run yet")
                    }
                }
            }
            if error != nil {
                GInlineError(error)
            }
            HStack {
                Spacer(minLength: 0)
                GButton(
                    schedule.running ? "Running" : "Run now",
                    icon: GSymbol.play,
                    size: .sm,
                    disabled: schedule.running,
                    error: $error
                ) {
                    try await SchedulesStore.shared.run(schedule)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(schedule.running ? Theme.Color.okBorder : Theme.Color.border, lineWidth: Theme.Layout.hairline)
        )
        .animation(Theme.Motion.fast, value: error)
    }

    @ViewBuilder
    private func nextRun(now: Date) -> some View {
        if !schedule.enabled {
            meta("pause.circle", "Paused")
        } else if let next = schedule.nextRunDate {
            meta(GSymbol.schedules, "Next run \(RelativeTime.future(next, now: now))")
        } else {
            meta(GSymbol.schedules, "No upcoming run")
        }
    }

    private func lastStatus(_ status: RemoteScheduleStatus, now: Date) -> some View {
        let tone: GTone = switch status.color {
        case .green: .ok
        case .yellow: .warn
        case .red: .danger
        }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            GDot(color: tone.fg)
                .frame(width: 12)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(status.line)
                .font(Theme.Font.sm)
                .foregroundStyle(Theme.Color.textDim)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(RelativeTime.past(status.date, now: now))
                .font(Theme.Font.xs)
                .foregroundStyle(Theme.Color.textMute)
                .fixedSize()
        }
    }

    private func meta(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            GIcon(icon, size: 10, weight: .medium)
                .foregroundStyle(Theme.Color.textFaint)
                .frame(width: 12)
            Text(text)
                .font(Theme.Font.sm)
                .foregroundStyle(Theme.Color.textMute)
                .lineLimit(1)
        }
    }
}
