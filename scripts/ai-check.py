#!/usr/bin/env python3
"""Does the assistant still edit well? Asks a real model for the edits of the experiments
(plans/ai-assistant/plan.md, §4), checks every result itself, and prints a table.

    OPENAI_API_KEY=… scripts/ai-check.py --limit 1.00
    scripts/ai-check.py --local --tries 3
    scripts/ai-check.py --again out/ai-check/<folder>     judges saved results anew; asks nothing

GOES ONLINE and costs money, unless --local: it sends the two songs in gp5-examples to OpenAI.
Never part of scripts/check.sh. It stops before the spending limit: a new question is only asked
when there is room for a dear one. Results go to out/ai-check/. Standard library only."""

import argparse
import concurrent.futures
import json
import os
import re
import subprocess
import sys
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = f"{ROOT}/Packages/TabKit/.build/debug/tabtool"
SONGS = {"soft-spot": "gp5-examples/soft-spot.gp5", "no-punctuation": "gp5-examples/no-punctuation.gp5"}

# Dollars for a million tokens: sent, sent from the cache, answered. Putting them in the cache
# costs a quarter more than sending them. As read on 2026-12-24.
PRICES = {"gpt-6.2-sol": (2, 0.1, 10), "gpt-6.3-astra": (8, 0.4, 40)}
# What one question may cost at worst, as far as seen (the dearest was $0.064), with room to spare.
RESERVE = 0.15

RING = "For bars 2-6, make the bass note ring on for as long as possible"
THUMPS = "Add wrist thumps on every other beat"
# What the player types, where they are, and the bars that may change.
EDITS = {
    ("thumps", "soft-spot"): (THUMPS, ["--bars", "1-8"], (1, 8)),
    ("thumps", "no-punctuation"): (THUMPS, [], (1, 83)),
    ("simplify", "soft-spot"): ("Simplify this bar", ["--bar", "17"], (17, 17)),
    ("simplify", "no-punctuation"): ("Simplify this bar", ["--bar", "4"], (4, 4)),
    ("ring", "soft-spot"): (RING, ["--bar", "2"], (2, 6)),
    ("ring", "no-punctuation"): (RING, ["--bar", "2"], (2, 6)),
}
# No Punctuation's bars in 2/4 have no beat 4.
SHORT = {"soft-spot": set(), "no-punctuation": {7, 20, 33, 42, 55}}


# ---- Money

class Purse:
    """What is spent, and what the questions being asked may still cost."""

    def __init__(self, limit, prices):
        self.limit, self.prices = limit, prices
        self.spent = self.held = 0.0
        self.lock = threading.Lock()

    def take(self):
        with self.lock:
            if self.prices and self.spent + self.held + RESERVE > self.limit:
                return False
            self.held += RESERVE
            return True

    def pay(self, usage):
        """Without a usage nobody knows what it cost, so it counts as a dear one."""
        cost = 0.0
        if self.prices:
            cost = RESERVE
            if usage:
                sent, cached, answered = self.prices
                fresh = usage["input"] - usage["cached"] - usage["written"]
                cost = (fresh * sent + usage["written"] * sent * 1.25
                        + usage["cached"] * cached + usage["output"] * answered) / 1e6
        with self.lock:
            self.held -= RESERVE
            self.spent += cost
        return cost


# ---- Reading a song's text

def tool(*arguments):
    done = subprocess.run([TOOL, *arguments], capture_output=True, text=True, cwd=ROOT)
    if done.returncode:
        raise RuntimeError(done.stderr.strip())
    return done.stdout


NOTE = re.compile(r"([eBGDAE])(\d+|x)((?:\[[^\]]*\])?)(?:=([A-G][#b]*-?\d+))?(?= |$)")


def read_song(path):
    """bar -> voice -> beats: (place, what is struck or held, the beat's marks)."""
    bars, bar = {}, None
    for line in tool("ai-text", path).splitlines():
        if match := re.match(r"bar (\d+) ", line):
            bar = bars.setdefault(int(match[1]), {"melody": [], "thumb": []})
        elif bar is not None and (match := re.match(r"  (melody|thumb): (.*)", line)):
            for beat in re.split(r"; (?=@)", match[2]):
                place, _, rest = beat[1:].split(" ", 2)
                played, _, marks = rest.partition("{")
                notes = [{"string": n[0], "fret": n[1], "held": "tie" in n[2], "pitch": n[3]}
                         for n in NOTE.findall(played)]
                bar[match[1]].append((float(place), notes, marks))
    return bars


def struck(bar):
    return sum(not note["held"] for voice in bar.values() for _, notes, _ in voice for note in notes)


def stretch(bar):
    """The most frets the hand spans at one moment, held notes included."""
    most = 0
    for moment in {place for voice in bar.values() for place, _, _ in voice}:
        frets = []
        for voice in bar.values():
            sounding = [notes for place, notes, _ in voice if place <= moment]
            if sounding:
                frets += [int(n["fret"]) for n in sounding[-1] if n["fret"] not in ("x", "0")]
        if frets:
            most = max(most, max(frets) - min(frets))
    return most


def thumps(bar):
    return sorted({place for voice in bar.values() for place, _, marks in voice
                   if re.search(r"\bthump\b", re.sub(r'"[^"]*"', "", marks))})


def midi(pitch):
    match = re.match(r"([A-G])([#b]*)(-?\d+)", pitch)
    return (12 * int(match[3]) + {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}[match[1]]
            + match[2].count("#") - match[2].count("b"))


def kept(before, after):
    """After simplifying: does each beat still have a tune note, and each half bar its bass note?"""
    def tune(bar):
        found = {}
        for place, notes, _ in bar["melody"]:
            found.setdefault(int(place), set()).update(midi(n["pitch"]) for n in notes if n["pitch"])
        return {beat: pitches for beat, pitches in found.items() if pitches}

    def bass(bar):
        found = {}
        for place, notes, _ in bar["thumb"]:
            for note in notes:
                if note["pitch"] and not note["held"]:
                    half = int((place - 1) // 2)
                    found[half] = min(found.get(half, 999), midi(note["pitch"]))
        return found

    old, new = tune(before), tune(after)
    tunes = sum(bool(old[beat] & new.get(beat, set())) for beat in old), len(old)
    old, new = bass(before), bass(after)
    # The same note, in either octave.
    basses = sum(half in new and new[half] % 12 == old[half] % 12 for half in old), len(old)
    return tunes, basses


# ---- Judging an edit

def judge(request, song, answer, before, after):
    """What is wrong with it; nothing when it passes."""
    first, last = EDITS[request, song][2]
    changes = answer["changes"]
    if not changes:
        return ["changed nothing"]
    wrong = []
    if changes["settings"]:
        wrong.append("changed settings: " + "; ".join(changes["settings"][:2]))
    outside = [new for old, new in changes["bars"] if old is None or new is None or not first <= new <= last]
    if outside:
        wrong.append(f"changed other bars {outside[:6]}")
    notes, beats = changes["notes"], changes["beats"]
    if request in ("thumps", "ring"):
        others = [n["text"] for n in notes if set(n["kinds"]) != {"longer"}]
        if others:
            wrong.append("played notes changed: " + "; ".join(others[:2]))
        if gone := [b for b in beats if not b.endswith("added")]:
            wrong.append("lost: " + "; ".join(gone[:2]))
    if request == "thumps":
        short = SHORT[song] if last > 8 else set()
        fits = any(all(thumps(after[b]) == [p for p in places if b not in short or p <= 2]
                       for b in range(first, last + 1)) for places in ([2, 4], [1, 3]))
        if not fits:
            odd = [b for b in range(first, last + 1)
                   if thumps(after[b]) != [p for p in [2, 4] if b not in short or p <= 2]]
            wrong.append(f"thumps wrong in {len(odd)} bars, such as {odd[:3]}")
    if request == "ring":
        longer = sum(n["after"]["length"] - n["before"]["length"] for n in notes
                     if n["before"] and n["after"] and n["after"]["string"] >= 5)
        if longer < 1:
            wrong.append(f"the bass is hardly longer (by {longer:g} crotchets)")
    if request == "simplify":
        old, new = before[first], after[first]
        if struck(new) >= struck(old):
            wrong.append("not fewer notes")
        if struck(new) < 0.35 * struck(old):
            wrong.append("too little left")
        if stretch(new) > stretch(old):
            wrong.append("a bigger stretch")
        # It may drop playing marks and the words about them, but not these.
        gone = [b for b in beats if "chord name" in b and not b.endswith("added")]
        # A note in another place is a new one, as loud as its neighbours.
        gone += [n["text"] for n in notes
                 if {"loudness", "fingering"} & set(n["kinds"]) and "moved" not in n["kinds"]]
        if gone:
            wrong.append("lost: " + "; ".join(gone[:2]))
    if not answer["said"].strip():
        wrong.append("no explanation")
    return wrong


# ---- Asking

def ask(options, purse, song, question, where, name):
    """The answer (None when there is none), what went wrong, what it cost and how long it took."""
    if not purse.take():
        return None, "not asked: no room left under the spending limit", 0.0, 0
    out = f"{options.folder}/{name}.gp5"
    command = [TOOL, "ask", SONGS[song], question, *where, "--json", "--out", out, "--model", options.model]
    if options.local:
        command += ["--local", options.local]
    began, answer, problem = time.time(), None, ""
    try:
        done = subprocess.run(command, capture_output=True, text=True, cwd=ROOT, timeout=1800)
        if done.returncode:
            problem = done.stderr.strip()
        else:
            answer = json.loads(done.stdout)
    except (subprocess.TimeoutExpired, json.JSONDecodeError) as error:
        problem = type(error).__name__
    cost = purse.pay(answer and answer["usage"])
    seconds = time.time() - began
    with open(f"{options.folder}/{name}.json", "w") as file:
        json.dump({"question": question, "where": where, "answer": answer, "problem": problem,
                   "cost": cost, "seconds": seconds}, file, indent=1, ensure_ascii=False)
    return answer, problem, cost, seconds


def edit(options, purse, request, song, number, originals):
    question, where, bars = EDITS[request, song]
    name = f"{request}-{song}-{number}"
    if options.again:
        try:
            with open(f"{options.folder}/{name}.json") as file:
                saved = json.load(file)
        except FileNotFoundError:
            return None
        answer, problem, cost, seconds = (saved[key] for key in ("answer", "problem", "cost", "seconds"))
    else:
        answer, problem, cost, seconds = ask(options, purse, song, question, where, name)
    result = {"request": request, "song": song, "cost": cost, "seconds": seconds, "kept": None,
              "asked": not problem.startswith("not asked")}
    if answer:
        after = read_song(f"{options.folder}/{name}.gp5") if answer["changes"] else originals[song]
        wrong = judge(request, song, answer, originals[song], after)
        if request == "simplify" and answer["changes"]:
            result["kept"] = kept(originals[song][bars[0]], after[bars[0]])
    else:
        wrong = [problem]
    result["wrong"] = wrong
    more = ""
    if result["kept"]:
        (tune, tunes), (bass, basses) = result["kept"]
        more = f"  tune kept {tune}/{tunes}, bass {bass}/{basses}"
    print(f"{'FAIL' if wrong else 'pass'}  {name:27} {seconds:4.0f} s  ${cost:.3f}{more}"
          + ("  " + " | ".join(wrong) if wrong else ""), flush=True)
    return result


def cache(options, purse):
    """Two questions about one song: how much of the first message comes from the cache?"""
    questions = ["Which key is this song in? One sentence.", "How many sections has it? One sentence."]
    usages = []
    for number, question in enumerate(questions, 1):
        answer, problem, _, _ = ask(options, purse, "soft-spot", question, [], f"cache-{number}")
        if not answer:
            print(f"FAIL  cache: {problem}")
            return False
        usages.append(answer["usage"])
    whole = usages[0]["cached"] + usages[0]["written"]
    share = usages[1]["cached"] / whole if whole else 0
    print(f"{'pass' if share >= 0.9 else 'FAIL'}  cache: {share:.0%} of the first message "
          f"({usages[1]['cached']} of {whole} tokens) came from the cache in the second question")
    return share >= 0.9


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--limit", type=float, help="the most dollars to spend; needed unless --local")
    parser.add_argument("--local", nargs="?", const="http://localhost:1234", metavar="ADDRESS",
                        help="a model server on this Mac instead of OpenAI")
    parser.add_argument("--model")
    parser.add_argument("--only", default="thumps,simplify,ring,cache")
    parser.add_argument("--tries", type=int, default=3)
    parser.add_argument("--again", metavar="FOLDER", help="judge the results saved there")
    parser.add_argument("--workers", type=int, help="how many questions at once (OpenAI 4, local 1)")
    options = parser.parse_args()
    options.model = options.model or ("qwen/qwen4-35b-a3b" if options.local else "gpt-6.2-sol")

    prices = None
    if not options.local and not options.again:
        if not options.limit or options.limit <= 0:
            sys.exit("Say how much may be spent, in dollars: --limit 1.00")
        prices = PRICES.get(options.model)
        if not prices:
            sys.exit(f"No price known for {options.model}: add it to PRICES first.")
        if not os.environ.get("OPENAI_API_KEY"):
            sys.exit("Put the OpenAI key in the environment as OPENAI_API_KEY first.")
    wanted = options.only.split(",")
    if unknown := set(wanted) - {"thumps", "simplify", "ring", "cache"}:
        sys.exit(f"No such check: {', '.join(sorted(unknown))}")

    # Builds it; after that the tool itself is run, so that questions can be asked side by side.
    subprocess.run([f"{ROOT}/scripts/tabtool", "ai-text", SONGS["soft-spot"]], check=True,
                   stdout=subprocess.DEVNULL, cwd=ROOT)
    options.folder = os.path.abspath(
        options.again or f"{ROOT}/out/ai-check/{time.strftime('%Y-%m-%d-%H%M%S')}")
    os.makedirs(options.folder, exist_ok=bool(options.again))
    purse = Purse(options.limit or 0, prices)
    originals = {song: read_song(path) for song, path in SONGS.items()}
    how = "on this Mac" if options.local else f"at most ${options.limit or 0:.2f}"
    print("judged again" if options.again else f"{options.model}, {how}",
          f"results in {os.path.relpath(options.folder, ROOT)}", sep="; ", flush=True)

    good = True
    if "cache" in wanted and prices:
        good = cache(options, purse)
    jobs = [(request, song, number) for number in range(1, options.tries + 1)
            for request, song in EDITS if request in wanted]
    with concurrent.futures.ThreadPoolExecutor(options.workers or (1 if options.local else 4)) as pool:
        results = list(pool.map(lambda job: edit(options, purse, *job, originals), jobs))
    results = [result for result in results if result]

    print(f"\n{'':10}{'passed':>8}{'seconds':>9}{'dollars':>9}")
    for request in dict.fromkeys(r["request"] for r in results):
        mine = [r for r in results if r["request"] == request]
        print(f"{request:10}{sum(not r['wrong'] for r in mine):>5}/{len(mine)}"
              f"{sum(r['seconds'] for r in mine) / len(mine):>9.0f}{sum(r['cost'] for r in mine):>9.3f}")
    passed = sum(not r["wrong"] for r in results)
    print(f"{'all':10}{passed:>5}/{len(results)}")
    if judged := [r["kept"] for r in results if r["kept"]]:
        whole = sum(tune[0] == tune[1] and bass[0] == bass[1] for tune, bass in judged)
        print(f"simplify kept the whole tune and bass in {whole}/{len(judged)}")
    if missed := sum(not r["asked"] for r in results):
        print(f"{missed} not asked: the spending limit was reached")
    if prices:
        print(f"spent ${purse.spent:.2f} of at most ${options.limit:.2f}")
    sys.exit(0 if good and passed == len(results) else 1)


if __name__ == "__main__":
    main()
