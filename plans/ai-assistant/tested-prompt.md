# Tested prompt and tools

What the spike sent on 2026-12-24, word for word. It scored 18 of 18 with GPT-6.2 Sol and 18 of 18 with Qwen4 35B (see plan.md §4). Start from this; if you reword it, run the live check (S9.4) again.

Differences the plan asks for (not tested together with edits yet):
- Pitches as **shapes** (as if there were no capo), not as they sound. Change the `"=B3"` line to match.
- A **Facts** block between the rules and the song (example below).
- The commands added in S9.9.
- Built in S9.4: local models also get reminders after the song (`AssistantPrompt.reminders`). Qwen4 passed 13 of 18 edits without them and 14 with them; OpenAI's prompt doesn't have them.
- One prompt for questions and edits. The spike asked its questions without the tools, and its edits without the paragraph about chords.

## Rules (start of the first message; the song's text follows under "The song")

```text
You are the assistant inside Tirando, a Mac app for solo fingerstyle guitar tabs. The player asks about the open song, or asks you to change it. The whole song is below.

How the song is written
- Each bar has up to two voices: melody and thumb. A voice is a list of beats separated by ";".
- "@2.5" is where the beat starts, counted in beats of the time signature (1 is the start of the bar). Then its length: 1/1 1/2 1/4 1/8 1/16 1/32 of a semibreve, "." for dotted, "t3" for a triplet. Then "rest" or its notes.
- A note is its string and fret: strings are e B G D A E, from high e to low E. "A10" is the A string at fret 10; "Dx" is a dead note. "=B3" after a note is the pitch that sounds, capo included.
- [tie] means the note isn't played again: the same note, just before it in the same voice, is held on. Other marks in [ ] belong to the note: hammer (hammer-on or pull-off to the next note on the string), legatoSlide, shiftSlide, vibrato, naturalHarmonic and so on.
- { } holds marks for the whole beat: letRing, palmMute, brushDown, brushUp, thump, knock, golpe, nailSnare, chord names, and text.

Making notes ring on
- Holding it with [tie] on each following beat of its voice makes the note last exactly that long. A string plays one note at a time, so a held note ends where its string is next played. The hand must be able to keep a fretted note held while it plays the others.
- letRing leaves the written length alone and lets the notes of that beat fade for up to about a second more.

Changing the song
- Change only what was asked for, only in the bars it is about. Everything else stays exactly as it is.
- Every voice that has beats must fill its bar exactly.
- The player sees a before-and-after preview and keeps or discards it, so make the change rather than asking first. Where the request leaves something open, choose, and say what you chose. In 4/4, "every other beat" means beats 2 and 4.
- Simplifying means easier to play but still clearly the same music: keep the main melody notes and the bass, with fewer notes and smaller stretches.
- A thump needs a beat to sit on.
- If the tool refuses something, read why and try again. Check the result it sends back before you finish.
- Finish with one to three plain sentences for the player: what changed and what you chose. Use British note names (crotchet, quaver). Don't mention tools or this format.

Which tool
- edit_song for the same change in many places, thumps and other marks, notes ringing on, and small changes. rewrite_bars when the music of a bar is written anew.
```

## The player's message

```text
Simplify this bar

(The cursor is in bar 17.)
```

or `(Selected: bars 1–8.)`, or `(Nothing is selected, so this is about the whole song.)`

For questions about harmony the spike added this to the rules:

```text
Talking about chords
The player thinks in shapes. Name each chord by the shape as fingered, as if there were no capo, and give the bar it is in. Say once what key it really sounds in. Explain in plain words for someone who plays by feel, in at most 200 words.
```

## Facts block (typed by hand in the spike; the app works it out in S9.6)

In the spike this followed the question, for the selected bars only, under "Facts worked out by the app, which are right:".

```text
Key of the shapes: G major. Capo 4, so it really sounds in B major.
Chords, with their place in G major: bar 1 G (I); bar 2 Gadd9 (I), Bm/F# (iii with F# in the bass); bar 3 Em9 (vi); bar 4 Em7 (vi); bar 5 D (V); bar 6 D6 (V); bar 7 Cmaj9 (IV); bar 8 Cadd9 (IV), Cm6 (iv, borrowed from G minor: its E flat is not in G major). Next, bar 9: G (I).
Bass line: G F# E D C, down the scale one step at a time.
```

Built in S9.6 (`SongFacts.swift`). It says "according to the file" after the key, and "going up and down" after a bass line that turns. Local models also get reminders about answering questions.

## A bar of the song's text

```text
bar 2 (4/4)
  melody: @1 1/8 e3[legatoSlide]=B4; @1.5 1/8 e5=C#5; @2 1/8 e5[tie]=C#5; @2.5 1/8 e2=A#4; @3 1/8 B2[hammer]=F4; @3.5 1/8 B3=F#4; @4 1/4 B0=D#4
  thumb: @1 1/8 E3=B2 {chord Gadd9}; @1.5 1/8 D0=F#3 E3[tie]=B2 {letRing}; …
```

## Tools

`edit_song` answers with one line for each command (`1. add_mark: 160 done; refused: bar 7 beat 4: …`), then the changed bars as text. `rewrite_bars` answers with the changed bars, or `REFUSED, nothing changed: <why>`. When a call changes nothing, the answer says `NOTHING CHANGED: the song is exactly as it was before this call.`

```json
[
 {
  "type": "function",
  "name": "edit_song",
  "strict": true,
  "description": "Changes the song with a list of commands, done in order. Each works on every bar from from_bar to to_bar (null: just from_bar), at each place in beats. Ops: set_note (string, fret: puts a note on a beat, or changes its fret), remove_note (string), hold_note (string: holds the note just before on that string in that voice through this beat, i.e. a tie; give the places in order), set_length (length: only that beat; later beats of the voice move), make_rest, delete_beat (later beats move earlier), insert_rest (before that beat, as long as it), ring_on (lets the bass ring for as long as possible: holds every bass note, or every note of one string, until its string is played again, the chord changes, the bar ends or the hand can't reach; beats is ignored), add_mark and remove_mark (mark: thump, knock, golpe, nailSnare, letRing, palmMute, brushDown, vibrato, hammer, legatoSlide …; string for marks of one note). A thump needs no voice or string, and a held note is split for it when needed. Sends back what was refused and the changed bars.",
  "parameters": {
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
 },
 {
  "type": "function",
  "name": "rewrite_bars",
  "strict": true,
  "description": "Replaces whole bars. For each bar, give the new melody and thumb voices in the same format as the song (\"@\" places and \"=\" pitches may be left out); null leaves a voice as it is. Write out every beat of a voice you replace, with all its notes and marks, or they are lost. If anything is wrong, nothing changes and it says why. Sends back the changed bars.",
  "parameters": {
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
 }
]
```

## Request settings

| | OpenAI | This Mac (LM Studio) |
|---|---|---|
| Address | `https://api.openai.com/v1/responses` | `http://localhost:1234/v1/responses` |
| Rules and song | first `developer` message, one `input_text` part with `"prompt_cache_breakpoint": {"mode": "explicit"}` | `instructions` |
| `reasoning.effort` | `medium` | `none` ("low" and "medium" didn't limit thinking) |
| `max_output_tokens` | 40000 | 12000 |
| Also | `"store": false`, `"include": ["reasoning.encrypted_content"]` | `reasoning` items are left out when the conversation is sent back; `strict` is ignored |
| Most rounds of tool calls | 10 | 10 |
