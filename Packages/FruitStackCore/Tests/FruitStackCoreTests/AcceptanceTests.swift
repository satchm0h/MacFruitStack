import XCTest
@testable import FruitStackCore

/// Spec section 12 acceptance tests that can run headless.
final class AcceptanceTests: XCTestCase {
    let config = GameConfig.standard

    private func r(_ tier: Int) -> Double { config.fruit(tier).radius }

    private func merges(_ events: [GameEvent]) -> [MergeEvent] {
        events.compactMap { if case let .merged(m) = $0 { return m } else { return nil } }
    }

    private func run(_ game: Game, seconds: Double, input: GameInput = .none) -> [GameEvent] {
        var all: [GameEvent] = []
        for _ in 0 ..< Int(seconds * 60) {
            game.step(input)
            all += game.drainEvents()
        }
        return all
    }

    // 1
    func testDropDistribution() {
        let game = Game(seed: 42)
        var counts = [Int](repeating: 0, count: 12)
        for _ in 0 ..< 10_000 { counts[game.rollDropForTesting()] += 1 }
        XCTAssertEqual(counts[0], 0)
        for t in 6 ... 11 { XCTAssertEqual(counts[t], 0, "tier \(t) must never be dropped") }
        for t in 1 ... 5 {
            let share = Double(counts[t]) / 10_000
            XCTAssertEqual(share, 0.2, accuracy: 0.02, "tier \(t) share \(share)")
        }
    }

    // 2
    func testTwoCherriesMakeStrawberry() {
        let game = Game(seed: 1)
        game.spawnFruit(tier: 1, at: Vec2(47, r(1)))
        game.spawnFruit(tier: 1, at: Vec2(47 + 2 * r(1), r(1)))
        let ms = merges(run(game, seconds: 0.1))
        XCTAssertEqual(ms.count, 1)
        XCTAssertEqual(game.score, 1)
        XCTAssertEqual(game.fruits.map(\.tier), [2])
    }

    // 3
    func testDifferentTiersDoNotMerge() {
        let game = Game(seed: 1)
        game.spawnFruit(tier: 1, at: Vec2(40, r(1)))
        game.spawnFruit(tier: 2, at: Vec2(40 + r(1) + r(2), r(2)))
        XCTAssertTrue(merges(run(game, seconds: 1)).isEmpty)
        XCTAssertEqual(game.fruits.count, 2)
        XCTAssertEqual(game.score, 0)
    }

    // 4
    func testThreeMatchingMergeOnce() {
        let game = Game(seed: 1)
        let d = 2 * r(3)
        for i in 0 ..< 3 { game.spawnFruit(tier: 3, at: Vec2(30 + Double(i) * d, r(3))) }
        game.step()
        let ms = merges(game.drainEvents())
        XCTAssertEqual(ms.count, 1)
        XCTAssertEqual(game.fruits.filter { $0.tier == 3 }.count, 1)
        XCTAssertEqual(game.fruits.filter { $0.tier == 4 }.count, 1)
        // Tie on depth: pair with the oldest fruit (ids 1 and 2) merges.
        XCTAssertEqual(Set([ms[0].removedA, ms[0].removedB]), Set([1, 2]))
    }

    // 5
    func testFourMatchingAtMostTwoMerges() {
        let game = Game(seed: 1)
        let rr = r(2)
        game.spawnFruit(tier: 2, at: Vec2(40, rr))
        game.spawnFruit(tier: 2, at: Vec2(40 + 2 * rr, rr))
        game.spawnFruit(tier: 2, at: Vec2(40 + rr, rr + rr * 3.0.squareRoot()))
        game.spawnFruit(tier: 2, at: Vec2(40 + 3 * rr, rr + rr * 3.0.squareRoot()))
        game.step()
        let ms = merges(game.drainEvents())
        XCTAssertLessThanOrEqual(ms.count, 2)
        XCTAssertGreaterThanOrEqual(ms.count, 1)
        let used = ms.flatMap { [$0.removedA, $0.removedB] }
        XCTAssertEqual(used.count, Set(used).count, "no fruit used twice")
    }

    // 6
    func testTwoMelonsMakeWatermelon() {
        let game = Game(seed: 1)
        game.spawnFruit(tier: 10, at: Vec2(r(10), r(10)))
        game.spawnFruit(tier: 10, at: Vec2(3 * r(10), r(10)))
        game.step()
        XCTAssertEqual(game.score, 55)
        XCTAssertEqual(game.fruits.map(\.tier), [11])
    }

    // 7
    func testTwoWatermelonsVanish() {
        let game = Game(seed: 1)
        game.spawnFruit(tier: 11, at: Vec2(r(11), r(11)))
        game.spawnFruit(tier: 11, at: Vec2(r(11), 3 * r(11)))
        game.step()
        let ms = merges(game.drainEvents())
        XCTAssertEqual(ms.count, 1)
        XCTAssertNil(ms[0].newTier)
        XCTAssertEqual(game.score, 66)
        XCTAssertTrue(game.fruits.isEmpty)
        XCTAssertEqual(game.topTierPairsCleared, 1)
    }

    // 8
    func testWatermelonFromCherries() {
        var cherries = 1, merges = 0, points = 0
        for tier in 1 ..< 11 {
            cherries *= 2
            let count = 1 << (10 - tier) // merges at this tier
            merges += count
            // Verify the points of a real merge at this tier.
            let game = Game(seed: 1)
            game.spawnFruit(tier: tier, at: Vec2(50 - r(tier), r(tier)))
            game.spawnFruit(tier: tier, at: Vec2(50 + r(tier), r(tier)))
            game.step()
            XCTAssertEqual(game.fruits.map(\.tier), [tier + 1])
            points += count * game.score
        }
        XCTAssertEqual(cherries, 1024)
        XCTAssertEqual(merges, 1023)
        XCTAssertEqual(points, 4017)
    }

    // 9
    func testFallPastLineAndSettleBelowContinues() {
        let game = Game(seed: 7)
        _ = run(game, seconds: 0.1, input: GameInput(drop: true))
        _ = run(game, seconds: 4)
        XCTAssertEqual(game.state, .playing)
        XCTAssertEqual(game.fruits.count, 1)
        XCTAssertEqual(game.fruits[0].timeOverLine, 0)
    }

    private func stackColumn(_ game: Game) -> Int {
        // Watermelon, melon, pineapple stacked: top reaches 48 + 40 + 33 = 121 > 115.
        game.spawnFruit(tier: 11, at: Vec2(50, r(11)))
        game.spawnFruit(tier: 10, at: Vec2(50, 2 * r(11) + r(10)))
        return game.spawnFruit(tier: 9, at: Vec2(50, 2 * r(11) + 2 * r(10) + r(9)))
    }

    // 10
    func testSettledAboveLineForOneSecondEndsGame() {
        let game = Game(seed: 1)
        let top = stackColumn(game)
        _ = run(game, seconds: 0.9)
        XCTAssertEqual(game.state, .playing)
        let ev = run(game, seconds: 0.3)
        XCTAssertEqual(game.state, .over)
        XCTAssertEqual(game.gameOverReason, .overflow)
        XCTAssertEqual(game.responsibleFruitID, top)
        XCTAssertTrue(ev.contains { if case .gameOver = $0 { return true }; return false })
    }

    // 11
    func testTimerResetsWhenFruitDropsBelow() {
        let game = Game(seed: 1)
        let top = stackColumn(game)
        _ = run(game, seconds: 0.5)
        XCTAssertGreaterThan(game.fruit(top)!.timeOverLine, 0.4)
        game.world.applyVelocityChange(top, Vec2(60, 0))
        _ = run(game, seconds: 3)
        XCTAssertEqual(game.state, .playing)
        XCTAssertEqual(game.fruit(top)?.timeOverLine ?? 0, 0)
    }

    // 12
    func testEscapedFruitEndsGameImmediately() {
        let game = Game(seed: 1)
        let id = game.spawnFruit(tier: 3, at: Vec2(95, 136), velocity: Vec2(150, 40))
        _ = run(game, seconds: 1)
        XCTAssertEqual(game.state, .over)
        XCTAssertEqual(game.gameOverReason, .escaped)
        XCTAssertEqual(game.responsibleFruitID, id)
    }

    // 13
    func testMergeInCornerStaysInside() {
        let game = Game(seed: 1)
        let rr = r(9)
        game.spawnFruit(tier: 9, at: Vec2(rr, rr))
        game.spawnFruit(tier: 9, at: Vec2(rr, 3 * rr))
        game.spawnFruit(tier: 8, at: Vec2(100 - r(8), r(8)))
        game.spawnFruit(tier: 8, at: Vec2(100 - 3 * r(8), r(8)))
        game.step()
        _ = game.drainEvents()
        XCTAssertEqual(game.fruits.map(\.tier).sorted(), [9, 10])
        for v in game.fruitViews() {
            XCTAssertGreaterThanOrEqual(v.position.x - v.radius, -0.05)
            XCTAssertLessThanOrEqual(v.position.x + v.radius, 100.05)
            XCTAssertGreaterThanOrEqual(v.position.y - v.radius, -0.05)
        }
    }

    // 14
    func testRemovingSupportWakesFruit() {
        let world = PhysicsWorld(config: config.physics, width: 100, wallHeight: 130)
        world.addBody(id: 1, position: Vec2(50, 10), radius: 10, density: 1)
        world.addBody(id: 2, position: Vec2(50, 30), radius: 10, density: 1)
        for _ in 0 ..< 180 { world.step() }
        XCTAssertFalse(world.body(2)!.isAwake, "stack should be asleep after settling")
        let y0 = world.body(2)!.position.y
        world.removeBody(id: 1)
        world.step()
        XCTAssertTrue(world.body(2)!.isAwake)
        XCTAssertLessThan(world.body(2)!.velocity.y, 0)
        XCTAssertLessThan(world.body(2)!.position.y, y0)
    }

    // 15
    func testTimersOnlyAdvanceWhenStepped() {
        let game = Game(seed: 1)
        let top = stackColumn(game)
        _ = run(game, seconds: 0.5)
        let t = game.fruit(top)!.timeOverLine
        // Paused: the app does not step the game. Snapshot/restore round trip keeps the timer.
        let restored = Game(snapshot: game.snapshot())
        XCTAssertEqual(restored.fruit(top)!.timeOverLine, t, accuracy: 1e-12)
        _ = run(restored, seconds: 0.5)
        XCTAssertEqual(restored.state, .over)
    }

    // 16
    func testSaveAndReload() throws {
        let game = Game(seed: 99)
        var input = GameInput(drop: true)
        for i in 0 ..< 600 {
            input.aimX = 20 + Double((i * 37) % 60)
            game.step(input)
            _ = game.drainEvents()
        }
        let data = try JSONEncoder().encode(game.snapshot())
        let snap = try JSONDecoder().decode(GameSnapshot.self, from: data)
        let restored = Game(snapshot: snap)
        XCTAssertEqual(restored.score, game.score)
        XCTAssertEqual(restored.heldTier, game.heldTier)
        XCTAssertEqual(restored.nextTier, game.nextTier)
        XCTAssertEqual(restored.fruits, game.fruits)
        let a = game.fruitViews(), b = restored.fruitViews()
        XCTAssertEqual(a.count, b.count)
        for (x, y) in zip(a, b) {
            XCTAssertEqual(x.position, y.position)
            XCTAssertEqual(x.angle, y.angle)
        }
        XCTAssertEqual(restored.random, game.random)
    }

    // 18
    func testFullContainerDoesNotJitterOrDrift() {
        let game = Game(seed: 2024)
        var i = 0
        // Fill using a simple bot until the pile is substantial.
        while game.fruits.count < 30 && game.state == .playing && i < 60 * 120 {
            let x = 8 + Double((i * 7919) % 84)
            game.step(GameInput(aimX: x, drop: game.isHeldReady))
            _ = game.drainEvents()
            i += 1
        }
        XCTAssertEqual(game.state, .playing, "fill ended: \(String(describing: game.gameOverReason)) fruits \(game.fruits.count) steps \(i) score \(game.score)")
        _ = run(game, seconds: 5)
        let before = Dictionary(uniqueKeysWithValues: game.fruitViews().map { ($0.id, $0) })
        var maxStep = 0.0
        var last = before
        for _ in 0 ..< 60 * 60 {
            game.step()
            _ = game.drainEvents()
            for v in game.fruitViews() {
                if let p = last[v.id] { maxStep = max(maxStep, (v.position - p.position).length) }
                last[v.id] = v
            }
        }
        var maxDrift = 0.0
        for v in game.fruitViews() {
            if let p = before[v.id] { maxDrift = max(maxDrift, (v.position - p.position).length) }
        }
        XCTAssertLessThan(maxDrift, 0.05, "pile drifted \(maxDrift)")
        XCTAssertLessThan(maxStep, 0.01, "per-frame jitter \(maxStep)")
        XCTAssertEqual(game.world.awakeCount, 0, "settled pile should sleep")
    }
}
