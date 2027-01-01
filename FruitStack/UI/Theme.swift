import AppKit
import CoreText
import FruitStackArt
import SwiftUI

enum Theme {
    static func color(_ c: RGB) -> Color { Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a) }

    // Colors come from the active theme's palette.
    static var plum: Color { color(Palette.plum) }
    static var paper: Color { color(Palette.paper) }
    static var paperLight: Color { color(Palette.paperLight) }
    static var wood: Color { color(Palette.wood) }
    static var woodDark: Color { color(Palette.woodDark) }
    static var interior: Color { color(Palette.interior) }
    static var accent: Color { color(Palette.accent) }
    static var danger: Color { color(Palette.danger) }
    static var mustard: Color { color(Palette.mustard) }
    static var cream: Color { color(Palette.cream) }
    static var accentText: Color { color(Palette.active.accentText) }
    static var tagText: Color { color(Palette.active.tagText) }
    static var onBackground: Color { color(Palette.active.onBackground) }
    static var titleFill: Color { color(Palette.active.titleFill) }
    static var titleOutline: Color { color(Palette.active.titleOutline) }
    static var titleShadow: Color { color(Palette.active.titleShadow) }
    /// Colors for things drawn straight on the background (readable on any theme).
    static var headingOnBackground: Color { color(Palette.active.headingOnBackground) }
    static var inkOnBackground: Color { color(Palette.active.inkOnBackground) }

    /// True when the theme's background is dark.
    static var isDark: Bool {
        let c = Palette.paper
        return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b < 0.4
    }

    /// Veil behind modal cards.
    static var backdrop: Color { isDark ? Color.black.opacity(0.5) : plum.opacity(0.28) }

    static let builtInDisplayFont = "LilitaOne"
    static let builtInBodyFont = "Nunito"
    static var displayFontName: String { ThemeManager.shared.displayFontName ?? builtInDisplayFont }
    static var bodyFontName: String { ThemeManager.shared.bodyFontName ?? builtInBodyFont }

    private static func weight(_ name: String?) -> Font.Weight? {
        switch name?.lowercased() {
        case "ultralight": return .ultraLight
        case "thin": return .thin
        case "light": return .light
        case "regular": return .regular
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        case "heavy": return .heavy
        case "black": return .black
        default: return nil
        }
    }

    /// Display face (crate-label lettering by default).
    static func display(_ size: CGFloat) -> Font {
        let f = Font.custom(displayFontName, size: size)
        if let w = weight(ThemeManager.shared.displayWeight) { return f.weight(w) }
        return f
    }

    /// Body face with equal-width digits.
    static func body(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .custom(bodyFontName, size: size).weight(weight).monospacedDigit()
    }

    static func registerFonts() {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") else { return }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// NSFont for Core Text rendering (score pop-ups).
    static func nsBody(_ size: CGFloat, weight: NSFont.Weight = .black) -> NSFont {
        let base = NSFont(name: bodyFontName, size: size)
            ?? NSFontManager.shared.font(withFamily: bodyFontName, traits: [], weight: 9, size: size)
            ?? .systemFont(ofSize: size, weight: weight)
        let desc = base.fontDescriptor.addingAttributes([
            .traits: [NSFontDescriptor.TraitKey.weight: weight],
            .featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                                NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector]],
        ])
        return NSFont(descriptor: desc, size: size) ?? base
    }

    static func nsDisplay(_ size: CGFloat) -> NSFont {
        NSFont(name: displayFontName, size: size) ?? .systemFont(ofSize: size, weight: .heavy)
    }
}

/// Where everything goes for a given window size (S-5, S-6): the crate is the largest element;
/// panels move between sides (wide) and top/bottom (tall). Coordinates are SwiftUI (top-left origin).
struct GameLayout: Equatable {
    /// Visible world region in game units around the crate.
    static let worldMinX: CGFloat = -7, worldMaxX: CGFloat = 107
    static let worldMinY: CGFloat = -8, worldMaxY: CGFloat = 156

    var size: CGSize
    var wide: Bool
    /// Points per game unit.
    var ppu: CGFloat
    /// Rect of the visible world region.
    var worldRect: CGRect
    var leftPanel: CGRect
    var rightPanel: CGRect

    static func compute(_ size: CGSize) -> GameLayout {
        let ww = worldMaxX - worldMinX, wh = worldMaxY - worldMinY
        let margin: CGFloat = 18
        let wide = size.width / max(1, size.height) > 1.0
        var ppu: CGFloat
        var world: CGRect
        var left = CGRect.zero, right = CGRect.zero
        if wide {
            let panelW = min(270, max(190, size.width * 0.2))
            ppu = min((size.height - 2 * margin - 40) / wh, (size.width - 2 * panelW - 4 * margin) / ww)
            ppu = max(2, ppu)
            let w = ww * ppu, h = wh * ppu
            world = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2 + 14, width: w, height: h)
            left = CGRect(x: margin, y: margin + 30, width: max(150, world.minX - 2 * margin), height: size.height - 2 * margin - 30)
            right = CGRect(x: world.maxX + margin, y: margin + 30, width: max(150, size.width - world.maxX - 2 * margin), height: size.height - 2 * margin - 30)
        } else {
            let topH: CGFloat = 158, bottomH: CGFloat = 104
            ppu = min((size.width - 2 * margin) / ww, (size.height - topH - bottomH - 2 * margin) / wh)
            ppu = max(2, ppu)
            let w = ww * ppu, h = wh * ppu
            world = CGRect(x: (size.width - w) / 2, y: topH + margin, width: w, height: h)
            left = CGRect(x: margin + 70, y: margin + 14, width: size.width - 2 * margin - 70, height: topH - margin - 14)
            right = CGRect(x: margin, y: world.maxY, width: size.width - 2 * margin, height: max(60, size.height - world.maxY - margin))
        }
        return GameLayout(size: size, wide: wide, ppu: ppu, worldRect: world, leftPanel: left, rightPanel: right)
    }

    /// SwiftUI point for a game-unit position.
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: worldRect.minX + (x - GameLayout.worldMinX) * ppu,
                y: worldRect.maxY - (y - GameLayout.worldMinY) * ppu)
    }
}
