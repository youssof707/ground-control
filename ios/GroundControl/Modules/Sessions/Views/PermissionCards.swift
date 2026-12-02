import Inject
import SwiftUI

struct PermissionCard: View {
    let request: RemotePermissionRequest
    var position: (Int, Int)?
    var maxBodyHeight: CGFloat

    private var kind: RemotePermissionKind {
        if request.toolName == "ExitPlanMode" { return .plan }
        if request.toolName == "AskUserQuestion" { return .question }
        return request.kind
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            switch kind {
            case .tool: ToolPermissionCard(request: request, position: position, maxBodyHeight: maxBodyHeight)
            case .plan: PlanApprovalCard(request: request, position: position, maxBodyHeight: maxBodyHeight)
            case .question: QuestionCard(request: request, position: position, maxBodyHeight: maxBodyHeight)
            }
        }
        .enableInjection()
    }
}

private struct CardShell<Header: View, Content: View, Footer: View>: View {
    var emphasized: Bool = false
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
            VStack(spacing: 0) {
                header()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { GDivider() }
                content()
                footer()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .overlay(alignment: .top) { GDivider() }
            }
            .background(Theme.Color.surface, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(emphasized ? Theme.Color.warn : Theme.Color.warnBorder, lineWidth: emphasized ? 1.5 : 1))
            .background {
                if emphasized {
                    RoundedRectangle(cornerRadius: Theme.Radius.card + 3)
                        .fill(Theme.Color.warnSoft)
                        .padding(-3)
                }
            }
            .gShadow(Theme.Shadow.md)
        }
        .enableInjection()
    }
}

private struct CardIcon: View {
    let symbol: String

    @ObserveInjection var inject
    var body: some View {
        GIcon(symbol, size: 10.5)
            .foregroundStyle(Theme.Color.warn)
            .frame(width: 22, height: 22)
            .background(Theme.Color.warnSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.sm))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.sm)
                    .strokeBorder(Theme.Color.warnBorder, lineWidth: Theme.Layout.hairline)
            )
        .enableInjection()
    }
}

private struct PositionLabel: View {
    let position: (Int, Int)?

    @ObserveInjection var inject
    var body: some View {
        Group {
            if let position {
                Text("\(position.0) of \(position.1)")
                    .font(Theme.Font.mono(11))
                    .foregroundStyle(Theme.Color.textMute)
            }
        }
        .enableInjection()
    }
}

@MainActor
private func respond(
    _ request: RemotePermissionRequest,
    _ decision: RemotePermissionDecision
) async throws {
    do {
        try await PermissionsStore.shared.respond(request, decision: decision)
    } catch {
        GHaptics.error()
        throw error
    }
    if case .allow = decision {
        GHaptics.success()
    } else {
        GHaptics.soft()
    }
}

private struct ToolPermissionCard: View {
    let request: RemotePermissionRequest
    let position: (Int, Int)?
    let maxBodyHeight: CGFloat
    @State private var busy: String?
    @State private var error: String?

    @ObserveInjection var inject
    var body: some View {
        CardShell {
            HStack(spacing: 10) {
                CardIcon(symbol: GSymbol.wrench)
                Text("Tool request")
                    .font(Theme.Font.of(12.5))
                    .foregroundStyle(Theme.Color.textDim)
                Text(request.toolName)
                    .font(Theme.Font.mono(12.5, .semibold))
                    .foregroundStyle(Theme.Color.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                PositionLabel(position: position)
            }
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                if let description = request.input["description"]?.string, !description.isEmpty {
                    Text(description)
                        .font(Theme.Font.md)
                        .foregroundStyle(Theme.Color.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                GFitScroll(maxHeight: min(maxBodyHeight, 200), indicators: true) {
                    Text(JSONValue.pretty(request.input).isEmpty ? "{}" : JSONValue.pretty(request.input))
                        .font(Theme.Font.mono(11.5))
                        .foregroundStyle(Theme.Color.textDim)
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                }
                .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.button)
                        .strokeBorder(Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline)
                )
                if error != nil { GInlineError(error) }
            }
            .padding(12)
        } footer: {
            HStack(spacing: Theme.Space.s2) {
                GButton("Deny", full: true, loading: busy == "deny", disabled: busy != nil) {
                    try await act("deny", .deny())
                }
                GButton("Allow", variant: .warn, full: true, loading: busy == "allow", disabled: busy != nil) {
                    try await act("allow", .allow())
                }
            }
        }
        .enableInjection()
    }

    private func act(_ key: String, _ decision: RemotePermissionDecision) async throws {
        busy = key
        error = nil
        defer { busy = nil }
        do {
            try await respond(request, decision)
        } catch {
            withAnimation(Theme.Motion.spring) { self.error = GError.message(error) }
        }
    }
}

private struct PlanApprovalCard: View {
    let request: RemotePermissionRequest
    let position: (Int, Int)?
    let maxBodyHeight: CGFloat
    @State private var busy: String?
    @State private var error: String?

    private var plan: String {
        (request.input["plan"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ObserveInjection var inject
    var body: some View {
        CardShell(emphasized: true) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Plan ready for review")
                        .font(Theme.Font.make(.xs, .semibold))
                        .tracking(1)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.Color.warn)
                    Spacer(minLength: 0)
                    PositionLabel(position: position)
                }
                Text("Approving switches this session to Edit mode so Claude can apply the plan.")
                    .font(Theme.Font.sm)
                    .foregroundStyle(Theme.Color.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                GFitScroll(maxHeight: maxBodyHeight, indicators: true) {
                    Group {
                        if plan.isEmpty {
                            Text("No plan text provided.")
                                .font(Theme.Font.md)
                                .italic()
                                .foregroundStyle(Theme.Color.textFaint)
                        } else {
                            GMarkdown(plan, size: 13.5)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                if error != nil {
                    GInlineError(error)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                }
            }
        } footer: {
            HStack(spacing: Theme.Space.s2) {
                GButton("Keep planning", full: true, loading: busy == "deny", disabled: busy != nil) {
                    try await act("deny", .deny())
                }
                GButton("Approve plan", variant: .warn, full: true, loading: busy == "allow", disabled: busy != nil) {
                    try await act("allow", .allow())
                }
            }
        }
        .enableInjection()
    }

    private func act(_ key: String, _ decision: RemotePermissionDecision) async throws {
        busy = key
        error = nil
        defer { busy = nil }
        do {
            try await respond(request, decision)
        } catch {
            withAnimation(Theme.Motion.spring) { self.error = GError.message(error) }
        }
    }
}

private struct QuestionOption: Hashable {
    let label: String
    let description: String
}

private struct QuestionDef: Hashable {
    let question: String
    let header: String
    let options: [QuestionOption]
    let multiSelect: Bool

    static func parse(_ input: [String: JSONValue]) -> [QuestionDef] {
        (input["questions"]?.array ?? []).compactMap { raw in
            guard let question = raw["question"]?.string else { return nil }
            let options = (raw["options"]?.array ?? []).compactMap { option -> QuestionOption? in
                guard let label = option["label"]?.string else { return nil }
                return QuestionOption(label: label, description: option["description"]?.string ?? "")
            }
            return QuestionDef(
                question: question,
                header: raw["header"]?.string ?? "",
                options: options,
                multiSelect: raw["multiSelect"]?.bool ?? false
            )
        }
    }
}

private struct QuestionCard: View {
    let request: RemotePermissionRequest
    let position: (Int, Int)?
    let maxBodyHeight: CGFloat
    @State private var chosen: [String: [String]] = [:]
    @State private var other: [String: String] = [:]
    @State private var busy: String?
    @State private var error: String?

    private static let otherKey = "__other__"

    private var questions: [QuestionDef] { QuestionDef.parse(request.input) }

    private var allAnswered: Bool {
        !questions.isEmpty && questions.allSatisfy { q in
            let picked = chosen[q.question] ?? []
            if picked.isEmpty { return false }
            if picked.contains(Self.otherKey) {
                return !(other[q.question] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return true
        }
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let list = questions
            CardShell {
                HStack(spacing: 10) {
                    CardIcon(symbol: GSymbol.question)
                    Text("Claude is asking")
                        .font(Theme.Font.of(12.5, .medium))
                        .foregroundStyle(Theme.Color.text)
                    if list.count > 1 {
                        GPill("\(list.count) questions", tone: .warn)
                    } else if let header = list.first?.header, !header.isEmpty {
                        GPill(header, tone: .warn)
                    }
                    Spacer(minLength: 0)
                    PositionLabel(position: position)
                }
            } content: {
                VStack(alignment: .leading, spacing: 0) {
                    GFitScroll(maxHeight: maxBodyHeight, indicators: true) {
                        VStack(alignment: .leading, spacing: 18) {
                            if list.isEmpty {
                                Text("Claude didn't include any questions.")
                                    .font(Theme.Font.md)
                                    .foregroundStyle(Theme.Color.textFaint)
                            }
                            ForEach(Array(list.enumerated()), id: \.element.question) { index, q in
                                questionView(q, index: list.count > 1 ? index + 1 : nil)
                            }
                        }
                        .padding(14)
                    }
                    if error != nil {
                        GInlineError(error)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)
                    }
                }
            } footer: {
                HStack(spacing: Theme.Space.s2) {
                    GButton("Stop", full: true, loading: busy == "deny", disabled: busy != nil) {
                        try await stop()
                    }
                    GButton("Submit", variant: .warn, full: true, loading: busy == "allow", disabled: !allAnswered || busy != nil) {
                        try await submit(list)
                    }
                }
            }
        }
        .enableInjection()
    }

    private func questionView(_ q: QuestionDef, index: Int?) -> some View {
        let picked = chosen[q.question] ?? []
        let otherOn = picked.contains(Self.otherKey)
        return VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                if let index {
                    Text("\(index)")
                        .font(Theme.Font.mono(11, .semibold))
                        .foregroundStyle(Theme.Color.textDim)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.xs))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.xs)
                                .strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline)
                        )
                }
                Text(q.question)
                    .font(Theme.Font.of(index == nil ? 14.5 : 13.5, .medium))
                    .foregroundStyle(Theme.Color.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 2)
            if q.multiSelect {
                Text("Choose any that apply")
                    .font(Theme.Font.xs)
                    .foregroundStyle(Theme.Color.textMute)
            }
            ForEach(q.options, id: \.label) { option in
                GOptionRow(
                    option.label,
                    subtitle: option.description,
                    selected: picked.contains(option.label),
                    indicator: q.multiSelect ? .checkbox : .radio,
                    tone: .warn
                ) {
                    toggle(q, option.label)
                }
            }
            GOptionRow(
                "Other",
                subtitle: "Write your own answer",
                selected: otherOn,
                indicator: q.multiSelect ? .checkbox : .radio,
                tone: .warn
            ) {
                toggle(q, Self.otherKey)
            }
            if otherOn {
                GTextField(
                    "Your answer",
                    text: Binding(
                        get: { other[q.question] ?? "" },
                        set: { other[q.question] = $0 }
                    )
                )
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .animation(Theme.Motion.spring, value: otherOn)
    }

    private func toggle(_ q: QuestionDef, _ label: String) {
        var picked = chosen[q.question] ?? []
        if q.multiSelect {
            if let i = picked.firstIndex(of: label) { picked.remove(at: i) } else { picked.append(label) }
        } else {
            picked = [label]
        }
        chosen[q.question] = picked
        GHaptics.selection()
    }

    private func submit(_ list: [QuestionDef]) async throws {
        guard allAnswered else { return }
        busy = "allow"
        error = nil
        defer { busy = nil }
        var answers: [String: String] = [:]
        for q in list {
            let labels = (chosen[q.question] ?? []).map { label in
                label == Self.otherKey ? (other[q.question] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : label
            }
            answers[q.question] = labels.joined(separator: ", ")
        }
        do {
            try await respond(request, .allow(answers: answers))
        } catch {
            withAnimation(Theme.Motion.spring) { self.error = GError.message(error) }
        }
    }

    private func stop() async throws {
        busy = "deny"
        error = nil
        defer { busy = nil }
        do {
            try await respond(request, .deny())
        } catch {
            withAnimation(Theme.Motion.spring) { self.error = GError.message(error) }
        }
    }
}
