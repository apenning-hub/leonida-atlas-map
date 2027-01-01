import Accessibility
import SwiftUI

// MARK: Cal

/// Types itself out, without the page jumping as it grows.
struct Typed: View {
    let text: String
    @State private var n = 0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Text(text).hidden()
            .overlay(alignment: .topLeading) { Text(still ? text : String(text.prefix(n))).fixedSize(horizontal: false, vertical: true) }
            .accessibilityElement(children: .ignore).accessibilityLabel(text)
            .task(id: text) {
                n = 0
                while !still, n < text.count, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(18)); n += 1 }
            }
    }
}

/// Rocks like a boat at anchor.
private struct Bob: ViewModifier {
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(up ? 1.2 : -1.2), anchor: .bottom).offset(y: up ? -3 : 4)
            .onAppear { if !still { withAnimation(.easeInOut(duration: 2.3).repeatForever()) { up = true } } }
    }
}

/// Cal, putting in on his boat from the edge of the screen to say something. Only he himself takes a tap, which sends him away.
struct CalSail: View {
    let line: String
    var small = false
    let hush: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: small ? -40 : -64) {
            Typed(text: line).font(.callout.weight(.medium)).foregroundStyle(.black)
                .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: small ? 190 : 250, alignment: .leading)
                .background(alignment: .bottomTrailing) {
                    ZStack(alignment: .bottomTrailing) {
                        Path { p in p.move(to: .init(x: 0, y: 0)); p.addQuadCurve(to: .init(x: 34, y: 20), control: .init(x: 10, y: 20)); p.addQuadCurve(to: .init(x: 22, y: 0), control: .init(x: 22, y: 12)) }
                            .fill(.white).frame(width: 34, height: 20).offset(x: 8, y: 18).padding(.trailing, 20)
                        RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white)
                    }
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                }
                .zIndex(1)
            FanartView(file: "art/cal", px: 800).frame(width: small ? 176 : 290, height: small ? 161 : 266).modifier(Bob()).offset(x: 12, y: 14).padding(.top, small ? 52 : 40)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .contentShape(Rectangle()).onTapGesture(perform: hush)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityLabel("Cal, joking: " + line).accessibilityHint("Sends Cal away")
        .onAppear { AccessibilityNotification.Announcement("Cal, joking: " + line).post() }
    }
}

/// Cal at the top of the Ask page. Tap him for a theory.
struct CalCard: View {
    var cal: Cal
    var small = false
    @State private var text = ""
    @State private var poked = 0
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        Button { text = cal.theory(); cal.speak(text); poked += 1; Haptic.tap() } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(small ? "Cal Hampton, joking" : "Cal Hampton").font(small ? .subheadline.bold() : .headline)
                Typed(text: text).font(.callout).multilineTextAlignment(.leading)
                if !small { Spacer(minLength: 2)
                Text("Only joking. Tap for more.").font(.caption).foregroundStyle(.black.opacity(0.65)).multilineTextAlignment(.leading) }
            }
            .frame(minHeight: small ? 60 : 164, alignment: .top)
            .foregroundStyle(.black).padding(small ? 12 : 16).padding(.trailing, small ? 128 : 190)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(alignment: .bottomTrailing) {
                FanartView(file: "art/cal", px: 900).frame(width: small ? 109 : 205, height: small ? 100 : 188).modifier(Bob()).offset(x: 8, y: 8)
                    .keyframeAnimator(initialValue: 1.0, trigger: still ? 0 : poked) { v, s in v.scaleEffect(s, anchor: .bottomTrailing) } keyframes: { _ in SpringKeyframe(1.07, duration: 0.15); SpringKeyframe(1, duration: 0.4, spring: .bouncy) }
            }
            .background(Tone.yellow).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .buttonStyle(PressStyle()).onAppear { if text.isEmpty { text = cal.greeting() } }
        .accessibilityLabel("Cal Hampton, joking: " + text).accessibilityHint("Tells you a theory")
    }
}

/// What Cal adds under an answer: his face, his yellow, and smaller than the answer, so nobody takes it for a fact.
struct CalAside: View {
    let text: String
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            FanartView(file: "art/calhead", px: 120, fill: true).frame(width: 30, height: 30).background(Tone.yellow).clipShape(Circle())
            Text(text).font(.callout.italic()).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 11).padding(.vertical, 6).background(Tone.yellow, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Spacer(minLength: 24)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Cal jokes: " + text)
    }
}

// MARK: Postcards

struct Postcard: View {
    let region: Region
    var width: CGFloat
    var body: some View {
        // the pictures have their own white edge
        FanartView(file: region.postcard, px: Int(width * 2.5), fill: true).frame(width: width, height: width / 1.5)
            .background(.white).clipShape(RoundedRectangle(cornerRadius: max(3, width * 0.012), style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: width * 0.02, y: width * 0.012)
    }
}

/// Six postcards, tossed on the table. Tap one to go there.
struct PostcardRow: View {
    var atlas: AtlasModel
    @State private var over: String?
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: -8) {
                ForEach(Array(Region.all.enumerated()), id: \.element.id) { n, r in
                    Button { atlas.visit(r) } label: { Postcard(region: r, width: atlas.low || atlas.phone ? 126 : 164) }
                        .buttonStyle(PressStyle()).accessibilityLabel("Go to \(r.name)")
                        .rotationEffect(.degrees(over == r.id ? 0 : [-3, 2, -2, 3, -3, 2][n % 6])).scaleEffect(over == r.id ? 1.08 : 1).zIndex(over == r.id ? 1 : 0)
                        .onHover { h in withAnimation(.spring(duration: 0.3, bounce: 0.45)) { over = h ? r.id : nil } }
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 8)
        }
        .scrollIndicators(.never).scrollClipDisabled()
    }
}

/// The postcard you picked, flipping up big as the map sets off. Nothing waits for it, and taps go through it.
struct PostcardToss: View {
    let region: Region
    var room: CGFloat = 460         // how wide the map is
    @State private var at = 0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Postcard(region: region, width: min(420, room * 0.72))
            .rotation3DEffect(.degrees(still ? 0 : at == 0 ? 100 : 0), axis: (0.2, 1, 0), perspective: 0.5)
            .rotationEffect(.degrees(still ? 0 : at == 0 ? -22 : at == 1 ? -4 : 14)).scaleEffect(still ? 1 : at == 0 ? 0.4 : at == 1 ? 1 : 0.5)
            .offset(y: at == 2 && !still ? -700 : 0).opacity(at == 1 ? 1 : 0)
            .allowsHitTesting(false).accessibilityHidden(true)
            .task {
                withAnimation(still ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.35)) { at = 1 }
                try? await Task.sleep(for: .seconds(1.15))
                withAnimation(.easeIn(duration: 0.35)) { at = 2 }
            }
    }
}

/// Palms that part as the map comes in, once, when the app opens. If they aren't ready at once they don't come at all.
struct Palms: View {
    @State private var ready = false
    @State private var part = false
    @State private var gone = false
    @Environment(\.accessibilityReduceMotion) private var still
    private static let files = ["art/palms1", "art/palms2"]
    var body: some View {
        GeometryReader { g in
            if !gone, !still {
                // rooted below the bottom of the screen, whatever shape that is
                let w = g.size.width, h = min(g.size.height * 1.15, w * 1.15), y = g.size.height * 1.06 - h / 2
                ZStack {
                    if ready {
                        FanartView(file: Self.files[0], px: 900).frame(width: h * 0.8, height: h).position(x: part ? -h * 0.6 : w * 0.14, y: y)
                        FanartView(file: Self.files[1], px: 900).frame(width: h * 0.8, height: h).position(x: part ? w + h * 0.6 : w * 0.88, y: y)
                    }
                }
                .scaleEffect(part ? 1.5 : 1, anchor: .bottom)
                .task {
                    let began = Date.now
                    for p in Self.files { _ = await Fanart.shared.load(p, px: 900) }
                    guard Date.now.timeIntervalSince(began) < 0.8 else { gone = true; return }
                    ready = true
                    try? await Task.sleep(for: .seconds(0.15))
                    withAnimation(.easeIn(duration: 1)) { part = true }
                    try? await Task.sleep(for: .seconds(1.05)); gone = true
                }
            }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: Flourishes

/// The name of where you are, bottom right, when the map settles on a district.
struct AreaName: View {
    var atlas: AtlasModel
    @State private var name = ""
    @State private var on = false
    private let script = Fanart.shared.hasArt       // the way the games write it
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            if on {
                HStack(spacing: 4) {
                ZStack {
                    ForEach(0..<8, id: \.self) { i in Text(name).foregroundStyle(.black.opacity(script ? 1 : 0.7)).offset(x: 1.6 * cos(Double(i) * .pi / 4), y: 1.6 * sin(Double(i) * .pi / 4)) }
                    Text(name).foregroundStyle(script ? Tone.pink : .white)
                }
                .font(script ? .custom("SnellRoundhand-Black", fixedSize: 42) : .system(size: 30, weight: .bold, design: .rounded)).lineLimit(1).fixedSize().padding(8)
                }
                .transition(.asymmetric(insertion: still ? .opacity : .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: atlas.data != nil) {
            guard let d = atlas.data else { return }
            let rings = d.sections.filter { $0.municipality != nil || $0.county != nil }.map { ($0.name, $0.points.compactMap { $0.count > 1 ? CGPoint(x: $0[0], y: $0[1]) : nil }) }
            var last = "", shown = "", gone = Date.distantPast
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.6))
                let (p, units) = atlas.mapView()
                let here = units < 5 ? rings.first { TextUtil.inside(p, $0.1) }?.0 ?? "" : ""
                if here == last, !here.isEmpty, here != shown {      // settled somewhere new
                    shown = here; name = here; gone = .now + 3.2
                    withAnimation(.spring(duration: 0.6, bounce: 0.2)) { on = true }
                } else if on, Date.now > gone { withAnimation(.easeOut(duration: 0.8)) { on = false } }
                last = here
            }
        }
    }
}

struct Passed: Equatable { var id = UUID(); let title: String, note: String }

/// A banner across the map when a run or a set is finished.
struct PassedBanner: View {
    let passed: Passed
    var room: CGFloat = 900         // how wide the map is
    @State private var open = false
    @State private var burst = 0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            LinearGradient(colors: [.clear, .black.opacity(0.85), .black.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 150).scaleEffect(y: open || still ? 1 : 0.02).opacity(open ? 1 : 0)
            let art = Fanart.shared.hasArt, tight = room < 560, tall: CGFloat = tight ? 168 : 290, beside = art ? tall * (tight ? 0.8 : 0.72) : 0     // on a phone the words keep clear of the couple and of the map's buttons
            if art { FanartView(file: "art/couple", px: 800).frame(width: tall * 0.9, height: tall).frame(maxWidth: .infinity, alignment: .leading).frame(width: min(room, 760)).offset(x: open || still ? 0 : -170, y: 75 - tall / 2).opacity(open ? 1 : 0) }
            VStack(spacing: 2) {
                Text(passed.title).font(.system(size: 58, weight: .black)).tracking(-2).foregroundStyle(Tone.pink).lineLimit(1).minimumScaleFactor(0.5).scaleEffect(open || still ? 1 : 1.6)
                Text(passed.note).font(.title3.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.accessibility1).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
            }
            .padding(.leading, 20 + beside).padding(.trailing, art && tight ? 66 : 20).frame(maxWidth: art ? min(room, 760) : nil).opacity(open ? 1 : 0)
            Burst(trigger: burst, count: 60).scaleEffect(2.6)
        }
        .allowsHitTesting(false).accessibilityElement(children: .combine)
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.3)) { open = true }; burst += 1; Haptic.tap(); AccessibilityNotification.Announcement(passed.title + ". " + passed.note).post() }
    }
}
