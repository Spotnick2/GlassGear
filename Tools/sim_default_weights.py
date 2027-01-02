"""Measure default weights with WoWSims Forever's sim, for the specs it publishes none for (#40).

Writes Tools/default_weights_sim.json, which Tools/gen_default_weights.py merges
into Data/DefaultWeights.lua. Once WoWSims publishes weights for one of these
specs, use those instead: gen_default_weights.py says so ("NEW WEIGHTS").

How: wowsimcli sims a build as it is and with a little more and less of one
stat, on the same random seeds. The DPS change per point, relative to spell
damage, is the weight, as in the sim's own stat weights (sim/core/statweight.go).
Checked on 2027-01-02 against WoWSims' published weights for Shadow and Balance:
intellect, hit, crit and school damage within about 10 %.

- Gear: the build's pre-raid set. Fight: the site's default, one raid boss for
  three minutes.
- Hit is measured with HIT_OFF rating taken off, for its value below the cap (the
  frost set is at the cap, where hit is worth nothing).
- Spell penetration is listed as missing: the same check gave 3.26 for Shadow where
  WoWSims publishes 2.49.
- Stamina gives no damage, so it has no weight.
- Arcane's intellect is high because Arcane Charges turn 12 % of it into spell
  damage each.

Warlock builds are WoWSims' own files. Mage has none, so MAGE below copies the
settings of mage/dps/presets.ts; the run warns when that file has changed.

wowsimcli.exe is downloaded from the WoWSims release into .cache/ and checked
against the release's checksums. Its error reports are turned off. Windows only.

Usage:
    python -I Tools/sim_default_weights.py                    the release the data file names
    python -I Tools/sim_default_weights.py --release latest   (or vX.Y.Z)
    python -I Tools/sim_default_weights.py --only MAGE.FROST  one spec (the others are kept)

Then run Tools/gen_default_weights.py. Under three minutes for all six.
"""

import argparse
import copy
import hashlib
import io
import json
import os
import subprocess
import sys
import tempfile
import zipfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)        # python -I leaves it out
import gen_default_weights as gen  # noqa: E402

DOWNLOAD = "https://github.com/wowsims/forever/releases/download/{}/{}"
ZIP = "wowsimcli_windows_amd64.zip"

# Our spec key -> its build. Demonology: Fire Brand, WoWSims' own default.
# Frost: the "Frost Incin" talents; "Frost Med" gives the same weights.
WARLOCK = {"WARLOCK.AFFLICTION": "aff_wrack", "WARLOCK.DEMONOLOGY": "demo_fire_brand", "WARLOCK.DESTRUCTION": "destro"}
# (talents constant, gear set, rotation, weapon imbue, distance)
MAGE = {"MAGE.ARCANE": ("ArcaneTalents", "preraid", "arcane", 277502, 20),
        "MAGE.FIRE": ("FireTalents", "preraidFire", "deepFire", 277500, 20),
        "MAGE.FROST": ("FrostIncinTalents", "preraidFrost", "frost", 277501, 28)}
MAGE_PRESETS = "ui/specs/mage/dps/presets.ts"
MAGE_PRESETS_SHA = "7086de84b0ee9c221a445371338085e9b5fa7178b66b7de6834b48b498076a34"      # of the version MAGE and mage_settings() copy
MAGE_RACE = "RaceGnome"         # presets.ts names none

SCHOOLS = {"WARLOCK": ("Shadow", "Fire"), "MAGE": ("Arcane", "Fire", "Frost")}
# Index in the sim's Stat enum (proto/common.proto), and the step measured.
STAT = {"SpellDamage": (5, 10), "ArcaneSpellDamage": (6, 10), "FireSpellDamage": (7, 10), "FrostSpellDamage": (8, 10),
        "ShadowSpellDamage": (11, 10), "Intellect": (3, 10), "Spirit": (13, 10), "Mp5": (31, 10),
        "HitRating": (17, 10), "CritRating": (18, 14), "HasteRating": (19, 10)}
STATS_LEN = 40
HIT_OFF = 40
SEEDS = [1000000, 2000000]      # further apart than ITERATIONS: each iteration adds one
ITERATIONS = 15000

# Encounter.defaultEncounterProto in ui/sim/raid/encounter.ts.
ENCOUNTER = {"duration": 180, "durationVariation": 5, "executeProportion20": 0.2, "executeProportion35": 0.35,
             "zoneId": 16597, "areaTypes": ["AreaTypeForestGrassland", "AreaTypeMountainous"],
             "targets": [{"id": 31146, "name": "Raid Target", "level": 63, "minBaseDamage": 2601, "damageSpread": 0.5,
                          "swingSpeed": 2, "parryHaste": True, "canCrush": True,
                          "stats": [{14: 320, 24: 54, 27: 3731, 29: 1428900}.get(i, 0) for i in range(STATS_LEN)]}]}
TIMING = {"reactionTimeMs": 150, "reactionTimeMaxMs": 350, "channelClipDelayMs": 100, "channelClipDelayMaxMs": 250}


def simulator(release):
    """The path of that release's wowsimcli.exe, downloaded once and checked."""
    folder = os.path.join(gen.REPO, ".cache", f"wowsimcli-{release}")
    exe = os.path.join(folder, "wowsimcli.exe")
    if not os.path.exists(exe):
        data = gen.get(DOWNLOAD.format(release, ZIP))
        sums = dict(reversed(line.split(maxsplit=1)) for line in
                    gen.get(DOWNLOAD.format(release, "checksums.txt")).decode("utf-8").splitlines() if line.strip())
        if sums.get(ZIP) != hashlib.sha256(data).hexdigest():
            sys.exit(f"{ZIP} doesn't match the checksum of release {release}")
        os.makedirs(folder, exist_ok=True)
        with zipfile.ZipFile(io.BytesIO(data)) as z, open(exe + ".part", "wb") as f:
            f.write(z.read("wowsimcli.exe"))
        os.replace(exe + ".part", exe)
    return exe


def settings(key, commit):
    """The build's settings (the sim's IndividualSimSettings)."""
    def load(path):
        return json.loads(gen.download(commit, path))
    destro = load("ui/specs/warlock/dps/builds/destro.build.json")
    if key in WARLOCK:
        out = load(f"ui/specs/warlock/dps/builds/{WARLOCK[key]}.build.json")
        out["player"]["equipment"] = load(f"ui/specs/warlock/dps/gear_sets/{WARLOCK[key]}_preraid.gear.json")
    else:
        talents, gear, rotation, imbue, distance = MAGE[key]
        presets = gen.constants(gen.source(commit, MAGE_PRESETS))
        # The potions the site lets a rotation choose from are the same for every caster.
        known = destro["player"]["consumables"]
        out = {
            "raidBuffs": {"prayerOfSpirit": True, "arcaneIntellect": True, "markOfTheWild": True,
                          "powerWordFortitude": True, "moonkinAura": True},
            "partyBuffs": {"manaSpringTotem": 2, "manaTideTotems": 1, "darkInspiration": 5},
            "debuffs": {"curseOfElements": True, "judgementOfWisdom": True},
            "player": {
                "name": "Player", "race": MAGE_RACE, "class": "ClassMage", "profession1": "Engineering",
                "profession2": "Tailoring", "distanceFromTarget": distance,
                "talentsString": presets[talents].split("'")[3],
                "mage": {"options": {"classOptions": {"defaultMageArmor": "MageArmorMageArmor"}}},
                "buffs": {"greaterBlessingOfKings": True, "greaterBlessingOfWisdom": 1},
                "equipment": load(f"ui/specs/mage/dps/gear_sets/{gear}.gear.json"),
                "rotation": load(f"ui/specs/mage/dps/apls/{rotation}.apl.json"),
                "consumables": {"flaskId": 13512, "elixirIds": [13454, 250348, 250341, 250329], "foodId": 13933,
                                "mhImbueId": 20750, "explosiveId": 277499, "resourcePotId": 13444,
                                "extraIds": [277493], "mhWeaponImbueId": imbue,
                                "potions": known["potions"], "conjuredItems": known["conjuredItems"]}}}
    out["player"].update(TIMING)
    for slot in (10, 11):       # as the site: a ring enchant needs Enchanting, which none of these have
        out["player"]["equipment"]["items"][slot].pop("enchant", None)
    return out


def measure(key, exe, build, work):
    """(dps, {token: weight}) of a build, in Glass Gear's units."""
    request = {"type": "SimTypeIndividual", "encounter": ENCOUNTER, "raid": {
        "parties": [{"players": [build["player"]], "buffs": build.get("partyBuffs", {})}] + [{} for _ in range(4)],
        "buffs": build.get("raidBuffs", {}), "debuffs": build.get("debuffs", {})}}

    def sim(job):
        token, change, seed = job
        req = copy.deepcopy(request)
        req["simOptions"] = {"iterations": ITERATIONS, "randomSeed": str(seed)}
        bonus = [0] * STATS_LEN
        if token:
            bonus[STAT[token][0]] = change
        req["raid"]["parties"][0]["players"][0]["bonusStats"] = {"stats": bonus}
        path = os.path.join(work, f"{key}-{token}-{change}-{seed}")
        with open(path + ".json", "w", encoding="utf-8") as f:
            json.dump(req, f)
        run = subprocess.run([exe, "sim", "--infile", path + ".json", "--outfile", path + ".out"], timeout=120,
                             capture_output=True, text=True, env=dict(os.environ, DO_NOT_TRACK="1"))
        if run.returncode:
            sys.exit(f"{key}: the sim failed: {run.stderr[-800:]}")
        with open(path + ".out", encoding="utf-8") as f:
            result = json.load(f)
        if result.get("error"):
            sys.exit(f"{key}: the sim failed: {result['error']}")
        return result["raidMetrics"]["parties"][0]["players"][0]["dps"]["avg"]

    tokens = [t for t in STAT if not t.endswith("SpellDamage") or t == "SpellDamage"
              or t[:-len("SpellDamage")] in SCHOOLS[key.split(".")[0]]]
    steps = {}
    for token in tokens:
        step = STAT[token][1]
        steps[token] = (-HIT_OFF, step - HIT_OFF) if token == "HitRating" else (-step, step)
    jobs = [(token, change, seed) for token in tokens for change in steps[token] for seed in SEEDS]
    jobs += [(None, 0, seed) for seed in SEEDS]
    with ThreadPoolExecutor(3) as pool:
        dps = dict(zip(jobs, pool.map(sim, jobs)))

    def slopes(token):
        low, high = steps[token]
        return [(dps[token, high, s] - dps[token, low, s]) / (high - low) for s in SEEDS]
    reference = sum(slopes("SpellDamage")) / len(SEEDS)
    if reference <= 0:
        sys.exit(f"{key}: spell damage adds no damage, the build didn't load right")
    weights = {}
    for token in tokens:
        got = [v / reference for v in slopes(token)]
        mean = sum(got) / len(got)
        if max(got) - min(got) > 0.15:
            print(f"  {key}: {token} is noisy: {min(got):.3f} to {max(got):.3f}")
        if min(got) > 0 and mean >= 0.02:       # below that it's noise
            weights[token] = round(mean * gen.our_ratings().get(token, 1), 2)
    return sum(dps[None, 0, s] for s in SEEDS) / len(SEEDS), weights


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--release", help="latest, or a tag; default: the data file's")
    ap.add_argument("--only", choices=sorted([*MAGE, *WARLOCK]), help="measure one spec, keep the others")
    a = ap.parse_args()
    release, commit = gen.resolve(a.release, gen.read_current())
    old = gen.read_sim() or {}
    keys = [a.only] if a.only else sorted([*MAGE, *WARLOCK])
    if hashlib.sha256(gen.download(commit, MAGE_PRESETS).encode("utf-8")).hexdigest() != MAGE_PRESETS_SHA:
        print(f"  MAGE PRESETS CHANGED: compare {MAGE_PRESETS} with MAGE and settings(), then update MAGE_PRESETS_SHA")
    exe = simulator(release)
    new = {}
    with tempfile.TemporaryDirectory() as work:
        for key in keys:
            dps, weights = measure(key, exe, settings(key, commit), work)
            new[key] = {"release": release, "dps": round(dps), "weights": weights}
            print(f"{key}: {dps:.0f} dps  " + ", ".join(f"{t} {v:g}" for t, v in weights.items()))
    gen.report({k: v["weights"] for k, v in old.items() if k in new}, {k: v["weights"] for k, v in new.items()})
    with open(gen.SIM, "w", encoding="utf-8", newline="\n") as f:
        json.dump({**old, **new}, f, indent=1, sort_keys=True)
        f.write("\n")
    print(f"wrote {gen.SIM}; now run Tools/gen_default_weights.py")


if __name__ == "__main__":
    sys.exit(main())
