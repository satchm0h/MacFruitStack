import CoreGraphics
import Foundation

/// Shape symbols that identify each fruit without color (spec 8.4, X-1).
public enum SymbolArt {
    public static let names = ["Dot", "Triangle", "Three dots", "Ring", "Four-point star", "Heart",
                               "Teardrop", "Crescent", "Diamond", "Grid", "Zigzag"]

    /// Symbol path in unit space (fits inside radius ~0.62).
    public static func path(tier: Int) -> CGPath {
        let p = CGMutablePath()
        switch tier {
        case 1:
            p.addPath(Draw.circle(.zero, 0.3))
        case 2:
            p.move(to: CGPoint(x: 0, y: 0.52))
            p.addLine(to: CGPoint(x: 0.5, y: -0.36))
            p.addLine(to: CGPoint(x: -0.5, y: -0.36))
            p.closeSubpath()
        case 3:
            for a in [CGFloat.pi / 2, .pi / 2 + 2 * .pi / 3, .pi / 2 + 4 * .pi / 3] {
                p.addPath(Draw.circle(CGPoint(x: cos(a) * 0.3, y: sin(a) * 0.3 - 0.02), 0.19))
            }
        case 4:
            p.addPath(Draw.circle(.zero, 0.5))
            p.addPath(Draw.circle(.zero, 0.27))
        case 5:
            p.addPath(Draw.star(center: .zero, points: 4, outer: 0.6, inner: 0.2))
        case 6:
            p.addPath(Draw.symmetric(start: CGPoint(x: 0, y: 0.26), [
                (CGPoint(x: 0.12, y: 0.55), CGPoint(x: 0.58, y: 0.56), CGPoint(x: 0.56, y: 0.16)),
                (CGPoint(x: 0.54, y: -0.12), CGPoint(x: 0.2, y: -0.3), CGPoint(x: 0, y: -0.52)),
            ]))
        case 7:
            p.addPath(Draw.symmetric(start: CGPoint(x: 0, y: 0.58), [
                (CGPoint(x: 0.12, y: 0.4), CGPoint(x: 0.42, y: 0.06), CGPoint(x: 0.42, y: -0.18)),
                (CGPoint(x: 0.42, y: -0.42), CGPoint(x: 0.22, y: -0.56), CGPoint(x: 0, y: -0.56)),
            ]))
        case 8:
            let outer = Draw.circle(.zero, 0.52)
            let bite = Draw.circle(CGPoint(x: 0.24, y: 0.14), 0.44)
            p.addPath(outer.subtracting(bite))
        case 9:
            p.move(to: CGPoint(x: 0, y: 0.6))
            p.addLine(to: CGPoint(x: 0.42, y: 0))
            p.addLine(to: CGPoint(x: 0, y: -0.6))
            p.addLine(to: CGPoint(x: -0.42, y: 0))
            p.closeSubpath()
        case 10:
            let box = CGMutablePath()
            box.addRect(CGRect(x: -0.46, y: -0.46, width: 0.92, height: 0.92))
            let holes = CGMutablePath()
            for i in 0 ..< 3 {
                for j in 0 ..< 3 {
                    holes.addRect(CGRect(x: -0.36 + CGFloat(i) * 0.26, y: -0.36 + CGFloat(j) * 0.26, width: 0.2, height: 0.2))
                }
            }
            p.addPath(box.subtracting(holes))
        default:
            let z = CGMutablePath()
            z.addLines(between: [CGPoint(x: -0.55, y: 0.18), CGPoint(x: -0.28, y: -0.22), CGPoint(x: 0, y: 0.18),
                                 CGPoint(x: 0.28, y: -0.22), CGPoint(x: 0.55, y: 0.18)])
            p.addPath(z.copy(strokingWithWidth: 0.2, lineCap: .round, lineJoin: .miter, miterLimit: 4))
        }
        return p
    }

    /// A small cream badge with the plum symbol, drawn upright. `size` and `outline` are in pixels.
    public static func badge(tier: Int, size: CGFloat, outline: CGFloat) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let r = CGFloat(s) / 2
            ctx.translateBy(x: r, y: r)
            ctx.scaleBy(x: r, y: r)
            let ow = outline / r
            Draw.fill(ctx, Draw.circle(.zero, 1 - ow / 2), Palette.cream)
            Draw.stroke(ctx, Draw.circle(.zero, 1 - ow / 2), Palette.plum, ow)
            ctx.addPath(path(tier: tier))
            ctx.setFillColor(Palette.plum.cg)
            ctx.fillPath(using: .evenOdd)
        }
    }

    /// Plain symbol for UI use.
    public static func image(tier: Int, size: CGFloat, color: RGB = Palette.plum) -> CGImage {
        let s = Int(size.rounded(.up))
        return Draw.image(width: s, height: s) { ctx in
            let r = CGFloat(s) / 2
            ctx.translateBy(x: r, y: r)
            ctx.scaleBy(x: r / 0.62, y: r / 0.62)
            ctx.addPath(path(tier: tier))
            ctx.setFillColor(color.cg)
            ctx.fillPath(using: .evenOdd)
        }
    }
}
