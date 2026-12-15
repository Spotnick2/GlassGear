------------------------------------------------------------
-- test_item_effects.lua - #99: on-use stat effects counted as their average
-- over the cooldown (Data/ItemEffects.lua from WoWSims Forever, Stats.Effect,
-- Score, Evaluate's limitations, protection).
------------------------------------------------------------

local H = dofile("tests/harness.lua")
local GG = H.loadPure()
local F = dofile("tests/fixtures.lua")
local Stats, Score, E, P = GG.Data.Stats, GG.Engine.Score, GG.Engine.Evaluate, GG.Engine.Policy

local function near(a, b, msg) check(math.abs((a or 0) - b) < 1e-9, msg .. " (" .. tostring(a) .. ")") end

-- The generated data: the source is named, every row is usable.
check(type(GG.Data.ItemEffectsSource) == "string" and GG.Data.ItemEffectsSource:find("wowsims/forever", 1, true) ~= nil,
    "the data names its source (wowsims/forever at a commit)")
local rows = 0
for id, row in pairs(GG.Data.ItemEffects) do
    rows = rows + 1
    check(type(id) == "number" and row.dur > 0 and row.cd > 0, "row " .. tostring(id) .. ": duration and cooldown")
    for token in pairs(row.stats) do check(Stats.TOKENS[token] == true, "row " .. id .. ": " .. token .. " is a token") end
    check(row.stats.SpellPenetration == nil, "row " .. id .. ": spell penetration left out (not linear)")
end
check(rows >= 10, "the data has rows (" .. rows .. ")")

-- Talisman of Ephemeral Power (18820): +175 spell damage and healing, 15 s every 90 s.
local toep = Stats.Effect(18820)
near(toep.tokens.SpellDamage, 175 * 15 / 90, "Ephemeral Power: 175 x 15/90 spell damage")
near(toep.tokens.Healing, 175 * 15 / 90, "...and healing")
eq(toep.dur .. "/" .. toep.cd, "15/90", "...duration and cooldown kept")
eq(Stats.Effect(1), nil, "an item without a modelled effect: nil")
eq(Stats.Effect(nil), nil, "no itemID: nil")
-- Zandalarian Hero Charm: hand-written, 7 casts assumed (mean 153 over the buff).
near(Stats.Effect(19950).tokens.SpellDamage, 153 * 20 / 120, "Zandalarian Hero Charm: 153 x 20/120")
-- Ratings become percent, as FromItemStats does (#97); a duration past the cooldown counts once.
GG.Data.ItemEffects[990001] = { dur = 20, cd = 120, stats = { CritRating = 84, Spirit = 12 } }
local fake = Stats.Effect(990001)
near(fake.tokens.CritRating, 84 * 20 / 120 / 14, "crit rating 84 = 6 %, averaged to 1 %")
near(fake.tokens.Spirit, 2, "spirit 12 x 20/120")
GG.Data.ItemEffects[990002] = { dur = 600, cd = 300, stats = { Spirit = 10 } }
near(Stats.Effect(990002).tokens.Spirit, 10, "a buff longer than its cooldown: always up, no more")
GG.Data.ItemEffects[990003] = { dur = 0, cd = 300, stats = { Spirit = 10 } }
eq(Stats.Effect(990003), nil, "no duration: not modelled")

-- Score: the effect adds its weighted average; X on its stat drops that part only.
local prof = { weights = { SpellDamage = 1, Intellect = 1 }, ignored = {} }
local s = Score.Compute({}, prof, toep)
near(s.score, 175 * 15 / 90, "a trinket with only an effect scores its average")
near(s.effect, 175 * 15 / 90, "...reported as the effect's part")
eq(s.noSupported, false, "...so it isn't 'no supported stats'")
near(s.used["use:SpellDamage"], 175 * 15 / 90, "...under use:SpellDamage")
local x = Score.Compute({ Intellect = 5 }, { weights = { SpellDamage = 1, Intellect = 1 }, ignored = { SpellDamage = true } }, toep)
eq(x.ignoredHit, nil, "an X on the effect's stat doesn't make the item ineligible")
near(x.score, 5, "...it drops the effect's part")
eq(Score.Compute({ Intellect = 5 }, prof).effect, nil, "no effect: no effect part")

-- Evaluate: the effect counts, and says it's an estimate.
local function trinket(id, stats, extra)
    local o = { itemID = id, equipLoc = "INVTYPE_TRINKET", classID = 4, subclassID = 0, hasSpell = true, stats = stats }
    for k, v in pairs(extra or {}) do o[k] = v end
    local it = F.item(o)
    it.effect = Stats.Effect(id)
    return it
end
local shadowProf = { id = "p", source = "imported-pawn", version = "1",
    weights = { Intellect = 1.238, SpellDamage = 1, ShadowSpellDamage = 1, Spirit = 0.968 }, ignored = {} }
local function eval(item, baseline)
    return E.One({ item = item, recipient = F.priest, spec = "PRIEST.SHADOW", current = true,
        profile = shadowProf, baseline = baseline or F.baseline() })
end
local r = eval(trinket(18820))
check(H.has(r.limitations, "EFFECT_ESTIMATED"), "on-use trinket: EFFECT_ESTIMATED")
check(not H.has(r.limitations, "EFFECT_NOT_SCORED"), "...not EFFECT_NOT_SCORED")
check(not H.has(r.limitations, "NO_SUPPORTED_STATS"), "...and not 'no supported stats'")
near(r.score and r.score.candidate, 175 * 15 / 90, "...scored at its average")
-- A partial item: the modelled part counts, the rest is still named.
GG.Data.ItemEffects[990004] = { dur = 20, cd = 120, stats = { SpellDamage = 60 }, partial = true }
r = eval(trinket(990004))
check(H.has(r.limitations, "EFFECT_ESTIMATED") and H.has(r.limitations, "EFFECT_NOT_SCORED"),
    "partial: estimated, and the other effect still not scored")
-- An item with a spell we don't model keeps the old answer.
r = eval(trinket(80))
check(H.has(r.limitations, "EFFECT_NOT_SCORED") and not H.has(r.limitations, "EFFECT_ESTIMATED"),
    "an unmodelled effect: EFFECT_NOT_SCORED only")

-- Frozen Heart of the Mountain (249469, phase 1): +29 shadow damage, 15 s every 5 min,
-- against an equipped trinket with 4 intellect in both trinket slots.
local function slotOf(it) return { state = "occupied", itemID = it.itemID, itemString = it.itemString,
    equipLoc = it.equipLoc, tokens = it.tokens, effect = it.effect, hasSpell = it.hasSpell } end
local plain = trinket(990010, { ITEM_MOD_INTELLECT_SHORT = 4 }, { hasSpell = false })
local bothPlain = F.baseline({ [13] = slotOf(plain), [14] = slotOf(plain) })
r = eval(trinket(249469), bothPlain)
near(r.score.candidate, 29 * 15 / 300, "Frozen Heart: 29 x 15/300 = 1.45")
eq(r.status, "no_upgrade", "...not an upgrade over 4 intellect (4.95)")
-- The same comparison the other way: the equipped Frozen Heart is scored too.
local heartWorn = F.baseline({ [13] = slotOf(trinket(249469)), [14] = slotOf(trinket(249469)) })
r = eval(trinket(18820), heartWorn)
eq(r.status, "upgrade", "Ephemeral Power beats a worn Frozen Heart")
near(r.score.baseline, 29 * 15 / 300, "...the worn trinket's effect is in the baseline score")
check(H.has(r.limitations, "BASELINE_EFFECT_ESTIMATED"), "...and named as estimated")
check(not H.has(r.limitations, "BASELINE_EFFECT_NOT_SCORED"), "...not as unscored")

-- Protection: an estimated effect is an estimate, so it doesn't give clear (for now).
local function res(lims)
    return { status = "no_upgrade", spec = "PRIEST.SHADOW", current = true, character = { current = true },
        profile = { source = "imported-pawn" }, baseline = { source = "observed", complete = true },
        limitations = lims, reasons = {}, eligibility = { equipNow = true, reasons = {} } }
end
eq(P.Protection({ res({}) }).verdict, "clear", "control: a trusted no-upgrade is clear")
eq(P.Protection({ res({ "EFFECT_ESTIMATED" }) }).verdict, "unknown", "EFFECT_ESTIMATED can't confirm safety")
eq(P.Protection({ res({ "BASELINE_EFFECT_ESTIMATED" }) }).verdict, "unknown", "...nor on the replaced item")

done("test_item_effects")
