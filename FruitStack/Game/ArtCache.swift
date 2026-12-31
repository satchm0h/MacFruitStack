import AppKit
import FruitStackArt
import FruitStackCore
import SpriteKit

/// Renders and caches art at the exact on-screen pixel size, so outlines stay a constant
/// thickness at every fruit size (spec 8.3).
final class ArtCache {
    static let shared = ArtCache()

    /// Outline thickness in points.
    static let outlinePoints: CGFloat = 1.9

    private var cg: [String: CGImage] = [:]
    private var textures: [String: SKTexture] = [:]
    private var images: [String: NSImage] = [:]

    func fruitCG(tier: Int, radiusPoints r: CGFloat, scale: CGFloat, style: FruitStyle = .normal) -> CGImage {
        let rpx = (r * scale).rounded()
        let key = "f\(tier)-\(rpx)-\(scale)-\(style)"
        if let c = cg[key] { return c }
        let img = FruitArt.image(tier: tier, radius: rpx, outline: ArtCache.outlinePoints * scale, style: style)
        cg[key] = img
        return img
    }

    func fruitTexture(tier: Int, radiusPoints r: CGFloat, scale: CGFloat) -> SKTexture {
        let key = "t\(tier)-\((r * scale).rounded())"
        if let t = textures[key] { return t }
        let t = SKTexture(cgImage: fruitCG(tier: tier, radiusPoints: r, scale: scale))
        t.filteringMode = .linear
        textures[key] = t
        return t
    }

    /// Sprite size in points for a fruit texture of radius r.
    static func fruitSpriteSize(radiusPoints r: CGFloat, scale: CGFloat) -> CGSize {
        let px = FruitArt.canvasSize(radius: (r * scale).rounded())
        return CGSize(width: px / scale, height: px / scale)
    }

    func symbolTexture(tier: Int, sizePoints s: CGFloat, scale: CGFloat) -> SKTexture {
        let key = "s\(tier)-\((s * scale).rounded())"
        if let t = textures[key] { return t }
        let t = SKTexture(cgImage: SymbolArt.badge(tier: tier, size: s * scale, outline: 1.4 * scale))
        textures[key] = t
        return t
    }

    func texture(_ key: String, _ make: () -> CGImage) -> SKTexture {
        if let t = textures[key] { return t }
        let t = SKTexture(cgImage: make())
        textures[key] = t
        return t
    }

    /// NSImage for SwiftUI (point size = diameter * 1.7 / 2 ...).
    func fruitImage(tier: Int, radiusPoints r: CGFloat, scale: CGFloat = 2, style: FruitStyle = .normal) -> NSImage {
        let key = "n\(tier)-\(r)-\(scale)-\(style)"
        if let i = images[key] { return i }
        let c = fruitCG(tier: tier, radiusPoints: r, scale: scale, style: style)
        let img = NSImage(cgImage: c, size: NSSize(width: CGFloat(c.width) / scale, height: CGFloat(c.height) / scale))
        images[key] = img
        return img
    }

    func symbolImage(tier: Int, size: CGFloat, scale: CGFloat = 2) -> NSImage {
        let key = "ns\(tier)-\(size)"
        if let i = images[key] { return i }
        let c = SymbolArt.image(tier: tier, size: size * scale)
        let img = NSImage(cgImage: c, size: NSSize(width: size, height: size))
        images[key] = img
        return img
    }

    func image(_ key: String, size: NSSize, _ make: () -> CGImage) -> NSImage {
        if let i = images[key] { return i }
        let img = NSImage(cgImage: make(), size: size)
        images[key] = img
        return img
    }

    /// Drop cached scene-sized textures (on resize). Small fruit images are kept.
    func purgeTextures() {
        textures.removeAll()
        if cg.count > 300 { cg.removeAll() }
    }
}
