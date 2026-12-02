import Inject
import SwiftUI

struct QueuedMessagesTray: View {
    let queue: RemoteSessionQueue
    let running: Bool
    let onEdit: (RemoteQueuedMessage) async throws -> Void
    let onSendNow: (RemoteQueuedMessage) async throws -> Void
    let onRemove: (RemoteQueuedMessage) async throws -> Void
    @State private var busy: Set<String> = []
    @State private var error: String?

    private static let cardHeight: CGFloat = 40
    private static let cardGap: CGFloat = 8

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1 + 2) {
            header
            strip
            if let error {
                GInlineError(error)
            }
        }
        .animation(Theme.Motion.spring, value: queue.items.map(\.id))
        .animation(Theme.Motion.spring, value: error)
        .onChange(of: queue.items.map(\.id)) { _, ids in
            busy.formIntersection(ids)
        }
        .enableInjection()
    }

    private var strip: some View {
        let single = queue.items.count == 1
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Self.cardGap) {
                    ForEach(Array(queue.items.enumerated()), id: \.element.id) { index, item in
                        QueuedMessageCard(
                            item: item,
                            position: index + 1,
                            busy: busy.contains(item.id),
                            onEdit: { perform(item, onEdit) },
                            onSendNow: { perform(item, onSendNow) },
                            onRemove: { perform(item, onRemove, haptic: GHaptics.soft) }
                        )
                        .containerRelativeFrame(.horizontal) { width, _ in
                            single ? width : min(240, width * 0.72)
                        }
                        .id(item.id)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .scrollTargetBehavior(.viewAligned)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .frame(height: Self.cardHeight)
            .onChange(of: queue.items.count) { old, new in
                guard new > old, let last = queue.items.last?.id else { return }
                withAnimation(Theme.Motion.spring) { proxy.scrollTo(last, anchor: .trailing) }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            GIcon(GSymbol.queue, size: 10)
            Text("Queued")
                .font(Theme.Font.of(11, .semibold))
                .tracking(0.4)
                .textCase(.uppercase)
            Text("\(queue.items.count)")
                .font(Theme.Font.mono(10.5, .semibold))
                .contentTransition(.numericText(value: Double(queue.items.count)))
            Spacer(minLength: Theme.Space.s2)
            Text(hint)
                .font(Theme.Font.make(.xs))
                .foregroundStyle(queue.held ? Theme.Color.warn : Theme.Color.textMute)
                .lineLimit(1)
                .contentTransition(.opacity)
        }
        .foregroundStyle(Theme.Color.textDim)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
    }

    private var hint: String {
        if queue.held { return "Paused after stop" }
        if running { return "Sends when Claude finishes" }
        return "Tap one to edit and send it"
    }

    private func perform(
        _ item: RemoteQueuedMessage,
        _ action: @escaping (RemoteQueuedMessage) async throws -> Void,
        haptic: @escaping @MainActor () -> Void = GHaptics.light
    ) {
        guard !busy.contains(item.id) else { return }
        busy.insert(item.id)
        error = nil
        Task {
            do {
                try await action(item)
                haptic()
            } catch {
                GHaptics.error()
                self.error = GError.message(error)
            }
            busy.remove(item.id)
        }
    }
}

private struct QueuedMessageCard: View {
    let item: RemoteQueuedMessage
    let position: Int
    let busy: Bool
    let onEdit: () -> Void
    let onSendNow: () -> Void
    let onRemove: () -> Void

    private var preview: String {
        let collapsed = item.text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if !collapsed.isEmpty { return collapsed }
        return item.imageCount == 1 ? "1 image" : "\(item.imageCount) images"
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            HStack(spacing: 0) {
                Button(action: onEdit) {
                    content
                }
                .buttonStyle(GRowPressStyle(radius: Theme.Radius.card, scales: false))
                .disabled(busy)
                .accessibilityLabel("Queued message \(position): \(preview)")
                .accessibilityHint("Moves it back into the message box")
                removeButton
            }
            .background(item.failed ? Theme.Color.dangerSoft : Theme.Color.surface, in: shape)
            .overlay(shape.strokeBorder(item.failed ? Theme.Color.dangerBorder : Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .clipShape(shape)
            .contentShape(.contextMenuPreview, shape)
            .contextMenu {
                Button(action: onEdit) {
                    Label("Edit", systemImage: GSymbol.editText)
                }
                Button(action: onSendNow) {
                    Label("Send now", systemImage: GSymbol.send)
                }
                Button(role: .destructive, action: onRemove) {
                    Label("Remove from queue", systemImage: GSymbol.trash)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Send now", onSendNow)
            .accessibilityAction(named: "Remove from queue", onRemove)
        }
        .enableInjection()
    }

    private var content: some View {
        HStack(spacing: 8) {
            Text(item.failed ? "Couldn't send: \(preview)" : preview)
                .font(Theme.Font.make(.md))
                .foregroundStyle(item.failed ? Theme.Color.danger : Theme.Color.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if item.imageCount > 0, !item.text.isEmpty {
                HStack(spacing: 3) {
                    GIcon(GSymbol.photo, size: 9)
                    Text("\(item.imageCount)")
                        .font(Theme.Font.mono(10, .medium))
                }
                .foregroundStyle(Theme.Color.textMute)
                .accessibilityLabel(item.imageCount == 1 ? "1 image" : "\(item.imageCount) images")
            }
        }
        .padding(.leading, Theme.Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var removeButton: some View {
        Button(action: onRemove) {
            ZStack {
                Circle()
                    .fill(item.failed ? Theme.Color.dangerSoft : Theme.Color.surfaceHi)
                    .frame(width: 20, height: 20)
                if busy {
                    GSpinner(size: 10)
                        .foregroundStyle(Theme.Color.textMute)
                } else {
                    GIcon(GSymbol.xmark, size: 8, weight: .bold)
                        .foregroundStyle(item.failed ? Theme.Color.danger : Theme.Color.textMute)
                }
            }
            .frame(width: 36, height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(GPressStyle())
        .disabled(busy)
        .accessibilityLabel("Remove queued message")
    }
}

struct QueueSendButton: View {
    let disabled: Bool
    let onQueue: () async throws -> Void
    let onSendNow: () async throws -> Void
    var error: Binding<String?>
    @State private var working = false

    @ObserveInjection var inject
    var body: some View {
        Menu {
            Button {
                run(onQueue)
            } label: {
                Label("Queue for when Claude finishes", systemImage: GSymbol.queue)
            }
            Button {
                run(onSendNow)
            } label: {
                Label("Send now", systemImage: GSymbol.send)
            }
        } label: {
            label
        } primaryAction: {
            run(onQueue)
        }
        .menuStyle(.button)
        .buttonStyle(QueueSendButtonStyle(disabled: disabled || working))
        .disabled(disabled || working)
        .accessibilityLabel("Queue message")
        .accessibilityHint("Sends after Claude finishes. Touch and hold to send now instead.")
        .enableInjection()
    }

    private var label: some View {
        HStack(spacing: 5) {
            if working {
                GSpinner(size: 11)
            } else {
                GIcon(GSymbol.queue, size: 11)
            }
            Text("Queue")
                .font(Theme.Font.of(12.5, .semibold))
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
    }

    private func run(_ action: @escaping () async throws -> Void) {
        guard !working else { return }
        error.wrappedValue = nil
        working = true
        Task {
            do {
                try await action()
            } catch {
                self.error.wrappedValue = GError.message(error)
            }
            working = false
        }
    }
}

private struct QueueSendButtonStyle: ButtonStyle {
    let disabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.Color.accentInk)
            .background(configuration.isPressed ? Theme.Color.accentHi : Theme.Color.accent, in: Capsule())
            .contentShape(Capsule())
            .opacity(disabled ? 0.45 : 1)
            .animation(Theme.Motion.fast, value: disabled)
            .gPressFeel(configuration.isPressed, scale: 0.94)
    }
}
