import SwiftUI

/// The panel: the one box for searching and asking at the top, then the page that's open, or what the box has found.
struct PanelView: View {
    @Bindable var atlas: AtlasModel
    var plan: ScreenPlan
    /// On a touch screen the results are up from the first tap in the box, with suggestions. On a Mac the box may have the cursor all along, so it takes typing.
    private var finding: Bool {
        #if os(macOS)
        !atlas.boxText.trimmingCharacters(in: .whitespaces).isEmpty
        #else
        atlas.searching
        #endif
    }
    var body: some View {
        VStack(spacing: 0) {
            header
            if let e = atlas.loadError {
                ContentUnavailableView("Couldn’t Load the Map", systemImage: "exclamationmark.triangle", description: Text(e))
            } else if finding {
                SearchView(atlas: atlas)
            } else {
                back
                Group { switch atlas.mode {
                case .ask: ChatView(chat: atlas.chat, atlas: atlas)
                case .filters: if let c = atlas.openCategory { CategoryList(atlas: atlas, category: c) } else { FiltersView(atlas: atlas) }
                case .checklist: if let c = atlas.openCategory { CategoryList(atlas: atlas, category: c) } else if let l = atlas.openList { TickList(atlas: atlas, list: l) } else { ChecklistView(atlas: atlas) }
                case .missables: MissablesView(atlas: atlas)
                } }
                .id(atlas.mode).transition(.blurReplace)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        VStack(spacing: 12) {
            if plan.tabsInPanel {
                HStack(spacing: 8) {
                    Text("Leonida Atlas").titleStyle(small: atlas.low)
                    Spacer()
                    round("sidebar.left", "Hide the sidebar") { withAnimation(.snappy) { atlas.panelOpen = false } }
                    settings
                }
                .besideWindowButtons()
            }
            HStack(spacing: 8) {
                SearchField(atlas: atlas)
                if !atlas.searching || plan.tabsInPanel {
                    if atlas.mode == .ask, !atlas.chat.messages.isEmpty { round("square.and.pencil", "New chat") { withAnimation(.snappy) { atlas.newChat() } }.disabled(atlas.chat.busy) }
                    if !plan.tabsInPanel { settings }
                }
            }
            .besideWindowButtons(plan.sideways)
            if plan.tabsInPanel, !(plan.low && plan.typing) { AtlasTabBar(atlas: atlas) }
        }
        .padding(.horizontal, atlas.low || atlas.phone ? 14 : 18).padding(.top, plan.tabsInPanel ? atlas.low ? 12 : 16 : plan.sideways ? 10 : 0).padding(.bottom, 10)
    }
    private var settings: some View { round("gearshape", "Settings") { atlas.showSettings = true } }
    private func round(_ symbol: String, _ name: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary)
                #if os(macOS)
                .frame(width: 32, height: 32)
                #else
                .frame(width: 44, height: 44)
                #endif
                .background(Theme.field, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).tip(name)
    }

    /// The way back from a list, and what to do with it.
    @ViewBuilder private var back: some View {
        if atlas.mode == .filters || atlas.mode == .checklist, atlas.openCategory != nil || atlas.openList != nil {
            HStack {
                Button { withAnimation(.snappy) { atlas.openCategory = nil; atlas.openList = nil } } label: { Label(atlas.mode.title, systemImage: "chevron.left").finger(.leading) }.accessibilityLabel("Back to \(atlas.mode.title)").buttonStyle(.plain).foregroundStyle(Color.accentColor)
                Spacer()
                if let c = atlas.openCategory {
                    RouteMenu(atlas: atlas, category: c)
                    Button("Show on Map") { atlas.showOnMap(c.slug) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 6)
        }
    }
}

private extension View {
    /// An iPad app in a window has the window's own buttons in its top corner: what stands there moves over.
    @ViewBuilder func besideWindowButtons(_ on: Bool = true) -> some View {
        #if os(iOS)
        if on { containerCornerOffset(.leading, sizeToFit: true) } else { self }
        #else
        self
        #endif
    }
}

/// The one box: what's typed finds places, kinds and areas as you go, and can be asked as a question.
struct SearchField: View {
    @Bindable var atlas: AtlasModel
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search or ask", text: $atlas.boxText, prompt: Text("Search or ask").foregroundStyle(Theme.quiet)).textFieldStyle(.plain).font(.body).focused($focused).autocorrectionDisabled().submitLabel(.go).onSubmit(go)
                    .accessibilityLabel("Search places or ask a question")
                    #if os(macOS)
                    .onExitCommand { atlas.endSearch(); focused = false }
                    #endif
                if !atlas.boxText.isEmpty { Button { atlas.boxText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).roomy(14) }.buttonStyle(.plain).accessibilityLabel("Clear") }
            }
            .padding(.horizontal, 13)
            #if os(macOS)
            .frame(height: 36)
            #else
            .frame(minHeight: 44)
            #endif
            .background(Theme.field, in: Capsule()).contentShape(Capsule()).onTapGesture { focused = true }
            #if os(iOS)
            if atlas.searching { Button("Cancel") { focused = false; withAnimation(.snappy) { atlas.endSearch() } }.buttonStyle(.plain).foregroundStyle(Color.accentColor).lineLimit(1).fixedSize().finger() }
            #endif
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)       // bigger still and there'd be no room for what's found
        .onChange(of: focused) { _, f in if f { atlas.chat.prewarm(); withAnimation(.snappy) { atlas.searching = true } } }
        .onChange(of: atlas.searching) { _, on in if !on { focused = false } }
        .onChange(of: atlas.typeNow) { focused = true }
        .onAppear { if atlas.typeNow > 0, atlas.searching { focused = true } }
    }
    /// Return asks a question, and goes to the first thing found for anything else.
    private func go() {
        let t = atlas.boxText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        withAnimation(.snappy) { if !TextUtil.reads(t), let h = atlas.search(t).first { atlas.pick(h) } else { atlas.ask(t) } }
    }
}

/// Grouped list on the panel: the page shows the glass through, and its rows are as light as the questions in Ask.
struct PanelList<C: View>: View {
    @ViewBuilder var rows: C
    var body: some View {
        #if os(iOS)
        List { Group { rows }.listRowBackground(Theme.cell) }
            .listStyle(.insetGrouped).scrollContentBackground(.hidden).contentMargins(.top, 6, for: .scrollContent).listSectionSpacing(.compact).scrollDismissesKeyboard(.immediately)
        #else
        List { rows }.listStyle(.inset).alternatingRowBackgrounds(.disabled).scrollContentBackground(.hidden)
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

    private func cats(_ g: String) -> [Category] {
        (atlas.data?.categories ?? []).filter { atlas.data?.itemsByCat[$0.slug] != nil && atlas.data?.group($0.slug) == g && atlas.listed($0.slug, finding: false) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelList {
                Section {
                    let area = AreaPicker(atlas: atlas).labelsHidden().fixedSize()
                        #if os(iOS)
                        .padding(.horizontal, -10)        // the menu brings its own margin
                        #endif
                    let hide = HStack { Text("Hide Found").lineLimit(1).fixedSize().accessibilityHidden(true); Toggle("Hide Found", isOn: $atlas.hideFound).toggleStyle(.switch).labelsHidden().fixedSize() }
                    ViewThatFits(in: .horizontal) {        // one under the other where the area's name is too long for the line
                        HStack(spacing: 0) { area; Spacer(minLength: 6); hide }
                        VStack(alignment: .leading, spacing: 4) { area; hide }.spread()
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    if atlas.filtering {
                        ButtonRow {
                            if atlas.shown.count > 1 { Button { withAnimation(.snappy) { atlas.startRun(atlas.shown) } } label: { HStack(spacing: 8) { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill"); Text("Start a Run") }.contentShape(Rectangle()) }.padding(.trailing, 20) }
                            Button("Clear the Map") { atlas.clearAll() }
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
                                    .accessibilityLabel("\(all ? "Hide All" : "Show All"): \(Checklist.title(g))").buttonStyle(.plain).foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
        }
    }

    private func row(_ c: Category) -> some View {
        let on = atlas.cats.contains(c.slug)
        return HStack(spacing: 10) {
            Button { atlas.toggle(c.slug) } label: {
                HStack(spacing: 10) {
                    Image(systemName: on ? "eye.fill" : "eye.slash").contentTransition(.symbolEffect(.replace)).frame(minWidth: 24).foregroundStyle(on ? Color.accentColor : .secondary)
                    BlipView(slug: c.slug, size: 24).scaleEffect(on ? 1.18 : 1).animation(.spring(duration: 0.35, bounce: 0.6), value: on)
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
            Picker("Which 100%", selection: Binding(get: { atlas.collecting ? 2 : atlas.hard ? 1 : 0 }, set: { atlas.collecting = $0 == 2; if $0 < 2 { atlas.hard = $0 == 1 } })) { Text("Official 100%").tag(0); Text("Hard 100%").tag(1); Text("Collect").tag(2) }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 18).padding(.bottom, 8)
            if atlas.collecting { CollectView(atlas: atlas) } else { list }
        }
    }
    private var list: some View {
            PanelList {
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
                if let slug { BlipView(slug: slug, size: 24) }
                Side {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name)
                        if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
                        ProgressView(value: Double(found), total: Double(max(total, 1))).controlSize(.mini).accessibilityHidden(true)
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
                if line.map != nil { Button { atlas.showOnMap(line) } label: { Text("Show on Map").roomy() }.accessibilityLabel("Show on Map: \(line.name)").buttonStyle(.plain).font(.callout).foregroundStyle(Color.accentColor) }
                ProgressView(value: Double(min(v, need)), total: Double(need)).controlSize(.mini).tint(done ? .green : .accentColor).accessibilityHidden(true)       // the numbers beside it say the same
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
                Text(list.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("\(refs.filter(atlas.found.contains).count) of \(refs.count) done").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
            PanelList {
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
                        Side { Text(g.name).spread(); Button(all ? "Untick All" : "Tick All") { atlas.setFound(gr, !all) }.accessibilityLabel("\(all ? "Untick All" : "Tick All"): \(g.name)").buttonStyle(.plain).foregroundStyle(Color.accentColor) }
                    }
                }
            }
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
        let ticks = atlas.data?.canTick(category.slug) ?? false
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                BlipView(slug: category.slug, size: 34)
                VStack(alignment: .leading) {
                    Text(category.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(ticks ? "\(atlas.counts[category.slug]?.found ?? 0) of \(items.count) found" : "\(items.count) places").foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
            PanelList {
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

/// What the box has found so far, and asking it.
struct SearchView: View {
    var atlas: AtlasModel
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let t = atlas.boxText.trimmingCharacters(in: .whitespaces), asks = TextUtil.reads(t), about = asks ? atlas.about(t) : [], hits = about.isEmpty ? atlas.search(t) : about
        // no headings over the results: there's little room over a phone's keyboard, and each line says what it is
        List {
            if t.isEmpty { Text("Suggestions").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader).plainRow() }
            if asks { ask(t).plainRow() }
            ForEach(hits) { h in hit(h).plainRow() }
            if !t.isEmpty, !asks {
                if hits.isEmpty, atlas.data != nil { Text("Nothing on the map is called that.").font(.callout).foregroundStyle(.secondary).plainRow() }
                ask(t).plainRow()
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).scrollDismissesKeyboard(.immediately).environment(\.defaultMinListRowHeight, 44)
        .id(t)        // from the top again
    }

    private func ask(_ t: String) -> some View {
        row(t, "Ask this") { withAnimation(.snappy) { atlas.ask(t) } } icon: { Image(systemName: Mode.ask.symbol).foregroundStyle(Color.accentColor) }
    }

    @ViewBuilder private func hit(_ h: AtlasData.Hit) -> some View {
        let go = { withAnimation(.snappy) { atlas.pick(h) } }
        switch h {
        case .kind(let c): row(c.name, "\(atlas.data?.itemsByCat[c.slug]?.count ?? 0) places", go) { BlipView(slug: c.slug, size: 24) }
        case .area(let a): row(a, "Area", go) { Image(systemName: "map").foregroundStyle(.secondary) }
        case .place(let i): row(i.name, i.catName + (i.whereabouts.isEmpty ? "" : " · " + i.whereabouts), go) { BlipView(slug: i.cat, size: 24) }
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
