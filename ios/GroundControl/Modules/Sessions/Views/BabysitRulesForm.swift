import Inject
import SwiftUI

struct BabysitDraft: Equatable {
    enum Gate: Hashable { case none, approve, deny }
    enum Question: Hashable { case none, answer }

    static let messageLimit = 2000

    var plan: Gate = .none
    var planMessage = ""
    var permission: Gate = .none
    var permissionMessage = ""
    var question: Question = .none
    var questionMessage = ""
    var keepAwake = false
    var autoResume = false

    init(config: BabysitConfig = .empty) {
        (plan, planMessage) = Self.gate(config.plan)
        (permission, permissionMessage) = Self.gate(config.permission)
        switch config.question {
        case .none: question = .none
        case .answer(let message):
            question = .answer
            questionMessage = message
        }
        keepAwake = config.keepAwake
        autoResume = config.autoResume
    }

    private static func gate(_ rule: BabysitGateRule) -> (Gate, String) {
        switch rule {
        case .none: (.none, "")
        case .approve: (.approve, "")
        case .deny(let message): (.deny, message)
        }
    }

    private static func clean(_ message: String) -> String {
        String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(messageLimit))
    }

    private static func rule(_ gate: Gate, _ message: String) -> BabysitGateRule {
        switch gate {
        case .none: .none
        case .approve: .approve
        case .deny: .deny(message: clean(message))
        }
    }

    var config: BabysitConfig {
        let answer = Self.clean(questionMessage)
        return BabysitConfig(
            plan: Self.rule(plan, planMessage),
            permission: Self.rule(permission, permissionMessage),
            question: question == .answer && !answer.isEmpty ? .answer(message: answer) : .none,
            keepAwake: keepAwake,
            autoResume: autoResume
        )
    }

    var validationError: String? {
        question == .answer && Self.clean(questionMessage).isEmpty
            ? "Write the answer the babysitter sends to questions."
            : nil
    }
}

struct BabysitRulesForm: View {
    @Binding var draft: BabysitDraft
    var showsPlan = true
    var showsKeepAwake = true
    var autoResumeDetail = "Picks the session back up when a usage limit resets."

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if showsPlan {
                gateCard("Plan mode", gate: $draft.plan, message: $draft.planMessage)
            }
            gateCard("Permission requests", gate: $draft.permission, message: $draft.permissionMessage)
            BabysitRuleCard(title: "Questions", armed: draft.question != .none) {
                GSegmented(selection: $draft.question, options: [
                    GOption(BabysitDraft.Question.none, "Do nothing"),
                    GOption(BabysitDraft.Question.answer, "Answer"),
                ])
                if draft.question == .answer {
                    GTextArea("I'm not here. Use your best judgement and keep going.", text: $draft.questionMessage, minLines: 2, maxLines: 5)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
            if showsKeepAwake {
                OptionToggleCard(
                    title: "Keep awake",
                    detail: "Stops your Mac sleeping while Claude works.",
                    isOn: $draft.keepAwake,
                    tone: .babysit
                )
            }
            OptionToggleCard(
                title: "Auto-resume",
                detail: autoResumeDetail,
                isOn: $draft.autoResume,
                tone: .babysit
            )
        }
        .animation(Theme.Motion.spring, value: draft.plan)
        .animation(Theme.Motion.spring, value: draft.permission)
        .animation(Theme.Motion.spring, value: draft.question)
        .enableInjection()
    }

    private func gateCard(_ title: String, gate: Binding<BabysitDraft.Gate>, message: Binding<String>) -> some View {
        BabysitRuleCard(title: title, armed: gate.wrappedValue != .none) {
            GSegmented(selection: gate, options: [
                GOption(BabysitDraft.Gate.none, "Do nothing"),
                GOption(BabysitDraft.Gate.approve, "Approve"),
                GOption(BabysitDraft.Gate.deny, "Deny"),
            ])
            if gate.wrappedValue == .deny {
                GTextArea("Deny message (optional)", text: message, minLines: 2, maxLines: 5)
                    .transition(.opacity.combined(with: .offset(y: -4)))
            }
        }
    }
}

struct BabysitRuleCard<Content: View>: View {
    let title: String
    let armed: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Theme.Font.make(.base, .semibold))
                .foregroundStyle(Theme.Color.text)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.button + 2))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.button + 2)
                .strokeBorder(armed ? Theme.Color.babysitBorder : Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline)
        )
        .animation(Theme.Motion.fast, value: armed)
    }
}

struct OptionToggleCard: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool
    let tone: GTone

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Theme.Font.make(.base, .semibold))
                    .foregroundStyle(Theme.Color.text)
                Text(detail)
                    .font(Theme.Font.sm)
                    .foregroundStyle(Theme.Color.textMute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(tone.fg)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.button + 2))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.button + 2)
                .strokeBorder(isOn && tone == .babysit ? Theme.Color.babysitBorder : Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline)
        )
        .animation(Theme.Motion.fast, value: isOn)
    }
}

struct BabysitSheet: View {
    let session: RemoteSessionSummary
    let onClose: () -> Void
    @State private var draft: BabysitDraft
    @State private var error: String?
    @State private var busy = false

    init(session: RemoteSessionSummary, onClose: @escaping () -> Void) {
        self.session = session
        self.onClose = onClose
        _draft = State(initialValue: Self.initialDraft(session))
    }

    private static func initialDraft(_ session: RemoteSessionSummary) -> BabysitDraft {
        BabysitDraft(config: session.babysit ?? SchedulesStore.shared.defaults?.defaultBabysit ?? .empty)
    }

    private var active: Bool { session.isBabysat }

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text("Answers Claude's prompts in \(session.displayTitle) while you're away.")
                .font(Theme.Font.sm)
                .foregroundStyle(Theme.Color.textMute)
                .fixedSize(horizontal: false, vertical: true)
            BabysitRulesForm(draft: $draft)
            if error != nil {
                GInlineError(error)
                    .transition(.opacity)
            }
            GButton(
                active ? "Save changes" : "Start babysitting",
                icon: active ? GSymbol.check : GSymbol.babysit,
                variant: .primary,
                size: .lg,
                full: true,
                loading: busy,
                disabled: busy
            ) {
                await save(draft.config)
            }
            if active {
                GButton("Stop babysitting", variant: .danger, size: .lg, full: true, disabled: busy) {
                    await save(nil)
                }
            }
        }
        .animation(Theme.Motion.spring, value: error)
        .task {
            guard SchedulesStore.shared.defaults == nil else { return }
            let untouched = draft == Self.initialDraft(session)
            await SchedulesStore.shared.loadDefaults()
            if untouched { draft = Self.initialDraft(session) }
        }
        .enableInjection()
    }

    private func save(_ config: BabysitConfig?) async {
        UIApplication.dismissKeyboard()
        if config != nil, let message = draft.validationError {
            GHaptics.error()
            error = message
            return
        }
        error = nil
        busy = true
        defer { busy = false }
        do {
            try await SessionsStore.shared.setBabysit(session.id, config: config?.isArmed == true ? config : nil)
            GHaptics.success()
            onClose()
        } catch {
            GHaptics.error()
            self.error = GError.message(error)
        }
    }
}

private struct BabysitPresenter: ViewModifier {
    @Binding var session: RemoteSessionSummary?

    func body(content: Content) -> some View {
        let binding = $session
        let target = session
        return content.gSheet(
            isPresented: Binding(get: { binding.wrappedValue != nil }, set: { if !$0 { binding.wrappedValue = nil } }),
            title: "Babysitter"
        ) { dismiss in
            if let target {
                BabysitSheet(session: target, onClose: dismiss)
            }
        }
    }
}

extension View {
    func gBabysit(_ session: Binding<RemoteSessionSummary?>) -> some View {
        modifier(BabysitPresenter(session: session))
    }
}
