import SwiftUI

// MARK: Trips

/// How far and how long: the road ahead as a strip, with a car on it.
struct TripCard: View {
    var atlas: AtlasModel
    let trip: Trip
    var live = false        // floating over the map
    private static let tones = [Tone.blue, Tone.lime, Tone.yellow, Tone.orange], names = ["highway", "main road", "street", "track"]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(trip.seconds < 50 ? "< 1 min" : Trip.clock(trip.seconds)).font(.system(size: 34, weight: .heavy)).tracking(-1).contentTransition(.numericText())
                Text(Bearing.format(trip.metres)).font(.title3).foregroundStyle(.secondary)
                Spacer()
                if live { Button { withAnimation(.snappy) { atlas.trip = nil } } label: { Image(systemName: "xmark").fontWeight(.bold).finger() }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Close trip") }
            }
            Text(trip.goal).font(.callout.weight(.semibold)).lineLimit(trip.calls.isEmpty ? 2 : 3).fixedSize(horizontal: false, vertical: true)
            GeometryReader { g in
                let all = max(1, trip.kinds.reduce(0, +))
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) { ForEach(0..<4, id: \.self) { k in if trip.kinds[k] > 0 { Capsule().fill(Self.tones[k]).frame(width: max(4, (g.size.width - 6) * trip.kinds[k] / all)) } } }.frame(height: 9).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(height: 9).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) { HStack(spacing: 14) { ways }; VStack(alignment: .leading, spacing: 4) { ways } }
            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            .accessibilityElement(children: .ignore).accessibilityLabel("\(Trip.clock(trip.flying)) by helicopter, \(Trip.clock(trip.running)) on foot")
            HStack {
                Button { withAnimation(.snappy) { atlas.startRace(trip) } } label: { Label("Time It", systemImage: "stopwatch").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                Button { atlas.go(trip) } label: { Label("Show", systemImage: "map") }.buttonStyle(.bordered)
            }
            .buttonBorderShape(.capsule).controlSize(.large).cardButtons()
        }
        .padding(14)
    }
    @ViewBuilder private var ways: some View {
        Label(Trip.clock(trip.flying), systemImage: "fanblades.fill")
        Label(Trip.clock(trip.running), systemImage: "figure.run")
        if let k = trip.kinds.indices.max(by: { trip.kinds[$0] < trip.kinds[$1] }) { Label("mostly \(Self.names[k])", systemImage: "road.lanes") }
    }
}

struct Race: Equatable { let id = UUID(); let trip: Trip; let start: Date }

/// Times a drive against the estimate, and learns your pace from it.
struct RaceCard: View {
    var atlas: AtlasModel
    let race: Race
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { t in
            let gone = t.date.timeIntervalSince(race.start), left = race.trip.seconds - gone
            VStack(spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(clock(gone)).font(.system(size: 46, weight: .black)).monospacedDigit().tracking(-2).fixedSize()
                        Spacer()
                        Text(left >= 0 ? "\(clock(left)) in hand" : "\(clock(-left)) over").font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(left >= 0 ? Theme.good : .red)
                    }
                    GeometryReader { g in
                        let w = g.size.width
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary).frame(height: 8)
                            Capsule().fill(left >= 0 ? Tone.lime : .red).frame(width: max(8, w * min(1, gone / race.trip.seconds)), height: 8)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 10)
                Text(race.trip.goal).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                HStack {
                    Button { atlas.endRace(there: true) } label: { Label("I’m There", systemImage: "flag.checkered").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).disabled(gone < 1).keyboardShortcut(.return, modifiers: .command)
                    Button("Cancel") { atlas.endRace(there: false) }.buttonStyle(.bordered)
                }
                .buttonBorderShape(.capsule).controlSize(.large).cardButtons()
            }
        }
        .padding(16).frame(maxWidth: 360)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
    private func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}

/// Things to say next.
struct Chips: View {
    let chips: [String]
    let go: (String) -> Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.self) { c in
                    Button { Haptic.tap(); go(c) } label: { Text(c).font(.callout.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8).background(.quaternary, in: Capsule()).foregroundStyle(Color.accentColor) }.buttonStyle(PressStyle())
                }
            }
        }
        .scrollIndicators(.never).scrollClipDisabled()
    }
}

/// An answer, over the map.
struct Caption: View {
    let text: String
    let close: () -> Void
    var body: some View {
        Text(AnswerText.plain(text)).font(.callout).padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: 440)
            .fixedSize(horizontal: false, vertical: true).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous)).onTapGesture(perform: close)
    }
}
