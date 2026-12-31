import AppKit
import FruitStackArt
import FruitStackCore
import ImageIO
import UniformTypeIdentifiers

/// Writes the active theme out as an editable theme folder: every image at a good reference
/// resolution, a theme.json with every option filled in, and a README describing the geometry.
enum ThemeExporter {
    /// Reference pixels per game unit for fruit art (about a 2x display at a large window).
    static let fruitPPU: CGFloat = 14
    static let cratePPU: CGFloat = 16

    static func exportTemplate(scale: CGFloat) throws -> URL {
        let tm = ThemeManager.shared
        let fm = FileManager.default
        try fm.createDirectory(at: tm.userFolder, withIntermediateDirectories: true)
        var n = 1
        var folder = tm.userFolder.appendingPathComponent("My Theme")
        while fm.fileExists(atPath: folder.path) {
            n += 1
            folder = tm.userFolder.appendingPathComponent("My Theme \(n)")
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = GameConfig.standard
        let art = ArtCache.shared

        func png(_ img: CGImage, _ name: String) throws {
            let url = folder.appendingPathComponent(name + ".png")
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            CGImageDestinationAddImage(dest, img, nil)
            guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        }

        // Fruit: each at its own size, so line weights stay consistent between fruits.
        var fruitLines: [String] = []
        for t in 1 ... config.maxTier {
            let rPoints = CGFloat(config.fruit(t).radius) * fruitPPU / 2
            let img = art.fruitCG(tier: t, radiusPoints: rPoints, scale: 2)
            try png(img, ThemeAsset.fruit(t))
            let circle = Int((CGFloat(img.width) * tm.circleFraction(t)).rounded())
            fruitLines.append("  \(ThemeAsset.fruit(t)).png  \(FruitNames.name(t)): \(img.width)x\(img.height) px, collision circle \(circle) px wide, centered")
            try png(art.symbolTexture(tier: t, sizePoints: 48, scale: 2).cgImage(), ThemeAsset.symbol(t))
        }
        // Scene.
        let o = SceneArt.CrateMetrics().outer
        try png(art.crateBack(ppu: cratePPU), ThemeAsset.crateBack)
        try png(art.crateFront(ppu: cratePPU, outline: ArtCache.outlinePoints * cratePPU / 6), ThemeAsset.crateFront)
        try png(art.background(width: 2880, height: 1800, scale: 2), ThemeAsset.background)
        try png(art.particle(.juice, px: 64).cgImage(), ThemeAsset.juice)
        try png(art.particle(.seed, px: 48).cgImage(), ThemeAsset.seed)
        try png(art.particle(.confetti, px: 48).cgImage(), ThemeAsset.confetti)
        if let paper = art.paperTile.cgImage(forProposedRect: nil, context: nil, hints: nil) { try png(paper, ThemeAsset.paper) }
        let icon = tm.image(ThemeAsset.icon, width: 512, height: 512, fit: .aspectFit) ?? IconArt.icon(size: 512)
        try png(icon, ThemeAsset.icon)

        // Fonts used by the current theme come along.
        var fontFiles: [String] = []
        if let src = tm.active.folder {
            for name in tm.active.manifest.fonts?.files ?? [] {
                if let url = ThemePack.safeURL(name, in: src) {
                    try? fm.copyItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent))
                    fontFiles.append(url.lastPathComponent)
                }
            }
        }

        // theme.json with every option written out.
        let p = Palette.active
        var colors: [String: String] = [:]
        for (key, kp) in PaletteSet.keys { colors[key] = p[keyPath: kp].hex }
        let fruits: [[String: Any]] = (1 ... config.maxTier).map { t in
            ["name": FruitNames.name(t), "juiceColor": p.juice[t - 1].hex]
        }
        var manifest: [String: Any] = [
            "name": "My Theme" + (n > 1 ? " \(n)" : ""),
            "author": "",
            "description": "Started from \(tm.active.name).",
            "version": 1,
            "fruitCircleFraction": Double(tm.circleFraction(1)),
            "tintParticles": tm.tintParticles,
            "blend": [
                "fruits": tm.fruitBlend == .add ? "add" : "alpha",
                "particles": tm.particleBlend == .add ? "add" : "alpha",
                "crateFront": tm.crateFrontBlend == .add ? "add" : "alpha",
                "crateBack": tm.crateBackBlend == .add ? "add" : "alpha",
            ],
            "colors": colors,
            "fruits": fruits,
        ]
        var fonts: [String: Any] = ["display": Theme.displayFontName, "body": Theme.bodyFontName]
        if let w = tm.displayWeight { fonts["displayWeight"] = w }
        if !fontFiles.isEmpty { fonts["files"] = fontFiles }
        manifest["fonts"] = fonts
        let json = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try json.write(to: folder.appendingPathComponent("theme.json"))

        // README with geometry.
        let cw = Int(o.width * cratePPU), ch = Int(o.height * cratePPU)
        let innerLeft = Int((0 - o.minX) * cratePPU), innerRight = Int((100 - o.minX) * cratePPU)
        let innerBottom = Int((0 - o.minY) * cratePPU), innerTop = Int((130 - o.minY) * cratePPU)
        let lineY = Int((CGFloat(config.rules.overflowLine) - o.minY) * cratePPU)
        let readme = """
        FRUIT STACK THEME
        =================

        This folder is a theme. Edit or replace any image, then in Fruit Stack choose it
        under Settings > Theme. Use Game > Reload Theme (Cmd-Shift-R) to see edits without
        restarting. Delete any image to fall back to the built-in art for that item.

        Accepted formats: PNG, JPEG, PDF (vector, recommended for crisp art), HEIC, TIFF,
        and SVG where macOS can read it. Files are found by name; the extension doesn't
        matter (fruit_01.pdf works). theme.json can also map names: "images": {"fruit_01": "cherry.png"}.

        FRUIT (fruit_01 ... fruit_11)
        Square images. The fruit's collision circle is centered and its diameter is
        fruitCircleFraction x the image width (\(String(format: "%.4f", Double(tm.circleFraction(1)))) here). Leave room
        around the circle for stems, leaves and glow; they don't collide. Make the visible
        body match the circle so fruit look like they touch when they merge.
        Exported at \(Int(fruitPPU)) px per game unit:
        \(fruitLines.joined(separator: "\n"))

        CRATE (crate_back, crate_front)
        Both images are stretched over the same rectangle: \(cw)x\(ch) px as exported.
        crate_back is drawn behind the fruit, crate_front in front of it.
        Inside of the crate (where fruit live), in pixels from the image's left/bottom:
          left wall x = \(innerLeft), right wall x = \(innerRight)
          floor y = \(innerBottom), wall tops y = \(innerTop)
          overflow line y = \(lineY) (the game draws the line itself)
        Keep crate_front transparent inside the walls.

        BACKGROUND (background)
        Fills the window behind everything, scaled to cover (edges may be cropped).
        Exported at 2880x1800. Keep it quiet so fruit stand out.

        OTHER IMAGES
          symbol_01 ... symbol_11   Accessibility badges shown on fruit when Fruit symbols is on.
          particle_juice            Merge splash drop.
          particle_seed             Seeds from two watermelons clearing.
          particle_confetti         First-watermelon confetti.
            Particles are tinted with each fruit's juiceColor unless "tintParticles" is false,
            so draw them in white.
          paper                     Tileable texture laid over menu cards and labels.
          icon                      Dock icon while the theme is active (512x512).

        THEME.JSON
          name, author, description   Shown in Settings.
          colors        Interface and scene colors, "#RRGGBB" or "#RRGGBBAA":
                          ink (outlines and text on cards), background, card, onBackground,
                          accent, accentText, danger, interior, tag, tagText, titleFill,
                          titleOutline, titleShadow, line (calm overflow line), guide (aim dots),
                          and the built-in art colors (wood, leaf, ...).
          fruits        11 entries, smallest first: name, juiceColor, and optional circleFraction.
          fonts         display and body: font family or PostScript name. files: .ttf/.otf files
                        in this folder to load. displayWeight: e.g. "black".
          blend         fruits / particles / crateFront / crateBack: "alpha" or "add".
                        "add" makes overlapping art brighter, which suits glowing art.
        Fruit sizes, physics and scoring live in the game's config, not the theme.
        """
        try readme.write(to: folder.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)
        tm.discover()
        return folder
    }
}
