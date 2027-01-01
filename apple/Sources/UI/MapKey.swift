import SwiftUI

/// What the colours on the map mean, in the colours of the style and appearance in use. The same key as on the web (web/app.js, mapKey);
/// our own map's colours are the ones tools/render_tiles.py draws with.
struct MapKey: View {
    var style: MapStyle
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric private var column: CGFloat = 140        // one below another once the text is big, so no word is broken

    private enum Look { case building, road, railway, path }
    private struct Row: Identifiable { let name: String; let look: Look; let fill: UInt32; var edge: UInt32?; var id: String { name } }

    private var ground: UInt32 { style == .game ? 0xBCC0C8 : scheme == .dark ? 0x2D3137 : 0xE7E3DA }
    /// The game map is shown darker in dark appearance, but at this size its colours can then hardly be told apart, so here they stay as they are.
    private var rows: [Row] {
        if style == .game {
            return [Row(name: "Building you can enter", look: .building, fill: 0x94A4BC), Row(name: "Other building", look: .building, fill: 0xACB8CC),
                    Row(name: "Highway", look: .road, fill: 0xDAD6C2), Row(name: "Street", look: .road, fill: 0xD0D0D8)]
        }
        let d = scheme == .dark
        return [Row(name: "Building you can enter", look: .building, fill: d ? 0x665A46 : 0xCFB992, edge: d ? 0x85765A : 0xA9936C),
                Row(name: "Other building", look: .building, fill: d ? 0x3D434C : 0xD3CFC6, edge: d ? 0x4B525C : 0xBFB9AD),
                Row(name: "Highway", look: .road, fill: d ? 0xBE9240 : 0xF7C766, edge: d ? 0x4A3A18 : 0xD49A2E),
                Row(name: "Main road", look: .road, fill: d ? 0x8A8264 : 0xFFF0C4, edge: d ? 0x1A1C1F : 0xC9B587),
                Row(name: "Street", look: .road, fill: d ? 0x585D65 : 0xFFFFFF, edge: d ? 0x1A1C1F : 0xC6BFB0),
                Row(name: "Race track", look: .road, fill: d ? 0x6B7A66 : 0xF0EBD0, edge: d ? 0x17191B : 0x8E8A6C),
                Row(name: "Railway", look: .railway, fill: d ? 0x6E88B4 : 0xB3BCCB, edge: d ? 0x2C3A50 : 0x8B95A6),
                Row(name: "Path or track", look: .path, fill: d ? 0x7A6950 : 0xA88A5E)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows.prefix(1)) { row($0) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: column), alignment: .leading)], alignment: .leading, spacing: 8) { ForEach(rows.dropFirst()) { row($0) } }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine).accessibilityLabel("Map key")
        .accessibilityValue(style == .game ? "Darker buildings are ones you can enter" : "Tan buildings are ones you can enter")
    }

    private func row(_ r: Row) -> some View {
        HStack(spacing: 10) {
            Canvas { c, s in
                c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(hex: ground)))
                var road = Path(); road.move(to: CGPoint(x: -2, y: 16)); road.addLine(to: CGPoint(x: 42, y: 8))
                func line(_ hex: UInt32?, _ w: CGFloat) { if let hex { c.stroke(road, with: .color(Color(hex: hex)), lineWidth: w) } }
                switch r.look {
                case .building:
                    var b = Path(); b.addLines([CGPoint(x: 9, y: 5), CGPoint(x: 31, y: 5), CGPoint(x: 31, y: 19), CGPoint(x: 20, y: 19), CGPoint(x: 20, y: 15), CGPoint(x: 9, y: 15)]); b.closeSubpath()
                    c.fill(b, with: .color(Color(hex: r.fill)))
                    if let e = r.edge { c.stroke(b, with: .color(Color(hex: e)), lineWidth: 1) }
                case .road: line(r.edge, 9); line(r.fill, 7)
                case .railway: line(r.edge, 5); line(r.fill, 3)
                case .path: line(r.fill, 2)
                }
            }
            .frame(width: 40, height: 24).clipShape(RoundedRectangle(cornerRadius: 5))
            Text(r.name).font(.subheadline)
        }
    }
}
