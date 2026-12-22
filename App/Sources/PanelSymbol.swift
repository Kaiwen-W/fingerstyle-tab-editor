import AppKit
import TabKit

/// The small pictures beside the names in the panel, on a 22 × 16 grid, drawn in the colour of
/// the text they go with.
struct PanelSymbol {
    static let size = NSSize(width: 22, height: 16)

    fileprivate enum Part {
        /// Lines and curves as "M x y L x y Q cx cy x y".
        case line(String)
        case dot(CGFloat, CGFloat, CGFloat)
        /// Centred on x, its baseline at y.
        case text(String, size: CGFloat, x: CGFloat, y: CGFloat)
    }

    fileprivate let parts: [Part]

    /// Draws it with its top-left corner at `origin`, in a flipped view.
    @MainActor func draw(at origin: CGPoint, color: NSColor) {
        color.set()
        for part in parts {
            switch part {
            case .line(let text):
                let path = Self.path(text, from: origin)
                path.lineWidth = 1.3
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.stroke()
            case .dot(let x, let y, let radius):
                NSBezierPath(
                    ovalIn: NSRect(
                        x: origin.x + x - radius, y: origin.y + y - radius, width: radius * 2,
                        height: radius * 2)
                ).fill()
            case .text(let text, let size, let x, let y):
                let font = NSFont(name: "Arial", size: size) ?? .systemFont(ofSize: size)
                let words = NSAttributedString(
                    string: text, attributes: [.font: font, .foregroundColor: color])
                words.draw(
                    at: NSPoint(
                        x: origin.x + x - words.size().width / 2, y: origin.y + y - font.ascender))
            }
        }
    }

    private static func path(_ text: String, from origin: CGPoint) -> NSBezierPath {
        let path = NSBezierPath()
        var words = text.split(separator: " ")[...]
        func point() -> NSPoint {
            let x = words.popFirst().flatMap { Double($0) } ?? 0
            let y = words.popFirst().flatMap { Double($0) } ?? 0
            return NSPoint(x: origin.x + x, y: origin.y + y)
        }
        while let command = words.popFirst() {
            switch command {
            case "M": path.move(to: point())
            case "L": path.line(to: point())
            default:
                let control = point()
                path.curve(to: point(), controlPoint: control)
            }
        }
        return path
    }

    /// Four waves across, `height` tall.
    private static func wave(_ height: CGFloat) -> Part {
        let bends = (0..<4).map { index in
            let x = 2 + 4.5 * Double(index)
            return "Q \(x + 2.25) \(8 + (index % 2 == 0 ? -height : height)) \(x + 4.5) 8"
        }
        return .line("M 2 8 " + bends.joined(separator: " "))
    }
}

extension Technique {
    var symbol: PanelSymbol {
        func text(_ text: String, _ size: CGFloat = 11, x: CGFloat = 11, y: CGFloat = 12)
            -> PanelSymbol.Part
        { .text(text, size: size, x: x, y: y) }
        let parts: [PanelSymbol.Part] =
            switch self {
            case .hammer: [.line("M 3 9 Q 11 1 19 9"), text("H", 8, y: 15)]
            case .legatoSlide: [.line("M 4 13 L 18 8 M 4 6 Q 11 0 18 3")]
            case .shiftSlide: [.line("M 3 12 L 19 5"), .dot(3, 6, 2), .dot(19, 11, 2)]
            case .tie:
                [
                    text("5", 10, x: 5, y: 9), text("5", 10, x: 17, y: 9),
                    .line("M 5 12 Q 11 17 17 12"),
                ]
            case .slideInFromBelow: [.line("M 3 13 L 10 8"), .dot(16, 6, 2)]
            case .slideInFromAbove: [.line("M 3 3 L 10 8"), .dot(16, 10, 2)]
            case .slideOutUp: [.dot(6, 10, 2), .line("M 12 8 L 19 3")]
            case .slideOutDown: [.dot(6, 6, 2), .line("M 12 8 L 19 13")]
            case .bend: [.line("M 5 14 Q 13 13 13 3 M 10 6 L 13 2 L 16 6")]
            case .bendRelease:
                [.line("M 3 14 Q 8 13 8 3 Q 9 12 17 13 M 14 10 L 18 13 L 14 15")]
            case .vibrato: [PanelSymbol.vibrato]
            case .wideVibrato: [PanelSymbol.wideVibrato]
            case .dead: [text("X", 13, y: 13)]
            case .ghost: [text("(5)")]
            case .grace:
                [text("3", 8, x: 5), text("5", 13, x: 16, y: 13), .line("M 4 4 Q 8 0 11 4")]
            case .naturalHarmonic: [text("<12>", 10)]
            case .artificialHarmonic: [text("AH")]
            case .tappedHarmonic: [text("TH")]
            case .accent: [.line("M 5 4 L 17 8 L 5 12")]
            case .heavyAccent: [.line("M 6 13 L 11 3 L 16 13")]
            case .staccato: [.dot(11, 8, 2.6)]
            }
        return PanelSymbol(parts: parts)
    }
}

extension PanelSymbol {
    fileprivate static let vibrato = wave(3)
    fileprivate static let wideVibrato = wave(9)

    /// The two halves of the panel, when there is no room for their names.
    static let note = PanelSymbol(parts: [
        .dot(8, 12, 2.8), .line("M 10.4 11.500 L 10.4 2 Q 11 5 15 6"),
    ])
    static let bar = PanelSymbol(parts: [
        .line("M 3 2 L 3 14 M 19 2 L 19 14 M 3 4 L 19 4 M 3 8 L 19 8 M 3 12 L 19 12")
    ])
}

extension BarPanelViewController.Row {
    var title: String {
        switch self {
        case .timeSignature: "Time signature"
        case .key: "Key signature"
        case .tempo: "Tempo"
        case .repeats: "Repeat"
        case .endings: "Ending"
        case .directions: "Directions"
        case .barLine: "Bar line"
        }
    }

    var keyLabel: String {
        switch self {
        case .timeSignature: "⌘T"
        case .key: "⌘K"
        case .tempo: "⇧⌘T"
        case .repeats: "⇧⌘]"
        case .endings: "⌘E"
        case .directions: "⌘D"
        case .barLine: "⇧⌘D"
        }
    }

    var symbol: PanelSymbol {
        let parts: [PanelSymbol.Part] =
            switch self {
            case .timeSignature:
                [
                    .text("4", size: 9, x: 11, y: 7.500), .text("4", size: 9, x: 11, y: 15),
                ]
            case .key: [.text("♯", size: 13, x: 7, y: 12), .text("♭", size: 13, x: 15, y: 13)]
            case .tempo: [.text("♩=", size: 12, x: 11, y: 12)]
            case .repeats:
                [
                    .dot(7, 6, 1.4), .dot(7, 10, 1.4),
                    .line("M 12 2 L 12 14 M 15 2 L 15 14 M 16 2 L 16 14"),
                ]
            case .endings: [.line("M 3 12 L 3 3 L 19 3"), .text("1.", size: 9, x: 9, y: 13)]
            case .directions: [.text("D.S.", size: 9, x: 11, y: 11)]
            case .barLine: [.line("M 9 2 L 9 14 M 13 2 L 13 14")]
            }
        return PanelSymbol(parts: parts)
    }
}
