import SwiftUI

/// Everything there is to collect, a tile for each kind.
struct CollectView: View {
    @Bindable var atlas: AtlasModel
    @Environment(\.dynamicTypeSize) private var type
    @State private var picked: [String]?          // kinds being put into one route
    var body: some View {
        let cats = atlas.chainable
        ScrollView {
            HStack {
                if let p = picked {
                    Text(p.isEmpty ? "Pick what to collect." : "\(atlas.left(p)) stops").font(.callout.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
                    Spacer()
                    Button("Cancel") { withAnimation(.snappy) { picked = nil } }.buttonStyle(.bordered)
                    Button("Plan Route") { atlas.speedrun(kinds: p); withAnimation(.snappy) { picked = nil } }.buttonStyle(.borderedProminent).disabled(atlas.left(p) < 2)
                } else {
                    Button { withAnimation(.snappy) { picked = [] } } label: { Label("Plan a Route", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }.buttonStyle(.bordered)
                    Spacer()
                }
            }
            .buttonBorderShape(.capsule).padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 10)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 280 : atlas.low || atlas.phone ? 140 : 180), spacing: 14, alignment: .top)], spacing: 18) {
                ForEach(cats) { c in
                    Button { withAnimation(.snappy) { if picked != nil { pick(c.slug) } else { atlas.openCategory = c } } } label: {
                        let n = atlas.counts[c.slug] ?? (0, atlas.data?.itemsByCat[c.slug]?.count ?? 0)
                        tile(c.name, n.found, n.total, c.slug) { art(c) }
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu {
                        Button("Speedrun", systemImage: "stopwatch") { atlas.speedrun(c.name, atlas.items(in: c.slug)) }
                        Button("Show on Map", systemImage: "map") { atlas.showOnMap(c.slug) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 20)
        }
        .scrollIndicators(.never)
    }

    private func art(_ c: Category) -> some View {
        GlyphBand(tone: atlas.data?.itemsByCat[c.slug]?.first.map(Tone.item) ?? Tone.grey, slug: c.slug, size: atlas.low || atlas.phone ? 44 : 58)
    }
    private func pick(_ s: String) {
        Haptic.tap()
        if let i = picked?.firstIndex(of: s) { picked?.remove(at: i) } else { picked?.append(s) }
    }
    private func tile<A: View>(_ name: String, _ got: Int, _ all: Int, _ slug: String, @ViewBuilder art: () -> A) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack { art() }.frame(maxWidth: .infinity).frame(height: atlas.low || atlas.phone ? 88 : 112).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if let picked {
                        let on = picked.contains(slug)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(.white, on ? Color.accentColor : .clear).background(Circle().fill(.black.opacity(on ? 0 : 0.25))).padding(10)
                    }
                }
            Text(name).font(.callout.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            ProgressView(value: Double(got), total: Double(max(all, 1))).controlSize(.mini).tint(got == all ? .green : .accentColor)
            Text("\(got) of \(all)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue("\(got) of \(all)").accessibilityAddTraits(picked?.contains(slug) == true ? .isSelected : [])
    }
}

/// Ways round a set of things.
struct RouteMenu: View {
    var atlas: AtlasModel
    let category: Category
    var body: some View {
        let items = atlas.items(in: category.slug), left = items.filter { !atlas.found.contains($0.ref) }
        Menu("Route") {
            Button("Speedrun All \(left.count)", systemImage: "stopwatch") { atlas.speedrun(category.name, left) }
            if atlas.area.isEmpty, let n = atlas.enough(category.slug), n > 1 { Button("Just Enough for 100% (\(n))", systemImage: "checkmark.circle") { atlas.speedrun(category.name, left, keep: n) } }
            if left.count > 25 { Button("Nearest 25", systemImage: "location") { withAnimation(.snappy) { atlas.startRun(items) } } }
        }
        .menuStyle(.button).buttonStyle(.bordered).buttonBorderShape(.capsule).fixedSize().disabled(left.count < 2)
    }
}
