# Changelog

## v0.1.0-alpha5

- **No more "C stack overflow" at login** beside an addon that reads each new item through a hidden
  tooltip, LootReserve for one. Glass Gear scored those tooltips too, and each one started its bag
  scan again inside the first (#106).

## v0.1.0-alpha4

- **Hit and crit items are no longer overrated.** Items report hit, crit, haste, expertise, dodge,
  parry and block as rating points (14 for 1 % crit), while the weights from Pawn and WoWSims are
  per 1 %, as the tooltip shows them. Glass Gear multiplied the two, so an item with 1 % crit scored
  14 times its crit weight. It now converts the item to percent first, and those stats are labelled
  "Hit %", "Crit %" and so on. Weights you imported from Pawn or WoWSims were already per 1 % and
  need nothing. **If you typed weights by hand** for one of these stats, meaning per rating point,
  multiply them to keep the same result: hit, haste and expertise × 10, crit × 14, dodge × 12,
  parry × 15, block × 5.
- **WoWSims Forever weights import in full.** Its "Pawn EP" export carries hit, crit, haste and
  school damage, so the warning that they were left out is gone. If you imported WoWSims weights
  before, import them again so those stats stop showing as missing. WoWSims doesn't export health
  per 5 seconds: set it by hand in `/gg profiles` if your spec weighs it.
- **On-use trinkets count.** A "Use:" effect that gives a stat now counts as its average over the
  cooldown: Frozen Heart of the Mountain's +29 shadow damage for 15 sec every 5 min counts as
  about 1.5. The tooltip says it's an average, and the comparison window shows it on its own
  "Use: … (average)" row. The data comes from WoWSims Forever. Procs and effects that aren't a
  stat still aren't scored. Shatter protection still keeps an item whose effect is only estimated,
  or that only loses to another item's estimate.
- **Eye of the Beast counts for casters.** The game doesn't report its spell crit and spell hit as
  stats, so it scored 0 and any other trinket showed as an upgrade over it.
- **Tooltip notes say which spec they're about.** "The replaced item has an effect that isn't
  scored" could concern only Holy and look like it was about your current spec. A note that doesn't
  apply to every spec shown now names the ones it does: "... (Discipline, Holy)".

## v0.1.0-alpha3

- **Alt upgrades work again after the 2026-11-20 server hotfix.** WoW Forever no longer tells
  addons which realm you're on, and Glass Gear read that as "another realm": an item that could be
  mailed to one of your alts got no amber arrow and no protection. Glass Gear now goes by faction
  and ruleset (PvE, PvP, Roleplay, Hardcore), like AltStable. It needs **AltStable v1.11.0** or
  newer for the rulesets. With an older AltStable, Glass Gear can't tell whether an item can be
  mailed to an alt, so it leaves that alt out of the tooltip and the bag arrows, and Shatter
  protection keeps the item to be safe.
- Mail between two realms of the same ruleset hasn't been tested yet, so Glass Gear assumes it
  works.

## v0.1.0-alpha2

- **Fire, Frost, Nature and Holy spell damage count**: items with "+N Fire Spell Damage" and the
  like now score for the specs that weigh them, measured in game (they were left out, with a
  warning, until then).
- **A shorter tooltip**: your current spec, then one line for the others ("+ 2 other specs (hold
  Ctrl)") that names the best upgrade among them. Hold the reveal key to see them all. "All my
  specs" in the settings shows them all the time. The "default weights" tag is gone from the
  tooltip; `/gg` and the profiles window still say which specs use them.
- **Equipment sets named after a spec**: a set called "Shadow" (or "Holy", any case) is that spec's
  gear, no `/gg set` needed. A set you map with `/gg set`, or one the client assigned to the spec,
  still comes first.
- **The Glass look with Glass UI**: with Glass UI loaded, Glass Gear's windows follow its look
  (Pearl glass, Glass UI's tint and accent), and Glass UI's settings show Glass Gear's state. Prefer
  the WoW Forever look? Pick it under Appearance in Glass Gear's settings and `/reload`.

## v0.1.0

The first public build, an alpha: everything here works in the addon's own tests, and the in-game
pass is under way.

- **Tooltip rows for every spec**: your current spec first, then the others, each with its change
  in item score, "no upgrade" or "no weights". All specs, the current one, or a selection.
- **Bag and loot arrows**: green for a current-spec upgrade; amber for an unbound item another of
  your specs or alts would use better. Hold Ctrl (or Alt, or none) to see your other specs'
  upgrades. On Blizzard's bags, the loot window, group loot rolls, Bagnon and Baganator.
- **Each spec against its own gear**: an equipment set you pick (`/gg set`), the gear it wore last
  time you played it, or what you wear now (said on the tooltip).
- **Rules that follow the game**: class weapons and armor, per-spec armor, required levels with an
  optional look-ahead, rings and trinkets, two-handers against main hand and off-hand, unique items,
  and no arrow when you already own better.
- **Weight profiles**: up to four per spec, imported from Pawn strings (Pawn's own Export, WoWSims
  "Pawn EP"), editable and exportable (`/gg profiles`).
- **Detailed comparison** (`/gg compare`): stat by stat, what the item replaces, which profile scored
  it.
- **Alts with AltStable**: tick an alt's specs on the Characters page (`/gg characters`); an unbound
  item it would use better shows on the tooltip and as an amber arrow (same realm and faction). This
  WoW account's alts for now.
- **Disenchant protection** for Shatter, ready on Glass Gear's side; it works once Shatter adds its
  part.
- **Settings page** (`/gg options`), **status** (`/gg`), and a runtime cost report (`/gg stats`).
- **Ready for translation**: English only for now.

Not in this build: Glass Gear's own default weights (import yours), the Glass look, weight sync
between your accounts, and automatic spec detection (map your talent group with `/gg spec`).
