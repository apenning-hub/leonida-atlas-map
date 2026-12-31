import SwiftUI

struct PanelView: View {
    @Bindable var atlas: AtlasModel
    var bare = false            // no title: typing on a phone, where every line counts
    var body: some View {
        VStack(spacing: 0) {
            if bare { Color.clear.frame(height: atlas.low ? 10 : 2) } else { HStack {
                if let c = atlas.openCategory, atlas.mode != .ask, atlas.mode != .search, atlas.mode != .missables {
                    Button { atlas.openCategory = nil } label: { Label(atlas.mode.title, systemImage: "chevron.left") }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    Spacer()
                    RouteMenu(atlas: atlas, category: c)
                    Button("Show on Map") { atlas.showOnMap(c.slug) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                } else if atlas.openList != nil, atlas.mode == .checklist {
                    Button { atlas.openList = nil } label: { Label("100%", systemImage: "chevron.left") }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    Spacer()
                } else {
                    Text(atlas.mode == .ask ? "Leonida Atlas" : atlas.mode == .checklist ? "100% Checklist" : atlas.mode == .missables ? "Missables" : atlas.mode.title).titleStyle(small: atlas.low).contentTransition(.numericText())
                    Spacer()
                    if atlas.mode == .ask {
                        Button { atlas.chat.messages = []; atlas.chat.resetEngines() } label: { Image(systemName: "square.and.pencil").buttonSymbol() }
                            .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("New chat").tip("New chat").disabled(atlas.chat.messages.isEmpty)
                    }
                    Button { atlas.showSettings = true } label: { Image(systemName: "gearshape").buttonSymbol() }
                        .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Settings").tip("Settings")
                }
            }
            .frame(minHeight: 34)
            .padding(.horizontal, atlas.low ? 16 : 20).padding(.top, atlas.low ? 8 : atlas.phone ? 0 : 16).padding(.bottom, atlas.low ? 4 : 8)
            .transition(.identity) }        // a fade would leave it behind the field for as long as the keyboard is up
            if let e = atlas.loadError {
                ContentUnavailableView("Couldn’t Load the Map", systemImage: "exclamationmark.triangle", description: Text(e))
            } else {
                Group { switch atlas.mode {
                case .ask: ChatView(chat: atlas.chat, atlas: atlas)
                case .filters: if let c = atlas.openCategory { CategoryList(atlas: atlas, category: c) } else { FiltersView(atlas: atlas) }
                case .checklist: if let c = atlas.openCategory { CategoryList(atlas: atlas, category: c) } else if let l = atlas.openList { TickList(atlas: atlas, list: l) } else { ChecklistView(atlas: atlas) }
                case .collect: if let c = atlas.openCategory { CategoryList(atlas: atlas, category: c) } else { CollectView(atlas: atlas) }
                case .missables: MissablesView(atlas: atlas)
                case .search: SearchView(atlas: atlas)
                } }
                .id(atlas.mode).transition(.blurReplace)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct SearchField: View {
    var prompt: String
    @Binding var text: String
    var autofocus = false
    var cancel: (() -> Void)?
    var submit: () -> Void = {}
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 12) {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($focused).autocorrectionDisabled().submitLabel(.search).onSubmit(submit).accessibilityLabel(prompt)
                #if os(iOS)
                .keyboardType(.asciiCapable)        // without the bar of suggestions, which knows none of these names and takes a line of results
                #endif
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).roomy(14) }.buttonStyle(.plain).accessibilityLabel("Clear") }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            if let cancel { Button("Cancel", action: cancel).buttonStyle(.plain).foregroundStyle(Color.accentColor).lineLimit(1).fixedSize() }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)       // bigger still and there'd be no room for what's found
        .padding(.horizontal, 20).padding(.bottom, 8)
        .onAppear { if autofocus { focused = true } }
    }
}

extension View {
    /// Grouped list that lets the glass panel show through.
    func panelList() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped).scrollContentBackground(.hidden).contentMargins(.top, 6, for: .scrollContent).listSectionSpacing(.compact).scrollDismissesKeyboard(.immediately)
        #else
        listStyle(.inset).alternatingRowBackgrounds(.disabled).scrollContentBackground(.hidden)
        #endif
    }
}

struct AreaPicker: View {
    @Bindable var atlas: AtlasModel
    var body: some View {
        Picker("Area", selection: $atlas.area) {
            Text("Everywhere").tag("")
            Divider()
            ForEach(atlas.data?.districtNames ?? [], id: \.self) { Text($0).tag($0) }
        }
    }
}

// MARK: Filters

struct FiltersView: View {
    @Bindable var atlas: AtlasModel
    @State private var find = ""

    private func cats(_ g: String) -> [Category] {
        (atlas.data?.categories ?? []).filter { atlas.data?.itemsByCat[$0.slug] != nil && atlas.data?.group($0.slug) == g && (find.isEmpty || $0.name.localizedCaseInsensitiveContains(find)) && atlas.listed($0.slug, finding: !find.isEmpty) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !atlas.phone { SearchField(prompt: "Find a Category", text: $find) }        // a phone has little room, and Search finds kinds of place too
            List {
                Section {
                    let area = AreaPicker(atlas: atlas).labelsHidden().fixedSize()
                        #if os(iOS)
                        .padding(.horizontal, -10)        // the menu brings its own margin
                        #endif
                    let hide = HStack { Text("Hide Found").lineLimit(1).fixedSize(); Toggle("Hide Found", isOn: $atlas.hideFound).toggleStyle(.switch).labelsHidden().fixedSize() }
                    ViewThatFits(in: .horizontal) {        // one under the other where the area's name is too long for the line
                        HStack(spacing: 0) { area; Spacer(minLength: 6); hide }
                        VStack(alignment: .leading, spacing: 4) { area; hide }.spread()
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    if atlas.filtering {
                        ButtonRow {
                            if atlas.shown.count > 1 { Button { withAnimation(.snappy) { atlas.startRun(atlas.shown) } } label: { HStack(spacing: 8) { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill"); Text("Start a Run") }.contentShape(Rectangle()) }.padding(.trailing, 20) }
                            Button("Clear the Map") { atlas.cats = []; atlas.area = ""; atlas.clear() }
                        }
                        .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    }
                }
                ForEach(Checklist.groups, id: \.self) { g in
                    let cs = cats(g)
                    if !cs.isEmpty {
                        Section {
                            ForEach(cs) { row($0) }
                        } header: {
                            let all = cs.allSatisfy { atlas.cats.contains($0.slug) }
                            Side {
                                Text(Checklist.title(g)).spread()
                                Button { if all { atlas.cats.subtract(cs.map(\.slug)) } else { atlas.cats.formUnion(cs.map(\.slug)) } } label: { Text(all ? "Hide All" : "Show All").roomy() }
                                    .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
            .panelList()
        }
    }

    private func row(_ c: Category) -> some View {
        let on = atlas.cats.contains(c.slug)
        return HStack(spacing: 10) {
            Button { atlas.toggle(c.slug) } label: {
                HStack(spacing: 10) {
                    Image(systemName: on ? "eye.fill" : "eye.slash").contentTransition(.symbolEffect(.replace)).frame(minWidth: 24).foregroundStyle(on ? Color.accentColor : .secondary)
                    BlipView(style: Blip.style(for: c.slug), size: 24).scaleEffect(on ? 1.18 : 1).animation(.spring(duration: 0.35, bounce: 0.6), value: on)
                    Side {
                        Text(c.name).fontWeight(on ? .semibold : .regular).spread()
                        Text("\(atlas.counts[c.slug]?.total ?? 0)").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            Button { atlas.openCategory = c } label: { Image(systemName: "chevron.right").foregroundStyle(.tertiary).frame(width: 24, height: 24).finger() }
                .buttonStyle(.plain).accessibilityLabel("List \(c.name)")
        }
        #if os(iOS)
        .listRowInsets(.vertical, 4)        // a finger's height, and no more: on a phone that's twice as many kinds in view
        #else
        .padding(.vertical, 3)
        #endif
    }
}

// MARK: 100%

struct ChecklistView: View {
    @Bindable var atlas: AtlasModel
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(spacing: 0) {
            Picker("Which 100%", selection: $atlas.hard) { Text("Official 100%").tag(false); Text("Hard 100%").tag(true) }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.bottom, 8)
            List {
                Section {
                    summary
                    if atlas.hard { AreaPicker(atlas: atlas) }
                    Button("Show What’s Left on Map") { atlas.showWhatsLeft() }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                }
                ForEach(["Story and Tasks", "Exploration and Activities", "Discovery"], id: \.self) { g in
                    let ls = atlas.hundred.lines.filter { $0.group == g && (!atlas.hard || $0.hard != nil || $0.total != nil) }
                    if !ls.isEmpty { Section(g) { ForEach(ls) { LineRow(atlas: atlas, line: $0) } } }
                }
                if atlas.hard {
                    Section("Missions, Challenges and Trophies") {
                        ForEach(atlas.hundred.lists) { l in
                            let refs = l.groups.flatMap(\.items).map(\.ref)
                            row(l.name, note: l.spoiler == true ? "Names may spoil the story" : nil, slug: nil, found: refs.filter(atlas.found.contains).count, total: refs.count) { atlas.openList = l }
                        }
                    }
                    ForEach(["collectibles", "activities", "crime"], id: \.self) { g in
                        Section(Checklist.title(g)) {
                            ForEach((atlas.data?.categories ?? []).filter { atlas.data?.group($0.slug) == g && (atlas.counts[$0.slug]?.total ?? 0) > 0 }.sorted { $0.name < $1.name }) { c in
                                let n = atlas.counts[c.slug] ?? (0, 0)
                                row(c.name, note: nil, slug: c.slug, found: n.found, total: n.total) { atlas.openCategory = c }
                            }
                        }
                    }
                }
            }
            .panelList()
        }
    }

    private var summary: some View {
        let o = atlas.official, h = atlas.hardTotals
        let p = atlas.hard ? Double(h.found) / Double(max(h.total, 1)) : o.percent / 100
        let side = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 18))
        return VStack(alignment: .leading, spacing: 8) {
            side {
                Ring(value: p)
                VStack(alignment: .leading, spacing: 2) {
                    Text(atlas.hard ? "\(h.found.formatted()) of \(h.total.formatted())" : "\(o.done) of \(atlas.hundred.lines.count)").font(.title2.bold()).monospacedDigit().contentTransition(.numericText())
                    Text(atlas.hard ? "things done" : "requirements done").foregroundStyle(.secondary)
                }
                .animation(.snappy, value: p)
            }
            Text(atlas.hard ? "Everything: every place on the map, mission, challenge and trophy, and every counter at its maximum."
                 : "The game’s own list. Copy your numbers from Progress › Stats and Collections in the game. The percentage is an estimate: here every requirement counts equally.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
    }

    private func row(_ name: String, note: String?, slug: String?, found: Int, total: Int, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 10) {
                if let slug { BlipView(style: Blip.style(for: slug), size: 24) }
                Side {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name)
                        if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
                        ProgressView(value: Double(found), total: Double(max(total, 1))).controlSize(.mini)
                    }
                    Text("\(found)/\(total)").foregroundStyle(found == total ? Theme.good : .secondary).monospacedDigit()
                }
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.vertical, 2)
    }
}

/// One line of the game's list: tick it done, or type the number the game shows.
struct LineRow: View {
    var atlas: AtlasModel
    let line: Hundred.Line
    @ScaledMetric private var one: CGFloat = 1        // the number's room grows with the text
    var body: some View {
        let v = atlas.value(line), need = atlas.hard ? line.full : line.target, done = v >= need
        HStack(spacing: 10) {
            Button { atlas.setTyped(line, done ? 0 : need) } label: { Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(done ? .green : .secondary).finger() }
                .buttonStyle(.plain).accessibilityLabel("\(line.name) \(done ? "complete" : "not complete")")
            Side {
            VStack(alignment: .leading, spacing: 3) {
                Text(line.name).foregroundStyle(done ? .secondary : .primary)
                if let n = line.note { Text(n).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                if line.map != nil { Button("Show on Map") { atlas.showOnMap(line) }.buttonStyle(.plain).font(.callout).foregroundStyle(Color.accentColor) }
                ProgressView(value: Double(min(v, need)), total: Double(need)).controlSize(.mini).tint(done ? .green : .accentColor)
            }
            HStack(spacing: 10) {
            TextField("0", value: Binding(get: { v }, set: { atlas.setTyped(line, $0) }), format: .number)
                .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: (line.unit == "$" ? 84 : 56) * one)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .accessibilityLabel("\(line.name) so far")
            Text("/ " + line.label(need)).foregroundStyle(.secondary).monospacedDigit().fixedSize().frame(minWidth: (line.unit == "$" ? 74 : 44) * min(one, 1.4), alignment: .leading)
            }
            }
        }
        .padding(.vertical, 3)
    }
}

/// Missions, challenges or trophies to tick off.
struct TickList: View {
    var atlas: AtlasModel
    let list: Hundred.List
    var body: some View {
        let refs = list.groups.flatMap(\.items).map(\.ref)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading) {
                Text(list.name).font(.title2.bold())
                Text("\(refs.filter(atlas.found.contains).count) of \(refs.count) done").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
            List {
                ForEach(list.groups) { g in
                    Section {
                        ForEach(g.items) { i in
                            let on = atlas.found.contains(i.ref)
                            Button { atlas.setFound([i.ref], !on); if !on, list.id == "story" { atlas.pass("mission passed", i.name) } } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? Color.accentColor : .secondary)
                                    Text(i.name).foregroundStyle(on ? .secondary : .primary)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).padding(.vertical, 2).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    } header: {
                        let gr = g.items.map(\.ref), all = gr.allSatisfy(atlas.found.contains)
                        Side { Text(g.name).spread(); Button(all ? "Untick All" : "Tick All") { atlas.setFound(gr, !all) }.buttonStyle(.plain).foregroundStyle(Color.accentColor) }
                    }
                }
            }
            .panelList()
        }
    }
}

/// Every place in one category, by district, to tick off.
struct CategoryList: View {
    @Bindable var atlas: AtlasModel
    let category: Category
    var body: some View {
        let items = atlas.items(in: category.slug)
        let groups = Dictionary(grouping: items) { category.slug == "kenton" ? $0.name.split(separator: "(").last.map { $0.replacingOccurrences(of: ")", with: "") } ?? "" : $0.district.isEmpty ? "Elsewhere" : $0.district }
            .map { ($0.key, $0.value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) }.sorted { $0.0 < $1.0 }
        let ticks = atlas.data?.counts(category.slug) ?? false
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                BlipView(style: Blip.style(for: category.slug), size: 34)
                VStack(alignment: .leading) {
                    Text(category.name).font(.title2.bold())
                    Text(ticks ? "\(atlas.counts[category.slug]?.found ?? 0) of \(items.count) found" : "\(items.count) places").foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
            List {
                ForEach(groups, id: \.0) { name, its in
                    Section {
                        ForEach(its) { i in
                            HStack(alignment: .top, spacing: 10) {
                                if ticks { FoundButton(atlas: atlas, item: i) }
                                Button { atlas.show(i) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(i.name).foregroundStyle(atlas.found.contains(i.ref) ? .secondary : .primary)
                                        if !i.desc.isEmpty { Text(i.desc).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 3)
                        }
                    } header: {
                        Side { Text(name).spread(); Text(ticks ? "\(its.filter { atlas.found.contains($0.ref) }.count)/\(its.count)" : "\(its.count)").monospacedDigit() }
                    }
                }
            }
            .panelList()
        }
    }
}

struct FoundButton: View {
    var atlas: AtlasModel
    let item: MapItem
    @State private var burst = 0
    var body: some View {
        let on = atlas.found.contains(item.ref)
        Button { withAnimation(.snappy) { atlas.setFound(item, !on) }; if !on { burst += 1 } } label: { Image(systemName: on ? "checkmark.circle.fill" : "circle").contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: burst).font(.title3).foregroundStyle(on ? Color.accentColor : .secondary).finger() }
            .buttonStyle(.plain).overlay { Burst(trigger: burst, count: 14) }.zIndex(1)
            #if os(iOS)
            .sensoryFeedback(.success, trigger: burst)
            #endif
            .accessibilityLabel(item.name).accessibilityValue(on ? "Found" : "Not found")
    }
}

// MARK: Search

struct SearchView: View {
    @Bindable var atlas: AtlasModel
    @State private var q = ""
    @Environment(\.dynamicTypeSize) private var type
    /// The keyboard covers the tab bar, so there has to be a way out next to the field. On a Mac the other tabs stay in view.
    private var cancel: (() -> Void)? {
        #if os(iOS)
        { withAnimation(.snappy) { atlas.leaveSearch() } }
        #else
        nil
        #endif
    }
    var body: some View {
        VStack(spacing: 0) {
            let t = q.trimmingCharacters(in: .whitespaces), hits = atlas.search(t)
            SearchField(prompt: "Places, Categories, Areas", text: $q, autofocus: true, cancel: cancel) { if !atlas.phone, !t.isEmpty, let h = hits.first { atlas.pick(h) } }
            if hits.isEmpty, !t.isEmpty, atlas.data != nil {
                let ask = { withAnimation(.snappy) { atlas.ask(t) } }
                ViewThatFits(in: .vertical) {
                    ContentUnavailableView { Label("No Results for “\(t)”", systemImage: "magnifyingglass") } description: { Text("Nothing on the map is called that.") } actions: { Button("Ask About It Instead", action: ask).buttonStyle(.borderedProminent).buttonBorderShape(.capsule) }
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView { row("Ask About “\(t)”", "Nothing on the map is called that", ask) { Image(systemName: Mode.ask.symbol).foregroundStyle(Color.accentColor) }.padding(.horizontal, 20) }
                }
                .frame(maxHeight: .infinity, alignment: atlas.low ? .top : .center)
            } else {
                // no headings over the results: there's little room over a phone's keyboard, and each line says what it is
                List {
                    if t.isEmpty { Text("Suggestions").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader).plainRow() }
                    ForEach(hits) { h in hit(h).plainRow() }
                }
                .listStyle(.plain).scrollContentBackground(.hidden).scrollDismissesKeyboard(.immediately).environment(\.defaultMinListRowHeight, 40)
                .id(t)        // from the top again
            }
        }
    }

    @ViewBuilder private func hit(_ h: AtlasData.Hit) -> some View {
        let go = { withAnimation(.snappy) { atlas.pick(h) } }
        switch h {
        case .kind(let c): row(c.name, "\(atlas.data?.itemsByCat[c.slug]?.count ?? 0) places", go) { BlipView(style: Blip.style(for: c.slug), size: 24) }
        case .area(let a): row(a, "Area", go) { Image(systemName: "map").foregroundStyle(.secondary) }
        case .place(let i): row(i.name, i.catName + (i.whereabouts.isEmpty ? "" : " · " + i.whereabouts), go) { BlipView(style: Blip.style(for: i.cat), size: 24) }
        }
    }

    private func row<I: View>(_ name: String, _ sub: String, _ go: @escaping () -> Void, @ViewBuilder icon: () -> I) -> some View {
        Button(action: go) {
            HStack(spacing: 10) {
                icon().font(.system(size: 17)).frame(width: 24)        // as big as the pins, whatever the text size
                if atlas.phone {
                    ViewThatFits(in: .horizontal) {
                        if atlas.low { HStack(spacing: 10) { Text(name); Text(sub).font(.callout).foregroundStyle(.secondary) }.lineLimit(1) }
                        VStack(alignment: .leading, spacing: 0) { Text(name).font(.callout.weight(.medium)); Text(sub).font(.caption).foregroundStyle(.secondary) }.lineLimit(type.isAccessibilitySize ? 2 : 1)
                    }
                } else { VStack(alignment: .leading) { Text(name); Text(sub).font(.callout).foregroundStyle(.secondary) } }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.vertical, 2)
        .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
    }
}

private extension View {
    func plainRow() -> some View { listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 1, leading: 22, bottom: 1, trailing: 16)) }
}

/// How far along, as a ring that sweeps up when it appears.
struct Ring: View {
    var value: Double
    @State private var shown = 0.0
    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: 11)
            Circle().trim(from: 0, to: min(1, max(0, shown))).stroke(Tone.pink, style: StrokeStyle(lineWidth: 11, lineCap: .round)).rotationEffect(.degrees(-90)).opacity(shown > 0 ? 1 : 0)
            Text(value, format: .percent.precision(.fractionLength(0...1))).font(.system(size: 19, weight: .bold, design: .rounded)).contentTransition(.numericText(value: value)).minimumScaleFactor(0.6).padding(14)
        }
        .frame(width: 88, height: 88).padding(5)
        .onAppear { withAnimation(.spring(duration: 1.1, bounce: 0.15)) { shown = value } }
        .onChange(of: value) { _, v in withAnimation(.spring(duration: 0.7, bounce: 0.2)) { shown = v } }
        .accessibilityElement(children: .ignore).accessibilityLabel("Progress").accessibilityValue(value.formatted(.percent))
    }
}
