import SwiftUI

/// The map fills the window; a glass panel holds the current mode; a glass tab bar switches modes.
struct ContentView: View {
    @State private var atlas = AtlasModel()
    @AppStorage("panelWidth") private var panelWidth = 460.0
    @AppStorage("panelWidthLow") private var lowWidth = 350.0
    @State private var dragStart: Double?
    @State private var tall = false
    @State private var whole: Whole?            // the room there is when no keyboard is up
    @State private var card: CGFloat = 0        // how high what sits over the tab bar is
    @Environment(\.dynamicTypeSize) private var type

    private struct Whole: Equatable { let size: CGSize, safe: EdgeInsets }
    #if os(macOS)
    private static let touch = false
    #else
    private static let touch = true
    #endif

    var body: some View {
        GeometryReader { g in
            let w = whole ?? Whole(size: g.size, safe: g.safeAreaInsets)
            let p = ScreenPlan(size: w.size, keyboard: w.size.height - g.size.height, touch: Self.touch)
            ZStack {
                MapArea(atlas: atlas, plan: p, insets: insets(p, w.safe), panelWidth: p.wide && atlas.panelShown ? side(p) + 12 : 0, card: $card)
                    .ignoresSafeArea(.keyboard)
                if p.wide { sidebar(p) } else { sheet(p) }
            }
            .onChange(of: p, initial: true) { _, p in if atlas.low != p.low { atlas.low = p.low }; if atlas.phone != p.phone { atlas.phone = p.phone } }
        }
        .background {
            Color.clear.onGeometryChange(for: Whole.self) { Whole(size: $0.size, safe: $0.safeAreaInsets) } action: { whole = $0 }.ignoresSafeArea(.keyboard)
        }
        #if os(macOS)
        .frame(minWidth: 820, minHeight: 600)
        #endif
        .task { await atlas.load() }
        .sheet(isPresented: Binding(get: { atlas.showWelcome }, set: { atlas.showWelcome = $0 })) { WelcomeView(atlas: atlas) }
        .sheet(isPresented: Binding(get: { atlas.showSettings }, set: { atlas.showSettings = $0 })) { SettingsView(atlas: atlas) }
    }

    private func side(_ p: ScreenPlan) -> CGFloat { p.sidebar(normal: panelWidth, low: lowWidth) }

    /// How much of the map is covered, from the edges of the screen.
    private func insets(_ p: ScreenPlan, _ safe: EdgeInsets) -> EdgeInsets {
        let calm = ScreenPlan(size: p.size, touch: p.touch)          // the map stays where it is while you type or pull the sheet up
        let beside = atlas.panelShown ? side(p) : p.phone && (atlas.selected != nil || atlas.me != nil) ? ScreenPlan.card : 0
        let c = calm.covered(side: beside, sheet: atlas.panelShown ? calm.sheet(tall: false, bigText: type.isAccessibilitySize) : 0, card: card)
        return EdgeInsets(top: c.top + safe.top, leading: c.leading + safe.leading, bottom: c.bottom + safe.bottom, trailing: c.trailing + safe.trailing)
    }

    private func sidebar(_ p: ScreenPlan) -> some View {
        HStack(spacing: 0) {
            if atlas.panelShown {
                PanelView(atlas: atlas)
                    .frame(width: side(p))
                    .frame(maxHeight: .infinity)
                    .background(Theme.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .trailing) { resizer }
                    .padding(p.low ? 8 : 12)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            VStack { Spacer(); if !p.typing { AtlasTabBar(atlas: atlas, tab: p.tab(Mode.tabs.count, beside: atlas.panelShown ? side(p) + 16 : 0)).padding(.bottom, p.low ? 6 : 24) } }
                .frame(maxWidth: .infinity)
        }
    }

    /// Drag the panel's edge; double-click resets it.
    private var resizer: some View {
        Capsule().fill(.secondary.opacity(0.5)).frame(width: 4, height: 40)
            .padding(.horizontal, 5).frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in resize(to: (dragStart ?? (atlas.low ? lowWidth : panelWidth)) + v.translation.width, from: v) }
                .onEnded { _ in dragStart = nil })
            .onTapGesture(count: 2) { panelWidth = 460; lowWidth = 350 }
            #if os(macOS)
            .pointerStyle(.columnResize)
            #endif
            .accessibilityElement().accessibilityLabel("Sidebar width").accessibilityValue("\(Int(atlas.low ? lowWidth : panelWidth)) points")
            .accessibilityAdjustableAction { d in resize(to: (atlas.low ? lowWidth : panelWidth) + (d == .increment ? 40 : -40), from: nil) }
    }
    private func resize(to w: Double, from drag: DragGesture.Value?) {
        if drag != nil, dragStart == nil { dragStart = atlas.low ? lowWidth : panelWidth }
        if atlas.low { lowWidth = min(max(w, 310), 510) } else { panelWidth = min(max(w, 360), 680) }
    }

    private func sheet(_ p: ScreenPlan) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if atlas.panelShown {
                VStack(spacing: 0) {
                    grabber(p.typing)
                    PanelView(atlas: atlas)
                }
                .frame(maxWidth: 760).frame(height: p.sheet(tall: tall, bigText: type.isAccessibilitySize))
                .background(Theme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.horizontal, 8).padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !p.typing { AtlasTabBar(atlas: atlas, tab: p.tab(Mode.tabs.count, beside: 0)).padding(.bottom, 8).transition(.opacity) }
        }
        .animation(.snappy(duration: 0.25), value: p.typing)
    }

    /// The handle on top of the sheet: pull up for more, down for less, down again to put it away.
    private func grabber(_ typing: Bool) -> some View {
        Capsule().fill(.secondary.opacity(0.5)).frame(width: 36, height: 5).padding(.vertical, 9).frame(maxWidth: .infinity).contentShape(Rectangle())
            .gesture(DragGesture().onEnded { v in
                if typing { hideKeyboard() } else if v.translation.height < -30 { step(up: true) } else if v.translation.height > 30 { step(up: false) }
            })
            .onTapGesture { if typing { hideKeyboard() } else { step(up: !tall) } }
            .accessibilityElement().accessibilityLabel("Panel").accessibilityValue(tall ? "Full height" : "Half height")
            .accessibilityAdjustableAction { step(up: $0 == .increment) }
    }
    private func step(up: Bool) {
        withAnimation(.snappy) {
            if up { tall = true } else if tall { tall = false } else { atlas.panelOpen = false }
        }
    }
    private func hideKeyboard() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }
}
