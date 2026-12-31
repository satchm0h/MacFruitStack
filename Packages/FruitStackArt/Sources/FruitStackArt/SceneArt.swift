import CoreGraphics
import Foundation

/// Crate, paper background and particles (spec 8.5, 8.8).
public enum SceneArt {
    /// Crate geometry in game units (inner box is x 0...width, y 0...wallHeight).
    public struct CrateMetrics: Sendable {
        public var width: CGFloat = 100
        public var wallHeight: CGFloat = 130
        public var wallThickness: CGFloat = 6
        public var floorThickness: CGFloat = 7
        /// How far the front frame overlaps the interior, for depth.
        public var lip: CGFloat = 0.9
        public init() {}

        public var outer: CGRect {
            CGRect(x: -wallThickness, y: -floorThickness, width: width + 2 * wallThickness,
                   height: wallHeight + floorThickness + 1.5)
        }
    }

    // MARK: Paper

    static func paperGrain(_ ctx: CGContext, _ rect: CGRect, px: CGFloat, density: CGFloat, seed: UInt64) {
        var rng = ArtRandom(seed)
        let count = min(60000, Int(rect.width * rect.height / (px * px) * density))
        for i in 0 ..< count {
            let x = rng.range(rect.minX, rect.maxX), y = rng.range(rect.minY, rect.maxY)
            let c = i % 4 == 0 ? Palette.paperLight.alpha(0.5) : Palette.plum.alpha(0.035)
            ctx.setFillColor(c.cg)
            let s = px * rng.range(0.8, 2.2)
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s * rng.range(0.6, 1.2)))
        }
        // A few longer paper fibres.
        for _ in 0 ..< count / 400 {
            let x = rng.range(rect.minX, rect.maxX), y = rng.range(rect.minY, rect.maxY)
            let a = rng.range(0, .pi), l = px * rng.range(6, 18)
            ctx.setStrokeColor(Palette.woodDark.alpha(0.06).cg)
            ctx.setLineWidth(px * 0.8)
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l))
            ctx.strokePath()
        }
    }

    /// Full-window background: warm paper, faint market awning and hills. Static (spec 8.5).
    public static func background(width: Int, height: Int, scale: CGFloat, awning: Bool = true) -> CGImage {
        Draw.image(width: width, height: height) { ctx in
            let W = CGFloat(width), H = CGFloat(height)
            ctx.setFillColor(Palette.paper.cg)
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            // Hills.
            let hills: [(CGFloat, CGFloat, RGB)] = [(0.2, 0.0, Palette.hill.alpha(0.22)), (0.13, 1.7, Palette.leafOlive.alpha(0.12))]
            for (hFrac, phase, col) in hills {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: 0, y: 0))
                var x: CGFloat = 0
                while x <= W {
                    let t = x / W
                    let y = H * hFrac * (0.65 + 0.35 * sin(t * 5.2 + phase) * cos(t * 2.1 + phase * 0.5))
                    p.addLine(to: CGPoint(x: x, y: y))
                    x += 6 * scale
                }
                p.addLine(to: CGPoint(x: W, y: 0))
                p.closeSubpath()
                Draw.fill(ctx, p, col)
            }
            if awning {
                // Scalloped striped awning along the top.
                let depth = min(H * 0.09, 70 * scale)
                let stripe = 44 * scale
                let top = H
                let bottom = H - depth
                var i = 0
                var x: CGFloat = 0
                while x < W {
                    let col = i % 2 == 0 ? Palette.accent.alpha(0.16) : Palette.paperLight.alpha(0.5)
                    let p = CGMutablePath()
                    p.move(to: CGPoint(x: x, y: top))
                    p.addLine(to: CGPoint(x: x, y: bottom))
                    p.addQuadCurve(to: CGPoint(x: x + stripe, y: bottom), control: CGPoint(x: x + stripe / 2, y: bottom - stripe * 0.55))
                    p.addLine(to: CGPoint(x: x + stripe, y: top))
                    p.closeSubpath()
                    Draw.fill(ctx, p, col)
                    Draw.stroke(ctx, p, Palette.plum.alpha(0.12), 1.2 * scale)
                    x += stripe
                    i += 1
                }
                // Rail.
                Draw.fill(ctx, CGPath(rect: CGRect(x: 0, y: top - 6 * scale, width: W, height: 6 * scale), transform: nil), Palette.woodDark.alpha(0.18))
            }
            paperGrain(ctx, CGRect(x: 0, y: 0, width: W, height: H), px: scale, density: 0.012, seed: 77)
        }
    }

    /// Tileable paper texture for UI labels.
    public static func paperTile(size: Int, scale: CGFloat, base: RGB = Palette.paperLight) -> CGImage {
        Draw.image(width: size, height: size) { ctx in
            ctx.setFillColor(base.cg)
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            paperGrain(ctx, CGRect(x: 0, y: 0, width: size, height: size), px: scale, density: 0.03, seed: 123)
        }
    }

    // MARK: Crate

    /// Crate interior (drawn behind fruit). `ppu` = pixels per game unit.
    public static func crateBack(ppu: CGFloat, metrics m: CrateMetrics = .init()) -> CGImage {
        let o = m.outer
        return Draw.image(width: Int(o.width * ppu), height: Int(o.height * ppu)) { ctx in
            ctx.scaleBy(x: ppu, y: ppu)
            ctx.translateBy(x: -o.minX, y: -o.minY)
            let inner = CGRect(x: 0, y: 0, width: m.width, height: m.wallHeight)
            // Soft drop shadow of the crate onto the paper (flat, offset, printed look).
            Draw.fill(ctx, CGPath(roundedRect: o.offsetBy(dx: 1.4, dy: -1.4).insetBy(dx: 0.3, dy: 0.6), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil), Palette.plum.alpha(0.12))
            Draw.fill(ctx, CGPath(rect: inner, transform: nil), Palette.interior)
            // Back slats: faint seams and grain.
            let slatH: CGFloat = 18.6
            var y: CGFloat = slatH
            while y < m.wallHeight - 1 {
                Draw.fill(ctx, CGPath(rect: CGRect(x: 0, y: y - 0.35, width: m.width, height: 0.7), transform: nil), Palette.woodDark.alpha(0.13))
                y += slatH
            }
            var rng = ArtRandom(5)
            ctx.saveGState()
            ctx.clip(to: inner)
            for _ in 0 ..< 60 {
                let yy = rng.range(0, m.wallHeight), xx = rng.range(-10, m.width)
                let l = rng.range(10, 30)
                Draw.stroke(ctx, Draw.quad(CGPoint(x: xx, y: yy), CGPoint(x: xx + l / 2, y: yy + rng.range(-0.6, 0.6)), CGPoint(x: xx + l, y: yy)), Palette.woodDark.alpha(0.06), 0.3)
            }
            ctx.restoreGState()
            // Inner shadow under the front frame for depth.
            Draw.fill(ctx, CGPath(rect: CGRect(x: 0, y: m.wallHeight - 2.2, width: m.width, height: 2.2), transform: nil), Palette.woodDark.alpha(0.1))
            Draw.fill(ctx, CGPath(rect: CGRect(x: 0, y: 0, width: 2.4, height: m.wallHeight), transform: nil), Palette.woodDark.alpha(0.08))
            paperGrain(ctx, inner, px: 1 / ppu, density: 0.02, seed: 9)
        }
    }

    /// Wooden walls and floor plank (drawn in front of fruit, overlapping the interior by `lip`).
    public static func crateFront(ppu: CGFloat, outline: CGFloat, metrics m: CrateMetrics = .init()) -> CGImage {
        let o = m.outer
        return Draw.image(width: Int(o.width * ppu), height: Int(o.height * ppu)) { ctx in
            ctx.scaleBy(x: ppu, y: ppu)
            ctx.translateBy(x: -o.minX, y: -o.minY)
            let ow = outline / ppu
            let t = m.wallThickness, f = m.floorThickness, lip = m.lip
            func plank(_ r: CGRect, seed: UInt64, vertical: Bool) {
                let path = CGPath(roundedRect: r, cornerWidth: 0.9, cornerHeight: 0.9, transform: nil)
                Draw.fill(ctx, path, Palette.paperLight)
                ctx.saveGState()
                ctx.translateBy(x: ow * 0.42, y: -ow * 0.42)
                ctx.addPath(path)
                ctx.clip()
                Draw.fill(ctx, path, Palette.wood)
                // Shadow edge and highlight edge.
                if vertical {
                    Draw.fill(ctx, CGPath(rect: CGRect(x: r.maxX - r.width * 0.28, y: r.minY, width: r.width * 0.28, height: r.height), transform: nil), Palette.woodDark)
                    Draw.fill(ctx, CGPath(rect: CGRect(x: r.minX + r.width * 0.12, y: r.minY, width: r.width * 0.12, height: r.height), transform: nil), Palette.woodLight)
                } else {
                    Draw.fill(ctx, CGPath(rect: CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height * 0.3), transform: nil), Palette.woodDark)
                    Draw.fill(ctx, CGPath(rect: CGRect(x: r.minX, y: r.maxY - r.height * 0.24, width: r.width, height: r.height * 0.1), transform: nil), Palette.woodLight)
                }
                // Grain lines.
                var rng = ArtRandom(seed)
                for _ in 0 ..< Int((vertical ? r.height : r.width) / 6) {
                    if vertical {
                        let x = rng.range(r.minX + 0.8, r.maxX - 0.8), y0 = rng.range(r.minY, r.maxY - 10)
                        let l = rng.range(6, 22)
                        Draw.stroke(ctx, Draw.quad(CGPoint(x: x, y: y0), CGPoint(x: x + rng.range(-0.8, 0.8), y: y0 + l / 2), CGPoint(x: x, y: y0 + l)), Palette.woodDark.mix(Palette.plum, 0.2).alpha(0.55), ow * 0.45)
                    } else {
                        let y = rng.range(r.minY + 0.8, r.maxY - 0.8), x0 = rng.range(r.minX, r.maxX - 10)
                        let l = rng.range(8, 26)
                        Draw.stroke(ctx, Draw.quad(CGPoint(x: x0, y: y), CGPoint(x: x0 + l / 2, y: y + rng.range(-0.8, 0.8)), CGPoint(x: x0 + l, y: y)), Palette.woodDark.mix(Palette.plum, 0.2).alpha(0.55), ow * 0.45)
                    }
                }
                // A knot.
                let k = CGPoint(x: rng.range(r.minX + 1.5, r.maxX - 1.5), y: rng.range(r.minY + 1.5, r.maxY - 1.5))
                Draw.stroke(ctx, Draw.ellipse(k, vertical ? 0.7 : 1.6, vertical ? 1.6 : 0.7), Palette.woodDark.mix(Palette.plum, 0.3).alpha(0.6), ow * 0.5)
                ctx.restoreGState()
                SceneArt.paperGrain(ctx, r, px: 1 / ppu, density: 0.03, seed: seed)
                Draw.stroke(ctx, path, Palette.plum, ow)
            }
            func nail(_ p: CGPoint) {
                let r: CGFloat = 0.75
                Draw.fill(ctx, Draw.circle(p, r), Palette.plum.mix(Palette.woodDark, 0.35))
                Draw.fill(ctx, Draw.circle(CGPoint(x: p.x - r * 0.3, y: p.y + r * 0.3), r * 0.35), Palette.woodLight)
            }
            // Floor plank (front face).
            let floor = CGRect(x: -t, y: -f, width: m.width + 2 * t, height: f + lip)
            plank(floor, seed: 21, vertical: false)
            // Side posts.
            let left = CGRect(x: -t, y: -f, width: t + lip, height: m.wallHeight + f + 1.5)
            let right = CGRect(x: m.width - lip, y: -f, width: t + lip, height: m.wallHeight + f + 1.5)
            plank(left, seed: 31, vertical: true)
            plank(right, seed: 41, vertical: true)
            for r in [left, right] {
                let cx = r.midX
                nail(CGPoint(x: cx, y: r.maxY - 2.6))
                nail(CGPoint(x: cx, y: r.minY + 2.6))
                nail(CGPoint(x: cx, y: r.midY + 10))
            }
            nail(CGPoint(x: m.width * 0.33, y: -f / 2 + lip / 2))
            nail(CGPoint(x: m.width * 0.67, y: -f / 2 + lip / 2))
        }
    }

    // MARK: Particles

    /// Flat juice drop (teardrop pointing up), white so it can be tinted.
    public static func juiceDrop(size: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let r = CGFloat(s) / 2
            ctx.translateBy(x: r, y: r)
            ctx.scaleBy(x: r, y: r)
            let p = Draw.symmetric(start: CGPoint(x: 0, y: 0.98), [
                (CGPoint(x: 0.15, y: 0.6), CGPoint(x: 0.62, y: 0.1), CGPoint(x: 0.62, y: -0.32)),
                (CGPoint(x: 0.62, y: -0.72), CGPoint(x: 0.3, y: -0.96), CGPoint(x: 0, y: -0.96)),
            ])
            Draw.fill(ctx, p, RGB(0xFFFFFF))
        }
    }

    /// Watermelon seed.
    public static func seed(size: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let r = CGFloat(s) / 2
            ctx.translateBy(x: r, y: r)
            ctx.scaleBy(x: r, y: r)
            let p = Draw.symmetric(start: CGPoint(x: 0, y: 0.95), [
                (CGPoint(x: 0.25, y: 0.75), CGPoint(x: 0.55, y: 0.0), CGPoint(x: 0.5, y: -0.4)),
                (CGPoint(x: 0.45, y: -0.8), CGPoint(x: 0.2, y: -0.95), CGPoint(x: 0, y: -0.95)),
            ])
            Draw.fill(ctx, p, Palette.plum)
            Draw.fill(ctx, Draw.ellipse(CGPoint(x: -0.15, y: 0.1), 0.1, 0.3), Palette.paperLight.alpha(0.5))
        }
    }

    /// Paper confetti rectangle, white for tinting.
    public static func confetti(size: CGFloat) -> CGImage {
        let w = Int(size.rounded(.up)), h = Int((size * 0.55).rounded(.up))
        return Draw.image(width: w, height: h) { ctx in
            ctx.setFillColor(RGB(0xFFFFFF).cg)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    /// Soft round dot, white for tinting (aim guide).
    public static func dot(size: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            ctx.setFillColor(RGB(0xFFFFFF).cg)
            ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: s, height: s))
        }
    }

    /// Dashed overflow line segment (white for tinting), `length` × `thickness` px.
    public static func dash(length: CGFloat, thickness: CGFloat) -> CGImage {
        Draw.image(width: Int(length.rounded(.up)), height: Int(thickness.rounded(.up))) { ctx in
            let p = CGPath(roundedRect: CGRect(x: 0, y: 0, width: length, height: thickness), cornerWidth: thickness / 2, cornerHeight: thickness / 2, transform: nil)
            Draw.fill(ctx, p, RGB(0xFFFFFF))
        }
    }
}
