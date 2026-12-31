import AppKit
import FruitStackArt
import FruitStackCore
import SpriteKit

/// Renders and caches every graphic at its exact on-screen pixel size. Each request asks the
/// active theme first and falls back to the built-in procedural art (spec 8.3 outlines stay a
/// constant thickness because built-in art is redrawn per size).
final class ArtCache {
    static let shared = ArtCache()

    /// Outline thickness in points.
    static let outlinePoints: CGFloat = 1.9

    private var cg: [String: CGImage] = [:]
    private var textures: [String: SKTexture] = [:]
    private var images: [String: NSImage] = [:]
    private var themeGeneration = -1

    private var themes: ThemeManager { ThemeManager.shared }

    /// Drops everything when the theme changes.
    private func checkTheme() {
        if themeGeneration != themes.generation {
            themeGeneration = themes.generation
            cg.removeAll()
            textures.removeAll()
            images.removeAll()
        }
    }

    // MARK: Fruit

    /// Fruit image with collision radius `r` points. Its pixel size depends on the theme art.
    func fruitCG(tier: Int, radiusPoints r: CGFloat, scale: CGFloat, style: FruitStyle = .normal) -> CGImage {
        checkTheme()
        let rpx = (r * scale).rounded()
        let key = "f\(tier)-\(rpx)-\(scale)-\(style)"
        if let c = cg[key] { return c }
        let img = themes.fruitImage(tier: tier, radius: rpx, style: style)
            ?? FruitArt.image(tier: tier, radius: rpx, outline: ArtCache.outlinePoints * scale, style: style)
        cg[key] = img
        return img
    }

    /// Texture plus its sprite size in points.
    func fruitTexture(tier: Int, radiusPoints r: CGFloat, scale: CGFloat) -> (SKTexture, CGSize) {
        checkTheme()
        let img = fruitCG(tier: tier, radiusPoints: r, scale: scale)
        let size = CGSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)
        let key = "t\(tier)-\((r * scale).rounded())"
        if let t = textures[key] { return (t, size) }
        let t = SKTexture(cgImage: img)
        t.filteringMode = .linear
        textures[key] = t
        return (t, size)
    }

    func fruitSpriteSize(tier: Int, radiusPoints r: CGFloat, scale: CGFloat) -> CGSize {
        let img = fruitCG(tier: tier, radiusPoints: r, scale: scale)
        return CGSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)
    }

    // MARK: Symbols

    func symbolTexture(tier: Int, sizePoints s: CGFloat, scale: CGFloat) -> SKTexture {
        checkTheme()
        let px = Int((s * scale).rounded())
        let key = "s\(tier)-\(px)"
        if let t = textures[key] { return t }
        let img = themes.image(ThemeAsset.symbol(tier), width: px, height: px, fit: .aspectFit)
            ?? SymbolArt.badge(tier: tier, size: CGFloat(px), outline: 1.4 * scale)
        let t = SKTexture(cgImage: img)
        textures[key] = t
        return t
    }

    // MARK: Scene

    func background(width: Int, height: Int, scale: CGFloat) -> CGImage {
        themes.image(ThemeAsset.background, width: width, height: height, fit: .aspectFill)
            ?? SceneArt.background(width: width, height: height, scale: scale)
    }

    /// Crate images map onto `SceneArt.CrateMetrics().outer` (see the theme README).
    func crateBack(ppu: CGFloat) -> CGImage {
        let o = SceneArt.CrateMetrics().outer
        return themes.image(ThemeAsset.crateBack, width: Int(o.width * ppu), height: Int(o.height * ppu), fit: .stretch)
            ?? SceneArt.crateBack(ppu: ppu)
    }

    func crateFront(ppu: CGFloat, outline: CGFloat) -> CGImage {
        let o = SceneArt.CrateMetrics().outer
        return themes.image(ThemeAsset.crateFront, width: Int(o.width * ppu), height: Int(o.height * ppu), fit: .stretch)
            ?? SceneArt.crateFront(ppu: ppu, outline: outline)
    }

    enum Particle { case juice, seed, confetti }

    /// Particle texture `px` pixels wide. Built-in particles are white for tinting.
    func particle(_ kind: Particle, px: CGFloat) -> SKTexture {
        checkTheme()
        let key = "p\(kind)-\(Int(px))"
        if let t = textures[key] { return t }
        let w = Int(px.rounded(.up))
        let img: CGImage
        switch kind {
        case .juice:
            img = themes.image(ThemeAsset.juice, width: w, height: w, fit: .aspectFit) ?? SceneArt.juiceDrop(size: px)
        case .seed:
            img = themes.image(ThemeAsset.seed, width: w, height: w, fit: .aspectFit) ?? SceneArt.seed(size: px)
        case .confetti:
            img = themes.image(ThemeAsset.confetti, width: w, height: Int((px * 0.55).rounded(.up)), fit: .aspectFit)
                ?? SceneArt.confetti(size: px)
        }
        let t = SKTexture(cgImage: img)
        textures[key] = t
        return t
    }

    func texture(_ key: String, _ make: () -> CGImage) -> SKTexture {
        checkTheme()
        if let t = textures[key] { return t }
        let t = SKTexture(cgImage: make())
        textures[key] = t
        return t
    }

    // MARK: SwiftUI images

    func fruitImage(tier: Int, radiusPoints r: CGFloat, scale: CGFloat = 2, style: FruitStyle = .normal) -> NSImage {
        checkTheme()
        let key = "n\(tier)-\(r)-\(scale)-\(style)"
        if let i = images[key] { return i }
        let c = fruitCG(tier: tier, radiusPoints: r, scale: scale, style: style)
        let img = NSImage(cgImage: c, size: NSSize(width: CGFloat(c.width) / scale, height: CGFloat(c.height) / scale))
        images[key] = img
        return img
    }

    func symbolImage(tier: Int, size: CGFloat, scale: CGFloat = 2) -> NSImage {
        checkTheme()
        let key = "ns\(tier)-\(size)"
        if let i = images[key] { return i }
        let c = SymbolArt.image(tier: tier, size: size * scale)
        let img = NSImage(cgImage: c, size: NSSize(width: size, height: size))
        images[key] = img
        return img
    }

    /// Tileable card texture for SwiftUI panels.
    var paperTile: NSImage {
        checkTheme()
        if let i = images["paper"] { return i }
        let c = themes.image(ThemeAsset.paper, width: 256, height: 256, fit: .stretch) ?? SceneArt.paperTile(size: 256, scale: 2)
        let img = NSImage(cgImage: c, size: NSSize(width: 128, height: 128))
        images["paper"] = img
        return img
    }

    func image(_ key: String, size: NSSize, _ make: () -> CGImage) -> NSImage {
        checkTheme()
        if let i = images[key] { return i }
        let img = NSImage(cgImage: make(), size: size)
        images[key] = img
        return img
    }

    /// Drop cached scene-sized textures (on resize). Small UI images are kept.
    func purgeTextures() {
        checkTheme()
        textures.removeAll()
        if cg.count > 300 { cg.removeAll() }
    }
}
