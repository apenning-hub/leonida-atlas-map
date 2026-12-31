import SwiftUI

enum Blip {
    enum Glyph: Hashable { case symbol(String), text(String), dot }
    struct Style: Hashable { var color: UInt32; var glyph: Glyph }

    static let yellow: UInt32 = 0xF0C11B, blue: UInt32 = 0x4FA6E3, green: UInt32 = 0x59B25B, red: UInt32 = 0xD93A34
    static let pink: UInt32 = 0xE86AA8, purple: UInt32 = 0x8E63C9, orange: UInt32 = 0xF08A24, white: UInt32 = 0xEDEDED
    static let grey: UInt32 = 0x6E7378, teal: UInt32 = 0x2BB3A3

    static func style(for slug: String) -> Style {
        func p(_ prefixes: String...) -> Bool { prefixes.contains { slug.hasPrefix($0) } }
        if slug == "landmark" { return Style(color: grey, glyph: .dot) }
        if p("towatm") { return Style(color: green, glyph: .symbol("car.fill")) }
        if slug == "vehicle" || p("shop:vehicle", "gb:vehicle") { return Style(color: pink, glyph: .symbol("car.fill")) }
        if slug == "weapon" { return Style(color: red, glyph: .symbol("scope")) }
        if slug == "roadworks" { return Style(color: orange, glyph: .symbol("cone.fill")) }
        if slug == "meteorite" { return Style(color: purple, glyph: .symbol("sparkles")) }
        if slug == "doubloon" { return Style(color: yellow, glyph: .symbol("circle.circle.fill")) }
        if p("hunting") { return Style(color: green, glyph: .symbol("pawprint.fill")) }
        if p("fishing") { return Style(color: blue, glyph: .symbol("fish.fill")) }
        if p("flamingo") { return Style(color: pink, glyph: .text("F")) }
        if p("card") { return Style(color: teal, glyph: .symbol("star.fill")) }
        if p("scoop", "loot", "package", "treasure", "bottle") { return Style(color: yellow, glyph: .symbol("shippingbox.fill")) }
        if p("underwater", "kenton") { return Style(color: blue, glyph: .symbol("ferry.fill")) }
        if p("carpart") { return Style(color: orange, glyph: .symbol("wrench.and.screwdriver.fill")) }
        if p("bret") { return Style(color: red, glyph: .symbol("target")) }
        if p("portal") { return Style(color: purple, glyph: .symbol("bolt.fill")) }
        if p("carmeet") { return Style(color: pink, glyph: .symbol("car.2.fill")) }
        if p("waink", "streetart", "mural", "magazine", "bookswap", "playlist", "meditation", "noflusher") { return Style(color: teal, glyph: .symbol("star.fill")) }
        if p("hoop") { return Style(color: orange, glyph: .text("!")) }
        if p("safehouse") { return Style(color: white, glyph: .symbol("house.fill")) }
        if p("bank", "safe", "payday", "watch", "smash", "store", "fence") { return Style(color: green, glyph: .text("$")) }
        if p("gang", "kittylab") { return Style(color: red, glyph: .text("!")) }
        if p("event", "easteregg") { return Style(color: purple, glyph: .text("?")) }
        if p("bridge", "knife", "basejump", "stunt") { return Style(color: orange, glyph: .symbol("arrow.up.right")) }
        if p("race", "drone", "range", "arcade", "fishing", "hunting", "leisure") { return Style(color: blue, glyph: .text("!")) }
        if p("hotel") { return Style(color: blue, glyph: .symbol("bed.double.fill")) }
        if p("civic") { return Style(color: blue, glyph: .text("+")) }
        if p("building", "nature", "other") { return Style(color: white, glyph: .dot) }
        if slug.contains("ammu") { return Style(color: red, glyph: .symbol("scope")) }
        if slug == "shop:atm" { return Style(color: green, glyph: .text("$")) }
        if p("shop:clothes", "shop:tattoo", "shop:hair", "shop:shoe", "clothing") { return Style(color: pink, glyph: .symbol("tshirt.fill")) }
        if slug == "shop:gas-station" { return Style(color: blue, glyph: .symbol("fuelpump.fill")) }
        if slug == "shop:ev-charger" { return Style(color: blue, glyph: .symbol("bolt.car.fill")) }
        if p("shop:car-wash", "shop:mod-shop") { return Style(color: blue, glyph: .symbol("car.fill")) }
        if p("shop:electronics", "shop:phone") { return Style(color: blue, glyph: .symbol("iphone")) }
        if p("food:") { return Style(color: orange, glyph: .symbol("cup.and.saucer.fill")) }
        if p("transport:airport", "transport:helipad") { return Style(color: blue, glyph: .symbol("airplane")) }
        if p("transport:parking") { return Style(color: blue, glyph: .symbol("car.fill")) }
        if p("transport:") { return Style(color: blue, glyph: .symbol("bus.fill")) }
        return Style(color: grey, glyph: .dot)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// radar-style blip: coloured disc, dark outer ring, thin white inner stroke, white glyph (dark on a white disc).
struct BlipView: View {
    var style: Blip.Style
    var size: CGFloat = 26
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x111111))
            Circle().fill(Color(hex: style.color)).padding(size * 0.08)
            Circle().strokeBorder(.white, lineWidth: 1).padding(size * 0.08)
            Group {
                switch style.glyph {
                case .symbol(let n): Image(systemName: n).font(.system(size: size * 0.42, weight: .bold))
                case .text(let t): Text(t).font(.system(size: size * 0.5, weight: .heavy, design: .rounded))
                case .dot: Circle().frame(width: size * 0.22, height: size * 0.22)
                }
            }
            .foregroundStyle(style.color == Blip.white ? Color(hex: 0x111111) : .white)
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct ClusterBlipView: View {
    var count: Int
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x111111))
            Circle().fill(Color.white).padding(2)
            Text(count > 999 ? "\(count / 1000)k+" : "\(count)").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(.black)
        }
        .frame(width: 32, height: 32)
    }
}
