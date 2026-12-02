import Inject
import SwiftUI

struct SessionGitBar: View {
    let sessionId: String
    @State private var store = SessionsStore.shared
    @State private var git: RemoteSessionGit?

    private var session: RemoteSessionSummary? { store.session(sessionId) }

    private var refreshKey: String {
        guard let session else { return sessionId }
        return "\(sessionId)|\(session.status.rawValue)|\(session.updatedAt)"
    }

    @ObserveInjection var inject
    var body: some View {
        VStack(spacing: 0) {
            if let git {
                bar(git)
                    .padding(.horizontal, Theme.Space.s4)
                    .padding(.bottom, Theme.Space.s2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.Color.bg)
        .clipped()
        .animation(Theme.Motion.spring, value: git)
        .task(id: refreshKey) { await load() }
        .enableInjection()
    }

    private func load() async {
        guard let next = try? await SessionsRepository.git(sessionId) else { return }
        git = next
    }

    private func bar(_ git: RemoteSessionGit) -> some View {
        HStack(spacing: Theme.Space.s2) {
            GIcon(GSymbol.branch, size: 11)
                .foregroundStyle(Theme.Color.accent)
                .frame(width: 14)
            branchLabel(git)
                .layoutPriority(1)
            Spacer(minLength: Theme.Space.s3)
            changes(git.changed)
        }
        .padding(.horizontal, Theme.Space.s3)
        .frame(height: 32)
        .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.button)
                .strokeBorder(Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(git))
    }

    @ViewBuilder
    private func branchLabel(_ git: RemoteSessionGit) -> some View {
        if let branch = git.branch {
            Text(branch)
                .font(Theme.Font.mono(12, .medium))
                .foregroundStyle(Theme.Color.text)
                .lineLimit(1)
                .truncationMode(.middle)
        } else {
            HStack(spacing: 6) {
                Text(shortHead(git.head))
                    .font(Theme.Font.mono(12, .medium))
                    .foregroundStyle(Theme.Color.textDim)
                Text("detached")
                    .font(Theme.Font.of(11.5))
                    .foregroundStyle(Theme.Color.textMute)
            }
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private func changes(_ count: Int) -> some View {
        Group {
            if count > 0 {
                HStack(spacing: 6) {
                    GDot(color: Theme.Color.warn, ring: Theme.Color.warnSoft)
                    ViewThatFits(in: .horizontal) {
                        countText(count, long: true)
                        countText(count, long: false)
                    }
                }
                .foregroundStyle(Theme.Color.warn)
            } else {
                HStack(spacing: 5) {
                    GIcon(GSymbol.check, size: 9, weight: .bold)
                    Text("Clean")
                        .font(Theme.Font.of(11.5, .medium))
                }
                .foregroundStyle(Theme.Color.textMute)
            }
        }
        .fixedSize()
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
        .animation(Theme.Motion.spring, value: count)
    }

    private func countText(_ count: Int, long: Bool) -> some View {
        Text(long ? (count == 1 ? "1 file changed" : "\(count) files changed") : "\(count) changed")
            .font(Theme.Font.of(11.5, .medium))
            .monospacedDigit()
            .tracking(0.1)
            .lineLimit(1)
            .contentTransition(.numericText(value: Double(count)))
    }

    private func shortHead(_ head: String?) -> String {
        guard let head, !head.isEmpty else { return "HEAD" }
        return String(head.prefix(7))
    }

    private func accessibilityText(_ git: RemoteSessionGit) -> String {
        let name = git.branch.map { "Branch \($0)" } ?? "Detached at \(shortHead(git.head))"
        let changes: String
        switch git.changed {
        case 0: changes = "no changes"
        case 1: changes = "1 file changed"
        default: changes = "\(git.changed) files changed"
        }
        return "\(name), \(changes)"
    }
}
