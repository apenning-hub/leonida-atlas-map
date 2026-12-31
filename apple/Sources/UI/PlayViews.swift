import SwiftUI
#if os(macOS)
import AppKit
#endif

enum Haptic {
    @MainActor static func tap() {
        #if os(macOS)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        #else
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
}

// MARK: Find it

/// Where it is: a little island with a dot, and directions from things you'll recognise.
struct FindIt: View {
    var atlas: AtlasModel
    let item: MapItem
    var body: some View {
        let near = atlas.finder?.near(item)
        HStack(alignment: .top, spacing: 12) {
            IslandDot(x: item.x, y: item.y)
            VStack(alignment: .leading, spacing: 8) {
                if !item.district.isEmpty { Label(item.district, systemImage: "mappin.and.ellipse").fontWeight(.semibold) }
                if let b = near?.icon { line(b) }
                if let b = near?.landmark { line(b) }
            }
            .font(.callout)
        }
        .accessibilityElement(children: .combine)
    }
    private func line(_ b: Bearing) -> some View {
        Button { atlas.showLandmark(b) } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: b.metres < 25 ? "smallcircle.filled.circle" : "arrow.up").fontWeight(.heavy).rotationEffect(.degrees(b.metres < 25 ? 0 : b.degrees)).foregroundStyle(Tone.pink).frame(width: 16)
                VStack(alignment: .leading, spacing: 0) {
                    Text(b.text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if b.from.kind == .location { Text(b.from.catName).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).tip("Show both on the map")
    }
}

/// The whole island, drawn from the same data as the map, with a beating dot.
struct IslandDot: View {
    let x: Double, y: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var beat = false
    @Environment(\.colorScheme) private var scheme
    @State private var picture: CGImage?
    @AppStorage(MapStyle.key) private var mapStyle = MapStyle.game.rawValue
    nonisolated(unsafe) private static var cache: [String: CGImage] = [:]
    var body: some View {
        let p = GameWorld.point(x: x, y: y), r = GameWorld.island, w = 78.0, h = w * r.height / r.width
        let at = CGPoint(x: (p.x - r.minX) / r.width * w, y: (p.y - r.minY) / r.height * h)
        ZStack(alignment: .topLeading) {
            if let i = picture { Image(decorative: i, scale: 1).resizable() } else { Color.clear }
            ZStack {
                Circle().fill(Tone.pink).frame(width: 9, height: 9)
                Circle().stroke(Tone.pink, lineWidth: 2).frame(width: 9, height: 9).scaleEffect(beat ? 3.2 : 1).opacity(beat ? 0 : 1)
            }
            .overlay { Circle().stroke(.white, lineWidth: 1.5).frame(width: 10, height: 10) }
            .position(at)
        }
        .frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: "\(mapStyle)-\(scheme)") {
            let t: MapTheme = scheme == .dark ? .dark : .light, key = "\(mapStyle)-\(t.rawValue)"
            if let c = Self.cache[key] { picture = c; return }
            let i = await Task.detached(priority: .userInitiated) { TileImagery.bundled.overview(of: GameWorld.island, width: 320, theme: t) }.value
            if let i { Self.cache[key] = i; picture = i }
        }
        .onAppear { if !still { withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { beat = true } } }
        .accessibilityHidden(true)
    }
}

// MARK: Run

/// The card that takes you round a run, one stop at a time.
struct RunCard: View {
    @Bindable var atlas: AtlasModel
    let run: Run
    @State private var burst = 0
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(run.tour != nil && run.started == nil ? run.tour!.name : run.done ? "Run finished" : "Stop \(run.at + 1) of \(run.stops.count)").font(.callout.weight(.semibold)).monospacedDigit().contentTransition(.numericText(value: Double(run.at))).lineLimit(2)
                Spacer()
                if let s = run.started, let t = run.tour {
                    TimelineView(.periodic(from: s, by: 1)) { c in
                        Text("\(Text(Run.clock(run.took ?? c.date.timeIntervalSince(s))).fontWeight(.bold))  \(Text("of \(Trip.clock(t.seconds))").foregroundStyle(.secondary))").font(.callout).monospacedDigit()
                    }
                }
                Button { withAnimation(.snappy) { atlas.endRun() } } label: { Image(systemName: "xmark").fontWeight(.bold).finger() }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("End run")
            }
            if let t = run.tour, run.started == nil { TourStart(atlas: atlas, tour: t) } else {
            if run.stops.count > 40 { ProgressView(value: Double(run.at), total: Double(run.stops.count)).tint(Tone.pink) } else { HStack(spacing: 3) {
                ForEach(run.stops.indices, id: \.self) { i in
                    Capsule().fill(atlas.found.contains(run.stops[i].ref) ? AnyShapeStyle(Color.green) : i == run.at ? AnyShapeStyle(Tone.pink) : AnyShapeStyle(.quaternary)).frame(height: 5)
                }
            } }
            if let s = run.stop {
                let big = type.isAccessibilitySize, side = atlas.low && !atlas.phone && !big ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 10))
                side {
                HStack(spacing: 12) {
                    if !big { ZStack { Tone.item(s); BlipView(style: Blip.style(for: s.cat), size: 34) }
                    .frame(width: 92, height: 62).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.headline).lineLimit(big ? 2 : 1)
                        if let t = atlas.trip { Text(t.short).font(.callout.weight(.semibold)).foregroundStyle(Tone.pink) }
                        Text(atlas.finder?.near(s).icon?.text ?? s.district).font(.callout).lineLimit(big && atlas.low ? 1 : 2).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .id(s.ref).transition(.push(from: .trailing))
                HStack(spacing: 8) {
                    Button { withAnimation(.snappy) { atlas.runStep(-1) } } label: { Image(systemName: "chevron.left") }.disabled(run.at == 0).accessibilityLabel("Previous stop").keyboardShortcut("[", modifiers: .command)
                    Button { burst += 1; Haptic.tap(); withAnimation(.snappy) { atlas.setFound(s, true); atlas.runStep(1) } } label: { Label("Got It", systemImage: "checkmark").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command).overlay { Burst(trigger: burst) }
                    Button("Skip") { withAnimation(.snappy) { atlas.runStep(1) } }.keyboardShortcut("]", modifiers: .command)
                }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).cardButtons().frame(maxWidth: atlas.low && !atlas.phone && !big ? 300 : nil)
                }
            } else {
                let got = run.stops.filter { atlas.found.contains($0.ref) }.count
                Text("You got \(got) of \(run.stops.count).").font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)
                if let t = run.took { Text(Run.clock(t)).font(.system(size: 34, weight: .heavy)).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading) }
                Button(run.tour == nil ? "Next Run" : "Done") { withAnimation(.snappy) { if run.tour == nil { atlas.startRun(atlas.shown) } else { atlas.endRun() } } }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).frame(maxWidth: .infinity, alignment: .leading)
            }
            }
        }
        .padding(atlas.low ? 12 : 14).frame(maxWidth: atlas.low ? 660 : 380).clipped()
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Before the clock starts: how far, how long, and what to go in.
struct TourStart: View {
    var atlas: AtlasModel
    let tour: Tour
    var body: some View {
        let side = atlas.low && !atlas.phone ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        side {
            VStack(alignment: .leading, spacing: atlas.low ? 6 : 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Trip.clock(tour.seconds)).font(.system(size: 32, weight: .heavy)).tracking(-1)
                Text("\(tour.stops.count) stops, \(Bearing.format(tour.metres))").foregroundStyle(.secondary)
            }
            if let f = tour.stops.first { Text("Starts at \(f.district.isEmpty ? f.name : f.name + ", " + f.district)" + (atlas.me == nil ? ". Put yourself on the map to start from there." : ".")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if tour.gaps > 0 { Text(tour.gaps == 1 ? "One stretch goes straight across, with no \(tour.by == .car ? "road" : "clear water") there." : "\(tour.gaps) stretches go straight across, with no \(tour.by == .car ? "road" : "clear water") there.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if let b = atlas.best(tour) { Label("Your best: \(Run.clock(b))", systemImage: "trophy.fill").font(.callout.weight(.semibold)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
            Picker("Going By", selection: Binding(get: { tour.by }, set: { b in atlas.speedrun(tour.name, tour.pool, by: b, keep: tour.keep) })) {
                ForEach(Travel.allCases) { Label($0.name, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            let has = atlas.chainable.map(\.slug).filter(Set(tour.pool.map(\.cat)).contains)
            if !has.isEmpty {
                Menu {
                    ForEach(atlas.chainable) { c in
                        Toggle("\(c.name) (\(atlas.left([c.slug])))", isOn: Binding(get: { has.contains(c.slug) }, set: { on in
                            let now = on ? has + [c.slug] : has.filter { $0 != c.slug }
                            if !now.isEmpty { atlas.speedrun(kinds: now, by: tour.by) }
                        }))
                    }
                } label: { Label("Add to This Route", systemImage: "plus") }
                .menuStyle(.button).buttonStyle(.bordered).buttonBorderShape(.capsule).fixedSize()
            }
            Button { atlas.startClock() } label: { Label("Start the Clock", systemImage: "stopwatch").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
            }
            .frame(width: atlas.low ? 270 : nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The closest things to the "you" pin.
struct NearYou: View {
    @Bindable var atlas: AtlasModel
    let me: CGPoint
    var room: CGFloat = .infinity
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("nearFolded") private var folded = false       // on a phone: just the title, with the map to look at
    var body: some View {
        let near = atlas.nearest(to: me, atlas.phone ? 3 : 4), short = folded && atlas.phone
        AtMost(height: room) { VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(short ? near.first.map { "Closest: \($0.name)" } ?? "Closest to You" : "Closest to You").font(.headline).lineLimit(1).minimumScaleFactor(short ? 1 : 0.6)
                Spacer()
                if atlas.phone { Button { withAnimation(.snappy) { folded.toggle() } } label: { Image(systemName: folded ? "chevron.up" : "chevron.down").fontWeight(.bold).finger() }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(folded ? "Show the list" : "Hide the list") }
                Button { withAnimation(.snappy) { atlas.me = nil } } label: { Image(systemName: "xmark").fontWeight(.bold).finger() }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove your pin")
            }
            if !short { ViewThatFits(in: .vertical) { list(near); ScrollView { list(near) } } }
        }
        .padding(.horizontal, 14).padding(.vertical, atlas.phone ? short ? 2 : 6 : 14).padding(.bottom, atlas.phone && !short ? 8 : 0).frame(maxWidth: atlas.phone && !atlas.low ? .infinity : ScreenPlan.card)
        }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func list(_ near: [MapItem]) -> some View {
        let big = type.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 10) {
                if near.isEmpty { Text("Nothing left to find. Drag your pin, or turn on a filter.").font(.callout).foregroundStyle(.secondary) }
                VStack(spacing: 0) { ForEach(near) { i in
                    let b = Bearing(from: i, x: me.x, y: me.y)      // from it to you, so turn it round
                    Button { atlas.select(i) } label: {
                        HStack(spacing: 10) {
                            if !big { BlipView(style: Blip.style(for: i.cat), size: 26).frame(width: 36) }
                            VStack(alignment: .leading, spacing: 0) { Text(i.name).lineLimit(big ? 3 : atlas.phone ? 1 : 2); Text(big ? b.distance : i.catName).font(.caption).foregroundStyle(.secondary) }
                            Spacer(minLength: 4)
                            if !big { Text(b.distance).monospacedDigit().foregroundStyle(.secondary) }
                            Image(systemName: "arrow.up").fontWeight(.heavy).rotationEffect(.degrees(b.degrees + 180)).foregroundStyle(Tone.pink)
                        }
                        .font(.callout).padding(.vertical, 5).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                } }.padding(.vertical, -5)
                if near.count > 1 { Button { withAnimation(.snappy) { atlas.startRun(atlas.shown) } } label: { Label("Start a Run from Here", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large) }
                Text("Drag your pin to where you are in the game.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
