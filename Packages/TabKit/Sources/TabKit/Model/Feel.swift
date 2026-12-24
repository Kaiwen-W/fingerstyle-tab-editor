/// How the quavers or semiquavers of a bar are played: evenly, or in long and short pairs (S8.2).
/// GP5 stores one for every bar.
public enum Feel: UInt8, CaseIterable, Sendable {
    case straight, swungQuavers, swungSemiquavers

    /// Any other value in a file is drawn, and so played, as swung quavers.
    public init(stored: UInt8) { self = Feel(rawValue: stored) ?? .swungQuavers }

    public var title: String {
        ["Straight", "Swung quavers", "Swung semiquavers"][Int(rawValue)]
    }
}

/// How far a feel goes on from the bar it is chosen in.
public enum FeelReach: Int, CaseIterable, Sendable {
    case untilNextChange, endOfSection, thisBar

    public var title: String {
        ["Until the next change", "To the end of the section", "This bar only"][rawValue]
    }
}

extension Song {
    public func feel(ofBar bar: Int) -> Feel {
        measureHeaders.indices.contains(bar)
            ? Feel(stored: measureHeaders[bar].tripletFeel) : .straight
    }

    public var hasSwing: Bool { measureHeaders.contains { $0.tripletFeel != 0 } }
}
