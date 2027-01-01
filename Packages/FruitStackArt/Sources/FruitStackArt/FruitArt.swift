import CoreGraphics
import Foundation

public enum FruitStyle: Sendable {
    /// Full printed illustration.
    case normal
    /// Solid plum shape (silhouette test, spec 8.2).
    case silhouette
    /// Dashed outline only (fruit-ladder stickers not yet made).
    case outline
    /// Glowing laser-line rendering of the same shapes (Neon Grid theme).
    case neon
    /// Rotting, stitched-up printed fruit (Dead Harvest theme).
    case rotten
}

/// Vintage crate-label fruit illustrations drawn with Core Graphics (spec 8.3, 8.4).
///
/// All fruit is drawn in unit space: the collision circle has radius 1 centered at the
/// origin. Decorations (stems, leaves, crowns) may extend beyond it and do not collide.
public enum FruitArt {
    /// Half-extent of the image canvas in fruit radii (room for stems and crowns).
    public static let canvasHalfExtent: CGFloat = 1.7

    /// Renders one fruit. `radius` and `outline` are in pixels.
    public static func image(tier: Int, radius: CGFloat, outline: CGFloat, style: FruitStyle = .normal) -> CGImage {
        let half = Int((radius * canvasHalfExtent).rounded(.up))
        return Draw.image(width: half * 2, height: half * 2) { ctx in
            ctx.translateBy(x: CGFloat(half), y: CGFloat(half))
            ctx.scaleBy(x: radius, y: radius)
            let pen = Pen(ctx: ctx, ow: outline / radius, px: 1 / radius, style: style, seed: UInt64(tier) * 7919)
            pen.neonColor = NeonArt.fruitColors[max(0, min(10, tier - 1))]
            pen.tier = tier
            pen.neonGlow = max(3, radius * 0.06)
            for part in parts(tier: tier, pen: pen) { pen.print(part) }
        }
    }

    /// Size of the image in pixels for a given radius.
    public static func canvasSize(radius: CGFloat) -> CGFloat {
        CGFloat(Int((radius * canvasHalfExtent).rounded(.up)) * 2)
    }

    // MARK: Printing model

    struct Part {
        var path: CGPath
        /// Paints the color layer (already clipped to `path`, ink-offset applied).
        var paint: (CGContext) -> Void
        /// Extra plum key lines drawn at the true position (clipped to `path`).
        var keyLines: [(CGPath, CGFloat)] = []
        var grain = true
    }

    final class Pen {
        let ctx: CGContext
        /// Outline width in unit space.
        let ow: CGFloat
        /// One pixel in unit space.
        let px: CGFloat
        let style: FruitStyle
        var rng: ArtRandom
        var neonColor = RGB(0x00E5FF)
        var neonGlow: CGFloat = 6
        var tier = 1

        init(ctx: CGContext, ow: CGFloat, px: CGFloat, style: FruitStyle, seed: UInt64) {
            self.ctx = ctx
            self.ow = ow
            self.px = px
            self.style = style
            rng = ArtRandom(seed)
        }

        var inkOffset: CGPoint { CGPoint(x: ow * 0.42, y: -ow * 0.42) }

        func print(_ part: Part) {
            switch style {
            case .silhouette:
                Draw.fill(ctx, part.path, Palette.plum)
                Draw.stroke(ctx, part.path, Palette.plum, ow)
            case .outline:
                ctx.saveGState()
                ctx.setLineDash(phase: 0, lengths: [px * 5, px * 4])
                Draw.stroke(ctx, part.path, Palette.active.inkOnBackground.alpha(0.55), ow * 0.8, cap: .butt)
                ctx.restoreGState()
            case .neon:
                // Faint body tint so shapes read as solid objects, then laser lines.
                ctx.addPath(part.path)
                ctx.setFillColor(neonColor.alpha(part.grain ? 0.07 : 0.04).cg)
                ctx.fillPath()
                let ink = Draw.NeonInk(body: neonColor, width: ow * 0.55, glow: neonGlow * 0.6)
                Draw.neonInk = ink
                ctx.saveGState()
                ctx.addPath(part.path)
                ctx.clip()
                part.paint(ctx)
                for (p, w) in part.keyLines { Draw.stroke(ctx, p, Palette.plum, w) }
                ctx.restoreGState()
                Draw.neonInk = nil
                Draw.glowStroke(ctx, part.path, neonColor, width: ow * 1.05, glow: neonGlow)
            case .normal, .rotten:
                let rotten = style == .rotten
                if rotten { Draw.colorMap = ZombieArt.rot }
                defer { Draw.colorMap = nil }
                // 1. Paper shows through where the ink misses.
                Draw.fill(ctx, part.path, Palette.paperLight)
                // 2. Color layer, slightly misregistered.
                ctx.saveGState()
                ctx.translateBy(x: inkOffset.x, y: inkOffset.y)
                ctx.addPath(part.path)
                ctx.clip()
                part.paint(ctx)
                if rotten && part.grain { ZombieArt.decay(ctx, part.path, pen: self) }
                ctx.restoreGState()
                // 3. Paper grain.
                if part.grain { grain(part.path) }
                if rotten && part.grain { ZombieArt.stitches(ctx, part.path, pen: self) }
                // 4. Key plate: plum lines at the true position.
                if !part.keyLines.isEmpty {
                    ctx.saveGState()
                    ctx.addPath(part.path)
                    ctx.clip()
                    for (p, w) in part.keyLines { Draw.stroke(ctx, p, Palette.plum, w) }
                    ctx.restoreGState()
                }
                Draw.stroke(ctx, part.path, Palette.plum, ow)
            }
        }

        private func grain(_ path: CGPath) {
            let box = path.boundingBoxOfPath
            let areaPx = box.width * box.height / (px * px)
            let count = min(2600, Int(areaPx * 0.05))
            guard count > 0 else { return }
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let dot = px * 1.1
            for i in 0 ..< count {
                let x = rng.range(box.minX, box.maxX), y = rng.range(box.minY, box.maxY)
                let c = i % 3 == 0 ? Palette.paperLight.alpha(0.16) : Palette.plum.alpha(0.07)
                ctx.setFillColor(c.cg)
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: dot * rng.range(0.7, 1.6), height: dot * rng.range(0.7, 1.6)))
            }
            ctx.restoreGState()
        }

        // Paint helpers

        /// Flat shadow tone on the lower right, main color on the lit side, one highlight.
        func shaded(_ path: CGPath, _ c: Palette.FruitColors, center: CGPoint = .zero, light: CGFloat = 0.09,
                    highlight: CGPoint? = CGPoint(x: -0.42, y: 0.4), hlSize: CGFloat = 1) -> (CGContext) -> Void {
            { ctx in
                if self.style == .neon {
                    // Laser highlight: a short bright arc on the upper left.
                    if highlight != nil {
                        let arc = CGMutablePath()
                        arc.addArc(center: center, radius: 0.78 * hlSize, startAngle: 1.95, endAngle: 2.75, clockwise: false)
                        Draw.stroke(ctx, arc, self.neonColor.mix(RGB(0xFFFFFF), 0.5), self.ow)
                    }
                    return
                }
                Draw.fill(ctx, path, c.shadow)
                let t = CGAffineTransform(translationX: center.x - light, y: center.y + light)
                    .scaledBy(x: 0.93, y: 0.93)
                    .translatedBy(x: -center.x, y: -center.y)
                Draw.fill(ctx, Draw.transformed(path, t), c.main)
                if let h = highlight { self.highlight(ctx, at: h, size: hlSize, color: c.highlight) }
            }
        }

        /// Printed highlight: a curved bean plus a small dot.
        func highlight(_ ctx: CGContext, at p: CGPoint, size s: CGFloat, color: RGB) {
            Draw.fill(ctx, Draw.ellipse(p, 0.11 * s, 0.22 * s, rotation: -0.7), color)
            Draw.fill(ctx, Draw.circle(CGPoint(x: p.x + 0.2 * s, y: p.y + 0.17 * s), 0.055 * s), color)
        }

        /// A stroked line turned into an outlined, filled shape (stems, tendrils).
        func strokeShape(_ path: CGPath, width: CGFloat) -> CGPath {
            path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
        }

        /// Scatter of small marks inside the unit circle area.
        func scatter(count: Int, inside radius: CGFloat, center: CGPoint = .zero, minDist: CGFloat) -> [CGPoint] {
            var pts: [CGPoint] = []
            var tries = 0
            while pts.count < count && tries < count * 40 {
                tries += 1
                let a = rng.range(0, 2 * .pi), r = sqrt(rng.unit()) * radius
                let p = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
                if pts.allSatisfy({ hypot($0.x - p.x, $0.y - p.y) >= minDist }) { pts.append(p) }
            }
            return pts
        }
    }

    static func leafPart(_ pen: Pen, from a: CGPoint, to b: CGPoint, width: CGFloat = 0.42,
                         color: RGB = Palette.leaf, vein: Bool = true) -> Part {
        let p = Draw.leaf(from: a, to: b, width: width)
        let dark = color.mix(Palette.plum, 0.25)
        var part = Part(path: p, paint: { ctx in
            Draw.fill(ctx, p, color)
            // Shadow half of the leaf.
            ctx.saveGState()
            let d = CGPoint(x: b.x - a.x, y: b.y - a.y)
            let side = CGMutablePath()
            side.move(to: a)
            side.addLine(to: b)
            side.addLine(to: CGPoint(x: b.x + d.y, y: b.y - d.x))
            side.addLine(to: CGPoint(x: a.x + d.y, y: a.y - d.x))
            side.closeSubpath()
            ctx.addPath(side)
            ctx.clip()
            Draw.fill(ctx, p, dark)
            ctx.restoreGState()
        }, grain: false)
        if vein {
            let mid = Draw.quad(a, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), CGPoint(x: a.x + (b.x - a.x) * 0.85, y: a.y + (b.y - a.y) * 0.85))
            part.keyLines = [(mid, pen.ow * 0.55)]
        }
        return part
    }

    static func stemPart(_ pen: Pen, _ path: CGPath, width: CGFloat, color: RGB = Palette.stem) -> Part {
        let shape = pen.strokeShape(path, width: width)
        return Part(path: shape, paint: { ctx in Draw.fill(ctx, shape, color) }, grain: false)
    }

    // MARK: Fruits

    static func parts(tier: Int, pen: Pen) -> [Part] {
        let c = Palette.fruits[max(0, min(10, tier - 1))]
        switch tier {
        case 1: return cherry(pen, c)
        case 2: return strawberry(pen, c)
        case 3: return grapes(pen, c)
        case 4: return dekopon(pen, c)
        case 5: return persimmon(pen, c)
        case 6: return apple(pen, c)
        case 7: return pear(pen, c)
        case 8: return peach(pen, c)
        case 9: return pineapple(pen, c)
        case 10: return melon(pen, c)
        default: return watermelon(pen, c)
        }
    }

    static func cherry(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let body = Draw.symmetric(start: CGPoint(x: 0, y: 0.78), [
            (CGPoint(x: 0.22, y: 1.03), CGPoint(x: 0.9, y: 0.98), CGPoint(x: 0.99, y: 0.22)),
            (CGPoint(x: 1.06, y: -0.42), CGPoint(x: 0.55, y: -1.0), CGPoint(x: 0, y: -0.99)),
        ])
        let stem = Draw.curve(CGPoint(x: 0, y: 0.72), CGPoint(x: 0.02, y: 1.15), CGPoint(x: 0.25, y: 1.42), CGPoint(x: 0.62, y: 1.58))
        return [
            stemPart(pen, stem, width: 0.13, color: Palette.leafOlive),
            Part(path: body, paint: pen.shaded(body, c, highlight: CGPoint(x: -0.45, y: 0.32))),
        ]
    }

    static func strawberry(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let body = Draw.symmetric(start: CGPoint(x: 0, y: 0.8), [
            (CGPoint(x: 0.5, y: 0.86), CGPoint(x: 0.95, y: 0.78), CGPoint(x: 0.97, y: 0.25)),
            (CGPoint(x: 0.99, y: -0.32), CGPoint(x: 0.42, y: -0.98), CGPoint(x: 0, y: -1.0)),
        ])
        var seeds: [CGPoint] = []
        for row in 0 ..< 6 {
            let y = 0.5 - CGFloat(row) * 0.27
            let count = 5 - row / 2
            for k in 0 ..< count {
                let span = 0.85 - CGFloat(row) * 0.12
                let x = -span + (CGFloat(k) + (row % 2 == 0 ? 0.5 : 0.2)) * (2 * span / CGFloat(count))
                seeds.append(CGPoint(x: x, y: y))
            }
        }
        let shade = pen.shaded(body, c, highlight: CGPoint(x: -0.5, y: 0.25))
        let bodyPart = Part(path: body, paint: { ctx in
            shade(ctx)
            for s in seeds {
                Draw.fill(ctx, Draw.ellipse(s, 0.045, 0.075, rotation: s.x * 0.5), c.mark)
                Draw.fill(ctx, Draw.ellipse(CGPoint(x: s.x + 0.025, y: s.y - 0.035), 0.025, 0.02), c.shadow)
            }
        })
        let cap = Draw.star(center: CGPoint(x: 0, y: 0.76), points: 6, outer: 0.58, inner: 0.22, yScale: 0.42)
        let capPart = Part(path: cap, paint: { ctx in
            Draw.fill(ctx, cap, Palette.leaf)
            Draw.fill(ctx, Draw.ellipse(CGPoint(x: -0.08, y: 0.82), 0.22, 0.07), Palette.leafLight)
        }, grain: false)
        let stem = stemPart(pen, Draw.quad(CGPoint(x: 0, y: 0.8), CGPoint(x: 0.0, y: 0.98), CGPoint(x: 0.1, y: 1.12)), width: 0.1, color: Palette.leaf)
        return [bodyPart, stem, capPart]
    }

    static func grapes(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        // Grapes listed back (top) to front (bottom).
        var grapes: [(CGPoint, CGFloat)] = []
        let ringR: CGFloat = 0.69, g: CGFloat = 0.31
        for i in 0 ..< 8 {
            let a = CGFloat(i) / 8 * 2 * .pi + .pi / 8
            grapes.append((CGPoint(x: cos(a) * ringR, y: sin(a) * ringR), g))
        }
        for i in 0 ..< 3 {
            let a = CGFloat(i) / 3 * 2 * .pi + .pi / 2
            grapes.append((CGPoint(x: cos(a) * 0.3, y: sin(a) * 0.3 - 0.02), g))
        }
        grapes.sort { $0.0.y > $1.0.y }
        let stem = stemPart(pen, Draw.curve(CGPoint(x: 0, y: 0.8), CGPoint(x: 0.0, y: 1.0), CGPoint(x: 0.08, y: 1.12), CGPoint(x: 0.2, y: 1.22)), width: 0.11)
        let leaf = leafPart(pen, from: CGPoint(x: 0.06, y: 1.02), to: CGPoint(x: -0.55, y: 1.22), width: 0.38, color: Palette.leafOlive)
        var parts = [stem, leaf]
        for (p, r) in grapes {
            let path = Draw.circle(p, r)
            parts.append(Part(path: path, paint: pen.shaded(path, c, center: p, light: 0.045,
                                                             highlight: CGPoint(x: p.x - r * 0.4, y: p.y + r * 0.35), hlSize: r * 1.1),
                              grain: true))
        }
        return parts
    }

    static func dekopon(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let main = Draw.circle(CGPoint(x: 0, y: -0.08), 0.92)
        let knob = Draw.ellipse(CGPoint(x: 0, y: 0.73), 0.34, 0.26)
        let body = main.union(knob)
        let dimples = pen.scatter(count: 26, inside: 0.78, center: CGPoint(x: 0, y: -0.1), minDist: 0.2)
        let shade = pen.shaded(body, c, center: CGPoint(x: 0, y: -0.05), highlight: CGPoint(x: -0.45, y: 0.18))
        var part = Part(path: body, paint: { ctx in
            shade(ctx)
            for d in dimples { Draw.fill(ctx, Draw.circle(d, 0.032), c.mark) }
        })
        part.keyLines = [(Draw.quad(CGPoint(x: -0.3, y: 0.58), CGPoint(x: 0, y: 0.5), CGPoint(x: 0.3, y: 0.58)), pen.ow * 0.7)]
        let stem = stemPart(pen, Draw.line([CGPoint(x: 0, y: 0.92), CGPoint(x: 0.02, y: 1.07)]), width: 0.1)
        let leaf = leafPart(pen, from: CGPoint(x: 0.03, y: 1.0), to: CGPoint(x: 0.6, y: 1.18), width: 0.36)
        return [stem, part, leaf]
    }

    static func persimmon(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        // Slightly squarish, flattened round.
        let body = CGMutablePath()
        let n: CGFloat = 2.6
        for i in 0 ... 96 {
            let t = CGFloat(i) / 96 * 2 * .pi
            let ct = cos(t), st = sin(t)
            let x = 0.99 * copysign(pow(abs(ct), 2 / n), ct)
            let y = 0.9 * copysign(pow(abs(st), 2 / n), st) - 0.06
            if i == 0 { body.move(to: CGPoint(x: x, y: y)) } else { body.addLine(to: CGPoint(x: x, y: y)) }
        }
        body.closeSubpath()
        var bodyPart = Part(path: body, paint: pen.shaded(body, c, highlight: CGPoint(x: -0.5, y: 0.2)))
        bodyPart.keyLines = [(Draw.quad(CGPoint(x: 0.02, y: 0.55), CGPoint(x: 0.16, y: -0.1), CGPoint(x: 0.05, y: -0.7)), pen.ow * 0.5)]
        let cc = CGPoint(x: 0, y: 0.7)
        let leaves = [
            leafPart(pen, from: cc, to: CGPoint(x: 0.2, y: 1.0), width: 0.5, color: Palette.leafOlive),
            leafPart(pen, from: cc, to: CGPoint(x: -0.2, y: 0.99), width: 0.5, color: Palette.leafOlive),
            leafPart(pen, from: cc, to: CGPoint(x: -0.66, y: 0.6), width: 0.42, color: Palette.leafOlive),
            leafPart(pen, from: cc, to: CGPoint(x: 0.66, y: 0.62), width: 0.42, color: Palette.leafOlive),
            leafPart(pen, from: cc, to: CGPoint(x: -0.05, y: 0.4), width: 0.55, color: Palette.leafOlive),
        ]
        let nub = Draw.circle(CGPoint(x: 0, y: 0.73), 0.09)
        let nubPart = Part(path: nub, paint: { ctx in Draw.fill(ctx, nub, Palette.stem) }, grain: false)
        return [bodyPart] + leaves + [nubPart]
    }

    static func apple(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let body = Draw.symmetric(start: CGPoint(x: 0, y: 0.7), [
            (CGPoint(x: 0.28, y: 0.98), CGPoint(x: 0.88, y: 0.95), CGPoint(x: 0.98, y: 0.3)),
            (CGPoint(x: 1.05, y: -0.3), CGPoint(x: 0.78, y: -0.9), CGPoint(x: 0.38, y: -0.95)),
            (CGPoint(x: 0.2, y: -0.98), CGPoint(x: 0.1, y: -0.88), CGPoint(x: 0, y: -0.88)),
        ])
        let specks = pen.scatter(count: 16, inside: 0.75, center: CGPoint(x: 0.05, y: -0.08), minDist: 0.22)
        let shade = pen.shaded(body, c, highlight: CGPoint(x: -0.48, y: 0.3))
        var part = Part(path: body, paint: { ctx in
            shade(ctx)
            for s in specks { Draw.fill(ctx, Draw.ellipse(s, 0.03, 0.022, rotation: 0.4), c.mark) }
        })
        part.keyLines = [(Draw.quad(CGPoint(x: -0.16, y: 0.74), CGPoint(x: 0, y: 0.58), CGPoint(x: 0.16, y: 0.74)), pen.ow * 0.6)]
        let stem = stemPart(pen, Draw.quad(CGPoint(x: 0, y: 0.68), CGPoint(x: 0.0, y: 0.95), CGPoint(x: 0.14, y: 1.12)), width: 0.1)
        let leaf = leafPart(pen, from: CGPoint(x: 0.06, y: 0.9), to: CGPoint(x: 0.66, y: 1.12), width: 0.36)
        return [stem, part, leaf]
    }

    static func pear(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let body = Draw.symmetric(start: CGPoint(x: 0, y: 0.97), [
            (CGPoint(x: 0.3, y: 0.99), CGPoint(x: 0.46, y: 0.86), CGPoint(x: 0.56, y: 0.66)),
            (CGPoint(x: 0.7, y: 0.42), CGPoint(x: 0.99, y: 0.3), CGPoint(x: 0.98, y: -0.18)),
            (CGPoint(x: 0.97, y: -0.7), CGPoint(x: 0.5, y: -0.99), CGPoint(x: 0, y: -0.99)),
        ])
        let freckles = pen.scatter(count: 22, inside: 0.8, center: CGPoint(x: 0, y: -0.15), minDist: 0.18)
        let shade = pen.shaded(body, c, center: CGPoint(x: 0, y: -0.1), highlight: CGPoint(x: -0.5, y: -0.05))
        let part = Part(path: body, paint: { ctx in
            shade(ctx)
            for f in freckles { Draw.fill(ctx, Draw.circle(f, 0.028), c.mark.alpha(0.85)) }
        })
        let stem = stemPart(pen, Draw.quad(CGPoint(x: 0, y: 0.92), CGPoint(x: -0.02, y: 1.12), CGPoint(x: -0.14, y: 1.25)), width: 0.1)
        let leaf = leafPart(pen, from: CGPoint(x: -0.04, y: 1.08), to: CGPoint(x: 0.46, y: 1.3), width: 0.34)
        return [stem, part, leaf]
    }

    static func peach(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let body = CGMutablePath()
        body.move(to: CGPoint(x: -0.08, y: 0.86))
        body.addCurve(to: CGPoint(x: 0.99, y: 0.12), control1: CGPoint(x: 0.25, y: 1.06), control2: CGPoint(x: 0.98, y: 0.86))
        body.addCurve(to: CGPoint(x: 0, y: -0.99), control1: CGPoint(x: 1.0, y: -0.5), control2: CGPoint(x: 0.55, y: -0.99))
        body.addCurve(to: CGPoint(x: -0.99, y: 0.08), control1: CGPoint(x: -0.55, y: -0.99), control2: CGPoint(x: -1.0, y: -0.52))
        body.addCurve(to: CGPoint(x: -0.08, y: 0.86), control1: CGPoint(x: -0.98, y: 0.82), control2: CGPoint(x: -0.35, y: 1.04))
        body.closeSubpath()
        let blush = CGMutablePath()
        blush.move(to: CGPoint(x: 0.12, y: 0.78))
        blush.addCurve(to: CGPoint(x: 0.9, y: -0.2), control1: CGPoint(x: 0.6, y: 0.85), control2: CGPoint(x: 0.95, y: 0.4))
        blush.addCurve(to: CGPoint(x: 0.3, y: -0.4), control1: CGPoint(x: 0.75, y: -0.45), control2: CGPoint(x: 0.5, y: -0.5))
        blush.addCurve(to: CGPoint(x: 0.12, y: 0.78), control1: CGPoint(x: 0.1, y: -0.2), control2: CGPoint(x: 0.0, y: 0.4))
        blush.closeSubpath()
        let shade = pen.shaded(body, c, highlight: CGPoint(x: -0.52, y: 0.3))
        var part = Part(path: body, paint: { ctx in
            shade(ctx)
            Draw.fill(ctx, blush, c.mark.alpha(0.75))
        })
        let crease = Draw.curve(CGPoint(x: -0.08, y: 0.86), CGPoint(x: -0.28, y: 0.45), CGPoint(x: -0.22, y: -0.05), CGPoint(x: 0.05, y: -0.45))
        part.keyLines = [(crease, pen.ow * 0.8)]
        let leaves = [
            leafPart(pen, from: CGPoint(x: -0.06, y: 0.84), to: CGPoint(x: -0.58, y: 1.16), width: 0.36),
            leafPart(pen, from: CGPoint(x: -0.04, y: 0.86), to: CGPoint(x: 0.3, y: 1.26), width: 0.34, color: Palette.leafOlive),
        ]
        return [part] + leaves
    }

    static func pineapple(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let body = Draw.ellipse(CGPoint(x: 0, y: -0.01), 0.95, 0.99)
        // Crown leaves, back to front.
        let base = CGPoint(x: 0, y: 0.78)
        let specs: [(CGFloat, CGFloat, RGB)] = [
            (1.95, 0.62, Palette.leafOlive), (1.19, 0.62, Palette.leafOlive),
            (1.78, 0.78, Palette.leaf), (1.36, 0.78, Palette.leaf),
            (1.57, 0.88, Palette.leafLight.mix(Palette.leaf, 0.4)),
        ]
        var crown: [Part] = []
        for (a, len, col) in specs {
            let tip = CGPoint(x: base.x + cos(a) * len, y: base.y + sin(a) * len)
            crown.append(leafPart(pen, from: CGPoint(x: base.x + cos(a) * 0.05, y: base.y - 0.05), to: tip, width: 0.2, color: col))
        }
        let s: CGFloat = 0.36
        let grid = CGMutablePath()
        for k in -7 ... 7 {
            let o = CGFloat(k) * s
            grid.move(to: CGPoint(x: -1.2, y: -1.2 + o)); grid.addLine(to: CGPoint(x: 1.2, y: 1.2 + o))
            grid.move(to: CGPoint(x: -1.2, y: 1.2 + o)); grid.addLine(to: CGPoint(x: 1.2, y: -1.2 + o))
        }
        var eyes: [CGPoint] = []
        for u in -6 ... 6 {
            for v in -6 ... 6 {
                let uu = (CGFloat(u) + 0.5) * s, vv = (CGFloat(v) + 0.5) * s
                let p = CGPoint(x: (vv - uu) / 2, y: (uu + vv) / 2)
                if hypot(p.x / 0.95, p.y) < 0.98 { eyes.append(p) }
            }
        }
        let shade = pen.shaded(body, c, highlight: CGPoint(x: -0.5, y: 0.3))
        let part = Part(path: body, paint: { ctx in
            shade(ctx)
            Draw.stroke(ctx, grid, c.mark, 0.045)
            if Draw.neonInk != nil { return } // laser style: the grid alone reads best
            for e in eyes {
                Draw.fill(ctx, Draw.ellipse(CGPoint(x: e.x, y: e.y - 0.03), 0.05, 0.035), c.shadow)
                Draw.fill(ctx, Draw.circle(CGPoint(x: e.x - 0.01, y: e.y + 0.035), 0.022), c.highlight)
            }
        })
        return crown + [part]
    }

    static func melon(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let body = Draw.circle(.zero, 1)
        // Netting: jittered lattice joined to neighbours.
        let step: CGFloat = 0.26
        var nodes: [[CGPoint]] = []
        var rng = ArtRandom(1010)
        for j in 0 ..< 10 {
            var row: [CGPoint] = []
            for i in 0 ..< 10 {
                let x = -1.2 + CGFloat(i) * step + (j % 2 == 0 ? 0 : step / 2) + rng.range(-0.06, 0.06)
                let y = -1.2 + CGFloat(j) * step + rng.range(-0.06, 0.06)
                row.append(CGPoint(x: x, y: y))
            }
            nodes.append(row)
        }
        let net = CGMutablePath()
        for j in 0 ..< 10 {
            for i in 0 ..< 10 {
                let p = nodes[j][i]
                if i < 9 { net.move(to: p); net.addLine(to: nodes[j][i + 1]) }
                if j < 9 {
                    let k = j % 2 == 0 ? i : min(9, i + 1)
                    net.move(to: p); net.addLine(to: nodes[j + 1][k])
                }
            }
        }
        // Bend the net around the sphere.
        let warped = CGMutablePath()
        net.applyWithBlock { el in
            func w(_ p: CGPoint) -> CGPoint {
                let r = hypot(p.x, p.y)
                guard r > 0 else { return p }
                let rr = sin(min(r, 1.5) * .pi / 3) / sin(.pi / 2)
                return CGPoint(x: p.x / r * rr, y: p.y / r * rr)
            }
            let pts = el.pointee.points
            switch el.pointee.type {
            case .moveToPoint: warped.move(to: w(pts[0]))
            case .addLineToPoint: warped.addLine(to: w(pts[0]))
            default: break
            }
        }
        let shade = pen.shaded(body, c, highlight: CGPoint(x: -0.5, y: 0.38))
        let part = Part(path: body, paint: { ctx in
            shade(ctx)
            Draw.stroke(ctx, warped, c.shadow.alpha(0.55), 0.058)
            ctx.saveGState()
            ctx.translateBy(x: -0.012, y: 0.012)
            Draw.stroke(ctx, warped, c.mark, 0.032)
            ctx.restoreGState()
        })
        let t = CGMutablePath()
        t.move(to: CGPoint(x: 0, y: 0.92)); t.addLine(to: CGPoint(x: 0, y: 1.16))
        t.move(to: CGPoint(x: -0.2, y: 1.17)); t.addLine(to: CGPoint(x: 0.2, y: 1.17))
        return [stemPart(pen, t, width: 0.1, color: RGB(0x7C7A2E)), part]
    }

    static func watermelon(_ pen: Pen, _ c: Palette.FruitColors) -> [Part] {
        let body = Draw.circle(.zero, 1)
        func tri(_ x: CGFloat) -> CGFloat {
            let f = x - floor(x)
            return f < 0.5 ? f * 4 - 1 : 3 - f * 4
        }
        var stripes: [CGPath] = []
        let n = 7
        for i in 0 ..< n {
            let lon = -1.38 + CGFloat(i) * (2.76 / CGFloat(n - 1))
            var left: [CGPoint] = [], right: [CGPoint] = []
            for k in 0 ... 48 {
                let y = -1.02 + CGFloat(k) / 48 * 2.04
                let rho = sqrt(max(0, 1 - y * y))
                let w = (0.066 * cos(lon) + 0.012) * rho + 0.008
                let zl = 0.05 * tri(y * 3.6 + CGFloat(i) * 0.3)
                let zr = 0.05 * tri(y * 3.6 + CGFloat(i) * 0.3 + 0.5)
                let x = rho * sin(lon)
                left.append(CGPoint(x: x - w + zl * rho, y: y))
                right.append(CGPoint(x: x + w + zr * rho, y: y))
            }
            let p = CGMutablePath()
            p.addLines(between: left + right.reversed())
            p.closeSubpath()
            stripes.append(p)
        }
        let shade = pen.shaded(body, c, highlight: nil)
        let part = Part(path: body, paint: { ctx in
            shade(ctx)
            for s in stripes { Draw.fill(ctx, s, c.mark) }
            pen.highlight(ctx, at: CGPoint(x: -0.5, y: 0.42), size: 1.05, color: c.highlight)
        })
        let tendril = CGMutablePath()
        tendril.move(to: CGPoint(x: 0, y: 0.94))
        tendril.addCurve(to: CGPoint(x: 0.42, y: 1.22), control1: CGPoint(x: 0.0, y: 1.18), control2: CGPoint(x: 0.2, y: 1.28))
        tendril.addCurve(to: CGPoint(x: 0.5, y: 1.0), control1: CGPoint(x: 0.62, y: 1.16), control2: CGPoint(x: 0.6, y: 1.0))
        tendril.addCurve(to: CGPoint(x: 0.38, y: 1.1), control1: CGPoint(x: 0.42, y: 0.98), control2: CGPoint(x: 0.34, y: 1.04))
        let stem = stemPart(pen, Draw.line([CGPoint(x: 0, y: 0.9), CGPoint(x: -0.03, y: 1.08)]), width: 0.11, color: Palette.leafOlive)
        return [stem, stemPart(pen, tendril, width: 0.06, color: Palette.leaf), part]
    }
}
