import FruitStackCore
import SpriteKit

/// One fruit on screen. Hierarchy keeps squash (along the impact normal), the fruit's
/// rotation and an upright symbol badge independent. Animation is visual only.
final class FruitNode: SKNode {
    let tier: Int
    private let squashNode = SKNode()
    private let unsquashNode = SKNode()
    let art = SKSpriteNode()
    private let symbol = SKSpriteNode()

    private var squashTime = 1.0
    private var squashAmount = 0.0
    private static let squashDuration = 0.12

    init(tier: Int) {
        self.tier = tier
        super.init()
        addChild(squashNode)
        squashNode.addChild(unsquashNode)
        unsquashNode.addChild(art)
        addChild(symbol)
        symbol.zPosition = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var lastRadius: CGFloat = 1

    func configure(radiusPoints r: CGFloat, scale: CGFloat, showSymbol: Bool) {
        lastRadius = r
        let (tex, size) = ArtCache.shared.fruitTexture(tier: tier, radiusPoints: r, scale: scale)
        art.texture = tex
        art.size = size
        art.blendMode = ThemeManager.shared.fruitBlend
        let s = min(26, max(11, r * 0.95)).rounded()
        symbol.isHidden = !showSymbol
        if showSymbol {
            symbol.texture = ArtCache.shared.symbolTexture(tier: tier, sizePoints: s, scale: scale)
            symbol.size = CGSize(width: s, height: s)
        }
    }

    /// Stretch existing textures while new ones are rendered during live resize.
    func resizeOnly(radiusPoints r: CGFloat, scale: CGFloat) {
        // Keep the current texture's aspect; new textures arrive after the resize settles.
        guard let t = art.texture else { return }
        let ts = t.size()
        let old = art.size
        if old.width > 0 { art.size = CGSize(width: old.width * r / max(0.001, lastRadius), height: old.height * r / max(0.001, lastRadius)) } else { art.size = ts }
        lastRadius = r
    }

    var angle: CGFloat {
        get { art.zRotation }
        set { art.zRotation = newValue }
    }

    /// Landing squash scaled to impact strength (spec 8.7).
    func squash(strength: Double, normal: Vec2) {
        let a = min(0.16, strength * 0.22)
        guard a > 0.025, a >= squashAmount * (1 - squashTime / FruitNode.squashDuration) else { return }
        squashAmount = a
        squashTime = 0
        let ang = CGFloat(atan2(normal.y, normal.x))
        squashNode.zRotation = ang
        unsquashNode.zRotation = -ang
    }

    func update(dt: Double) {
        guard squashTime < FruitNode.squashDuration else { return }
        squashTime += dt
        let t = min(1, squashTime / FruitNode.squashDuration)
        let s = squashAmount * sin(.pi * t) * (1 - 0.3 * t)
        squashNode.xScale = CGFloat(1 - s)
        squashNode.yScale = CGFloat(1 + s * 0.6)
        if t >= 1 {
            squashNode.xScale = 1
            squashNode.yScale = 1
            squashAmount = 0
        }
    }
}
