import SwiftUI

struct ScheduleDraft: Equatable {
    enum Cadence: Hashable { case once, every, daily, weekly }
    enum Unit: Hashable { case minutes, hours }
    enum Gate: Hashable { case none, approve, deny }
    enum Question: Hashable { case none, answer }

    static let mondayFirst = [1, 2, 3, 4, 5, 6, 0]
    static let messageLimit = 2000
    static let minuteMs: Double = 60_000
    static let hourMs: Double = 3_600_000

    var title = ""
    var prompt = ""
    var cwd = ""
    var model: String?
    var cadence: Cadence = .every
    var onceAt = Date.now.addingTimeInterval(3600)
    var everyAmount = "30"
    var everyUnit: Unit = .minutes
    var timeOfDay = ScheduleDraft.date(minuteOfDay: 9 * 60)
    var weeklyDays: Set<Int> = [1, 3, 5]
    var base: BabysitConfig = .empty
    var permission: Gate = .none
    var permissionMessage = ""
    var question: Question = .none
    var questionMessage = ""
    var autoResume = false
    var alwaysShowStatus = false
    var chimeOnYellow = false
    var chimeOnRed = false

    init(defaults: RemoteScheduleDefaults?) {
        cwd = defaults?.defaultCwd ?? ""
        model = defaults?.defaultModel
        apply(babysit: defaults?.defaultBabysit ?? .empty)
    }

    init(schedule: RemoteScheduleSummary) {
        title = schedule.title ?? ""
        prompt = schedule.prompt ?? ""
        cwd = schedule.cwd ?? ""
        model = schedule.model
        alwaysShowStatus = schedule.alwaysShowStatus ?? false
        chimeOnYellow = schedule.chimeOnYellow ?? false
        chimeOnRed = schedule.chimeOnRed ?? false
        apply(babysit: schedule.babysit ?? .empty)
        switch schedule.kind {
        case .once(let at):
            cadence = .once
            onceAt = Date(ms: at)
        case .repeating(let everyMs):
            cadence = .every
            let wholeHours = everyMs.truncatingRemainder(dividingBy: Self.hourMs) == 0
            everyUnit = wholeHours ? .hours : .minutes
            everyAmount = String(Int((everyMs / (wholeHours ? Self.hourMs : Self.minuteMs)).rounded()))
        case .daily(let minuteOfDay):
            cadence = .daily
            timeOfDay = Self.date(minuteOfDay: minuteOfDay)
        case .weekly(let days, let minuteOfDay):
            cadence = .weekly
            weeklyDays = Set(days)
            timeOfDay = Self.date(minuteOfDay: minuteOfDay)
        case nil:
            break
        }
    }

    private mutating func apply(babysit config: BabysitConfig) {
        base = config
        switch config.permission {
        case .none: permission = .none
        case .approve: permission = .approve
        case .deny(let message):
            permission = .deny
            permissionMessage = message
        }
        switch config.question {
        case .none: question = .none
        case .answer(let message):
            question = .answer
            questionMessage = message
        }
        autoResume = config.autoResume
    }

    static func date(minuteOfDay: Int) -> Date {
        Calendar.current.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: .now) ?? .now
    }

    static func minuteOfDay(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func clean(_ message: String) -> String {
        String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.messageLimit))
    }

    var babysit: BabysitConfig {
        var config = base
        switch permission {
        case .none: config.permission = .none
        case .approve: config.permission = .approve
        case .deny: config.permission = .deny(message: clean(permissionMessage))
        }
        let answer = clean(questionMessage)
        config.question = question == .answer && !answer.isEmpty ? .answer(message: answer) : .none
        config.autoResume = autoResume
        return config
    }

    func validate(now: Date = .now) -> Result<RemoteScheduleInput, ScheduleDraftError> {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else { return .failure(.init("Write a prompt for each run.")) }
        guard !cwd.isEmpty else { return .failure(.init("Choose a folder.")) }
        if question == .answer, clean(questionMessage).isEmpty {
            return .failure(.init("Write the answer the babysitter sends to questions."))
        }
        let kind: ScheduleKind
        switch cadence {
        case .once:
            let at = (onceAt.timeIntervalSince1970 / 60).rounded(.down) * 60
            guard at > now.timeIntervalSince1970 else { return .failure(.init("Pick a time in the future.")) }
            kind = .once(at: at * 1000)
        case .every:
            guard let amount = Int(everyAmount), amount >= 1 else {
                return .failure(.init("The interval must be a whole number of at least 1."))
            }
            kind = .repeating(everyMs: Double(amount) * (everyUnit == .hours ? Self.hourMs : Self.minuteMs))
        case .daily:
            kind = .daily(minuteOfDay: Self.minuteOfDay(timeOfDay))
        case .weekly:
            guard !weeklyDays.isEmpty else { return .failure(.init("Pick at least one day.")) }
            kind = .weekly(days: weeklyDays.sorted(), minuteOfDay: Self.minuteOfDay(timeOfDay))
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(RemoteScheduleInput(
            title: trimmedTitle.isEmpty ? nil : trimmedTitle,
            prompt: trimmedPrompt,
            cwd: cwd,
            model: model,
            kind: kind,
            babysit: babysit,
            alwaysShowStatus: alwaysShowStatus,
            chimeOnYellow: chimeOnYellow,
            chimeOnRed: chimeOnRed
        ))
    }
}

struct ScheduleDraftError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

struct ScheduleFormSheet: View {
    let editing: RemoteScheduleSummary?
    let onSaved: (RemoteScheduleSummary) -> Void
    @State private var store = SchedulesStore.shared
    @State private var draft: ScheduleDraft
    @State private var workspaces: [RemoteWorkspace]?
    @State private var error: String?
    @State private var touched = false

    init(editing: RemoteScheduleSummary?, onSaved: @escaping (RemoteScheduleSummary) -> Void) {
        self.editing = editing
        self.onSaved = onSaved
        _draft = State(initialValue: editing.map(ScheduleDraft.init(schedule:)) ?? ScheduleDraft(defaults: SchedulesStore.shared.defaults))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            section("Task") {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    GTextField("Name (optional)", text: $draft.title, capitalization: .sentences)
                    GTextArea("Sent as the first message of each run", text: $draft.prompt, minLines: 4, maxLines: 10)
                    folderPicker
                    modelPicker
                }
            }
            section("When") { timing }
            section("Babysitter", tone: draft.babysit.isArmed ? .babysit : nil) { babysitter }
            section("Status") { statusOptions }
            if error != nil {
                GInlineError(error)
                    .transition(.opacity)
            }
            GButton(
                editing == nil ? "Create scheduled job" : "Save changes",
                icon: editing == nil ? GSymbol.plus : GSymbol.check,
                variant: .primary,
                size: .lg,
                full: true,
                error: $error
            ) {
                try await save()
            }
        }
        .animation(Theme.Motion.spring, value: draft.cadence)
        .animation(Theme.Motion.spring, value: draft.permission)
        .animation(Theme.Motion.spring, value: draft.question)
        .animation(Theme.Motion.spring, value: error)
        .task {
            async let form: Void = store.loadFormData()
            async let folders: Void = loadWorkspaces()
            _ = await (form, folders)
            if editing == nil, !touched, let defaults = store.defaults {
                var next = ScheduleDraft(defaults: defaults)
                next.title = draft.title
                next.prompt = draft.prompt
                if draft.cwd.isEmpty || draft.cwd == next.cwd { draft = next }
            }
            if draft.cwd.isEmpty, let first = workspaces?.first { draft.cwd = first.cwd }
        }
        .onChange(of: draft) { touched = true }
    }

    private func save() async throws {
        UIApplication.dismissKeyboard()
        let input: RemoteScheduleInput
        switch draft.validate() {
        case .success(let value): input = value
        case .failure(let failure):
            GHaptics.error()
            throw APIError(status: nil, message: failure.message)
        }
        do {
            let saved: RemoteScheduleSummary
            if let editing {
                saved = try await store.update(editing.id, input)
            } else {
                saved = try await store.create(input)
            }
            GHaptics.success()
            onSaved(saved)
        } catch {
            GHaptics.error()
            throw error
        }
    }

    private func loadWorkspaces() async {
        workspaces = (try? await SessionsRepository.workspaces()) ?? []
    }

    private var folderOptions: [RemoteWorkspace] {
        var list = workspaces ?? []
        if !draft.cwd.isEmpty, !list.contains(where: { $0.cwd == draft.cwd }) {
            let name = draft.cwd.split(separator: "/").last.map(String.init) ?? draft.cwd
            list.insert(RemoteWorkspace(cwd: draft.cwd, folderName: name), at: 0)
        }
        return list
    }

    private var folderPicker: some View {
        let options = folderOptions
        let current = options.first { $0.cwd == draft.cwd }
        return Menu {
            if options.isEmpty {
                Text(workspaces == nil ? "Loading folders" : "No folders yet")
            }
            ForEach(options) { workspace in
                Button {
                    GHaptics.selection()
                    draft.cwd = workspace.cwd
                } label: {
                    if workspace.cwd == draft.cwd {
                        Label(workspace.folderName, systemImage: GSymbol.check)
                    } else {
                        Text(workspace.folderName)
                    }
                    Text(PathText.abbreviate(workspace.cwd))
                }
            }
        } label: {
            pickerLabel(
                icon: GSymbol.folder,
                title: current?.folderName ?? "Choose folder",
                subtitle: current.map { PathText.abbreviate($0.cwd) },
                placeholder: current == nil
            )
        }
        .accessibilityLabel("Folder, \(current?.folderName ?? "none")")
    }

    private var modelPicker: some View {
        Menu {
            Button {
                GHaptics.selection()
                draft.model = nil
            } label: {
                if draft.model == nil {
                    Label("Default", systemImage: GSymbol.check)
                } else {
                    Text("Default")
                }
            }
            if let models = store.models {
                ForEach(models) { model in
                    Button {
                        GHaptics.selection()
                        draft.model = model.value
                    } label: {
                        if draft.model == model.value {
                            Label(model.displayName, systemImage: GSymbol.check)
                        } else {
                            Text(model.displayName)
                        }
                        if !model.description.isEmpty { Text(model.description) }
                    }
                }
            } else {
                Text("Loading models")
            }
        } label: {
            pickerLabel(
                icon: GSymbol.cpu,
                title: ModelLabel.text(draft.model, models: store.models),
                subtitle: nil,
                placeholder: false
            )
        }
        .accessibilityLabel("Model, \(ModelLabel.text(draft.model, models: store.models))")
    }

    private func pickerLabel(icon: String, title: String, subtitle: String?, placeholder: Bool) -> some View {
        HStack(spacing: Theme.Space.s3) {
            GIcon(icon, size: 12, weight: .medium)
                .foregroundStyle(Theme.Color.textMute)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.Font.make(.base, .medium))
                    .foregroundStyle(placeholder ? Theme.Color.textFaint : Theme.Color.text)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(Theme.Font.mono(11.5))
                        .foregroundStyle(Theme.Color.textMute)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
            GIcon("chevron.up.chevron.down", size: 11, weight: .medium)
                .foregroundStyle(Theme.Color.textMute)
        }
        .padding(.vertical, 8)
        .gFieldChrome(focused: false, minHeight: 46)
        .contentShape(Rectangle())
    }

    private var timing: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            GSegmented(selection: $draft.cadence, options: [
                GOption(ScheduleDraft.Cadence.once, "Once"),
                GOption(ScheduleDraft.Cadence.every, "Every"),
                GOption(ScheduleDraft.Cadence.daily, "Daily"),
                GOption(ScheduleDraft.Cadence.weekly, "Weekly"),
            ])
            Group {
                switch draft.cadence {
                case .once:
                    fieldRow("Run at") {
                        DatePicker("Run at", selection: $draft.onceAt, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                            .labelsHidden()
                    }
                case .every:
                    VStack(alignment: .leading, spacing: Theme.Space.s2) {
                        HStack(spacing: Theme.Space.s3) {
                            Text("Every")
                                .font(Theme.Font.make(.base, .medium))
                                .foregroundStyle(Theme.Color.textDim)
                            GTextField("30", text: $draft.everyAmount, mono: true, keyboard: .numberPad)
                                .frame(width: 84)
                            GSegmented(selection: $draft.everyUnit, options: [
                                GOption(ScheduleDraft.Unit.minutes, "Minutes"),
                                GOption(ScheduleDraft.Unit.hours, "Hours"),
                            ])
                        }
                    }
                case .daily:
                    fieldRow("Every day at") { timePicker }
                case .weekly:
                    VStack(alignment: .leading, spacing: Theme.Space.s3) {
                        WeekdayPicker(days: $draft.weeklyDays)
                        fieldRow("At") { timePicker }
                    }
                }
            }
            .transition(.opacity.combined(with: .offset(y: -4)))
        }
    }

    private var timePicker: some View {
        DatePicker("Time", selection: $draft.timeOfDay, displayedComponents: .hourAndMinute)
            .labelsHidden()
    }

    private func fieldRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Text(label)
                .font(Theme.Font.make(.base, .medium))
                .foregroundStyle(Theme.Color.textDim)
            Spacer(minLength: 0)
            content()
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 50)
        .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.field))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.field)
                .strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline)
        )
    }

    private var babysitter: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text("Answers Claude's prompts during runs, while you're away.")
                .font(Theme.Font.sm)
                .foregroundStyle(Theme.Color.textMute)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 2)
            ruleCard("Permission requests", armed: draft.permission != .none) {
                GSegmented(selection: $draft.permission, options: [
                    GOption(ScheduleDraft.Gate.none, "Do nothing"),
                    GOption(ScheduleDraft.Gate.approve, "Approve"),
                    GOption(ScheduleDraft.Gate.deny, "Deny"),
                ])
                if draft.permission == .deny {
                    GTextArea("Deny message (optional)", text: $draft.permissionMessage, minLines: 2, maxLines: 5)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
            ruleCard("Questions", armed: draft.question != .none) {
                GSegmented(selection: $draft.question, options: [
                    GOption(ScheduleDraft.Question.none, "Do nothing"),
                    GOption(ScheduleDraft.Question.answer, "Answer"),
                ])
                if draft.question == .answer {
                    GTextArea("I'm not here. Use your best judgement and keep going.", text: $draft.questionMessage, minLines: 2, maxLines: 5)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
            toggleCard(
                "Auto-resume",
                detail: "Picks the run back up when a usage limit resets.",
                isOn: $draft.autoResume,
                tone: .babysit
            )
        }
    }

    private var statusOptions: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            toggleCard(
                "Always show status",
                detail: "Keep it in the Mac sidebar even after you've read it.",
                isOn: $draft.alwaysShowStatus,
                tone: .accent
            )
            toggleCard("Chime on yellow", detail: "Play a sound on your Mac when a run needs a look.", isOn: $draft.chimeOnYellow, tone: .warn)
            toggleCard("Chime on red", detail: "Play a sound on your Mac when a run goes wrong.", isOn: $draft.chimeOnRed, tone: .danger)
        }
    }

    private func ruleCard<Content: View>(_ title: String, armed: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Theme.Font.make(.base, .semibold))
                .foregroundStyle(Theme.Color.text)
            content()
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

    private func toggleCard(_ title: String, detail: String, isOn: Binding<Bool>, tone: GTone) -> some View {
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
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(tone.fg)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.button + 2))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.button + 2)
                .strokeBorder(isOn.wrappedValue && tone == .babysit ? Theme.Color.babysitBorder : Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline)
        )
        .animation(Theme.Motion.fast, value: isOn.wrappedValue)
    }

    private func section<Content: View>(_ title: String, tone: GTone? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(title)
                .font(Theme.Font.make(.xs, .semibold))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(tone?.fg ?? Theme.Color.textMute)
                .animation(Theme.Motion.fast, value: tone == nil)
            content()
        }
    }
}

private struct WeekdayPicker: View {
    @Binding var days: Set<Int>

    private static let letters = [1: "M", 2: "T", 3: "W", 4: "T", 5: "F", 6: "S", 0: "S"]
    private static let names = [1: "Monday", 2: "Tuesday", 3: "Wednesday", 4: "Thursday", 5: "Friday", 6: "Saturday", 0: "Sunday"]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ScheduleDraft.mondayFirst, id: \.self) { day in
                let on = days.contains(day)
                Button {
                    GHaptics.selection()
                    withAnimation(Theme.Motion.spring) {
                        if on { days.remove(day) } else { days.insert(day) }
                    }
                } label: {
                    Text(Self.letters[day] ?? "")
                        .font(Theme.Font.make(.md, .semibold))
                        .foregroundStyle(on ? Theme.Color.accentInk : Theme.Color.textDim)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(on ? Theme.Color.accent : Theme.Color.surfaceLow, in: Circle())
                        .overlay(Circle().strokeBorder(on ? Color.clear : Theme.Color.border, lineWidth: Theme.Layout.hairline))
                        .contentShape(Circle())
                }
                .buttonStyle(GPressStyle(pressedOpacity: 0.85))
                .accessibilityLabel(Self.names[day] ?? "")
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

enum PathText {
    static func abbreviate(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 2, parts[0] == "Users" {
            return "~/" + parts.dropFirst(2).joined(separator: "/")
        }
        return path
    }
}
