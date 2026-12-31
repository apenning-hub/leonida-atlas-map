import SwiftUI

/// What can be lost for good, by chapter, with the points of no return that lose it.
struct MissablesView: View {
    @Bindable var atlas: AtlasModel
    @State private var who = "All"

    private struct Group: Identifiable { let id: String; let title: String; let footer: String?; let rows: [Missables.Entry] }

    private var groups: [Group] {
        let m = atlas.missables
        func keep(_ e: Missables.Entry) -> Bool { who == "All" || (e.character ?? "either").lowercased() == who.lowercased() || (e.character ?? "either").lowercased() == "either" }
        var used = Swift.Set<String>(), out: [Group] = []
        let chapters = Swift.Set(m.chapters + m.noReturn.compactMap(\.chapter)).sorted()
        for c in chapters {
            for n in m.noReturn where n.chapter == c {
                let rows = m.locked(by: n).filter { keep($0) && !used.contains($0.id) }
                used.formUnion(rows.map(\.id))
                if !rows.isEmpty { out.append(Group(id: "n-" + n.mission, title: "Chapter \(c) · Before you start \(n.mission)", footer: n.note, rows: rows)) }
            }
            let rest = m.missables.filter { $0.chapter == c && keep($0) && !used.contains($0.id) }
            used.formUnion(rest.map(\.id))
            if !rest.isEmpty { out.append(Group(id: "c-\(c)", title: "Chapter \(c) · Anytime in the chapter", footer: nil, rows: rest)) }
        }
        let loose = m.missables.filter { keep($0) && !used.contains($0.id) }
        if !loose.isEmpty { out.append(Group(id: "any", title: "Any time", footer: nil, rows: loose)) }
        return out
    }

    var body: some View {
        let m = atlas.missables
        if m.missables.isEmpty {
            ContentUnavailableView("No Missables List", systemImage: "exclamationmark.triangle", description: Text("This build doesn’t include the missables data."))
        } else {
            VStack(spacing: 0) {
                Picker("Character", selection: $who) { Text("Both").tag("All"); Text("Jason").tag("Jason"); Text("Lucia").tag("Lucia") }
                    .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.bottom, 8)
                List {
                    Section {
                        let left = m.missables.filter { !atlas.found.contains($0.tick) }.count
                        Text("\(left) of \(m.missables.count) still to do. Tick each one when you’ve done it, or knowingly let it go. Save manually before every point of no return: there’s no mission replay.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button("Show All on Map") { atlas.showMissables(m.missables) }.foregroundStyle(Color.accentColor).buttonStyle(.plain).frame(minHeight: 36)
                    }
                    ForEach(groups) { g in
                        Section {
                            ForEach(g.rows) { Row(atlas: atlas, entry: $0) }
                        } header: { Text(g.title).textCase(nil).font(.subheadline.weight(.semibold)) }
                        footer: { if let f = g.footer { Text(f) } }
                    }
                    if !m.tips.isEmpty {
                        Section("Good to Know") { ForEach(m.tips) { t in Label { Text(t.text).font(.callout) } icon: { Image(systemName: "lightbulb").foregroundStyle(.yellow) } } }
                    }
                    if let c = m.credit { Section { Text(c).font(.caption).foregroundStyle(.secondary) } }
                }
                .panelList()
            }
        }
    }

    private struct Row: View {
        var atlas: AtlasModel
        let entry: Missables.Entry
        var body: some View {
            let on = atlas.found.contains(entry.tick)
            HStack(alignment: .top, spacing: 10) {
                Button { withAnimation(.snappy) { atlas.tick(entry) } } label: {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.accentColor : .secondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(entry.name).accessibilityValue(on ? "Done" : "Not done").accessibilityAddTraits(on ? .isSelected : [])
                VStack(alignment: .leading, spacing: 4) {
                    Button { atlas.showMissable(entry) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(entry.name).font(.body.weight(.medium)).foregroundStyle(on ? .secondary : .primary).multilineTextAlignment(.leading)
                                badge
                            }
                            if let d = entry.deadline { Label(d, systemImage: "clock").font(.caption.weight(.medium)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                            if let n = entry.note { Text(n).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                            if let a = entry.available { Text(a).font(.caption).foregroundStyle(.secondary) }
                            if entry.confidence == "low" || entry.confidence == "medium" { Text("Reports differ on this one.").font(.caption).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Shows it on the map")
                    sources
                }
            }
            .padding(.vertical, 2)
        }

        /// Outside the row's button, or a tap on one would open the map instead.
        @ViewBuilder private var sources: some View {
            let urls = (entry.sources ?? []).prefix(3).compactMap(URL.init)
            if !urls.isEmpty {
                HStack(spacing: 14) { ForEach(urls, id: \.self) { u in
                    Link(u.host()?.replacingOccurrences(of: "www.", with: "") ?? "Source", destination: u).font(.caption).lineLimit(1).padding(.vertical, 6).contentShape(Rectangle())
                } }
                .buttonStyle(.borderless)
            }
        }

        @ViewBuilder private var badge: some View {
            let c = (entry.character ?? "either").lowercased()
            if c != "either" {
                Text(c == "lucia" ? "Lucia" : "Jason").font(.caption2.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(c == "lucia" ? Tone.pink : Tone.blue, in: Capsule())
            }
        }
    }
}
