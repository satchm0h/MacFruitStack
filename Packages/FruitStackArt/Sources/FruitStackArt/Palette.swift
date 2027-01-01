import CoreGraphics
import Foundation

/// sRGB color from a hex literal like 0x3B2230.
public struct RGB: Sendable, Equatable {
    public var r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat

    public init(_ hex: UInt32, alpha: CGFloat = 1) {
        r = CGFloat((hex >> 16) & 0xFF) / 255
        g = CGFloat((hex >> 8) & 0xFF) / 255
        b = CGFloat(hex & 0xFF) / 255
        a = alpha
    }

    public init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    public var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    public func alpha(_ a: CGFloat) -> RGB { RGB(r: r, g: g, b: b, a: a) }

    /// Linear mix toward another color (t = 0 → self, 1 → other).
    public func mix(_ o: RGB, _ t: CGFloat) -> RGB {
        RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t, a: a + (o.a - a) * t)
    }
}

/// A complete set of named colors. Themes override any subset (see `PaletteSet.keys`).
public struct PaletteSet: Sendable {
    /// Outlines, key lines and text on cards.
    public var ink = RGB(0x3B2230)
    /// Scene background (paper).
    public var background = RGB(0xFBF1DC)
    /// UI cards/labels and the paper showing through printed fruit.
    public var card = RGB(0xFFF8EA)
    /// Text drawn directly on the background.
    public var onBackground = RGB(0x3B2230)
    public var wood = RGB(0xC98F56)
    /// Crate shading, and secondary labels on cards (Best, Biggest fruit, stats).
    public var woodDark = RGB(0x96622F)
    public var woodLight = RGB(0xDDAA72)
    public var interior = RGB(0xF3DFBC)
    public var accent = RGB(0x1F7A78)
    public var accentLight = RGB(0x5FA8A3)
    /// Text on accent-colored buttons.
    public var accentText = RGB(0xFFF3D6)
    public var danger = RGB(0xD62839)
    public var leaf = RGB(0x3F8F3F)
    public var leafLight = RGB(0x7DB955)
    public var leafOlive = RGB(0x6E7D2C)
    public var stem = RGB(0x6B4A2B)
    public var cream = RGB(0xFFF3D6)
    /// The "next fruit" price tag.
    public var tag = RGB(0xE9B53C)
    public var tagText = RGB(0x3B2230)
    public var awningRed = RGB(0xD9644A)
    public var hill = RGB(0xB9C98A)
    /// Big display titles: fill, outline and offset shadow.
    public var titleFill = RGB(0xFFF3D6)
    public var titleOutline = RGB(0x3B2230)
    public var titleShadow = RGB(0x1F7A78)
    /// Overflow line when calm, and the aim guide dots.
    public var line = RGB(0x3B2230, alpha: 0.3)
    public var guide = RGB(0x3B2230, alpha: 0.5)
    /// Colors of merge juice, by tier - 1.
    public var juice: [RGB] = Palette.marketFruits.map(\.main)

    public init() {}

    /// Accent for headings drawn straight on the background; falls back to `onBackground`
    /// when the accent is too close to the background (3:1, large text).
    public var headingOnBackground: RGB { accent.contrast(background) >= 3 ? accent : onBackground }

    /// Ink for outlines drawn on the background (ladder ghosts, dotted path).
    public var inkOnBackground: RGB { ink.contrast(background) >= 3 ? ink : onBackground }

    /// JSON keys accepted by themes, mapped to properties.
    public static let keys: [String: WritableKeyPath<PaletteSet, RGB>] = [
        "ink": \.ink, "background": \.background, "card": \.card, "onBackground": \.onBackground,
        "wood": \.wood, "woodDark": \.woodDark, "woodLight": \.woodLight, "interior": \.interior,
        "accent": \.accent, "accentLight": \.accentLight, "accentText": \.accentText, "danger": \.danger,
        "leaf": \.leaf, "leafLight": \.leafLight, "leafOlive": \.leafOlive, "stem": \.stem, "cream": \.cream,
        "tag": \.tag, "tagText": \.tagText, "awningRed": \.awningRed, "hill": \.hill,
        "titleFill": \.titleFill, "titleOutline": \.titleOutline, "titleShadow": \.titleShadow,
        "line": \.line, "guide": \.guide,
    ]
}

extension RGB {
    /// Parses "#RRGGBB" or "#RRGGBBAA".
    public init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return nil }
        if h.count == 6 {
            self.init(UInt32(v))
        } else {
            self.init(UInt32(v >> 8), alpha: CGFloat(v & 0xFF) / 255)
        }
    }

    /// WCAG relative luminance (alpha ignored).
    public var luminance: CGFloat {
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio with another color (1...21).
    public func contrast(_ o: RGB) -> CGFloat {
        let a = luminance, b = o.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    public var hex: String {
        let c = { (v: CGFloat) in String(format: "%02X", Int((max(0, min(1, v)) * 255).rounded())) }
        return "#" + c(r) + c(g) + c(b) + (a < 1 ? c(a) : "")
    }
}

/// Active palette. The procedural art and the UI read colors through here, so a theme
/// can recolor everything by replacing `Palette.active`.
public enum Palette {
    nonisolated(unsafe) public static var active = PaletteSet()

    public static var plum: RGB { active.ink }
    public static var paper: RGB { active.background }
    public static var paperLight: RGB { active.card }
    public static var wood: RGB { active.wood }
    public static var woodDark: RGB { active.woodDark }
    public static var woodLight: RGB { active.woodLight }
    public static var interior: RGB { active.interior }
    public static var accent: RGB { active.accent }
    public static var accentLight: RGB { active.accentLight }
    public static var danger: RGB { active.danger }
    public static var leaf: RGB { active.leaf }
    public static var leafLight: RGB { active.leafLight }
    public static var leafOlive: RGB { active.leafOlive }
    public static var stem: RGB { active.stem }
    public static var cream: RGB { active.cream }
    public static var mustard: RGB { active.tag }
    public static var awningRed: RGB { active.awningRed }
    public static var hill: RGB { active.hill }

    public struct FruitColors: Sendable {
        public var main: RGB
        public var shadow: RGB
        public var highlight: RGB
        public var mark: RGB
    }

    /// Indexed by tier - 1.
    public static var fruits: [FruitColors] { marketFruits }

    public static let marketFruits: [FruitColors] = [
        // 1 Cherry
        FruitColors(main: RGB(0xB3123A), shadow: RGB(0x7C0B28), highlight: RGB(0xE8697F), mark: RGB(0x7C0B28)),
        // 2 Strawberry
        FruitColors(main: RGB(0xF0483E), shadow: RGB(0xB72F2A), highlight: RGB(0xFF8E7A), mark: RGB(0xFFE7A8)),
        // 3 Grapes
        FruitColors(main: RGB(0x7A4FA3), shadow: RGB(0x553579), highlight: RGB(0xB99BDA), mark: RGB(0x553579)),
        // 4 Dekopon
        FruitColors(main: RGB(0xFFA62B), shadow: RGB(0xD9801A), highlight: RGB(0xFFD38C), mark: RGB(0xE38A1C)),
        // 5 Persimmon
        FruitColors(main: RGB(0xD9601A), shadow: RGB(0xA8440F), highlight: RGB(0xF39A62), mark: RGB(0xA8440F)),
        // 6 Apple
        FruitColors(main: RGB(0xC9252B), shadow: RGB(0x8E171E), highlight: RGB(0xF07E73), mark: RGB(0xF7CDAE)),
        // 7 Pear
        FruitColors(main: RGB(0xC5CC3F), shadow: RGB(0x979D27), highlight: RGB(0xE7EC9B), mark: RGB(0x8A6A2A)),
        // 8 Peach
        FruitColors(main: RGB(0xFF9E99), shadow: RGB(0xE57C73), highlight: RGB(0xFFD2C6), mark: RGB(0xEF6A7C)),
        // 9 Pineapple
        FruitColors(main: RGB(0xF2C230), shadow: RGB(0xD1981A), highlight: RGB(0xFCE58A), mark: RGB(0xB97C10)),
        // 10 Melon
        FruitColors(main: RGB(0xA9D18E), shadow: RGB(0x80AC69), highlight: RGB(0xD5ECBE), mark: RGB(0xF0F7D8)),
        // 11 Watermelon
        FruitColors(main: RGB(0x2F7D4A), shadow: RGB(0x23633A), highlight: RGB(0x6DB07E), mark: RGB(0x173F26)),
    ]

    /// Colors for confetti and UI accents.
    public static var confetti: [RGB] { [accent, danger, mustard, RGB(0xF0483E), leaf, RGB(0x7A4FA3), RGB(0xFFA62B)] }
}
