import Inject
import SwiftUI

enum GTone {
    case neutral, ok, warn, danger, info, accent, babysit, muted, tasks

    var fg: Color {
        switch self {
        case .neutral: Theme.Color.textDim
        case .muted: Theme.Color.textDim
        case .ok: Theme.Color.ok
        case .warn: Theme.Color.warn
        case .danger: Theme.Color.danger
        case .info: Theme.Color.info
        case .accent: Theme.Color.accent
        case .babysit: Theme.Color.babysit
        case .tasks: Theme.Color.text
        }
    }

    var soft: Color {
        switch self {
        case .neutral: Theme.Color.neutralSoft
        case .muted: .clear
        case .ok: Theme.Color.okSoft
        case .warn: Theme.Color.warnSoft
        case .danger: Theme.Color.dangerSoft
        case .info: Theme.Color.infoSoft
        case .accent: Theme.Color.accentSoft
        case .babysit: Theme.Color.babysitSoft
        case .tasks: Theme.Color.text.opacity(0.14)
        }
    }

    var border: Color {
        switch self {
        case .neutral: Theme.Color.neutralBorder
        case .muted: Theme.Color.border
        case .ok: Theme.Color.okBorder
        case .warn: Theme.Color.warnBorder
        case .danger: Theme.Color.dangerBorder
        case .info: Theme.Color.infoBorder
        case .accent: Theme.Color.accentBorder
        case .babysit: Theme.Color.babysitBorder
        case .tasks: Theme.Color.text.opacity(0.40)
        }
    }

    var dot: Color {
        self == .muted ? Theme.Color.textMute : fg
    }
}

struct GPill: View {
    let text: String
    var tone: GTone
    var icon: String?
    var dot: Bool
    var pulse: Bool
    var spinning: Bool

    init(_ text: String, tone: GTone = .neutral, icon: String? = nil, dot: Bool = false, pulse: Bool = false, spinning: Bool = false) {
        self.text = text
        self.tone = tone
        self.icon = icon
        self.dot = dot
        self.pulse = pulse
        self.spinning = spinning
    }

    @ObserveInjection var inject
    var body: some View {
        HStack(spacing: 6) {
            if spinning {
                GSpinner(size: 9)
            } else if dot {
                GDot(color: tone.dot, ring: pulse ? tone.soft : nil, pulse: pulse)
            } else if let icon {
                GIcon(icon, size: 9.5)
            }
            Text(text)
                .font(Theme.Font.of(11.5, .medium))
                .tracking(0.1)
                .lineLimit(1)
        }
        .foregroundStyle(tone.fg)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(tone.soft, in: RoundedRectangle(cornerRadius: Theme.Radius.pill))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.pill)
                .strokeBorder(tone.border, lineWidth: Theme.Layout.hairline)
        )
        .fixedSize()
        .enableInjection()
    }
}

struct GDot: View {
    let color: Color
    var ring: Color?
    var pulse = false
    var size: CGFloat = 6
    @State private var on = false

    @ObserveInjection var inject
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .background {
                if let ring {
                    Circle()
                        .fill(ring)
                        .frame(width: size + 6, height: size + 6)
                        .scaleEffect(pulse && on ? 1.35 : 1)
                        .opacity(pulse && on ? 0.4 : 1)
                }
            }
            .onAppear {
                guard pulse else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { on = true }
            }
        .enableInjection()
    }
}

struct GStatusPill: View {
    let status: SessionStatus
    var mode: SessionMode?
    var pendingToolName: String?

    @ObserveInjection var inject
    var body: some View {
        Group {
            let style = GStatusStyle(status: status, mode: mode, pendingToolName: pendingToolName)
            GPill(style.label, tone: style.tone, dot: true, pulse: style.pulse)
        }
        .enableInjection()
    }
}

struct GStatusStyle {
    let label: String
    let tone: GTone
    let pulse: Bool

    init(status: SessionStatus, mode: SessionMode?, pendingToolName: String?) {
        switch status {
        case .running:
            label = mode == .plan ? "planning" : "running"
            tone = .ok
            pulse = true
        case .awaitingPermission:
            label = pendingToolName == "ExitPlanMode" ? "planning complete" : "waiting for input"
            tone = .warn
            pulse = false
        case .done:
            label = "done"
            tone = .info
            pulse = false
        case .errored:
            label = "errored"
            tone = .danger
            pulse = false
        case .usageLimit:
            label = "usage limit"
            tone = .danger
            pulse = false
        case .idle, .cancelled:
            label = "idle"
            tone = .muted
            pulse = false
        }
    }
}

struct GCountBadge: View {
    let count: Int
    var tone: GTone = .warn

    @ObserveInjection var inject
    var body: some View {
        Text("\(count)")
            .font(Theme.Font.mono(10, .semibold))
            .foregroundStyle(Theme.Color.accentInk)
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 16)
            .background(tone.fg, in: Capsule())
            .contentTransition(.numericText(value: Double(count)))
            .animation(Theme.Motion.spring, value: count)
        .enableInjection()
    }
}
