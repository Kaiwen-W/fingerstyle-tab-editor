# M9 — AI assistant: plan

_Approved by the user on 2026-12-24. Written from a planning session with experiments. Slices follow the root [plan.md](../../plan.md) (§3, "Definition of done") and [AGENTS.md](../../AGENTS.md). The tested prompt and tools are in [tested-prompt.md](tested-prompt.md). The spike's throwaway code was never committed. It was deleted on 2026-12-25, as the user asked._

## 1. Goal

A player can ask about the open song and have the AI change it, inside Tirando, using their own OpenAI key or a model running on their Mac. Every change is shown before and after, and nothing is kept until they press Keep.

**It has succeeded when** these four requests work on both real songs (`gp5-examples/`), with OpenAI and with one local model (Qwen4 35B), the saved files open in MuseScore, and the user is happy with the music:
1. "Why is this chord progression used?"
2. "Simplify this bar"
3. "Add wrist thumps on every other beat"
4. "For bars 2–6, make the bass note ring on for as long as possible"

## 2. Requirements

| | Must have |
|---|---|
| R1 | **Ask** about the song. The AI gets every note, length, mark and chord name, the key and capo, and the cursor or selection, so "this bar" works. |
| R2 | Asking a question never locks the tab. |
| R3 | **Edit** anything the editor can edit, as one ⌘Z step. The AI never opens, saves or deletes files. |
| R4 | **Comparison**, like a git diff: the changed bars before and after, drawn as tab with the changes coloured, **including note lengths**, plus a list in words. The app works it out from the two songs, never from what the AI says. |
| R5 | Either version can be played. |
| R6 | Keep or Discard the whole edit. A reply gives a revised version. An edit can be reopened from the chat while the song is open. |
| R7 | The tab is locked only while an edit is being prepared, with a Stop button. Scrolling and playing still work. |
| R8 | **Extras:** (a) name chords, (b) suggest fingering, (c) simplify bars, (d) practice advice, (e) spot mistakes, (f) write new bars or variations. |
| R9 | Where a request is open (ties or let ring?), the AI chooses and says what it chose. |
| R10 | **OpenAI and local models** (LM Studio, Ollama), with room to add Claude later. |
| R11 | Provider and model are chosen in Settings: the list comes from the key's account, with GPT-6.2 Sol preselected. Keys are kept in the Mac's Keychain. |
| R12 | No internet, a bad key, no credit and so on give a plain message, and the song is untouched. |
| R13 | The app goes online only to send a message or check a key or model, and only to the chosen company. With a local model nothing leaves the Mac. |
| R14 | No new dependencies. |
| R15 | The README explains setup, keys, cost and what OpenAI keeps, for people who build from the public repository. |
| R16 | **Every UI slice starts with 2–3 mockups made by Sonnet, published as an artifact. The user picks; only that is built.** |
| R17 | Nothing hidden in the file is lost, bars still add up, and saved files open in MuseScore. |
| | **Nice to have** |
| R18 | Tokens used are shown for each chat. |

**Out of scope:** a ready-made download or notarisation; Claude and other companies (later); web search; audio or images; keeping only some bars of an edit; chats kept after the song closes; answers appearing word by word; local models on another computer.

**Fixed meanings:** "every other beat" is beats 2 and 4 in 4/4. A thump under a held note may split that note with a tie, so it sounds the same.

## 3. Approach

**Chosen by the user on 2026-12-24: C, commands and bar rewriting.** The AI gets the song as text and two tools:
- `edit_song`: a list of musical commands ("add a thump on beats 2 and 4, bars 1–83", "ring the bass on, bars 2–6"). The app does the detailed work.
- `rewrite_bars`: whole bars written anew as text, for anything creative.

Both work on a copy of the song. The app checks the copy, compares it with the original and shows the difference.

| Rejected | Why |
|---|---|
| A: commands only | Creative changes need many tiny steps, and local models get lost. |
| B: rewriting only | Slow for long passages (80 s against 8 s for thumps on a whole song); local models make more mistakes. |
| Sending the whole file back | A song is 2.7–2.9 MB as JSON. |
| Apple's FoundationModels protocol, or an SDK | We would still write the network part, and it adds nothing we need. One small client covers OpenAI, LM Studio and Ollama. |

## 4. Experiment findings (2026-12-24, $2.66 spent)

Both real songs were used. Each edit figure is 18 runs: thumps, simplify and ring on × 2 songs × 3 tries.

| Question | Result | Conclusion |
|---|---|---|
| Which editing method? (GPT-6.2 Sol, medium effort) | A 17/18, 10 s, $0.020 an edit · B 18/18, 25 s, $0.040 · **C 18/18, 6 s, $0.015** | C. The rule set beforehand (both ≥ 16 → B) was overruled for speed, cost and local models. |
| Do local models edit well? (C, thinking off) | Qwen4 35B **18/18**, 50 s · Gemma 4 12B 15/18, 33 s · Qwen3.6 35B 14/18, 28 s. Also counting whether the tune and bass were kept: 16, 13, 13 | Thumps and ring on always worked. Simplify is the weak spot. Recommend Qwen4. |
| Can the AI name chords? (267 places, stored names hidden, bass included) | Sol 95% with notes given as shapes, 93% as they sound, 92% from frets only · local models 14–35% | The app needs no chord namer for OpenAI. Local models need the stored names. |
| Can a local model explain harmony? | Wrong key and wrong chord roles on its own, even with chord names; right main idea 4 times out of 4 when given the key, chord roles and bass line, with small slips | The app must work out these facts (S9.6). |

**What this doesn't show.** Only two songs and three kinds of edit were tried; the extras weren't, except naming chords (R8a). "Ring on" was added after A and B had been seen, which favours C. Two checks were corrected and one added after results were seen, the same for every method. The facts were typed by hand. The user listened to six of the edits, two of each kind, and they sound right (2026-12-24).

**Found on the way, and designed for below:**
1. The tab hides held notes, so Soft Spot looks **identical** before and after "ring on". A plain picture isn't enough.
2. Gemma said it had changed bars when nothing had changed.
3. On GPT-6 models OpenAI never caches `instructions`. The song must go in a first `developer` message with a cache marker. That cuts the input price of later requests about 20 times.
4. LM Studio ignores `strict`, so every answer must be checked by the app.
5. Local "thinking" is on or off, and ran for minutes. Send effort `none`.
6. Rewriting a bar lost the fret stored under a dead note (`techniques.gp5`, bar 3). Changing a note by removing and adding it lost its loudness.
7. Holding a bass note through a chord change sounds muddy, so "ring on" stops there.

## 5. Design

### Engine: new folder `Packages/TabKit/Sources/TabKit/Assistant/` (Foundation only)

| File | What it does |
|---|---|
| `SongText.swift` | The song, or some bars, as the text in tested-prompt.md. Only title and artist from the header; never the file's name or path, or who made the tab. |
| `WrittenBeat.swift` | Everything that text says about one beat: writes it and reads it. |
| `BarText.swift` | Reads that text back into bars. Merges with the old beats at the same place, so data the text doesn't show is kept. |
| `AssistantCommand.swift` | The commands, run through `NoteEditor` on a copy. Marks are **set** or **removed**, never toggled (the editor's own methods toggle). |
| `AssistantTools.swift` | `edit_song` and `rewrite_bars`: the model's JSON in, a changed copy and a short answer out. Also says why an edited copy can't be offered (a bar that isn't full, something else changed, can't be saved). |
| `AssistantEditing.swift` | Marks set and removed; notes held on or cut in two without a change to how they sound. |
| `RingOn.swift` | Holds each bass note until its string is played again, the chord changes, the bar ends, or the hand would stretch over more than 4 frets. |
| `SongFacts.swift` | Key of the shapes, sounding key, each stored chord's role in the key, bass line. |
| `SongChanges.swift` | Compares two songs (below). `SongReading.swift` lays each out as sounding notes and matches the bars, `SongChangesFinding.swift` finds the changes, `SongChangesWording.swift` puts them in words. |
| `AssistantConversation.swift` | The loop: send, run tools on the copy, send results back, at most 10 rounds. Holds the messages. |
| `AssistantPrompt.swift` | The rules and the two tools, as tested. |
| `AssistantProblem.swift` | Everything that can go wrong, with its message for the player. |
| `OpenAIFormat.swift` | Messages to and from the Responses API (`/v1/responses`) as JSON. The only file that knows it, so Claude is one more format file. |
| `AssistantConnection.swift` | `URLSession` behind a protocol, so tests use saved answers and never go online. |

```swift
struct SongChanges {          // SongChanges(before:after:track:)
    var bars: [BarPair]       // before/after bar numbers; one side is nil for an added or deleted bar
    var notes: [NoteChange]   // added, removed, moved, other fret, longer, shorter, marks, loudness, fingering
    var beats: [BeatChange]   // hits, chord names, text, let ring and other marks of the whole beat, words of the lyrics
    var settings: [String]    // tempo, capo, tuning, section names…
    var words: [String]       // "Bars 2–6: 14 bass notes ring longer, by up to 2 beats."
}
struct AssistantProposal { var before, after: Song; var changes: SongChanges; var said: String; var state: State }  // waiting, kept, discarded
```

Bars are matched as a diff matches lines, so one inserted bar is one change, not a change to every later bar.

**Changes to existing engine files**
- `Editing/NoteEditor.swift`: `replaceSong(with:named:at:)`, one undo entry through the existing `store(_:after:…)`. ⌘Z then reads "Undo AI Edit".
- `TabRender/TabLayout.swift`: lay out only some bars, keeping their own numbers. `TabRender/TabDrawing.swift`: today `Highlight` only colours fret numbers; add coloured marks and a line showing how long a changed note lasts, placed with `Bar.x(atTick:)`.
- `tabtool`: `ai-text`, `ai-edit`, `changes`, `ask`.

### App: `App/Sources/`

| File | What it does |
|---|---|
| `AssistantSetting.swift` | Provider, model for each provider, local address. Same pattern as `ExportSetting.swift`; stored in `AppSettings.store`. |
| `KeyStore.swift` | The key in the Keychain, behind a protocol. Tests use one in memory (the switch in `AppSettings.swift`). |
| `AssistantSettingsViewController.swift` | Settings › AI: who answers, the key or address, Check, and the model. |
| `AssistantSession.swift` | One for each song window: the questions and answers, the tokens, and from S9.7 the proposals and the lock. |
| `AskPanelViewController.swift` | The chat, with `AskExchangeView.swift` (a question and its answer), `QuestionBox.swift` and `AnswerText.swift` (the answer's bold and lists; links are dropped). A fourth tab, **Ask**, in `SidePanelViewController.swift` (Left \| Right \| Bar \| Ask). |
| `AssistantEditing.swift` | The lock with its notice, and Keep. |
| `MarksKeyView.swift` | What the marks mean, in Settings › AI; its pieces of tab are `ChangeExample` in `TabRender`. |
| `ComparisonView.swift` | The comparison, in the song area. |
| `ComparisonPlayback.swift` | Plays the changed bars of the version shown, through `SoundPlaying` with `PlaybackPerformance(song:track:playing:)`. |

- **Settings:** two pages in `SettingsWindowController.swift`, Tab (what was there) and AI (design B, picked 2026-12-24). The list of models comes from `AssistantModels.swift` in the engine.
- **Lock:** `NoteEditor` is a value and every edit passes through `ScoreViewController.edit(_:)`, `undoEdit` or `redoEdit`, but the editor has already changed by then. So the lock keeps a copy of the editor, puts it back and shows a message.
- **Screenshots:** `--ask <saved-answers.json>` in `LaunchOptions.swift` and `scripts/app-screenshot.sh` shows a chat or comparison without going online. Saved answers live in the new `Fixtures/assistant/` (`SavedAsk.swift` reads them).
- **Local servers:** the app has no sandbox, so it needs no network permission. Plain `http://localhost` works without `NSAllowsLocalNetworking` (S9.5's test inside the app).

### How a conversation works
1. The first message holds the rules and the whole song (about 21,000 tokens with the tools). It never changes, so OpenAI caches it.
2. Each question adds "(The cursor is in bar 17.)" or "(Selected: bars 1–8.)", and the facts about those bars.
3. If the player has edited since, the changed bars are added as text. If bars were added or removed, or more than half changed, the conversation starts again with the new song.
4. The tab locks at the **first tool call**, not when the message is sent, so questions never lock it. If the song changed in between, the AI is told first.
5. Tools work on a copy. Every result is checked: bars add up, only this track changed, `GP5.write` accepts it and reading it back gives the same song.
6. If something changed, the comparison opens. If nothing did, the chat says so, whatever the AI claims.
7. A reply while an edit is waiting goes on from the edited copy but is still compared with the original. Keep and Discard are passed on to the AI with the next message.

### When something goes wrong

| What happens | What the player sees; the song is unchanged in every case |
|---|---|
| No internet | "There's no internet connection." |
| Key refused (401) | "OpenAI didn't accept this key. Check it in Settings." (in Settings, only the first sentence) |
| The Keychain doesn't give the key | "The Mac's Keychain didn't give Tirando the key. Try again, and choose Allow." |
| Another model, key or track chosen during a chat | Its next answer has a note: "GPT-6.3 Astra starts afresh here and hasn't seen the chat above." |
| Key without the permission (403) | "This key isn't allowed to do that. Give it more permissions at OpenAI, or make a new one." |
| Spending limit reached | "You've reached the spending limit set at OpenAI." |
| No model to choose | "This key has no model that Tirando can use." or "LM Studio has no model yet. Download one there first." |
| No credit (429, `insufficient_quota`) | "Your OpenAI account has no credit left." |
| Too many requests, or server trouble | Two quiet retries, then "OpenAI is busy. Try again in a minute." |
| Local server not running | "LM Studio isn't answering. Open it and start its server." |
| Local model's context too small | "This song needs about 37,000 tokens of context. Set it higher in LM Studio." |
| Answer cut off, 10 rounds reached, or Stop | The unfinished edit is dropped, and the chat says so. |
| Tool call that can't be read, an unknown command, or a bar that isn't there | The AI gets the reason and tries again. |
| The song was edited after the comparison was made | Keep is greyed out: "The song has changed since. Ask again." |
| No stored chord names with a local model | A note in the chat: "This song has no chord names, so this may name chords wrongly." |

OpenAI's own error text can repeat part of the key, so it is never shown or logged.

## 6. Slices

**Every slice:** write its tests first and show them failing for the right reason; `scripts/check.sh` prints `ALL CHECKS PASSED`; explain it in plain language; update progress.md and the commands in AGENTS.md; one commit; ask before the next.

**Slices marked UI** begin with the mockups of R16, and stop until the user has picked. S9.8 builds from the design picked in S9.7, and S9.11 and S9.12 from the one picked in S9.10; if one of them needs something that design doesn't show, make new mockups first. Before the commit, take light and dark screenshots, look at them, and show them to the user.

**Live checks** send songs to OpenAI and cost money. They are never part of `scripts/check.sh`. Ask before each run and say its spending limit.

### S9.1 Song as text, and back (engine) — done 2026-12-24
Rewriting is where data could be lost, so it comes first. Covers R1, R3, R17.
- [x] Every bar of both real songs and all of `Fixtures/generated/` can be written as text, read back and swapped in, and the song is **equal** to the original. This includes the fret under a dead note.
- [x] These are refused with a reason, and nothing changes: a bar that doesn't fill; a tie with nothing before it; two notes on a string; a string the other voice is using; a fret the guitar doesn't have; an unknown mark; a bar that isn't there; text GP5 can't store (`♯`).
- [x] Rewriting one bar leaves every other bar and track equal, and keeps chord names, loudness, fingering, tempo changes and lyrics of beats that stay.
- [x] The text contains no file name, path or tab author.
- Tests first: `AssistantTextTests`
- Prove: `scripts/test.sh AssistantTextTests` · `scripts/tabtool ai-text gp5-examples/soft-spot.gp5`

### S9.2 Commands (engine) — done 2026-12-24
Covers R3, R9, R17. Commands: set, remove and hold a note; set a length; make, insert and delete a beat; add and remove a mark or hit; ring on.
- [x] One command puts thumps on beats 2 and 4 of all 83 bars of No Punctuation. The 2/4 bars (7, 20, 33, 42, 55) get beat 2 only. No note changes in pitch, start or length.
- [x] Ring on, bars 2–6: the notes on the A and E strings last 21.5 crotchets in total in Soft Spot (11.5 before) and 20.25 in No Punctuation (9 before). None is made to ring past a chord change, its string being played again, or the bar line. (Soft Spot itself holds the F♯ of bar 2 into the Bm/F♯ it belongs to.)
- [x] Adding a mark twice is the same as adding it once.
- [x] A note whose fret is changed keeps its loudness and marks.
- [x] A refused command says why, and the others still run. A call that changes nothing says so. More than 500 commands, or bars outside the song, are refused.
- [x] Edited copies of both songs open in MuseScore.
- Tests first: `AssistantCommandTests`
- Prove: `scripts/test.sh AssistantCommandTests` · `scripts/tabtool ai-edit gp5-examples/no-punctuation.gp5 --calls <calls.json> --out out/x.gp5` · `scripts/musescore-check.sh out/x.gp5`

### S9.3 What changed (engine) — done 2026-12-24
Covers R4.
- [x] Two equal songs give no changes.
- [x] Ring on in Soft Spot, where the drawn tab is identical, lists each longer note with its old and new length.
- [x] Each kind of change in `SongChanges` is found by a test of its own.
- [x] One bar inserted in the middle is one added bar. No later bar counts as changed.
- [x] The list uses British note names and groups what belongs together.
- Tests first: `SongChangesTests`
- Prove: `scripts/test.sh SongChangesTests` · `scripts/tabtool changes gp5-examples/no-punctuation.gp5 out/x.gp5`

### S9.4 Talking to the AI (engine, command line)
The whole path without any UI. Covers R1, R9, R10, R12, R13, R14. **From here the project can go online:** the same commit replaces the "Any network use" line under "Out of scope" and risk 10 in the root plan.md with R13.
- [x] With saved answers: tool calls are run and answered, at most 10 rounds; Stop ends it at once; every row of the table in §5 gives its message and leaves the song equal.
- [x] The key appears in no message, error or log. `tabtool ask` takes it from the environment, never as an argument.
- [x] A "this Mac" address other than `localhost`, `127.0.0.1` or `::1` is refused.
- [x] Only `OpenAIFormat.swift` contains names from OpenAI's format.
- [x] `Package.swift` lists no new dependency.
- [x] New `scripts/ai-check.py` (standard library only; refuses to start without a spending limit) repeats the spike's 18 edits and prints a table. **Sol passes ≥ 16 of 18 and Qwen4 ≥ 14.** The simplify check also counts whether the tune and bass were kept.
- [x] In a second question to OpenAI, at least 90% of the first message comes from the cache.
- Tests first: `AssistantConversationTests`
- Prove: `scripts/test.sh AssistantConversationTests` · `scripts/tabtool ask gp5-examples/soft-spot.gp5 "Simplify this bar" --bar 17 --out out/x.gp5` · `scripts/ai-check.py --limit 1.00` (about $0.30 for the edits in the spike)

### S9.5 Settings for AI (UI) — done 2026-12-25
Covers R10, R11, R12, R13, R15, R16.
- [x] Choose OpenAI or This Mac; paste a key; Check says whether it works; choose a model from the account's or server's own list. GPT-6.2 Sol is preselected when the account has it.
- [x] The key is in the Keychain and not in the app's preferences file. Remove Key deletes it. Tests never touch the real Keychain.
- [x] A test inside the app reaches a small server on `http://localhost`. This settles `NSAllowsLocalNetworking`.
- [x] Opening the app, a song or Settings sends nothing.
- [x] README: "It never goes online" is replaced. It covers getting a key, setting a spending limit, what is sent and what OpenAI keeps, setting up LM Studio (model, context size), and why macOS may ask for the Keychain again after a rebuild.
- Tests first: `AssistantSettingTests`; more in `SettingsWindowTests`
- Prove: `scripts/test-app.sh` · install with `scripts/build-app.sh` twice, and note what the Keychain asks

### S9.6 Ask: questions (UI)
Covers R1, R2, R10, R12, R16, R18.
Picked 2026-12-25: a chat in the side panel (A), example questions while the chat is empty (1a) and a New Chat button (2a). ⌘J opens it.
- [x] The Ask tab opens in the side panel, with a shortcut that isn't taken (root plan.md §5). With no key or model it says how to set one up.
- [x] A question about "this bar" carries the cursor's bar, or the selection.
- [x] While an answer is awaited the song can be edited, and Stop works.
- [x] `SongFacts` gives the right shape key, sounding key, chord roles and bass line for Soft Spot 1–8 and No Punctuation 38–41 (example in tested-prompt.md). It gives no roles when the song has no chord names.
- [x] The tokens used are shown for the chat.
- [x] Closing the song ends the chat and any request.
- [x] Live: "Why is this chord progression used?" on Soft Spot 1–8 and 25–32 and No Punctuation 8–11 and 38–41, with Sol and Qwen4. The key and every named chord are right. The user judges the explanations.
- Tests first: `SongFactsTests` (engine), `AskPanelTests` (app)
- Prove: `scripts/test.sh SongFactsTests` · `scripts/test-app.sh` · `scripts/app-screenshot.sh out/ask.png light gp5-examples/soft-spot.gp5 --ask <answers.json>`

### S9.7 Edits and the comparison (UI) — done 2026-12-25
The mockups cover S9.7 and S9.8 together, and must show a ring-on edit (note lengths) and an edit to the whole song. Covers R3, R4, R6, R7, R9, R16, R17.
Picked 2026-12-25: one tab with the changes marked, in the tab's place (B); a longer note is a line after its number (1a); an edit to the whole song shows all its changed bars in one scroll (2a).
Added 2026-12-25 at the user's wish: Settings › AI explains the six marks under its settings (A), and a round “?” beside the small key opens it (1a).
- [x] From the first tool call until the comparison opens, no key, menu, panel or box changes the song. Each says why. Scrolling, playing and saving work. Stop unlocks at once.
- [x] The comparison shows only the changed bars, with their own numbers, before and after, with every change in `SongChanges` marked. Colour is never the only sign. **Ring on in Soft Spot is visibly different.**
- [x] The list in words comes from `SongChanges`. When the AI claims an edit but nothing changed, the chat says nothing changed.
- [x] Keep puts the whole edit in as one step, and ⌘Z gives back an equal song. Discard leaves it equal. The song counts as unsaved only after Keep.
- [x] Keep is greyed out, with the reason, if the song has changed since.
- [x] No code in `Assistant/` or the session writes a file.
- Tests first: `AssistantEditTests`, `ComparisonTests` (app); snapshots `changes`, `changes-dark` (engine)
- Prove: `scripts/test-app.sh` · `scripts/review.sh` · screenshots with `--ask`

### S9.8 Hear, revise, reopen (UI) — done 2026-12-25
Uses the look chosen in S9.7. Covers R5, R6.
- [x] Before and After each play the changed passage, and playing one stops the other.
- [x] A reply gives a new comparison, still against the original song.
- [x] The next message tells the AI whether the last edit was kept or discarded.
- [x] Every edit in the chat can be reopened while the song is open. One already kept or discarded says so and can't be kept again.
- Tests first: `ComparisonTests`, `AssistantConversationTests`
- Prove: `scripts/test.sh AssistantConversationTests` · `scripts/test-app.sh`; the user listens

### S9.9 The rest of the editor (engine)
Completes R3, using the existing methods in `TabKit/Editing/`. Adds commands for loudness, fingers, bends, harmonics, grace notes, chord names, section names, tempo, time and key signatures, feel, repeats, endings and directions, double bars, insert, delete and copy bars, capo and tuning, and lyrics.
- [ ] A test lists every public edit in `TabKit/Editing/` and fails if one has neither a command nor a written reason.
- [ ] Each new command appears in `SongChanges`, is one undo step, and survives saving and reopening.
- [ ] Live: the 18 edits still pass as in S9.4, so the longer list hasn't confused the models.
- Tests first: `AssistantCommandTests`, `SongChangesTests`
- Prove: `scripts/test.sh AssistantCommandTests` · `scripts/writer-check.sh` · `scripts/ai-check.py --limit 1.00`

### S9.10 Name chords, suggest fingering (UI: how the extras are offered)
The mockups show how all six extras are offered. Covers R8a, R8b, R16.
- [ ] Name chords: with the stored names hidden, Sol gets ≥ 90% of the 267 right, bass included. Existing names aren't overwritten unless asked.
- [ ] Fingering: every fretted note in the chosen bars gets a finger, open strings get none, and no finger is on two frets at once. An answer that breaks this goes back to the AI.
- [ ] With a local model, naming chords warns that it is unreliable.
- Tests first: `AssistantCommandTests` (fingering rules), `AskPanelTests`
- Prove: `scripts/test.sh AssistantCommandTests` · `scripts/test-app.sh` · `scripts/ai-check.py --only chords,fingering --limit 1.00`; the user plays the fingering

### S9.11 Simplify, practice advice, spot mistakes (UI)
Uses the look chosen in S9.10. Covers R8c, R8d, R8e.
- [ ] Simplify: fewer notes, no wider stretch counting held notes, and each beat's tune note and each half bar's bass note kept: Sol 6 of 6, Qwen4 ≥ 4 of 6 (the spike's results).
- [ ] Practice advice names real bars. Clicking one goes there.
- [ ] Spot mistakes: in copies of both songs with 5 planted mistakes each, Sol finds ≥ 4 in each and reports ≤ 3 that aren't mistakes. It only reports; fixing is a separate edit.
- Tests first: `AskPanelTests` (bar links); the planted mistakes are written before the prompt
- Prove: `scripts/test-app.sh` · `scripts/ai-check.py --only simplify,mistakes --limit 1.50`

### S9.12 New bars and variations (UI)
Uses the look chosen in S9.10. Covers R8f.
- [ ] "Write a 4-bar intro" adds 4 bars that add up, in the song's key and time, and the comparison shows them as added.
- [ ] "Give me a variation of bars 9–12" changes only those bars.
- [ ] Section names, repeats and lyrics after new bars stay with their own bars.
- Tests first: `AssistantCommandTests`, `ComparisonTests`
- Prove: `scripts/test.sh AssistantCommandTests` · `scripts/test-app.sh`; the user listens to three of each

### S9.13 Final check
Covers §1.
- [ ] The four requests are made in the installed app on both songs, with Sol and with Qwen4. The user accepts each result or says what is wrong.
- [ ] One edit and one question are tried with Ollama; the README says what was found.
- [ ] Every file kept and saved opens in MuseScore.
- [ ] The README's setup steps are followed from a fresh clone.
- Prove: `scripts/check.sh` · `scripts/musescore-check.sh <file>` · `scripts/build-app.sh`

## 7. Risks, migration and rollback

| Risk | How it's handled |
|---|---|
| An edit silently loses something in the file | S9.1's equality test on every bar; the save-and-reread check before every comparison; ⌘Z; the existing `.bak` file |
| It passes the checks but sounds bad | Comparison, Play and Discard. The user judges real edits in S9.7 to S9.13. |
| Cost surprises | 10 rounds at most, caching, tokens shown, README advice to set a spending limit at OpenAI |
| The key leaks | Keychain only; never in logs, errors, fixtures or arguments. Saved answers are searched for keys before they are committed. |
| A song file contains text meant to steer the AI | The AI has only the two tools, on a copy of the open song. It can't reach files or other addresses. |
| The assistant works while the player edits (concurrency) | It only touches a copy; the lock and the "song has changed" check guard Keep. |
| Models or OpenAI's format change | One format file; the model is a setting; rerun `scripts/ai-check.py` |
| A local model needs a lot of memory (Qwen4 is a 33 GB download) | The README names Gemma 4 12B (7.6 GB) as the smaller, weaker choice. |

**Migration:** none. The .gp5 format doesn't change. The new preferences and one Keychain item are only added.

**Rollback:** revert the slice's commit. Until a provider is set up, the assistant does nothing and never goes online. Leftovers are the Keychain item (Remove Key deletes it) and unused preferences.

## 8. Open questions and unverified assumptions

**Settled by the user on 2026-12-24**
- The six spike edits sound right, so the "ring on" and simplify rules stay as tested.
- The songs in `gp5-examples/` stay public on GitHub.

**To watch**
- The limits in S9.10 to S9.12 (90% of chords, 4 of 5 mistakes, …) were proposals, approved with this plan. Only chords and simplify were tried in the spike, so tell the user if one turns out wrong; don't quietly change it.

**Assumed, and where it gets settled**
- Edits work as well with notes given as shapes as they did with sounding notes: S9.4
- One prompt works for both questions and edits: settled in S9.6. Sol passed 18 of 18 edits and got all four questions right. Qwen4 needed reminders about questions, and its explanations still have slips
- Ollama behaves like LM Studio, including effort `none` (only its documentation was read): S9.13
- macOS asks for Keychain access after each rebuild, because the app has no signing identity. S9.5 only saves, finds and deletes the key and never reads it, so this shows at the first question. Seen in S9.6: it asks once for a build, then not again; after a rebuild wasn't tried
- The key signature stored in a file is right. If it isn't, the facts are wrong too, so they say "according to the file": S9.6
- The chat fits the side panel, which is 340 points wide at most: S9.6's mockups
- OpenAI's data rules and spending limits were read again for the README on 2026-12-24 (S9.5). The user's own key worked in the installed app on 2026-12-25
