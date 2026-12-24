import CoreText
import Foundation
import Synchronization

/// The tab's fonts, as in the user's reference (a Guitar Pro export): Arial for fret numbers and
/// string names, Times New Roman for everything written around the tab, Bravura for music
/// symbols. All but Bravura come with macOS.
struct TabFonts {
    /// How many times this process has asked macOS for a font, by name or from a file.
    static let loads = Atomic<Int>(0)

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
    /// Technique labels above the tab, and the smaller numbers of grace notes and touch frets.
    let technique: CTFont
    let techniqueItalic: CTFont
    let hitInitial: CTFont
    /// W, K, G and N in their rings.
    let hitLetter: CTFont
    let grace: CTFont
    let harmonicTouch: CTFont
    let finger: CTFont
    let pickingFinger: CTFont
    let lyric: CTFont

    init(style: TabStyle) {
        fret = Self.arial(size: style.fretFontSize)
        stringName = Self.arial(size: style.stringNameFontSize)
        label = Self.times(\.regular, size: style.labelFontSize)
        section = Self.times(\.bold, size: style.sectionFontSize)
        symbols = Self.resized(Typefaces.shared.bravura, size: style.symbolSize)
        mark = Self.times(\.regular, size: style.markFontSize)
        markBold = Self.times(\.bold, size: style.tempoFontSize)
        expression = Self.times(\.italic, size: style.expressionFontSize)
        direction = Self.times(\.boldItalic, size: style.expressionFontSize)
        technique = Self.times(\.regular, size: style.techniqueFontSize)
        hitInitial = Self.resized(Typefaces.shared.arialBold, size: style.techniqueFontSize)
        hitLetter = Self.resized(Typefaces.shared.arialBold, size: 7)
        techniqueItalic = Self.times(\.italic, size: style.techniqueFontSize)
        grace = Self.arial(size: style.graceFontSize)
        harmonicTouch = Self.arial(size: style.fretFontSize * 0.72)
        finger = Self.times(\.regular, size: style.fingerFontSize)
        pickingFinger = Self.times(\.italic, size: style.fingerFontSize)
        lyric = Self.times(\.regular, size: style.lyricFontSize)
    }

    /// Fingering on the staff: a little larger than the tab's.
    func staffFinger(_ isPicking: Bool) -> CTFont {
        isPicking
            ? Self.resized(pickingFinger, size: CTFontGetSize(pickingFinger) * 1.15)
            : Self.resized(finger, size: CTFontGetSize(finger) * 1.08)
    }

    /// The words on a printed page (S7.1): titles in bold.
    static func page(size: CGFloat, isBold: Bool) -> CTFont {
        times(isBold ? \.bold : \.regular, size: size)
    }

    /// Bravura at another size (time signatures, Segno, the tempo's note).
    func symbols(size: CGFloat) -> CTFont {
        Self.resized(symbols, size: size)
    }

    /// Width of `text` in `font`.
    static func width(_ text: String, font: CTFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line(text, font: font, color: nil), nil, nil, nil))
    }

    /// A symbol's outline, relative to its origin on the baseline (y up).
    static func outline(_ text: String, font: CTFont) -> CGRect {
        CTLineGetBoundsWithOptions(line(text, font: font, color: nil), .useGlyphPathBounds)
    }

    static func line(_ text: String, font: CTFont, color: CGColor?) -> CTLine {
        var attributes: [CFString: Any] = [kCTFontAttributeName: font]
        attributes[kCTForegroundColorAttributeName] = color
        let string = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
        return CTLineCreateWithAttributedString(
            string ?? CFAttributedStringCreate(nil, "" as CFString, nil))
    }

    private static func times(_ face: KeyPath<Typefaces, CTFont>, size: CGFloat) -> CTFont {
        resized(Typefaces.shared[keyPath: face], size: size)
    }

    private static func arial(size: CGFloat) -> CTFont {
        resized(Typefaces.shared.arial, size: size)
    }

    private static func resized(_ font: CTFont, size: CGFloat) -> CTFont {
        CTFontCreateCopyWithAttributes(font, size, nil, nil)
    }

    /// Every typeface the tab uses, loaded one after another the first time any is needed and kept
    /// until the app quits. When many threads ask macOS for fonts at once, the answers can fail to
    /// arrive and every thread waits forever; `shared` lets one thread ask while the others wait.
    ///
    /// Unchecked because Core Text doesn't mark its fonts Sendable. Apple's Core Text documentation
    /// says font objects can be used by several threads at once, and these never change.
    private struct Typefaces: @unchecked Sendable {
        static let shared = Typefaces()

        let arial: CTFont
        let arialBold: CTFont
        let regular: CTFont
        let bold: CTFont
        let italic: CTFont
        let boldItalic: CTFont
        let bravura: CTFont

        /// Helvetica and Times stand in for Arial and Times New Roman if they're ever missing.
        private init() {
            arial = Self.named("ArialMT") ?? Self.load("Helvetica")
            arialBold = Self.named("Arial-BoldMT") ?? arial
            regular = Self.named("TimesNewRomanPSMT") ?? Self.load("Times-Roman")
            bold = Self.named("TimesNewRomanPS-BoldMT") ?? Self.load("Times-Roman")
            italic = Self.named("TimesNewRomanPS-ItalicMT") ?? Self.load("Times-Roman")
            boldItalic = Self.named("TimesNewRomanPS-BoldItalicMT") ?? Self.load("Times-Roman")
            bravura = Self.bundledBravura() ?? Self.load("Helvetica")
        }

        /// The size fonts are loaded at; every use is a copy at its own size.
        private static let loadingSize: CGFloat = 12

        private static func load(_ name: String) -> CTFont {
            loads.add(1, ordering: .relaxed)
            return CTFontCreateWithName(name as CFString, loadingSize, nil)
        }

        /// The font with this PostScript name, or nil when macOS substitutes another one.
        private static func named(_ name: String) -> CTFont? {
            let font = load(name)
            return CTFontCopyPostScriptName(font) as String == name ? font : nil
        }

        /// Bravura ships inside this library (Resources/Bravura.otf).
        private static func bundledBravura() -> CTFont? {
            loads.add(1, ordering: .relaxed)
            guard let url = Bundle.module.url(forResource: "Bravura", withExtension: "otf"),
                let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL)
                    as? [CTFontDescriptor],
                let first = descriptors.first
            else { return nil }
            return CTFontCreateWithFontDescriptor(first, loadingSize, nil)
        }
    }
}
