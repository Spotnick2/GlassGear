"""Generate Data/ItemEffects.lua from WoWSims Forever's item database (#99).

Source: https://github.com/wowsims/forever (MIT, Copyright (c) 2022 wowsims
team), `assets/database/db.json` at a pinned commit. Each item's
`itemEffects` entry there holds the buff, its duration (`effectDurationMs`),
the stats it grants (`scalingOptions["0"].stats`, keyed by the `Stat` enum of
`proto/common.proto`) and `onUse` (`cooldownMs`) or `proc`.

Written: the on-use effects that grant stats Glass Gear scores, as

    [itemID] = { dur = <s>, cd = <s>, stats = { Token = amount, ... } },

Glass Gear counts them as their average over the cooldown (Data/Stats.lua,
Stats.Effect). Ratings stay rating points here; Stats.Effect converts them.
`partial = true` marks an item with another effect this file doesn't model
(a proc, a stacking buff): that one stays "not scored".

Left out, so they stay "effect not scored":
- procs, and stacking or per-cast effects (`stackingAura`, `stackProc`),
  except the hand-written entries in MANUAL;
- spell penetration (its value stops at the target's resistance, so a linear
  weight overrates it), health, mana and armor penetration.

Usage:
    python -I Tools/gen_item_effects.py [--commit <sha>] [--json <db.json>] [--out Data/ItemEffects.lua]

Without --json it downloads db.json at the commit into .cache/ (gitignored).
"""

import argparse
import json
import os
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
COMMIT = "be486d972b89913fa818348812804924f194db38"   # wowsims/forever master, 2026-12-15
URL = "https://raw.githubusercontent.com/wowsims/forever/{}/assets/database/db.json"

# WoWSims' Stat enum (proto/common.proto) -> Glass Gear token. None: not modelled.
STAT_TOKEN = {
    0: "Strength", 1: "Agility", 2: "Stamina", 3: "Intellect",
    4: "Healing", 5: "SpellDamage", 6: "ArcaneSpellDamage", 7: "FireSpellDamage",
    8: "FrostSpellDamage", 9: "HolySpellDamage", 10: "NatureSpellDamage", 11: "ShadowSpellDamage",
    12: None,            # spell penetration: not linear (see above)
    13: "Spirit", 14: "Ap", 15: "Rap", 16: "FeralAp",
    17: "HitRating", 18: "CritRating", 19: "HasteRating",
    20: None,            # armor penetration: no Forever token
    21: "ExpertiseRating", 22: "DefenseRating", 23: "BlockRating", 24: "BlockValue",
    25: "DodgeRating", 26: "ParryRating", 27: "Armor", 28: "Armor",
    29: None, 30: None,  # health, mana
    31: "Mp5",
    32: "ArcaneResist", 33: "FireResist", 34: "FrostResist", 35: "NatureResist", 36: "ShadowResist",
}

# Effects db.json leaves to the sim's code, written by hand with their assumption.
MANUAL = {
    # Zandalarian Hero Charm: "Increases your spell damage by up to 204 and your
    # healing by up to 408 for 20 sec. Every time you cast a spell, the bonus is
    # reduced by 17 spell damage and 34 healing. (2 Min Cooldown)". Assumes 7
    # casts in 20 s (Mind Flay's 3 s channel): 204, 187, ... 102, mean 153;
    # healing likewise 306.
    19950: {"name": "Zandalarian Hero Charm", "dur": 20, "cd": 120,
            "stats": {"SpellDamage": 153, "Healing": 306},
            "note": "per-cast decay, 7 casts assumed"},
}


def fetch(commit):
    cache = os.path.join(REPO, ".cache")
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, f"wowsims-forever-db-{commit[:12]}.json")
    if not os.path.exists(path):
        with urllib.request.urlopen(URL.format(commit), timeout=60) as r:
            data = r.read()
        with open(path, "wb") as f:
            f.write(data)
    return path


def effect_stats(effect):
    opts = effect.get("scalingOptions") or {}
    first = opts.get("0") or {}
    return {int(k): v for k, v in (first.get("stats") or {}).items()}


def modelled(effect):
    """(stats dict, dur s, cd s) for an on-use stat effect we score, else None."""
    use = effect.get("onUse")
    if not use or effect.get("stackingAura") or effect.get("stackProc"):
        return None
    cd = (use.get("cooldownMs") or 0) / 1000
    dur = (effect.get("effectDurationMs") or 0) / 1000
    if cd <= 0 or dur <= 0:
        return None
    stats = {}
    for stat, amount in effect_stats(effect).items():
        token = STAT_TOKEN.get(stat)
        if token and amount:
            stats[token] = stats.get(token, 0) + amount
    return (stats, dur, cd) if stats else None


def counts(effect):
    """Whether an effect does something on top of the item's own stats."""
    return bool(effect.get("onUse") or effect.get("proc") or effect_stats(effect))


def num(v):
    return str(int(v)) if float(v).is_integer() else repr(round(v, 3))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--commit", default=COMMIT)
    ap.add_argument("--json")
    ap.add_argument("--out", default=os.path.join(REPO, "Data", "ItemEffects.lua"))
    a = ap.parse_args()
    path = a.json or fetch(a.commit)
    with open(path, encoding="utf-8") as f:
        db = json.load(f)

    rows = {}
    for item in db["items"]:
        effects = item.get("itemEffects") or []
        found, other = None, False
        for e in effects:
            m = modelled(e)
            if m and not found:
                found = m
            elif counts(e):
                other = True
        if found:
            stats, dur, cd = found
            rows[item["id"]] = {"name": item.get("name", "?"), "dur": dur, "cd": cd, "stats": stats,
                                "partial": other, "phase": item.get("phase")}
    phases = {item["id"]: item.get("phase") for item in db["items"]}
    for iid, row in MANUAL.items():
        rows[iid] = dict(row, partial=False, phase=phases.get(iid))

    lines = [
        "------------------------------------------------------------",
        "-- Data/ItemEffects.lua - on-use stat effects, counted as their average",
        "-- over the cooldown (#99; Data/Stats.lua Stats.Effect).",
        "--",
        "-- GENERATED by Tools/gen_item_effects.py from WoWSims Forever's",
        f"-- assets/database/db.json at commit {a.commit[:12]}",
        "-- (https://github.com/wowsims/forever, MIT License, Copyright (c) 2022",
        "-- wowsims team). Do not edit by hand: change the generator and re-run it.",
        "-- dur and cd in seconds; ratings in rating points. partial: the item has",
        "-- another effect that isn't scored. An item missing here keeps",
        "-- EFFECT_NOT_SCORED, never a silent zero.",
        "------------------------------------------------------------",
        "",
        "local GG = GlassGear",
        f'GG.Data.ItemEffectsSource = "wowsims/forever {a.commit[:12]}"',
        "GG.Data.ItemEffects = {",
    ]
    for iid in sorted(rows):
        r = rows[iid]
        stats = ", ".join(f"{t} = {num(v)}" for t, v in sorted(r["stats"].items()))
        partial = ", partial = true" if r["partial"] else ""
        note = f", phase {r['phase']}" if r.get("phase") else ""
        note = f"{note}; {r['note']}" if r.get("note") else note
        note = f" ({note.lstrip(', ')})" if note else ""
        lines.append(f"    [{iid}] = {{ dur = {num(r['dur'])}, cd = {num(r['cd'])}, stats = {{ {stats} }}{partial} }},"
                     f" -- {r['name']}{note}")
    lines += ["}", ""]
    with open(a.out, "w", encoding="utf-8", newline="\r\n") as f:
        f.write("\n".join(lines))
    print(f"wrote {a.out}: {len(rows)} items ({sum(1 for r in rows.values() if r['partial'])} partial)")


if __name__ == "__main__":
    sys.exit(main())
