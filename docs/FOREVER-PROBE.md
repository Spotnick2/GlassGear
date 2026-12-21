# Forever probes: queued in-game checks

The game is offline until **2026-11-04**. Glass Gear itself has measured nothing yet, but other
addons' probes already answer part of these checks on earlier builds:
[see the sweep](#already-measured-by-other-addons-sweep-of-2026-11-02). Each check says what it
needs to find out, and records the result here with the build once it is run.

- **How:** one ForeverProbe module, `Tools/GlassGearProbe` (`/fp gg`), with one `Probe:Steps`
  procedure per check. This follows `References/Docs/PROBES.md` and
  `ForeverProbe/docs/GUIDE.md` §3 (steps) and §4 (facts). Deploy with
  `pwsh Tools/deploy.ps1 -Probe`: ForeverProbe's own `deploy.ps1 -Module` checks, lints and copies
  the module, and stamps the copied TOC with `## X-FP-Commit`.
- **Reading results:** after the owner's `/reload`, read `GlassGearProbe.lua` and
  `ForeverProbe.lua` (`steps.records`) from SavedVariables. Never ask for a paste.
- **Screenshots:** take them freely for anything visual, then remove them with
  `ForeverProbe/Tools/screenshots.ps1 -Module GlassGearProbe -Remove`.
- **Before measuring:** check `PORTING-TBC-TO-FOREVER.md`, the newest dump and `/fp facts`.
  Per-client measurements are facts (`ForeverProbe:DefineFact`). Anything that depends on the
  character or its gear is a log line.
- **The module:** `Tools/GlassGearProbe`, born with P4 (GG-103). Deploy it alone with
  `pwsh Tools/deploy.ps1 -ProbeOnly` (Glass Gear's deployed copy untouched). `tests/test_probe.lua`
  runs it on the real host, locally only (CI skips it: ForeverProbe is private).

| # | Check | Backlog | Procedure | Status |
|---|---|---|---|---|
| P1 | Load and `/gg diag` | GG-001, GG-004 | `/fp steps gg load` | narrowed |
| P2 | Spec group and talent-tree points | GG-101 | `gg spec` | narrowed |
| P3 | Loot window and group roll frames | GG-102 | `gg loot` | narrowed |
| P4 | `GetItemStats` on suffix/enchanted links; item-data timing | GG-103 | `/fp steps gg stats` | measured 70938 (2026-11-17) |
| P5 | Transfer rules | GG-116 | `gg transfer` | narrowed |
| P6 | Tooltip post-call on bag, loot and link tooltips | GG-107, GG-111 | `gg tips` | narrowed |
| P7 | Modifier state and keyboard focus | GG-110 | `gg reveal` | narrowed |
| P8 | `C_Item.IsBound` / `GetItemGUID` on bag `ItemLocation`s | GG-109, GG-301, SH-002 | `gg bind` | narrowed |
| P9 | Armor proficiency known at runtime | GG-118 | `gg armor` | narrowed |
| P10 | `setID` from `C_Item.GetItemInfo`; item-set data source | GG-119 | `gg sets` | queued |
| P11 | Required level and level window inputs | GG-117 | part of `gg armor` | narrowed |
| P12 | Bag and loot marker hooks and look | GG-109, GG-110, GG-111 | `gg marks` | narrowed |
| P13 | Settings page | GG-112 | `gg options` | narrowed |
| P14 | Equipment sets and per-spec capture | GG-108 | `gg sets2` | queued |
| P15 | Profiles window | GG-105 | `gg profiles` | queued |
| P16 | Comparison window | GG-113 | `gg compare` | queued |
| P17 | Characters page and AltStable roster | GG-201, GG-204 | `gg characters` | queued |
| P18 | Bagnon markers | GG-401 | `gg bagnon` | queued |
| P19 | Runtime cost in the client | GG-402 | `gg perf` | queued |
| P20 | Baganator markers | GG-401 | `gg baganator` | queued |

Status "narrowed": part of the check is already measured elsewhere (sweep below); what remains is
its open questions.

## Already measured by other addons (sweep of 2026-11-02)

Other repos' probes, the porting guide and the beta probe logs
(`_classic_beta_\WTF\Account\50284074#1|#12\SavedVariables\*Probe.lua`, called SV1 / SV12
below) already answer part of the checks. Each fact names the build it was measured on. It holds on
a later build with the same Interface, unless that build's API diff changed what it measures; an
Interface bump re-runs P1 to P11 (`AGENTS.md`, "At an Interface bump").
ForeverProbe's cached `facts` table holds nothing on these topics. Shatter and GlassPearls measured
none of them (their rows read "not measured").

| Check | Already measured | Build | Source |
|---|---|---|---|
| P1 | A brand-new addon folder needs only `/reload` (owner); scriptErrors is off by default and error delivery stops after 100 per session; SavedVariables load after a full exit since 70009 (never test persistence with `/reload`) | 70009 / owner 2026-10-09 | `PORTING-TBC-TO-FOREVER.md:430-434`, `:142-180`, `:2276-2286` |
| P2 | `GetNumSpecGroups()` = 1, `GetActiveSpecGroup()` = 1 without dual spec | 70245, 70450 | `AltStableSync/docs/forever-api-notes.md:46`, `:173` |
| P2 | **One trait tree per class, no subtrees**; the three Vanilla trees are posX clusters (1020-2820 / 5020-6820 / 9080-10880). Priest: config 88388, tree 1114, currency 3820, 54 nodes. All at 0 points, so a per-tree split by currency is unproven | 70009 | `GlassRaidFrames/docs/FOREVER-PROBE.md:269-295`, `GlassRaidFrames/Role.lua:13-21` |
| P2 | `ACTIVE_TALENT_GROUP_CHANGED` (1, 0) at login; (1, 1) mid-session with `PLAYER_TALENT_UPDATE` and `PLAYER_SPECIALIZATION_CHANGED`; `TRAIT_CONFIG_UPDATED` | **70532** (raw log) | SV1 `RaidProbe.lua:1307`, `:1519`, `:1622-1624` |
| P3 | Loot rows are children of `LootFrame.ScrollBox.ScrollTarget`, reached with `hooksecurefunc(ScrollBox, "Update")`; loot in combat (first of the session, after a fresh `/reload`) styled every row, 0 blocked | 70450 | `GlassUI/docs/FOREVER-PROBE.md:62`, `:99-105` |
| P4 | Stat keys (see FORMATS.md): `ITEM_MOD_SPELL_POWER_SHORT`, `ITEM_MOD_SHADOW/ARCANE_DAMAGE_DONE_SHORT`, resistance under two names, no speed key | 70425 | SV1 `WanderfulProbe.lua:27`, `:46`, `:77`, `:94`, `:156` |
| P4 | Cache miss: `GetItemInfo` / `GetItemStats` return nothing. Cold IDs load with `ITEM_DATA_LOAD_RESULT success=true` in the same 0.1 s tick; an invalid ID fails 0.4 s later | 70374, 70425 | `AltStable/docs/forever-api-notes.md:1057-1075`; SV1 `WanderfulProbe.lua:37-39` |
| P4 | A random suffix is a bonus ID (205 links); `GetItemStats` on such a link not measured | beta, 2026-10 | `AltStable/Scanner.lua:96-101` |
| P4 | One item per stat type: Fire/Nature/Frost/Holy damage have their own `ITEM_MOD_<SCHOOL>_DAMAGE_DONE_SHORT`; healing items return `SPELL_HEALING_DONE` and `SPELL_DAMAGE_DONE` (15 / 5); mp5 is `MANA_REGENERATION`; bonus armor is inside `RESISTANCE0_NAME`; ratings for hit, crit, haste, expertise and the defences; suffix full = trimmed, bare lacks the suffix; enchants not in `GetItemStats`; 40 cold IDs loaded in 3-16 ms | **70938** | GlassGearProbe run #366 (P4 below) |
| P5 | Mail to the other faction fails ("Target is unfriendly."); soulbound items can't be mailed; mail to the other WoW account's character works like an alt (item not recorded); bind types 0/1/2 seen; a "Binds to Account" item exists | 70374, 70450, 70425, 70291 | `GlassMail/docs/FOREVER-PROBE.md:52`, `:54`; SV1 `MailProbe.lua:3009`; SV1 `WanderfulProbe.lua:25`; SV12 `ApothecaProbe.lua:22402` |
| P6 | `HookScript("OnTooltipSetItem")` throws; the Item post-call fired for `SetHyperlink`; `C_TooltipInfo` data carries `guid`, `id`, `lines` | 69913, 70291 | `AltStable/docs/forever-api-notes.md:1194-1216` |
| P7 | An Alt-held overlay (event plus OnUpdate) appeared and cleared | 70450 | `NodeRadar/docs/FOREVER-PROBE.md:568-579` |
| P8 | `GetContainerItemInfo().isBound`: true for soulbound items, false for cloth | 70374 | SV1 `AltStableProbe.lua:32-36` |
| P9 | Armor skills are skill lines (Cloth 415, Leather 414, header 8) via `C_SkillInfo`; a passive "Armor Proficiency" spell 1293712 | ~70334 | SV12 `ApothecaProbe.lua:31118`, `:31173-31174` |
| P11 | `GetItemInfo` 5th return = the tooltip's "Requires Level" (6 items); 0 or 1 when the tooltip has none | 70425 | SV1 `WanderfulProbe.lua:25`, `:60`, `:92` |
| P12 | GlassUI hooks `UpdateItems` on `ContainerFrame1..7` and `ContainerFrameCombinedBags`: 4 windows, 34 slots, child frames per button; bags used in combat with the taint log on, nothing blocked | 70450 | `GlassUI/docs/FOREVER-PROBE.md:209-213`, `GlassUI/docs/BAGS.md:127` |
| P13 | A canvas page created shown is blank on its first visit (hide at creation, build on first show); all 14 templates present, a missing one returns a bare frame; scroll frames work | 70205, 70009 | `PORTING-TBC-TO-FOREVER.md:1953-1960`; `Priestly/docs/FOREVER-PROBE.md:234-250`, `:315-319` |

**What this changed in Glass Gear** (same PR): resistance's twin key is counted once and Shadow
and Arcane damage are scored; the four unsampled schools keep their "not scored" warning (FORMATS.md); bag hooks cover the `ContainerFrame1..N` globals too; the atlas
check prefers `C_Texture.GetAtlasExists` (porting guide :1609); no restart for a new folder.

**Still to measure:** P2 after buying dual spec, and whether points per tree can be read;
P3 the slot and roll APIs; P4 healing-only, mp5, hit/crit, suffix and enchanted links, trimmed
strings; P5 other realm, account-bound items between accounts; P6 every surface but
`SetHyperlink`, the TooltipData fields, `RefreshData`, the owner; P7 left/right Ctrl, focus while
typing; P8 `IsBound`, `GetItemGUID`, `DoesItemExist`; P9 mail/plate at 40 and `IsSpellKnown`; P10
everything; P12 the atlas and the replacement addons; P13 `OpenToCategory` and this page.

---

## P1: The addon loads cleanly and `/gg diag` reports

- **Question.** Does Glass Gear load without Lua errors? Does `/gg diag` show the running build,
  `API_VERSION`, the current spec mapping, the dependencies detected (AltStable, GlassUI, LibGlass
  MINOR) and the capabilities reported as unavailable?
- **Why.** M0 claims a loadable scaffold. Only the client proves it.
- **Steps**
  1. `/console scriptErrors 1`, then `/reload` (a new addon folder needs no restart: porting guide :2276-2286).
  2. `run`: call the diag function and log its lines.
  3. `ask`: "Open `/bugsy`, This session: any error from Glass Gear?"
  4. `screenshot` of `/gg diag`.
  5. Repeat with AltStable disabled and with GlassUI disabled: the capabilities must show as
     unavailable, with no errors.

## P2: Spec group and talent-tree points (GG-101)

- **Question.** Can the current spec be inferred? The candidate path, verified only in Blizzard's
  UI source, is `C_SpecializationInfo.GetActiveSpecGroup()` →
  `GetCombatConfigIDForSpecGroup(group)` → `C_Traits.GetGroupCurrencyInfo(configID, groupIDs)` →
  points spent per tree (`Blizzard_ClassTalentsFrame.lua:112`, `:124`, `:132`). Questions:
  - Are the tree group IDs stable per class?
  - Does `ACTIVE_TALENT_GROUP_CHANGED` or `TRAIT_CONFIG_UPDATED` fire on respec?
  - Is a talent preview distinguishable from committed talents?
  - What do `GetNumSpecGroups()` and `GetActiveSpecGroup()` return after buying dual spec? Today
    they are `1` and `1`: `AltStableSync/docs/forever-api-notes.md:46`.
- **Why.** Automatic current-spec detection. Until this is measured, manual mapping is the only
  source ([adr/0002](adr/0002-spec-model.md)).
- **Steps**
  1. `auto run`: log the group, config ID, tree group IDs and spent points.
  2. Ask the owner to spend one point in a different tree without committing, then log again:
     does preview change the result?
  3. Commit, using the `event = "TRAIT_CONFIG_UPDATED"` step, then log.
  4. If dual spec is available: swap specs (`event = "ACTIVE_TALENT_GROUP_CHANGED"`), then log.
  5. Try a tie and an unspent character: the result must be "unknown".
- **Fact candidates.** Tree group IDs per class (inputs: class).

## P3: Loot window and group roll frames (GG-102)

- **From the source (wow-ui-source `forever`, 1.60.1.70532).** Forever (Camelot) loads the
  Mainline loot UI (`Blizzard_UIPanels_Game.toc:127-130`):
  - `LootFrame` is a ScrollBox of pooled elements (`Mainline/LootFrame.lua:74-96`); an item element
    has `GetSlotIndex()` (`:433`) and the icon button `.Item`; Blizzard's `Init` runs on open and on
    `LOOT_SLOT_CHANGED` (`:186-194`). GG-111 hooks `ScrollUtil.AddInitializedFrameCallback`
    (`ScrollUtil.lua:21`), which fires after Blizzard's initializer (`ScrollBoxListView.lua:397-409`).
  - Group rolls: `GroupLootFrame1..4` (`Mainline/GroupLootFrame.xml:641-644`) with `rollID` and the
    `.IconFrame` button, set up on `OnShow` (`GroupLootFrame.lua:371`). The gamepad roll list
    (`GamepadGroupLootRollFrameMixin`) is a different ScrollBox and is not covered.
- **Question.**
  - Is that what the client runs: does `/gg` report "loot window, 4 roll frames"?
  - Do the loot elements get created in combat (mob loot with adds up)?
  - Is `bindType` from `C_Item.GetItemInfo` available on loot links when the window opens?
- **Why.** Loot-surface markers (GG-111) and the reveal surface list (P7).
- **Steps**
  1. Loot a mob (`event = "LOOT_OPENED"`), then `run`: walk `LootFrame` children and log their
     names, types and `GetLootSlotLink(i)`.
  2. `screenshot`.
  3. In a group, at a roll: `event = "START_LOOT_ROLL"`, then log the roll frame names and
     `GetLootRollItemLink`.
  4. `screenshot`.
- **Check first.** Use the wow-ui-source `forever` branch to find the loot templates before writing
  the probe.

## P4: `GetItemStats` on real links, and item-data timing (GG-103)

- **Question.**
  - Which keys does `C_Item.GetItemStats` return for spell damage, healing, mana per 5, school
    damage and weapon speed? [FORMATS.md](FORMATS.md) lists them as "expected".
  - Is a school-specific bonus ("+20 Shadow Spell Damage") returned at all? If not, what in
    `C_TooltipInfo` carries it? An omitted bonus is scored as missing with no warning (GG-103).
  - Does a random-suffix link return the suffix stats? On Forever the suffix is a **bonus ID**
    (`item:14094::::::::10:1482:::1:12745`, AltStable's measurement), not link field 7.
  - Do `GetItemStats` and `GetItemInfo` read the **trimmed** string baselines store
    (`item:14094::::::::::::1:12745`: level and spec blanked, crafter dropped) the same as the full
    link? Alt baselines from AltStable come only in that form (AS-003).
  - Does an enchanted link include the enchant? SimC's Forever code says it doesn't.
  - On an item with bonus armor (a green armor line on top of its base armor), is the bonus in
    `RESISTANCE0_NAME`, under a key of its own, or missing? Only `RESISTANCE0_NAME` maps to Armor,
    so a separate key arrives as `UNSUPPORTED_STAT`.
  - How long after `C_Item.RequestLoadItemDataByID` does `ITEM_DATA_LOAD_RESULT` or
    `GET_ITEM_INFO_RECEIVED` fire for an uncached item?
  - Does `GetItemStats` then return data? It returns nothing on a miss:
    `AltStable/docs/forever-api-notes.md:1070`.
- **Why.** The score inputs and the pending state. A wrong key silently zeroes a stat.
- **What the client tables say (wago.tools ItemSparse 70532).** On Forever these are item stats
  (`StatModifier_bonusStat_N`), not equip spells: no item carries an "Increase Fire Dam" spell any
  more. The types seen: 41 healing, 42 spell damage, 43 mp5, 45 spell power, 46 hp5, 47 spell
  penetration, 48 block value, 50 bonus armor (Green Iron Hauberk 3844, Ironforge Breastplate 6731),
  51-56 resistances, 84-89 school damage (85 fire, 86 nature, 87 frost, 88 shadow, 89 arcane; 84 is
  likely holy), and slaying, weapon and profession skills (124-136, 90-92, 112-117). The probe
  carries one or two items per type, so the keys don't depend on what the owner carries.
- **Steps** (`/fp steps gg stats`)
  1. `auto`: request the samples and the suffix item, timed to `ITEM_DATA_LOAD_RESULT` and
     `GET_ITEM_INFO_RECEIVED` (cached or not at request).
  2. `wait` (20 s): every sample and the suffix item answer `GetItemInfo` and `GetItemStats`.
  3. `auto`: each sample's keys, the ones Glass Gear's own `Data/Stats.lua` can't map
     (`UNSUPPORTED_STAT`), and the tooltip's armor lines with their colour for bonus armor;
     a `SUMMARY` line gives the keys per stat type.
  4. `auto`: the suffix item (`item:14094`, bonus 12745) as its full link, the trimmed baseline
     string and the bare item: `same`, `differ`, or `unreadable` when a form gave no stats (a failed
     read is never counted as agreement).
  5. `auto`: everything worn and carried: keys, and whether the enchant-stripped and trimmed strings
     Glass Gear reads give the same stats (or can't be read). An enchant ID of 0 is no enchant.
  6. `run`: scan again after putting on an enchanted item, when step 5 counted none.
  7. `/reload`, to save.
- **Fact candidates.** The key per Pawn token (inputs: none). The suffix behaviour. Where bonus
  armor goes.
- **Result (1.60.1.70938, 2026-11-17, run #366, the owner's priest).** Every step done; all 43
  samples and the suffix item loaded.
  - **School damage:** `ITEM_MOD_FIRE_DAMAGE_DONE_SHORT` (2231 Inferno Robe, 23), `_NATURE_` (7386,
    9), `_FROST_` (4324, 7), `_SHADOW_` (4323, 7), `_ARCANE_` (11263, 9), `_HOLY_` (253899 Shining
    Boots, 6: type 84 is Holy). All six now map (Data/Stats.lua).
  - **Healing and damage:** type 41 (7049 Truefaith Gloves) and type 42 (2943 Eye of Paleth) both
    return `ITEM_MOD_SPELL_HEALING_DONE_SHORT` and `ITEM_MOD_SPELL_DAMAGE_DONE_SHORT` (15 / 5,
    13 / 4). Type 45 (1449) is `ITEM_MOD_SPELL_POWER_SHORT=5`, damage and healing.
  - **Mana per 5:** `ITEM_MOD_MANA_REGENERATION_SHORT=6` (10659). Hp5: `ITEM_MOD_HEALTH_REGEN_SHORT`.
  - **Bonus armor:** no key of its own. `RESISTANCE0_NAME` is the total: 3844 reads 358, its
    tooltip `238 Armor` and `+120 Armor`; 6731 reads 198 = 168 + 30. Both lines are white
    (1, 1, 1), so colour can't tell them apart.
  - **Ratings:** `ITEM_MOD_HIT_RATING_SHORT=3` (4383), `CRIT_RATING=14` (3854),
    `CRIT_RATING=14 PARRY_RATING=15` (12639), `CRIT_RATING=210 HASTE_RATING=150` (17142),
    `EXPERTISE_RATING=6` (2907), `DEFENSE_SKILL_RATING=4` (7946), `DODGE_RATING=12` (7920),
    `BLOCK_RATING=5` (4975). The rating-per-percent conversion is not measured here.
  - **Unmapped keys seen:** `ITEM_MOD_ATTACK_POWER_VS_BEAST/DEMON/UNDEAD_SHORT`,
    `ITEM_MOD_DAGGERS_SHORT`, `ITEM_MOD_TWOHANDED_AXES_SHORT`, `ITEM_MOD_HERBALISM_SHORT`,
    `ITEM_MOD_FISHING_SHORT`, `ITEM_MOD_SPELL_RESISTANCE_ALL_SCHOOLS_SHORT` (12252, with no
    per-school keys beside it), `ITEM_MOD_PHYSICAL_DAMAGE_DONE_SHORT` (21189). They stay
    `UNSUPPORTED_STAT`.
  - **Suffix:** `item:14094::::::::10:1482:::1:12745` and the trimmed string both give Int 1, SP 1,
    Sta 1, armor 21; the bare `item:14094` only armor 21.
  - **Worn and carried (43 items; 2 enchanted, enchants 41 and 66; one bonus-ID item):** the
    enchant-stripped and trimmed strings read the same as the full link for every item, none
    unreadable: enchants are not in `GetItemStats`. Non-gear items return an empty table, not nil.
  - **Timing:** 3 IDs cached at request fired `ITEM_DATA_LOAD_RESULT` at +0 ms; the 40 cold ones
    within 3-16 ms, every one `ITEM_DATA_LOAD_RESULT success=true`, 20 of them also
    `GET_ITEM_INFO_RECEIVED`. The wait step passed on its first check.

## P5: Transfer rules (GG-116)

- **Question.**
  - Can an unbound BoE be mailed to a same-realm character of the **other faction**?
  - Can it be mailed to another realm? Since the 2026-11-20 hotfix the client hides the realm (#88),
    so the rule compares rulesets: can it go to an alt on **another realm of the same ruleset**
    (the owner has PvE characters on Realm 1 and Realm 7), and is it refused across rulesets?
  - Do connected realms exist?
  - Which bind types occur: `C_Item.GetItemInfo` `bindType`, `Enum.ItemBind`?
  - Does any account-bound item exist? If so, does it move between the owner's two WoW accounts
    on the same Battle.net account?
  - What do `C_Item.IsItemBindToAccount` and `IsItemBindToAccountUntilEquip` return for ordinary BoE items?
- **Why.** Transfer eligibility is tri-state and stays `unknown` until measured
  ([PRD.md](PRD.md); [ECOSYSTEM-FINDINGS.md](ECOSYSTEM-FINDINGS.md) "Item transfer"). Synced data is
  not proof that an item can be transferred.
- **Steps.** Everything is owner actions with `ask` steps and screenshots. The probe never sends
  mail itself.
  1. Address a mail to an other-faction alt and attach a cheap BoE: was it refused? Take a screenshot.
  2. Address one to an alt on another realm of the same ruleset, then to one on another ruleset.
  3. `run`: log the bind values for a sample of bag items.

## P6: Tooltip post-call coverage (GG-107, GG-111)

- **Question.** Does `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, …)` fire
  for bag items, loot slots, roll frames, chat links (`ItemRefTooltip`), the character sheet and
  comparison tooltips?
  - Is the owner a bag button with `GetBagID` and `GetID` (the `GlassPearls/Pearls/JunkSpot.lua:72-78`
    model)?
  - Does `RefreshData` rebuild an open tooltip when a modifier changes (the `Shatter/Tooltip.lua:127-138`
    model), and when `EvaluationReady` arrives for a pending item (GG-107)?
  - Which `TooltipData` fields arrive per surface: `guid` (bags, equipped; `C_Item.GetItemLinkByGUID`
    keeps the suffix?), `hyperlink` (loot, vendor, chat links)? GG-107 falls back to
    `tooltip:GetItem()` when neither is set.
  - Comparison tooltips are named `ShoppingTooltip1/2` (`GameTooltip.xml:239`) and get no rows: is
    that the name on Forever?
- **Why.** Where the spec rows appear, and whether rows can identify the bag instance.
- **Steps.** `run` installs a logging post-call. For each surface, the owner hovers it
  (`ask`: "rows shown?") and a screenshot is taken.

## P7: Modifier state and keyboard focus (GG-110)

- **Question.**
  - Does `MODIFIER_STATE_CHANGED` fire for left and right Ctrl, and for Alt, with bags open, in
    combat, and while an edit box (chat) has focus?
  - Does `GetCurrentKeyBoardFocus()` return the chat edit box while typing?
  - Does Ctrl-click on a bag item still open the dressing room with Glass Gear loaded?
- **Why.** The reveal state machine is computed from the modifier state and the focus state.
- **Steps**
  1. `run` starts a logger for the event and a 0.1 s focus sampler, active while bags are open.
  2. The owner presses and releases Ctrl, then the right Ctrl.
  3. The owner opens chat, holds Ctrl, closes chat, releases Ctrl. The state must clear.
  4. The same in combat, at a training dummy.
  5. `ask`: "Ctrl-click opened the dressing room?"

## P8: Bind state and GUID on bag `ItemLocation`s (GG-109, GG-301, SH-002)

- **Question.**
  - Does `C_Item.IsBound(ItemLocation:CreateFromBagAndSlot(b, s))` match the tooltip's
    "Soulbound" line, before and after equipping a BoE? `ItemLocation` is a Lua object:
    `Blizzard_ObjectAPI/Mainline/ItemLocation.lua:9`, dump line 31333.
  - Does `C_Item.GetItemGUID` stay the same across a drag to another slot, a bag sort and a `/reload`?
    ShatterProbe's `guid` procedure measures the same thing; reuse its result if it has run.
- **Why.** BoE → soulbound re-evaluation, and the override's `{guid, token}`.
- **Steps**
  1. `run` logs `IsBound` and the GUID for a chosen slot.
  2. The owner equips and unequips the BoE, then logs again.
  3. The owner drags the item, then logs.
  4. `reload`, then log.

## P9: Armor proficiency known at runtime (GG-118)

- **Question.**
  - Which call reports that the character can wear Mail, Plate or Shield?
  - Are proficiency spells learned at level 40 (from a trainer) visible to the call before and
    after training?
  - Does `SKILL_LINES_CHANGED` or `SPELLS_CHANGED` fire on training?
- **Candidates**, all present in the 70532 dump. None is measured.
  - `C_SpellBook.IsSpellKnown(spellID)` (line 3634) or `IsPlayerSpell` (20014) with the
    proficiency spells from `forever-skilllineability`:

    | Armor | Spell | Skill line |
    |---|---|---|
    | Plate Mail | 750 | 293 |
    | Mail | 8737 | 413 |
    | Leather | 9077 | 414 |
    | Cloth | 9078 | 415 |
    | Shield | 9116 | 433 |

  - `C_SkillInfo.GetSkillLineInfoByID(413)` (3417), or walking `C_SkillInfo.GetNumSkillLines`
    (3414) and `GetSkillLineInfo` (3416).
  - `C_SpellBook.GetSkillLineIndexByID` (3600).
- **Why.** The hard class gate by class, level and **known** skill (per-spec armor rules apply on top). A
  level-39 warrior must not see plate as an upgrade. A level-40 warrior who hasn't trained it is
  `LATER_LEVEL`-like ("needs training").
- **Steps**
  1. `run` on a pre-40 hunter or warrior: log every candidate for spells 750, 8737 and 9116, and
     skill lines 293, 413 and 433.
  2. Repeat on a character that trained the skill.
  3. If possible, train during the probe (`event = "SKILL_LINES_CHANGED"`), then log again.
- **Fact candidates.** None: this is per character, so the results are log lines.

## P10: Item sets (GG-119)

- **Question.**
  - Does `C_Item.GetItemInfo` return `setID` (16th return, dump line 2243) for set pieces on Forever?
  - Does `C_Item.GetItemSetInfo(setID)` (2262) return the name?
  - Does `C_LootJournal.GetItemSetItems(setID)` (2497) work on Forever?
  - Do these agree with the `ItemSet` column in `forever-itemsparse` (column 78)?
- **Table status.** `ItemSet` and `ItemSetSpell` are in `References/Forever/db` at 1.60.1.70753
  (fetched 2026-11-03 with the `wago-tools` skill). `Tools/gen_item_sets.py` generates
  `Data/ItemSets.lua`: 545 sets, 544 with bonus thresholds; no spec- or trait-specific bonus rows.
  Offline cross-check: every one of the 155 sets that `forever-itemsparse` (70532, column `ItemSet`)
  points at is in `ItemSet`; the other 390 sets have no item in that build (content Forever doesn't
  offer). Still to measure in game: that `GetItemInfo`'s `setID` is that same ID.
- **Why.** Set-bonus awareness: an item that completes or breaks a bonus threshold is flagged with
  its limitation instead of being scored as if the bonus didn't exist.
- **Steps.** `run` over the owner's equipped and bag set pieces: log `setID`, the set name and
  `GetItemSetItems`. Cross-check against `forever-itemsparse` offline.

## P11: Level window inputs (GG-117)

- **Question.**
  - Does `C_Item.GetItemInfo`'s `itemMinLevel` (5th return) match the tooltip's "Requires Level"
    for gear?
  - What does `RequiredLevel` in `forever-itemsparse` (column 101) say for the same items?
  - Do suffix items differ?
- **Why.** The "level-appropriate only, look ahead N levels" window needs a reliable required
  level for links that come from loot and other characters.
- **Steps.** Logged as part of `gg armor`, for the same item sample.

## P12: Bag and loot marker hooks and look (GG-109, GG-110, GG-111)

- **Question.**
  - Are `ContainerFrameContainer.ContainerFrames[1..6]` and `ContainerFrameCombinedBags` the bag
    frames on Forever, with `UpdateItems` and `EnumerateValidItems` (Mainline
    `ContainerFrame.lua:575`, `:1191`; GlassPearls hooks the same)? `/gg` says how many were hooked.
  - Does atlas `bags-greenarrow` (`EquipmentFlyout.xml:10`) exist and read well at 14 px in a bag
    slot's top-left corner?
  - Does the amber version (the arrow desaturated and tinted, with a dark inner copy) read as an
    **outline**, clearly a different shape from green, also for colour-blind players? If not, pick
    another shape and record it here.
  - Do marks follow Ctrl press and release with the bags open, and after reopening? Is a release
    while typing in chat cleared within 0.1 s?
  - With bags opened in combat, do the marks appear after combat, with no taint message?
  - Do bag replacements (Baganator, Bagnon) hide Blizzard's frames, so no marks show (GG-401)?
  - Loot (GG-111): does the mark sit in the top-left corner of the loot window's icon and the roll
    frame's icon? Does it follow Ctrl with the loot window open? When looting in combat, do marks
    show at once (pooled frames), with no taint message?
- **Why.** The hooks and the visuals are modelled, not measured.
- **Steps.** Screenshots of an open bag with a current-spec upgrade, a BoE off-spec upgrade and a
  soulbound off-spec upgrade: normal, then holding Ctrl. Then the same in combat.

## P13: Settings page (GG-112)

- **Question.**
  - Does Esc > Options > AddOns > Glass Gear show the page **on the first visit** (built on first
    show, hidden at creation: the porting guide's recipe)? Does `/gg options` open it?
  - SPECS (GG-104): does `GetNumSpecGroups()` return 1 without dual spec and 2 with it (the page
    labels group 2 "not learned" from it), and does a radio change show the right "Current spec"?
  - Do the check and radio buttons (`UICheckButtonTemplate`, `UIRadioButtonTemplate`), the hand-built
    sliders and the scroll frame render and respond? Is Shift visibly disabled, with its tooltip?
  - Does the page fit two columns in the Settings canvas, and does it scroll to Defaults?
  - Do changes apply at once: a minimum-upgrade change or the marker scope redraws open bags, a
    tooltip-scope change shows on the next tooltip?
  - Does the preview's arrow and rows follow the settings?
  - Defaults: everything back, no error. Any `ADDON_ACTION_FORBIDDEN` while the page is open?
- **Why.** The page is built from the porting guide and GlassUnitFrames, but this page is
  unmeasured.
- **Steps.** Open from the AddOns list (first visit), screenshot; change each section once and
  screenshot the bags and a tooltip; Defaults; `/gg options`.

## P14: Equipment sets and per-spec capture (GG-108)

- **Question.**
  - `C_EquipmentSet.GetItemIDs(setID)`: what does it return for an empty slot (0? nil?) and for an
    ignored one (-1?), and does `GetIgnoredSlots` agree? Glass Gear reads 0/nil as empty and
    -1/ignored as "keep what is worn".
  - Does `GetEquipmentSetForSpec(group)` return the set assigned to a spec group on Forever (the
    equipment manager's spec checkbox), and nil otherwise?
  - Does `EQUIPMENT_SETS_CHANGED` fire on saving, renaming and deleting a set, and on assigning a set
    to a spec in the equipment manager? Glass Gear's cached answers (GG-114) rely on it.
  - Does `BAG_UPDATE_DELAYED` fire after taking a set piece from the bank into the bags and back
    (Glass Gear re-checks the sets' pieces then)?
  - After a dual-spec switch that swaps gear, are the swap's `PLAYER_EQUIPMENT_CHANGED` events done
    within 2 s of `ACTIVE_TALENT_GROUP_CHANGED` (Capture.DELAY), so the new spec records its own gear?
  - Do `GetItemInfo` / `GetItemStats` read the stored trimmed string like the full link (also P4)?
- **Why.** Stored baselines and set baselines are modelled, not measured.
- **Steps.** Make two sets, one per spec, one with an ignored slot and one with an empty slot; log
  `GetItemIDs`, `GetIgnoredSlots`, `GetEquipmentSetForSpec(1|2)`; switch spec with a set assigned and
  log event times; `/gg` (each spec's "gear:" line).

## P15: Profiles window (GG-105)

- **Question.**
  - Do `InputBoxTemplate` (weights, name), `UIPanelCloseButton`, `UICheckButtonTemplate` and the
    tooltip backdrop render as expected in a Glass Gear window?
  - Does a ~1 000-character Pawn string paste whole into the multi-line box (Ctrl+V, `SetMaxLetters(4000)`),
    and does Export's highlighted text copy with Ctrl+C?
  - Does Escape close the window when no box has focus, and only clear the focus when one has?
  - Does the window keep its dragged position across `/reload` (`GlassGearDB.ui.windows.profiles`)?
  - In combat: does opening, editing and closing work without an error, and does Escape still close
    other windows after the fight?
- **Why.** The window is built from stubs; the templates and edit boxes are unmeasured here.
- **Steps.** `/gg profiles`; paste the sample Pawn string from mockup 05; Add; edit a weight, rename,
  toggle armor; Export and paste the copy into chat; drag, `/reload`, reopen; Escape with and
  without focus.

## P16: Comparison window (GG-113)

- **Question.**
  - Does `/gg compare` followed by a Shift-clicked item link pass the link through the slash command
    intact (the `|H...|h` codes), and does `/gg compare` alone pick the item last hovered?
  - Do the stat table's columns line up with `GameFontHighlightSmall`, and does a 12-row table fit?
  - Do the saved-set buttons map the set (the gear line then names it)?
- **Why.** Layout and link passing are unmeasured; the stubs model the text only.
- **Steps.** Hover a bag item, `/gg compare`; `/gg compare ` + Shift-click an item; switch spec tabs;
  for a spec with no recorded gear, click a saved set; View profile.

## P17: Characters page and AltStable roster (GG-201, GG-204)

- **Question.**
  - With AltStable on both accounts: does `/gg` count this account's and the other account's
    characters as AltStable's provenance says, and never a whitelisted friend's?
  - Does the page show each alt's gear age from `GetCharacterGear(guid).capturedAt`, and does
    playing an alt refresh it on the other account after a sync?
  - Does "Open AltStable" open AltStable's sheet (`OpenSheet`)?
  - With AltStable's extensions, can an alt's spec boxes be ticked (GG-203); without them, are they
    dimmed and locked, with the note that alts can't be protected yet?
  - Do `CharactersChanged` / `ProvenanceChanged` arrive within a frame of a sync, and does the page
    follow without reopening?
- **Why.** The roster and page are built against a fake AltStable from its docs/PUBLIC-API.md.
- **Steps.** `/gg`; `/gg characters`; tick a spec of an alt; log the other account, sync, back;
  Open AltStable.

## P18: Bagnon markers (GG-401)

- **Question.**
  - With Bagnon (its Forever build) on Forever, is `BagBrother.Item.Update` called for every item
    button on open, sort and bag change, and does our mark sit on the button (our child frame)?
  - Does `IsCached()` say true when Bagnon shows another character's bags (its character dropdown),
    so no mark shows there?
  - Does holding Ctrl show the amber marks in Bagnon's window (the window as a reveal surface)?
- **Why.** The adapter is built from the reference copy's classes, not measured.
- **Steps.** Install Bagnon; `/gg` (bag addon line); open the bags with an upgrade inside; sort; hold
  Ctrl; switch Bagnon to another character's bags.

## P19: Runtime cost in the client (GG-402)

- **Question.**
  - Opening full bags (and the bank) with gear: what does `/gg stats` report as the most time spent
    comparing in one frame? The test interpreter measures ~4.5-5 ms for a full 200-row frame; is the
    client faster, and is there a visible hitch?
  - After a session of normal play: the cache hit rate, rows put off, and whether any queue stays
    non-empty when nothing is loading.
- **Why.** `LIMITS.perFrame` (200) was set from the plan, not measured in the client. If a hitch shows,
  lower it (100 halves the worst frame).
- **Steps.** `/reload`; open all bags with many gear items; `/gg stats`; `/gg stats reset`; hover
  around for a while; `/gg stats` again (the second reading is the hovering alone).

## P20: Baganator markers (GG-401)

- **Question.**
  - With Baganator (its Forever build) on Forever, does "Glass Gear upgrades" appear in its icon
    corner settings, placed top left on first load, and does our arrow show there on an upgrade?
  - Does `details.itemLocation` hold `{bagID, slotIndex}` for the live bags (single and category
    views, the bank), so the arrows follow sorting?
  - On another character's bags (Baganator's character picker), does no arrow show?
  - Does holding Ctrl show the amber arrows (the window as a reveal surface, widgets refreshed)?
  - Does Baganator on Forever need Syndicator, and does the widget work without the Pawn arrow?
- **Why.** The adapter is built from the reference copy's API, not measured.
- **Steps.** Install Baganator; `/gg` (bag addon line); open the bags with an upgrade inside; sort;
  switch to the category view; hold Ctrl; pick another character; remove the widget in Baganator's
  corner settings and `/gg` again.

## P21: Alt rows, this WoW account (GG-203)

- **Question.**
  - With an alt of this WoW account ticked on the Characters page and its weights imported while
    playing it: does a BoE that is its upgrade show "Name · Spec +x%" on the tooltip, an amber bag
    arrow, and does Shatter keep it?
  - Once bound (equip it, or a BoP), does the alt row disappear, at no cost?
  - The mail rule (GG-116): can an unbound BoE really be mailed to every alt on the same realm and
    faction, and to none on another realm or faction? Is a bag item's `isBound` false exactly for
    those?
  - An alt that played that spec with Glass Gear: is its recorded gear used ("Alts: compared with the
    gear AltStable last saw them wear" gone)?
  - After the alt changes gear and logs out, does `GearChanged` refresh the rows on the next
    character?
- **Why.** Alt rows are built against a fake AltStable; the mail rule is a proposal.
- **Steps.** On the alt: `/gg import` its weights, play its spec a minute. On this character:
  `/gg characters`, tick the alt's spec; hover a BoE in the bags that it wants; open the bags; open
  Shatter's list; mail it to the alt and back on another realm or faction if you have one.

## P22: The Glass look through Glass UI (GG-115, GUI-001)

- **Question.**
  - With Glass UI loaded and following (the default): do the profiles, comparison and characters
    windows open in Pearl glass, with the suite's tint and the accent on their titles, readable and
    with no Lua error?
  - Does Glass UI's page show Glass Gear's card as "Following (Pearl)", and `/glassui suite` the
    same (not "asked, but no report")? Does its Settings button open Glass Gear's page?
  - Glass Gear's "WoW Forever" switch, then `/reload`: WoW Forever windows, and Glass UI shows "its
    own look by its choice (WoW Forever)"? Before the reload, does Glass Gear's page say `/reload`?
  - Glass UI's "Use Glass UI appearance" off for Glass Gear, then `/reload`: WoW Forever, and the
    card shows Glass Gear's own look, no failure?
  - A suite tint change (Glass UI's "Suite look"): does Glass UI say "/reload to apply" for Glass
    Gear, and does the reload pick it up? With the class tint, is it the class colour after login?
  - Without Glass UI: WoW Forever, no switch on Glass Gear's page, no error.
- **Why.** The decision, the report and the surfaces are built against fakes of Glass UI and
  LibGlass; the glass recipe is measured in Stakeout and GlassPearls, not here.
- **Steps.** `/reload` with Glass UI; open `/gg profiles`, `/gg compare`, `/gg characters`;
  screenshots; Glass UI's page and `/glassui suite`; the two switches, each with a `/reload`; the
  suite tint (smoked, class); disable Glass UI and `/reload`.
