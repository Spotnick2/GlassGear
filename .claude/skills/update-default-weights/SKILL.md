---
name: update-default-weights
description: Refresh Glass Gear's default stat weights (Data/DefaultWeights.lua) from the newest WoWSims Forever release - compare, judge what changed, regenerate, test, and open a PR. Use when the owner says "update the weights", "refresh the default weights", "did WoWSims change", before a Glass Gear release, or when a spec without defaults (mage, warlock, a healer) may have weights now.
---

# Update the default weights

`Tools/gen_default_weights.py` does the work: it reads the weights WoWSims Forever publishes in its
presets, converts them to our units and writes `Data/DefaultWeights.lua`. Never edit that file by
hand. This routine is the judgement around the script.

## 1. Compare (writes nothing)

```
python -I Tools/gen_default_weights.py --release latest --check
```

Read these lines first, before the weights. Either of the first two means going on, whatever the
weights did:
- **"NEW WEIGHTS":** move those specs from `MISSING` to `SPECS`. Update the list of specs without
  defaults in `README.md` and in `tests/test_defaults.lua`. For a Mage or Warlock spec, also remove it
  from `Tools/default_weights_sim.json` and from `Tools/sim_default_weights.py`.
- **"CONVERSION CODE CHANGED":** read that file's diff between the two commits. The script copies what
  WoWSims' Pawn exporter does, so a change to the units, the average hit or the attack power there
  has to be made here too. Most diffs in those files touch none of it.
- **"measured with" an older release** (Mage and Warlock, which WoWSims publishes no weights for): the
  comparison used the saved measurements, so "no weight changed" says nothing about these specs yet.
  Look at what changed since that release in `sim/mage`, `sim/warlock`, `sim/core`, `sim/common` and
  their `ui/specs` folders. If it touches their damage, talents, rotations or gear sets, measure
  again. First, `git status --short Tools/default_weights_sim.json` must print nothing: a change there
  is somebody's measurement that isn't committed yet, so ask the owner before going on.

  ```
  python -I Tools/sim_default_weights.py --release <release>
  ```

  It runs WoWSims' own `wowsimcli.exe` on this PC, saves `Tools/default_weights_sim.json`, and warns when
  the mage settings it copies have changed. Then run the comparison again. If you end up stopping below,
  drop your own measurement (`git checkout Tools/default_weights_sim.json`).

Only then the weights:
- **"no weight changed":** say so and stop. A newer release alone isn't a reason for a PR.
- **Only small changes** (every weight within about 5 %): report them and stop, unless a Glass Gear
  release is being prepared. WoWSims releases several times a day, and a PR for each isn't worth a review.
- **Anything else:** go on.

## 2. Judge the changes

For each spec with a weight that moved by more than about 25 %, appeared, or went away, find out why
before taking it: the commits on that spec's folder, and the comment above the preset, which says
how it was measured.

```
gh api "repos/wowsims/forever/commits?path=ui/specs/<folder>/presets.ts&per_page=5" --jq '.[] | [.commit.author.date, (.commit.message | split("\n")[0])] | @tsv'
```

What to look for:
- **A new basis:** another gear set or rotation. Fine, but the PR names it. A set that is now past the
  hit cap is not: hit drops to almost nothing for everyone still below it. Look for another preset.
  With none, add the spec to `PAST_HIT_CAP`: its hit weight is left out and hit gear says "Not scored".
- **The specs in `PAST_HIT_CAP`:** read the comment above their presets. Take a spec out once its hit
  is measured below the cap.
- **A change of scale:** every weight of a spec times the same factor changes no verdict.
- **A likely mistake:** a main stat at 0, or one weight ten times off alone. Don't take it: leave
  the whole update, and tell the owner.

## 3. When the script stops

It stops rather than guess. Fix the cause in the script, never around it:
- **"is gone from":** the preset was renamed or split. Choose its replacement in `SPECS`: the pre-raid
  one where there's a choice. Two plausible candidates are the owner's choice.
- **"is in neither TOKEN nor DROPPED":** a new WoWSims stat. Map it if `Data/Stats.lua` scores it, else
  add it to `DROPPED`.
- **"ratings per 1 % differ":** stop and tell the owner. Either the game changed or one side is wrong,
  and every imported weight is affected too.
- **"no longer imports"** or **"is gone at commit":** the weights moved to another file. Point `SPECS`
  (or `CONVERSION`) at it.
- **"presets' format changed":** extend `evaluate` for the new form.

## 4. Write, test, PR

1. Branch off `main`: `chore/default-weights-<release>`.
2. `python -I Tools/gen_default_weights.py --release <the release you compared>`. It raises
   `REVISION` itself.
3. `pwsh tests/run.ps1`. `tests/test_defaults.lua` checks the units, tokens and spec keys.
4. Commit the data file, `Tools/default_weights_sim.json` when it changed (the data file is generated
   from it: without it, the next run brings the old weights back), and the scripts if they changed.
   Open a PR with the script's list of changes and what step 2 found. The owner reviews and merges.

A player's own sim doesn't come this way: it goes through `/gg import`, and replaces the default.
