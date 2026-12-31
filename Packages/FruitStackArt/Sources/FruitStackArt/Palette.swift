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

/// "Market Crate" palette (spec 8.4, 8.5).
public enum Palette {
    public static let plum = RGB(0x3B2230)
    public static let paper = RGB(0xFBF1DC)
    public static let paperLight = RGB(0xFFF8EA)
    public static let wood = RGB(0xC98F56)
    public static let woodDark = RGB(0xA46F3E)
    public static let woodLight = RGB(0xDDAA72)
    public static let interior = RGB(0xF3DFBC)
    public static let accent = RGB(0x1F7A78)
    public static let accentLight = RGB(0x5FA8A3)
    public static let danger = RGB(0xD62839)
    public static let leaf = RGB(0x3F8F3F)
    public static let leafLight = RGB(0x7DB955)
    public static let leafOlive = RGB(0x6E7D2C)
    public static let stem = RGB(0x6B4A2B)
    public static let cream = RGB(0xFFF3D6)
    public static let mustard = RGB(0xE9B53C)
    public static let awningRed = RGB(0xD9644A)
    public static let hill = RGB(0xB9C98A)

    public struct FruitColors: Sendable {
        public var main: RGB
        public var shadow: RGB
        public var highlight: RGB
        public var mark: RGB
    }

    /// Indexed by tier - 1.
    public static let fruits: [FruitColors] = [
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
    public static let confetti: [RGB] = [accent, danger, mustard, RGB(0xF0483E), leaf, RGB(0x7A4FA3), RGB(0xFFA62B)]
}
