import CoreGraphics
import CoreText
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
case "dmg-background":
    // art-export dmg-background <out-dir> <fonts-dir>
    // Writes background.png (660x420) and background@2x.png for the installer window.
    let dir = args.count > 2 ? args[2] : "/tmp/dmg"
    let fontsDir = args.count > 3 ? args[3] : "."
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for f in ["Orbitron.ttf", "Exo2.ttf"] {
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: fontsDir).appendingPathComponent(f) as CFURL, .process, nil)
    }
    for scale in [1, 2] {
        writePNG(DMGArt.background(scale: CGFloat(scale)), "\(dir)/background\(scale == 2 ? "@2x" : "").png")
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
case "theme-template":
    // art-export theme-template <dir> [classic|neon]
    // A complete, editable theme folder: every image at reference resolution, a theme.json with
    // every option, and README.txt with the exact geometry. Same layout the game's exporter uses.
    let dir = args.count > 2 ? args[2] : "/tmp/new-theme"
    let neon = args.count > 3 && args[3] == "neon"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let fruitPPU: CGFloat = 14, cratePPU: CGFloat = 16
    var fruitLines: [String] = []
    let names = ["Cherry", "Strawberry", "Grapes", "Dekopon", "Persimmon", "Apple", "Pear", "Peach", "Pineapple", "Melon", "Watermelon"]
    for t in 1 ... 11 {
        let r = diameters[t - 1] / 2 * fruitPPU
        let img = FruitArt.image(tier: t, radius: r, outline: 4, style: neon ? .neon : .normal)
        writePNG(img, "\(dir)/fruit_\(String(format: "%02d", t)).png")
        writePNG(neon ? NeonArt.badge(tier: t, size: 96) : SymbolArt.badge(tier: t, size: 96, outline: 3), "\(dir)/symbol_\(String(format: "%02d", t)).png")
        fruitLines.append("  fruit_\(String(format: "%02d", t)).png  \(names[t - 1]): \(img.width)x\(img.height) px, circle \(Int((2 * r).rounded())) px wide")
    }
    writePNG(neon ? NeonArt.crateBack(ppu: cratePPU) : SceneArt.crateBack(ppu: cratePPU), "\(dir)/crate_back.png")
    writePNG(neon ? NeonArt.crateFront(ppu: cratePPU) : SceneArt.crateFront(ppu: cratePPU, outline: 5), "\(dir)/crate_front.png")
    writePNG(neon ? NeonArt.background(width: 2880, height: 1800, scale: 2) : SceneArt.background(width: 2880, height: 1800, scale: 2), "\(dir)/background.png")
    writePNG(neon ? NeonArt.spark(size: 64) : SceneArt.juiceDrop(size: 64), "\(dir)/particle_juice.png")
    writePNG(neon ? NeonArt.shard(size: 48) : SceneArt.seed(size: 48), "\(dir)/particle_seed.png")
    writePNG(neon ? NeonArt.streak(size: 48) : SceneArt.confetti(size: 48), "\(dir)/particle_confetti.png")
    writePNG(neon ? NeonArt.cardTile(size: 256, scale: 2) : SceneArt.paperTile(size: 256, scale: 2), "\(dir)/paper.png")
    writePNG(neon ? NeonArt.icon(size: 512) : IconArt.icon(size: 512), "\(dir)/icon.png")
    // theme.json with every palette key (Classic defaults; Neon values come from neon-grid/theme.json).
    let p = PaletteSet()
    var colors: [String: String] = [:]
    for (k, kp) in PaletteSet.keys { colors[k] = p[keyPath: kp].hex }
    let manifest: [String: Any] = [
        "name": "New Theme", "author": "", "description": "", "version": 1,
        "fruitCircleFraction": Double(1 / FruitArt.canvasHalfExtent),
        "tintParticles": true,
        "blend": ["fruits": neon ? "add" : "alpha", "particles": neon ? "add" : "alpha", "crateFront": "alpha", "crateBack": "alpha"],
        "fonts": ["display": "LilitaOne", "body": "Nunito"],
        "colors": colors,
        "fruits": (0 ..< 11).map { ["name": names[$0], "juiceColor": (neon ? NeonArt.fruitColors[$0] : p.juice[$0]).hex] },
    ]
    let json = try! JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
    try! json.write(to: URL(fileURLWithPath: "\(dir)/theme.json"))
    let o = SceneArt.CrateMetrics().outer
    func cx(_ x: CGFloat) -> Int { Int(((x - o.minX) * cratePPU).rounded()) }
    func cy(_ y: CGFloat) -> Int { Int(((y - o.minY) * cratePPU).rounded()) }
    let readme = """
    FRUIT STACK THEME TEMPLATE
    Fruit images: square; collision circle centered, diameter = fruitCircleFraction x width (\(String(format: "%.4f", Double(1 / FruitArt.canvasHalfExtent)))).
    Drawn at \(Int(fruitPPU)) px per game unit:
    \(fruitLines.joined(separator: "\n"))
    Crate images: \(Int(o.width * cratePPU))x\(Int(o.height * cratePPU)) px (\(Int(cratePPU)) px/unit), both stretched over the same rectangle.
      Inside of the crate, pixels from the image's left / bottom: left wall x=\(cx(0)), right wall x=\(cx(100)), floor y=\(cy(0)), wall tops y=\(cy(130)), overflow line y=\(cy(115)).
    Background: 2880x1800, scaled to cover the window.
    """
    try! readme.write(toFile: "\(dir)/README.txt", atomically: true, encoding: .utf8)
    print("wrote \(dir)")
case "zombie-theme":
    // Writes the Dead Harvest theme as plain image files (theme.json is hand-written).
    let dir = args.count > 2 ? args[2] : "/tmp/dead-harvest"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let ppu: CGFloat = 14
    for t in 1 ... 11 {
        let r = diameters[t - 1] / 2 * ppu
        writePNG(FruitArt.image(tier: t, radius: r, outline: 4, style: .rotten), "\(dir)/fruit_\(String(format: "%02d", t)).png")
        writePNG(ZombieArt.badge(tier: t, size: 96), "\(dir)/symbol_\(String(format: "%02d", t)).png")
    }
    writePNG(ZombieArt.crateBack(ppu: 16), "\(dir)/crate_back.png")
    writePNG(ZombieArt.crateFront(ppu: 16, outline: 5), "\(dir)/crate_front.png")
    writePNG(ZombieArt.background(width: 2880, height: 1800, scale: 2), "\(dir)/background.png")
    writePNG(ZombieArt.slime(size: 64), "\(dir)/particle_juice.png")
    writePNG(ZombieArt.maggot(size: 48), "\(dir)/particle_seed.png")
    writePNG(ZombieArt.ash(size: 48), "\(dir)/particle_confetti.png")
    writePNG(ZombieArt.cardTile(size: 256, scale: 2), "\(dir)/paper.png")
    writePNG(ZombieArt.icon(size: 512), "\(dir)/icon.png")
    print("wrote \(dir)")
case "zombie-sheet":
    let out = args.count > 2 ? args[2] : "/tmp/zombie-sheet.png"
    let ppu: CGFloat = 9
    let W = 1800, H = 760
    let img = Draw.image(width: W, height: H) { ctx in
        ctx.setFillColor(RGB(0x34382B).cg)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        var x: CGFloat = 30
        for (i, d) in diameters.enumerated() {
            let r = d * ppu / 2
            let f = FruitArt.image(tier: i + 1, radius: r, outline: 3, style: .rotten)
            let sz = CGFloat(f.width)
            ctx.draw(f, in: CGRect(x: x + r - sz / 2, y: 480 - sz / 2, width: sz, height: sz))
            let g = FruitArt.image(tier: i + 1, radius: r * 0.5, outline: 2, style: .rotten)
            let gs = CGFloat(g.width)
            ctx.draw(g, in: CGRect(x: x + r - gs / 2, y: 110 - gs / 2, width: gs, height: gs))
            x += d * ppu + 18
        }
    }
    writePNG(img, out)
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


/// Installer window background (Neon Grid look). Layout is in points, origin top-left, to match
/// the icon positions in Tools/dmg/settings.py.
enum DMGArt {
    static let size = CGSize(width: 660, height: 420)
    static let appIcon = CGPoint(x: 170, y: 196)
    static let appsIcon = CGPoint(x: 490, y: 196)
    /// Finder draws each icon's name about here (center), with icons at 128 pt and 14 pt text.
    static let labelOffset: CGFloat = 82
    /// Mid-tone plate behind Finder's labels: readable with white (Dark mode) and black (Light mode) text.
    static let plate = RGB(0x6A77A6)

    static func font(_ family: String, size: CGFloat, weight: CGFloat) -> CTFont {
        let base = CTFontCreateWithName(family as CFString, size, nil)
        let wght: UInt32 = 0x7767_6874 // 'wght'
        let desc = CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: [wght: weight]] as CFDictionary)
        return CTFontCreateCopyWithAttributes(base, size, nil, desc)
    }

    static func text(_ ctx: CGContext, _ str: String, font: CTFont, color: RGB, center: CGPoint, glow: CGFloat = 0,
                     glowColor: RGB? = nil, tracking: CGFloat = 0, H: CGFloat, scale: CGFloat) {
        let attr = NSAttributedString(string: str, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cg,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        ctx.saveGState()
        if glow > 0 { ctx.setShadow(offset: .zero, blur: glow * scale, color: (glowColor ?? color).alpha(0.9).cg) }
        // Convert top-left layout to CG's bottom-left, centering on the glyph box.
        let x = center.x * scale - b.width / 2 - b.minX
        let y = (H - center.y) * scale - b.height / 2 - b.minY
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
        if glow > 0 {
            ctx.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(line, ctx)
        }
        ctx.restoreGState()
    }

    static func background(scale s: CGFloat) -> CGImage {
        let W = Int(size.width * s), Hpx = Int(size.height * s), H = size.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: (H - y) * s) }
        return Draw.image(width: W, height: Hpx) { ctx in
            // Synthwave night, cropped to the window.
            let bg = NeonArt.background(width: Int(1.6 * CGFloat(Hpx)), height: Hpx, scale: s)
            let bw = CGFloat(bg.width)
            ctx.draw(bg, in: CGRect(x: (CGFloat(W) - bw) / 2, y: -CGFloat(Hpx) * 0.12, width: bw, height: CGFloat(Hpx)))
            // Darken the upper middle so the title and icons pop.
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let vg = CGGradient(colorsSpace: cs, colors: [RGB(0x05060F, alpha: 0.75).cg, RGB(0x05060F, alpha: 0).cg] as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(vg, startCenter: p(330, 190), startRadius: 0, endCenter: p(330, 190), endRadius: 360 * s, options: [])
            let top = CGGradient(colorsSpace: cs, colors: [RGB(0x05060F, alpha: 0.9).cg, RGB(0x05060F, alpha: 0).cg] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(top, start: p(0, 0), end: p(0, 150), options: [])

            // Title.
            let title = font("Orbitron", size: 34 * s, weight: 900)
            text(ctx, "FRUIT STACK", font: title, color: RGB(0xE9FBFF), center: CGPoint(x: 330, y: 52), glow: 14,
                 glowColor: NeonArt.cyan, tracking: 3 * s, H: H, scale: s)
            let tag = font("Exo 2", size: 13 * s, weight: 600)
            text(ctx, "DROP  \u{00B7}  MATCH  \u{00B7}  DON'T OVERFLOW", font: tag, color: NeonArt.magenta.mix(RGB(0xFFFFFF), 0.35),
                 center: CGPoint(x: 330, y: 84), glow: 6, glowColor: NeonArt.magenta, tracking: 2.5 * s, H: H, scale: s)

            // Landing pads under the two icons.
            for (c, col) in [(appIcon, NeonArt.cyan), (appsIcon, NeonArt.magenta)] {
                Draw.glowStroke(ctx, Draw.circle(p(c.x, c.y), 76 * s), col.alpha(0.85), width: 1.6 * s, glow: 12 * s)
                Draw.glowStroke(ctx, Draw.circle(p(c.x, c.y), 84 * s), col.alpha(0.25), width: 1 * s, glow: 6 * s)
                // Label plate.
                let r = CGRect(x: (c.x - 86) * s, y: (H - c.y - labelOffset - 13) * s, width: 172 * s, height: 26 * s)
                let plate = CGPath(roundedRect: r, cornerWidth: 13 * s, cornerHeight: 13 * s, transform: nil)
                ctx.addPath(plate)
                ctx.setFillColor(DMGArt.plate.cg)
                ctx.fillPath()
                Draw.glowStroke(ctx, plate, col.alpha(0.9), width: 1.2 * s, glow: 6 * s)
            }

            // Laser arrow from the app to Applications.
            let y = appIcon.y
            let x0 = appIcon.x + 98, x1 = appsIcon.x - 98
            var x = x0
            while x < x1 - 30 {
                let dash = Draw.line([p(x, y), p(min(x + 10, x1 - 30), y)])
                let t = (x - x0) / (x1 - x0)
                Draw.glowStroke(ctx, dash, NeonArt.cyan.mix(NeonArt.magenta, t), width: 3 * s, glow: 8 * s)
                x += 18
            }
            let head = Draw.line([p(x1 - 26, y - 20), p(x1, y), p(x1 - 26, y + 20)])
            Draw.glowStroke(ctx, head, NeonArt.magenta, width: 4 * s, glow: 12 * s)

            // Instruction panel.
            let panel = CGRect(x: 110 * s, y: (H - 372) * s, width: 440 * s, height: 64 * s)
            let pp = CGPath(roundedRect: panel, cornerWidth: 14 * s, cornerHeight: 14 * s, transform: nil)
            ctx.addPath(pp)
            ctx.setFillColor(RGB(0x060A1E, alpha: 0.88).cg)
            ctx.fillPath()
            Draw.glowStroke(ctx, pp, NeonArt.cyan.alpha(0.7), width: 1.2 * s, glow: 8 * s)
            let main = font("Exo 2", size: 18 * s, weight: 700)
            text(ctx, "Drag Fruit Stack onto Applications to install", font: main, color: RGB(0xFFFFFF),
                 center: CGPoint(x: 330, y: 330), glow: 4, glowColor: NeonArt.cyan, H: H, scale: s)
            let sub = font("Exo 2", size: 13 * s, weight: 500)
            text(ctx, "Then open it from your Applications folder or Launchpad.", font: sub, color: RGB(0xBFEFFF),
                 center: CGPoint(x: 330, y: 355), H: H, scale: s)
        }
    }
}
