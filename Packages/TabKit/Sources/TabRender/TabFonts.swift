import CoreText
import Foundation

/// The tab's fonts: New York (the Mac's serif) for fret numbers, the system font for labels.
struct TabFonts {
    let fret: CTFont
    let label: CTFont
    let section: CTFont
    /// Bravura, for rests, flags and tuplet numbers.
    let symbols: CTFont
    /// Bar-level marks (S2.5): tempo, capo, ×3; the tempo's name in bold; "rit." and key changes
    /// in New York italic; Fine and D.S. in New York bold italic.
    let mark: CTFont
    let markBold: CTFont
    let expression: CTFont
    let direction: CTFont

    init(style: TabStyle) {
        fret = Self.newYork(size: style.fretFontSize)
        label = Self.system(size: style.labelFontSize, weight: 0)
        section = Self.system(size: style.sectionFontSize, weight: 0.3)  // semibold
        symbols = Self.bravura(size: style.symbolSize)
        mark = Self.system(size: style.markFontSize, weight: 0)
        markBold = Self.system(size: style.markFontSize, weight: 0.3)
        expression = Self.newYorkItalic(size: style.expressionFontSize)
        direction =
            CTFontCreateCopyWithSymbolicTraits(expression, 0, nil, .traitBold, .traitBold)
            ?? expression
    }

    /// Bravura at another size (time signatures, Segno, the tempo's note).
    func symbols(size: CGFloat) -> CTFont {
        CTFontCreateCopyWithAttributes(symbols, size, nil, nil)
    }

    /// Bravura ships inside this library (Resources/Bravura.otf).
    private static func bravura(size: CGFloat) -> CTFont {
        if let url = Bundle.module.url(forResource: "Bravura", withExtension: "otf"),
            let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL)
                as? [CTFontDescriptor],
            let first = descriptors.first
        {
            return CTFontCreateWithFontDescriptor(first, size, nil)
        }
        return CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    /// Width of `text` in `font`.
    static func width(_ text: String, font: CTFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line(text, font: font, color: nil), nil, nil, nil))
    }

    static func line(_ text: String, font: CTFont, color: CGColor?) -> CTLine {
        var attributes: [CFString: Any] = [kCTFontAttributeName: font]
        attributes[kCTForegroundColorAttributeName] = color
        let string = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
        return CTLineCreateWithAttributedString(
            string ?? CFAttributedStringCreate(nil, "" as CFString, nil))
    }

    /// New York ships with macOS but can't be asked for by name, so it's loaded from its file.
    /// Iowan Old Style (also built in) stands in if it's ever missing.
    private static func newYork(size: CGFloat) -> CTFont {
        let url = URL(fileURLWithPath: "/System/Library/Fonts/NewYork.ttf") as CFURL
        if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor],
            let regular = descriptors.first
        {
            return CTFontCreateWithFontDescriptor(regular, size, nil)
        }
        return CTFontCreateWithName("Iowan Old Style" as CFString, size, nil)
    }

    /// New York's italic, from its own file; the system font's italic stands in if it's missing.
    private static func newYorkItalic(size: CGFloat) -> CTFont {
        let url = URL(fileURLWithPath: "/System/Library/Fonts/NewYorkItalic.ttf") as CFURL
        if let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor],
            let italic = descriptors.first
        {
            return CTFontCreateWithFontDescriptor(italic, size, nil)
        }
        let regular = system(size: size, weight: 0)
        return CTFontCreateCopyWithSymbolicTraits(regular, 0, nil, .traitItalic, .traitItalic)
            ?? regular
    }

    /// The system font (San Francisco); `weight` 0 is regular, 0.3 semibold.
    private static func system(size: CGFloat, weight: CGFloat) -> CTFont {
        let regular =
            CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        guard weight != 0 else { return regular }
        let traits = [kCTFontTraitsAttribute: [kCTFontWeightTrait: weight]] as CFDictionary
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(
            CTFontCopyFontDescriptor(regular), traits)
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }
}
