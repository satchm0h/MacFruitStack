import CoreGraphics
import Foundation
import FruitStackArt
import ImageIO
import UniformTypeIdentifiers

/// Renders art previews and the app icon.
///   art-export sheet <out.png> [pointsPerUnit]
///   art-export icon <dir>
///   art-export fruits <dir>

func writePNG(_ img: CGImage, _ path: String) {
    let url = URL(fileURLWithPath: path)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
}

let diameters: [CGFloat] = [6, 8, 11, 13, 16, 20, 24, 28, 33, 40, 48]
let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "sheet"

switch mode {
case "sheet":
    let out = args.count > 2 ? args[2] : "/tmp/fruit-sheet.png"
    let ppu = args.count > 3 ? CGFloat(Double(args[3]) ?? 9) : 9 // pixels per unit
    let outline: CGFloat = 4
    let pad: CGFloat = 30
    let rowH = diameters.max()! * ppu * 1.75 + pad
    let width = Int(diameters.reduce(0) { $0 + $1 * ppu * 1.6 } + pad * 12)
    let height = Int(rowH * 4 + pad)
    let img = Draw.image(width: width, height: height) { ctx in
        ctx.setFillColor(Palette.interior.cg)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let styles: [(FruitStyle, Bool)] = [(.normal, false), (.normal, true), (.silhouette, false), (.outline, false)]
        for (row, (style, symbols)) in styles.enumerated() {
            var x = pad
            let baseY = CGFloat(height) - CGFloat(row + 1) * rowH + pad
            for (i, d) in diameters.enumerated() {
                let r = d * ppu / 2
                let fruit = FruitArt.image(tier: i + 1, radius: r, outline: outline, style: style)
                let size = CGFloat(fruit.width)
                let cx = x + r * 1.6 / 2 * 2 / 2 + r * 0.3
                let cy = baseY + r
                ctx.draw(fruit, in: CGRect(x: cx - size / 2, y: cy - size / 2, width: size, height: size))
                if symbols {
                    let bs = max(28, min(56, d * ppu * 0.5))
                    let b = SymbolArt.badge(tier: i + 1, size: bs, outline: 3)
                    ctx.draw(b, in: CGRect(x: cx - bs / 2, y: cy - bs / 2, width: bs, height: bs))
                }
                // Collision circle guide on the silhouette row.
                if style == .silhouette {
                    ctx.setStrokeColor(Palette.danger.cg)
                    ctx.setLineWidth(1)
                    ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
                }
                x += d * ppu * 1.6 + pad
            }
        }
    }
    writePNG(img, out)
    print("wrote \(out) \(width)x\(height)")
case "fruits":
    let dir = args.count > 2 ? args[2] : "/tmp/fruits"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for t in 1 ... 11 {
        writePNG(FruitArt.image(tier: t, radius: 256, outline: 14), "\(dir)/fruit_\(t).png")
    }
    print("wrote \(dir)")
case "neon-icon":
    let dir = args.count > 2 ? args[2] : "/tmp/neon-icon"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for s in [16, 32, 64, 128, 256, 512, 1024] {
        writePNG(NeonArt.icon(size: CGFloat(s)), "\(dir)/icon_\(s).png")
    }
    print("wrote \(dir)")
case "icon":
    let dir = args.count > 2 ? args[2] : "/tmp/icon"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for s in [16, 32, 64, 128, 256, 512, 1024] {
        writePNG(IconArt.icon(size: CGFloat(s)), "\(dir)/icon_\(s).png")
    }
    print("wrote \(dir)")
case "scene":
    let out = args.count > 2 ? args[2] : "/tmp/scene.png"
    let ppu: CGFloat = 9, W = 1800, H = 1700
    let bg = SceneArt.background(width: W, height: H, scale: 2)
    let m = SceneArt.CrateMetrics()
    let back = SceneArt.crateBack(ppu: ppu)
    let front = SceneArt.crateFront(ppu: ppu, outline: 4)
    let img = Draw.image(width: W, height: H) { ctx in
        ctx.draw(bg, in: CGRect(x: 0, y: 0, width: W, height: H))
        let ox = (CGFloat(W) - m.outer.width * ppu) / 2, oy: CGFloat = 120
        func u(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + (x - m.outer.minX) * ppu, y: oy + (y - m.outer.minY) * ppu) }
        ctx.draw(back, in: CGRect(x: ox, y: oy, width: CGFloat(back.width), height: CGFloat(back.height)))
        let pile: [(Int, CGFloat, CGFloat)] = [(11, 24, 24), (10, 68, 20), (9, 91.5 - 8, 16.5 + 38), (8, 40, 60), (7, 17, 62), (6, 66, 58), (5, 52, 82), (4, 32, 84), (3, 80, 76), (2, 15, 82), (1, 22, 89), (6, 88, 100), (2, 44, 96), (1, 60, 95)]
        for (t, x, y) in pile {
            let r = diameters[t - 1] / 2 * ppu
            let f = FruitArt.image(tier: t, radius: r, outline: 4)
            let c = u(x, y), sz = CGFloat(f.width)
            ctx.draw(f, in: CGRect(x: c.x - sz / 2, y: c.y - sz / 2, width: sz, height: sz))
        }
        // Overflow line.
        for i in stride(from: 0, to: 100, by: 4) {
            let a = u(CGFloat(i) + 0.6, 115), b = u(CGFloat(i) + 2.6, 115)
            ctx.setFillColor(Palette.plum.alpha(0.35).cg)
            ctx.fill(CGRect(x: a.x, y: a.y - 3, width: b.x - a.x, height: 6))
        }
        ctx.draw(front, in: CGRect(x: ox, y: oy, width: CGFloat(front.width), height: CGFloat(front.height)))
        let held = FruitArt.image(tier: 4, radius: 6.5 * ppu, outline: 4)
        let hc = u(50, 140)
        ctx.draw(held, in: CGRect(x: hc.x - CGFloat(held.width) / 2, y: hc.y - CGFloat(held.height) / 2, width: CGFloat(held.width), height: CGFloat(held.height)))
    }
    writePNG(img, out)
    writePNG(IconArt.icon(size: 512), "/tmp/icon512.png")
    print("wrote \(out)")
case "neon-theme":
    // Writes the Neon Grid theme as plain image files, exactly like a user theme.
    let dir = args.count > 2 ? args[2] : "/tmp/neon-grid"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let ppu: CGFloat = 14 // reference pixels per game unit
    for t in 1 ... 11 {
        let r = diameters[t - 1] / 2 * ppu
        writePNG(FruitArt.image(tier: t, radius: r, outline: 4, style: .neon), "\(dir)/fruit_\(String(format: "%02d", t)).png")
        writePNG(NeonArt.badge(tier: t, size: 96), "\(dir)/symbol_\(String(format: "%02d", t)).png")
    }
    writePNG(NeonArt.crateBack(ppu: 16), "\(dir)/crate_back.png")
    writePNG(NeonArt.crateFront(ppu: 16), "\(dir)/crate_front.png")
    writePNG(NeonArt.background(width: 2880, height: 1800, scale: 2), "\(dir)/background.png")
    writePNG(NeonArt.spark(size: 64), "\(dir)/particle_juice.png")
    writePNG(NeonArt.shard(size: 48), "\(dir)/particle_seed.png")
    writePNG(NeonArt.streak(size: 48), "\(dir)/particle_confetti.png")
    writePNG(NeonArt.cardTile(size: 256, scale: 2), "\(dir)/paper.png")
    writePNG(NeonArt.icon(size: 1024), "\(dir)/icon.png")
    print("wrote \(dir)")
case "neon-sheet":
    let out = args.count > 2 ? args[2] : "/tmp/neon-sheet.png"
    let ppu: CGFloat = 9
    let W = 1800, H = 900
    let img = Draw.image(width: W, height: H) { ctx in
        ctx.draw(NeonArt.background(width: W, height: H, scale: 1), in: CGRect(x: 0, y: 0, width: W, height: H))
        var x: CGFloat = 30
        for (i, d) in diameters.enumerated() {
            let r = d * ppu / 2
            let f = FruitArt.image(tier: i + 1, radius: r, outline: 3, style: .neon)
            let sz = CGFloat(f.width)
            ctx.setBlendMode(.plusLighter)
            ctx.draw(f, in: CGRect(x: x + r - sz / 2, y: 500 - sz / 2 + r * 0.0, width: sz, height: sz))
            ctx.setBlendMode(.normal)
            x += d * ppu + 18
        }
    }
    writePNG(img, out)
    print("wrote \(out)")
default:
    print("usage: art-export sheet|fruits|icon <out>")
}
