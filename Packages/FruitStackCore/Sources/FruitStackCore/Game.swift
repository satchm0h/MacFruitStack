import Foundation

public enum GameState: String, Codable, Sendable {
    case playing
    case over
}

public enum GameOverReason: String, Codable, Sendable {
    case overflow
    case escaped
}

/// Rules-side data for a fruit. Kinematic state lives in the physics world.
public struct Fruit: Codable, Equatable, Sendable {
    public var id: Int
    public var tier: Int
    public var hasTouched: Bool = false
    public var mergeDelay: Double = 0
    public var timeOverLine: Double = 0
    public var age: Double = 0
    /// 0 for dropped fruit; n for the n-th merge of a chain.
    public var chainDepth: Int = 0
}

/// Read-only view of a fruit for display.
public struct FruitView: Sendable {
    public var id: Int
    public var tier: Int
    public var position: Vec2
    public var angle: Double
    public var radius: Double
    public var isAwake: Bool
    public var timeOverLine: Double
}

public struct MergeEvent: Sendable {
    public var removedA: Int
    public var removedB: Int
    public var positionA: Vec2
    public var positionB: Vec2
    /// Tier of the two fruits that merged.
    public var tier: Int
    /// nil when two top-tier fruits vanish.
    public var newID: Int?
    public var newTier: Int?
    public var position: Vec2
    public var points: Int
    /// 1 = a plain merge; 2+ = later links of a chain reaction.
    public var chain: Int
}

public enum GameEvent: Sendable {
    case heldReady(tier: Int)
    case dropped(id: Int, tier: Int, position: Vec2)
    /// strength is normalized 0...1.
    case impact(id: Int, otherID: Int?, strength: Double, normal: Vec2)
    case merged(MergeEvent)
    case firstTopTier(id: Int)
    case overflowWarning(active: Bool)
    case gameOver(reason: GameOverReason, fruitID: Int)
}

/// Per-step player input (spec 5). Aim is absolute (pointing) and/or relative (directional).
public struct GameInput: Sendable {
    public var aimX: Double?
    public var aimDelta: Double
    public var drop: Bool

    public init(aimX: Double? = nil, aimDelta: Double = 0, drop: Bool = false) {
        self.aimX = aimX
        self.aimDelta = aimDelta
        self.drop = drop
    }

    public static let none = GameInput()
}

/// The complete rules engine. Runs headless (T-2): no display, audio or input dependencies.
public final class Game {
    public let config: GameConfig
    public let world: PhysicsWorld
    public let seed: UInt64

    public private(set) var state: GameState = .playing
    public private(set) var score: Int = 0
    public private(set) var heldTier: Int
    public private(set) var nextTier: Int
    public private(set) var aimX: Double
    public private(set) var dropCooldown: Double = 0
    public private(set) var dropBuffered = false
    public private(set) var fruits: [Fruit] = []
    public private(set) var largestTier: Int = 0
    public private(set) var mergeCount: Int = 0
    public private(set) var topTierMade: Int = 0
    public private(set) var topTierPairsCleared: Int = 0
    public private(set) var longestChain: Int = 0
    public private(set) var elapsed: Double = 0
    public private(set) var discovered: [Bool]
    public private(set) var overflowWarningActive = false
    public private(set) var gameOverReason: GameOverReason?
    public private(set) var responsibleFruitID: Int?
    public private(set) var random: RandomSource
    public private(set) var stepCount: Int = 0

    private var nextID = 1
    private var fruitIndex: [Int: Int] = [:]
    private var pendingEvents: [GameEvent] = []

    public init(config: GameConfig = .standard, seed: UInt64) {
        self.config = config
        self.seed = seed
        world = PhysicsWorld(config: config.physics, width: config.rules.containerWidth,
                             wallHeight: config.rules.wallHeight)
        world.groupTouchTolerance = config.rules.touchTolerance
        random = RandomSource(seed: seed)
        discovered = Array(repeating: false, count: config.maxTier)
        heldTier = 1
        nextTier = 1
        aimX = config.rules.containerWidth / 2
        heldTier = rollDrop()
        nextTier = rollDrop()
        markDiscovered(heldTier)
        pendingEvents.append(.heldReady(tier: heldTier))
    }

    // MARK: Public API

    public var isHeldReady: Bool { state == .playing && dropCooldown <= 0 }
    public var dt: Double { config.physics.timeStep }

    /// Fraction 0...1 of the overflow timer for the fruit closest to ending the game.
    public var overflowProgress: Double {
        let t = fruits.reduce(0) { max($0, $1.timeOverLine) }
        return min(1, t / config.rules.overflowTime)
    }

    public func drainEvents() -> [GameEvent] {
        defer { pendingEvents.removeAll(keepingCapacity: true) }
        return pendingEvents
    }

    public func fruitViews() -> [FruitView] {
        fruits.compactMap { f in
            guard let b = world.body(f.id) else { return nil }
            return FruitView(id: f.id, tier: f.tier, position: b.position, angle: b.angle,
                             radius: b.radius, isAwake: b.isAwake, timeOverLine: f.timeOverLine)
        }
    }

    public func fruit(_ id: Int) -> Fruit? {
        fruitIndex[id].map { fruits[$0] }
    }

    /// Clamps an aim position so the held fruit stays fully inside the walls (R-4).
    public func clampAim(_ x: Double, tier: Int? = nil) -> Double {
        let r = config.fruit(tier ?? heldTier).radius
        return min(max(x, r), config.rules.containerWidth - r)
    }

    /// Advances one fixed step in the order of spec 11.3.
    public func step(_ input: GameInput = .none) {
        guard state == .playing else { return }
        let dt = self.dt
        stepCount += 1
        elapsed += dt

        // 1. Player input.
        if let x = input.aimX { aimX = x }
        aimX = clampAim(aimX + input.aimDelta)
        if input.drop {
            if dropCooldown <= 0 {
                performDrop()
            } else if dropCooldown <= config.rules.inputBuffer {
                dropBuffered = true
            }
        }

        // 2. Physics.
        world.step()
        for imp in world.impacts {
            let strength = min(1, imp.speed / 250)
            pendingEvents.append(.impact(id: imp.bodyA, otherID: imp.bodyB, strength: strength, normal: imp.normal))
        }
        for i in fruits.indices where !fruits[i].hasTouched {
            if world.isTouching(fruits[i].id) { fruits[i].hasTouched = true }
        }

        // 3-5. Merges.
        resolveMerges()

        // 6. Overflow and escape.
        checkEnd(dt: dt)

        // 7. Timers.
        for i in fruits.indices {
            fruits[i].age += dt
            if fruits[i].mergeDelay > 0 { fruits[i].mergeDelay = max(0, fruits[i].mergeDelay - dt) }
        }
        if state == .playing, dropCooldown > 0 {
            dropCooldown -= dt
            if dropCooldown <= 1e-9 {
                dropCooldown = 0
                aimX = clampAim(aimX)
                pendingEvents.append(.heldReady(tier: heldTier))
                // C-5: a drop pressed shortly before the fruit was ready is applied now.
                if dropBuffered { performDrop() }
            }
        }
        // 8. Events are drained by the caller.
    }

    // MARK: Spawning

    /// Creates a fruit directly (used by merges, tests and save loading).
    @discardableResult
    public func spawnFruit(tier: Int, at position: Vec2, velocity: Vec2 = .zero,
                           angle: Double = 0, angularVelocity: Double = 0,
                           hasTouched: Bool = false, id: Int? = nil) -> Int {
        let type = config.fruit(tier)
        let fid = id ?? nextID
        nextID = max(nextID, fid + 1)
        world.addBody(id: fid, position: position, radius: type.radius, density: type.density,
                      velocity: velocity, angle: angle, angularVelocity: angularVelocity, group: tier)
        fruitIndex[fid] = fruits.count
        fruits.append(Fruit(id: fid, tier: tier, hasTouched: hasTouched))
        largestTier = max(largestTier, tier)
        markDiscovered(tier)
        return fid
    }

    private func removeFruit(_ id: Int) {
        guard let idx = fruitIndex[id] else { return }
        world.removeBody(id: id)
        fruits.remove(at: idx)
        fruitIndex.removeAll(keepingCapacity: true)
        for (i, f) in fruits.enumerated() { fruitIndex[f.id] = i }
    }

    private func markDiscovered(_ tier: Int) {
        if tier >= 1, tier <= discovered.count { discovered[tier - 1] = true }
    }

    private func rollDrop() -> Int {
        let weights = config.fruits.map { $0.canDrop ? $0.dropWeight : 0 }
        return random.weightedIndex(weights) + 1
    }

    /// Exposed for distribution testing (acceptance test 1).
    public func rollDropForTesting() -> Int { rollDrop() }

    private func performDrop() {
        let tier = heldTier
        let x = clampAim(aimX, tier: tier)
        let pos = Vec2(x, config.rules.heldY)
        let id = spawnFruit(tier: tier, at: pos)
        pendingEvents.append(.dropped(id: id, tier: tier, position: pos))
        heldTier = nextTier
        nextTier = rollDrop()
        markDiscovered(heldTier)
        dropCooldown = config.rules.dropCooldown
        dropBuffered = false
    }

    // MARK: Merging

    private func resolveMerges() {
        let tol = config.rules.touchTolerance
        var candidates: [(a: Int, b: Int, depth: Double)] = []
        // Pairs touching now, plus matching pairs that touched mid-step and may have been
        // pushed apart before the step ended (R-8: no minimum contact time).
        var pairs = world.touchingPairs(tolerance: tol)
        var seen = Set(pairs.map { PairKey(a: $0.a, b: $0.b) })
        for p in world.groupTouchesThisStep() where !seen.contains(PairKey(a: p.a, b: p.b)) {
            seen.insert(PairKey(a: p.a, b: p.b))
            pairs.append(p)
        }
        for p in pairs {
            guard let ia = fruitIndex[p.a], let ib = fruitIndex[p.b] else { continue }
            let fa = fruits[ia], fb = fruits[ib]
            guard fa.tier == fb.tier, fa.mergeDelay <= 0, fb.mergeDelay <= 0 else { continue }
            candidates.append((p.a, p.b, p.depth))
        }
        guard !candidates.isEmpty else { return }
        // R-11: deepest overlap first; ties go to the pair containing the oldest fruit (lowest id).
        candidates.sort { l, r in
            if l.depth != r.depth { return l.depth > r.depth }
            if l.a != r.a { return l.a < r.a }
            return l.b < r.b
        }
        var used = Set<Int>()
        var chosen: [(Int, Int)] = []
        for c in candidates where !used.contains(c.a) && !used.contains(c.b) {
            used.insert(c.a)
            used.insert(c.b)
            chosen.append((c.a, c.b))
        }
        for (a, b) in chosen { merge(a, b) }
    }

    private func merge(_ idA: Int, _ idB: Int) {
        guard let fa = fruit(idA), let fb = fruit(idB),
              let ba = world.body(idA), let bb = world.body(idB) else { return }
        let tier = fa.tier
        let points = config.fruit(tier).points
        let window = config.rules.chainWindow
        let parentChain = max(fa.age < window ? fa.chainDepth : 0, fb.age < window ? fb.chainDepth : 0)
        let chain = parentChain + 1
        longestChain = max(longestChain, chain)
        mergeCount += 1
        score += points

        let mid = (ba.position + bb.position) * 0.5
        let totalMass = ba.mass + bb.mass
        let vel = (ba.velocity * ba.mass + bb.velocity * bb.mass) / totalMass
        removeFruit(idA)
        removeFruit(idB)

        var event = MergeEvent(removedA: idA, removedB: idB, positionA: ba.position, positionB: bb.position,
                               tier: tier, newID: nil, newTier: nil, position: mid, points: points, chain: chain)

        if tier < config.maxTier {
            let newTier = tier + 1
            let r = config.fruit(newTier).radius
            // R-14: keep the new fruit inside the walls and floor.
            let w = config.rules.containerWidth
            let pos = Vec2(min(max(mid.x, r), w - r), max(mid.y, r))
            let id = spawnFruit(tier: newTier, at: pos, velocity: vel, hasTouched: true)
            if let i = fruitIndex[id] {
                fruits[i].mergeDelay = config.rules.mergeDelay
                fruits[i].chainDepth = chain
                fruits[i].timeOverLine = max(fa.timeOverLine, fb.timeOverLine)
            }
            event.newID = id
            event.newTier = newTier
            event.position = pos
            pushNeighbors(of: pos, radius: r, excluding: id)
            if newTier == config.maxTier {
                topTierMade += 1
                if topTierMade == 1 { pendingEvents.append(.firstTopTier(id: id)) }
            }
        } else {
            // R-13: two top-tier fruits vanish.
            topTierPairsCleared += 1
            pushNeighbors(of: mid, radius: config.fruit(tier).radius, excluding: nil)
        }
        pendingEvents.append(.merged(event))
    }

    /// Small outward nudge for fruit around a merge; makes merges feel alive.
    private func pushNeighbors(of point: Vec2, radius: Double, excluding: Int?) {
        let push = config.physics.mergePush
        world.wakeNeighbors(of: point, radius: radius + 2)
        guard push > 0 else { return }
        for id in world.bodies(near: point, radius: radius, distance: 1.0) where id != excluding {
            guard let b = world.body(id) else { continue }
            let d = b.position - point
            let len = d.length
            guard len > 1e-6 else { continue }
            world.applyVelocityChange(id, d / len * push)
        }
    }

    // MARK: End conditions

    private func checkEnd(dt: Double) {
        let line = config.rules.overflowLine
        let w = config.rules.containerWidth
        var warning = false
        var overflowID: Int?
        var escapedID: Int?
        for i in fruits.indices {
            let f = fruits[i]
            guard let b = world.body(f.id) else { continue }
            if b.position.x < 0 || b.position.x > w || b.position.y < -b.radius * 2 {
                escapedID = escapedID ?? f.id
            }
            if f.hasTouched, b.position.y + b.radius > line {
                fruits[i].timeOverLine += dt
                warning = true
                if fruits[i].timeOverLine >= config.rules.overflowTime - 1e-9 {
                    if overflowID == nil || fruits[i].timeOverLine > (fruit(overflowID!)?.timeOverLine ?? 0) {
                        overflowID = f.id
                    }
                }
            } else {
                fruits[i].timeOverLine = 0
            }
        }
        if warning != overflowWarningActive {
            overflowWarningActive = warning
            pendingEvents.append(.overflowWarning(active: warning))
        }
        if let id = escapedID {
            endGame(.escaped, id)
        } else if let id = overflowID {
            endGame(.overflow, id)
        }
    }

    private func endGame(_ reason: GameOverReason, _ id: Int) {
        state = .over
        gameOverReason = reason
        responsibleFruitID = id
        pendingEvents.append(.gameOver(reason: reason, fruitID: id))
    }

    // MARK: Save / restore (D-3)

    public func snapshot() -> GameSnapshot {
        let states = fruits.compactMap { f -> GameSnapshot.FruitState? in
            guard let b = world.body(f.id) else { return nil }
            return GameSnapshot.FruitState(fruit: f, position: b.position, velocity: b.velocity,
                                           angle: b.angle, angularVelocity: b.angularVelocity)
        }
        return GameSnapshot(
            version: GameSnapshot.currentVersion, seed: seed, state: state, score: score,
            heldTier: heldTier, nextTier: nextTier, aimX: aimX, dropCooldown: dropCooldown,
            dropBuffered: dropBuffered, fruits: states, nextID: nextID, largestTier: largestTier,
            mergeCount: mergeCount, topTierMade: topTierMade, topTierPairsCleared: topTierPairsCleared,
            longestChain: longestChain, elapsed: elapsed, discovered: discovered, random: random,
            stepCount: stepCount)
    }

    public convenience init(config: GameConfig = .standard, snapshot s: GameSnapshot) {
        self.init(config: config, seed: s.seed)
        _ = drainEvents()
        state = s.state
        score = s.score
        heldTier = min(max(1, s.heldTier), config.maxTier)
        nextTier = min(max(1, s.nextTier), config.maxTier)
        dropCooldown = s.dropCooldown
        dropBuffered = s.dropBuffered
        largestTier = s.largestTier
        mergeCount = s.mergeCount
        topTierMade = s.topTierMade
        topTierPairsCleared = s.topTierPairsCleared
        longestChain = s.longestChain
        elapsed = s.elapsed
        random = s.random
        stepCount = s.stepCount
        if s.discovered.count == config.maxTier { discovered = s.discovered }
        for fs in s.fruits where fs.fruit.tier >= 1 && fs.fruit.tier <= config.maxTier {
            spawnFruit(tier: fs.fruit.tier, at: fs.position, velocity: fs.velocity, angle: fs.angle,
                       angularVelocity: fs.angularVelocity, hasTouched: fs.fruit.hasTouched, id: fs.fruit.id)
            if let i = fruitIndex[fs.fruit.id] { fruits[i] = fs.fruit }
        }
        nextID = max(nextID, s.nextID)
        aimX = clampAim(s.aimX)
        if dropCooldown <= 0 { pendingEvents.append(.heldReady(tier: heldTier)) }
    }
}

private struct PairKey: Hashable {
    var a: Int
    var b: Int
}

public struct GameSnapshot: Codable, Sendable {
    public static let currentVersion = 1

    public struct FruitState: Codable, Sendable {
        public var fruit: Fruit
        public var position: Vec2
        public var velocity: Vec2
        public var angle: Double
        public var angularVelocity: Double
    }

    public var version: Int
    public var seed: UInt64
    public var state: GameState
    public var score: Int
    public var heldTier: Int
    public var nextTier: Int
    public var aimX: Double
    public var dropCooldown: Double
    public var dropBuffered: Bool
    public var fruits: [FruitState]
    public var nextID: Int
    public var largestTier: Int
    public var mergeCount: Int
    public var topTierMade: Int
    public var topTierPairsCleared: Int
    public var longestChain: Int
    public var elapsed: Double
    public var discovered: [Bool]
    public var random: RandomSource
    public var stepCount: Int
}
