import CoreGraphics
import Foundation

/// "Neon Grid" theme art: a dark synthwave night with everything drawn in glowing laser lines.
/// These generators only run at export time (`art-export neon-theme`); the game itself loads
/// the resulting PNGs like any user theme.
public enum NeonArt {
    public static let cyan = RGB(0x00E5FF)
    public static let magenta = RGB(0xFF2E9A)
    public static let violet = RGB(0x8A5CFF)
    public static let night = RGB(0x05060F)
    public static let navy = RGB(0x0B1033)

    /// One distinct laser color per fruit tier (tier - 1).
    public static let fruitColors: [RGB] = [
        RGB(0xFF3B6B), // cherry: hot pink-red
        RGB(0xFF5A3C), // strawberry: coral
        RGB(0xB56BFF), // grapes: violet
        RGB(0xFFB22E), // dekopon: amber
        RGB(0xFF7A1A), // persimmon: orange
        RGB(0xFF2E4D), // apple: red
        RGB(0xC6FF3D), // pear: lime
        RGB(0xFF8FD6), // peach: pink
        RGB(0xFFE83B), // pineapple: yellow
        RGB(0x4DFFC0), // melon: mint
        RGB(0x2DFF6E), // watermelon: green
    ]

    // MARK: Background

    public static func background(width: Int, height: Int, scale: CGFloat) -> CGImage {
        Draw.image(width: width, height: height) { ctx in
            let W = CGFloat(width), H = CGFloat(height)
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            // Night sky gradient.
            let sky = CGGradient(colorsSpace: cs, colors: [RGB(0x170A35).cg, RGB(0x0A0B22).cg, night.cg] as CFArray, locations: [0, 0.45, 1])!
            ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: H), options: [])
            let horizon = H * 0.3
            // Stars.
            var rng = ArtRandom(808)
            for _ in 0 ..< Int(W * H / (scale * scale) / 2600) {
                let x = rng.range(0, W), y = rng.range(horizon + 20 * scale, H)
                let s = scale * rng.range(0.6, 1.8)
                ctx.setFillColor(RGB(0xFFFFFF, alpha: rng.range(0.15, 0.6)).cg)
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s))
            }
            // Wireframe sun sinking behind the horizon.
            let sunR = min(W, H) * 0.2
            let sunC = CGPoint(x: W * 0.5, y: horizon + sunR * 0.35)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: horizon, width: W, height: H - horizon))
            let sunGrad = CGGradient(colorsSpace: cs, colors: [magenta.alpha(0.0).cg, magenta.alpha(0.16).cg, RGB(0xFF9A3C, alpha: 0.22).cg] as CFArray, locations: [0, 0.5, 1])!
            ctx.addEllipse(in: CGRect(x: sunC.x - sunR, y: sunC.y - sunR, width: sunR * 2, height: sunR * 2))
            ctx.clip()
            ctx.drawLinearGradient(sunGrad, start: CGPoint(x: 0, y: sunC.y - sunR), end: CGPoint(x: 0, y: sunC.y + sunR), options: [])
            ctx.restoreGState()
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: horizon, width: W, height: H - horizon))
            Draw.glowStroke(ctx, Draw.circle(sunC, sunR), magenta.alpha(0.5), width: 1.5 * scale, glow: 10 * scale)
            for k in 1 ... 6 {
                let y = sunC.y - sunR + CGFloat(k) * sunR * 0.16
                let half = sqrt(max(0, sunR * sunR - pow(y - sunC.y, 2)))
                Draw.glowStroke(ctx, Draw.line([CGPoint(x: sunC.x - half, y: y), CGPoint(x: sunC.x + half, y: y)]), magenta.alpha(0.35), width: 1.2 * scale, glow: 6 * scale)
            }
            ctx.restoreGState()
            // Horizon glow band.
            let band = CGGradient(colorsSpace: cs, colors: [magenta.alpha(0).cg, magenta.alpha(0.35).cg, magenta.alpha(0).cg] as CFArray, locations: [0, 0.5, 1])!
            ctx.drawLinearGradient(band, start: CGPoint(x: 0, y: horizon - 30 * scale), end: CGPoint(x: 0, y: horizon + 30 * scale), options: [])
            // Perspective grid floor.
            let vp = CGPoint(x: W * 0.5, y: horizon)
            let gridCol = violet.mix(cyan, 0.35)
            let count = 26
            for i in -count ... count {
                let xb = vp.x + CGFloat(i) * W / CGFloat(count) * 1.6
                let a = abs(CGFloat(i)) / CGFloat(count)
                Draw.glowStroke(ctx, Draw.line([vp, CGPoint(x: xb, y: 0)]), gridCol.alpha(0.32 - 0.18 * a), width: 1.1 * scale, glow: 5 * scale)
            }
            var t: CGFloat = 0.04
            while t < 1.2 {
                let y = horizon - horizon * t * t
                if y < 0 { break }
                Draw.glowStroke(ctx, Draw.line([CGPoint(x: 0, y: y), CGPoint(x: W, y: y)]), gridCol.alpha(0.12 + 0.25 * t), width: 1.1 * scale, glow: 5 * scale)
                t += 0.085
            }
            Draw.glowStroke(ctx, Draw.line([CGPoint(x: 0, y: horizon), CGPoint(x: W, y: horizon)]), magenta.alpha(0.8), width: 1.6 * scale, glow: 12 * scale)
            // Subtle scanlines.
            ctx.setFillColor(RGB(0x000000, alpha: 0.12).cg)
            var y: CGFloat = 0
            while y < H {
                ctx.fill(CGRect(x: 0, y: y, width: W, height: scale))
                y += 3 * scale
            }
        }
    }

    // MARK: Crate

    /// Dark glass interior with a faint measuring grid.
    public static func crateBack(ppu: CGFloat, metrics m: SceneArt.CrateMetrics = .init()) -> CGImage {
        let o = m.outer
        return Draw.image(width: Int(o.width * ppu), height: Int(o.height * ppu)) { ctx in
            ctx.scaleBy(x: ppu, y: ppu)
            ctx.translateBy(x: -o.minX, y: -o.minY)
            let inner = CGRect(x: 0, y: 0, width: m.width, height: m.wallHeight)
            Draw.fill(ctx, CGPath(rect: inner, transform: nil), RGB(0x060A1E, alpha: 0.86))
            ctx.saveGState()
            ctx.clip(to: inner)
            var x: CGFloat = 10
            while x < m.width {
                Draw.fill(ctx, CGPath(rect: CGRect(x: x - 0.06, y: 0, width: 0.12, height: m.wallHeight), transform: nil), cyan.alpha(0.07))
                x += 10
            }
            var y: CGFloat = 10
            while y < m.wallHeight {
                Draw.fill(ctx, CGPath(rect: CGRect(x: 0, y: y - 0.06, width: m.width, height: 0.12), transform: nil), cyan.alpha(0.07))
                y += 10
            }
            // Glow pooling along the floor.
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let g = CGGradient(colorsSpace: cs, colors: [cyan.alpha(0.14).cg, cyan.alpha(0).cg] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 22), options: [])
            ctx.restoreGState()
        }
    }

    /// Laser-line walls and floor with HUD tick marks.
    public static func crateFront(ppu: CGFloat, metrics m: SceneArt.CrateMetrics = .init()) -> CGImage {
        let o = m.outer
        return Draw.image(width: Int(o.width * ppu), height: Int(o.height * ppu)) { ctx in
            ctx.scaleBy(x: ppu, y: ppu)
            ctx.translateBy(x: -o.minX, y: -o.minY)
            let t = m.wallThickness, f = m.floorThickness, top = m.wallHeight
            let glow = ppu * 1.1
            let w: CGFloat = 0.45
            // Dark wall bodies.
            for r in [CGRect(x: -t, y: -f, width: t, height: top + f), CGRect(x: m.width, y: -f, width: t, height: top + f),
                      CGRect(x: 0, y: -f, width: m.width, height: f)] {
                Draw.fill(ctx, CGPath(rect: r, transform: nil), RGB(0x070B24, alpha: 0.92))
            }
            // Diagonal hatching inside the walls.
            ctx.saveGState()
            let hatch = CGMutablePath()
            hatch.addRect(CGRect(x: -t, y: -f, width: t, height: top + f))
            hatch.addRect(CGRect(x: m.width, y: -f, width: t, height: top + f))
            hatch.addRect(CGRect(x: 0, y: -f, width: m.width, height: f))
            ctx.addPath(hatch)
            ctx.clip()
            var k: CGFloat = -150
            while k < 260 {
                var shear = CGAffineTransform(a: 1, b: 0, c: 0.8, d: 1, tx: 0, ty: 0)
                Draw.fill(ctx, CGPath(rect: CGRect(x: k, y: -f, width: 0.25, height: 300), transform: &shear), violet.alpha(0.16))
                k += 2.4
            }
            ctx.restoreGState()
            // Outline: inner U and outer U.
            let inner = Draw.line([CGPoint(x: 0, y: top), CGPoint(x: 0, y: 0), CGPoint(x: m.width, y: 0), CGPoint(x: m.width, y: top)])
            let outer = Draw.line([CGPoint(x: -t, y: top), CGPoint(x: -t, y: -f), CGPoint(x: m.width + t, y: -f), CGPoint(x: m.width + t, y: top)])
            let caps = CGMutablePath()
            caps.addLines(between: [CGPoint(x: -t, y: top), CGPoint(x: 0, y: top)])
            caps.addLines(between: [CGPoint(x: m.width, y: top), CGPoint(x: m.width + t, y: top)])
            Draw.glowStroke(ctx, outer, violet, width: w * 0.8, glow: glow * 0.8)
            Draw.glowStroke(ctx, caps, cyan, width: w, glow: glow)
            Draw.glowStroke(ctx, inner, cyan, width: w, glow: glow)
            // Tick marks every 10 units, longer every 50.
            let ticks = CGMutablePath()
            var y: CGFloat = 10
            while y < top {
                let len: CGFloat = Int(y) % 50 == 0 ? 3.2 : 1.6
                ticks.move(to: CGPoint(x: -0.6, y: y)); ticks.addLine(to: CGPoint(x: -0.6 - len, y: y))
                ticks.move(to: CGPoint(x: m.width + 0.6, y: y)); ticks.addLine(to: CGPoint(x: m.width + 0.6 + len, y: y))
                y += 10
            }
            var x: CGFloat = 10
            while x < m.width {
                ticks.move(to: CGPoint(x: x, y: -1.2)); ticks.addLine(to: CGPoint(x: x, y: -2.6))
                x += 10
            }
            Draw.glowStroke(ctx, ticks, cyan.alpha(0.8), width: w * 0.5, glow: glow * 0.5)
            // Corner brackets.
            for (cx, cy, sx, sy) in [(-t, -f, 1.0, 1.0), (m.width + t, -f, -1.0, 1.0)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                let b = Draw.line([CGPoint(x: cx + sx * 5, y: cy - 0.9 * sy), CGPoint(x: cx - 0.9 * sx, y: cy - 0.9 * sy), CGPoint(x: cx - 0.9 * sx, y: cy + 5 * sy)])
                Draw.glowStroke(ctx, b, magenta, width: w * 0.8, glow: glow)
            }
        }
    }

    // MARK: Particles, badges, UI

    /// White radial spark (tinted per fruit by the game).
    public static func spark(size: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let g = CGGradient(colorsSpace: cs, colors: [RGB(0xFFFFFF).cg, RGB(0xFFFFFF, alpha: 0.55).cg, RGB(0xFFFFFF, alpha: 0).cg] as CFArray, locations: [0, 0.25, 1])!
            let c = CGPoint(x: CGFloat(s) / 2, y: CGFloat(s) / 2)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(s) / 2, options: [])
        }
    }

    /// Small white diamond spark.
    public static func shard(size: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let S = CGFloat(s)
            let p = CGMutablePath()
            p.addLines(between: [CGPoint(x: S / 2, y: S * 0.95), CGPoint(x: S * 0.72, y: S / 2), CGPoint(x: S / 2, y: S * 0.05), CGPoint(x: S * 0.28, y: S / 2)])
            p.closeSubpath()
            Draw.glowStroke(ctx, p, RGB(0xFFFFFF), width: S * 0.06, glow: S * 0.12)
        }
    }

    /// Short white laser dash.
    public static func streak(size: CGFloat) -> CGImage {
        let w = Int(size.rounded(.up)), h = Int((size * 0.55).rounded(.up))
        return Draw.image(width: w, height: h) { ctx in
            let p = Draw.line([CGPoint(x: CGFloat(w) * 0.2, y: CGFloat(h) / 2), CGPoint(x: CGFloat(w) * 0.8, y: CGFloat(h) / 2)])
            Draw.glowStroke(ctx, p, RGB(0xFFFFFF), width: CGFloat(h) * 0.18, glow: CGFloat(h) * 0.25)
        }
    }

    public static func badge(tier: Int, size: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let r = CGFloat(s) / 2
            ctx.translateBy(x: r, y: r)
            ctx.scaleBy(x: r, y: r)
            let c = fruitColors[max(0, min(10, tier - 1))]
            Draw.fill(ctx, Draw.circle(.zero, 0.9), RGB(0x060A1E, alpha: 0.92))
            Draw.glowStroke(ctx, Draw.circle(.zero, 0.86), c, width: 0.07, glow: size * 0.06)
            ctx.addPath(SymbolArt.path(tier: tier))
            ctx.setFillColor(c.mix(RGB(0xFFFFFF), 0.6).cg)
            ctx.fillPath(using: .evenOdd)
        }
    }

    /// Dark UI card texture with faint scanlines.
    public static func cardTile(size: Int, scale: CGFloat) -> CGImage {
        Draw.image(width: size, height: size) { ctx in
            ctx.setFillColor(RGB(0x0D1233).cg)
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            var y: CGFloat = 0
            while y < CGFloat(size) {
                ctx.setFillColor(RGB(0x00E5FF, alpha: 0.035).cg)
                ctx.fill(CGRect(x: 0, y: y, width: CGFloat(size), height: scale))
                y += 4 * scale
            }
            var rng = ArtRandom(31)
            for _ in 0 ..< size * size / 60 {
                ctx.setFillColor(RGB(0xFFFFFF, alpha: rng.range(0.01, 0.04)).cg)
                ctx.fill(CGRect(x: rng.range(0, CGFloat(size)), y: rng.range(0, CGFloat(size)), width: scale, height: scale))
            }
        }
    }

    public static func icon(size: CGFloat) -> CGImage {
        let s = Int(size)
        return Draw.image(width: s, height: s) { ctx in
            let S = CGFloat(s)
            let inset = S * 100 / 1024
            let tile = CGRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset)
            let radius = tile.width * 0.225
            let path = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(night.cg)
            ctx.fillPath()
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let bg = background(width: Int(tile.width), height: Int(tile.height), scale: S / 512)
            ctx.draw(bg, in: tile)
            ctx.restoreGState()
            let r = tile.width * 0.28
            let wm = FruitArt.image(tier: 11, radius: r, outline: S * 0.012, style: .neon)
            ctx.draw(wm, in: CGRect(x: tile.midX - CGFloat(wm.width) / 2 + tile.width * 0.05, y: tile.minY + tile.height * 0.5 - CGFloat(wm.height) / 2,
                                    width: CGFloat(wm.width), height: CGFloat(wm.height)))
            let ch = FruitArt.image(tier: 1, radius: r * 0.4, outline: S * 0.01, style: .neon)
            ctx.draw(ch, in: CGRect(x: tile.minX + tile.width * 0.24 - CGFloat(ch.width) / 2, y: tile.minY + tile.height * 0.3 - CGFloat(ch.height) / 2,
                                    width: CGFloat(ch.width), height: CGFloat(ch.height)))
            Draw.glowStroke(ctx, path, cyan, width: S * 0.008, glow: S * 0.02)
        }
    }
}
