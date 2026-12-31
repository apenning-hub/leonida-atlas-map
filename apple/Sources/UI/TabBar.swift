import SwiftUI

/// Floating Liquid Glass tab bar: the modes, with Search as its own button.
struct AtlasTabBar: View {
    @Bindable var atlas: AtlasModel
    var tab: CGFloat = 62          // how wide each one is
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 0) { ForEach(Mode.tabs) { button($0) } }
                    .padding(4)
                    .glassEffect(.regular.interactive(), in: Capsule())
                Button { act(.search) } label: {
                    Image(systemName: Mode.search.symbol).font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(active(.search) ? Color.accentColor : .primary)
                        .frame(width: 60, height: 60).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .keyboardShortcut("f", modifiers: .command)
                .accessibilityLabel("Search").accessibilityAddTraits(active(.search) ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Label("Search", systemImage: Mode.search.symbol) }
                .tip("Search (⌘F)")
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Tabs").accessibilitySortPriority(2)
    }

    private func active(_ m: Mode) -> Bool { atlas.panelShown && atlas.mode == m }
    private func act(_ m: Mode) { withAnimation(.snappy(duration: 0.35)) { atlas.select(m) } }

    private func button(_ m: Mode) -> some View {
        Button { act(m) } label: {
            VStack(spacing: 3) {
                Image(systemName: m.symbol).symbolEffect(.bounce, value: atlas.mode == m).font(.system(size: 19, weight: .semibold)).frame(height: 24).accessibilityHidden(true)
                    .overlay(alignment: .topTrailing) {
                        if m == .filters, !atlas.cats.isEmpty {
                            Text("\(atlas.cats.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(.red, in: Capsule()).offset(x: 13, y: -5)
                        }
                    }
                Text(m.title).font(.system(size: 11, weight: active(m) ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(active(m) ? Color.accentColor : .primary)
            .frame(width: tab, height: 52)
            .background {
                if active(m) { Capsule().fill(.primary.opacity(0.1)).matchedGeometryEffect(id: "lens", in: glass) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\((Mode.tabs.firstIndex(of: m) ?? 0) + 1)")), modifiers: .command)
        .accessibilityLabel(m.title).accessibilityValue(m == .filters && !atlas.cats.isEmpty ? "\(atlas.cats.count) on" : "")
        .accessibilityAddTraits(active(m) ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(m.title, systemImage: m.symbol) }
    }
}
