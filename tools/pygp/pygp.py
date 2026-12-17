"""Test tooling built on PyGuitarPro, the independent reference reader for GP5 files.

Usage (via scripts/pygp):
  inventory <file-or-folder>...   what each GP5 file contains, in plain text
  roundtrip <in.gp5> <out.gp5>    read with PyGuitarPro and write straight back
  make-fixtures <folder>          write small generated GP5 files used by tests
  json <file.gp5>                 PyGuitarPro's reading as reference JSON (same shape as `tabtool json`)
  references [--check]            write (or check) Fixtures/reference/*.json for every test file
  compare <ours.json> <ref.json>  print MATCH, or each difference, for the sections ours covers
"""

import json
import sys
import tempfile
from collections import Counter
from pathlib import Path

import guitarpro
from guitarpro import models as m
from guitarpro.gp5 import GP5File

def _tied_note_value(self, note):
    """PyGuitarPro 0.11's getTiedNoteValue, finding the current voice and beat by identity.

    The original uses list.index(), which compares by equality: an identical earlier beat makes a
    tie resolve from the wrong place. Seen in no-punctuation.gp5 bar 47 beat 9 (PyGuitarPro says
    fret 0; MuseScore reads D#4 tied from D#4, i.e. fret 3). Everything else is unchanged.
    """
    measure = note.beat.voice.measure
    voice_index = next(i for i, v in enumerate(measure.voices) if v is note.beat.voice)
    for i, measure in enumerate(reversed(measure.track.measures)):
        voice = measure.voices[voice_index]
        if i == 0:
            beats = voice.beats[:next(j for j, b in enumerate(voice.beats) if b is note.beat)]
        else:
            beats = voice.beats
        for beat in reversed(beats):
            if beat.status != m.BeatStatus.empty:
                for previous in beat.notes:
                    if previous.string == note.string:
                        return previous.value
    return -1


GP5File.getTiedNoteValue = _tied_note_value

ROOT = Path(__file__).resolve().parents[2]
REFERENCE_SOURCES = ["gp5-examples", "Fixtures/generated"]
GP5_VERSIONS = {"FICHIER GUITAR PRO v5.00": (5, 0, 0), "FICHIER GUITAR PRO v5.10": (5, 1, 0)}

NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
DURATION_NAMES = {1: "whole", 2: "half", 4: "quarter", 8: "eighth", 16: "16th", 32: "32nd", 64: "64th"}
DYNAMIC_NAMES = {15: "ppp", 31: "pp", 47: "p", 63: "mp", 79: "mf", 95: "f", 111: "ff", 127: "fff"}


def pitch_name(midi):
    return f"{NOTE_NAMES[midi % 12]}{midi // 12 - 1}"


def gp5_files(paths):
    for path in map(Path, paths):
        if path.is_dir():
            yield from sorted(path.glob("*.gp5"))
        else:
            yield path


def summarize(counter):
    return ", ".join(f"{name} x{count}" for name, count in counter.most_common()) or "none"


def note_techniques(note, found):
    e = note.effect
    for flag in ["accentuatedNote", "heavyAccentuatedNote", "ghostNote", "hammer", "letRing",
                 "palmMute", "staccato", "vibrato"]:
        if getattr(e, flag):
            found[flag] += 1
    if e.bend:
        found["bend"] += 1
    if e.grace:
        found["grace note"] += 1
    if e.harmonic:
        found[f"harmonic ({type(e.harmonic).__name__.replace('Harmonic', '').lower()})"] += 1
    for slide in e.slides:
        found[f"slide ({slide.name})"] += 1
    if e.trill:
        found["trill"] += 1
    if e.tremoloPicking:
        found["tremolo picking"] += 1
    # Real fingers are 0 (thumb) to 4; open is -1 and PyGuitarPro's hidden "unknown" is -2.
    if e.leftHandFinger is not None and e.leftHandFinger.value >= 0:
        found["left-hand fingering"] += 1
    if e.rightHandFinger is not None and e.rightHandFinger.value >= 0:
        found["right-hand fingering"] += 1
    if note.type == m.NoteType.dead:
        found["dead note"] += 1
    if note.type == m.NoteType.tie:
        found["tie"] += 1


def beat_techniques(beat, found):
    e = beat.effect
    if e.stroke and e.stroke.direction != m.BeatStrokeDirection.none:
        found[f"strum ({e.stroke.direction.name})"] += 1
    if e.hasRasgueado:
        found["rasgueado"] += 1
    if e.pickStroke != m.BeatStrokeDirection.none:
        found[f"pick stroke ({e.pickStroke.name})"] += 1
    if e.slapEffect != m.SlapEffect.none:
        found[e.slapEffect.name] += 1
    if e.fadeIn:
        found["fade in"] += 1
    if e.tremoloBar:
        found["tremolo bar"] += 1
    if e.vibrato:
        found["wide vibrato"] += 1


def inventory(path):
    song = guitarpro.parse(str(path))
    beats_per_voice, durations, tuplets, techniques = Counter(), Counter(), Counter(), Counter()
    beat_texts, chord_names, mix_changes, dynamics = [], [], Counter(), Counter()
    for track in song.tracks:
        for measure in track.measures:
            for v, voice in enumerate(measure.voices, start=1):
                for beat in voice.beats:
                    if beat.status == m.BeatStatus.empty:
                        continue
                    beats_per_voice[f"voice {v}"] += 1
                    name = DURATION_NAMES.get(beat.duration.value, str(beat.duration.value))
                    durations[name + (" dotted" if beat.duration.isDotted else "")] += 1
                    t = beat.duration.tuplet
                    if (t.enters, t.times) != (1, 1):
                        tuplets[f"{t.enters}:{t.times}"] += 1
                    if beat.status == m.BeatStatus.rest:
                        techniques["rest"] += 1
                    if beat.text:
                        beat_texts.append(beat.text)
                    if beat.effect.chord:
                        chord_names.append(beat.effect.chord.name or "(no name)")
                    if beat.effect.mixTableChange:
                        mtc = beat.effect.mixTableChange
                        for field in ["tempo", "volume", "instrument", "balance", "chorus", "reverb"]:
                            if getattr(mtc, field, None) is not None:
                                mix_changes[field] += 1
                    beat_techniques(beat, techniques)
                    for note in beat.notes:
                        note_techniques(note, techniques)
                        dynamics[DYNAMIC_NAMES.get(note.velocity, f"velocity {note.velocity}")] += 1

    headers = song.measureHeaders
    time_sigs = Counter(f"{h.timeSignature.numerator}/{h.timeSignature.denominator.value}" for h in headers)
    markers = [f"bar {h.number} \"{h.marker.title}\"" for h in headers if h.marker]
    repeats = Counter()
    for h in headers:
        repeats["repeat start"] += h.isRepeatOpen
        repeats["repeat end"] += h.repeatClose > 0
        repeats["alternate ending"] += h.repeatAlternative > 0
        repeats["double bar"] += h.hasDoubleBar
        if h.direction:
            repeats[f"direction {h.direction.name}"] += 1
        if h.fromDirection:
            repeats[f"jump {h.fromDirection.name}"] += 1
    feels = Counter(h.tripletFeel.name for h in headers)
    lyric_lines = [line for line in song.lyrics.lines if line.lyrics.strip()]

    print(f"== {path}")
    print(f"  version        {song.versionTuple} ")
    print(f"  title / artist {song.title!r} / {song.artist!r}")
    print(f"  tempo          {song.tempo} ({song.tempoName!r})")
    print(f"  key            {song.key.name}")
    print(f"  bars           {len(headers)}")
    for track in song.tracks:
        tuning = " ".join(pitch_name(s.value) for s in reversed(track.strings))
        kind = "percussion" if track.isPercussionTrack else f"{len(track.strings)} strings"
        print(f"  track {track.number}        {track.name!r}: {kind}, tuning {tuning}, capo {track.offset}, "
              f"frets {track.fretCount}, RSE {'on' if track.useRSE else 'off'}")
    print(f"  time sigs      {summarize(time_sigs)}")
    print(f"  triplet feel   {summarize(feels)}")
    print(f"  beats          {summarize(beats_per_voice)}")
    print(f"  durations      {summarize(durations)}")
    print(f"  tuplets        {summarize(tuplets)}")
    print(f"  structure      {summarize(repeats)}")
    print(f"  markers        {', '.join(markers) or 'none'}")
    print(f"  lyrics         {len(lyric_lines)} line(s), track {song.lyrics.trackChoice}" +
          "".join(f"\n                 from bar {l.startingMeasure}: {l.lyrics[:60]!r}" for l in lyric_lines))
    print(f"  beat text      {len(beat_texts)}" + (f" e.g. {beat_texts[:5]}" if beat_texts else ""))
    print(f"  chords         {len(chord_names)}" + (f" e.g. {chord_names[:8]}" if chord_names else ""))
    print(f"  mix changes    {summarize(mix_changes)}")
    print(f"  dynamics       {summarize(dynamics)}")
    print(f"  techniques     {summarize(techniques)}")


def roundtrip(source, target):
    Path(target).parent.mkdir(parents=True, exist_ok=True)
    guitarpro.write(guitarpro.parse(source), target)
    print(f"wrote {target}")


def make_lyrics_thump_fixture(folder):
    """Two bars of quarter notes with lyrics, a (T) thump, a chord name and a section marker."""
    song = guitarpro.Song()
    song.title = "Lyrics, thump and chord fixture"
    song.versionTuple = (5, 1, 0)
    track = song.tracks[0]
    track.name = "Guitar"
    header = song.measureHeaders[0]
    header.marker = m.Marker(title="Verse 2", color=m.Color(255, 0, 0))
    song.newMeasure()
    frets = [[0, 2, 3, 5], [3, 2, 0, 0]]
    for measure, bar_frets in zip(track.measures, frets):
        voice = measure.voices[0]
        voice.beats = []
        for fret in bar_frets:
            beat = m.Beat(voice, duration=m.Duration(value=4), status=m.BeatStatus.normal)
            beat.notes.append(m.Note(beat, value=fret, string=2, type=m.NoteType.normal))
            voice.beats.append(beat)
    first_bar = track.measures[0].voices[0].beats
    # Name-only chord (no diagram), built like the chords in the user's real files.
    perfect = m.ChordAlteration.perfect
    first_bar[0].effect.chord = m.Chord(
        length=6, sharp=True, root=m.PitchClass(9), type=m.ChordType.minor,
        extension=m.ChordExtension.none, bass=m.PitchClass(9), tonality=perfect, add=False,
        name="Am", fifth=perfect, ninth=perfect, eleventh=perfect, firstFret=0,
        strings=[-1] * 6, barres=[], omissions=[True] * 7, fingerings=[m.Fingering(-2)] * 7,
        show=False, newFormat=True)
    first_bar[1].text = "(T)"
    song.lyrics = m.Lyrics(trackChoice=1, lines=[m.LyricLine(1, "one two three four five six seven eight")] +
                           [m.LyricLine(1, "") for _ in range(4)])
    target = Path(folder) / "lyrics-thump.gp5"
    target.parent.mkdir(parents=True, exist_ok=True)
    guitarpro.write(song, str(target))
    print(f"wrote {target}")


# Reference JSON
# ==============
# Values are the raw numbers stored in the file. Where PyGuitarPro converts on reading, the
# conversion is undone here. PyGuitarPro's field-by-field reader is used for the header because
# its Song object drops parts of it (the 64 MIDI channels, octave, direction numbers).

def read_header(r):
    version = r.readVersion()
    if version not in GP5_VERSIONS:
        raise SystemExit(f"not a GP5 5.00/5.10 file ({version!r})")
    r.versionTuple = GP5_VERSIONS[version]
    is_510 = r.versionTuple > (5, 0, 0)
    song = m.Song(tracks=[], measureHeaders=[])
    r.readInfo(song)
    lyrics = r.readLyrics()
    master = r.readRSEMasterEffect()
    page = r.readPageSetup()
    tempo_name = r.readIntByteSizeString()
    tempo = r.readI32()
    hide_tempo = r.readBool() if is_510 else False
    key = r.readI8()
    octave = r.readI32()
    channels = r.readMidiChannels()
    signs, from_signs = r.readDirections()
    master_reverb = r.readI32()
    measure_count = r.readI32()
    track_count = r.readI32()

    def raw_channel_byte(value):  # undoes PyGuitarPro's toChannelShort (value * 8)
        return value // 8

    # Built now: reading tracks later changes the shared channel objects.
    header = {
        "version": version,
        "title": song.title, "subtitle": song.subtitle, "artist": song.artist, "album": song.album,
        "words": song.words, "music": song.music, "copyright": song.copyright, "tab": song.tab,
        "instructions": song.instructions, "notice": list(song.notice),
        "lyrics": {
            "trackChoice": lyrics.trackChoice,
            "lines": [{"startingMeasure": l.startingMeasure, "text": l.lyrics} for l in lyrics.lines],
        },
        "rseMaster": {
            "volume": master.volume,
            "equalizer": raw_equalizer(master.equalizer),
        } if is_510 else None,
        "pageSetup": {
            "width": page.pageSize.x, "height": page.pageSize.y,
            "marginLeft": page.pageMargin.left, "marginRight": page.pageMargin.right,
            "marginTop": page.pageMargin.top, "marginBottom": page.pageMargin.bottom,
            "scoreSizeProportion": round(page.scoreSizeProportion * 100),
            "headerAndFooter": page.headerAndFooter,
            "title": page.title, "subtitle": page.subtitle, "artist": page.artist, "album": page.album,
            "words": page.words, "music": page.music, "wordsAndMusic": page.wordsAndMusic,
            "copyright": page.copyright, "pageNumber": page.pageNumber,
        },
        "tempoName": tempo_name, "tempo": tempo, "hideTempo": hide_tempo,
        "key": key, "octave": octave,
        "midiChannels": [{
            "instrument": c.instrument, "volume": raw_channel_byte(c.volume),
            "balance": raw_channel_byte(c.balance), "chorus": raw_channel_byte(c.chorus),
            "reverb": raw_channel_byte(c.reverb), "phaser": raw_channel_byte(c.phaser),
            "tremolo": raw_channel_byte(c.tremolo),
        } for c in channels],
        "directions": list(signs.values()) + list(from_signs.values()),
        "masterReverb": master_reverb,
        "measureCount": measure_count, "trackCount": track_count,
    }
    return header, song, channels, measure_count, track_count


def raw_equalizer(equalizer):  # undoes PyGuitarPro's unpackVolumeValue (-value / 10)
    return [round(-k * 10) for k in equalizer.knobs + [equalizer.gain]]


def color(c):
    return [c.r, c.g, c.b]


def read_measure_headers(r, song, count):
    """Each bar header as stored: fields absent from the file (flag bit clear) are None."""
    result, previous = [], None
    for number in range(1, count + 1):
        header, flags = r.readMeasureHeader(number, song, previous)
        song.addMeasureHeader(header)
        previous = header
        ts = header.timeSignature
        result.append({
            "numerator": ts.numerator if flags & 0x01 else None,
            "denominator": ts.denominator.value if flags & 0x02 else None,
            "isRepeatOpen": header.isRepeatOpen,
            # PyGuitarPro subtracts 1 from the stored repeat count.
            "repeatClose": header.repeatClose + 1 if flags & 0x08 else None,
            "marker": {"title": header.marker.title, "color": color(header.marker.color)}
            if flags & 0x20 else None,
            "keyChange": list(header.keySignature.value) if flags & 0x40 else None,
            "repeatAlternative": header.repeatAlternative if flags & 0x10 else None,
            "hasDoubleBar": header.hasDoubleBar,
            "beams": list(ts.beams) if flags & 0x03 else None,
            "tripletFeel": header.tripletFeel.value,
            "timeSignature": [ts.numerator, ts.denominator.value],  # in effect, inherited if absent
        })
    return result


def read_tracks(r, song, count, channels):
    r.readTracks(song, count, channels)  # also reads the blank bytes after the last track
    is_510 = r.versionTuple > (5, 0, 0)
    result = []
    for t in song.tracks:
        s, rse = t.settings, t.rse
        result.append({
            "isPercussionTrack": t.isPercussionTrack, "is12StringedGuitarTrack": t.is12StringedGuitarTrack,
            "isBanjoTrack": t.isBanjoTrack, "isVisible": t.isVisible, "isSolo": t.isSolo,
            "isMute": t.isMute, "useRSE": t.useRSE, "indicateTuning": t.indicateTuning,
            "name": t.name, "tuning": [string.value for string in t.strings],
            "port": t.port, "channel": t.channel.channel + 1,
            # PyGuitarPro only records the effect channel for non-percussion channels.
            "effectChannel": None if t.channel.isPercussionChannel else t.channel.effectChannel + 1,
            "fretCount": t.fretCount, "capo": t.offset, "color": color(t.color),
            "settings": {
                "tablature": s.tablature, "notation": s.notation, "diagramsAreBelow": s.diagramsAreBelow,
                "showRhythm": s.showRhythm, "forceHorizontal": s.forceHorizontal,
                "forceChannels": s.forceChannels, "diagramList": s.diagramList,
                "diagramsInScore": s.diagramsInScore, "autoLetRing": s.autoLetRing,
                "autoBrush": s.autoBrush, "extendRhythmic": s.extendRhythmic,
            },
            "autoAccentuation": rse.autoAccentuation.value, "bank": t.channel.bank,
            "humanize": rse.humanize, "clefTranspose": t.clefTranspose,
            "clefTransposeSecondary": t.clefTransposeSecondary,
            "rseInstrument": {
                "instrument": rse.instrument.instrument, "unknown": rse.instrument.unknown,
                "soundBank": rse.instrument.soundBank, "effectNumber": rse.instrument.effectNumber,
            },
            "rseEqualizer": raw_equalizer(rse.equalizer) if is_510 else None,
            "rseEffect": rse.instrument.effect if is_510 else None,
            "rseEffectCategory": rse.instrument.effectCategory if is_510 else None,
        })
    return result


def read_measures(r, song):
    """Bars per track: voices, beats and notes (basic fields; techniques come in S1.5)."""
    r.readMeasures(song)

    def note_json(note):
        # value: PyGuitarPro replaces a tied note's stored fret with the fret it continues.
        # velocity: 95 (forte) when the note stores no dynamic.
        return {"string": note.string, "value": note.value, "type": note.type.value,
                "velocity": note.velocity}

    def beat_json(beat):
        d = beat.duration
        return {"status": beat.status.value, "duration": d.value, "dotted": d.isDotted,
                "tuplet": [d.tuplet.enters, d.tuplet.times],
                "notes": [note_json(n) for n in beat.notes]}

    return [[{"voices": [{"beats": [beat_json(b) for b in voice.beats]} for voice in measure.voices],
              "lineBreak": measure.lineBreak.value}
             for measure in track.measures] for track in song.tracks]


def reference(path):
    with open(path, "rb") as stream:
        r = GP5File(stream, "cp1252")
        header, song, channels, measure_count, track_count = read_header(r)
        measure_headers = read_measure_headers(r, song, measure_count)
        tracks = read_tracks(r, song, track_count, channels)
        measures = read_measures(r, song)
    return {"header": header, "measureHeaders": measure_headers, "tracks": tracks, "measures": measures}


def to_json(value):
    return json.dumps(value, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def reference_path(source):
    relative = Path(source).resolve().relative_to(ROOT)
    return ROOT / "Fixtures/reference" / relative.parent.name / (relative.stem + ".json")


def write_references(check):
    stale = []
    for folder in REFERENCE_SOURCES:
        for source in sorted((ROOT / folder).glob("*.gp5")):
            target = reference_path(source)
            text = to_json(reference(source))
            if check:
                if not target.exists() or target.read_text(encoding="utf-8") != text:
                    stale.append(str(target.relative_to(ROOT)))
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(text, encoding="utf-8")
                print(f"wrote {target.relative_to(ROOT)}")
    if stale:
        print("out of date (run scripts/pygp references): " + ", ".join(stale), file=sys.stderr)
        return 1
    if check:
        print("reference files up to date")
    return 0


def differences(ours, ref, path=""):
    if isinstance(ours, dict) and isinstance(ref, dict):
        found = []
        for key in sorted(set(ours) | set(ref)):
            where = f"{path}.{key}" if path else key
            if key not in ours or key not in ref:
                found.append(f"{where}: only in {'ours' if key in ours else 'reference'}")
            else:
                found += differences(ours[key], ref[key], where)
        return found
    if isinstance(ours, list) and isinstance(ref, list):
        found = [f"{path}: {len(ours)} items in ours, {len(ref)} in reference"] if len(ours) != len(ref) else []
        for i, (a, b) in enumerate(zip(ours, ref)):
            found += differences(a, b, f"{path}[{i}]")
        return found
    return [] if ours == ref and type(ours) is type(ref) else [f"{path}: ours {ours!r}, reference {ref!r}"]


def compare(ours_path, ref_path):
    ours = json.loads(Path(ours_path).read_text(encoding="utf-8"))
    ref = json.loads(Path(ref_path).read_text(encoding="utf-8"))
    sections = sorted(ours)
    found = differences(ours, {key: ref.get(key) for key in sections})
    if found:
        print(f"DIFFERENT ({len(found)} differences in {', '.join(sections)}):")
        for line in found[:50]:
            print("  " + line)
        return 1
    print(f"MATCH ({', '.join(sections)})")
    return 0


def make_structure_fixture(folder):
    """Six bars, two tracks: repeats, 1st/2nd endings, key and time changes, directions, markers."""
    song = guitarpro.Song()
    song.title = "Structure fixture"
    song.versionTuple = (5, 1, 0)
    for _ in range(5):
        song.newMeasure()
    h = song.measureHeaders
    h[0].marker = m.Marker(title="Intro", color=m.Color(0, 128, 255))
    h[1].isRepeatOpen = True
    h[1].direction = m.DirectionSign("Segno")
    h[2].repeatClose = 2
    h[2].repeatAlternative = 1
    h[3].repeatAlternative = 2
    h[3].direction = m.DirectionSign("Fine")
    h[4].timeSignature = m.TimeSignature(numerator=3, denominator=m.Duration(value=4))
    h[4].keySignature = m.KeySignature.DMajor
    h[4].tripletFeel = m.TripletFeel.eighth
    h[5].hasDoubleBar = True
    h[5].fromDirection = m.DirectionSign("Da Segno al Fine")

    guitar = song.tracks[0]
    guitar.name = "Guitar (drop D, capo 2)"
    guitar.strings[5].value = 38  # low E -> D
    guitar.offset = 2
    bass = m.Track(song, number=2, name="Bass", fretCount=20,
                   strings=[m.GuitarString(n, v) for n, v in enumerate([43, 38, 33, 28], start=1)],
                   channel=m.MidiChannel(channel=2, effectChannel=3, instrument=33))
    bass.measures = [m.Measure(bass, header) for header in h]
    song.tracks.append(bass)
    target = Path(folder) / "structure.gp5"
    guitarpro.write(song, str(target))
    print(f"wrote {target}")


def main(argv):
    commands = {"inventory", "roundtrip", "make-fixtures", "json", "references", "compare"}
    if len(argv) < 2 or argv[1] not in commands:
        print(__doc__, file=sys.stderr)
        return 2
    command, args = argv[1], argv[2:]
    if command == "inventory":
        for path in gp5_files(args):
            inventory(path)
    elif command == "roundtrip" and len(args) == 2:
        roundtrip(*args)
    elif command == "make-fixtures" and len(args) == 1:
        make_lyrics_thump_fixture(args[0])
        make_structure_fixture(args[0])
    elif command == "json" and len(args) == 1:
        sys.stdout.write(to_json(reference(args[0])))
    elif command == "references" and args in ([], ["--check"]):
        return write_references(check=bool(args))
    elif command == "compare" and len(args) == 2:
        return compare(*args)
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
