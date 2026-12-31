import Foundation

/// Minimal 2D vector in game units (container inner width = 100).
public struct Vec2: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    @inline(__always) public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    @inline(__always) public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    @inline(__always) public static func * (a: Vec2, s: Double) -> Vec2 { Vec2(a.x * s, a.y * s) }
    @inline(__always) public static func * (s: Double, a: Vec2) -> Vec2 { Vec2(a.x * s, a.y * s) }
    @inline(__always) public static func / (a: Vec2, s: Double) -> Vec2 { Vec2(a.x / s, a.y / s) }
    @inline(__always) public static prefix func - (a: Vec2) -> Vec2 { Vec2(-a.x, -a.y) }
    @inline(__always) public static func += (a: inout Vec2, b: Vec2) { a = a + b }
    @inline(__always) public static func -= (a: inout Vec2, b: Vec2) { a = a - b }

    @inline(__always) public func dot(_ b: Vec2) -> Double { x * b.x + y * b.y }
    /// 2D cross product (z component).
    @inline(__always) public func cross(_ b: Vec2) -> Double { x * b.y - y * b.x }
    @inline(__always) public var lengthSquared: Double { x * x + y * y }
    @inline(__always) public var length: Double { lengthSquared.squareRoot() }
    /// Perpendicular (rotated +90°).
    @inline(__always) public var perp: Vec2 { Vec2(-y, x) }

    public static func lerp(_ a: Vec2, _ b: Vec2, _ t: Double) -> Vec2 { a + (b - a) * t }
}

/// cross(scalar w, vector r) = w × r
@inline(__always) func crossSV(_ w: Double, _ r: Vec2) -> Vec2 { Vec2(-w * r.y, w * r.x) }
