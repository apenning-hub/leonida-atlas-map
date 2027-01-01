import SwiftUI

/// One of the pictures in `fanart/`: decoded off the main thread, it fades up once it's ready.
struct FanartView: View {
    let file: String
    var px = 480
    var fill = false
    @State private var image: CGImage?
    var body: some View {
        let i = image ?? Fanart.shared.cached(file, px: px)
        ZStack {
            if let i { Image(decorative: i, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: fill ? .fill : .fit).transition(.opacity) } else { Color.clear }
        }
        .task(id: file) {
            if let c = Fanart.shared.cached(file, px: px) { image = c; return }
            image = nil
            let i = await Fanart.shared.load(file, px: px)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = i } }
        }
        .accessibilityHidden(true)
    }
}

/// The band on top of a place's card: a sticker of what's there on its kind's flat colour, or the kind's drawing writ large.
struct PictureBand: View {
    let item: MapItem
    var size: CGFloat = 58          // of the drawing
    var margin: CGFloat = 8         // round the sticker
    var body: some View {
        if let f = Fanart.shared.sticker(item.ref) {
            ZStack { Tone.item(item); FanartView(file: f, px: Stickers.pixels).padding(margin) }.clipped().accessibilityHidden(true)
        } else { GlyphBand(tone: Tone.item(item), slug: item.cat, size: size) }
    }
}
