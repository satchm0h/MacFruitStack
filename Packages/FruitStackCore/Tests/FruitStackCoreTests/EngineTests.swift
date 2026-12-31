import XCTest
@testable import FruitStackCore

final class EngineTests: XCTestCase {
    private func botGame(seed: UInt64, steps: Int) -> Game {
        let game = Game(seed: seed)
        for i in 0 ..< steps where game.state == .playing {
            let x = 6 + Double((i * 31 + Int(seed % 97)) % 88)
            game.step(GameInput(aimX: x, drop: game.isHeldReady))
            _ = game.drainEvents()
        }
        return game
    }

    /// T-4: same seed + same timed inputs give the same result.
    func testDeterminism() {
        let a = botGame(seed: 5, steps: 3000)
        let b = botGame(seed: 5, steps: 3000)
        XCTAssertEqual(a.score, b.score)
        XCTAssertEqual(a.fruits, b.fruits)
        for (x, y) in zip(a.fruitViews(), b.fruitViews()) { XCTAssertEqual(x.position, y.position) }
    }

    func testFastFruitDoesNotTunnel() {
        let game = Game(seed: 1)
        let id = game.spawnFruit(tier: 1, at: Vec2(50, 120), velocity: Vec2(0, -700))
        for _ in 0 ..< 120 { game.step() }
        let b = game.world.body(id)!
        XCTAssertGreaterThan(b.position.y, 0)
        XCTAssertEqual(game.state, .playing)
        // Into a wall.
        let id2 = game.spawnFruit(tier: 2, at: Vec2(80, 60), velocity: Vec2(700, 0))
        for _ in 0 ..< 60 { game.step() }
        XCTAssertLessThan(game.world.body(id2)!.position.x, 100)
        XCTAssertEqual(game.state, .playing)
    }

    func testBufferedDropAppliesWhenReady() {
        let game = Game(seed: 3)
        game.step(GameInput(drop: true))
        XCTAssertEqual(game.fruits.count, 1)
        // Press drop 0.1 s before ready: remembered.
        let stepsUntilBuffer = Int((0.6 - 0.1) * 60)
        for _ in 0 ..< stepsUntilBuffer { game.step() }
        game.step(GameInput(drop: true))
        XCTAssertEqual(game.fruits.count, 1)
        for _ in 0 ..< 10 { game.step() }
        XCTAssertEqual(game.fruits.count, 2)
    }

    func testEarlyDropIsIgnored() {
        let game = Game(seed: 3)
        game.step(GameInput(drop: true))
        for _ in 0 ..< 6 { game.step() }
        game.step(GameInput(drop: true)) // 0.5 s early: ignored
        for _ in 0 ..< 60 { game.step() }
        XCTAssertEqual(game.fruits.count, 1)
    }

    func testAimClampedInsideWalls() {
        let game = Game(seed: 1)
        game.step(GameInput(aimX: -50))
        XCTAssertEqual(game.aimX, game.config.fruit(game.heldTier).radius, accuracy: 1e-9)
        game.step(GameInput(aimX: 500))
        XCTAssertEqual(game.aimX, 100 - game.config.fruit(game.heldTier).radius, accuracy: 1e-9)
    }

    func testConfigLoadMergesAndFallsBack() {
        let json = #"{"physics": {"gravity": 123}, "rules": {"dropCooldown": 0.4}}"#
        let c = GameConfig.load(from: json.data(using: .utf8))
        XCTAssertEqual(c.physics.gravity, 123)
        XCTAssertEqual(c.rules.dropCooldown, 0.4)
        XCTAssertEqual(c.physics.friction, GameConfig.standard.physics.friction)
        XCTAssertEqual(GameConfig.load(from: Data("garbage".utf8)), .standard)
        XCTAssertEqual(GameConfig.load(from: nil), .standard)
        XCTAssertTrue(GameConfig.standard.isValid)
    }

    /// T-6 budget check: 80+ fruit must simulate far faster than real time.
    func testPerformanceWithManyFruit() {
        let game = Game(seed: 11)
        var k = 0
        for row in 0 ..< 12 {
            for col in 0 ..< 8 {
                let tier = 1 + (k % 4)
                k += 1
                game.spawnFruit(tier: tier, at: Vec2(8 + Double(col) * 12 + Double(row % 2) * 3, 8 + Double(row) * 9))
            }
        }
        let start = Date()
        for _ in 0 ..< 600 {
            game.step()
            _ = game.drainEvents()
        }
        let perStep = Date().timeIntervalSince(start) / 600
        print("fruits: \(game.fruits.count), ms/step: \(perStep * 1000)")
        XCTAssertLessThan(perStep, 0.004)
    }
}
