import CoreGraphics
import Foundation

/// Small deterministic PRNG for decorative scatter (grain, seeds, netting).
struct ArtRandom {
    private var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 {
        s ^= s << 13; s ^= s >> 7; s ^= s << 17
        return s
    }
    mutating func unit() -> CGFloat { CGFloat(next() % 1_000_000) / 1_000_000 }
    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
}

public enum Draw {
    /// Creates a premultiplied sRGB bitmap and runs the drawing closure (origin bottom-left, y up).
    public static func image(width: Int, height: Int, _ body: (CGContext) -> Void) -> CGImage {
        let w = max(1, width), h = max(1, height)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
        body(ctx)
        return ctx.makeImage()!
    }

    public static func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
    }

    public static func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, rotation: CGFloat = 0) -> CGPath {
        var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: rotation)
        return CGPath(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry), transform: &t)
    }

    /// Builds a closed path symmetric about the y axis from the right half's cubic segments.
    /// `start` must lie on x = 0; segments go clockwise down the right side and end on x = 0.
    static func symmetric(start: CGPoint, _ segs: [(CGPoint, CGPoint, CGPoint)]) -> CGPath {
        let p = CGMutablePath()
        p.move(to: start)
        for s in segs { p.addCurve(to: s.2, control1: s.0, control2: s.1) }
        // Mirror back up the left side.
        var pts: [(CGPoint, CGPoint, CGPoint)] = []
        var prev = start
        var ends: [CGPoint] = [start]
        for s in segs { ends.append(s.2); _ = prev; prev = s.2 }
        for (i, s) in segs.enumerated().reversed() {
            let from = ends[i]
            pts.append((CGPoint(x: -s.1.x, y: s.1.y), CGPoint(x: -s.0.x, y: s.0.y), CGPoint(x: -from.x, y: from.y)))
        }
        for s in pts { p.addCurve(to: s.2, control1: s.0, control2: s.1) }
        p.closeSubpath()
        return p
    }

    /// When set, fills and strokes are drawn as glowing laser lines (neon style).
    struct NeonInk {
        var body: RGB
        var width: CGFloat
        var glow: CGFloat
    }

    nonisolated(unsafe) static var neonInk: NeonInk?

    /// When set, every fill and stroke color passes through this (rotten style recoloring).
    nonisolated(unsafe) static var colorMap: ((RGB) -> RGB)?

    /// Brightened, saturated version of a color for laser lines.
    static func neonize(_ c: RGB, body: RGB) -> RGB {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        let sat = mx > 0 ? (mx - mn) / mx : 0
        if sat < 0.2 { return body.mix(RGB(0xFFFFFF), 0.55) }
        let k = 1 / max(mx, 0.001)
        let bright = RGB(r: c.r * k, g: c.g * k, b: c.b * k)
        return bright.mix(body, 0.25)
    }

    /// Glowing stroke: a blurred halo, then a hot pale core. `glow` is in device pixels.
    public static func glowStroke(_ ctx: CGContext, _ path: CGPath, _ c: RGB, width: CGFloat, glow: CGFloat) {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: glow, color: c.alpha(0.95).cg)
        ctx.addPath(path)
        ctx.setStrokeColor(c.cg)
        ctx.setLineWidth(width)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()
        ctx.setShadow(offset: .zero, blur: glow * 2.2, color: c.alpha(0.55).cg)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(c.mix(RGB(0xFFFFFF), 0.65).cg)
        ctx.setLineWidth(width * 0.42)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func fill(_ ctx: CGContext, _ path: CGPath, _ c: RGB) {
        if let n = neonInk {
            glowStroke(ctx, path, neonize(c, body: n.body), width: n.width, glow: n.glow)
            return
        }
        let c = colorMap?(c) ?? c
        ctx.addPath(path)
        ctx.setFillColor(c.cg)
        ctx.fillPath()
    }

    static func stroke(_ ctx: CGContext, _ path: CGPath, _ c: RGB, _ w: CGFloat, cap: CGLineCap = .round) {
        if let n = neonInk {
            glowStroke(ctx, path, neonize(c, body: n.body), width: max(n.width, w * 0.6), glow: n.glow)
            return
        }
        let c = colorMap?(c) ?? c
        ctx.addPath(path)
        ctx.setStrokeColor(c.cg)
        ctx.setLineWidth(w)
        ctx.setLineJoin(.round)
        ctx.setLineCap(cap)
        ctx.strokePath()
    }

    public static func line(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: pts)
        return p
    }

    static func curve(_ a: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ b: CGPoint) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a)
        p.addCurve(to: b, control1: c1, control2: c2)
        return p
    }

    static func quad(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a)
        p.addQuadCurve(to: b, control: c)
        return p
    }

    /// Almond leaf from base to tip, bulging by `width` (fraction of length).
    static func leaf(from a: CGPoint, to b: CGPoint, width: CGFloat) -> CGPath {
        let d = CGPoint(x: b.x - a.x, y: b.y - a.y)
        let n = CGPoint(x: -d.y * width, y: d.x * width)
        let m1 = CGPoint(x: a.x + d.x * 0.3, y: a.y + d.y * 0.3)
        let m2 = CGPoint(x: a.x + d.x * 0.75, y: a.y + d.y * 0.75)
        let p = CGMutablePath()
        p.move(to: a)
        p.addCurve(to: b, control1: CGPoint(x: m1.x + n.x, y: m1.y + n.y), control2: CGPoint(x: m2.x + n.x * 0.8, y: m2.y + n.y * 0.8))
        p.addCurve(to: a, control1: CGPoint(x: m2.x - n.x * 0.8, y: m2.y - n.y * 0.8), control2: CGPoint(x: m1.x - n.x, y: m1.y - n.y))
        p.closeSubpath()
        return p
    }

    /// Star polygon with rounded joins.
    static func star(center c: CGPoint, points n: Int, outer: CGFloat, inner: CGFloat,
                     rotation: CGFloat = 0, yScale: CGFloat = 1) -> CGPath {
        let p = CGMutablePath()
        for i in 0 ..< 2 * n {
            let r = i % 2 == 0 ? outer : inner
            let a = rotation + CGFloat(i) * .pi / CGFloat(n) + .pi / 2
            let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r * yScale)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    static func transformed(_ path: CGPath, _ t: CGAffineTransform) -> CGPath {
        var t = t
        return path.copy(using: &t) ?? path
    }
}
