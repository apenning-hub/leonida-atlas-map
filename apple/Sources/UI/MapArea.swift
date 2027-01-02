import SwiftUI

struct MapArea: View {
    @Bindable var atlas: AtlasModel
    var plan: ScreenPlan
    var insets: EdgeInsets            // covered, from the edges of the screen
    var slack = EdgeInsets()          // how much of that the whole island can do without
    var panelWidth: CGFloat
    @Binding var card: CGFloat        // how high the card over the tab bar is
    @Binding var high: CGFloat        // how high the card at the top of the map is
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage(MapStyle.key) private var style = MapStyle.atlas.rawValue
    @AppStorage(MapOverlay.outlinesKey) private var outlines = true
    @State private var key = false
    static let credit = "Places: Open GTA 6 Map · Map tiles, districts: gtadb.org · CC BY 4.0"

    var body: some View {
        ZStack {
            AtlasMapView(layer: atlas.layer, shown: atlas.shown, filtered: !atlas.cats.isEmpty, shownID: atlas.shownID, faded: atlas.found, selected: atlas.selected?.ref, insets: insets, slack: slack, command: atlas.mapCommand,
                         sections: atlas.data?.sections ?? [], landmarks: atlas.data?.landmarks ?? [],
                         me: atlas.me, route: atlas.run?.tour != nil ? [] : atlas.run.map { Array($0.stops[min($0.at, $0.stops.count)...]) } ?? [], guide: guide, tour: atlas.run.flatMap { r in r.tour.map { t in (t.id.uuidString + "\(r.at)", { t.path(from: r.at) }) } } ?? road, trip: atlas.trip, circling: atlas.circling,
                         onSelect: { item in DispatchQueue.main.async { withAnimation(.snappy) { atlas.selected = item } } },
                         onMe: { p in DispatchQueue.main.async { withAnimation(.snappy) { atlas.me = p; atlas.selected = nil } } },
                         onCircle: { r in DispatchQueue.main.async { withAnimation(.snappy) { atlas.circled(r) } } },
                         onReady: { atlas.mapView = $0 })
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    if plan.tabsInPanel, !atlas.panelOpen {
                        Button { withAnimation(.snappy) { atlas.panelOpen = true } } label: { Image(systemName: "sidebar.left").frame(width: 32, height: 32) }
                            .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Show the sidebar").tip("Show the sidebar")
                    }
                    if !atlas.layer.title.isEmpty, !(plan.sideways && (beside || plan.typing || card > plan.size.height - 64)), !(plan.phone && atlas.selected != nil && atlas.layer.items.count == 1) { pill }
                    Spacer(minLength: 56)
                }
                .frame(minHeight: plan.sideways ? 0 : 40, alignment: .top)
                if atlas.circling { HStack(spacing: 14) { Text("Draw around an area to grab everything in it").fixedSize(horizontal: false, vertical: true); Button("Cancel") { atlas.circling = false }.buttonStyle(.plain).foregroundStyle(Color.accentColor).roomy() }.font(.callout.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 11).glassEffect(.regular, in: Capsule()).padding(.trailing, plan.phone ? 56 : 0).transition(.scale.combined(with: .opacity)) }
                if !plan.stacked { VStack(spacing: 0) { place }.padding(.trailing, plan.sideways ? 0 : 54).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { high = $0 } }
                Spacer(minLength: 0)
                #if os(macOS)
                VStack(spacing: 0) {
                    Button { atlas.mapCommand = MapCommand(kind: .zoomIn) } label: { Image(systemName: "plus").frame(width: 36, height: 36).contentShape(Rectangle()) }.accessibilityLabel("Zoom in")
                    Button { atlas.mapCommand = MapCommand(kind: .zoomOut) } label: { Image(systemName: "minus").frame(width: 36, height: 36).contentShape(Rectangle()) }.accessibilityLabel("Zoom out")
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule())
                .frame(maxWidth: .infinity, alignment: .trailing)
                #endif
                if plan.wide, !plan.phone, !(atlas.low && atlas.run != nil) {
                    Text(Self.credit).font(.system(size: 10)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 3).background(.regularMaterial, in: Capsule())
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.bottom, -9)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, panelWidth).padding(plan.sideways ? 8 : 12)
            .animation(.spring(duration: 0.4, bounce: 0.28), value: atlas.selected?.ref)
            .animation(.snappy, value: atlas.layer.title)
            .animation(.snappy, value: atlas.circling)
            tools.accessibilityElement(children: .contain).accessibilitySortPriority(1).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(12)
            VStack(spacing: 0) { over }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { card = $0 }
                .frame(maxWidth: plan.sideways ? ScreenPlan.card : .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: plan.sideways ? .bottomLeading : .bottom)
                .padding(.leading, panelWidth).padding(.horizontal, plan.phone ? 8 : 12).padding(.bottom, plan.sideways ? ScreenPlan.gap : plan.overPanel(atlas.panelShown))
            if plan.wide, !plan.phone, !(atlas.low && atlas.run != nil), card == 0 || plan.size.width - panelWidth > 1000 { AreaName(atlas: atlas).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.trailing, 60).padding(.bottom, 32) }
            if let a = atlas.chat.caption, atlas.run == nil, atlas.race == nil, !(plan.phone && (plan.sideways || type.isAccessibilitySize) && atlas.trip != nil) { Caption(text: a) { atlas.chat.caption = nil }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.leading, panelWidth + (plan.phone ? 12 : 0)).padding(.trailing, plan.phone ? 66 : 0).padding(.top, !atlas.layer.title.isEmpty && plan.size.width - panelWidth < 1000 ? 62 : 14).transition(.move(edge: .top).combined(with: .opacity)) }
            if let l = atlas.cal.line, atlas.race == nil {
                CalSail(line: l, small: plan.phone || plan.low || plan.size.width - panelWidth < 560) { atlas.cal.hush() }.id(l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.bottom, plan.wide ? 0 : max(0, insets.bottom - 24)).ignoresSafeArea()
                    .transition(still ? .opacity : .move(edge: .trailing))
            }
            if let r = atlas.postcard {
                PostcardToss(region: r, room: plan.size.width - panelWidth).id(r.id).padding(.leading, panelWidth).padding(.bottom, plan.wide ? 0 : max(0, insets.bottom - 60)).transition(.identity)
            }
        }
        .animation(.snappy, value: atlas.chat.caption)
        .animation(.spring(duration: 0.8, bounce: 0.15), value: atlas.cal.line)
    }

    /// A card stands beside the map, where the panel was.
    private var beside: Bool { !plan.stacked && !atlas.panelShown && (atlas.selected != nil || near) }
    private var near: Bool { atlas.me != nil && atlas.selected == nil && atlas.run == nil && atlas.trip == nil && atlas.planning == nil && !(plan.phone && atlas.panelShown) }

    /// What was tapped, or what's closest to you.
    @ViewBuilder private var place: some View {
        let grow: UnitPoint = plan.stacked ? .bottom : .topLeading
        if let s = atlas.selected {
            Callout(atlas: atlas, item: s, room: plan.cardRoom(bigText: type.isAccessibilitySize, sheet: atlas.panelShown ? plan.sheet(tall: false, bigText: type.isAccessibilitySize) : 0)).id(s.ref)
                .transition(.asymmetric(insertion: .scale(scale: 0.8, anchor: grow).combined(with: .opacity), removal: .scale(scale: 0.92, anchor: grow).combined(with: .opacity)))
        } else if near, let me = atlas.me { NearYou(atlas: atlas, me: me, room: plan.cardRoom(bigText: type.isAccessibilitySize, sheet: atlas.panelShown ? plan.sheet(tall: false, bigText: type.isAccessibilitySize) : 0)).transition(.scale(scale: 0.8, anchor: grow).combined(with: .opacity)) }
    }

    /// What sits over the tab bar: one thing at a time, the most pressing first.
    @ViewBuilder private var over: some View {
        let rise = AnyTransition.move(edge: .bottom).combined(with: .opacity)
        if let r = atlas.race {
            RaceCard(atlas: atlas, race: r).id(r.id).transition(rise)
        } else if let n = atlas.planning {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Working out the quickest way round \(n)") }.font(.callout.weight(.semibold)).padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous)).transition(rise)
        } else if plan.phone, atlas.panelShown {
            EmptyView()
        } else if plan.stacked, atlas.selected != nil {
            place
        } else if atlas.selected != nil {
            EmptyView()
        } else if let r = atlas.run {
            if plan.wide || !atlas.panelShown { RunCard(atlas: atlas, run: r).transition(rise) }
        } else if let t = atlas.trip {
            if !(atlas.panelShown && atlas.mode == .ask) { TripCard(atlas: atlas, trip: t, live: true).id(t.id).frame(maxWidth: 340).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous)).transition(rise) }
        } else if plan.stacked { place }
    }

    /// The way round the stops of a route that was asked for.
    private var road: (id: String, path: () -> [CGPoint]) {
        guard let w = atlas.way, w.layer == atlas.layer.fitID, atlas.run == nil, atlas.trip == nil else { return ("", { [] }) }
        return (w.layer.uuidString, { w.path })
    }

    /// The dotted line from what's chosen to its nearest landmark.
    private var guide: [MapItem] {
        if let r = atlas.run, r.tour != nil, r.started == nil { return [] }       // looking at the whole route
        guard let s = atlas.selected ?? atlas.run?.stop, let n = atlas.finder?.near(s) else { return [] }
        let close = [n.icon, n.landmark].compactMap { $0 }.filter { $0.metres > 25 && $0.metres < 1500 }
        return [s] + close.map(\.from)
    }

    /// The map's own buttons, in one piece: what it looks like, all of it, and you.
    private var tools: some View {
        VStack(spacing: 0) {
            Menu {
                Picker("Map Style", selection: $style) { ForEach(MapStyle.allCases) { Text($0.title).tag($0.rawValue) } }.pickerStyle(.inline)
                Toggle("Area Outlines", systemImage: "point.topleft.down.to.point.bottomright.filled.curvepath", isOn: $outlines)
                Button("What the Colours Mean", systemImage: "info.circle") { key = true }
                Divider()
                Button("Circle an Area", systemImage: "lasso") { atlas.circling = true }
            } label: { symbol("map") }
            .menuIndicator(.hidden).buttonStyle(.plain).accessibilityLabel("Map options").tip("Map options")
            .popover(isPresented: $key, arrowEdge: .trailing) { MapKey(style: MapStyle(rawValue: style) ?? .atlas).padding(18).frame(width: 340).presentationCompactAdaptation(.popover) }
            Divider().frame(width: 28)
            tool("arrow.up.left.and.arrow.down.right", "Show All of Leonida") { atlas.mapCommand = MapCommand(kind: .home) }
            Divider().frame(width: 28)
            tool(atlas.me == nil ? "figure.stand" : "figure.wave", atlas.me == nil ? "Put Me on the Map" : "Go to Me") { atlas.goToMe() }
        }
        .fixedSize().glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)        // a bigger symbol would burst out of its button
    }
    private func tool(_ name: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { symbol(name) }.buttonStyle(.plain).accessibilityLabel(label).tip(label)
    }
    private func symbol(_ name: String) -> some View {
        #if os(macOS)
        let side: CGFloat = 38
        #else
        let side: CGFloat = 46
        #endif
        return Image(systemName: name).font(.system(size: 17, weight: .medium)).contentTransition(.symbolEffect(.replace)).foregroundStyle(Color.primary).frame(width: side, height: side).contentShape(Rectangle())
    }

    private var pill: some View {
        HStack(spacing: 8) {
            Text(atlas.layer.title).fontWeight(.semibold).lineLimit(1)
            if atlas.run == nil, atlas.layer.items.count > 1 { Button { withAnimation(.snappy) { atlas.startRun(atlas.layer.items) } } label: { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill").roomy(13) }.buttonStyle(.plain).accessibilityLabel("Start a run").tip("Start a run through these") }
            if !atlas.layer.items.isEmpty { Text(atlas.layerCount.formatted()).foregroundStyle(.secondary) }
            Button { atlas.clear() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).roomy(13) }.buttonStyle(.plain).accessibilityLabel("Clear \(atlas.layer.title)")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 9)
        .glassEffect(.regular, in: Capsule())
    }
}

/// Buttons side by side, or one under the other when the text is too big for that.
struct ButtonRow<C: View>: View {
    @ViewBuilder var buttons: C
    var body: some View { ViewThatFits(in: .horizontal) { HStack { buttons }.lineLimit(1).fixedSize(); VStack(alignment: .leading) { buttons } } }
}

/// Side by side, or one under the other with very large text. What should push the rest to the far side takes `.spread()`, not a spacer.
struct Side<C: View>: View {
    var spacing: CGFloat = 10
    @Environment(\.dynamicTypeSize) private var type
    @ViewBuilder var content: C
    var body: some View { (type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing / 2)) : AnyLayout(HStackLayout(spacing: spacing))) { content } }
}
extension View {
    func spread() -> some View { frame(maxWidth: .infinity, alignment: .leading) }
    /// Buttons that have to share a line stop growing where their words would break up.
    func cardButtons() -> some View { lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
}

/// As high as it needs to be, up to a limit.
struct AtMost: Layout {
    var height: CGFloat
    private func room(_ p: ProposedViewSize) -> ProposedViewSize { ProposedViewSize(width: p.width, height: min(p.height ?? .infinity, height)) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { subviews.first?.sizeThatFits(room(proposal)) ?? .zero }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews.first?.place(at: b.origin, proposal: ProposedViewSize(b.size)) }
}

struct Callout: View {
    @Bindable var atlas: AtlasModel
    let item: MapItem
    var room: CGFloat = .infinity       // the most height there is
    @State private var burst = 0
    @State private var whole = false        // the description, not just its first lines
    @State private var cut = false
    var body: some View {
        AtMost(height: room) { VStack(alignment: .leading, spacing: 0) {
            PictureBand(item: item, size: band * 0.6)
                .frame(height: band)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button { atlas.selected = nil } label: { Image(systemName: "xmark").font(.callout.weight(.bold)).frame(width: 22, height: 22) }
                        .buttonStyle(.glass).buttonBorderShape(.circle).dynamicTypeSize(...DynamicTypeSize.xxxLarge).keyboardShortcut(.cancelAction).accessibilityLabel("Close").padding(8)
                }
            ViewThatFits(in: .vertical) { details; ScrollView { details } }
        } }
        .frame(maxWidth: atlas.phone && !atlas.low ? .infinity : ScreenPlan.card)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        #if os(iOS)
        .sensoryFeedback(.success, trigger: burst)
        #endif
    }
    private var band: CGFloat { Fanart.shared.sticker(item.ref) != nil ? atlas.phone ? atlas.low ? 84 : 116 : atlas.low ? 120 : 164 : atlas.phone ? 56 : atlas.low ? 64 : 96 }

    private var details: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.title3.bold()).accessibilityAddTraits(.isHeader).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text([item.catName, item.whereabouts, item.approximate ? "approximate spot" : "", item.community ? "reported by players" : ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !item.desc.isEmpty {
                    Text(item.desc).font(.callout).lineLimit(whole ? nil : atlas.phone && atlas.low ? 3 : 5).fixedSize(horizontal: false, vertical: true)
                        .background { ViewThatFits(in: .vertical) { Text(item.desc).font(.callout).onAppear { cut = false }; Color.clear.onAppear { cut = true } }.hidden() }
                    if cut, !whole { Button("More") { withAnimation(.snappy) { whole = true } }.font(.callout.weight(.semibold)).buttonStyle(.plain).foregroundStyle(Color.accentColor).finger(.leading).accessibilityHint("Shows the whole description") }
                }
                if !item.real.isEmpty { Text("Based on \(item.real)").font(.callout).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true) }
                FindIt(atlas: atlas, item: item).padding(.vertical, 6)
                ButtonRow {
                    if atlas.data?.canTick(item.cat) == true {
                        let on = atlas.found.contains(item.ref)
                        Button { withAnimation(.snappy) { atlas.setFound(item, !on) }; if !on { burst += 1 } } label: {
                            Label(on ? "Found" : "Mark Found", systemImage: on ? "checkmark.circle.fill" : "circle").contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.borderedProminent).tint(on ? .green : .accentColor).overlay { Burst(trigger: burst) }
                    }
                    if atlas.me != nil { Button { if let t = atlas.drive(to: item) { atlas.go(t) } } label: { Label("Drive", systemImage: "car.fill") }.buttonStyle(.bordered) }
                    // the rules alone would only say again what the card says
                    if atlas.chat.thinks { Button("Ask About This") { atlas.ask("Tell me about \(item.name)" + (item.district.isEmpty ? "" : " in \(item.district)")) }.buttonStyle(.bordered) }
                }
                .buttonBorderShape(.capsule).padding(.top, 4).zIndex(1)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
    }
}
