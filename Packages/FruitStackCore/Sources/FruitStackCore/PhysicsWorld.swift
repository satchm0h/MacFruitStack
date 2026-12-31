import Foundation

/// A rigid circle.
public struct PhysicsBody: Sendable {
    public let id: Int
    public var position: Vec2
    public var velocity: Vec2
    public var angle: Double
    public var angularVelocity: Double
    public let radius: Double
    public let invMass: Double
    public let invInertia: Double
    /// Bodies sharing a non-zero group never bounce off each other, and any contact
    /// between them during a step is recorded (used for same-tier merges).
    public let group: Int
    public internal(set) var isAwake: Bool = true
    var sleepTime: Double = 0
    var touching: Bool = false

    public var mass: Double { invMass > 0 ? 1 / invMass : 0 }
}

/// Landing / collision impact reported once when a contact begins.
public struct PhysicsImpact: Sendable {
    public var bodyA: Int
    /// nil = hit the container.
    public var bodyB: Int?
    public var speed: Double
    public var normal: Vec2
}

/// Fixed-step circle physics inside an open-topped box.
///
/// Solver: sub-stepped sequential impulses with warm starting, speculative contacts
/// (no tunnelling, P-6), split non-energetic position correction (smooth merge
/// pushes, R-14), island sleeping (no jitter, P-7) with explicit waking (P-8).
public final class PhysicsWorld {
    public var config: PhysicsConfig
    public let width: Double
    public let wallHeight: Double

    public private(set) var bodies: [PhysicsBody] = []
    private var indexByID: [Int: Int] = [:]

    private enum StaticKind: Int { case floor = 0, left, right, leftCap, rightCap }

    private struct Contact {
        var a: Int
        var b: Int // -1 = static
        var kind: Int // StaticKind raw value when static
        var normal: Vec2 // from A to B
        var separation: Double
        var rA: Vec2
        var rB: Vec2
        var normalMass: Double = 0
        var tangentMass: Double = 0
        var normalImpulse: Double = 0
        var tangentImpulse: Double = 0
        var bounce: Double = 0
        var friction: Double = 0
        var key: UInt64
    }

    private var contacts: [Contact] = []
    private var warmCache: [UInt64: (Double, Double)] = [:]
    private var touchingKeys: Set<UInt64> = []
    public private(set) var impacts: [PhysicsImpact] = []
    /// Separation (units) at which same-group bodies count as touching.
    public var groupTouchTolerance: Double = 0.25
    /// Same-group pairs that touched during any sub-step of the last step (key -> max depth).
    private var groupTouches: [UInt64: Double] = [:]

    // Scratch.
    private var order: [Int] = []
    private var parent: [Int] = []

    public init(config: PhysicsConfig, width: Double, wallHeight: Double) {
        self.config = config
        self.width = width
        self.wallHeight = wallHeight
    }

    // MARK: Bodies

    @discardableResult
    public func addBody(id: Int, position: Vec2, radius: Double, density: Double,
                        velocity: Vec2 = .zero, angle: Double = 0, angularVelocity: Double = 0,
                        group: Int = 0) -> PhysicsBody {
        let mass = max(1e-6, density * Double.pi * radius * radius)
        let inertia = 0.5 * mass * radius * radius
        let b = PhysicsBody(id: id, position: position, velocity: velocity, angle: angle,
                            angularVelocity: angularVelocity, radius: radius,
                            invMass: 1 / mass, invInertia: 1 / inertia, group: group)
        indexByID[id] = bodies.count
        bodies.append(b)
        return b
    }

    /// Removes a body and wakes everything that was touching it (P-8).
    public func removeBody(id: Int) {
        guard let idx = indexByID[id] else { return }
        let removed = bodies[idx]
        wakeNeighbors(of: removed.position, radius: removed.radius + config.speculativeDistance + 0.5)
        let last = bodies.count - 1
        if idx != last {
            bodies[idx] = bodies[last]
            indexByID[bodies[idx].id] = idx
        }
        bodies.removeLast()
        indexByID[id] = nil
    }

    public func removeAll() {
        bodies.removeAll()
        indexByID.removeAll()
        contacts.removeAll()
        warmCache.removeAll()
        touchingKeys.removeAll()
    }

    public func body(_ id: Int) -> PhysicsBody? {
        guard let i = indexByID[id] else { return nil }
        return bodies[i]
    }

    public func setVelocity(_ id: Int, _ v: Vec2) {
        guard let i = indexByID[id] else { return }
        bodies[i].velocity = v
        wake(index: i)
    }

    public func applyVelocityChange(_ id: Int, _ dv: Vec2) {
        guard let i = indexByID[id] else { return }
        bodies[i].velocity += dv
        wake(index: i)
    }

    public func wake(id: Int) {
        if let i = indexByID[id] { wake(index: i) }
    }

    private func wake(index i: Int) {
        bodies[i].isAwake = true
        bodies[i].sleepTime = 0
    }

    /// Wakes every body whose surface is within `radius` of `point`.
    public func wakeNeighbors(of point: Vec2, radius: Double) {
        for i in bodies.indices {
            let d = (bodies[i].position - point).length - bodies[i].radius
            if d <= radius { wake(index: i) }
        }
    }

    /// Ids of bodies whose surface lies within `distance` of the circle (point, radius).
    public func bodies(near point: Vec2, radius: Double, distance: Double) -> [Int] {
        bodies.compactMap { b in
            (b.position - point).length - b.radius - radius <= distance ? b.id : nil
        }
    }

    public var awakeCount: Int { bodies.reduce(0) { $0 + ($1.isAwake ? 1 : 0) } }

    // MARK: Queries

    public struct TouchingPair: Sendable {
        public var a: Int
        public var b: Int
        /// Positive = overlapping by this much.
        public var depth: Double
    }

    /// All body pairs whose surfaces are within `tolerance` (fresh geometric query).
    public func touchingPairs(tolerance: Double) -> [TouchingPair] {
        sortOrder()
        var out: [TouchingPair] = []
        for oi in 0 ..< order.count {
            let i = order[oi]
            let bi = bodies[i]
            let maxX = bi.position.x + bi.radius + tolerance
            var oj = oi + 1
            while oj < order.count {
                let j = order[oj]
                let bj = bodies[j]
                if bj.position.x - bj.radius > maxX { break }
                let d = (bj.position - bi.position).length
                let s = d - bi.radius - bj.radius
                if s <= tolerance {
                    out.append(TouchingPair(a: min(bi.id, bj.id), b: max(bi.id, bj.id), depth: -s))
                }
                oj += 1
            }
        }
        return out
    }

    /// Same-group pairs that touched at any point during the last `step()`, even if they
    /// have since separated. Sorted for determinism.
    public func groupTouchesThisStep() -> [TouchingPair] {
        groupTouches.map { key, depth in
            TouchingPair(a: Int(Int32(truncatingIfNeeded: UInt32(key >> 32))),
                         b: Int(Int32(truncatingIfNeeded: UInt32(key & 0xFFFF_FFFF))), depth: depth)
        }
        .sorted { $0.a != $1.a ? $0.a < $1.a : $0.b < $1.b }
    }

    /// True if the body is currently in contact with anything (as of the last step).
    public func isTouching(_ id: Int) -> Bool {
        guard let i = indexByID[id] else { return false }
        return bodies[i].touching
    }

    // MARK: Stepping

    /// Advances one fixed step (`config.timeStep`) using `config.subSteps` sub-steps.
    public func step() {
        impacts.removeAll(keepingCapacity: true)
        groupTouches.removeAll(keepingCapacity: true)
        let n = max(1, config.subSteps)
        let h = config.timeStep / Double(n)
        for _ in 0 ..< n { subStep(h) }
    }

    private func sortOrder() {
        order = Array(bodies.indices)
        order.sort { a, b in
            let xa = bodies[a].position.x - bodies[a].radius
            let xb = bodies[b].position.x - bodies[b].radius
            return xa != xb ? xa < xb : bodies[a].id < bodies[b].id
        }
    }

    @inline(__always) private func pairKey(_ a: Int, _ b: Int) -> UInt64 {
        (UInt64(UInt32(truncatingIfNeeded: a)) << 32) | UInt64(UInt32(truncatingIfNeeded: b))
    }

    private func staticKey(_ a: Int, _ kind: StaticKind) -> UInt64 {
        (UInt64(UInt32(truncatingIfNeeded: a)) << 32) | UInt64(0xFFFF_FF00 + UInt32(kind.rawValue))
    }

    private func detect(h: Double) {
        contacts.removeAll(keepingCapacity: true)
        let margin = config.speculativeDistance
        // Body vs body (sort and sweep on x).
        sortOrder()
        for oi in 0 ..< order.count {
            let i = order[oi]
            let bi = bodies[i]
            // Sorted by min-x, so any pair within reach starts before this bound.
            let maxX = bi.position.x + bi.radius + margin + 2 * config.maxSpeed * h
            var oj = oi + 1
            while oj < order.count {
                let j = order[oj]
                let bj = bodies[j]
                if bj.position.x - bj.radius > maxX { break }
                oj += 1
                if !bi.isAwake && !bj.isAwake {
                    // Both asleep: still record touching for island continuity.
                    let d = (bj.position - bi.position).length
                    if d - bi.radius - bj.radius > margin { continue }
                }
                let d = bj.position - bi.position
                let dist = d.length
                let s = dist - bi.radius - bj.radius
                let reach = margin + (bi.velocity - bj.velocity).length * h
                if s > reach { continue }
                let nrm = dist > 1e-9 ? d / dist : Vec2(0, 1)
                let (a, b) = bi.id < bj.id ? (i, j) : (j, i)
                let normal = a == i ? nrm : -nrm
                contacts.append(Contact(
                    a: a, b: b, kind: 0, normal: normal, separation: s,
                    rA: normal * bodies[a].radius, rB: -normal * bodies[b].radius,
                    friction: config.friction,
                    key: pairKey(bodies[a].id, bodies[b].id)))
            }
        }
        // Body vs container.
        for i in bodies.indices {
            let b = bodies[i]
            let reach = margin + b.velocity.length * h
            // Floor.
            let sf = b.position.y - b.radius
            if sf < reach {
                contacts.append(Contact(a: i, b: -1, kind: StaticKind.floor.rawValue, normal: Vec2(0, -1),
                                        separation: sf, rA: Vec2(0, -b.radius), rB: .zero,
                                        friction: config.wallFriction, key: staticKey(b.id, .floor)))
            }
            if b.position.y <= wallHeight {
                let sl = b.position.x - b.radius
                if sl < reach {
                    contacts.append(Contact(a: i, b: -1, kind: StaticKind.left.rawValue, normal: Vec2(-1, 0),
                                            separation: sl, rA: Vec2(-b.radius, 0), rB: .zero,
                                            friction: config.wallFriction, key: staticKey(b.id, .left)))
                }
                let sr = width - b.position.x - b.radius
                if sr < reach {
                    contacts.append(Contact(a: i, b: -1, kind: StaticKind.right.rawValue, normal: Vec2(1, 0),
                                            separation: sr, rA: Vec2(b.radius, 0), rB: .zero,
                                            friction: config.wallFriction, key: staticKey(b.id, .right)))
                }
            } else {
                for (cap, kind) in [(Vec2(0, wallHeight), StaticKind.leftCap), (Vec2(width, wallHeight), .rightCap)] {
                    let d = cap - b.position
                    let dist = d.length
                    let s = dist - b.radius
                    if s < reach, dist > 1e-9 {
                        let nrm = d / dist
                        contacts.append(Contact(a: i, b: -1, kind: kind.rawValue, normal: nrm,
                                                separation: s, rA: nrm * b.radius, rB: .zero,
                                                friction: config.wallFriction, key: staticKey(b.id, kind)))
                    }
                }
            }
        }
    }

    private func buildIslands() {
        let count = bodies.count
        if parent.count < count { parent = Array(repeating: 0, count: count) }
        for i in 0 ..< count { parent[i] = i }
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x {
                parent[x] = parent[parent[x]]
                x = parent[x]
            }
            return x
        }
        for c in contacts where c.b >= 0 && c.separation <= config.speculativeDistance {
            let ra = find(c.a), rb = find(c.b)
            if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
        }
        var minSleep = [Double](repeating: .infinity, count: count)
        for i in 0 ..< count {
            let r = find(i)
            minSleep[r] = min(minSleep[r], bodies[i].sleepTime)
        }
        for i in 0 ..< count {
            let shouldSleep = minSleep[find(i)] >= config.timeToSleep
            if shouldSleep {
                if bodies[i].isAwake {
                    bodies[i].isAwake = false
                    bodies[i].velocity = .zero
                    bodies[i].angularVelocity = 0
                }
            } else {
                bodies[i].isAwake = true
            }
        }
    }

    private func subStep(_ h: Double) {
        detect(h: h)
        buildIslands()

        // Integrate velocities.
        let g = config.gravity
        let linDamp = 1 / (1 + config.linearDamping * h)
        let angDamp = 1 / (1 + config.angularDamping * h)
        for i in bodies.indices where bodies[i].isAwake {
            bodies[i].velocity.y -= g * h
            bodies[i].velocity = bodies[i].velocity * linDamp
            bodies[i].angularVelocity *= angDamp
        }

        // Prepare contacts and warm start.
        var newTouching = Set<UInt64>()
        for k in contacts.indices {
            var c = contacts[k]
            let A = bodies[c.a]
            let bAwake = c.b >= 0 ? bodies[c.b].isAwake : false
            if !A.isAwake && !bAwake { continue }
            let invMB = c.b >= 0 ? bodies[c.b].invMass : 0
            let invIB = c.b >= 0 ? bodies[c.b].invInertia : 0
            let t = c.normal.perp
            c.normalMass = 1 / (A.invMass + invMB) // circles: normal passes through centers
            let rAt = c.rA.cross(t), rBt = c.rB.cross(t)
            c.tangentMass = 1 / (A.invMass + invMB + A.invInertia * rAt * rAt + invIB * rBt * rBt)
            let vB = c.b >= 0 ? bodies[c.b].velocity + crossSV(bodies[c.b].angularVelocity, c.rB) : .zero
            let vA = A.velocity + crossSV(A.angularVelocity, c.rA)
            let vn = (vB - vA).dot(c.normal)
            let sameGroup = c.b >= 0 && A.group != 0 && A.group == bodies[c.b].group
            if sameGroup {
                // Matching fruit merge on contact: never bounce them apart.
                c.bounce = 0
                if c.separation <= groupTouchTolerance {
                    let depth = -c.separation
                    if let d = groupTouches[c.key] { groupTouches[c.key] = max(d, depth) } else { groupTouches[c.key] = depth }
                }
            } else {
                c.bounce = (c.separation <= config.slop && vn < -config.restitutionThreshold)
                    ? -config.restitution * vn : 0
            }
            if c.separation <= config.slop + 0.05 {
                newTouching.insert(c.key)
                if !touchingKeys.contains(c.key), -vn > config.impactThreshold {
                    impacts.append(PhysicsImpact(bodyA: A.id, bodyB: c.b >= 0 ? bodies[c.b].id : nil,
                                                 speed: -vn, normal: c.normal))
                }
            }
            if config.warmStart > 0, let cached = warmCache[c.key] {
                c.normalImpulse = cached.0 * config.warmStart
                c.tangentImpulse = cached.1 * config.warmStart
                let P = c.normal * c.normalImpulse + t * c.tangentImpulse
                applyImpulse(c, P)
            }
            contacts[k] = c
        }
        touchingKeys = newTouching
        for i in bodies.indices { bodies[i].touching = false }
        for c in contacts where c.separation <= config.slop + 0.05 {
            bodies[c.a].touching = true
            if c.b >= 0 { bodies[c.b].touching = true }
        }

        // Velocity iterations.
        for _ in 0 ..< config.velocityIterations {
            for k in contacts.indices {
                var c = contacts[k]
                let aAwake = bodies[c.a].isAwake
                let bAwake = c.b >= 0 ? bodies[c.b].isAwake : false
                if !aAwake && !bAwake { continue }
                let t = c.normal.perp

                // Normal.
                var dv = relativeVelocity(c)
                let vn = dv.dot(c.normal)
                let target = c.separation > 0 ? -c.separation / h : c.bounce
                var lambda = -c.normalMass * (vn - target)
                let newN = max(c.normalImpulse + lambda, 0)
                lambda = newN - c.normalImpulse
                c.normalImpulse = newN
                applyImpulse(c, c.normal * lambda)

                // Friction.
                dv = relativeVelocity(c)
                let vt = dv.dot(t)
                var lt = -c.tangentMass * vt
                let maxF = c.friction * c.normalImpulse
                let newT = min(max(c.tangentImpulse + lt, -maxF), maxF)
                lt = newT - c.tangentImpulse
                c.tangentImpulse = newT
                applyImpulse(c, t * lt)

                contacts[k] = c
            }
        }
        // Store warm start.
        warmCache.removeAll(keepingCapacity: true)
        for c in contacts where c.normalImpulse > 0 || c.tangentImpulse != 0 {
            warmCache[c.key] = (c.normalImpulse, c.tangentImpulse)
        }

        // Integrate positions.
        let maxV = config.maxSpeed
        let roll = 1 / (1 + config.rollingResistance * h)
        for i in bodies.indices where bodies[i].isAwake {
            var b = bodies[i]
            let sp = b.velocity.length
            if sp > maxV { b.velocity = b.velocity * (maxV / sp) }
            if b.touching { b.angularVelocity *= roll }
            b.position += b.velocity * h
            b.angle += b.angularVelocity * h
            bodies[i] = b
        }

        // Position correction (does not add velocity).
        for _ in 0 ..< config.positionIterations {
            for k in contacts.indices {
                let c = contacts[k]
                let aAwake = bodies[c.a].isAwake
                let bAwake = c.b >= 0 ? bodies[c.b].isAwake : false
                if !aAwake && !bAwake { continue }
                let (s, n) = currentSeparation(c)
                let C = min(max(config.correctionFactor * (s + config.slop), -config.maxCorrection), 0)
                if C >= 0 { continue }
                let invMA = aAwake ? bodies[c.a].invMass : 0
                let invMB = (c.b >= 0 && bAwake) ? bodies[c.b].invMass : 0
                let k2 = invMA + invMB
                if k2 <= 0 { continue }
                let imp = -C / k2
                bodies[c.a].position -= n * (imp * invMA)
                if c.b >= 0 { bodies[c.b].position += n * (imp * invMB) }
            }
        }

        // The container is perfectly rigid: project anything that was squeezed into it back out.
        for i in bodies.indices where bodies[i].isAwake {
            var b = bodies[i]
            if b.position.y < b.radius {
                b.position.y = b.radius
                if b.velocity.y < 0 { b.velocity.y = 0 }
            }
            if b.position.y <= wallHeight {
                if b.position.x < b.radius {
                    b.position.x = b.radius
                    if b.velocity.x < 0 { b.velocity.x = 0 }
                } else if b.position.x > width - b.radius {
                    b.position.x = width - b.radius
                    if b.velocity.x > 0 { b.velocity.x = 0 }
                }
            }
            bodies[i] = b
        }

        // Sleep bookkeeping.
        let lin2 = config.sleepLinearSpeed * config.sleepLinearSpeed
        for i in bodies.indices where bodies[i].isAwake {
            let b = bodies[i]
            if b.velocity.lengthSquared < lin2 && abs(b.angularVelocity) < config.sleepAngularSpeed && b.touching {
                bodies[i].sleepTime += h
            } else {
                bodies[i].sleepTime = 0
            }
        }
    }

    @inline(__always) private func relativeVelocity(_ c: Contact) -> Vec2 {
        let A = bodies[c.a]
        let vA = A.velocity + crossSV(A.angularVelocity, c.rA)
        if c.b >= 0 {
            let B = bodies[c.b]
            return B.velocity + crossSV(B.angularVelocity, c.rB) - vA
        }
        return -vA
    }

    @inline(__always) private func applyImpulse(_ c: Contact, _ P: Vec2) {
        if bodies[c.a].isAwake {
            bodies[c.a].velocity -= P * bodies[c.a].invMass
            bodies[c.a].angularVelocity -= bodies[c.a].invInertia * c.rA.cross(P)
        }
        if c.b >= 0, bodies[c.b].isAwake {
            bodies[c.b].velocity += P * bodies[c.b].invMass
            bodies[c.b].angularVelocity += bodies[c.b].invInertia * c.rB.cross(P)
        }
    }

    private func currentSeparation(_ c: Contact) -> (Double, Vec2) {
        let A = bodies[c.a]
        if c.b >= 0 {
            let B = bodies[c.b]
            let d = B.position - A.position
            let dist = d.length
            let n = dist > 1e-9 ? d / dist : c.normal
            return (dist - A.radius - B.radius, n)
        }
        switch StaticKind(rawValue: c.kind)! {
        case .floor: return (A.position.y - A.radius, Vec2(0, -1))
        case .left: return (A.position.x - A.radius, Vec2(-1, 0))
        case .right: return (width - A.position.x - A.radius, Vec2(1, 0))
        case .leftCap, .rightCap:
            let cap = c.kind == StaticKind.leftCap.rawValue ? Vec2(0, wallHeight) : Vec2(width, wallHeight)
            let d = cap - A.position
            let dist = d.length
            return (dist - A.radius, dist > 1e-9 ? d / dist : c.normal)
        }
    }

    // MARK: State restore

    /// Replaces a body's kinematic state (used when loading saved games).
    public func restore(id: Int, position: Vec2, velocity: Vec2, angle: Double, angularVelocity: Double) {
        guard let i = indexByID[id] else { return }
        bodies[i].position = position
        bodies[i].velocity = velocity
        bodies[i].angle = angle
        bodies[i].angularVelocity = angularVelocity
        wake(index: i)
    }
}
