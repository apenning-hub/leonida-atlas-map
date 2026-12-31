import SwiftUI

// MARK: Flourishes

/// The name of where you are, bottom right, when the map settles on a district.
struct AreaName: View {
    var atlas: AtlasModel
    @State private var name = ""
    @State private var on = false
    var body: some View {
        ZStack {
            if on {
                HStack(spacing: 4) {
                ZStack {
                    ForEach(0..<8, id: \.self) { i in Text(name).foregroundStyle(.black.opacity(0.7)).offset(x: 1.6 * cos(Double(i) * .pi / 4), y: 1.6 * sin(Double(i) * .pi / 4)) }
                    Text(name).foregroundStyle(.white)
                }
                .font(.system(size: 30, weight: .bold, design: .rounded)).lineLimit(1).fixedSize().padding(8)
                }
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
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
    @State private var open = false
    @State private var burst = 0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            LinearGradient(colors: [.clear, .black.opacity(0.85), .black.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 150).scaleEffect(y: open ? 1 : 0.02)
            VStack(spacing: 2) {
                Text(passed.title).font(.system(size: 58, weight: .black)).tracking(-2).foregroundStyle(Tone.pink).lineLimit(1).minimumScaleFactor(0.5).scaleEffect(open || still ? 1 : 1.6)
                Text(passed.note).font(.title3.weight(.semibold)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20).opacity(open ? 1 : 0)
            Burst(trigger: burst, count: 60).scaleEffect(2.6)
        }
        .allowsHitTesting(false).accessibilityElement(children: .combine)
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.3)) { open = true }; burst += 1; Haptic.tap() }
    }
}
