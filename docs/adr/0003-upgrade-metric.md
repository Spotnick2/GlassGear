# ADR-0003: Upgrade metric, configurations and baselines

- Status: accepted (2026-11-01)

## Score

`score(item, profile) = Σ weight[token] × stat[token]`, over **supported tokens** only.

- Stats come from `C_Item.GetItemStats(link)`. Its keys are locale-independent `ITEM_MOD_*` names,
  mapped to Pawn tokens in `Data/Stats.lua` ([FORMATS.md](../FORMATS.md)).
  - If it returns nothing (a cache miss), the result is `pending`, not zero.
- A stat with no supported token is listed in `limitations` as `UNSUPPORTED_STAT:<key>`. It is never
  silently zero.
- **Enchants** are handled symmetrically: the enchant is stripped from both the candidate and the
  baseline item, and the random suffix and the other item-string fields are kept. Pawn does the same
  (as Pawn does).
  - Enchants that would carry over are a future option, off by default.
- **Effects:**
  - **On-use stat effects are scored as their average over the cooldown** (#99): amount ×
    duration ÷ cooldown of each stat, from `Data/ItemEffects.lua`, generated from WoWSims Forever's
    item database (`Tools/gen_item_effects.py`). The item gets `EFFECT_ESTIMATED`
    (`BASELINE_EFFECT_ESTIMATED` on a replaced item). It's the long-fight average: a short fight
    gets more uses, and lining the effect up with cooldowns isn't modelled. Spell penetration is
    left out (its value stops at the target's resistance), and so is the shared trinket lock-out.
    A buff that ends before its duration has no such average and isn't scored: one that casts use up
    (Weakness Analyzer, Eye of the Dead) or that needs you seated (the drinks).
    An amount that depends on a condition (Flamebreak Talisman's second 33 agility, with an elemental
    nearby) isn't counted, and the item also gets `EFFECT_NOT_SCORED`.
  - **Spell-only hit and crit** (Eye of the Beast: 1 % spell crit worn, 7 % spell hit on use) come
    from the same file, since `GetItemStats` doesn't return them. They count only under a
    caster's weights: spell damage or healing weighted, attack power not. The worn part isn't an
    estimate.
  - `EFFECT_ESTIMATED` means the average counted in the score. A use effect whose stats the profile
    doesn't weigh gets `EFFECT_NOT_SCORED`.
  - Any other equip, use or proc spell (`C_Item.GetItemSpell`) gets `EFFECT_NOT_SCORED`: procs,
    stacking or per-cast effects (one hand-written exception, Zandalarian Hero Charm), and effects
    that aren't a stat. An item with a modelled effect and another one gets both.
  - An item that belongs to a set gets `SET_BONUS_NOT_SCORED`.
  - "Zero supported stats" is not the same as "a modelled zero": an item whose supported score is 0 is
    flagged `NO_SUPPORTED_STATS`.

## Upgrade percentage (the exact definition)

```
pct = (candidateScore − baselineScore) / baselineScore
```

- `baselineScore` is the score of the item or items the candidate **displaces** in the chosen
  configuration (below). This is the Pawn definition: it is relative to the
  replaced items, **not** to the character's total.
- `delta = candidateScore − baselineScore` is always returned alongside `pct`.
- If `baselineScore ≤ 0`, then `pct = nil`, and the delta and the reason `BASELINE_NONPOSITIVE` are
  shown instead.
- If the displaced position is a confirmed, legal **empty** slot, the status is `upgrade`,
  `pct = nil`, and the reason is `EMPTY_SLOT`.
- Unknown occupancy is `unknown`, never `EMPTY_SLOT`.
- An item is an upgrade when `pct ≥ threshold` (default 0.005, as Pawn), or when it is
  `EMPTY_SLOT`.
- The label everywhere is **"item-score estimate"**. Results are never ranked across characters by
  `pct`.

## Configurations (rings, trinkets, weapons, unique)

The comparison **enumerates the legal resulting configurations** instead of picking a slot by rule:

1. The candidate goes into each compatible slot (`INVTYPE_*` → slots, in `Data/Slots.lua`). Rings and
   trinkets have two slots each.
2. **Weapons.**
   - A 1H, MH or OH candidate with a 2H equipped is only legal with an identified companion: an
     off-hand or main-hand from the baseline, or from bags once bags are a source (GG-108). Without
     one, the result is `unknown` with `NEEDS_COMPANION`.
   - A 2H candidate displaces MH and OH together, and is compared against their **sum**.
   - Shields and held-in-off-hand items count as off-hands.
3. **Unique.** The displaced items are removed, then the unique limits are re-checked on the
   **resulting** set. Limits come from `C_Item.GetItemUniqueness`, as a limit category and a maximum.
   - A candidate that is legal only when it displaces the stronger ring is compared against that
     ring.
   - Duplicates of an already-equipped unique item are `ineligible` with `UNIQUE_EQUIPPED` unless they
     displace the equipped copy.
4. The **best legal configuration** wins. It is returned as `replaces = {slots, items}`.
5. **Proficiency.**
   - Armor and weapon classes come from `Data/Classes.lua`, **gated by level and known skill**. A
     Forever Warrior or Paladin gets plate at 40, a Hunter or Shaman mail at 40. At runtime this is
     read from the character's skills, and the table is only the fallback.
   - A failure is `ineligible` with `PROFICIENCY`.
   - A class restriction ("Classes: Paladin") is known only for the items of `Data/ItemEffects.lua`:
     `ineligible` with `WRONG_CLASS`.
   - An armor type the character can wear only after a later level is treated like a level
     requirement (rule 6).
   - **Class gate (hard, never a setting):** an item the class can't wear or wield (yet) is never
     presented as an upgrade, for any spec. When every own spec fails on proficiency, the tooltip
     shows a single grey line ("Paladin can't use Wands"), or nothing, depending on a display setting.
     Each class only gets its own relics: Paladin librams, Shaman totems, Druid idols. A type that is
     learnable at or below the character's level but, by the runtime known skills, not trained is
     `ineligible` with `NEEDS_TRAINING`, not `LATER_LEVEL`.
   - A spec whose best armor type isn't wearable yet also accepts its `early` types. Arms, Fury and
     Protection Warriors and Protection and Retribution Paladins wear mail until plate (40); after
     that, mail is `NOT_SPEC_ARMOR` for them.
   - **Spec armor rule (per spec, editable per profile):** each spec has its own set of allowed
     armor types. The defaults are in `Data/Classes.lua`:

     | Spec | Allowed |
     |---|---|
     | Protection or Retribution Paladin, any Warrior spec | plate, plus mail before plate is learned |
     | Holy Paladin | cloth to plate |
     | Feral Druid (tank and cat) | leather |
     | Balance or Restoration Druid | cloth and leather |
     | Enhancement Shaman | leather and mail |
     | Elemental or Restoration Shaman | cloth, leather and mail |
     | Hunter | leather and mail |
     | Rogue | leather |
     | Priest, Mage, Warlock | cloth |

     An armor type outside the spec's set is `ineligible` with `NOT_SPEC_ARMOR` for **that spec
     only**. A Holy Paladin may still see a cloth upgrade while the same item is ineligible for
     Protection. Each profile can change its set, and the "preferred armor type only" setting turns
     the rule off globally. Shields, off-hands and weapons follow class proficiency only.
   - Pawn-style `IsCloth`, `IsPlate`… weights in a profile are honoured as ordinary tokens (a Pawn `X`
     on `IsCloth` is equivalent to excluding cloth).
6. **Level window** (setting "level-appropriate only", default on, look-ahead `L` = 0..10, default 0).
   For a recipient at level `c`, an item requiring level `r`:
   - `r ≤ c`: evaluated normally.
   - `c < r ≤ c + L`: scored, `eligibility.equipNow = false`, `LATER_LEVEL` and `levelsAway = r − c`.
     It is shown as "at level r (in r − c levels)". There is no marker by default.
   - `r > c + L`: `ineligible`, with `ABOVE_LEVEL_WINDOW`, and is not presented as an upgrade. With
     the setting off, it is scored as `LATER_LEVEL`.
   - Protection counts `LATER_LEVEL` upgrades inside the window as `protect`: keep it for later.
7. **Set bonuses.** The set id comes from `C_Item.GetItemInfo` (`setID`). The thresholds and bonus
   spells come from the client's `ItemSet` / `ItemSetSpell` tables, through `wago-tools`, as a
   generated `Data/ItemSets.lua` (GG-119). For the configuration that results from the candidate:
   - **completes** a threshold the baseline lacks: `SET_BONUS_GAINED`, with the piece count;
   - **breaks** a threshold the baseline had: `SET_BONUS_LOST`, with the piece count.

   The bonus's value is not scored, and the warning always shows. For protection, `SET_BONUS_LOST`
   and `SET_BONUS_GAINED` count like `SET_BONUS_NOT_SCORED`: the result is never `clear` on its own.
   Until the data lands, a set item only gets `SET_BONUS_NOT_SCORED`.

## Baselines

Baselines are kept per character × spec, with sources in this precedence:

1. the **equipment set** the owner mapped to the spec (`C_EquipmentSet`, `/gg set`), else the set the
   client itself assigned to that spec's group (`GetEquipmentSetForSpec`), else a set named after the
   spec, its name or key in any case (GG-124); `/gg set <spec> none` turns all three off. A set slot names an item ID only: the instance (and its suffix) is the one worn or
   in the bags; two different instances, or none, make the slot `unknown`. An ignored slot keeps what
   is worn. Since the instance found can change without any set or worn-gear event, a bag change
   (`BAG_UPDATE_DELAYED`) that changes which instances the sets in use resolve to invalidates
   answers already given;
2. the **gear observed while that spec was active** (captured by Glass Gear, with links, so the suffix
   is kept). For the **current** spec this is what is worn now, read live. For another spec it is the
   stored entry `<guid>:<specKey>:baseline` (GG-108): written on login, after an equipment change and
   after a spec change, coalesced over 2 s so a set swap is read once settled; unchanged gear
   re-confirms its capture time at most once a day;
3. the **current equipment** scored with that spec's profile, labelled `fallback-current`.

A candidate that needs a companion (a one-hander against a spec whose gear has a two-hander) pairs
with the best usable main hand or off-hand worn now or in the bags (GG-122), scored with that
spec's profile. Only a legal partner counts: that hand, never a two-hander, never the candidate's
unique category. On a tie the worn one; two different bag items tied at the top are never chosen
(two copies of one item are no tie); the candidate never pairs with itself, but another copy of
the same item can be its partner (two identical one-handers). The candidate is known by its bag or
worn slot; for a bare link, one copy is left out, since it may be the one shown.

Each slot records:

- its occupancy: `occupied`, `empty` or `unknown`;
- its `itemString`;
- `capturedAt`;
- its source.

**Staleness.** A baseline is `stale` when:

- `capturedAt` is more than 14 days ago; or
- the character's gear changed after capture. The signal is the AltStable gear-change stamp (AS-003),
  or Glass Gear's own `PLAYER_EQUIPMENT_CHANGED`, and **not** AltStable's `lastUpdate`, which plugin
  touches move (`AltStable/PublicAPI.lua:125`).

A remote baseline whose manifest differs is `maybeBehind` ([adr/0001](0001-sync-ownership.md)).

**Display versus protection.** Incomplete, stale, `fallback-current` or `maybeBehind` baselines may
drive **labelled display estimates**. They can **never** make protection return `clear`. The same
holds for `EFFECT_NOT_SCORED`, `EFFECT_ESTIMATED`, `ESTIMATE_DECIDES`, `SET_BONUS_NOT_SCORED` and
`NO_SUPPORTED_STATS`: that recipient's
protection result is `unknown` (keep) unless the supported score alone is already an upgrade, which
gives `protect`.

`ESTIMATE_DECIDES` (#99): "no upgrade" only holds because of the on-use average of an item the
candidate doesn't replace. Either it beats a worn item once that item's average is removed, or the
better owned and worn items fill the positions only with theirs.

## Owned items (GG-122)

"Better gear already owned": the bag items (bags 0-4) that compete for the candidate's slots are
evaluated for the same spec and baseline (at most 8; each once per spec and generation, charged to
the frame budget: when a display row is an upgrade and the owned checks it still needs don't fit
what is left of the frame, the row waits whole for a later frame and the frame closes, so no
frame goes over its budget and at most one row a frame is computed twice; the first row of a frame
always finishes). An owned item competes only when its configuration replaces a slot the
candidate's does (a better orb doesn't stop a better mace), never when it only wins by pairing with
the candidate, and a unique item counts at most its unique limit. When the better owned items, plus
the worn items in the other positions that already beat the candidate, fill the positions (one; two
for rings, trinkets and one-handers with dual wield), the candidate is `no_upgrade` with
`OWNED_BETTER`, and `ownedBetter` names the best owned one. The owned one keeps its own upgrade answer, so protection keeps it while the candidate
can go. Owned items still loading are never used; the bag index is rebuilt on a bag change, and
only a change in the gear carried invalidates answers.
