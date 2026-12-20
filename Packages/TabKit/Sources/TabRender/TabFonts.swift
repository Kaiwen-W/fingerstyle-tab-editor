import CoreText
import Foundation

/// The tab's fonts, as in the user's reference (a Guitar Pro export): Arial for fret numbers and
/// string names, Times New Roman for everything written around the tab, Bravura for music
/// symbols. All but Bravura come with macOS.
struct TabFonts {
    let fret: CTFont
    let stringName: CTFont
    /// Bar numbers.
    let label: CTFont
    /// Section names, in bold.
    let section: CTFont
    /// Bravura, for rests, flags and tuplet numbers.
    let symbols: CTFont
    /// Bar-level marks (S2.5): tuning, capo, ×3 and "1."; the tempo in bold; "rit." and key
    /// changes in italics; Fine and D.S. in bold italics.
    let mark: CTFont
    let markBold: CTFont
    let expression: CTFont
    let direction: CTFont
    /// Techniques (S2.6): H, P, "full", A.H. in the row above the tab; "sl." in italics; grace
    /// notes' smaller numbers.
    let technique: CTFont
    let techniqueItalic: CTFont
    let grace: CTFont

    init(style: TabStyle) {
        fret = Self.arial(size: style.fretFontSize)
        stringName = Self.arial(size: style.stringNameFontSize)
        label = Self.times(.regular, size: style.labelFontSize)
        section = Self.times(.bold, size: style.sectionFontSize)
        symbols = Self.bravura(size: style.symbolSize)
        mark = Self.times(.regular, size: style.markFontSize)
        markBold = Self.times(.bold, size: style.tempoFontSize)
        expression = Self.times(.italic, size: style.expressionFontSize)
        direction = Self.times(.boldItalic, size: style.expressionFontSize)
        technique = Self.times(.regular, size: style.techniqueFontSize)
        techniqueItalic = Self.times(.italic, size: style.techniqueFontSize)
        grace = Self.arial(size: style.graceFontSize)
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

    private enum Face: String {
        case regular = "TimesNewRomanPSMT"
        case bold = "TimesNewRomanPS-BoldMT"
        case italic = "TimesNewRomanPS-ItalicMT"
        case boldItalic = "TimesNewRomanPS-BoldItalicMT"
    }

    /// Times New Roman; Times stands in if it's ever missing.
    private static func times(_ face: Face, size: CGFloat) -> CTFont {
        named(face.rawValue, size: size)
            ?? CTFontCreateWithName("Times-Roman" as CFString, size, nil)
    }

    /// Arial; Helvetica stands in if it's ever missing.
    private static func arial(size: CGFloat) -> CTFont {
        named("ArialMT", size: size) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    /// The font with this PostScript name, or nil when macOS substitutes another one.
    private static func named(_ name: String, size: CGFloat) -> CTFont? {
        let font = CTFontCreateWithName(name as CFString, size, nil)
        return CTFontCopyPostScriptName(font) as String == name ? font : nil
    }
}
