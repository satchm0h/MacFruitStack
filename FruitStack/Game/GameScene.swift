import AppKit
import FruitStackArt
import FruitStackCore
import SpriteKit

/// What the scene reports back to the app.
protocol GameSceneDelegate: AnyObject {
    func sceneHUDChanged()
    func sceneMerged(_ m: MergeEvent)
    func sceneFirstWatermelon()
    func sceneGameOverSequenceFinished()
}

/// Draws the crate and fruit and drives the fixed-step simulation (P-5).
/// Rendering interpolates between the last two physics states so motion is smooth at any refresh rate.
final class GameScene: SKScene {
    weak var sceneDelegate: GameSceneDelegate?
    var audio: AudioManager?
    let input = InputController()

    private(set) var game: Game?
    var running = false {
        didSet {
            lastTime = nil
            isPaused = !running && !gameOverAnimating
        }
    }

    var showGuide = true
    var showSymbols = false { didSet { if showSymbols != oldValue { refreshFruitTextures() } } }
    var reducedMotion = false

    // Layout.
    private(set) var layout = GameLayout.compute(CGSize(width: 1200, height: 860))
    private var backingScale: CGFloat = 2
    private var texturesPPU: CGFloat = 0
    private var pendingTextureWork: DispatchWorkItem?

    // Nodes.
    private let bgNode = SKSpriteNode()
    private let worldNode = SKNode()
    private let crateBack = SKSpriteNode()
    private let crateFront = SKSpriteNode()
    private let lineLayer = SKNode()
    private let fruitLayer = SKNode()
    private let fxLayer = SKNode()
    private let dimNode = SKSpriteNode(color: .white, size: .zero)
    private var dashes: [SKSpriteNode] = []
    private var guideDots: [SKSpriteNode] = []
    private var heldNode: FruitNode?
    private var fruitNodes: [Int: FruitNode] = [:]
    private var ringNode: SKShapeNode?

    // Simulation timing.
    private var lastTime: TimeInterval?
    private var accumulator = 0.0
    private var prev: [Int: (Vec2, Double)] = [:]
    private var clock = 0.0
    private var frameAvg = 1.0 / 60
    private var gameOverAnimating = false
    private var warningTimer = 0.0
    private var lastLandSound = 0.0

    // Particles (pooled; T-9).
    private struct Particle {
        var node: SKSpriteNode
        var vx: CGFloat, vy: CGFloat
        var life: Double, age: Double
        var gravity: CGFloat
        var spin: CGFloat
        var flutter: Bool
        var orient: Bool
    }
    private var particles: [Particle] = []
    private var pool: [SKSpriteNode] = []
    private var shakeTime = 0.0

    private var lastHUD: (Int, Int, Int, Int, [Bool])?

    // MARK: Setup

    override init(size: CGSize) {
        super.init(size: size)
        anchorPoint = .zero
        scaleMode = .resizeFill
        backgroundColor = NSColor(rgb: Palette.paper)
        bgNode.anchorPoint = .zero
        bgNode.zPosition = -100
        addChild(bgNode)
        addChild(worldNode)
        crateBack.anchorPoint = .zero
        crateFront.anchorPoint = .zero
        crateBack.zPosition = 0
        lineLayer.zPosition = 5
        fruitLayer.zPosition = 10
        crateFront.zPosition = 20
        fxLayer.zPosition = 30
        for n in [crateBack, lineLayer, fruitLayer, crateFront, fxLayer] as [SKNode] { worldNode.addChild(n) }
        dimNode.anchorPoint = .zero
        dimNode.zPosition = 50
        dimNode.alpha = 0
        dimNode.color = NSColor(rgb: Palette.paper)
        fruitLayer.addChild(dimNode)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var ppu: CGFloat { layout.ppu }

    /// Scene point for a game-unit position (relative to worldNode).
    @inline(__always) private func pt(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: CGFloat(x) * ppu, y: CGFloat(y) * ppu)
    }

    func apply(layout newLayout: GameLayout, scale: CGFloat) {
        let ppuChanged = abs(newLayout.ppu - layout.ppu) > 0.001 || scale != backingScale
        layout = newLayout
        backingScale = scale
        if size != newLayout.size { size = newLayout.size }
        // Unit origin (0,0) in scene coordinates (bottom-left origin).
        let ox = newLayout.worldRect.minX - GameLayout.worldMinX * ppu
        let oyTop = newLayout.worldRect.maxY + GameLayout.worldMinY * ppu
        worldNode.position = CGPoint(x: ox, y: newLayout.size.height - oyTop)
        bgNode.size = newLayout.size
        let m = SceneArt.CrateMetrics()
        let o = m.outer
        crateBack.position = CGPoint(x: o.minX * ppu, y: o.minY * ppu)
        crateFront.position = crateBack.position
        crateBack.size = CGSize(width: o.width * ppu, height: o.height * ppu)
        crateFront.size = crateBack.size
        dimNode.position = CGPoint(x: 0, y: 0)
        dimNode.size = CGSize(width: 100 * ppu, height: 160 * ppu)
        if ppuChanged || bgNode.texture == nil {
            for n in fruitNodes.values { n.resizeOnly(radiusPoints: radius(n.tier), scale: scale) }
            scheduleTextureRebuild()
        }
        buildDashes()
    }

    private func scheduleTextureRebuild() {
        pendingTextureWork?.cancel()
        let first = bgNode.texture == nil
        let work = DispatchWorkItem { [weak self] in self?.rebuildTextures() }
        pendingTextureWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (first ? 0 : 0.12), execute: work)
    }

    private func rebuildTextures() {
        let s = backingScale
        let W = Int(layout.size.width * s), H = Int(layout.size.height * s)
        guard W > 0, H > 0 else { return }
        ArtCache.shared.purgeTextures()
        let art = ArtCache.shared
        bgNode.texture = SKTexture(cgImage: art.background(width: W, height: H, scale: s))
        crateBack.texture = SKTexture(cgImage: art.crateBack(ppu: ppu * s))
        crateFront.texture = SKTexture(cgImage: art.crateFront(ppu: ppu * s, outline: ArtCache.outlinePoints * s))
        crateBack.blendMode = ThemeManager.shared.crateBackBlend
        crateFront.blendMode = ThemeManager.shared.crateFrontBlend
        texturesPPU = ppu
        refreshFruitTextures()
        buildDashes()
    }

    /// Re-renders everything for a newly activated theme.
    func themeChanged() {
        backgroundColor = NSColor(rgb: Palette.paper)
        dimNode.color = NSColor(rgb: Palette.paper)
        heldNode?.removeFromParent()
        heldNode = nil
        for d in guideDots { d.removeFromParent() }
        guideDots.removeAll()
        rebuildTextures()
        if let game { syncHeld(views: game.fruitViews()) }
    }

    private func refreshFruitTextures() {
        for n in fruitNodes.values { n.configure(radiusPoints: radius(n.tier), scale: backingScale, showSymbol: showSymbols) }
        heldNode?.configure(radiusPoints: radius(heldNode!.tier), scale: backingScale, showSymbol: showSymbols)
    }

    private func radius(_ tier: Int) -> CGFloat {
        CGFloat((game?.config ?? .standard).fruit(tier).radius) * ppu
    }

    private func buildDashes() {
        for d in dashes { d.removeFromParent() }
        dashes.removeAll()
        let line = (game?.config ?? .standard).rules.overflowLine
        let thick = max(2, 0.55 * ppu)
        let tex = ArtCache.shared.texture("dash-\(Int(2.2 * ppu * backingScale))-\(Int(thick * backingScale))") {
            SceneArt.dash(length: 2.2 * ppu * backingScale, thickness: thick * backingScale)
        }
        var x = 1.4
        while x < 99 {
            let d = SKSpriteNode(texture: tex, size: CGSize(width: 2.2 * ppu, height: thick))
            d.position = pt(x + 1.1, line)
            d.colorBlendFactor = 1
            lineLayer.addChild(d)
            dashes.append(d)
            x += 4
        }
        updateLineColor()
    }

    // MARK: Game lifecycle

    func start(game: Game) {
        clearBoard()
        self.game = game
        input.reset()
        prev.removeAll()
        accumulator = 0
        gameOverAnimating = false
        dimNode.alpha = 0
        for v in game.fruitViews() { _ = node(for: v) }
        processEvents(game.drainEvents())
        syncSprites(alpha: 1)
        buildDashes()
        reportHUD(force: true)
    }

    func clearBoard() {
        for n in fruitNodes.values { n.removeFromParent() }
        fruitNodes.removeAll()
        heldNode?.removeFromParent()
        heldNode = nil
        ringNode?.removeFromParent()
        ringNode = nil
        for p in particles { p.node.removeFromParent(); pool.append(p.node) }
        particles.removeAll()
        fxLayer.removeAllChildren()
        for d in guideDots { d.isHidden = true }
        dimNode.alpha = 0
        dimNode.removeAllActions()
        game = nil
    }

    // MARK: Frame loop

    override func update(_ currentTime: TimeInterval) {
        let dt: Double
        if let last = lastTime { dt = min(0.1, max(0, currentTime - last)) } else { dt = 0 }
        lastTime = currentTime
        frameAvg = frameAvg * 0.95 + dt * 0.05
        clock += dt

        if running, let game, game.state == .playing {
            let step = game.dt
            accumulator += dt
            var steps = 0
            while accumulator >= step && steps < 6 {
                for v in game.fruitViews() { prev[v.id] = (v.position, v.angle) }
                game.step(input.makeInput(dt: step))
                processEvents(game.drainEvents())
                accumulator -= step
                steps += 1
                if game.state != .playing { break }
            }
            if steps == 6 { accumulator = 0 }
            reportHUD(force: false)
        }
        let alpha = (game?.state == .playing && running) ? accumulator / (game?.dt ?? 1) : 1
        syncSprites(alpha: alpha)
        updateParticles(dt: dt)
        for n in fruitNodes.values { n.update(dt: dt) }
        updateLineColor()
        updateWarningSound(dt: dt)
        updateShake(dt: dt)
    }

    private func node(for v: FruitView) -> FruitNode {
        if let n = fruitNodes[v.id] { return n }
        let n = FruitNode(tier: v.tier)
        n.configure(radiusPoints: CGFloat(v.radius) * ppu, scale: backingScale, showSymbol: showSymbols)
        n.zPosition = CGFloat(v.tier)
        fruitLayer.addChild(n)
        fruitNodes[v.id] = n
        return n
    }

    private func syncSprites(alpha: Double) {
        guard let game else { return }
        let views = game.fruitViews()
        var alive = Set<Int>()
        for v in views {
            alive.insert(v.id)
            let n = node(for: v)
            var p = v.position, a = v.angle
            if let (pp, pa) = prev[v.id], alpha < 1 {
                p = Vec2.lerp(pp, v.position, alpha)
                a = pa + (v.angle - pa) * alpha
            }
            n.position = pt(p.x, p.y)
            n.angle = CGFloat(a)
        }
        for (id, n) in fruitNodes where !alive.contains(id) {
            n.removeFromParent()
            fruitNodes[id] = nil
            prev[id] = nil
        }
        syncHeld(views: views)
    }

    /// Aim position shown immediately from the pointer for low latency (T-8).
    private var displayAimX: Double {
        guard let game else { return 50 }
        if input.usePointer, let x = input.pointerX { return game.clampAim(x) }
        return game.aimX
    }

    private func syncHeld(views: [FruitView]) {
        guard let game else { return }
        let showHeld = game.state == .playing && game.isHeldReady
        if heldNode?.tier != game.heldTier {
            heldNode?.removeFromParent()
            let n = FruitNode(tier: game.heldTier)
            n.configure(radiusPoints: radius(game.heldTier), scale: backingScale, showSymbol: showSymbols)
            n.zPosition = 40
            fruitLayer.addChild(n)
            heldNode = n
        }
        guard let held = heldNode else { return }
        held.isHidden = !showHeld
        let x = displayAimX
        let y = game.config.rules.heldY + (input.armed ? 0.6 : 0)
        held.position = pt(x, y)

        // Guide line (C-4): dotted line from the held fruit down to where it will land.
        let showLine = showHeld && showGuide
        let r = game.config.fruit(game.heldTier).radius
        var landing = r
        if showLine {
            for v in views {
                let dx = abs(v.position.x - x), sum = v.radius + r
                if dx < sum {
                    let y = v.position.y + (sum * sum - dx * dx).squareRoot()
                    landing = max(landing, y)
                }
            }
        }
        let top = game.config.rules.heldY - r - 1.5
        let bottom = landing - r + 0.6
        let spacing = 3.0
        let count = showLine ? max(0, Int((top - bottom) / spacing)) : 0
        let dotSize = max(3, 0.62 * ppu)
        let tex = ArtCache.shared.texture("dot-\(Int(dotSize * backingScale))") { SceneArt.dot(size: dotSize * backingScale) }
        while guideDots.count < count {
            let d = SKSpriteNode(texture: tex, size: CGSize(width: dotSize, height: dotSize))
            d.colorBlendFactor = 1
            lineLayer.addChild(d)
            guideDots.append(d)
        }
        let col = input.armed ? NSColor(rgb: Palette.accent, alpha: 0.75) : NSColor(rgb: Palette.active.guide)
        for (i, d) in guideDots.enumerated() {
            if i < count {
                d.isHidden = false
                d.texture = tex
                d.size = CGSize(width: dotSize, height: dotSize)
                d.position = pt(x, top - Double(i) * spacing)
                d.color = col
            } else {
                d.isHidden = true
            }
        }
    }

    private func updateLineColor() {
        guard let game else {
            for d in dashes { d.color = NSColor(rgb: Palette.active.line) }
            return
        }
        let warn = game.overflowWarningActive && game.state == .playing
        let col: NSColor
        if warn {
            // Smooth pulse at 1.5 Hz: never flashes more than 3 times a second (X-5).
            let p = 0.5 + 0.5 * sin(clock * 2 * .pi * 1.5)
            let k = 0.55 + 0.45 * game.overflowProgress
            col = NSColor(rgb: Palette.danger, alpha: CGFloat(0.45 + 0.55 * p * k))
        } else {
            col = NSColor(rgb: Palette.active.line)
        }
        for d in dashes { d.color = col; d.yScale = warn ? 1.35 : 1 }
    }

    private func updateWarningSound(dt: Double) {
        guard running, let game, game.state == .playing, game.overflowWarningActive else {
            warningTimer = 0
            return
        }
        warningTimer -= dt
        if warningTimer <= 0 {
            audio?.play("sfx_warning", volume: Float(0.4 + 0.6 * game.overflowProgress), maxConcurrent: 1)
            warningTimer = 0.5
        }
    }

    // MARK: Events

    private func processEvents(_ events: [GameEvent]) {
        for e in events {
            switch e {
            case .heldReady:
                popHeld()
            case .dropped:
                audio?.play("sfx_drop", volume: 0.45, maxConcurrent: 2)
            case let .impact(id, other, strength, normal):
                if !reducedMotion {
                    fruitNodes[id]?.squash(strength: strength, normal: normal)
                    if let o = other { fruitNodes[o]?.squash(strength: strength * 0.6, normal: -normal) }
                }
                if strength > 0.12, clock - lastLandSound > 0.035 {
                    lastLandSound = clock
                    audio?.play("sfx_land", volume: Float(0.15 + 0.85 * strength), maxConcurrent: 3)
                }
            case let .merged(m):
                showMerge(m)
                sceneDelegate?.sceneMerged(m)
            case .firstTopTier:
                celebrateFirstWatermelon()
                sceneDelegate?.sceneFirstWatermelon()
            case .overflowWarning:
                break
            case let .gameOver(_, fruitID):
                beginGameOver(fruitID: fruitID)
            }
        }
    }

    private func popHeld() {
        guard let game else { return }
        if heldNode == nil || heldNode?.tier != game.heldTier { syncHeld(views: game.fruitViews()) }
        guard let held = heldNode else { return }
        held.removeAllActions()
        if reducedMotion {
            held.setScale(1)
            held.alpha = 0
            held.run(.fadeIn(withDuration: 0.12))
        } else {
            held.alpha = 1
            held.setScale(0.35)
            let up = SKAction.scale(to: 1.1, duration: 0.09)
            up.timingMode = .easeOut
            let settle = SKAction.scale(to: 1.0, duration: 0.06)
            settle.timingMode = .easeInEaseOut
            held.run(.sequence([up, settle]))
        }
        audio?.play("sfx_pop", volume: 0.35, maxConcurrent: 1)
    }

    private func showMerge(_ m: MergeEvent) {
        let juice = Palette.active.juice[max(0, min(10, m.tier - 1))]
        let mid = pt(m.position.x, m.position.y)
        // Originals pull together and fade.
        for (p, _) in [(m.positionA, m.removedA), (m.positionB, m.removedB)] {
            let (gt, gs) = ArtCache.shared.fruitTexture(tier: m.tier, radiusPoints: radius(m.tier), scale: backingScale)
            let ghost = SKSpriteNode(texture: gt)
            ghost.size = gs
            ghost.blendMode = ThemeManager.shared.fruitBlend
            ghost.position = pt(p.x, p.y)
            ghost.zPosition = CGFloat(m.tier) - 0.5
            fruitLayer.addChild(ghost)
            let move = SKAction.move(to: mid, duration: 0.09)
            move.timingMode = .easeIn
            ghost.run(.sequence([.group([move, .fadeOut(withDuration: 0.1), .scale(to: 0.85, duration: 0.1)]), .removeFromParent()]))
        }
        // New fruit pops 80% -> 105% -> 100% (0.2 s).
        if let id = m.newID, let v = game?.fruitViews().first(where: { $0.id == id }) {
            let n = node(for: v)
            n.position = mid
            n.removeAllActions()
            if reducedMotion {
                n.setScale(1)
            } else {
                n.setScale(0.8)
                let a = SKAction.scale(to: 1.05, duration: 0.12)
                a.timingMode = .easeOut
                let b = SKAction.scale(to: 1.0, duration: 0.08)
                b.timingMode = .easeInEaseOut
                n.run(.sequence([a, b]))
            }
        }
        // Juice drops in the fruit's color.
        let r = radius(m.tier)
        let budget = frameAvg > 1.0 / 45 ? 0.5 : 1.0 // T-7: shed effects first
        let count = Int(Double(min(12, 6 + m.tier / 2)) * budget)
        let big = m.newTier == nil
        if big {
            burstWatermelons(at: mid)
        } else {
            spray(at: mid, count: count, color: juice, speed: 60 + r * 3, size: max(5, r * 0.32))
        }
        floatScore(m.points, at: CGPoint(x: mid.x, y: mid.y + r * 0.4), chain: m.chain)
        audio?.merge(tier: m.newTier ?? 11, chain: m.chain)
        if big { audio?.play("sfx_watermelon_pair", volume: 1) }
    }

    private func spray(at p: CGPoint, count: Int, color: RGB, speed: CGFloat, size: CGFloat, life: Double = 0.4) {
        let tex = ArtCache.shared.particle(.juice, px: (size * backingScale).rounded())
        for i in 0 ..< count {
            let a = CGFloat(i) / CGFloat(max(1, count)) * 2 * .pi + CGFloat.random(in: -0.3 ... 0.3)
            let sp = speed * CGFloat.random(in: 0.6 ... 1.2) * (reducedMotion ? 0.5 : 1)
            let s = size * CGFloat.random(in: 0.6 ... 1.15)
            emit(tex, at: p, size: CGSize(width: s, height: s), color: NSColor(rgb: color),
                 vx: cos(a) * sp, vy: sin(a) * sp + speed * 0.4, life: life * Double.random(in: 0.85 ... 1.1), gravity: 420, orient: true)
        }
    }

    private func burstWatermelons(at p: CGPoint) {
        let r = radius(11)
        let n = reducedMotion ? 10 : 30
        spray(at: p, count: n / 2, color: Palette.active.juice[10], speed: 140 + r * 2, size: max(7, r * 0.22), life: 0.95)
        spray(at: p, count: n / 2, color: Palette.active.juice[0].mix(Palette.danger, 0.5), speed: 120 + r * 2, size: max(7, r * 0.25), life: 0.95)
        let st = max(5, r * 0.14)
        let tex = ArtCache.shared.particle(.seed, px: (st * backingScale).rounded())
        for _ in 0 ..< (reducedMotion ? 6 : 16) {
            let a = CGFloat.random(in: 0 ... 2 * .pi), sp = CGFloat.random(in: 80 ... 260)
            emit(tex, at: p, size: CGSize(width: st, height: st), color: .white, vx: cos(a) * sp, vy: sin(a) * sp + 120,
                 life: 1.0, gravity: 520, spin: CGFloat.random(in: -10 ... 10), tint: ThemeManager.shared.provides(ThemeAsset.seed) && ThemeManager.shared.tintParticles)
        }
        if !reducedMotion { shakeTime = 0.3 }
    }

    private func celebrateFirstWatermelon() {
        audio?.play("sfx_watermelon", volume: 1)
        guard !reducedMotion else { return }
        let cs: CGFloat = 9
        let tex = ArtCache.shared.particle(.confetti, px: (cs * backingScale).rounded())
        let w = 100 * ppu
        for i in 0 ..< 70 {
            let x = CGFloat.random(in: -10 ... w + 10)
            let y = 150 * ppu + CGFloat.random(in: 0 ... 30 * ppu)
            let col = Palette.confetti[i % Palette.confetti.count]
            emit(tex, at: CGPoint(x: x, y: y), size: CGSize(width: cs, height: cs * 0.55), color: NSColor(rgb: col),
                 vx: CGFloat.random(in: -40 ... 40), vy: CGFloat.random(in: -60 ... 0), life: 1.5, gravity: 120,
                 spin: CGFloat.random(in: -6 ... 6), flutter: true)
        }
    }

    private func emit(_ tex: SKTexture, at p: CGPoint, size: CGSize, color: NSColor, vx: CGFloat, vy: CGFloat,
                      life: Double, gravity: CGFloat, spin: CGFloat = 0, flutter: Bool = false, orient: Bool = false,
                      tint: Bool = ThemeManager.shared.tintParticles) {
        let node = pool.popLast() ?? SKSpriteNode()
        node.texture = tex
        node.size = size
        node.position = p
        node.alpha = 1
        node.zRotation = 0
        node.xScale = 1
        node.yScale = 1
        node.color = color
        node.colorBlendFactor = tint ? 1 : 0
        node.blendMode = ThemeManager.shared.particleBlend
        if node.parent == nil { fxLayer.addChild(node) }
        particles.append(Particle(node: node, vx: vx, vy: vy, life: life, age: 0, gravity: gravity, spin: spin, flutter: flutter, orient: orient))
    }

    private func updateParticles(dt: Double) {
        guard !particles.isEmpty else { return }
        let fdt = CGFloat(dt)
        var i = 0
        while i < particles.count {
            var p = particles[i]
            p.age += dt
            if p.age >= p.life {
                p.node.removeFromParent()
                pool.append(p.node)
                particles.swapAt(i, particles.count - 1)
                particles.removeLast()
                continue
            }
            p.vy -= p.gravity * fdt
            if p.flutter {
                p.vx *= 0.98
                p.vy = max(p.vy, -110)
                p.node.xScale = CGFloat(cos(p.age * 9 + Double(p.spin)))
            }
            p.node.position.x += p.vx * fdt
            p.node.position.y += p.vy * fdt
            if p.orient {
                p.node.zRotation = atan2(p.vy, p.vx) + .pi / 2
            } else {
                p.node.zRotation += p.spin * fdt
            }
            let t = p.age / p.life
            p.node.alpha = CGFloat(1 - t * t)
            particles[i] = p
            i += 1
        }
    }

    private func floatScore(_ points: Int, at p: CGPoint, chain: Int) {
        let text = "+\(points)"
        let fs: CGFloat = 15 + CGFloat(min(points, 66)) * 0.12
        let tex = ArtCache.shared.texture("score-\(text)-\(Int(fs * backingScale))") {
            ScoreText.image(text, size: fs * backingScale)
        }
        let n = SKSpriteNode(texture: tex)
        n.size = CGSize(width: tex.size().width / backingScale, height: tex.size().height / backingScale)
        n.position = p
        n.zPosition = 5
        fxLayer.addChild(n)
        let rise = SKAction.moveBy(x: 0, y: reducedMotion ? 10 : 34, duration: 0.6)
        rise.timingMode = .easeOut
        n.run(.sequence([.group([rise, .sequence([.wait(forDuration: 0.3), .fadeOut(withDuration: 0.3)])]), .removeFromParent()]))
    }

    private func updateShake(dt: Double) {
        guard shakeTime > 0 else { return }
        shakeTime -= dt
        let base = CGPoint(x: layout.worldRect.minX - GameLayout.worldMinX * ppu,
                           y: layout.size.height - (layout.worldRect.maxY + GameLayout.worldMinY * ppu))
        if shakeTime <= 0 {
            worldNode.position = base
        } else {
            let a = CGFloat(shakeTime / 0.3) * 3
            worldNode.position = CGPoint(x: base.x + CGFloat.random(in: -a ... a), y: base.y + CGFloat.random(in: -a ... a))
        }
    }

    // MARK: Game over (R-21, spec 8.7)

    private func beginGameOver(fruitID: Int) {
        gameOverAnimating = true
        isPaused = false
        input.reset()
        heldNode?.isHidden = true
        for d in guideDots { d.isHidden = true }
        audio?.play("sfx_gameover", volume: 0.9)
        syncSprites(alpha: 1)
        if let n = fruitNodes[fruitID] {
            n.zPosition = 60
            let r = radius(n.tier)
            let ring = SKShapeNode(circleOfRadius: r + 4)
            ring.strokeColor = NSColor(rgb: Palette.danger)
            ring.lineWidth = 3
            ring.fillColor = .clear
            ring.position = n.position
            ring.zPosition = 59
            fruitLayer.addChild(ring)
            ringNode = ring
            if !reducedMotion {
                ring.run(.repeatForever(.sequence([.fadeAlpha(to: 0.35, duration: 0.6), .fadeAlpha(to: 1, duration: 0.6)])))
            }
        }
        dimNode.run(.sequence([.fadeAlpha(to: 0.5, duration: 0.8), .run { [weak self] in
            self?.gameOverAnimating = false
            self?.sceneDelegate?.sceneGameOverSequenceFinished()
        }]))
    }

    // MARK: HUD

    private func reportHUD(force: Bool) {
        guard let game else { return }
        let key = (game.score, game.heldTier, game.nextTier, game.largestTier, game.discovered)
        if !force, let l = lastHUD, l.0 == key.0, l.1 == key.1, l.2 == key.2, l.3 == key.3, l.4 == key.4 { return }
        lastHUD = key
        sceneDelegate?.sceneHUDChanged()
    }

    // MARK: Pointer mapping

    /// Converts a scene point to game units.
    func units(fromScene p: CGPoint) -> (x: Double, y: Double) {
        let local = convert(p, to: worldNode)
        return (Double(local.x / ppu), Double(local.y / ppu))
    }

    /// Image of the final pile (S-13).
    func snapshotImage(in view: SKView) -> CGImage? {
        view.texture(from: self)?.cgImage()
    }
}

extension NSColor {
    convenience init(rgb c: RGB, alpha: CGFloat? = nil) {
        self.init(srgbRed: c.r, green: c.g, blue: c.b, alpha: alpha ?? c.a)
    }
}

/// "+N" score text: cream fill with a plum outline, rendered with Core Text.
enum ScoreText {
    static func image(_ text: String, size: CGFloat) -> CGImage {
        let font = Theme.nsBody(size, weight: .black)
        let pad = size * 0.3
        let attr = NSAttributedString(string: text, attributes: [.font: font])
        let b = attr.size()
        let w = Int(b.width + pad * 2), h = Int(b.height + pad * 2)
        return Draw.image(width: w, height: h) { ctx in
            let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ns
            let outline = NSAttributedString(string: text, attributes: [
                .font: font, .strokeColor: NSColor(rgb: Palette.active.titleOutline), .strokeWidth: 22, .foregroundColor: NSColor(rgb: Palette.active.titleOutline),
            ])
            outline.draw(at: NSPoint(x: pad, y: pad))
            let fill = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor(rgb: Palette.active.titleFill)])
            fill.draw(at: NSPoint(x: pad, y: pad))
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}
