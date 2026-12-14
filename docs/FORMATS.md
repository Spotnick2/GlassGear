# Import and export formats

Which outside formats Glass Gear reads and writes, and which it cannot read. Source labels are
defined in [adr/0005](adr/0005-weight-sources.md), the score itself in
[adr/0003](adr/0003-upgrade-metric.md), and the evidence in
[ECOSYSTEM-FINDINGS.md](ECOSYSTEM-FINDINGS.md).

## Support table

| Format | What it is | Glass Gear | Source label | Backlog |
|---|---|---|---|---|
| Pawn scale string v1 | A stat-weight scale | **Import and export** | `imported-pawn` | GG-003 (parser), GG-105 (UI) |
| WoWSims "Pawn EP" export | A Pawn v1 string of EP weights | **Import**, as a Pawn string | `wowsims-pawn-ep` | GG-003, GG-105 |
| WoWSims character JSON / WowSimsExporter addon JSON | A character (gear, talents, professions) | **Unsupported as weights**: it needs a simulation | — | — |
| SimulationCraft addon profile (`/simc`) | A character (gear, talents, `legacy_talents=`) | **Unsupported as weights**: it needs an external simc run | — | GG-502 / ASC-001 (future) |
| simc scale factors, or simc's Pawn output | Weights computed by a simulation | **Future** import | `sim-result` | GG-502 |
| Glass Gear entry codec `GG1\|…` | Glass Gear's own synced entries | Internal | — | [SCHEMA.md](SCHEMA.md) |

When an unsupported format is pasted, import recognises it and says why it can't be used. A
SimC profile, for example, gets: "This is a character, not weights. Run it through SimulationCraft
with scale factors, then import the Pawn string it produces." It never says only "invalid".

## Pawn scale string v1

The reference is Pawn's Forever release, used for behaviour
only (CC BY-NC-ND, so no code is copied).

### From Pawn's own scales

Glass Gear ships none of Pawn's numbers ([research/default-weights.md](research/default-weights.md)),
but a player who has Pawn can bring any of its scales over, built-in ones included:

1. In Pawn, open the **Scale** tab and select the scale (for example the built-in "Classic" one).
2. Click **Export** (it works on read-only built-in scales too) and copy the string.
3. In game: `/gg import <SPEC.KEY> <string>`, for example `/gg import PRIEST.SHADOW ( Pawn: v1: ... )`.

The import replaces that spec's active profile. Built-in scales carry `Class=` and `Spec=`; `Spec=`
is ignored on Forever. Caster scales keep their hit and crit weights: on Forever, Pawn folds
`SpellHitRating` and `SpellCritRating` into `HitRating` and `CritRating` before it exports, and
Glass Gear scores those. A string exported from another game version can still carry the spell
tokens. They aren't on our token list, so they come in as `UNSUPPORTED_TOKEN` warnings. This comes
from reading Pawn's code and hasn't been tried in game.
A one-click "Import from Pawn" is GG-121, later.

### Grammar

  ```
  ( Pawn: v<N>: "<Name>": <Key>=<Value>, <Key>=<Value>, ... )
  ```

- Whitespace is free around every separator. The version must be `1`; a higher one is refused with
  `UNSUPPORTED_VERSION`.
- `Name` is any text without `"`. It is kept as the profile's `origin`.
- `Key` is `[A-Za-z0-9]+`. `Value` is a signed decimal, or `X`.
- Pairs are comma-separated. A trailing comma before `)` is accepted.
- Exporting writes keys in the order of the token table below, values with up to 3 decimals and
  trailing zeros trimmed, and `Class=` first.

### Special keys
- **`Class=`** is a class name or Pawn class id. Glass Gear keeps it as a check: if it doesn't match
  the target character's class, import warns (`CLASS_MISMATCH`). It still allows the import, because
  WoWSims writes friendly class names.
- **`Spec=`** is ignored on Forever, as Pawn does: there are no spec IDs here.
  The target spec is the one the player picks in Glass Gear.
- **`X`** means "never an upgrade for this stat or type". Pawn stores it as `-1000000`
  (as Pawn does). Glass Gear stores `X` as its own marker, never as a large negative number:
  - on a stat, an item with that stat gets the status `ineligible` with reason `IGNORED_STAT`;
  - on an `Is<Type>` token, items of that type are `ineligible` with reason `IGNORED_TYPE`.
- **Other values outside [-999.999, 999.999]** are refused (`VALUE_OUT_OF_RANGE`). The codec bound
  is in [SCHEMA.md](SCHEMA.md).

### Unknown keys
An unknown key is never silently dropped. It is reported as `UNSUPPORTED_TOKEN`, listed in the
import preview, and kept on the profile as `ignoredTokens`, so it round-trips on export.

### Normalisation
Pawn can rescale a total by the sum of positive weights (`NormalizationFactor`). Glass Gear does
not normalise: scores are raw Σ weight × stat. The upgrade percentage cancels any uniform scale,
and the absolute delta is labelled with the profile it came from.

### Validation errors
Each import returns one of these codes:
- `NOT_PAWN` (no header);
- `UNSUPPORTED_VERSION`;
- `NO_WEIGHTS` (no numeric pair, as mockup 05 shows);
- `BAD_PAIR` (with its position);
- `VALUE_OUT_OF_RANGE`;
- `TOO_MANY_TOKENS` (more than 40, the codec limit).

Warnings: `CLASS_MISMATCH` and `UNSUPPORTED_TOKEN`.

## Stat tokens and client stat keys

Glass Gear reads an item's stats with `C_Item.GetItemStats(link)`. It returns a table keyed by
global-string names such as `ITEM_MOD_STAMINA_SHORT`, and armor as `RESISTANCE0_NAME` (as the SimC
addon reads them on Forever). It never parses tooltip
text, which keeps it locale-independent.

**Measured on 1.60.1.70425** (Wanderful's probe log, `WanderfulProbe.lua` in the beta
SavedVariables; docs/FOREVER-PROBE.md P4), on wands and one mace:

- "Increases damage and healing done by magical spells by up to N" is **one** key,
  `ITEM_MOD_SPELL_POWER_SHORT`, which feeds both SpellDamage and Healing (items 11287, 11288).
- School damage has its own key: `ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT` (7001) and
  `ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT` (12984). Fire, Frost, Nature and Holy probably follow the same
  pattern but were not sampled, so they stay unscored (with their warning) until a probe sees them.
- Resistance comes back **twice**: `ITEM_MOD_FIRE_RESISTANCE_SHORT=3` and `RESISTANCE2_NAME=3` on
  the same item (279896). It counts once.
- Spirit is `ITEM_MOD_SPIRIT_SHORT`; DPS is `ITEM_MOD_DAMAGE_PER_SECOND_SHORT` (unrounded, 11.333…).
  No weapon-speed key comes back, although the tooltip shows "Speed 1.50".

On **1.60.1.70938** GlassGearProbe (GG-103) read one sample item per client stat type
(docs/FOREVER-PROBE.md P4):

- Fire, Nature, Frost and Holy follow the pattern: `ITEM_MOD_FIRE_DAMAGE_DONE_SHORT` (2231),
  `_NATURE_` (7386), `_FROST_` (4324), `_HOLY_` (253899).
- A healing item returns **both** `ITEM_MOD_SPELL_HEALING_DONE_SHORT` and
  `ITEM_MOD_SPELL_DAMAGE_DONE_SHORT`, the damage about a third of the healing (7049: 15 and 5).
- Mana per 5 is `ITEM_MOD_MANA_REGENERATION_SHORT` (10659); Pawn's `ITEM_MOD_POWER_REGEN0_SHORT`
  never appeared.
- Bonus armor has no key: `RESISTANCE0_NAME` is the total (3844: 358 = the tooltip's 238 + 120,
  both lines white).
- Hit, crit, haste, expertise, defense, dodge, parry and block come back as **ratings**
  (`ITEM_MOD_CRIT_RATING_SHORT=14` on 3854). See "Percent stats" below for how they're scored.
- A suffix link and its trimmed string read the same; the bare item lacks the suffix. Enchants are
  not in `GetItemStats` (two enchanted items read the same stripped).

Seen and still unmapped (no Pawn token, so `UNSUPPORTED_STAT`): attack power against beasts,
demons and undead, weapon and profession skills (`ITEM_MOD_DAGGERS_SHORT`,
`ITEM_MOD_HERBALISM_SHORT`, `ITEM_MOD_FISHING_SHORT`), `ITEM_MOD_SPELL_RESISTANCE_ALL_SCHOOLS_SHORT`
and `ITEM_MOD_PHYSICAL_DAMAGE_DONE_SHORT`.

### Percent stats (#97)

On Forever the tooltip shows hit, crit, haste, expertise, dodge, parry and block as a percent
("Improves your chance to get a critical strike by 1.0%"). A Pawn weight is per unit of what the
tooltip shows, and WoWSims Forever's Pawn EP export writes these weights per 1 % on purpose. So
Glass Gear divides each rating `GetItemStats` returns by its rating per 1 %
(`Stats.RATING_PER_PERCENT`), and the item's token is in percent. The labels say so ("Crit %").

Measured by matching the P4 reads (70938) to each item's tooltip. The rate is the same on items
from item level 29 to 70:

| Token | Rating per 1 % | Items (rating = tooltip) |
|---|---|---|
| HitRating | 10 | 4383 (3 = 0.3 %) |
| CritRating | 14 | 12639 and 3854 (14 = 1.0 %), 17142 (210 = 15.0 %) |
| HasteRating | 10 | 17142 (150 = 15.0 %) |
| ExpertiseRating | 10 | 2907 (6 = "Dodged or Parried by 0.6%") |
| DodgeRating | 12 | 7920 (12 = 1.0 %) |
| ParryRating | 15 | 12639 (15 = 1.0 %) |
| BlockRating | 5 | 4975 (5 = 1.0 %) |

Defense isn't converted: the tooltip shows its raw number (7946: 4 = "Increased Defense +4").

`Data/Stats.lua` implements these tables. A test fails if the token table and this doc disagree on
a token's status.

Status meanings:
- **supported**: it enters the score.
- **derived**: computed from another key.
- **reported-unsupported**: accepted on import and kept, never scored, and listed in the item's
  limitations as `TOKEN_NOT_SCORED`.

### Primary and secondary stats

| Pawn token | Client key (from `GetItemStats`) | Status |
|---|---|---|
| Strength | `ITEM_MOD_STRENGTH_SHORT` | supported |
| Agility | `ITEM_MOD_AGILITY_SHORT` | supported |
| Stamina | `ITEM_MOD_STAMINA_SHORT` | supported |
| Intellect | `ITEM_MOD_INTELLECT_SHORT` | supported |
| Spirit | `ITEM_MOD_SPIRIT_SHORT` | supported |
| Armor | `RESISTANCE0_NAME` (bonus armor included, measured 70938) | supported |
| HitRating | `ITEM_MOD_HIT_RATING_SHORT` | supported |
| CritRating | `ITEM_MOD_CRIT_RATING_SHORT` | supported |
| HasteRating | `ITEM_MOD_HASTE_RATING_SHORT` | supported (rare on Forever) |
| ExpertiseRating | `ITEM_MOD_EXPERTISE_RATING_SHORT` | supported |
| SpellPenetration | `ITEM_MOD_SPELL_PENETRATION_SHORT` | supported |
| Ap | `ITEM_MOD_ATTACK_POWER_SHORT` | supported |
| Rap | `ITEM_MOD_RANGED_ATTACK_POWER_SHORT` | supported |
| FeralAp | `ITEM_MOD_FERAL_ATTACK_POWER_SHORT` | supported |
| DefenseRating | `ITEM_MOD_DEFENSE_SKILL_RATING_SHORT` | supported |
| DodgeRating | `ITEM_MOD_DODGE_RATING_SHORT` | supported |
| ParryRating | `ITEM_MOD_PARRY_RATING_SHORT` | supported |
| BlockRating | `ITEM_MOD_BLOCK_RATING_SHORT` | supported |
| BlockValue | `ITEM_MOD_BLOCK_VALUE_SHORT` | supported |
| Hp5 | `ITEM_MOD_HEALTH_REGEN_SHORT` | supported |
| Mp5 | `ITEM_MOD_MANA_REGENERATION_SHORT` (measured 70938); Pawn's `ITEM_MOD_POWER_REGEN0_SHORT` also read, not seen | supported |
| SpellDamage | `ITEM_MOD_SPELL_POWER_SHORT` (damage and healing, measured 70425); `ITEM_MOD_SPELL_DAMAGE_DONE_SHORT` (on healing items, measured 70938) | supported |
| Healing | `ITEM_MOD_SPELL_POWER_SHORT` (with SpellDamage, measured 70425); `ITEM_MOD_SPELL_HEALING_DONE_SHORT` (measured 70938) | supported |
| Fire/Nature/Frost/Shadow/ArcaneResist | `RESISTANCE2_NAME` … `RESISTANCE6_NAME`; the twin `ITEM_MOD_FIRE_RESISTANCE_SHORT` … counts only when the first is absent (both measured 70425) | supported |
| Shadow/ArcaneSpellDamage | `ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT`, `ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT` (measured 70425) | supported |
| Fire/Nature/Frost/HolySpellDamage | `ITEM_MOD_FIRE_DAMAGE_DONE_SHORT`, `ITEM_MOD_NATURE_DAMAGE_DONE_SHORT`, `ITEM_MOD_FROST_DAMAGE_DONE_SHORT`, `ITEM_MOD_HOLY_DAMAGE_DONE_SHORT` (measured 70938) | supported |

### Weapon tokens

| Pawn token | Client key | Status |
|---|---|---|
| Dps | `ITEM_MOD_DAMAGE_PER_SECOND_SHORT` | supported |
| MeleeDps | derived from Dps on a melee weapon (WoWSims exports it, `individual_pawn_ep_exporter.tsx:97`) | derived |
| RangedDps | derived from Dps on a ranged weapon | derived |
| Speed, MinDamage, MaxDamage and the other Melee/Ranged/MainHand/OffHand/OneHand/TwoHand Dps/Min/Max/Speed variants, SpeedBaseline | not returned by `GetItemStats` (speed measured absent, 70425) | reported-unsupported (GG-103 measures what `C_TooltipInfo` offers) |

### Item-type tokens

| Pawn token | How it is read | Status |
|---|---|---|
| IsCloth, IsLeather, IsMail, IsPlate, IsShield | item class/subclass from `C_Item.GetItemInfoInstant` | supported: a number adds a flat amount, `X` makes the item ineligible |
| IsAxe, Is2HAxe, IsBow, IsCrossbow, IsDagger, IsFist, IsGun, IsMace, Is2HMace, IsPolearm, IsStaff, IsSword, Is2HSword, IsThrown, IsWand, IsRelic, IsOffHand, IsFrill | item class/subclass, and equip location for off-hand/frill | supported, same rule |

The `Is<Type>` tokens are honoured as **weights**: a number adds a flat amount to items of that
type, and `X` excludes the type. That is the profile's preference.

**Eligibility is separate:**
- **What the character can wear.** GG-118 decides this from class, level and the armor skill the
  character knows (Mail/Plate at 40 on Forever).
- **Per-spec armor rules** (GG-118, adr/0003): each spec has its own allowed armor types, editable
  per profile. A Holy Paladin may wear cloth while Protection may not.
- **Level.** GG-117's level window is applied separately.

Both GG-117 and GG-118 apply before scoring. An `IsPlate=5` weight never makes plate wearable
for a character who can't wear it.

### Not on Forever
These are accepted on import as `UNSUPPORTED_TOKEN`:
- Pawn tokens without the `PawnStatForever` flag: SpellHitRating,
  SpellCritRating, SpellHasteRating, MasteryRating, Versatility, ResilienceRating, ArmorPenetration,
  SpellPower, MetaSocketEffect and socket tokens;
- WoWSims-only names: `Mana`, `Health`, `Armor2`.

There are no sockets or gems on Forever (`PORTING-TBC-TO-FOREVER.md:2064`).

## WoWSims "Pawn EP" export

The exporter is WoWSims Forever's (`wowsims/forever`,
`ui/features/import-export/exporters/pawn_ep.ts`, read 2026-12-14).

- **Recognised by** the scale name `"<Spec> WoWSims Weights"`. It is imported through the Pawn
  parser and labelled `wowsims-pawn-ep`, with no warning of its own.
- **It carries** hit, crit, haste, expertise, the defences, school damage, healing and feral AP.
  Hit, crit, haste, expertise, dodge, parry and block are per 1 % (see "Percent stats").
- **What it leaves out:** zero weights, and stats it gives no Pawn name: school hit, weapon skill,
  Health, Mana, bonus armor, and **Hp5**. Hp5 is a Pawn token Glass Gear scores, but the
  exporter skips it, so a nonzero Hp5 weight in the sim doesn't come through. Set it by hand in
  `/gg profiles` if it matters. Any other absent stat is "not weighted", as in any Pawn string.
- Until #97, Glass Gear went by the TBC sim's exporter, which dropped hit, crit, haste, school
  damage and healing: it warned `WOWSIMS_DROPPED_STATS` and stored those tokens as `missing`. A
  profile imported then keeps its `missing` list until it's re-imported or those weights are set.

## WoWSims character JSON / WowSimsExporter

This is a character: `version`, `level`, `class`, `race`, `professions`, `talents` and gear
(`importers/individual_addon_importer.tsx:43-79`). It contains no weights.

- Import recognises it by its leading `{` and those keys.
- It is refused with reason `CHARACTER_EXPORT_NOT_WEIGHTS`.
- The message says to load it into WoWSims, run stat weights, and export "Pawn EP".

## SimulationCraft addon profile

A `/simc` profile starts with `<class>="Name"`, then `level=`, `race=`, `spec=`, `talents=`, and
gear lines `slot=,id=…`. On Forever it has some differences:
- `spec=unknown`;
- talents come from `C_Traits`, with an extra `legacy_talents=` line;
- `forever/` adds stats and pet lines.

The profile requires "SimulationCraft 1000-01 or newer". There is no local
simc that understands Forever profiles.

Import recognises a `/simc` profile by a class line plus `spec=` and `talents=`, and refuses it
with `CHARACTER_EXPORT_NOT_WEIGHTS`. Getting weights from it means running simc outside the game
with `calculate_scale_factors=1` on a Forever-capable build, then importing simc's Pawn string.
That string is an ordinary Pawn v1 string; it imports today as `imported-pawn`, and GG-502 labels
it `sim-result`. Orchestrating the run is future work for AltStable Companion (ASC-001).

## Upgrade percentage (summary)

The full definition is [adr/0003](adr/0003-upgrade-metric.md):

```
pct = (candidateScore − baselineScore) / baselineScore
```

This is computed over the slots the best legal configuration affects. The denominator is the score
of the item(s) the candidate replaces for that character and spec, as in Pawn.
It is not the character's total.

- `delta` is always returned with it.
- It counts as an upgrade from 0.5% by default (as Pawn).
- An empty slot has no percentage and reason `EMPTY_SLOT`.
- The result is labelled an **item-score estimate**, never a DPS or healing percentage.
- Results from different characters are never ranked against each other by percentage.
