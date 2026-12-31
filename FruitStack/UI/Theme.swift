import AppKit
import CoreText
import FruitStackArt
import SwiftUI

enum Theme {
    static func color(_ c: RGB) -> Color { Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a) }

    static let plum = color(Palette.plum)
    static let paper = color(Palette.paper)
    static let paperLight = color(Palette.paperLight)
    static let wood = color(Palette.wood)
    static let woodDark = color(Palette.woodDark)
    static let interior = color(Palette.interior)
    static let accent = color(Palette.accent)
    static let danger = color(Palette.danger)
    static let mustard = color(Palette.mustard)
    static let cream = color(Palette.cream)

    static let displayFontName = "LilitaOne"
    static let bodyFontName = "Nunito"

    /// Chunky crate-label display face.
    static func display(_ size: CGFloat) -> Font { .custom(displayFontName, size: size) }

    /// Rounded body face with equal-width digits.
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
        let base = NSFont(name: bodyFontName, size: size) ?? .systemFont(ofSize: size, weight: weight)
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
