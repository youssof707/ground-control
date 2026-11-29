import SwiftUI

struct GTab: Identifiable, Hashable {
    let id: String
    let label: String
    let symbol: String
    var badge: Int = 0
}

struct GTabBar: View {
    let tabs: [GTab]
    @Binding var selection: String
    var onReselect: (String) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let on = tab.id == selection
                Button {
                    if on { onReselect(tab.id) } else { selection = tab.id }
                } label: {
                    VStack(spacing: 4) {
                        GIcon(tab.symbol, size: 18, weight: on ? .semibold : .regular)
                            .frame(height: 22)
                            .overlay(alignment: .topTrailing) {
                                if tab.badge > 0 {
                                    GCountBadge(count: tab.badge)
                                        .offset(x: 12, y: -5)
                                }
                            }
                        Text(tab.label)
                            .font(Theme.Font.make(.xs, .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(on ? Theme.Color.text : Theme.Color.textMute)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(GPressStyle(pressedOpacity: 0.7))
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .background(Theme.Color.win.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { GDivider() }
    }
}
