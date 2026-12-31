import Foundation

/// One rung of the fruit ladder (spec 3.1). Tier is 1-based.
public struct FruitType: Codable, Equatable, Sendable {
    public var tier: Int
    public var name: String
    public var diameter: Double
    public var density: Double
    public var points: Int
    public var canDrop: Bool
    public var dropWeight: Double

    public var radius: Double { diameter / 2 }
}

/// Physics tunables (spec 4.3).
public struct PhysicsConfig: Codable, Equatable, Sendable {
    public var timeStep: Double = 1.0 / 60.0
    public var subSteps: Int = 4
    public var velocityIterations: Int = 8
    /// Fraction of last sub-step's contact impulses reused (0 disables warm starting).
    public var warmStart: Double = 0.5
    public var positionIterations: Int = 3
    public var gravity: Double = 300
    public var restitution: Double = 0.15
    /// Relative normal speed (units/s) below which contacts do not bounce.
    public var restitutionThreshold: Double = 25
    public var friction: Double = 0.35
    public var wallFriction: Double = 0.25
    /// Angular velocity decay per second while touching something.
    public var rollingResistance: Double = 1.2
    public var linearDamping: Double = 0.05
    public var angularDamping: Double = 0.2
    public var maxSpeed: Double = 700
    /// Allowed resting penetration (units).
    public var slop: Double = 0.03
    /// Fraction of penetration corrected per position iteration.
    public var correctionFactor: Double = 0.2
    /// Max positional correction per contact per position iteration (units). Keeps merges smooth (R-14).
    public var maxCorrection: Double = 0.25
    /// Contacts are generated this far before touching, so fast fruit can't tunnel (P-6).
    public var speculativeDistance: Double = 1.0
    public var sleepLinearSpeed: Double = 2.5
    public var sleepAngularSpeed: Double = 0.6
    public var timeToSleep: Double = 0.6
    /// Minimum closing speed (units/s) that reports a landing impact.
    public var impactThreshold: Double = 30
    /// Small outward velocity (units/s) given to neighbors of a merge.
    public var mergePush: Double = 18

    public init() {}
}

/// Rules tunables (spec 3.2 - 3.5, 4.1).
public struct RulesConfig: Codable, Equatable, Sendable {
    public var containerWidth: Double = 100
    public var wallHeight: Double = 130
    public var overflowLine: Double = 115
    public var heldY: Double = 140
    public var dropCooldown: Double = 0.6
    public var mergeDelay: Double = 0.08
    public var overflowTime: Double = 1.0
    public var inputBuffer: Double = 0.15
    /// Distance (units) at which two fruits count as touching for merges.
    public var touchTolerance: Double = 0.08
    /// A merge within this many seconds of its parent's creation extends a chain.
    public var chainWindow: Double = 0.75

    public init() {}
}

public struct GameConfig: Codable, Equatable, Sendable {
    public var fruits: [FruitType]
    public var physics: PhysicsConfig
    public var rules: RulesConfig

    public init(fruits: [FruitType], physics: PhysicsConfig = .init(), rules: RulesConfig = .init()) {
        self.fruits = fruits
        self.physics = physics
        self.rules = rules
    }

    public var maxTier: Int { fruits.count }

    public func fruit(_ tier: Int) -> FruitType { fruits[tier - 1] }

    public static let standard: GameConfig = {
        let rows: [(String, Double, Int, Bool)] = [
            ("Cherry", 6, 1, true),
            ("Strawberry", 8, 3, true),
            ("Grapes", 11, 6, true),
            ("Dekopon", 13, 10, true),
            ("Persimmon", 16, 15, true),
            ("Apple", 20, 21, false),
            ("Pear", 24, 28, false),
            ("Peach", 28, 36, false),
            ("Pineapple", 33, 45, false),
            ("Melon", 40, 55, false),
            ("Watermelon", 48, 66, false),
        ]
        let fruits = rows.enumerated().map { i, r in
            FruitType(tier: i + 1, name: r.0, diameter: r.1, density: 1, points: r.2,
                      canDrop: r.3, dropWeight: r.3 ? 1 : 0)
        }
        return GameConfig(fruits: fruits)
    }()

    /// Loads config JSON, filling any missing keys from `standard`. Falls back to `standard` on any error.
    public static func load(from data: Data?) -> GameConfig {
        guard let data,
              let override = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let baseData = try? JSONEncoder().encode(GameConfig.standard),
              let base = try? JSONSerialization.jsonObject(with: baseData) as? [String: Any]
        else { return .standard }
        let merged = deepMerge(base, override)
        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged),
              let config = try? JSONDecoder().decode(GameConfig.self, from: mergedData),
              config.isValid
        else { return .standard }
        return config
    }

    /// Checks the sizing rule: each merged fruit covers less area than the two that made it.
    public var isValid: Bool {
        guard fruits.count >= 2, fruits.contains(where: { $0.canDrop }) else { return false }
        for i in 1 ..< fruits.count {
            let a = fruits[i - 1].diameter, b = fruits[i].diameter
            if b * b >= 2 * a * a || b <= a { return false }
        }
        return physics.subSteps >= 1 && physics.timeStep > 0
    }

    private static func deepMerge(_ base: [String: Any], _ over: [String: Any]) -> [String: Any] {
        var out = base
        for (k, v) in over {
            if let bv = base[k] as? [String: Any], let ov = v as? [String: Any] {
                out[k] = deepMerge(bv, ov)
            } else {
                out[k] = v
            }
        }
        return out
    }
}
