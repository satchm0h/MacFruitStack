import CoreGraphics
import Foundation

/// "Dead Harvest" theme art: rotting, stitched-up fruit in a rusted quarantine bin under a
/// smog-choked, ruined skyline. Runs only at export time (`art-export zombie-theme`); the game
/// loads the resulting files like any user theme.
public enum ZombieArt {
    // Palette.
    public static let ink = RGB(0x0E100A)
    public static let bone = RGB(0xE6E1C5)
    public static let toxic = RGB(0x8DBE3F)
    public static let blood = RGB(0xE5534B)
    public static let rust = RGB(0x7A4420)
    static let bruise = RGB(0x2E2216)
    static let moldBase = RGB(0x9FB07A)
    static let moldFuzz = RGB(0xDDE5C4)
    static let hole = RGB(0x150E08)
    static let holeRim = RGB(0x5A4026)

    /// Slime-juice colors (tier - 1): sickly versions of each fruit, bright enough to read on dark.
    public static let juice: [RGB] = [
        RGB(0xC2414A), RGB(0xD0573D), RGB(0x9A6FB8), RGB(0xD9A63C), RGB(0xD27A33), RGB(0xC9463A),
        RGB(0xB9CC52), RGB(0xD9928A), RGB(0xE0CB55), RGB(0xA8D17A), RGB(0x8CC152),
    ]

    /// Drains a color toward grey and sickly olive, and darkens it: the "rot" filter.
    public static func rot(_ c: RGB) -> RGB {
        var c = c
        // Leaves and stems wither: greens turn a dead brown.
        if c.g > c.r * 1.08 && c.g > c.b * 1.15 && c.g < 0.85 {
            c = c.mix(RGB(0x6B5530, alpha: c.a), 0.55)
        }
        let g = 0.3 * c.r + 0.59 * c.g + 0.11 * c.b
        var m = c.mix(RGB(r: g, g: g, b: g, a: c.a), 0.5)
        m = m.mix(RGB(0x6B7A3A, alpha: c.a), 0.2)
        return RGB(r: m.r * 0.84, g: m.g * 0.86, b: m.b * 0.74, a: c.a)
    }

    // MARK: Fruit decay (unit space; clipped to the part by the caller)

    /// Irregular rounded blob.
    static func blob(_ c: CGPoint, _ r: CGFloat, _ rng: inout ArtRandom, lobes: Int = 9, wobble: CGFloat = 0.28) -> CGPath {
        var pts: [CGPoint] = []
        for i in 0 ..< lobes {
            let a = CGFloat(i) / CGFloat(lobes) * 2 * .pi
            let rr = r * (1 - wobble + rng.unit() * wobble * 2)
            pts.append(CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr))
        }
        let p = CGMutablePath()
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        p.move(to: mid(pts[lobes - 1], pts[0]))
        for i in 0 ..< lobes {
            p.addQuadCurve(to: mid(pts[i], pts[(i + 1) % lobes]), control: pts[i])
        }
        p.closeSubpath()
        return p
    }

    private static func fill(_ ctx: CGContext, _ path: CGPath, _ c: RGB) {
        ctx.addPath(path)
        ctx.setFillColor(c.cg)
        ctx.fillPath()
    }

    /// Bruises, mold and worm holes, scaled to the part.
    static func decay(_ ctx: CGContext, _ path: CGPath, pen: FruitArt.Pen) {
        let box = path.boundingBoxOfPath
        let size = max(box.width, box.height)
        let big = size > 1.2
        var rng = pen.rng
        defer { pen.rng = rng }
        func spot(_ margin: CGFloat) -> CGPoint {
            CGPoint(x: box.midX + (rng.unit() - 0.5) * box.width * margin,
                    y: box.midY + (rng.unit() - 0.5) * box.height * margin)
        }
        // Bruises: dark soft patches, one with a faint rim.
        let bruises = big ? 2 : (rng.unit() < 0.45 ? 1 : 0)
        for _ in 0 ..< bruises {
            let c = spot(0.75), r = size * rng.range(0.08, 0.14)
            fill(ctx, blob(c, r * 1.3, &rng), bruise.alpha(0.18))
            fill(ctx, blob(c, r, &rng), bruise.alpha(0.42))
        }
        // Mold: a pale patch ringed with fuzzy spores.
        if rng.unit() < (big ? 0.95 : 0.3) {
            let c = spot(0.7), r = size * rng.range(0.09, 0.15)
            fill(ctx, blob(c, r, &rng, wobble: 0.35), moldBase.alpha(0.9))
            for _ in 0 ..< 14 {
                let a = rng.range(0, 2 * .pi), d = r * rng.range(0.4, 1.25)
                let sr = r * rng.range(0.1, 0.22)
                fill(ctx, Draw.circle(CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d), sr), moldFuzz.alpha(rng.range(0.6, 0.95)))
            }
        }
        // One worm hole, low on the fruit (a pair would read as eyes).
        if big && pen.tier >= 4 {
            do {
                let c = CGPoint(x: box.midX + rng.range(-0.3, 0.35) * box.width * 0.5,
                                y: box.midY - rng.range(0.15, 0.4) * box.height * 0.5)
                let r = size * rng.range(0.028, 0.04)
                fill(ctx, Draw.circle(c, r * 1.7), holeRim.alpha(0.7))
                fill(ctx, Draw.circle(c, r), hole)
            }
        }
    }

    /// A crude stitched scar across larger fruit (drawn at the key position).
    static func stitches(_ ctx: CGContext, _ path: CGPath, pen: FruitArt.Pen) {
        let box = path.boundingBoxOfPath
        guard max(box.width, box.height) > 1.2, pen.tier >= 4 else { return }
        var rng = pen.rng
        defer { pen.rng = rng }
        // A diagonal scar from the upper left toward the middle right (never a horizontal "mouth").
        let a0 = rng.range(1.95, 2.45), a1 = rng.range(-0.75, -0.35)
        let p0 = CGPoint(x: box.midX + cos(a0) * box.width * 0.38, y: box.midY + sin(a0) * box.height * 0.38)
        let p1 = CGPoint(x: box.midX + cos(a1) * box.width * 0.16, y: box.midY + sin(a1) * box.height * 0.16)
        let cp = CGPoint(x: (p0.x + p1.x) / 2 + rng.range(0.04, 0.14), y: (p0.y + p1.y) / 2 + rng.range(0.04, 0.14))
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let cut = CGMutablePath()
        cut.move(to: p0)
        cut.addQuadCurve(to: p1, control: cp)
        // Dark gash, then the thread.
        ctx.addPath(cut)
        ctx.setStrokeColor(RGB(0x2A1410, alpha: 0.85).cg)
        ctx.setLineWidth(pen.ow * 1.4)
        ctx.setLineCap(.round)
        ctx.strokePath()
        let n = 6
        let thread = CGMutablePath()
        for i in 1 ..< n {
            let t = CGFloat(i) / CGFloat(n)
            let x = (1 - t) * (1 - t) * p0.x + 2 * (1 - t) * t * cp.x + t * t * p1.x
            let y = (1 - t) * (1 - t) * p0.y + 2 * (1 - t) * t * cp.y + t * t * p1.y
            let dx = 2 * (1 - t) * (cp.x - p0.x) + 2 * t * (p1.x - cp.x)
            let dy = 2 * (1 - t) * (cp.y - p0.y) + 2 * t * (p1.y - cp.y)
            let len = max(0.0001, hypot(dx, dy))
            let nx = -dy / len * 0.09, ny = dx / len * 0.09
            let sk = rng.range(-0.02, 0.02)
            thread.move(to: CGPoint(x: x - nx + sk, y: y - ny))
            thread.addLine(to: CGPoint(x: x + nx - sk, y: y + ny))
        }
        ctx.addPath(thread)
        ctx.setStrokeColor(RGB(0xD9D2B0).cg)
        ctx.setLineWidth(pen.ow * 0.75)
        ctx.strokePath()
        ctx.addPath(thread)
        ctx.setStrokeColor(ink.alpha(0.6).cg)
        ctx.setLineWidth(pen.ow * 0.25)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: Background

    public static func background(width: Int, height: Int, scale s: CGFloat) -> CGImage {
        Draw.image(width: width, height: height) { ctx in
            let W = CGFloat(width), H = CGFloat(height)
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            var rng = ArtRandom(6661)
            // Smog sky: choked olive dark at the top, sickly haze at the horizon.
            let sky = CGGradient(colorsSpace: cs, colors: [RGB(0x55523A).cg, RGB(0x2C2F20).cg, RGB(0x12140D).cg] as CFArray,
                                 locations: [0, 0.45, 1])!
            ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: H * 0.2), end: CGPoint(x: 0, y: H), options: [.drawsBeforeStartLocation])
            // Pale sick moon behind the smog.
            let mc = CGPoint(x: W * 0.8, y: H * 0.78), mr = min(W, H) * 0.085
            let glow = CGGradient(colorsSpace: cs, colors: [RGB(0xCFCB9A, alpha: 0.22).cg, RGB(0xCFCB9A, alpha: 0).cg] as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(glow, startCenter: mc, startRadius: mr, endCenter: mc, endRadius: mr * 3.2, options: [])
            fill(ctx, Draw.circle(mc, mr), RGB(0xCFCB9A, alpha: 0.6))
            for _ in 0 ..< 7 {
                let c = CGPoint(x: mc.x + rng.range(-0.6, 0.6) * mr, y: mc.y + rng.range(-0.6, 0.6) * mr)
                fill(ctx, blob(c, mr * rng.range(0.08, 0.2), &rng), RGB(0x8F8B62, alpha: 0.35))
            }
            // Smog bands drifting across.
            for k in 0 ..< 5 {
                let y0 = H * (0.42 + 0.08 * CGFloat(k)) + rng.range(-20, 20) * s
                let band = CGMutablePath()
                band.move(to: CGPoint(x: 0, y: y0))
                var x: CGFloat = 0
                while x <= W {
                    band.addLine(to: CGPoint(x: x, y: y0 + sin(x / (140 * s) + CGFloat(k)) * 18 * s + 26 * s))
                    x += 12 * s
                }
                band.addLine(to: CGPoint(x: W, y: y0 - 30 * s))
                band.addLine(to: CGPoint(x: 0, y: y0 - 30 * s))
                band.closeSubpath()
                fill(ctx, band, RGB(0x77744E, alpha: rng.range(0.07, 0.14)))
            }
            // Ruined skyline, far layer.
            func skyline(base: CGFloat, minH: CGFloat, maxH: CGFloat, color: RGB, windows: RGB?, seed: UInt64) {
                var r = ArtRandom(seed)
                var x: CGFloat = -20 * s
                while x < W + 20 * s {
                    let bw = r.range(40, 110) * s
                    let bh = r.range(minH, maxH) * s
                    let top = base + bh
                    let p = CGMutablePath()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: top))
                    if r.unit() < 0.45 {
                        // Broken, jagged roofline.
                        var jx = x
                        while jx < x + bw {
                            jx = min(x + bw, jx + r.range(6, 18) * s)
                            p.addLine(to: CGPoint(x: jx, y: top - r.range(0, 0.35) * bh))
                        }
                    } else {
                        p.addLine(to: CGPoint(x: x + bw, y: top))
                    }
                    p.addLine(to: CGPoint(x: x + bw, y: 0))
                    p.closeSubpath()
                    fill(ctx, p, color)
                    if r.unit() < 0.25 {
                        // Bent antenna.
                        let ax = x + bw * r.range(0.3, 0.7)
                        let a = Draw.line([CGPoint(x: ax, y: top), CGPoint(x: ax + r.range(-8, 8) * s, y: top + r.range(20, 45) * s)])
                        ctx.addPath(a)
                        ctx.setStrokeColor(color.cg)
                        ctx.setLineWidth(2 * s)
                        ctx.strokePath()
                    }
                    if let win = windows {
                        var wy = base + 14 * s
                        while wy < top - 16 * s {
                            var wx = x + 8 * s
                            while wx < x + bw - 10 * s {
                                if r.unit() < 0.06 {
                                    fill(ctx, CGPath(rect: CGRect(x: wx, y: wy, width: 5 * s, height: 7 * s), transform: nil), win.alpha(r.range(0.25, 0.6)))
                                }
                                wx += 11 * s
                            }
                            wy += 15 * s
                        }
                    }
                    x += bw + r.range(-4, 10) * s
                }
            }
            skyline(base: H * 0.16, minH: 90, maxH: 300, color: RGB(0x2A2D21), windows: RGB(0xC8A64A), seed: 31)
            skyline(base: H * 0.1, minH: 40, maxH: 170, color: RGB(0x191B13), windows: RGB(0xB5703A), seed: 77)
            // Ground and rubble.
            let ground = CGMutablePath()
            ground.move(to: .zero)
            var gx: CGFloat = 0
            while gx <= W {
                ground.addLine(to: CGPoint(x: gx, y: H * 0.1 + rng.range(-6, 8) * s))
                gx += 24 * s
            }
            ground.addLine(to: CGPoint(x: W, y: 0))
            ground.closeSubpath()
            fill(ctx, ground, RGB(0x0F110B))
            // Barbed-wire fence.
            let fenceCol = RGB(0x0A0C07)
            let postTop = H * 0.1 + 70 * s
            var px: CGFloat = 20 * s
            while px < W {
                let lean = rng.range(-6, 6) * s
                let post = CGMutablePath()
                post.addLines(between: [CGPoint(x: px - 3 * s, y: 0), CGPoint(x: px - 3 * s + lean, y: postTop), CGPoint(x: px + 3 * s + lean, y: postTop), CGPoint(x: px + 3 * s, y: 0)])
                post.closeSubpath()
                fill(ctx, post, fenceCol)
                px += rng.range(110, 160) * s
            }
            for k in 0 ..< 3 {
                let wy = H * 0.1 + (22 + 20 * CGFloat(k)) * s
                let wire = CGMutablePath()
                wire.move(to: CGPoint(x: 0, y: wy))
                var x: CGFloat = 0
                while x < W {
                    x += 40 * s
                    wire.addLine(to: CGPoint(x: x, y: wy - abs(sin(x / (130 * s))) * 7 * s))
                }
                ctx.addPath(wire)
                ctx.setStrokeColor(fenceCol.cg)
                ctx.setLineWidth(1.6 * s)
                ctx.strokePath()
                var bx: CGFloat = rng.range(0, 14) * s
                while bx < W {
                    let by = wy - abs(sin(bx / (130 * s))) * 7 * s
                    let barb = CGMutablePath()
                    barb.move(to: CGPoint(x: bx - 3 * s, y: by - 3 * s)); barb.addLine(to: CGPoint(x: bx + 3 * s, y: by + 3 * s))
                    barb.move(to: CGPoint(x: bx - 3 * s, y: by + 3 * s)); barb.addLine(to: CGPoint(x: bx + 3 * s, y: by - 3 * s))
                    ctx.addPath(barb)
                    ctx.setLineWidth(1.2 * s)
                    ctx.strokePath()
                    bx += 18 * s
                }
            }
            // Falling ash.
            for _ in 0 ..< Int(W * H / (s * s) / 1800) {
                let d = s * rng.range(0.8, 2.4)
                ctx.setFillColor(RGB(0xD8D4B8, alpha: rng.range(0.06, 0.22)).cg)
                ctx.fillEllipse(in: CGRect(x: rng.range(0, W), y: rng.range(0, H), width: d, height: d * rng.range(0.5, 1)))
            }
            // Vignette.
            let vig = CGGradient(colorsSpace: cs, colors: [RGB(0x000000, alpha: 0).cg, RGB(0x000000, alpha: 0.55).cg] as CFArray, locations: [0.55, 1])!
            ctx.drawRadialGradient(vig, startCenter: CGPoint(x: W / 2, y: H / 2), startRadius: 0,
                                   endCenter: CGPoint(x: W / 2, y: H / 2), endRadius: hypot(W, H) / 2, options: [])
            SceneArt.paperGrain(ctx, CGRect(x: 0, y: 0, width: W, height: H), px: s, density: 0.01, seed: 13)
        }
    }

    // MARK: Crate: a rusted steel quarantine bin

    public static func crateBack(ppu: CGFloat, metrics m: SceneArt.CrateMetrics = .init()) -> CGImage {
        let o = m.outer
        return Draw.image(width: Int(o.width * ppu), height: Int(o.height * ppu)) { ctx in
            ctx.scaleBy(x: ppu, y: ppu)
            ctx.translateBy(x: -o.minX, y: -o.minY)
            var rng = ArtRandom(404)
            let inner = CGRect(x: 0, y: 0, width: m.width, height: m.wallHeight)
            // Mid-grey grimy steel: dark fruit read darker, pale fruit lighter, outlines stay visible.
            fill(ctx, CGPath(rect: inner, transform: nil), RGB(0x555A47))
            ctx.saveGState()
            ctx.clip(to: inner)
            // Corrugated steel.
            var x: CGFloat = 0
            while x < m.width {
                fill(ctx, CGPath(rect: CGRect(x: x, y: 0, width: 2, height: m.wallHeight), transform: nil), RGB(0x5E634F))
                fill(ctx, CGPath(rect: CGRect(x: x + 2, y: 0, width: 0.5, height: m.wallHeight), transform: nil), RGB(0x474B3B))
                x += 5
            }
            // Rust streaks running down from the rim.
            for _ in 0 ..< 9 {
                let sx = rng.range(2, m.width - 2), len = rng.range(18, 70), w = rng.range(1, 3.2)
                let p = CGMutablePath()
                p.move(to: CGPoint(x: sx - w / 2, y: m.wallHeight))
                p.addQuadCurve(to: CGPoint(x: sx + rng.range(-1, 1), y: m.wallHeight - len), control: CGPoint(x: sx - w * 0.3, y: m.wallHeight - len * 0.6))
                p.addQuadCurve(to: CGPoint(x: sx + w / 2, y: m.wallHeight), control: CGPoint(x: sx + w * 0.4, y: m.wallHeight - len * 0.5))
                p.closeSubpath()
                fill(ctx, p, rust.alpha(rng.range(0.2, 0.4)))
            }
            // Grime pooling at the bottom.
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let g = CGGradient(colorsSpace: cs, colors: [RGB(0x15170F, alpha: 0.6).cg, RGB(0x15170F, alpha: 0).cg] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 24), options: [])
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: m.wallHeight), end: CGPoint(x: 0, y: m.wallHeight - 8), options: [])
            ctx.restoreGState()
            SceneArt.paperGrain(ctx, inner, px: 1 / ppu, density: 0.03, seed: 21)
        }
    }

    public static func crateFront(ppu: CGFloat, outline: CGFloat, metrics m: SceneArt.CrateMetrics = .init()) -> CGImage {
        let o = m.outer
        return Draw.image(width: Int(o.width * ppu), height: Int(o.height * ppu)) { ctx in
            ctx.scaleBy(x: ppu, y: ppu)
            ctx.translateBy(x: -o.minX, y: -o.minY)
            let ow = outline / ppu
            let t = m.wallThickness, f = m.floorThickness, lip = m.lip
            var rng = ArtRandom(909)
            func steel(_ r: CGRect, vertical: Bool) {
                let path = CGPath(roundedRect: r, cornerWidth: 0.6, cornerHeight: 0.6, transform: nil)
                fill(ctx, path, RGB(0x4A4F3E))
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()
                if vertical {
                    fill(ctx, CGPath(rect: CGRect(x: r.maxX - r.width * 0.3, y: r.minY, width: r.width * 0.3, height: r.height), transform: nil), RGB(0x33372A))
                    fill(ctx, CGPath(rect: CGRect(x: r.minX + r.width * 0.12, y: r.minY, width: r.width * 0.1, height: r.height), transform: nil), RGB(0x6B705A))
                }
                // Rust patches.
                for _ in 0 ..< Int(max(r.width, r.height) / 12) {
                    let c = CGPoint(x: rng.range(r.minX, r.maxX), y: rng.range(r.minY, r.maxY))
                    let rr = rng.range(0.8, 2.2)
                    fill(ctx, blob(c, rr * 1.3, &rng), rust.mix(ink, 0.3).alpha(0.6))
                    fill(ctx, blob(c, rr, &rng), rust.alpha(0.85))
                }
                ctx.restoreGState()
                SceneArt.paperGrain(ctx, r, px: 1 / ppu, density: 0.05, seed: UInt64(r.minX * 10 + 500))
                ctx.addPath(path)
                ctx.setStrokeColor(ink.cg)
                ctx.setLineWidth(ow)
                ctx.strokePath()
            }
            func rivet(_ p: CGPoint) {
                fill(ctx, Draw.circle(p, 0.7), RGB(0x2A2D22))
                fill(ctx, Draw.circle(CGPoint(x: p.x - 0.22, y: p.y + 0.22), 0.25), RGB(0x8A8F77))
            }
            // Floor: worn hazard stripes.
            let floor = CGRect(x: -t, y: -f, width: m.width + 2 * t, height: f + lip)
            let fp = CGPath(roundedRect: floor, cornerWidth: 0.6, cornerHeight: 0.6, transform: nil)
            fill(ctx, fp, RGB(0xC9A227))
            ctx.saveGState()
            ctx.addPath(fp)
            ctx.clip()
            var sx = floor.minX - 20
            while sx < floor.maxX + 20 {
                let stripe = CGMutablePath()
                stripe.addLines(between: [CGPoint(x: sx, y: floor.minY), CGPoint(x: sx + 3, y: floor.minY), CGPoint(x: sx + 3 + f + lip, y: floor.maxY), CGPoint(x: sx + f + lip, y: floor.maxY)])
                stripe.closeSubpath()
                fill(ctx, stripe, RGB(0x15170F))
                sx += 6.5
            }
            for _ in 0 ..< 26 {
                let c = CGPoint(x: rng.range(floor.minX, floor.maxX), y: rng.range(floor.minY, floor.maxY))
                fill(ctx, blob(c, rng.range(0.6, 2.4), &rng), RGB(0x2B2418, alpha: rng.range(0.25, 0.55)))
            }
            ctx.restoreGState()
            SceneArt.paperGrain(ctx, floor, px: 1 / ppu, density: 0.06, seed: 88)
            ctx.addPath(fp)
            ctx.setStrokeColor(ink.cg)
            ctx.setLineWidth(ow)
            ctx.strokePath()
            // Posts.
            let left = CGRect(x: -t, y: -f, width: t + lip, height: m.wallHeight + f + 1.5)
            let right = CGRect(x: m.width - lip, y: -f, width: t + lip, height: m.wallHeight + f + 1.5)
            steel(left, vertical: true)
            steel(right, vertical: true)
            for r in [left, right] {
                var y = r.minY + 4
                while y < r.maxY - 2 {
                    rivet(CGPoint(x: r.midX, y: y))
                    y += 14
                }
            }
        }
    }

    // MARK: Particles, badges, UI, icon

    /// Slime drop (white; tinted by juice color).
    public static func slime(size: CGFloat) -> CGImage { SceneArt.juiceDrop(size: size) }

    /// Pale maggot (used for the two-watermelon "seed" burst; drawn in its own colors).
    public static func maggot(size: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let S = CGFloat(s)
            ctx.translateBy(x: S / 2, y: S / 2)
            ctx.rotate(by: 0.5)
            let body = CGPath(roundedRect: CGRect(x: -S * 0.42, y: -S * 0.15, width: S * 0.84, height: S * 0.3),
                              cornerWidth: S * 0.15, cornerHeight: S * 0.15, transform: nil)
            fill(ctx, body, RGB(0xEDE6C8))
            for i in 1 ..< 6 {
                let x = -S * 0.42 + CGFloat(i) * S * 0.14
                ctx.addPath(Draw.line([CGPoint(x: x, y: -S * 0.13), CGPoint(x: x, y: S * 0.13)]))
                ctx.setStrokeColor(RGB(0x8A8266).cg)
                ctx.setLineWidth(S * 0.03)
                ctx.strokePath()
            }
            ctx.addPath(body)
            ctx.setStrokeColor(RGB(0x5A5440).cg)
            ctx.setLineWidth(S * 0.04)
            ctx.strokePath()
            fill(ctx, Draw.circle(CGPoint(x: S * 0.34, y: 0), S * 0.05), ink)
        }
    }

    /// Torn ash flake (white; tinted).
    public static func ash(size: CGFloat) -> CGImage {
        let w = Int(size.rounded(.up)), h = Int((size * 0.55).rounded(.up))
        return Draw.image(width: w, height: h) { ctx in
            var rng = ArtRandom(12)
            let W = CGFloat(w), H = CGFloat(h)
            let p = CGMutablePath()
            p.addLines(between: [CGPoint(x: W * 0.05, y: H * rng.range(0.1, 0.4)), CGPoint(x: W * rng.range(0.4, 0.6), y: H * 0.02),
                                 CGPoint(x: W * 0.95, y: H * rng.range(0.2, 0.5)), CGPoint(x: W * rng.range(0.7, 0.9), y: H * 0.95),
                                 CGPoint(x: W * rng.range(0.2, 0.4), y: H * 0.9)])
            p.closeSubpath()
            fill(ctx, p, RGB(0xFFFFFF))
        }
    }

    public static func badge(tier: Int, size: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let r = CGFloat(s) / 2
            ctx.translateBy(x: r, y: r)
            ctx.scaleBy(x: r, y: r)
            fill(ctx, Draw.circle(.zero, 0.92), RGB(0x2A2E22))
            var rng = ArtRandom(UInt64(tier) * 17)
            for _ in 0 ..< 4 {
                fill(ctx, blob(CGPoint(x: rng.range(-0.6, 0.6), y: rng.range(-0.6, 0.6)), rng.range(0.08, 0.18), &rng), rust.alpha(0.55))
            }
            ctx.addPath(Draw.circle(.zero, 0.86))
            ctx.setStrokeColor(bone.cg)
            ctx.setLineWidth(0.09)
            ctx.strokePath()
            ctx.addPath(SymbolArt.path(tier: tier))
            ctx.setFillColor(bone.cg)
            ctx.fillPath(using: .evenOdd)
        }
    }

    /// Grimy dark card texture for the menus.
    public static func cardTile(size: Int, scale: CGFloat) -> CGImage {
        Draw.image(width: size, height: size) { ctx in
            fill(ctx, CGPath(rect: CGRect(x: 0, y: 0, width: size, height: size), transform: nil), RGB(0x1E2318))
            var rng = ArtRandom(55)
            for _ in 0 ..< 10 {
                let c = CGPoint(x: rng.range(0, CGFloat(size)), y: rng.range(0, CGFloat(size)))
                fill(ctx, blob(c, rng.range(14, 44) * scale, &rng), (rng.unit() < 0.5 ? RGB(0x000000) : RGB(0x8F8B62)).alpha(0.05))
            }
            SceneArt.paperGrain(ctx, CGRect(x: 0, y: 0, width: size, height: size), px: scale, density: 0.05, seed: 77)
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
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.draw(background(width: Int(tile.width), height: Int(tile.height), scale: max(0.5, S / 700)), in: tile)
            ctx.restoreGState()
            let r = tile.width * 0.28
            let wm = FruitArt.image(tier: 11, radius: r, outline: max(1, S * 0.012), style: .rotten)
            ctx.draw(wm, in: CGRect(x: tile.midX - CGFloat(wm.width) / 2 + tile.width * 0.05, y: tile.minY + tile.height * 0.47 - CGFloat(wm.height) / 2,
                                    width: CGFloat(wm.width), height: CGFloat(wm.height)))
            let ch = FruitArt.image(tier: 1, radius: r * 0.42, outline: max(1, S * 0.01), style: .rotten)
            ctx.draw(ch, in: CGRect(x: tile.minX + tile.width * 0.24 - CGFloat(ch.width) / 2, y: tile.minY + tile.height * 0.28 - CGFloat(ch.height) / 2,
                                    width: CGFloat(ch.width), height: CGFloat(ch.height)))
            ctx.addPath(path)
            ctx.setStrokeColor(ink.cg)
            ctx.setLineWidth(S * 0.014)
            ctx.strokePath()
            ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: S * 0.02, dy: S * 0.02), cornerWidth: radius * 0.9, cornerHeight: radius * 0.9, transform: nil))
            ctx.setStrokeColor(toxic.alpha(0.55).cg)
            ctx.setLineWidth(S * 0.006)
            ctx.strokePath()
        }
    }
}
