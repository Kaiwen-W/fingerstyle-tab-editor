/// The British names of the note lengths, longest first, with the value a .gp5 file stores.
public enum NoteLength {
    public static let all: [(duration: Int8, name: String)] = [
        (-2, "Semibreve"), (-1, "Minim"), (0, "Crotchet"), (1, "Quaver"), (2, "Semiquaver"),
        (3, "Demisemiquaver"), (4, "Hemidemisemiquaver"),
    ]

    public static func name(of duration: Int8) -> String? {
        all.first { $0.duration == duration }?.name
    }
}
