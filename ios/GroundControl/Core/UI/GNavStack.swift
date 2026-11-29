import SwiftUI
import Observation

@MainActor
@Observable
final class GNavigator {
    struct Page: Identifiable {
        let id = UUID()
        let key: String?
        let view: AnyView
        var leaving = false
    }

    fileprivate(set) var pages: [Page] = []

    var depth: Int { pages.filter { !$0.leaving }.count }

    func push(_ view: some View, key: String? = nil) {
        if let key, pages.last(where: { !$0.leaving })?.key == key { return }
        UIApplication.dismissKeyboard()
        pages.append(Page(key: key, view: AnyView(view)))
    }

    func pop() {
        guard let index = pages.lastIndex(where: { !$0.leaving }) else { return }
        UIApplication.dismissKeyboard()
        let id = pages[index].id
        withAnimation(Theme.Motion.nav) { pages[index].leaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(340))
            pages.removeAll { $0.id == id }
        }
    }

    func popToRoot() {
        guard !pages.isEmpty else { return }
        withAnimation(Theme.Motion.nav) {
            for index in pages.indices { pages[index].leaving = true }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(340))
            pages.removeAll { $0.leaving }
        }
    }
}

struct GNavStack<Root: View>: View {
    let root: Root
    @State private var nav: GNavigator
    @State private var dragX: CGFloat = 0

    init(navigator: GNavigator? = nil, @ViewBuilder root: () -> Root) {
        self.root = root()
        _nav = State(initialValue: navigator ?? GNavigator())
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let top = (nav.pages.lastIndex { !$0.leaving }.map { $0 + 1 }) ?? 0
            ZStack {
                GNavLayer(width: width, level: 0, top: top, dragX: dragX, startsEntered: true) {
                    root
                }
                ForEach(Array(nav.pages.enumerated()), id: \.element.id) { index, page in
                    GNavLayer(width: width, level: index + 1, top: top, dragX: dragX, startsEntered: false) {
                        page.view
                    }
                }
            }
            .animation(Theme.Motion.nav, value: top)
            .overlay(alignment: .leading) {
                if top > 0 {
                    Color.clear
                        .frame(width: 22)
                        .contentShape(Rectangle())
                        .gesture(edgeSwipe(width: width))
                }
            }
        }
        .environment(nav)
    }

    private func edgeSwipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { dragX = max(0, $0.translation.width) }
            .onEnded { value in
                let fast = value.predictedEndTranslation.width > width * 0.6
                if dragX > width / 3 || fast {
                    withAnimation(Theme.Motion.nav) {
                        nav.pop()
                        dragX = 0
                    }
                } else {
                    withAnimation(Theme.Motion.spring) { dragX = 0 }
                }
            }
    }
}

private struct GNavLayer<Content: View>: View {
    let width: CGFloat
    let level: Int
    let top: Int
    let dragX: CGFloat
    let startsEntered: Bool
    @ViewBuilder let content: () -> Content
    @State private var entered = false

    private var offset: CGFloat {
        if level > top { return width }
        if level == top { return dragX }
        if level == top - 1 { return -width * 0.3 * (1 - min(1, dragX / width)) }
        return -width * 0.3
    }

    var body: some View {
        let shifted = (startsEntered || entered) ? offset : width
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Color.bg.ignoresSafeArea())
            .overlay {
                if level < top {
                    Theme.Color.shade.opacity(level == top - 1 ? 0.35 * (1 - min(1, dragX / width)) : 0.35)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
            .shadow(color: Theme.Color.shade.opacity(shifted > 0 ? 0.4 : 0), radius: 12, x: -2)
            .offset(x: shifted)
            .opacity(level < top - 1 ? 0 : 1)
            .allowsHitTesting(level == top)
            .onAppear {
                if !startsEntered {
                    withAnimation(Theme.Motion.nav) { entered = true }
                }
            }
    }
}

struct GTopBar<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    let leading: Leading
    let trailing: Trailing
    @Environment(GNavigator.self) private var nav: GNavigator?

    init(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.leading = leading()
        self.trailing = trailing()
    }

    private var showsBack: Bool {
        Leading.self == EmptyView.self && (nav?.depth ?? 0) > 0
    }

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            if Leading.self == EmptyView.self {
                if showsBack, let nav {
                    Button {
                        nav.pop()
                    } label: {
                        GIcon(GSymbol.chevronLeft, size: 16)
                            .foregroundStyle(Theme.Color.textDim)
                            .frame(width: 40, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GPressStyle())
                    .accessibilityLabel("Back")
                    .padding(.leading, -8)
                }
            } else {
                leading
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.Font.make(showsBack ? .lg : .xl, .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(Theme.Color.text)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Theme.Font.make(.sm))
                        .foregroundStyle(Theme.Color.textMute)
                        .lineLimit(1)
                }
            }
            .padding(.leading, showsBack ? -4 : 0)
            Spacer(minLength: Theme.Space.s1)
            trailing
        }
        .padding(.leading, Theme.Space.s4)
        .padding(.trailing, Theme.Space.s2)
        .frame(height: Theme.Layout.topBarHeight)
        .frame(maxWidth: .infinity)
        .background(Theme.Color.bg.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { GDivider() }
    }
}

extension GTopBar where Leading == EmptyView, Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension GTopBar where Leading == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, trailing: trailing)
    }
}
