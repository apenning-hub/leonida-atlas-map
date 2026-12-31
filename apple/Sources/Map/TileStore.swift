import Foundation
import CoreGraphics
import IOSurface
#if os(iOS)
import UIKit
#endif

/// Loads map squares (the bundled pictures, with the district borders drawn over them) off the main thread and
/// keeps them, so a square is only ever decoded once while there's memory for it. Squares are decoded straight into
/// memory the GPU reads.
@MainActor
final class TileStore {
    static let minZ = 2
    /// The deepest pictures of the style in use (game map 5, our drawn map 6); closer than that is the same picture, enlarged.
    var maxZ: Int { imagery.zmax }
    var style: MapStyle { imagery.style }
    private(set) var theme: MapTheme
    /// Bumped whenever everything drawn so far is out of date (new theme, new outlines).
    private(set) var generation = 0
    private(set) var backdrop: [TileKey] = []      // always on the map
    private var warming: Set<TileKey> = []
    var onLoad: (TileKey) -> Void = { _ in }
    private var overlay: MapOverlay?
    private var imagery = TileImagery.bundled
    private var images: [TileKey: IOSurface] = [:]
    private var lastUsed: [TileKey: Int] = [:]
    private var clock = 0
    private var jobs: [TileKey: Operation] = [:]
    private let queue = OperationQueue()
    #if os(macOS)
    private let limit = 180     // squares kept, 4 MB each
    static let warmZ = 3        // whole island kept loaded up to this detail
    #else
    private let limit = UIDevice.current.userInterfaceIdiom == .pad ? 72 : 48
    static let warmZ = 2
    #endif
    /// How many squares the map may ask for at once, besides the backdrop.
    var room: Int { limit - backdrop.count - 4 }
    private var wanted: Set<TileKey> = []
    /// Where the map can be looked at.
    static let area = GameWorld.island.insetBy(dx: -4000, dy: -3000)
    nonisolated private static let pixels = 1024

    init(theme: MapTheme) {
        self.theme = theme
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        for z in Self.minZ...Self.warmZ {
            let n = 1 << z
            for y in 0..<n { for x in 0..<n where TileKey(z: z, x: x, y: y).rect.intersects(Self.area) { backdrop.append(TileKey(z: z, x: x, y: y)) } }
        }
        Task { [weak self] in
            let m = await Task.detached(priority: .userInitiated) { MapOverlay.shared }.value
            self?.ready(m)
        }
        #if os(iOS)
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.trim(to: 16) }
        }
        #endif
    }

    func isAvailable(_ k: TileKey) -> Bool { k.z >= Self.minZ && k.z <= maxZ && k.rect.intersects(Self.area) }

    private func ready(_ m: MapOverlay?) {
        overlay = m
        warmBackdrop()
    }
    private func warmBackdrop() {
        for k in backdrop where images[k] == nil { warming.insert(k); load(k, k.z == Self.minZ ? .veryHigh : .high) }
    }

    func setTheme(_ t: MapTheme) {
        guard t != theme else { return }
        theme = t
        invalidate()
    }
    /// Game map or our drawn map: every square is loaded again from the other set of pictures.
    func setStyle(_ s: MapStyle) {
        let i = TileImagery.bundled(s)
        guard i !== imagery else { return }
        imagery = i
        invalidate()
    }
    /// The "Area outlines" setting: redraw every square when it changes.
    func setShowOutlines(_ on: Bool) {
        if overlay?.setShowOutlines(on) == true { invalidate() }
    }
    func setDistricts(_ s: [DistrictSection]) {
        guard let overlay else { pendingDistricts = s; return }
        overlay.setDistricts(s); invalidate()
    }
    private var pendingDistricts: [DistrictSection]?

    private func invalidate() {
        generation += 1
        for (_, op) in jobs { op.cancel() }
        jobs = [:]; images = [:]; lastUsed = [:]; warming = []
        if overlay != nil { warmBackdrop() }
        onLoad(TileKey(z: 0, x: 0, y: 0))
    }

    func image(_ k: TileKey) -> IOSurface? {
        guard let i = images[k] else { return nil }
        clock += 1; lastUsed[k] = clock
        return i
    }

    /// Load what's wanted (nearest first) and drop queued work that has scrolled out of view.
    func want(_ keys: [TileKey]) {
        guard overlay != nil else { return }
        let set = Set(keys)
        wanted = set
        for (k, op) in jobs where !set.contains(k) && !warming.contains(k) && !op.isExecuting { op.cancel(); jobs[k] = nil }
        for k in keys where images[k] == nil && jobs[k] == nil { load(k, .normal) }
    }

    private func load(_ k: TileKey, _ priority: Operation.QueuePriority) {
        guard let overlay else { return }
        if let p = pendingDistricts { pendingDistricts = nil; overlay.setDistricts(p) }
        let op = BlockOperation(), theme = theme, gen = generation, imagery = imagery
        op.queuePriority = priority
        op.addExecutionBlock { [weak self, weak op] in
            if op?.isCancelled != false { return }
            let t = CFAbsoluteTimeGetCurrent()
            let img = Self.draw(k, overlay, imagery, theme)
            MapStats.tile("\(k.z)/\(k.x)/\(k.y)", CFAbsoluteTimeGetCurrent() - t)
            DispatchQueue.main.async { MainActor.assumeIsolated { if self?.generation == gen { self?.finished(k, img) } } }
        }
        jobs[k] = op
        queue.addOperation(op)
    }

    private func finished(_ k: TileKey, _ img: IOSurface?) {
        jobs[k] = nil; warming.remove(k)
        guard let img else { return }
        clock += 1; lastUsed[k] = clock
        images[k] = img
        if images.count > limit { trim(to: limit - 8) }
        onLoad(k)
    }

    private func trim(to n: Int) {
        for k in TilePlan.evict(lastUsed, downTo: n, warmZ: Self.warmZ, wanted: wanted) { images[k] = nil; lastUsed[k] = nil }
    }

    // MARK: drawing

    nonisolated private static let seaLock = NSLock()
    nonisolated(unsafe) private static var seas: [String: IOSurface] = [:]      // by style and theme

    nonisolated private static func surface() -> IOSurface? {
        IOSurface(properties: [.width: pixels, .height: pixels, .bytesPerElement: 4, .pixelFormat: 0x42475241 as UInt32 /* BGRA */])
    }
    nonisolated private static func context(_ s: IOSurface) -> CGContext? {
        CGContext(data: s.baseAddress, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    /// Decoded straight into memory the GPU reads, so showing it costs the main thread nothing. Open sea with nothing on it shares one square.
    nonisolated private static func draw(_ k: TileKey, _ overlay: MapOverlay, _ imagery: TileImagery, _ theme: MapTheme) -> IOSurface? {
        let empty = !imagery.has(k, theme) && !overlay.hasContent(k.rect, zoom: k.z), look = "\(imagery.style.rawValue)-\(theme.rawValue)"
        if empty { seaLock.lock(); defer { seaLock.unlock() }; if let s = seas[look] { return s } }
        guard let s = surface() else { return nil }
        IOSurfaceSetValue(s, kIOSurfaceColorSpace, CGColorSpace.sRGB)
        s.lock(options: [], seed: nil)
        defer { s.unlock(options: [], seed: nil) }
        guard let ctx = context(s) else { return nil }
        imagery.compose(k, theme, overlay: overlay, into: ctx, size: pixels)
        if empty { seaLock.lock(); seas[look] = s; seaLock.unlock() }
        return s
    }
}
