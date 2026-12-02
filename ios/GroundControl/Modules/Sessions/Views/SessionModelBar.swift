import Inject
import SwiftUI

struct SessionModelBar: View {
    let session: RemoteSessionSummary
    let awaitingAnswer: Bool
    let onOpen: () -> Void
    @State private var models = ModelSwitchStore.shared

    private var switching: Bool { models.switching[session.id] != nil }
    private var queued: Bool { !switching && models.next[session.id] != nil }
    private var pending: Bool { !switching && !queued && session.modelPending == true }
    private var failed: Bool { models.failed[session.id] != nil }

    @ObserveInjection var inject
    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            chip
                .layoutPriority(1)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                stats(full: true)
                stats(full: false)
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .padding(.horizontal, 2)
        .animation(Theme.Motion.spring, value: switching)
        .animation(Theme.Motion.spring, value: queued)
        .animation(Theme.Motion.spring, value: failed)
        .enableInjection()
    }

    private var chip: some View {
        Button {
            GHaptics.selection()
            onOpen()
        } label: {
            HStack(spacing: 6) {
                Text(ModelName.format(models.label(for: session)))
                    .font(Theme.Font.make(.sm, .semibold))
                    .italic(pending)
                    .foregroundStyle(failed ? Theme.Color.danger : switching || pending ? Theme.Color.textMute : Theme.Color.text)
                    .contentTransition(.opacity)
                if queued {
                    Text(awaitingAnswer ? "after you respond" : "next message")
                        .font(Theme.Font.make(.xs, .medium))
                        .foregroundStyle(Theme.Color.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Theme.Color.accentSoft, in: Capsule())
                        .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
                }
                if switching {
                    GTypingDots(color: Theme.Color.textMute)
                        .scaleEffect(0.75)
                        .frame(width: 20)
                        .transition(.opacity)
                } else {
                    GIcon(GSymbol.chevronDown, size: 8, weight: .bold)
                        .foregroundStyle(Theme.Color.textMute)
                        .transition(.opacity)
                }
            }
            .lineLimit(1)
            .padding(.leading, 11)
            .padding(.trailing, 10)
            .frame(height: 28)
            .background(Theme.Color.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(failed ? Theme.Color.dangerBorder : Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .contentShape(Capsule())
        }
        .buttonStyle(GPressStyle(pressedOpacity: 0.6))
        .accessibilityLabel("Model, \(ModelName.format(models.label(for: session)))")
        .accessibilityHint(queued ? (awaitingAnswer ? "Applies after you respond" : "Applies to your next message") : "")
    }

    @ViewBuilder
    private func stats(full: Bool) -> some View {
        let usage = full || session.contextTokens == nil ? session.usage : nil
        let context = session.contextTokens
        if usage != nil || context != nil {
            HStack(spacing: 10) {
                if let usage {
                    stat("In", usage.input)
                    stat("Out", usage.output)
                }
                if let context {
                    if usage != nil {
                        Rectangle()
                            .fill(Theme.Color.border)
                            .frame(width: Theme.Layout.hairline, height: 11)
                    }
                    stat("Context", context)
                }
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
    }

    private func stat(_ label: String, _ value: Double) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .foregroundStyle(Theme.Color.textMute)
            Text(ModelName.tokens(value))
                .foregroundStyle(Theme.Color.textDim)
                .contentTransition(.numericText(value: value))
                .animation(Theme.Motion.spring, value: value)
        }
        .font(Theme.Font.mono(11, .medium))
        .monospacedDigit()
    }
}

struct ModelPickerSheet: View {
    let sessionId: String
    let current: RemoteModelChoice
    let message: String
    let onPick: (String?) -> Void
    @State private var rows: [RemoteModelRow]?
    @State private var error: String?
    @State private var models = ModelSwitchStore.shared

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text(message)
                .font(Theme.Font.make(.sm))
                .foregroundStyle(Theme.Color.textMute)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if let failure = models.failed[sessionId] {
                GInlineError("Couldn't switch model. \(failure)")
            }
            content
        }
        .animation(Theme.Motion.spring, value: rows)
        .task { await load() }
        .enableInjection()
    }

    @ViewBuilder
    private var content: some View {
        if let rows {
            if rows.isEmpty {
                Text("No models reported by the CLI.")
                    .font(Theme.Font.make(.sm))
                    .italic()
                    .foregroundStyle(Theme.Color.textMute)
                    .padding(.vertical, Theme.Space.s2)
            } else {
                VStack(spacing: 6) {
                    ForEach(rows) { row in
                        GOptionRow(row.title, subtitle: row.subtitle, selected: row.selected) {
                            GHaptics.selection()
                            onPick(row.value)
                        }
                    }
                }
                .transition(.opacity)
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
                Text("Loading models")
                    .font(Theme.Font.make(.sm))
                    .foregroundStyle(Theme.Color.textMute)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .transition(.opacity)
        }
    }

    private func load() async {
        error = nil
        do {
            rows = try await SessionsRepository.models(sessionId, current: current)
        } catch {
            if rows == nil { self.error = GError.message(error) }
        }
    }
}
