import SwiftUI

/// The four tabs. Under a thumb on a phone, as a bar of glass over the map; where the panel stands beside the map, inside it, over what they switch.
struct AtlasTabBar: View {
    @Bindable var atlas: AtlasModel
    var tab: CGFloat?              // how wide each one is; nil shares the panel's width
    @Namespace private var lens
    @Environment(\.colorScheme) private var scheme
    private var inPanel: Bool { tab == nil }

    var body: some View {
        HStack(spacing: 0) { ForEach(Mode.allCases) { button($0) } }
            .padding(inPanel ? 3 : 4)
            .modifier(Ground(inPanel: inPanel))
            .accessibilityElement(children: .contain).accessibilityLabel("Tabs").accessibilitySortPriority(inPanel ? 0 : 2)        // in the panel they are read where they stand: after the title and the box
    }

    private struct Ground: ViewModifier {
        let inPanel: Bool
        func body(content: Content) -> some View {
            if inPanel { content.background(.quaternary, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) } else { content.glassEffect(.regular.interactive(), in: Capsule()) }
        }
    }

    private func active(_ m: Mode) -> Bool { atlas.panelShown && atlas.mode == m }

    private func button(_ m: Mode) -> some View {
        Button { withAnimation(.snappy(duration: 0.35)) { atlas.select(m, tucks: !inPanel) } } label: {
            VStack(spacing: inPanel ? 1 : 3) {
                Image(systemName: m.symbol).font(.system(size: inPanel ? 16 : 19, weight: .semibold)).frame(height: inPanel ? 20 : 24).accessibilityHidden(true)
                    .overlay(alignment: .topTrailing) {
                        if m == .filters, !atlas.cats.isEmpty {
                            Text("\(atlas.cats.count)").font(.system(size: 10, weight: .bold)).fixedSize().foregroundStyle(.white)
                                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Color.accentColor, in: Capsule()).offset(x: 13, y: -5)
                        }
                    }
                Text(m.title).font(.system(size: 11, weight: active(m) ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(active(m) && !(inPanel && scheme == .dark) ? Color.accentColor : .primary)
            .frame(width: tab, height: inPanel ? 44 : 52).frame(maxWidth: inPanel ? .infinity : nil)
            .background {
                if active(m) {
                    if inPanel { RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.raised).shadow(color: .black.opacity(0.12), radius: 2, y: 1).matchedGeometryEffect(id: "lens", in: lens) }
                    else { Capsule().fill(.primary.opacity(0.1)).matchedGeometryEffect(id: "lens", in: lens) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m.title).accessibilityValue(m == .filters && !atlas.cats.isEmpty ? "\(atlas.cats.count) on" : "")
        .accessibilityAddTraits(active(m) ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(m.title, systemImage: m.symbol) }
    }
}
