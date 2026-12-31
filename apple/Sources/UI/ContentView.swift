import SwiftUI

/// The map fills the window; a glass panel holds the current mode; a glass tab bar switches modes.
struct ContentView: View {
    @State private var atlas = AtlasModel()
    @AppStorage("panelWidth") private var panelWidth = 460.0
    @AppStorage("panelWidthLow") private var lowWidth = 350.0
    @State private var dragStart: Double?
    @State private var tall = false

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width >= 820
            ZStack {
                MapArea(atlas: atlas, insets: insets(g.size, wide), wide: wide, panelWidth: wide && atlas.panelOpen ? width(g.size) + 12 : 0)
                if wide { sidebar(g.size) } else { sheet(g.size) }
            }
            #if os(iOS)
            .onChange(of: g.size, initial: true) { _, s in atlas.low = s.width >= 600 && (s.height < 800 || s.width < 820) }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 820, minHeight: 600)
        #endif
        .task { await atlas.load() }
        .sheet(isPresented: Binding(get: { atlas.showWelcome }, set: { atlas.showWelcome = $0 })) { WelcomeView(atlas: atlas) }
        .sheet(isPresented: Binding(get: { atlas.showSettings }, set: { atlas.showSettings = $0 })) { SettingsView(atlas: atlas) }
    }

    private func width(_ s: CGSize) -> CGFloat { atlas.low ? min(max(lowWidth, 310), s.width * 0.45) : min(max(panelWidth, 360), min(680, s.width - 400)) }

    private func insets(_ s: CGSize, _ wide: Bool) -> EdgeInsets {
        if wide { return EdgeInsets(top: 60, leading: atlas.panelOpen ? width(s) + 36 : 30, bottom: atlas.low ? atlas.run == nil ? 78 : 262 : 100, trailing: 70) }
        return EdgeInsets(top: 60, leading: 24, bottom: atlas.panelOpen ? s.height * 0.5 + 20 : atlas.run != nil ? 260 : 110, trailing: 24)
    }

    private func sidebar(_ s: CGSize) -> some View {
        HStack(spacing: 0) {
            if atlas.panelOpen {
                PanelView(atlas: atlas)
                    .frame(width: width(s))
                    .frame(maxHeight: .infinity)
                    .background(Theme.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .trailing) { resizer }
                    .padding(atlas.low ? 8 : 12)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            VStack { Spacer(); AtlasTabBar(atlas: atlas).padding(.bottom, atlas.low ? 6 : 24) }
                .frame(maxWidth: .infinity)
        }
    }

    /// Drag the panel's edge; double-click resets it.
    private var resizer: some View {
        Capsule().fill(.secondary.opacity(0.5)).frame(width: 4, height: 40)
            .padding(.horizontal, 5).frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in if dragStart == nil { dragStart = atlas.low ? lowWidth : panelWidth }; let w = (dragStart ?? 460) + v.translation.width; if atlas.low { lowWidth = min(max(w, 310), 510) } else { panelWidth = min(max(w, 360), 680) } }
                .onEnded { _ in dragStart = nil })
            .onTapGesture(count: 2) { panelWidth = 460; lowWidth = 350 }
            #if os(macOS)
            .pointerStyle(.columnResize)
            #endif
            .accessibilityLabel("Resize sidebar")
    }

    private func sheet(_ s: CGSize) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if atlas.panelOpen {
                VStack(spacing: 0) {
                    Capsule().fill(.secondary.opacity(0.5)).frame(width: 36, height: 5).padding(8).frame(maxWidth: .infinity).contentShape(Rectangle())
                        .gesture(DragGesture().onEnded { v in
                            withAnimation(.snappy) {
                                if v.translation.height < -30 { tall = true }
                                else if v.translation.height > 30 { if tall { tall = false } else { atlas.panelOpen = false } }
                            }
                        })
                    PanelView(atlas: atlas)
                }
                .frame(maxWidth: 760).frame(height: s.height * (tall ? 0.82 : 0.48))
                .background(Theme.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.horizontal, 8).padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            AtlasTabBar(atlas: atlas).padding(.bottom, 8)
        }
    }
}
