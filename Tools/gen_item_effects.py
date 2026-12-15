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
`partial = true` marks an item that does something more than this file says: a
second effect (a proc, a stacking buff), or a part of the same buff that isn't
a scored stat (Eye of Moam's spell penetration, Blazing Emblem's absorb). It
keeps "not scored" beside the average.

`classes = { PALADIN = true }` is the item's class restriction, when it has one.

Spell-only hit and crit, in percent, for caster weights only:

    spellUse = { HitRating = 7 }      an on-use buff, averaged like `stats`
    spellEquip = { CritRating = 1 }   always on while worn

GetItemStats doesn't return the equip one (Eye of the Beast scored 0 in game,
2026-12-15). It's db.json's `pseudoStats`. A use buff db.json gives no stats
for is read from `sim/core/spelldata/spells_auto_gen.go`, same commit.

Left out, so they stay "effect not scored":
- procs, and stacking or per-cast effects (`stackingAura`, `stackProc`),
  except the hand-written entries in MANUAL;
- a buff that casts use up (`ProcCharges`: Weakness Analyzer's crit, gone at the
  first direct crit; Eye of the Dead's five heals) or that an action ends
  (`AuraInterrupt`: the drinks, Lapidis Tankard and Skum's Bucket, only while
  seated): it doesn't last its duration, so the average would overrate it;
- spell penetration (its value stops at the target's resistance, so a linear
  weight overrates it), health, mana and armor penetration.

Usage:
    python -I Tools/gen_item_effects.py [--commit <sha>] [--out Data/ItemEffects.lua]

It downloads both files at the commit into .cache/ (gitignored), once.
"""

import argparse
import json
import os
import re
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
COMMIT = "be486d972b89913fa818348812804924f194db38"   # wowsims/forever master, 2026-12-15
URL = "https://raw.githubusercontent.com/wowsims/forever/{}/{}"
DB = "assets/database/db.json"
SPELLS = "sim/core/spelldata/spells_auto_gen.go"

# Spell-only percent stats: WoWSims' PseudoStat enum (proto/common.proto) for
# what an item gives while worn, and the aura of a use buff -> token.
SPELL_PSEUDO = {13: "HitRating", 15: "CritRating"}
MELEE_PSEUDO = {13: 12, 15: 14}     # the same stat for melee: both set = not spell-only
SPELL_AURA = {"A_MOD_SPELL_HIT_CHANCE": "HitRating", "A_MOD_SPELL_CRIT_CHANCE": "CritRating"}

# The auras db.json's stats stand for. A spell with any other part is partial.
STAT_AURAS = {
    "A_MOD_STAT", "A_MOD_ATTACK_POWER", "A_MOD_RANGED_ATTACK_POWER", "A_MOD_DAMAGE_DONE",
    "A_MOD_HEALING_DONE", "A_MOD_RESISTANCE", "A_MOD_BLOCK_VALUE_FLAT", "A_MOD_POWER_REGEN",
}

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

# WoWSims' Class enum (proto/common.proto) -> class token.
CLASS_TOKEN = {1: "WARRIOR", 2: "PALADIN", 3: "HUNTER", 4: "ROGUE", 5: "PRIEST", 7: "SHAMAN",
               8: "MAGE", 9: "WARLOCK", 11: "DRUID"}

# Amounts a buff gives only under a condition. db.json adds them to the rest:
# they're taken off, and the item is partial. A spell that states the same stat
# twice and isn't here stops the run: read its tooltip.
CONDITIONAL = {
    # Flamebreak Talisman: "Increase your agility by 33 for 30 sec. If there is
    # an elemental nearby, gain an additional 33."
    1315878: {"Agility": 33},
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


def fetch(commit, source):
    cache = os.path.join(REPO, ".cache")
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, f"wowsims-forever-{commit[:12]}-{os.path.basename(source)}")
    if not os.path.exists(path):
        with urllib.request.urlopen(URL.format(commit, source), timeout=60) as r:
            data = r.read()
        with open(path, "wb") as f:
            f.write(data)
    return path


def read_spells(path):
    """{spellID: {"ends_early": bool, "parts": [(aura or effect type, points, misc)]}} from the Go table."""
    spells, cur = {}, None
    with open(path, encoding="utf-8") as f:
        for line in f:
            head = re.match(r"\t\{ID: (\d+), Name: ", line)
            if head:
                cur = {"ends_early": "ProcCharges: " in line or "AuraInterrupt: " in line, "parts": []}
                spells[int(head.group(1))] = cur
            elif cur is not None and line.startswith("\t\t\t{ID: "):
                part = (re.search(r"Aura: dbcenums\.(\w+)", line) or re.search(r"Type: dbcenums\.(\w+)", line))
                points = re.search(r"BasePoints: (-?[\d.]+)", line)
                misc = re.search(r"Misc: (-?\d+)", line)
                cur["parts"].append((part.group(1) if part else "?", float(points.group(1)) if points else 0,
                                     misc.group(1) if misc else "0"))
    if not spells:
        sys.exit(f"no spells read from {path}: its format changed")
    return spells


def spell_equip(item):
    """{token: percent} an item gives to spells only, while worn."""
    pseudo = item.get("pseudoStats") or []

    def at(i):
        return pseudo[i] if i < len(pseudo) else 0
    return {token: at(i) for i, token in SPELL_PSEUDO.items() if at(i) and not at(MELEE_PSEUDO[i])}


def effect_stats(effect):
    opts = effect.get("scalingOptions") or {}
    first = opts.get("0") or {}
    return {int(k): v for k, v in (first.get("stats") or {}).items()}


def check_stated_once(effect, spell):
    """Stop on a scored spell that states one stat twice, unless CONDITIONAL says which part is."""
    stated = [(part, misc) for part, _, misc in spell["parts"] if part in STAT_AURAS or part in SPELL_AURA]
    if len(set(stated)) < len(stated) and effect["buffId"] not in CONDITIONAL:
        sys.exit(f"spell {effect['buffId']} states a stat twice: one may be conditional (CONDITIONAL)")


def modelled(effect, spells):
    """The row fields of an on-use effect we score ("stats" or "spellUse", dur, cd, partial), else None."""
    use, spell = effect.get("onUse"), spells.get(effect.get("buffId"))
    if not use or effect.get("stackingAura") or effect.get("stackProc"):
        return None
    if not spell or spell["ends_early"]:
        return None
    cd = (use.get("cooldownMs") or 0) / 1000
    dur = (effect.get("effectDurationMs") or 0) / 1000
    if cd <= 0 or dur <= 0:
        return None
    row = {"dur": dur, "cd": cd}
    source, extra = effect_stats(effect), CONDITIONAL.get(effect["buffId"], {})
    if source:
        stats, dropped = {}, False
        for stat, amount in source.items():
            token = STAT_TOKEN.get(stat)
            if token and amount:
                stats[token] = stats.get(token, 0) + amount
            elif amount:
                dropped = True
        for token, amount in extra.items():
            stats[token] -= amount
        row["stats"] = stats
        row["partial"] = dropped or bool(extra) or any(part not in STAT_AURAS for part, _, _ in spell["parts"])
        return row if stats else None
    row["spellUse"] = {SPELL_AURA[part]: points for part, points, _ in spell["parts"] if part in SPELL_AURA}
    row["partial"] = any(part not in SPELL_AURA for part, _, _ in spell["parts"])
    return row if row["spellUse"] else None


def counts(effect):
    """Whether an effect does something on top of the item's own stats."""
    return bool(effect.get("onUse") or effect.get("proc") or effect_stats(effect))


def num(v):
    return str(int(v)) if float(v).is_integer() else repr(round(v, 3))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--commit", default=COMMIT)
    ap.add_argument("--out", default=os.path.join(REPO, "Data", "ItemEffects.lua"))
    a = ap.parse_args()
    with open(fetch(a.commit, DB), encoding="utf-8") as f:
        db = json.load(f)
    spells = read_spells(fetch(a.commit, SPELLS))

    rows = {}
    for item in db["items"]:
        effects = item.get("itemEffects") or []
        found, other = None, False
        for e in effects:
            m = modelled(e, spells)
            if m and not found:
                check_stated_once(e, spells[e["buffId"]])
                found = m
            elif counts(e):
                other = True
        equip = spell_equip(item)
        if found or equip:
            row = dict(found or {}, name=item.get("name", "?"), phase=item.get("phase"), spellEquip=equip)
            row["partial"] = other or bool(row.get("partial"))
            row["classes"] = [CLASS_TOKEN[c] for c in item.get("classAllowlist") or []]
            rows[item["id"]] = row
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
        "-- another effect that isn't scored. spellUse / spellEquip: hit and crit in",
        "-- percent for spells only, on use / while worn (caster weights only).",
        "-- classes: the item's class restriction. An item missing here keeps",
        "-- EFFECT_NOT_SCORED, never a silent zero.",
        "------------------------------------------------------------",
        "",
        "local GG = GlassGear",
        f'GG.Data.ItemEffectsSource = "wowsims/forever {a.commit[:12]}"',
        "GG.Data.ItemEffects = {",
    ]
    for iid in sorted(rows):
        r = rows[iid]
        fields = [f"dur = {num(r['dur'])}", f"cd = {num(r['cd'])}"] if r.get("cd") else []
        for key in ("stats", "spellUse", "spellEquip"):
            if r.get(key):
                fields.append(f"{key} = {{ " + ", ".join(f"{t} = {num(v)}" for t, v in sorted(r[key].items())) + " }")
        if r["partial"]:
            fields.append("partial = true")
        if r.get("classes"):
            fields.append("classes = { " + ", ".join(f"{c} = true" for c in sorted(r["classes"])) + " }")
        note = f", phase {r['phase']}" if r.get("phase") else ""
        note = f"{note}; {r['note']}" if r.get("note") else note
        note = f" ({note.lstrip(', ')})" if note else ""
        lines.append(f"    [{iid}] = {{ {', '.join(fields)} }}, -- {r['name']}{note}")
    lines += ["}", ""]
    with open(a.out, "w", encoding="utf-8", newline="\r\n") as f:
        f.write("\n".join(lines))
    print(f"wrote {a.out}: {len(rows)} items ({sum(1 for r in rows.values() if r['partial'])} partial)")


if __name__ == "__main__":
    sys.exit(main())
