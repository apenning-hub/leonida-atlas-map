import SwiftUI

struct ChatView: View {
    @Bindable var chat: ChatModel
    var atlas: AtlasModel
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if chat.messages.isEmpty { emptyState }
                    ForEach(chat.messages) { m in
                        MessageRow(message: m, name: { atlas.data?.itemByRef[$0]?.name }).id(m.id).transition(.asymmetric(insertion: .scale(scale: 0.85, anchor: m.role == .user ? .bottomTrailing : .bottomLeading).combined(with: .opacity), removal: .opacity))
                        if let a = m.aside, !m.streaming, atlas.cal.here { CalAside(text: a).transition(.scale(scale: 0.85, anchor: .bottomLeading).combined(with: .opacity)) }
                        if let n = m.note, !m.streaming { Label(n, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6) }
                        if !m.streaming, let t = m.trip { TripCard(atlas: atlas, trip: t).background(.quaternary, in: RoundedRectangle(cornerRadius: 20, style: .continuous)).transition(.scale(scale: 0.8, anchor: .topLeading).combined(with: .opacity)) }
                        let asks = m.chips.first?.hasPrefix("I’m in") == true        // it needs an answer before the cards are worth a look
                        if !m.streaming, asks, m.id == chat.messages.last?.id { Chips(chips: m.chips) { chat.send($0) }.transition(.move(edge: .trailing).combined(with: .opacity)) }
                        if !m.streaming, !m.cards.isEmpty { CardStrip(atlas: atlas, message: m).transition(.move(edge: .trailing).combined(with: .opacity)) }
                        if !m.streaming, !asks, !m.chips.isEmpty, m.id == chat.messages.last?.id { Chips(chips: m.chips) { chat.send($0) }.transition(.move(edge: .trailing).combined(with: .opacity)) }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .animation(.spring(duration: 0.4, bounce: 0.25), value: chat.messages.map { $0.id.uuidString + String($0.cards.count + $0.chips.count + ($0.aside == nil ? 0 : 1)) + ($0.trip?.id.uuidString ?? "") })
            }
            .scrollDismissesKeyboard(.interactively)
            // an answer is read from its question down; a long one would otherwise end up scrolled past
            // (with very large text the question alone would fill the panel, so there it starts at the answer)
            .onChange(of: chat.messages) { _, m in if let q = m.last(where: { $0.role == (type.isAccessibilitySize ? .assistant : .user) }) { proxy.scrollTo(q.id, anchor: .top) } }
            .environment(\.openURL, OpenURLAction { u in
                switch AnswerText.tap(u) {
                case .place(let r): if let i = atlas.data?.itemByRef[r] { withAnimation(.snappy) { atlas.select(i) } }
                case .ask(let q): chat.send(q)
                case nil: return .systemAction
                }
                return .handled
            })
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Cal is a strip on a small screen, so the questions are in view. On a phone with very large text he comes last
            let small = atlas.low || atlas.phone, last = atlas.phone && type.isAccessibilitySize, cal = CalCard(cal: atlas.cal, small: small)
            if atlas.cal.here, !last { cal }
            Text("Try asking").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 14).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(ChatModel.suggestions, id: \.self) { s in
                    Button { chat.send(s) } label: {
                        Text(s).multilineTextAlignment(.leading).foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 14).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    if s != ChatModel.suggestions.last { Divider().padding(.leading, 14) }
                }
            }
            .background(Theme.cell, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if atlas.cal.here, last { cal }
            if Fanart.shared.hasArt { PostcardRow(atlas: atlas).padding(.top, 4) }
        }
    }
}

struct MessageRow: View {
    let message: ChatMessage
    var name: (String) -> String? = { _ in nil }      // what a place is called
    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                Text(message.text).font(Theme.message).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.blue, in: RoundedRectangle(cornerRadius: Theme.radius))
            }
        } else {
            HStack(alignment: .bottom, spacing: 8) {
                Group {
                    if message.text.isEmpty && message.streaming { Label("Looking…", systemImage: "ellipsis").symbolEffect(.variableColor.iterative).foregroundStyle(Theme.quiet) }
                    else { Text(rendered) }
                }
                .font(Theme.message).textSelection(.enabled)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: Theme.radius))
                Spacer(minLength: 24)
            }
        }
    }
    private var rendered: AttributedString { AnswerText.linked(message.text, refs: message.streaming ? [] : message.refs, name: name) }
}

/// The places an answer pinned, as cards to tap.
struct CardStrip: View {
    var atlas: AtlasModel
    let message: ChatMessage
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(message.cards) { i in
                    Button { atlas.select(i) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            PictureBand(item: i).frame(width: 148, height: 72).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            Text(i.name).font(.callout.weight(.semibold)).lineLimit(1)
                            Text(i.district.isEmpty ? i.catName : i.district).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(width: 148, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned).scrollIndicators(.never).scrollClipDisabled()
    }
}
