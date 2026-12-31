import CoreGraphics
import Foundation

/// Original app icon: a crate-label tile with a watermelon and a cherry.
public enum IconArt {
    public static func icon(size: CGFloat) -> CGImage {
        let s = Int(size)
        return Draw.image(width: s, height: s) { ctx in
            let S = CGFloat(s)
            // macOS icon grid: 824/1024 rounded tile centered, with a soft offset shadow.
            let inset = S * 100 / 1024
            let tile = CGRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset)
            let radius = tile.width * 0.225
            let ow = max(1, S * 0.012)
            let tilePath = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)
            Draw.fill(ctx, CGPath(roundedRect: tile.offsetBy(dx: 0, dy: -S * 0.012), cornerWidth: radius, cornerHeight: radius, transform: nil), Palette.plum.alpha(0.25))
            Draw.fill(ctx, tilePath, Palette.paper)
            ctx.saveGState()
            ctx.addPath(tilePath)
            ctx.clip()
            // Sunburst rays, crate-label style.
            let center = CGPoint(x: tile.midX, y: tile.midY - tile.height * 0.06)
            for i in 0 ..< 18 where i % 2 == 0 {
                let a0 = CGFloat(i) / 18 * 2 * .pi, a1 = CGFloat(i + 1) / 18 * 2 * .pi
                let p = CGMutablePath()
                p.move(to: center)
                p.addLine(to: CGPoint(x: center.x + cos(a0) * S, y: center.y + sin(a0) * S))
                p.addLine(to: CGPoint(x: center.x + cos(a1) * S, y: center.y + sin(a1) * S))
                p.closeSubpath()
                Draw.fill(ctx, p, Palette.mustard.alpha(0.28))
            }
            SceneArt.paperGrain(ctx, tile, px: max(0.5, S / 1024), density: 0.01, seed: 3)
            // Teal band along the bottom like a crate label.
            let band = CGRect(x: tile.minX, y: tile.minY, width: tile.width, height: tile.height * 0.2)
            Draw.fill(ctx, CGPath(rect: band, transform: nil), Palette.accent)
            Draw.stroke(ctx, Draw.line([CGPoint(x: tile.minX, y: band.maxY), CGPoint(x: tile.maxX, y: band.maxY)]), Palette.plum, ow)
            ctx.restoreGState()
            // Fruits.
            let wr = tile.width * 0.3
            let wm = FruitArt.image(tier: 11, radius: wr, outline: ow * 1.4)
            let wsz = CGFloat(wm.width)
            let wc = CGPoint(x: tile.midX + tile.width * 0.04, y: tile.minY + tile.height * 0.46)
            ctx.draw(wm, in: CGRect(x: wc.x - wsz / 2, y: wc.y - wsz / 2, width: wsz, height: wsz))
            let cr = tile.width * 0.12
            let ch = FruitArt.image(tier: 1, radius: cr, outline: ow * 1.2)
            let csz = CGFloat(ch.width)
            let cc = CGPoint(x: tile.minX + tile.width * 0.24, y: tile.minY + tile.height * 0.3)
            ctx.draw(ch, in: CGRect(x: cc.x - csz / 2, y: cc.y - csz / 2, width: csz, height: csz))
            Draw.stroke(ctx, tilePath, Palette.plum, ow * 1.2)
            // Inner label border.
            let innerTile = tile.insetBy(dx: tile.width * 0.045, dy: tile.width * 0.045)
            let ir = radius * 0.8
            ctx.saveGState()
            ctx.setLineDash(phase: 0, lengths: [ow * 2.5, ow * 2])
            Draw.stroke(ctx, CGPath(roundedRect: innerTile, cornerWidth: ir, cornerHeight: ir, transform: nil), Palette.plum.alpha(0.35), ow * 0.6, cap: .butt)
            ctx.restoreGState()
        }
    }
}
