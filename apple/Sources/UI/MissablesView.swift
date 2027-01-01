import SwiftUI

/// What can be lost for good, by chapter, with the points of no return that lose it.
struct MissablesView: View {
    @Bindable var atlas: AtlasModel
    @AppStorage("missWho") private var who = "All"
    @AppStorage("missChapter") private var chapter = 1        // 0: all of them. The first, so nobody reads about later ones by accident

    var body: some View {
        let m = atlas.missables
        if m.missables.isEmpty {
            ContentUnavailableView("No Missables List", systemImage: "exclamationmark.triangle", description: Text("This build doesn’t include the missables data."))
        } else {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    Picker("Character", selection: $who) { Text("Both").tag("All"); Text("Jason").tag("Jason"); Text("Lucia").tag("Lucia") }
                    Picker("Chapter", selection: $chapter) { Text("All").tag(0).accessibilityLabel("All chapters"); ForEach(m.chapters, id: \.self) { Text("Ch. \($0)").tag($0).accessibilityLabel("Chapter \($0)") } }
                }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.bottom, 8)
                let groups = m.groups(chapter: chapter, who: who), rows = groups.flatMap(\.rows)
                PanelList {
                    Section {
                        let left = rows.filter { !atlas.found.contains($0.tick) }.count
                        ButtonRow {
                            Text("\(left) of \(rows.count) still to do").foregroundStyle(.secondary).monospacedDigit().padding(.trailing, 8)
                            Button("Show on Map") { atlas.showMissables(rows) }.foregroundStyle(Color.accentColor).buttonStyle(.plain).frame(minHeight: 36)
                        }
                        .listRowInsets(.vertical, 4)
                    } footer: { note(chapter == 0 ? "May give away the story." : "Other chapters may give away the story.") }
                    ForEach(groups) { g in
                        Section {
                            ForEach(g.rows) { Row(atlas: atlas, entry: $0) }
                        } header: { Text(g.title).textCase(nil).font(.subheadline.weight(.semibold)) }
                        footer: { if let f = g.footer { note(f) } }
                    }
                    let tips = m.tips(chapter: chapter)
                    if !tips.isEmpty {
                        Section("Good to Know") { ForEach(tips) { t in Label { Text(t.text).font(.callout) } icon: { Image(systemName: "lightbulb").foregroundStyle(.yellow) } } }
                    }
                    if !m.sets.isEmpty {
                        Section("Collections") {
                            ForEach(m.sets) { x in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(x.name + (x.total.map { " · \($0)" } ?? "")).font(.body.weight(.medium))
                                    if let n = x.note { Text(n).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                                    if let r = x.reward { Text("Reward: \(r)").font(.callout).foregroundStyle(.secondary) }
                                }
                                .padding(.vertical, 2).accessibilityElement(children: .combine)
                            }
                        }
                    }
                    if let c = m.credit { Section { Text(c).font(.caption).foregroundStyle(.secondary) } }
                }
                .id("\(chapter) \(who)")        // from the top again
            }
        }
    }

    /// A Mac would set it in bold and cut it off after a line.
    private func note(_ s: String) -> some View {
        Text(s).font(.footnote.weight(.regular)).foregroundStyle(Theme.quiet).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
    }

    private struct Row: View {
        var atlas: AtlasModel
        let entry: Missables.Entry
        @State private var open = false         // where it's from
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
                            Side(spacing: 6) {
                                Text(entry.name).font(.body.weight(.medium)).foregroundStyle(on ? .secondary : .primary).multilineTextAlignment(.leading)
                                badge
                            }
                            if let d = entry.deadline { Label(d, systemImage: "clock").font(.caption.weight(.medium)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true) }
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

        /// Folded away. Outside the row's button, or a tap on one would open the map instead.
        @ViewBuilder private var sources: some View {
            let urls = (entry.sources ?? []).compactMap(URL.init)
            if !urls.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Button { withAnimation(.snappy) { open.toggle() } } label: {
                        HStack(spacing: 4) { Text(urls.count == 1 ? "Source" : "\(urls.count) sources"); Image(systemName: "chevron.right").imageScale(.small).rotationEffect(.degrees(open ? 90 : 0)) }
                            .foregroundStyle(.secondary).padding(.vertical, 6).roomy(9)
                    }
                    .buttonStyle(.plain).accessibilityLabel("\(urls.count == 1 ? "Source" : "\(urls.count) sources"): \(entry.name)").accessibilityValue(open ? "Shown" : "Hidden")
                    if open { ForEach(urls, id: \.self) { u in Link(u.host()?.replacingOccurrences(of: "www.", with: "") ?? "Source", destination: u).lineLimit(1).padding(.vertical, 6).contentShape(Rectangle()) } }
                }
                .font(.caption).buttonStyle(.borderless)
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
