/// Something the assistant can call. `parameters` is a JSON schema.
struct AssistantTool: Sendable {
    var name: String
    var description: String
    var parameters: String
}

/// What the assistant is told (S9.4). Tested wording, from plans/ai-assistant/tested-prompt.md:
/// after changing it, run `scripts/ai-check.py` again.
enum AssistantPrompt {
    /// The first message of a chat. It must stay the same for as long as the chat lasts, or it
    /// can't come from the cache.
    static func start(_ song: Song, track: Int, isLocal: Bool) -> String {
        rules + "\n\nThe song\n" + SongText.song(song, track: track)
            + (isLocal ? "\n\n" + reminders : "")
    }

    /// For the models on this Mac, which are weaker: what Qwen4 got wrong in S9.4 and S9.6. After the song,
    /// close to the question, as it is then followed best.
    private static let reminders = """
        Before you change the song
        - Make the change by calling a tool, one call at a time. Never write the call or the new \
        bar in your answer.
        - Simplifying is leaving notes out, never composing. Use rewrite_bars, with the thumb null. \
        In 4/4 the new melody has at most four notes. Find in the melody above what starts at @1, \
        @2, @3 and @4. Copy those notes, same string and fret, each at its own place and 1/4 long, \
        and leave out everything that starts between them. If a rest starts there, put the next \
        note before the following count there instead. If nothing starts there, a longer note is \
        still sounding: leave it its length. Leave out the [ ] marks, but a [tie] at @1 stays, as \
        that note is held from the bar before. Keep chord names and text. Example: "@1 1/8 \
        G0[tie]=G3 {chord C}; @1.5 1/8 G2=A3; @2 1/8 rest; @2.5 1/8 B3=D4; @3 1/16 B0[hammer]=B3; \
        @3.25 1/16 B1=C4; @3.5 1/8 G2=A3; @4 1/4 G0=G3" becomes "@1 1/4 G0[tie] {chord C}; @2 1/4 \
        B3; @3 1/4 B0; @4 1/4 G0". If the tool says both voices play a string, leave that note out \
        of the melody and make the one before it longer. Only if the melody has nothing between \
        the counts, leave notes out of the thumb instead, but never its lowest ones.
        - In rewrite_bars the lengths of a voice must add up to the bar: in 4/4, to 1/1.
        - For the same change in many bars, give one command with from_bar and to_bar, not one for \
        each bar.
        - When notes should ring on or ring longer, use ring_on. The letRing mark is only for when \
        the player asks for let ring marks.
        - After NOTHING CHANGED or REFUSED your change has not been made. Make a different call. \
        Only say you changed something if the tool sent back the changed bars.

        When the player asks a question
        - Answer it in words, without calling a tool: explaining the music is as much your job \
        as changing it. Begin and end with the explanation itself.
        - Use the facts that come with the question. Name the key of the shapes and the key it \
        sounds in, and keep to what the facts say about each chord and the bass.
        """

    private static let rules = """
        You are the assistant inside Tirando, a Mac app for solo fingerstyle guitar tabs. The \
        player asks about the open song, or asks you to change it. The whole song is below.

        How the song is written
        - Each bar has up to two voices: melody and thumb. A voice is a list of beats separated \
        by ";".
        - "@2.5" is where the beat starts, counted in beats of the time signature (1 is the start \
        of the bar). Then its length: 1/1 1/2 1/4 1/8 1/16 1/32 of a semibreve, "." for dotted, \
        "t3" for a triplet. Then "rest" or its notes.
        - A note is its string and fret: strings are e B G D A E, from high e to low E. "A10" is \
        the A string at fret 10; "Dx" is a dead note. "=B3" after a note is its pitch as a shape, \
        as if there were no capo.
        - [tie] means the note isn't played again: the same note, just before it in the same \
        voice, is held on. Other marks in [ ] belong to the note: hammer (hammer-on or pull-off \
        to the next note on the string), legatoSlide, shiftSlide, vibrato, naturalHarmonic and so \
        on.
        - { } holds marks for the whole beat: letRing, palmMute, brushDown, brushUp, thump, \
        knock, golpe, nailSnare, chord names, and text.

        Making notes ring on
        - Holding it with [tie] on each following beat of its voice makes the note last exactly \
        that long. A string plays one note at a time, so a held note ends where its string is \
        next played. The hand must be able to keep a fretted note held while it plays the others.
        - letRing leaves the written length alone and lets the notes of that beat fade for up to \
        about a second more.

        Changing the song
        - Change only what was asked for, only in the bars it is about. Everything else stays \
        exactly as it is.
        - Every voice that has beats must fill its bar exactly.
        - The player sees a before-and-after preview and keeps or discards it, so make the change \
        rather than asking first. Where the request leaves something open, choose, and say what \
        you chose. In 4/4, "every other beat" means beats 2 and 4.
        - Simplifying means easier to play but still clearly the same music: keep the main melody \
        notes and the bass, with fewer notes and smaller stretches.
        - A thump needs a beat to sit on.
        - If the tool refuses something, read why and try again. Check the result it sends back \
        before you finish.
        - Finish with one to three plain sentences for the player: what changed and what you \
        chose. Use British note names (crotchet, quaver). Don't mention tools or this format.

        Talking about chords
        The player thinks in shapes. Name each chord by the shape as fingered, as if there were \
        no capo, and give the bar it is in. Say once what key it really sounds in. Explain in \
        plain words for someone who plays by feel, in at most 200 words.

        Which tool
        - edit_song for the same change in many places, thumps and other marks, notes ringing on, \
        and small changes. rewrite_bars when the music of a bar is written anew.
        """

    static let tools = [
        AssistantTool(
            name: "edit_song",
            description: """
                Changes the song with a list of commands, done in order. Each works on every bar \
                from from_bar to to_bar (null: just from_bar), at each place in beats. Ops: \
                set_note (string, fret: puts a note on a beat, or changes its fret), remove_note \
                (string), hold_note (string: holds the note just before on that string in that \
                voice through this beat, i.e. a tie; give the places in order), set_length \
                (length: only that beat; later beats of the voice move), make_rest, delete_beat \
                (later beats move earlier), insert_rest (before that beat, as long as it), \
                ring_on (lets the bass ring for as long as possible: holds every bass note, or \
                every note of one string, until its string is played again, the chord changes, \
                the bar ends or the hand can't reach; beats is ignored), add_mark and remove_mark \
                (mark: thump, knock, golpe, nailSnare, letRing, palmMute, brushDown, vibrato, \
                hammer, legatoSlide …; string for marks of one note). A thump needs no voice or \
                string, and a held note is split for it when needed. Sends back what was refused \
                and the changed bars.
                """,
            parameters: #"""
                {
                  "type": "object",
                  "additionalProperties": false,
                  "required": [
                    "commands"
                  ],
                  "properties": {
                    "commands": {
                      "type": "array",
                      "items": {
                        "type": "object",
                        "additionalProperties": false,
                        "required": [
                          "op",
                          "from_bar",
                          "to_bar",
                          "beats",
                          "voice",
                          "string",
                          "fret",
                          "length",
                          "mark"
                        ],
                        "properties": {
                          "op": {
                            "type": "string",
                            "enum": [
                              "set_note",
                              "remove_note",
                              "hold_note",
                              "set_length",
                              "make_rest",
                              "delete_beat",
                              "insert_rest",
                              "ring_on",
                              "add_mark",
                              "remove_mark"
                            ]
                          },
                          "from_bar": {
                            "type": "integer"
                          },
                          "to_bar": {
                            "type": [
                              "integer",
                              "null"
                            ]
                          },
                          "beats": {
                            "type": "array",
                            "items": {
                              "type": "number"
                            }
                          },
                          "voice": {
                            "type": [
                              "string",
                              "null"
                            ],
                            "enum": [
                              "melody",
                              "thumb",
                              null
                            ]
                          },
                          "string": {
                            "type": [
                              "string",
                              "null"
                            ],
                            "enum": [
                              "e",
                              "B",
                              "G",
                              "D",
                              "A",
                              "E",
                              null
                            ]
                          },
                          "fret": {
                            "type": [
                              "integer",
                              "null"
                            ]
                          },
                          "length": {
                            "type": [
                              "string",
                              "null"
                            ]
                          },
                          "mark": {
                            "type": [
                              "string",
                              "null"
                            ]
                          }
                        }
                      }
                    }
                  }
                }
                """#),
        AssistantTool(
            name: "rewrite_bars",
            description: """
                Replaces whole bars. For each bar, give the new melody and thumb voices in the \
                same format as the song ("@" places and "=" pitches may be left out); null leaves \
                a voice as it is. Write out every beat of a voice you replace, with all its notes \
                and marks, or they are lost. If anything is wrong, nothing changes and it says \
                why. Sends back the changed bars.
                """,
            parameters: #"""
                {
                  "type": "object",
                  "additionalProperties": false,
                  "required": [
                    "bars"
                  ],
                  "properties": {
                    "bars": {
                      "type": "array",
                      "items": {
                        "type": "object",
                        "additionalProperties": false,
                        "required": [
                          "bar",
                          "melody",
                          "thumb"
                        ],
                        "properties": {
                          "bar": {
                            "type": "integer"
                          },
                          "melody": {
                            "type": [
                              "string",
                              "null"
                            ]
                          },
                          "thumb": {
                            "type": [
                              "string",
                              "null"
                            ]
                          }
                        }
                      }
                    }
                  }
                }
                """#),
    ]
}
