import AppKit

/// The assistant's answers use a few Markdown marks: headings, lists, bold, italic (S9.6). They
/// become plain formatted text. A link keeps only its words, so nothing in an answer can be
/// clicked.
extension AskPanelViewController {
    static func formatted(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for line in text.components(separatedBy: .newlines) {
            let words = line.trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty else { continue }
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 2
            style.paragraphSpacing = 6
            var (rest, mark, isHeading) = (words, "", false)
            if let found = words.firstMatch(of: /^#{1,6}\s+/) {
                (rest, isHeading) = (String(words[found.range.upperBound...]), true)
            } else if let found = words.firstMatch(of: /^[-*•]\s+/) {
                (rest, mark) = (String(words[found.range.upperBound...]), "•")
            } else if let found = words.firstMatch(of: /^(\d{1,2})[.)]\s+/) {
                (rest, mark) = (String(words[found.range.upperBound...]), "\(found.1).")
            }
            if !mark.isEmpty {
                let outer = CGFloat(min(line.prefix { $0 == " " }.count / 2, 3)) * 12
                let inner = outer + (mark == "•" ? 12 : 20)
                style.firstLineHeadIndent = outer
                style.headIndent = inner
                style.tabStops = [NSTextTab(textAlignment: .left, location: inner)]
                style.paragraphSpacing = 4
            }
            let paragraph = NSMutableAttributedString()
            if result.length > 0 { paragraph.append(styled("\n", isHeading, false)) }
            if !mark.isEmpty { paragraph.append(styled(mark + "\t", false, false)) }
            paragraph.append(marked(rest, isBold: isHeading, isItalic: false))
            let start = result.length
            result.append(paragraph)
            // The line break belongs to the paragraph before it.
            let own = start == 0 ? 0 : start + 1
            result.addAttribute(
                .paragraphStyle, value: style,
                range: NSRange(location: own, length: result.length - own))
        }
        return result
    }

    /// Bold, italic, code and links inside a line.
    private static func marked(
        _ text: String, isBold: Bool, isItalic: Bool
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var rest = text[...]
        let marks =
            /\*\*(?<bold>\S|\S.*?\S)\*\*|`(?<code>[^`]+)`|\[(?<link>[^\]]+)\]\([^()\s]+\)|\*(?<italic>[^\s*]|[^\s*][^*]*[^\s*])\*(?![\w*])/
        while let found = rest.firstMatch(of: marks) {
            let start = found.range.lowerBound
            if found.italic != nil, start > text.startIndex,
                text[text.index(before: start)].isLetter || text[text.index(before: start)].isNumber
            {
                // Only looks like a mark: "E5*".
                let next = rest.index(after: start)
                result.append(styled(String(rest[..<next]), isBold, isItalic))
                rest = rest[next...]
                continue
            }
            result.append(styled(String(rest[..<start]), isBold, isItalic))
            if let inside = found.bold {
                result.append(marked(String(inside), isBold: true, isItalic: isItalic))
            } else if let inside = found.italic {
                result.append(marked(String(inside), isBold: isBold, isItalic: true))
            } else if let inside = found.code ?? found.link {
                result.append(styled(String(inside), isBold, isItalic))
            }
            rest = rest[found.range.upperBound...]
        }
        result.append(styled(String(rest), isBold, isItalic))
        return result
    }

    private static func styled(
        _ text: String, _ isBold: Bool, _ isItalic: Bool
    ) -> NSAttributedString {
        var font = NSFont.systemFont(ofSize: 13, weight: isBold ? .semibold : .regular)
        if isItalic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        return NSAttributedString(
            string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
    }
}
