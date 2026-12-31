import XCTest
@testable import FruitStackCore

/// A fruit dropped onto its match must merge on contact, never bounce off it (R-8).
final class MatchContactTests: XCTestCase {
    /// Drops `tier` from the hand onto a resting fruit of the same tier at various offsets.
    /// Returns how many drops bounced off without merging on first contact.
    private func missedMerges(config: GameConfig, tiers: ClosedRange<Int>) -> (missed: Int, total: Int, detail: [String]) {
        var missed = 0, total = 0
        var detail: [String] = []
        for tier in tiers {
            let r = config.fruit(tier).radius
            // Offsets from dead-centre to a glancing hit.
            for k in 0 ... 8 {
                let offset = Double(k) / 8 * 1.9 * r
                let game = Game(config: config, seed: 1)
                let base = game.spawnFruit(tier: tier, at: Vec2(50, r), hasTouched: true)
                for _ in 0 ..< 30 { game.step() } // settle
                _ = game.drainEvents()
                let dropped = game.spawnFruit(tier: tier, at: Vec2(50 + offset, config.rules.heldY))
                var merged = false
                var touchedFirst = false
                for _ in 0 ..< 180 {
                    game.step()
                    for e in game.drainEvents() {
                        if case let .merged(m) = e, Set([m.removedA, m.removedB]) == Set([base, dropped]) { merged = true }
                    }
                    if merged { break }
                    if let a = game.world.body(base), let b = game.world.body(dropped) {
                        let gap = (a.position - b.position).length - a.radius - b.radius
                        // Visibly touching: within the merge tolerance (about the outline width).
                        if gap <= config.rules.touchTolerance { touchedFirst = true }
                        // Contact happened and they've since separated: bounced instead of merging.
                        if touchedFirst && gap > 1.0 { break }
                    }
                }
                total += 1
                if !merged {
                    missed += 1
                    detail.append("tier \(tier) offset \(String(format: "%.1f", offset))")
                }
            }
        }
        return (missed, total, detail)
    }

    func testDroppedMatchAlwaysMerges() {
        let r = missedMerges(config: .standard, tiers: 1 ... 5)
        XCTAssertEqual(r.missed, 0, "\(r.missed)/\(r.total) drops bounced off their match: \(r.detail)")
    }

    func testDroppedMatchMergesEvenWhenBouncy() {
        var c = GameConfig.standard
        c.physics.restitution = 0.8
        let r = missedMerges(config: c, tiers: 1 ... 5)
        XCTAssertEqual(r.missed, 0, "\(r.missed)/\(r.total) drops bounced off their match: \(r.detail)")
    }

    func testFastMatchesMergeMidStep() {
        // Two matching fruit flying at each other faster than a step can resolve.
        let game = Game(seed: 1)
        game.spawnFruit(tier: 3, at: Vec2(30, 60), velocity: Vec2(500, 0))
        game.spawnFruit(tier: 3, at: Vec2(70, 60), velocity: Vec2(-500, 0))
        var merges = 0
        for _ in 0 ..< 30 {
            game.step()
            for e in game.drainEvents() { if case .merged = e { merges += 1 } }
        }
        XCTAssertEqual(merges, 1)
    }

    func testNewFruitStillMergesAfterDelay() {
        // A freshly merged fruit lands on its match during its merge delay; it must not bounce away.
        let game = Game(seed: 1)
        let r4 = game.config.fruit(4).radius, r3 = game.config.fruit(3).radius
        game.spawnFruit(tier: 4, at: Vec2(50, r4), hasTouched: true)
        // Two grapes just above merge into a dekopon that drops onto the resting dekopon.
        game.spawnFruit(tier: 3, at: Vec2(50 - r3, 2 * r4 + r3 + 0.5), velocity: Vec2(0, -150))
        game.spawnFruit(tier: 3, at: Vec2(50 + r3, 2 * r4 + r3 + 0.5), velocity: Vec2(0, -150))
        var tiers: [Int] = []
        for _ in 0 ..< 120 {
            game.step()
            for e in game.drainEvents() { if case let .merged(m) = e { tiers.append(m.tier) } }
        }
        XCTAssertEqual(tiers, [3, 4], "grapes should merge, then the new dekopon should merge with the resting one")
    }
}
