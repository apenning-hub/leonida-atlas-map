import SwiftUI

struct MapArea: View {
    @Bindable var atlas: AtlasModel
    var insets: EdgeInsets
    var wide: Bool
    var panelWidth: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    static let credit = "Places: Open GTA 6 Map · Map tiles, districts: gtadb.org · CC BY 4.0"

    var body: some View {
        ZStack {
            AtlasMapView(layer: atlas.layer, shown: atlas.shown, shownID: atlas.shownID, faded: atlas.found, selected: atlas.selected?.ref, insets: insets, command: atlas.mapCommand,
                         sections: atlas.data?.sections ?? [],
                         me: atlas.me, route: atlas.run?.tour != nil ? [] : atlas.run.map { Array($0.stops[min($0.at, $0.stops.count)...]) } ?? [], guide: guide, tour: atlas.run.flatMap { r in r.tour.map { t in (t.id.uuidString + "\(r.at)", { t.path(from: r.at) }) } } ?? ("", { [] }), trip: atlas.trip, circling: atlas.circling,
                         onSelect: { item in DispatchQueue.main.async { atlas.selected = item } },
                         onMe: { p in DispatchQueue.main.async { withAnimation(.snappy) { atlas.me = p; atlas.selected = nil } } },
                         onCircle: { r in DispatchQueue.main.async { withAnimation(.snappy) { atlas.circled(r) } } },
                         onReady: { atlas.mapView = $0 })
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    if !atlas.layer.title.isEmpty { pill }
                    Spacer(minLength: 50)
                }
                .frame(minHeight: 40, alignment: .top)
                if atlas.circling { Text("Draw around an area to grab everything in it").font(.callout.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9).glassEffect(.regular, in: Capsule()).transition(.scale.combined(with: .opacity)) }
                if let s = atlas.selected {
                    Callout(atlas: atlas, item: s).id(s.ref)
                        .transition(.asymmetric(insertion: .scale(scale: 0.8, anchor: .topLeading).combined(with: .opacity), removal: .scale(scale: 0.92, anchor: .topLeading).combined(with: .opacity)))
                }
                if atlas.selected == nil, atlas.run == nil, atlas.trip == nil, let me = atlas.me { NearYou(atlas: atlas, me: me).transition(.scale(scale: 0.8, anchor: .topLeading).combined(with: .opacity)) }
                Spacer()
                #if os(macOS)
                VStack(spacing: 0) {
                    Button { atlas.mapCommand = MapCommand(kind: .zoomIn) } label: { Image(systemName: "plus").frame(width: 36, height: 36).contentShape(Rectangle()) }.accessibilityLabel("Zoom in")
                    Button { atlas.mapCommand = MapCommand(kind: .zoomOut) } label: { Image(systemName: "minus").frame(width: 36, height: 36).contentShape(Rectangle()) }.accessibilityLabel("Zoom out")
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule())
                .frame(maxWidth: .infinity, alignment: .trailing)
                #endif
                if wide, !(atlas.low && atlas.run != nil) {
                    Text(Self.credit).font(.system(size: 10)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 3).background(.regularMaterial, in: Capsule())
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.bottom, atlas.low ? 58 : 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, panelWidth).padding(12)
            .animation(.spring(duration: 0.4, bounce: 0.28), value: atlas.selected?.ref)
            .animation(.snappy, value: atlas.layer.title)
            .animation(.snappy, value: atlas.circling)
            tools.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(12)
            if let r = atlas.race {
                RaceCard(atlas: atlas, race: r).id(r.id).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.leading, panelWidth).padding(.bottom, insets.bottom + 4).transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let t = atlas.trip, atlas.run == nil, atlas.selected == nil, !(atlas.panelOpen && atlas.mode == .ask) {
                TripCard(atlas: atlas, trip: t, live: true).id(t.id).frame(width: 340).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.leading, panelWidth).padding(.bottom, insets.bottom + 4).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let n = atlas.planning {
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Working out the quickest way round \(n)") }.font(.callout.weight(.semibold)).padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.leading, panelWidth).padding(.bottom, atlas.low ? 84 : insets.bottom + 4).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let r = atlas.run, atlas.race == nil, atlas.selected == nil, wide || !atlas.panelOpen {
                RunCard(atlas: atlas, run: r).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.leading, panelWidth).padding(.bottom, (atlas.low ? wide ? 74 : atlas.panelOpen ? insets.bottom + 4 : 84 : insets.bottom + 4)).padding(.horizontal, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if wide, !(atlas.low && atlas.run != nil) { AreaName(atlas: atlas).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.trailing, 60).padding(.bottom, 92) }
            if let a = atlas.chat.caption, atlas.run == nil, atlas.race == nil { Caption(text: a) { atlas.chat.caption = nil }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.leading, panelWidth).padding(.top, 14).transition(.move(edge: .top).combined(with: .opacity)) }
            if let p = atlas.passed { PassedBanner(passed: p).id(p.id).padding(.leading, panelWidth).transition(.opacity) }
        }
        .animation(.snappy, value: atlas.chat.caption)
    }

    /// The dotted line from what's chosen to its nearest landmark.
    private var guide: [MapItem] {
        if let r = atlas.run, r.tour != nil, r.started == nil { return [] }       // looking at the whole route
        guard let s = atlas.selected ?? atlas.run?.stop, let n = atlas.finder?.near(s) else { return [] }
        let close = [n.icon, n.landmark].compactMap { $0 }.filter { $0.metres > 25 && $0.metres < 1500 }
        return [s] + close.map(\.from)
    }

    private var tools: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 8) {
                tool("arrow.up.left.and.arrow.down.right", "Show All of Leonida") { atlas.mapCommand = MapCommand(kind: .home) }
                tool(atlas.me == nil ? "figure.stand" : "figure.wave", atlas.me == nil ? "Put Me on the Map" : "Go to Me") {
                    if let m = atlas.me { atlas.selected = nil; atlas.mapCommand = MapCommand(kind: .point(m)) } else { atlas.selected = nil; withAnimation(.snappy) { atlas.me = atlas.mapCentre() } }
                }
                tool("lasso", "Circle an Area", on: atlas.circling) { atlas.circling.toggle() }
            }
        }
    }
    private func tool(_ symbol: String, _ name: String, on: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: symbol).contentTransition(.symbolEffect(.replace)).foregroundStyle(on ? Tone.pink : .primary).frame(width: 32, height: 32) }
            .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(name).help(name)
    }

    private var pill: some View {
        HStack(spacing: 8) {
            Text(atlas.layer.title).fontWeight(.semibold).lineLimit(1)
            if atlas.run == nil, atlas.layer.items.count > 1 { Button { withAnimation(.snappy) { atlas.startRun(atlas.layer.items) } } label: { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill") }.buttonStyle(.plain).accessibilityLabel("Start a run").help("Start a run through these") }
            if !atlas.layer.items.isEmpty { Text(atlas.layer.items.count.formatted()).foregroundStyle(.secondary) }
            Button { atlas.clear() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Clear")
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 9)
        .glassEffect(.regular, in: Capsule())
    }
}

struct Callout: View {
    @Bindable var atlas: AtlasModel
    let item: MapItem
    @State private var burst = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GlyphBand(tone: Tone.item(item), slug: item.cat)
                .frame(height: atlas.low ? 64 : 96)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button { atlas.selected = nil } label: { Image(systemName: "xmark").font(.callout.weight(.bold)).frame(width: 22, height: 22) }
                        .buttonStyle(.glass).buttonBorderShape(.circle).keyboardShortcut(.cancelAction).accessibilityLabel("Close").padding(8)
                }
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.title3.bold()).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(item.catName + (item.district.isEmpty ? "" : " · " + item.district) + (item.community ? " · community-reported" : "")).font(.callout).foregroundStyle(.secondary)
                if !item.desc.isEmpty { Text(item.desc).font(.callout).lineLimit(5).fixedSize(horizontal: false, vertical: true) }
                if item.approximate { Text("Approximate location").font(.caption).foregroundStyle(.secondary) }
                FindIt(atlas: atlas, item: item).padding(.vertical, 6)
                HStack {
                    if Checklist.counts(item.cat) {
                        let on = atlas.found.contains(item.ref)
                        Button { withAnimation(.snappy) { atlas.setFound(item, !on) }; if !on { burst += 1 } } label: {
                            Label(on ? "Found" : "Mark Found", systemImage: on ? "checkmark.circle.fill" : "circle").contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.borderedProminent).tint(on ? .green : .accentColor).overlay { Burst(trigger: burst) }
                    }
                    if atlas.me != nil { Button { if let t = atlas.drive(to: item) { atlas.go(t) } } label: { Label("Drive", systemImage: "car.fill") }.buttonStyle(.bordered) }
                    Button("Ask") { atlas.mode = .ask; atlas.panelOpen = true; atlas.chat.send("Tell me about \(item.name)" + (item.district.isEmpty ? "" : " in \(item.district)")) }.buttonStyle(.bordered)
                }
                .buttonBorderShape(.capsule).padding(.top, 4).zIndex(1)
            }
            .padding(14)
        }
        .frame(width: 320)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        #if os(iOS)
        .sensoryFeedback(.success, trigger: burst)
        #endif
    }
}
