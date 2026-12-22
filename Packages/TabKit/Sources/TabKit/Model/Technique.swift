/// The techniques and kinds of note that can be put on a note (S3.7, S3.8), in the order the panel
/// and the menu show them.
public enum Technique: CaseIterable, Sendable {
    case hammer, legatoSlide, shiftSlide, tie
    case slideInFromBelow, slideInFromAbove, slideOutUp, slideOutDown
    case bend, bendRelease, vibrato, wideVibrato
    case dead, ghost, grace
    case naturalHarmonic, artificialHarmonic, tappedHarmonic
    case palmMute, letRing
    case tap, slap, pop
    case brushDown, brushUp, rolledDown, rolledUp, rasgueado
    case accent, heavyAccent, staccato

    public enum Hand: CaseIterable, Sendable { case left, right }

    public static func groups(of hand: Hand) -> [(title: String, techniques: [Technique])] {
        hand == .left ? leftGroups : rightGroups
    }

    private static let leftGroups: [(title: String, techniques: [Technique])] = [
        ("Joining notes", [.hammer, .legatoSlide, .shiftSlide, .tie]),
        (
            "Slides in and out",
            [.slideInFromBelow, .slideInFromAbove, .slideOutUp, .slideOutDown]
        ),
        ("Bends and vibrato", [.bend, .bendRelease, .vibrato, .wideVibrato]),
        ("Kind of note", [.dead, .ghost, .grace]),
        ("Harmonics", [.naturalHarmonic, .artificialHarmonic, .tappedHarmonic]),
    ]

    private static let rightGroups: [(title: String, techniques: [Technique])] = [
        ("Muting and ringing", [.palmMute, .letRing]),
        ("Hitting the strings", [.tap, .slap, .pop]),
        ("Strums", [.brushDown, .brushUp, .rolledDown, .rolledUp, .rasgueado]),
        ("How hard, how short", [.accent, .heavyAccent, .staccato]),
    ]

    /// These are for everything the voice plays in the beat, not one note.
    public var isForWholeBeat: Bool {
        switch self {
        case .palmMute, .letRing, .tap, .slap, .pop, .brushDown, .brushUp, .rolledDown, .rolledUp,
            .rasgueado:
            true
        default: false
        }
    }

    public var title: String {
        switch self {
        case .palmMute: "Palm mute"
        case .letRing: "Let ring"
        case .tap: "Tap"
        case .slap: "Slap"
        case .pop: "Pop"
        case .brushDown: "Brush down"
        case .brushUp: "Brush up"
        case .rolledDown: "Rolled down"
        case .rolledUp: "Rolled up"
        case .rasgueado: "Rasgueado"
        case .hammer: "Hammer-on / pull-off"
        case .legatoSlide: "Legato slide"
        case .shiftSlide: "Shift slide"
        case .tie: "Tie (hold before)"
        case .slideInFromBelow: "Slide in from below"
        case .slideInFromAbove: "Slide in from above"
        case .slideOutUp: "Slide out upwards"
        case .slideOutDown: "Slide out downwards"
        case .bend: "Bend"
        case .bendRelease: "Bend and release"
        case .vibrato: "Vibrato"
        case .wideVibrato: "Wide vibrato"
        case .dead: "Dead note"
        case .ghost: "Ghost note"
        case .grace: "Grace note"
        case .naturalHarmonic: "Natural harmonic"
        case .artificialHarmonic: "Artificial harmonic"
        case .tappedHarmonic: "Tapped harmonic"
        case .accent: "Accent"
        case .heavyAccent: "Heavy accent"
        case .staccato: "Staccato"
        }
    }
}

/// A finger that can be marked on a note: 1–4 or T (thumb) of the fretting hand, p, i, m or a of
/// the picking hand.
public struct Finger: Hashable, Sendable {
    public var hand: Technique.Hand
    /// As .gp5 stores it: 0 is the thumb (T, p).
    public var value: Int8

    public init(hand: Technique.Hand, value: Int8) {
        self.hand = hand
        self.value = value
    }

    public static func all(of hand: Technique.Hand) -> [Finger] {
        (hand == .left ? [1, 2, 3, 4, 0] : [0, 1, 2, 3]).map { Finger(hand: hand, value: $0) }
    }

    /// As written on the tab; nil for a finger the tab has no sign for.
    public var label: String? {
        let labels = hand == .left ? ["T", "1", "2", "3", "4"] : ["p", "i", "m", "a"]
        return labels.indices.contains(Int(value)) ? labels[Int(value)] : nil
    }
}

/// What a note has, for the panel, the menu's ticks and the status bar.
public struct NoteTechniques: Equatable, Sendable {
    public var on: Set<Technique> = []
    /// The highest point of its bend: 1 = ¼ tone, 4 = a full tone.
    public var bendQuarterTones: Int?
    /// How far above the note an artificial or tapped harmonic is touched: 12, 7 or 5 usually.
    public var harmonicFretsAbove: Int?
    /// The finger marked for each hand.
    public var fingers: [Technique.Hand: Finger] = [:]

    public init() {}

    /// `fret`: the note's fret, for a held note the one it holds. `openPitch`: its string's.
    init(_ note: Note, in beat: Beat, fret: Int, openPitch: Int) {
        let effects = note.effects ?? NoteEffects()
        let slide = effects.slide ?? 0
        let shape = effects.bend?.shape
        let has: [(Technique, Bool)] = [
            (.hammer, effects.isHammer), (.legatoSlide, slide & 0x02 != 0),
            (.shiftSlide, slide & 0x01 != 0), (.tie, note.value?.isTie == true),
            (.slideInFromBelow, slide & 0x10 != 0), (.slideInFromAbove, slide & 0x20 != 0),
            (.slideOutUp, slide & 0x08 != 0), (.slideOutDown, slide & 0x04 != 0),
            (.bend, shape?.isReleased == false), (.bendRelease, shape?.isReleased == true),
            (.vibrato, effects.isVibrato),
            // Stored for the whole beat, but a dead note has no pitch to shake.
            (.wideVibrato, beat.effects?.isVibrato == true && note.value?.isDead != true),
            (.dead, note.value?.isDead == true), (.ghost, note.isGhost),
            (.grace, effects.grace != nil), (.naturalHarmonic, effects.harmonic == .natural),
            (.accent, note.isAccent), (.heavyAccent, note.isHeavyAccent),
            (.staccato, effects.isStaccato),
        ]
        on = Set(has.filter(\.1).map(\.0)).union(beat.wholeBeatTechniques)
        for (hand, value) in [
            (Technique.Hand.left, note.fingering?.left), (.right, note.fingering?.right),
        ] {
            let finger = value.map { Finger(hand: hand, value: $0) }
            if let finger, finger.label != nil { fingers[hand] = finger }
        }
        bendQuarterTones = shape?.quarterTones
        switch effects.harmonic {
        case .tapped(let touched):
            on.insert(.tappedHarmonic)
            harmonicFretsAbove = Int(touched) - fret
        case .artificial(let semitone, let accidental, let octave):
            on.insert(.artificialHarmonic)
            harmonicFretsAbove = Harmonic.artificialFretsAbove(
                semitone: semitone, accidental: accidental, octave: octave,
                playedPitch: openPitch + fret)
        default: break
        }
    }

    /// "Hammer-on, full bend, accent" for the status bar; empty when there are none. A dead or
    /// held note already says so in place of its fret.
    func words(isPullOff: Bool) -> String {
        let names = Technique.allCases.filter(on.contains).compactMap { technique -> String? in
            let size = Bend.label(quarterTones: bendQuarterTones ?? 0)
            switch technique {
            case .dead, .tie: return nil
            case .hammer: return isPullOff ? "pull-off" : "hammer-on"
            case .bend: return "\(size) bend"
            case .bendRelease: return "\(size) bend and release"
            default: return technique.title.lowercased()
            }
        }
        let marks = Technique.Hand.allCases.compactMap { hand in
            fingers[hand]?.label.map {
                (hand == .left ? "fretting finger " : "picking finger ") + $0
            }
        }
        let text = (names + marks).joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

extension Beat {
    /// The techniques of the whole beat, as the tab writes them: P.M. and let ring are written
    /// for the beat when any of its notes has them.
    var wholeBeatTechniques: Set<Technique> {
        var on: Set<Technique> = []
        if notes.contains(where: { $0.effects?.isPalmMute == true }) { on.insert(.palmMute) }
        if notes.contains(where: { $0.effects?.isLetRing == true }) { on.insert(.letRing) }
        switch effects?.slap {
        case 1: on.insert(.tap)
        case 2: on.insert(.slap)
        case 3: on.insert(.pop)
        default: break
        }
        switch strum {
        case .down: on.insert(isRolled ? .rolledDown : .brushDown)
        case .up: on.insert(isRolled ? .rolledUp : .brushUp)
        case nil: break
        }
        if effects?.isRasgueado == true { on.insert(.rasgueado) }
        return on
    }
}

extension Bend {
    /// Up over the first half of the note and held, or up, held and back down.
    init(quarterTones: Int, isReleased: Bool = false) {
        let top = Int32(quarterTones) * Self.quarterTone
        let points: [(Int32, Int32)]
        if isReleased {
            points = [(0, 0), (20, top), (40, top), (60, 0)]
        } else {
            points = [(0, 0), (30, top), (60, top)]
        }
        self.init(
            type: isReleased ? 2 : 1, value: top,
            points: points.map { BendPoint(position: $0.0, value: $0.1, vibrato: false) })
    }

    /// How .gp5 files store a quarter tone: a full tone is 100, as MuseScore reads it.
    private static let quarterTone: Int32 = 25

    /// Its highest point, whether it's bent before the note is played, and whether it comes back
    /// down after its highest point; nil when it never leaves the note.
    public var shape: (quarterTones: Int, isPreBend: Bool, isReleased: Bool)? {
        guard let peak = points.map(\.value).max(), peak > 0 else { return nil }
        let top = points.firstIndex { $0.value == peak } ?? 0
        return (
            Int((Double(peak) / Double(Self.quarterTone)).rounded()),
            (points.first?.value ?? 0) > 0, points[top...].contains { $0.value < peak }
        )
    }

    /// A bend's amount in tones: "¼", "½", "full", "1½", "2"…
    public static func label(quarterTones: Int) -> String {
        if quarterTones == 4 { return "full" }
        let whole = quarterTones / 4
        return (whole > 0 ? "\(whole)" : "") + ["", "¼", "½", "¾"][quarterTones % 4]
    }
}

extension Harmonic {
    /// GP5 stores the sounding pitch class and octave of an artificial harmonic. Touched 12 frets
    /// above the note it sounds an octave up; 7 frets, an octave and a fifth; 5, two octaves.
    static func artificial(fretsAbove: Int, playedPitch: Int) -> Harmonic {
        .artificial(
            pitch: playedPitch + (fretsAbove == 7 ? 7 : 0), octave: fretsAbove == 5 ? 2 : 1)
    }

    /// Stored as a white key, sharpened for a black one.
    static func artificial(pitch: Int, octave: UInt8) -> Harmonic {
        let pitch = (pitch % 12 + 12) % 12
        let isBlackKey = [1, 3, 6, 8, 10].contains(pitch)
        return .artificial(
            semitone: UInt8(isBlackKey ? pitch - 1 : pitch), accidental: isBlackKey ? 1 : 0,
            octave: octave)
    }

    /// Where it is touched. 12 for combinations whose touch point GP5 doesn't tell us.
    public static func artificialFretsAbove(
        semitone: UInt8, accidental: Int8, octave: UInt8, playedPitch: Int
    ) -> Int {
        let difference = ((Int(semitone) + Int(accidental) - playedPitch) % 12 + 12) % 12
        return switch (difference, octave) {
        case (7, 1): 7
        case (0, 2): 5
        default: 12
        }
    }
}

/// How a grace note joins its note; the raw value is as stored in .gp5.
public enum GraceJoin: UInt8, CaseIterable, Sendable {
    case plain = 0
    case slide = 1
    case hammer = 3
}
