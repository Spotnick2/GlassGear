"""Generate Data/DefaultWeights.lua from WoWSims Forever's stat weights (GG-120, #40).

Source: https://github.com/wowsims/forever (MIT, Copyright (c) 2022 wowsims
team). Each spec's presets there publish EP weights ("makePresetEpWeights"),
mostly measured with the sim itself. SPECS below says which preset each of our
spec keys takes. Mage and Warlock have none there: their weights are measured with
the sim by Tools/sim_default_weights.py and read from default_weights_sim.json. A
spec with neither isn't written, and keeps "no weights".

The conversion is that of WoWSims' own "Pawn EP" exporter
(ui/features/import-export/exporters/pawn_ep.ts), so a default scores as the
same preset pasted into /gg import would:

- hit, crit, haste, expertise, dodge, parry and block are per rating point in
  the presets and per 1 % in Glass Gear: multiplied by the rating per 1 %. The
  run stops when WoWSims' ratings and Data/Stats.lua's disagree;
- ranged attack power is added to Ap too: an item's attack power line gives both;
- a weapon's average hit is folded into its DPS, at NOMINAL_SPEED.

Unlike the exporter:

- Hp5 is kept (Glass Gear scores it);
- a stat Glass Gear can't score (DROPPED) is left out, so a default raises no
  "not scored" note for it. OffHandDps is the exception, kept so that weapons do
  carry the note, as with an import: Glass Gear scores an off-hand weapon at the
  main hand's weight, two to five times too high for a dual wielder;
- another negative weight is left out: it is a penalty of the measured build
  (Shadow's haste), not one to hand to every character of the spec;
- resistances are left out (RESISTANCES): their weight is that of the one boss the
  preset was measured on (the bears' fire resistance, on Umbrinoth);
- a hit weight measured past the hit cap (PAST_HIT_CAP) is left out and listed
  as missing, so an item with hit says "Not scored: HitRating".

Spell penetration is kept as published. It is worth less than its weight in
small amounts (in the sim, no bonus damage for the first points against a
target without resistance).

Usage:
    python -I Tools/gen_default_weights.py                    the release the data file names
    python -I Tools/gen_default_weights.py --release latest   the newest release (or vX.Y.Z, no older than the file's)
    python -I Tools/gen_default_weights.py --release latest --check
                                                              compare only, write nothing

SPECS names the presets as the release in the data file has them, so that release and
newer ones work. An older release may name them differently: the run then stops and
says which. For old weights, take the data file from git history.

Each run prints what changed against the data file. REVISION goes up by one
when a weight changed, and only then. Sources are downloaded into .cache/
(gitignored), once per commit; --check reads that cache but never writes it. The routine is .claude/skills/update-default-weights.
"""

import argparse
import functools
import json
import os
import re
import sys
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
OUT = os.path.join(REPO, "Data", "DefaultWeights.lua")
SIM = os.path.join(HERE, "default_weights_sim.json")
RAW = "https://raw.githubusercontent.com/wowsims/forever/{}/{}"
API = "https://api.github.com/repos/wowsims/forever/{}"
MECHANICS = "ui/sim/constants/mechanics.ts"
# The files the conversion above follows. A change there is reported.
CONVERSION = ["ui/features/import-export/exporters/pawn_ep.ts",
              "ui/features/import-export/exporters/named_ep_weights.ts",
              "ui/sim/proto/equipped_item.ts", "ui/sim/proto/stats.ts"]

# Our spec key -> (preset file, its exported weights, where it imports them from:
# (name, module as the preset file writes it, that module's path), or None).
# Pre-raid presets where there is a choice: most characters are nearer to them
# than to a full raid set.
SPECS = {
    "DRUID.BALANCE": ("druid/balance", "DefaultEpWeights", None),
    "DRUID.FERAL_CAT": ("druid/feralcat", "DefaultEpWeights", ("CatEp", "../feral_ep", "druid/feral_ep.ts")),
    "DRUID.FERAL_TANK": ("druid/feralbear", "DefensiveEpWeights", ("DefensiveEp", "./ep", "druid/feralbear/ep.ts")),
    "HUNTER.BEAST_MASTERY": ("hunter/dps", "TurretEpWeights", None),
    "HUNTER.MARKSMANSHIP": ("hunter/dps", "TurretEpWeights", None),
    "HUNTER.SURVIVAL": ("hunter/dps", "TurretNoPetEpWeights", None),
    "PALADIN.PROTECTION": ("paladin/protection", "BalancedPreBisEpWeights", None),
    "PALADIN.RETRIBUTION": ("paladin/retribution", "UnsealedWrathEpWeights", None),
    # No healing sim yet: these two are WoWSims' estimates, not measurements.
    "PRIEST.DISCIPLINE": ("priest/healer", "DiscRaidHealingEpWeights", None),
    "PRIEST.HOLY": ("priest/healer", "HolyRaidHealingEpWeights", None),
    "PRIEST.SHADOW": ("priest/dps", "ShadowEpWeights", None),
    "ROGUE.ASSASSINATION": ("rogue/dps", "EP_PRESET_ASSASSINATION", None),
    "ROGUE.COMBAT": ("rogue/dps", "EP_PRESET_COMBAT_SINISTER", None),
    "ROGUE.SUBTLETY": ("rogue/dps", "EP_PRESET_SUBTLETY", None),
    "SHAMAN.ELEMENTAL": ("shaman/elemental", "DefaultEpWeights", None),
    "SHAMAN.ENHANCEMENT": ("shaman/enhancement", "PreRaidEpWeights", None),
    "WARRIOR.ARMS": ("warrior/dps", "PreBiSArmsEpWeights", None),
    "WARRIOR.FURY": ("warrior/dps", "PreBiSFuryEpWeights", None),
    # Not the pre-raid one: that set is past the hit cap, so its hit weight is
    # almost nothing. This one is below it, and is WoWSims' own default.
    "WARRIOR.PROTECTION": ("warrior/protection", "BiSBalancedEpWeights", None),
}

# Specs whose every preset was measured past the melee hit cap (the comment above
# the preset says so). Hit is worth far more below it, and nobody measured that.
PAST_HIT_CAP = {"PALADIN.PROTECTION"}

# What sim_default_weights.py couldn't measure well: its specs list it as missing.
SIM_MISSING = ["SpellPenetration"]

# Our specs without weights there, and the folder to watch for them.
MISSING = {
    "DRUID.RESTORATION": "druid/restoration", "PALADIN.HOLY": "paladin/holy",
    "SHAMAN.RESTORATION": "shaman/restoration",
    "MAGE.ARCANE": "mage/dps", "MAGE.FIRE": "mage/dps", "MAGE.FROST": "mage/dps",
    "WARLOCK.AFFLICTION": "warlock/dps", "WARLOCK.DEMONOLOGY": "warlock/dps",
    "WARLOCK.DESTRUCTION": "warlock/dps",
}

TOKEN = {
    "StatStrength": "Strength", "StatAgility": "Agility", "StatStamina": "Stamina",
    "StatIntellect": "Intellect", "StatSpirit": "Spirit", "StatMP5": "Mp5", "StatHP5": "Hp5",
    "StatAttackPower": "Ap", "StatRangedAttackPower": "Rap", "StatFeralAttackPower": "FeralAp",
    "StatHealingPower": "Healing", "StatSpellDamage": "SpellDamage",
    "StatArcaneDamage": "ArcaneSpellDamage", "StatFireDamage": "FireSpellDamage",
    "StatFrostDamage": "FrostSpellDamage", "StatHolyDamage": "HolySpellDamage",
    "StatNatureDamage": "NatureSpellDamage", "StatShadowDamage": "ShadowSpellDamage",
    "StatHitRating": "HitRating", "StatCritRating": "CritRating", "StatHasteRating": "HasteRating",
    "StatExpertiseRating": "ExpertiseRating", "StatSpellPiercing": "SpellPenetration",
    "StatDefenseRating": "DefenseRating", "StatDodgeRating": "DodgeRating",
    "StatParryRating": "ParryRating", "StatBlockRating": "BlockRating", "StatBlockValue": "BlockValue",
    "StatArmor": "Armor",
    "PseudoStatMainHandDps": "MeleeDps", "PseudoStatOffHandDps": "OffHandDps",
    "PseudoStatRangedDps": "RangedDps",
}

# Left out on purpose, though Glass Gear scores them: see the docstring.
RESISTANCES = {"StatArcaneResistance", "StatFireResistance", "StatFrostResistance",
               "StatNatureResistance", "StatShadowResistance"}

# Weights Glass Gear has no scored token for. A stat in neither table stops the run.
DROPPED = {
    "StatMana", "StatHealth", "StatPhysicalDamage", "StatArmorPenetration",
    "StatBonusArmor", "StatArmorNoMods",       # our Armor is the item's total
    "PseudoStatOffHandAverageHit", "PseudoStatOffHandWeaponSpeed",
    "PseudoStatMainHandWeaponSpeed", "PseudoStatRangedAttacksPerSecond",
    "PseudoStatMainHandWeaponSkill", "PseudoStatFeralCombatSkill",
    "PseudoStatSchoolHitPercentHoly", "PseudoStatSchoolHitPercentNature", "PseudoStatRangedHitPercent",
}

# Average hit -> the DPS token it is folded into, and the weapon speed assumed:
# the one in the hunter presets' own pre-raid sets (Legionite Glaive,
# Bloodseeker). A faster weapon is a little overrated.
NOMINAL_SPEED = {"PseudoStatMainHandAverageHit": ("MeleeDps", 3.2),
                 "PseudoStatRangedAverageHit": ("RangedDps", 3.3)}

RATING = {
    "HitRating": "HIT_RATING_PER_HIT_PERCENT", "CritRating": "CRIT_RATING_PER_CRIT_PERCENT",
    "HasteRating": "HASTE_RATING_PER_HASTE_PERCENT",
    "ExpertiseRating": "EXPERTISE_RATING_PER_EXPERTISE_PERCENT",
    "DodgeRating": "DODGE_RATING_PER_DODGE_PERCENT", "ParryRating": "PARRY_RATING_PER_PARRY_PERCENT",
    "BlockRating": "BLOCK_RATING_PER_BLOCK_PERCENT",
}


def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "gen_default_weights"})
    with urllib.request.urlopen(request, timeout=60) as r:
        return r.read()


KEEP_DOWNLOADS = True      # --check turns it off: it writes nothing at all


@functools.lru_cache(maxsize=None)
def download(commit, path, optional=False):
    """A file of the WoWSims repo at a commit. Missing: None if optional, else a stop."""
    cache = os.path.join(REPO, ".cache")
    local = os.path.join(cache, f"wowsims-forever-{commit[:12]}-{path.replace('/', '_')}")
    if os.path.exists(local):
        with open(local, "rb") as f:
            data = f.read()
    else:
        try:
            data = get(RAW.format(commit, path))
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
            if optional:
                return None
            sys.exit(f"{path} is gone at commit {commit[:12]}: find where it moved")
        if KEEP_DOWNLOADS:
            os.makedirs(cache, exist_ok=True)
            with open(local, "wb") as f:
                f.write(data)
    return data.decode("utf-8").replace("\r\n", "\n")


def source(commit, path, optional=False):
    """download(), without the comments of a TypeScript file."""
    text = download(commit, path, optional)
    if text is None:
        return None
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"(?m)(^|\s)//.*$", r"\1", text)


def constants(text):
    """{name: expression} of every top-level const."""
    return {m.group(1): m.group(2).strip()
            for m in re.finditer(r"(?ms)^(?:export )?const (\w+)(?:: [^=]+)? = (.*?);$", text)}


def number(text, mechanics):
    """Literals and mechanics constants, multiplied or divided; anything else stops the run."""
    value, op = 1.0, "*"
    for part in re.split(r"([*/])", text):
        part = part.strip()
        if part in ("*", "/"):
            op = part
            continue
        name = part[len("Mechanics."):] if part.startswith("Mechanics.") else part
        if name in mechanics:
            factor = mechanics[name]
        elif re.fullmatch(r"-?\d+(?:\.\d+)?", part):
            factor = float(part)
        else:
            sys.exit(f"can't read this weight, the presets' format changed: {text}")
        value = value * factor if op == "*" else value / factor
    return value


def evaluate(expr, consts, mechanics):
    """{WoWSims stat: weight} of the few forms the presets use; anything else stops the run."""
    expr = expr.strip().rstrip(",").strip()
    m = re.fullmatch(r"PresetUtils\.makePresetEpWeights\(\s*'[^']*',(.*)\)", expr, re.S)
    if m:
        return evaluate(m.group(1), consts, mechanics)
    m = re.fullmatch(r"(.+)\.withStat\(Stat\.(\w+), ([^()]+)\)", expr, re.S)
    if m:
        return dict(evaluate(m.group(1), consts, mechanics), **{m.group(2): number(m.group(3), mechanics)})
    m = re.fullmatch(r"(\w+)(?:\.epWeights)?", expr)
    if m and m.group(1) in consts:
        return evaluate(consts[m.group(1)], consts, mechanics)
    m = re.fullmatch(r"Stats\.fromMap\((.*)\)", expr, re.S)
    if m:
        out = {}
        pair = r"\[(?:Pseudo)?Stat\.(\w+)\]: ([^,{}]+),"
        for stat, value in re.findall(pair, m.group(1)):
            out[stat] = number(value, mechanics)
        rest = re.sub(r"[\s{},]", "", re.sub(pair, "", m.group(1)))
        if out and not rest:
            return out
    sys.exit(f"can't read these weights, the presets' format changed: {expr[:200]}")


def convert(key, raw, ratings):
    """Glass Gear weights from a preset's."""
    out = {}

    def add(token, value):
        out[token] = out.get(token, 0) + value
    for stat, value in raw.items():
        if stat in NOMINAL_SPEED:
            token, speed = NOMINAL_SPEED[stat]
            add(token, value * speed)
        elif stat in TOKEN:
            token = TOKEN[stat]
            add(token, value * ratings.get(token, 1))
            if token == "Rap":
                add("Ap", value)
        elif stat in RESISTANCES:
            print(f"  {key}: {stat} {value:.3f} left out (resistance)")
        elif stat not in DROPPED:
            sys.exit(f"{key}: {stat} is in neither TOKEN nor DROPPED")
    if out.get("OffHandDps"):
        out["OffHandDps"] -= out.get("MeleeDps", 0)      # as the exporter: on top of MeleeDps
    if key in PAST_HIT_CAP:
        out.pop("HitRating", None)
    out = {token: round(value, 3) for token, value in out.items()}
    for token in sorted(token for token, value in out.items() if value < 0 and token != "OffHandDps"):
        print(f"  {key}: {token} {out[token]} left out (negative)")
    out = {token: value for token, value in out.items() if value > 0 or (value and token == "OffHandDps")}
    if len(out) < 3:
        sys.exit(f"{key}: only {len(out)} weights, the preset looks wrong")
    return out


def our_ratings():
    with open(os.path.join(REPO, "Data", "Stats.lua"), encoding="utf-8") as f:
        block = re.search(r"Stats\.RATING_PER_PERCENT = \{(.*?)\}", f.read(), re.S).group(1)
    return {token: float(value) for token, value in re.findall(r"(\w+) = (\d+)", block)}


def read_current():
    """The data file's (release, commit, revision, specs), or None."""
    if not os.path.exists(OUT):
        return None
    with open(OUT, encoding="utf-8") as f:
        text = f.read()
    head = re.search(r"release (\S+), commit (\w+)", text)
    specs = {key: {token: float(v) for token, v in re.findall(r"(\w+) = (-?[\d.]+)", body)}
             for key, body in re.findall(r'\["([A-Z_.]+)"\] = \{ weights = \{(.*?)\}', text)}
    return head.group(1), head.group(2), int(re.search(r"REVISION = (\d+)", text).group(1)), specs


def read_measured():
    """{spec key: the sim release its weights in the data file were measured with}."""
    if not os.path.exists(OUT):
        return {}
    with open(OUT, encoding="utf-8") as f:
        return dict(re.findall(r'\["([A-Z_.]+)"\].*source = "Measured with the WoWSims Forever (\S+) sim', f.read()))


def read_sim():
    """{spec key: {release, dps, weights}} that sim_default_weights.py measured, or None."""
    if not os.path.exists(SIM):
        return None
    with open(SIM, encoding="utf-8") as f:
        return json.load(f)


def resolve(release, current):
    """(release, commit) of --release: latest, a tag, or None for the data file's."""
    if release:
        if release == "latest":
            release = json.loads(get(API.format("releases/latest")))["tag_name"]
        return release, json.loads(get(API.format(f"commits/{release}")))["sha"]
    if current:
        return current[0], current[1]
    sys.exit("no data file yet: pass --release")


def report(old, new):
    """Print what changed; True when anything did."""
    changed = False
    for key in sorted(set(old) | set(new)):
        before, after = old.get(key), new.get(key)
        if before == after:
            continue
        changed = True
        if before is None or after is None:
            print(f"  {key}: {'new' if before is None else 'REMOVED'}")
            continue
        parts = []
        for token in sorted(set(before) | set(after)):
            a, b = before.get(token, 0), after.get(token, 0)
            if a != b:
                parts.append(f"{token} {a:g} -> {b:g}" + (f" ({(b - a) / a:+.0%})" if a else ""))
        print(f"  {key}: " + ", ".join(parts))
    return changed


def num(v):
    return f"{v:.3f}".rstrip("0").rstrip(".")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--release", help="latest, or a tag no older than the data file's; default: the data file's")
    ap.add_argument("--check", action="store_true", help="compare only, write nothing")
    a = ap.parse_args()
    global KEEP_DOWNLOADS
    KEEP_DOWNLOADS = not a.check

    current = read_current()
    release, commit = resolve(a.release, current)

    mechanics = {name: float(value) for name, value in
                 re.findall(r"export const (\w+) = ([\d.]+);", source(commit, MECHANICS))}
    ratings = {token: mechanics[name] for token, name in RATING.items()}
    if ratings != our_ratings():
        sys.exit(f"ratings per 1 % differ: WoWSims {ratings}, Data/Stats.lua {our_ratings()}")

    print(f"WoWSims Forever {release} ({commit[:12]})")
    specs = {}
    for key, (folder, name, imported) in SPECS.items():
        text, consts = source(commit, f"ui/specs/{folder}/presets.ts"), {}
        if imported:
            symbol, module, path = imported
            if not re.search(r"import \{(?:[^}]*,)?\s*" + symbol + r"\s*(?:,[^}]*)?\} from '" + re.escape(module) + "'", text):
                sys.exit(f"{key}: {folder}/presets.ts no longer imports {symbol} from {module}: fix SPECS")
            consts = constants(source(commit, f"ui/specs/{path}"))
        consts.update(constants(text))
        if name not in consts:
            sys.exit(f"{key}: {name} is gone from {folder}/presets.ts: choose another preset in SPECS")
        specs[key] = convert(key, evaluate(name, consts, mechanics), ratings)
    if current and current[1] != commit:
        for path in CONVERSION:
            if source(current[1], path, optional=True) != source(commit, path):
                print(f"  CONVERSION CODE CHANGED: {path}: read its diff before taking this update")
    for folder in sorted(set(MISSING.values())):
        if "makePresetEpWeights(" in source(commit, f"ui/specs/{folder}/presets.ts"):
            print(f"  NEW WEIGHTS: {folder} now publishes some: add its specs to SPECS")

    missing, measured_with = {key: ["HitRating"] for key in PAST_HIT_CAP}, {}
    origin = {key: f"{folder} {name}" for key, (folder, name, _) in SPECS.items()}
    for key, measured in (read_sim() or {}).items():
        if key in SPECS:
            sys.exit(f"{key} is in SPECS and in {os.path.basename(SIM)}: remove it from one")
        specs[key], missing[key] = measured["weights"], SIM_MISSING
        measured_with[key], origin[key] = measured["release"], "sim_default_weights.py"
        if measured["release"] != release:
            print(f"  {key}: measured with {measured['release']}: Tools/sim_default_weights.py measures it again")

    old = current[3] if current else {}
    changed = report(old, specs)
    if not changed:
        print("  no weight changed in the specs we take")
    remeasured = measured_with != read_measured()
    if remeasured and not changed:
        print("  same weights, but measured with another release: the file names it")
    if a.check:
        return
    if current and not changed and not remeasured:
        print("data file left as it is")
        return
    revision = (current[2] if current else 0) + (1 if changed else 0)

    lines = [
        "------------------------------------------------------------",
        "-- Data/DefaultWeights.lua - the default weights per spec (GG-120, #40),",
        "-- read through Data/Defaults.lua.",
        "--",
        "-- GENERATED by Tools/gen_default_weights.py from WoWSims Forever's preset",
        f"-- stat weights, release {release}, commit {commit}",
        "-- (https://github.com/wowsims/forever, MIT License, Copyright (c) 2022",
        "-- wowsims team). Do not edit by hand: change the generator and re-run it.",
        "-- Mage and Warlock: measured with its sim (Tools/sim_default_weights.py).",
        "-- Level 60, raid buffs. Hit, crit, haste, expertise, dodge, parry and",
        "-- block per 1 %. A spec missing here has no weights there: \"no weights\".",
        "------------------------------------------------------------",
        "",
        "local Defaults = GlassGear.Data.Defaults",
        f"Defaults.REVISION = {revision}",
        f'Defaults.SOURCE = "WoWSims Forever {release}, wowsims.com/forever"',
        "Defaults.SPECS = {",
    ]
    for key in sorted(specs):
        body = ", ".join(f"{token} = {num(v)}" for token, v in sorted(specs[key].items()))
        gaps = ", ".join(f'"{token}"' for token in missing.get(key, []))
        gaps = f", missing = {{ {gaps} }}" if gaps else ""
        if key not in SPECS:        # its own release, which can be older than SOURCE's
            gaps += f', source = "Measured with the WoWSims Forever {measured_with[key]} sim, wowsims.com/forever"'
        lines.append(f'    ["{key}"] = {{ weights = {{ {body} }}{gaps} }}, -- {origin[key]}')
    lines += ["}", ""]
    with open(OUT, "w", encoding="utf-8", newline="\r\n") as f:
        f.write("\n".join(lines))
    print(f"wrote {OUT}: {len(specs)} specs, revision {revision}")


if __name__ == "__main__":
    sys.exit(main())
