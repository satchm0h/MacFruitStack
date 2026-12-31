import XCTest
@testable import FruitStackCore

/// Plays many bot games to catch solver explosions (fruit launched out of the pile).
final class StabilityTests: XCTestCase {
    func testBotGamesNeverExplode() {
        var overflowEnds = 0
        for seed: UInt64 in 1 ... 16 {
            let game = Game(seed: seed)
            var i = 0
            var maxLowSpeed = 0.0
            while game.state == .playing && i < 60 * 300 {
                let x = 8 + Double((i * 7919 + Int(seed) * 13) % 84)
                game.step(GameInput(aimX: x, drop: game.isHeldReady))
                _ = game.drainEvents()
                // Below the drop zone nothing should move faster than free fall from the hand.
                for b in game.world.bodies where b.position.y < 100 {
                    maxLowSpeed = max(maxLowSpeed, b.velocity.length)
                }
                i += 1
            }
            XCTAssertNotEqual(game.gameOverReason, .escaped, "seed \(seed) escaped at step \(i)")
            XCTAssertLessThan(maxLowSpeed, 320, "seed \(seed) max speed \(maxLowSpeed)")
            if game.gameOverReason == .overflow { overflowEnds += 1 }
        }
        XCTAssertGreaterThan(overflowEnds, 0)
    }
}
