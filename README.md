<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Brand/logo-horizontal-gold.svg">
    <img src="Brand/logo-horizontal-black.svg" alt="Tirando" width="440">
  </picture>
</p>

<p align="center">A Mac app for reading, editing and playing solo fingerstyle guitar tabs.</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/tirando-dark.png">
    <img src="docs/tirando-light.png" alt="A song open in Tirando, with standard notation above the tab, sections on the left and playback controls below" width="900">
  </picture>
</p>

Tirando opens Guitar Pro 5 files (`.gp5`), lets you edit one six-string guitar track from the keyboard, and saves back to the same format. It also writes marks that fingerstyle players need and other tab apps often lack, such as wrist thumps, body knocks and nail snares.

The name is Spanish for the *free stroke*: the finger plucks one string and swings clear of the next.

> **Status:** a personal project, built for one guitarist's own use. It has no ready-made download, so you need to build it yourself.

## What it does

- **Reads and writes `.gp5`** (versions 5.00 and 5.10). Anything in a file that Tirando doesn't show, such as other tracks and sound settings, is kept and saved back unchanged.
- **Keyboard-first editing**, with unlimited undo, copy and paste, two voices, alternate tunings and capo.
- **Fingerstyle techniques:** hammer-ons, slides, bends, vibrato, harmonics, grace notes, palm mute, let ring, slaps, strums, rasgueado, and fingering for both hands.
- **Percussive hits:** wrist thump, knock, golpe and nail snare.
- **Text on the page:** chord names, section names and lyrics.
- **Playback** that follows the page, with a tempo slider, looping, a metronome, a count-in, dynamics and swing.
- **Standard notation** above the tab, worked out from the tab. You can view it but not edit it.
- **PDF export**, and light and dark mode.

There is no tracking and no update check. Tirando goes online only if you [set up its AI assistant](#ai-assistant) to use OpenAI.

## Build it

You need:

- a Mac with Apple Silicon and macOS 27
- Xcode
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

```sh
git clone https://github.com/Kaiwen-W/tirando.git
cd tirando
scripts/bootstrap.sh   # once: checks the tools and sets up the project
scripts/run.sh         # builds the app and opens it
```

`bootstrap.sh` also downloads PyGuitarPro, which is only used for testing.

**Sound isn't included.** The guitar recordings aren't in this repository, so a fresh copy opens, edits and saves songs, but can't play them. For the same reason, `scripts/build-app.sh`, which installs the app in `~/Applications`, stops without them.

To try it, open a song from [`gp5-examples`](gp5-examples).

## A few keys

| Key | What it does |
|---|---|
| `0`–`9` | Type a fret |
| `←` `→` `↑` `↓` | Move by beat or string |
| `⌥1`–`⌥7` | Note length, from semibreve to hemidemisemiquaver |
| `H` `S` `B` `V` | Hammer-on or pull-off, slide, bend, vibrato |
| `N` `L` `M` | Natural harmonic, let ring, palm mute |
| `W` | Wrist thump |
| `⇧W`, then `K` `G` `N` | Knock, golpe, nail snare |
| `C` | Chord name |
| `Space` | Play or pause |
| `⌘L` | Loop the selected bars |
| `⌘F` | Go to a bar, section or lyric |
| `⇧⌘E` | Export as PDF |
| `⌘J` | Ask the AI about the song |

Every technique is also in the menus, with its shortcut.

## AI assistant

> **Being built.** You can ask questions about the open song, and ask for changes to its notes, lengths, marks and hits.

Press `⌘J` to open Ask beside the tab, and type a question such as “Why is this chord progression used?”. “This bar” means the bar the cursor is in, or the bars you've selected. Its answers can be wrong.

When you ask for a change, such as “Add thumps on beats 2 and 4”, the AI works on a copy. The tab is locked while it does; Stop unlocks it. Then the changed bars take the tab's place, with every change marked and listed in words, and Before and After (`←` and `→`) switch between them. Play (`Space`) plays the changed bars of the version you're looking at. The “?” opens Settings › AI, which explains the marks. Nothing in your song changes until you press Keep, and `⌘Z` takes the whole change back. Discard leaves the song as it was. While the song is open, Look again in the chat shows an earlier change once more.

It's off until you choose who answers: OpenAI, which costs money, or a model that runs on your own Mac, which is free.

### Use OpenAI

You need an OpenAI account with credit. This is separate from a ChatGPT subscription.

1. Make a key on OpenAI's [API keys page](https://platform.openai.com/api-keys). A key with all permissions is simplest. A restricted one has to be allowed to list models and to make requests.
2. Set a monthly limit for your project under Project settings › Limits, and choose to enforce it. OpenAI's [guide to spending limits](https://developers.openai.com/api/docs/guides/spend-limits) explains how. A budget that isn't enforced only sends you a warning.
3. In Tirando, open Settings… › AI, choose OpenAI, paste the key and click Check. Checking is free and sends nothing about your songs. If your account has GPT-6.2 Sol, it's chosen for you.

**What is sent, and when.** Nothing is sent when you open Tirando, a song or Settings. When you ask something, your question goes to OpenAI with the song's notes, title and artist, and with its chord names, section names and other text on the page. The file's name, its place on your Mac and the name of whoever wrote the tab are never sent.

**What OpenAI keeps.** By its [data rules](https://developers.openai.com/api/docs/guides/your-data), as read in December 2026, OpenAI doesn't train on what is sent with an API key unless you agree to it. It can keep logs for up to 30 days to look for misuse, or longer if the law requires it. Tirando asks it not to store the conversation.

**Where the key is.** It's in your Mac's Keychain, never in Tirando's preferences. Remove Key deletes it from your Mac. To make it useless everywhere, delete it on OpenAI's page too.

After you build Tirando again, macOS may ask whether it can use the key. A copy you build yourself isn't signed by a registered developer, so to macOS each build looks like a different app. Enter your Mac's password and choose Always Allow.

### Use a model on your Mac

Nothing leaves your Mac this way, but the answers are weaker and slower, and the model needs a lot of memory.

1. Install [LM Studio](https://lmstudio.ai) and download a model that can use tools. Qwen4 35B (`qwen/qwen4-35b-a3b`, about 32 GB) did best in our tests, though it still got about one edit in five wrong. Gemma 4 12B (about 8 GB) is smaller and makes more mistakes.
2. Load the model with a **context length** of at least 40,000 tokens, or 80,000 if your Mac has the memory. LM Studio's own setting is often too small for a whole song.
3. Start LM Studio's server on its Developer page.
4. In Tirando, open Settings… › AI, choose This Mac and click Check. The address is already filled in, unless you changed it in LM Studio.

## What it doesn't do

- Other formats, such as `.gp`, `.gpx`, MusicXML and MIDI.
- Bass, drums, seven-string guitar, or editing more than one track.
- Windows, iPad, Intel Macs, or macOS before 27.

Before Tirando first saves over a file, it keeps a copy of the original beside it, ending in `.bak`.

## For developers

Tirando is written in Swift 6 with AppKit.

| Folder | What's inside |
|---|---|
| [`Packages/TabKit`](Packages/TabKit) | The engine: song model, `.gp5` reading and writing, editing, page layout and playback events. It has no user interface and can be tested from the command line. |
| [`App`](App) | The Mac app |
| [`scripts`](scripts) | Building, testing and checking |
| [`Fixtures`](Fixtures) | Test songs, including deliberately damaged ones |
| [`Brand`](Brand) | The logo and how to use it |

Useful commands:

```sh
scripts/tabtool dump song.gp5                 # a song as plain text
scripts/tabtool pdf song.gp5 --out song.pdf   # a song as a PDF
scripts/test.sh <SuiteName>                   # one group of engine tests
scripts/check.sh                              # every check; also needs MuseScore 4
```

[`plan.md`](plan.md) explains the design and the decisions behind it.

## Credits and licence

- Music symbols: [Bravura](https://github.com/steinbergmedia/bravura) by Steinberg, under the [SIL Open Font License](Packages/TabKit/Sources/TabRender/Resources/Bravura-OFL.txt).
- File checks: [PyGuitarPro](https://github.com/Perlence/PyGuitarPro) and [MuseScore](https://musescore.org).

Tirando's code is under the [MIT License](LICENSE): you can use, change and share it as long as you keep the licence notice. That doesn't cover the songs in `gp5-examples`, which belong to their writers, or Bravura, which has its own licence.

Tirando isn't connected with Guitar Pro or its maker, Arobas Music.
