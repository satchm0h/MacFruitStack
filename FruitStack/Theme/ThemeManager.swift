import AppKit
import CoreText
import FruitStackArt
import FruitStackCore
import ImageIO
import SpriteKit

/// Optional `theme.json` in a theme folder. Every field is optional.
struct ThemeManifest: Decodable {
    struct Fonts: Decodable {
        /// Font files inside the theme folder to register (.ttf/.otf).
        var files: [String]?
        /// Family or PostScript names.
        var display: String?
        var displayWeight: String?
        var body: String?
    }

    struct Blend: Decodable {
        /// "alpha" (default) or "add" (additive, good for glowing art).
        var fruits: String?
        var particles: String?
        var crateFront: String?
        var crateBack: String?
    }

    struct FruitEntry: Decodable {
        var name: String?
        var juiceColor: String?
        var circleFraction: Double?
    }

    var name: String?
    var author: String?
    var description: String?
    var version: Int?
    /// Collision-circle diameter as a fraction of each fruit image's width (default 1/1.7).
    var fruitCircleFraction: Double?
    /// Tint particle images with the fruit's juice color (default true; use white art).
    var tintParticles: Bool?
    var blend: Blend?
    var fonts: Fonts?
    var colors: [String: String]?
    var fruits: [FruitEntry]?
    /// Asset key -> file name overrides (otherwise files are found by name, e.g. fruit_01.png).
    var images: [String: String]?
}

/// Asset names a theme can provide (file name without extension).
enum ThemeAsset {
    static func fruit(_ tier: Int) -> String { String(format: "fruit_%02d", tier) }
    static func symbol(_ tier: Int) -> String { String(format: "symbol_%02d", tier) }
    static let background = "background"
    static let crateBack = "crate_back"
    static let crateFront = "crate_front"
    static let juice = "particle_juice"
    static let seed = "particle_seed"
    static let confetti = "particle_confetti"
    static let paper = "paper"
    static let icon = "icon"

    static var all: [String] {
        (1 ... 11).map(fruit) + (1 ... 11).map(symbol)
            + [background, crateBack, crateFront, juice, seed, confetti, paper, icon]
    }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "pdf", "heic", "tif", "tiff", "svg", "gif", "webp"]
}

/// One installed theme: a folder of images plus an optional manifest.
final class ThemePack: Identifiable {
    let id: String
    let folder: URL?
    let manifest: ThemeManifest
    let isBuiltIn: Bool
    private(set) var warnings: [String] = []
    private var files: [String: URL] = [:]

    var name: String { manifest.name ?? id }

    /// The procedural printed fruit-crate look ("Market Crate" art direction), drawn in code.
    static let classic = ThemePack(id: ThemeManager.classicID, folder: nil, isBuiltIn: true,
                                   manifest: ThemeManifest(name: "Classic", author: "Fruit Stack"))

    private init(id: String, folder: URL?, isBuiltIn: Bool, manifest: ThemeManifest) {
        self.id = id
        self.folder = folder
        self.isBuiltIn = isBuiltIn
        self.manifest = manifest
    }

    init(folder: URL, isBuiltIn: Bool) {
        id = (isBuiltIn ? "" : "user:") + folder.lastPathComponent
        self.folder = folder
        self.isBuiltIn = isBuiltIn
        var warnings: [String] = []
        let manifestURL = folder.appendingPathComponent("theme.json")
        if let data = try? Data(contentsOf: manifestURL) {
            do {
                manifest = try JSONDecoder().decode(ThemeManifest.self, from: data)
            } catch {
                manifest = ThemeManifest()
                warnings.append("theme.json couldn't be read; using defaults.")
            }
        } else {
            manifest = ThemeManifest()
        }
        // Index image files by lowercase base name.
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in items where ThemeAsset.imageExtensions.contains(url.pathExtension.lowercased()) {
            let key = url.deletingPathExtension().lastPathComponent.lowercased()
            if files[key] == nil || url.pathExtension.lowercased() == "pdf" { files[key] = url }
        }
        for (key, name) in manifest.images ?? [:] {
            if let url = Self.safeURL(name, in: folder) {
                files[key.lowercased()] = url
            } else {
                warnings.append("Image \"\(name)\" for \(key) not found in the theme folder.")
            }
        }
        self.warnings = warnings
    }

    /// Resolves a file name inside the folder, refusing paths that escape it.
    static func safeURL(_ name: String, in folder: URL) -> URL? {
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().path
        let url = folder.appendingPathComponent(name).standardizedFileURL.resolvingSymlinksInPath()
        guard url.path.hasPrefix(base + "/"), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func url(for asset: String) -> URL? { files[asset.lowercased()] }

    var providedAssets: [String] { ThemeAsset.all.filter { files[$0] != nil } }
}

extension ThemeManifest {
    init(name: String? = nil, author: String? = nil) {
        self.name = name
        self.author = author
    }
}

enum ImageFit {
    case stretch, aspectFill, aspectFit
}

/// Discovers, activates and serves theme assets. Anything a theme doesn't provide falls back
/// to the built-in procedural art, so a theme can replace as much or as little as it wants.
final class ThemeManager {
    static let shared = ThemeManager()
    /// Neon Grid is the default look; Classic is the built-in procedural theme.
    static let defaultID = "neon-grid"
    static let classicID = "classic"
    /// Older ids that map to current ones.
    static let aliases = ["market-crate": classicID]
    /// Built-in art: the collision circle spans 1/1.7 of the image width.
    static let defaultCircleFraction = Double(1 / FruitArt.canvasHalfExtent)

    private(set) var themes: [ThemePack] = [.classic]
    private(set) var active: ThemePack = .classic
    /// Increments whenever the active theme (or its files) changes.
    private(set) var generation = 0

    private var imageCache: [URL: NSImage] = [:]
    /// Theme files that exist but couldn't be decoded (shown in Settings).
    private(set) var unreadableFiles: Set<String> = []
    private var registeredFonts: Set<URL> = []

    /// Set by debug runs so tests never touch the real Themes folder.
    var userFolderOverride: URL?

    var userFolder: URL {
        if let o = userFolderOverride { return o }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("FruitStack/Themes", isDirectory: true)
    }

    private var bundledFolder: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Themes", isDirectory: true)
    }

    // MARK: Discovery

    func discover() {
        // Order shown in Settings: the default first, then Classic, other bundled, then user themes.
        var bundled: [ThemePack] = []
        var user: [ThemePack] = []
        let fm = FileManager.default
        for (folder, builtIn) in [(bundledFolder, true), (userFolder, false)] {
            guard let folder, let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
            for url in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
                      !url.lastPathComponent.hasPrefix(".") else { continue }
                let pack = ThemePack(folder: url, isBuiltIn: builtIn)
                if builtIn { bundled.append(pack) } else { user.append(pack) }
            }
        }
        let defaults = bundled.filter { $0.id == ThemeManager.defaultID }
        themes = defaults + [.classic] + bundled.filter { $0.id != ThemeManager.defaultID } + user
    }

    /// Activates a theme by id (falls back to the default, then Classic). Re-reads files from disk.
    @discardableResult
    func activate(id: String) -> ThemePack {
        discover()
        let id = ThemeManager.aliases[id] ?? id
        let pack = themes.first { $0.id == id }
            ?? themes.first { $0.id == ThemeManager.defaultID }
            ?? .classic
        active = pack
        imageCache.removeAll()
        unreadableFiles.removeAll()
        registerFonts(pack)
        Palette.active = palette(for: pack)
        generation += 1
        applyDockIcon()
        return pack
    }

    private func palette(for pack: ThemePack) -> PaletteSet {
        var p = PaletteSet()
        for (key, hex) in pack.manifest.colors ?? [:] {
            if let kp = PaletteSet.keys[key], let c = RGB(hex: hex) { p[keyPath: kp] = c }
        }
        if let fruits = pack.manifest.fruits {
            for (i, f) in fruits.prefix(11).enumerated() {
                if let hex = f.juiceColor, let c = RGB(hex: hex) { p.juice[i] = c }
            }
        }
        return p
    }

    private func registerFonts(_ pack: ThemePack) {
        guard let folder = pack.folder else { return }
        for name in pack.manifest.fonts?.files ?? [] {
            guard let url = ThemePack.safeURL(name, in: folder), !registeredFonts.contains(url) else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            registeredFonts.insert(url)
        }
    }

    private func applyDockIcon() {
        if let url = active.url(for: ThemeAsset.icon), let img = loadImage(url) {
            NSApp?.applicationIconImage = img
        } else if active.id == ThemeManager.classicID {
            // The bundle icon is Neon Grid's; Classic shows its own crate-label icon.
            NSApp?.applicationIconImage = NSImage(cgImage: IconArt.icon(size: 512), size: NSSize(width: 512, height: 512))
        } else {
            NSApp?.applicationIconImage = nil // back to the bundle icon
        }
    }

    // MARK: Manifest values

    var displayFontName: String? { active.manifest.fonts?.display }
    var bodyFontName: String? { active.manifest.fonts?.body }
    var displayWeight: String? { active.manifest.fonts?.displayWeight }

    func fruitName(_ tier: Int, fallback: String) -> String {
        guard let fruits = active.manifest.fruits, tier >= 1, tier <= fruits.count,
              let n = fruits[tier - 1].name, !n.isEmpty else { return fallback }
        return n
    }

    var tintParticles: Bool { active.manifest.tintParticles ?? true }

    private func blend(_ s: String?) -> SKBlendMode { s?.lowercased() == "add" ? .add : .alpha }
    var fruitBlend: SKBlendMode { blend(active.manifest.blend?.fruits) }
    var particleBlend: SKBlendMode { blend(active.manifest.blend?.particles) }
    var crateFrontBlend: SKBlendMode { blend(active.manifest.blend?.crateFront) }
    var crateBackBlend: SKBlendMode { blend(active.manifest.blend?.crateBack) }

    func circleFraction(_ tier: Int) -> CGFloat {
        var f = active.manifest.fruitCircleFraction ?? ThemeManager.defaultCircleFraction
        if let fruits = active.manifest.fruits, tier >= 1, tier <= fruits.count, let c = fruits[tier - 1].circleFraction { f = c }
        return CGFloat(min(1, max(0.2, f)))
    }

    func provides(_ asset: String) -> Bool { active.url(for: asset) != nil }

    /// Problems with the active theme, for theme authors.
    var problems: [String] {
        var out = active.warnings
        if !unreadableFiles.isEmpty {
            out.append("Couldn't read " + unreadableFiles.sorted().joined(separator: ", ") + "; using built-in art instead.")
        }
        return out
    }

    // MARK: Image loading and rendering

    /// Loads an image file, downsampling huge rasters so a bad file can't exhaust memory.
    func loadImage(_ url: URL) -> NSImage? {
        if let img = imageCache[url] { return img }
        let ext = url.pathExtension.lowercased()
        var image: NSImage?
        if ext == "pdf" || ext == "svg" {
            image = NSImage(contentsOf: url)
        } else if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        if let image, image.size.width > 0, image.size.height > 0 {
            imageCache[url] = image
            return image
        }
        unreadableFiles.insert(url.lastPathComponent)
        return nil
    }

    /// Draws an image into a new bitmap of `size` pixels.
    func render(_ img: NSImage, width: Int, height: Int, fit: ImageFit, tint: RGB? = nil, alpha: CGFloat = 1) -> CGImage {
        Draw.image(width: width, height: height) { ctx in
            let W = CGFloat(width), H = CGFloat(height)
            var rect = CGRect(x: 0, y: 0, width: W, height: H)
            let iw = img.size.width, ih = img.size.height
            switch fit {
            case .stretch: break
            case .aspectFill, .aspectFit:
                let s = fit == .aspectFill ? max(W / iw, H / ih) : min(W / iw, H / ih)
                rect = CGRect(x: (W - iw * s) / 2, y: (H - ih * s) / 2, width: iw * s, height: ih * s)
            }
            let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ns
            ns.imageInterpolation = .high
            img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha)
            NSGraphicsContext.restoreGraphicsState()
            if let tint {
                ctx.setBlendMode(.sourceIn)
                ctx.setFillColor(tint.cg)
                ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            }
        }
    }

    /// Theme fruit image whose collision circle has radius `radius` pixels, or nil to use built-in art.
    func fruitImage(tier: Int, radius: CGFloat, style: FruitStyle) -> CGImage? {
        guard let url = active.url(for: ThemeAsset.fruit(tier)), let img = loadImage(url) else { return nil }
        let size = max(2, Int((2 * radius / circleFraction(tier)).rounded()))
        switch style {
        case .silhouette:
            return render(img, width: size, height: size, fit: .aspectFit, tint: Palette.plum)
        case .outline:
            return render(img, width: size, height: size, fit: .aspectFit, tint: Palette.active.inkOnBackground.alpha(0.3))
        case .normal, .neon, .rotten:
            return render(img, width: size, height: size, fit: .aspectFit)
        }
    }

    func image(_ asset: String, width: Int, height: Int, fit: ImageFit) -> CGImage? {
        guard let url = active.url(for: asset), let img = loadImage(url) else { return nil }
        return render(img, width: width, height: height, fit: fit)
    }
}
