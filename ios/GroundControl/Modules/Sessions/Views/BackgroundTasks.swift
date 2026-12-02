import Inject
import SwiftUI

struct BackgroundTasksSheet: View {
    let sessionId: String
    let liveCount: Int
    @State private var tasks: [RemoteBackgroundTask]?
    @State private var error: String?
    @State private var stopping: Set<String> = []

    @ObserveInjection var inject
    var body: some View {
        content
            .animation(Theme.Motion.spring, value: tasks)
            .task { await load() }
            .onChange(of: liveCount) { Task { await load() } }
            .enableInjection()
    }

    @ViewBuilder
    private var content: some View {
        if let tasks {
            if tasks.isEmpty {
                Text("No background tasks running.")
                    .font(Theme.Font.make(.sm))
                    .italic()
                    .foregroundStyle(Theme.Color.textMute)
                    .padding(.vertical, Theme.Space.s2)
                    .transition(.opacity)
            } else {
                VStack(spacing: Theme.Space.s2) {
                    if let error { GInlineError(error) }
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(spacing: Theme.Space.s2) {
                            ForEach(tasks) { task in
                                row(task, now: context.date)
                                    .transition(.opacity)
                            }
                        }
                    }
                }
            }
        } else if let error {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                GInlineError(error)
                GButton("Try again", icon: GSymbol.refresh, size: .sm) { await load() }
            }
            .transition(.opacity)
        } else {
            HStack(spacing: 10) {
                GSpinner()
                Text("Loading tasks")
                    .font(Theme.Font.make(.sm))
                    .foregroundStyle(Theme.Color.textMute)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func row(_ task: RemoteBackgroundTask, now: Date) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.s2) {
            VStack(alignment: .leading, spacing: 4) {
                Text(task.description.isEmpty ? "Background task" : task.description)
                    .font(Theme.Font.make(.sm, .medium))
                    .foregroundStyle(Theme.Color.text)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(meta(task, now: now))
                    .font(Theme.Font.mono(11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.Color.textMute)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !task.isScheduled {
                if stopping.contains(task.id) {
                    GSpinner()
                        .frame(height: 32)
                } else {
                    GButton("Stop", variant: .danger, size: .sm, error: $error) { try await stop(task) }
                }
            }
        }
        .padding(.horizontal, Theme.Space.s3)
        .padding(.vertical, 10)
        .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.button)
                .strokeBorder(Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline)
        )
    }

    private func meta(_ task: RemoteBackgroundTask, now: Date) -> String {
        var parts = [task.kind]
        if let schedule = task.schedule { parts.append(schedule) }
        let nowMs = now.timeIntervalSince1970 * 1000
        if task.isScheduled {
            if let dueAt = task.dueAt {
                let left = Int(((dueAt - nowMs) / 1000).rounded(.up))
                let countdown = left > 0 ? "in \(Self.elapsed(left))" : "due"
                parts.append(task.type == "cron" ? "next \(countdown)" : countdown)
            }
        } else if task.startedAt > 0 {
            parts.append(Self.elapsed(Int((nowMs - task.startedAt) / 1000)))
        }
        return parts.joined(separator: " · ")
    }

    private static func elapsed(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(String(format: "%02d", s % 60))s" }
        return "\(s / 3600)h \(String(format: "%02d", (s % 3600) / 60))m"
    }

    private func load() async {
        do {
            tasks = try await SessionsRepository.tasks(sessionId)
            stopping.formIntersection(Set(tasks?.map(\.id) ?? []))
            error = nil
        } catch {
            if tasks == nil { self.error = GError.message(error) }
        }
    }

    private func stop(_ task: RemoteBackgroundTask) async throws {
        stopping.insert(task.id)
        do {
            try await SessionsRepository.stopTask(sessionId, taskId: task.id)
        } catch {
            stopping.remove(task.id)
            GHaptics.error()
            throw error
        }
        GHaptics.medium()
        try? await Task.sleep(for: .milliseconds(600))
        await load()
    }
}
