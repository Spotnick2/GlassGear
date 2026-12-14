------------------------------------------------------------
-- test_score.lua - stat mapping, weighted score, enchant stripping (adr/0003).
------------------------------------------------------------

local H = dofile("tests/harness.lua")
local GG = H.loadPure()
local Stats, Score = GG.Data.Stats, GG.Engine.Score

local tokens, unsupported = Stats.FromItemStats({
    ITEM_MOD_INTELLECT_SHORT = 12, ITEM_MOD_STAMINA_SHORT = 8, ITEM_MOD_SPELL_POWER_SHORT = 18,
    ITEM_MOD_SOMETHING_NEW = 5, RESISTANCE0_NAME = 40,
}, { classID = 4, subclassID = 1, equipLoc = "INVTYPE_SHOULDER" })
eq(tokens.Intellect, 12, "intellect")
eq(tokens.SpellDamage, 18, "spell power feeds SpellDamage")
eq(tokens.Healing, 18, "...and Healing")
eq(tokens.Armor, 40, "armor from RESISTANCE0_NAME")
eq(tokens.IsCloth, 1, "type token from the subclass")
eq(unsupported[1], "ITEM_MOD_SOMETHING_NEW", "unknown key reported, not dropped")

local weapon = Stats.FromItemStats({ ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 40.5 },
    { classID = 2, subclassID = 19, equipLoc = "INVTYPE_RANGEDRIGHT" })
eq(weapon.IsWand, 1, "wand type token")
eq(weapon.RangedDps, 40.5, "derived RangedDps")

local s = Score.Compute(tokens, { weights = { Intellect = 0.5, SpellDamage = 1, Stamina = 0.1 } })
eq(s.score, 12 * 0.5 + 18 + 0.8, "weighted sum")
eq(s.noSupported, false, "has supported stats")
local none = Score.Compute({ Armor = 50 }, { weights = { Intellect = 1 } })
eq(none.score, 0, "zero score")
eq(none.noSupported, true, "...flagged as no supported stats, not a modelled zero")
local ign = Score.Compute(tokens, { weights = { Intellect = 1 }, ignored = { Stamina = true } })
eq(ign.ignoredHit, "Stamina", "an X stat on the item is reported")

eq(Score.StripEnchant("item:19019:2564:0:0:0:0:1234:0"), "item:19019::0:0:0:0:1234:0",
    "enchant removed, suffix 1234 kept")
eq(Score.StripEnchant("item:14094:1883:::::::::::1:12745"), "item:14094::::::::::::1:12745",
    "Forever: enchant removed, the bonus ID that carries the random suffix kept")
eq(Score.StripEnchant("item:288919"), "item:288919", "a plain trimmed string is unchanged")

local unscored = Stats.UnscoredTokens({ weights = { Speed = 1, Intellect = 1 } }, { classID = 2 })
eq(unscored[1], "Speed", "weighted but never scored tokens are listed for weapons")
eq(#Stats.UnscoredTokens({ weights = { Speed = 1 } }, { classID = 4 }), 0, "weapon-only token is irrelevant to armor")
eq(Stats.UnscoredTokens({ weights = {}, ignored = { Speed = true } }, { classID = 2 })[1], "Speed",
    "an X on an unsupported token is also unscored (unresolvable)")
eq(#Stats.UnscoredTokens({ weights = { ShadowSpellDamage = 1 } }, { classID = 4 }), 0,
    "measured school damage (Shadow) is read from its own key: not listed as unscored")
-- Measured on 70938 (GG-103, P4): every school has its own key.
for school, token in pairs({ FIRE = "FireSpellDamage", NATURE = "NatureSpellDamage", FROST = "FrostSpellDamage",
    HOLY = "HolySpellDamage" }) do
    eq(#Stats.UnscoredTokens({ weights = { [token] = 1 } }, { classID = 4 }), 0, token .. " is scored (measured 70938)")
    local st, un = Stats.FromItemStats({ ["ITEM_MOD_" .. school .. "_DAMAGE_DONE_SHORT"] = 6 })
    eq(st[token], 6, "ITEM_MOD_" .. school .. "_DAMAGE_DONE_SHORT -> " .. token)
    eq(#un, 0, "...nothing unrecognised")
end
-- A healing item (7049, 70938): both keys, each to its own token.
local heal = Stats.FromItemStats({ ITEM_MOD_SPELL_HEALING_DONE_SHORT = 15, ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 5 })
eq(heal.Healing .. "/" .. heal.SpellDamage, "15/5", "a healing item: Healing 15, SpellDamage 5")
eq(Stats.FromItemStats({ ITEM_MOD_MANA_REGENERATION_SHORT = 6 }).Mp5, 6, "mp5's measured key")
-- A key seen with no Pawn token stays unrecognised, never a zero.
local _, slay = Stats.FromItemStats({ ITEM_MOD_ATTACK_POWER_VS_BEAST_SHORT = 15 })
eq(slay[1], "ITEM_MOD_ATTACK_POWER_VS_BEAST_SHORT", "a seen but unmapped key (beast slaying) stays unrecognised")

-- Forever's keys as measured on 70425 (docs/FOREVER-PROBE.md P4).
local t, uns = Stats.FromItemStats({ ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 29, ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = 6,
    ITEM_MOD_SPIRIT_SHORT = 3 })
eq(t.ShadowSpellDamage, 6, "Shadow damage key -> ShadowSpellDamage")
eq(#uns, 0, "...nothing left unrecognised")
t, uns = Stats.FromItemStats({ ITEM_MOD_FIRE_RESISTANCE_SHORT = 3, RESISTANCE2_NAME = 3 })
eq(t.FireResist, 3, "resistance reported under both names counts once")
eq(#uns, 0, "...and neither name is unrecognised")
t = Stats.FromItemStats({ ITEM_MOD_FROST_RESISTANCE_SHORT = 4 })
eq(t.FrostResist, 4, "the ITEM_MOD_ form alone still counts")
t = Stats.FromItemStats({ ITEM_MOD_SPELL_POWER_SHORT = 2 })
eq(t.SpellDamage, 2, "spell power -> SpellDamage")
eq(t.Healing, 2, "...and Healing")

-- #97: GetItemStats returns the percent stats as rating; tokens are the
-- tooltip's percent, which is what Pawn and WoWSims weigh. The P4 reads (70938)
-- against their tooltips.
local function near(a, b, msg) check(math.abs((a or 0) - b) < 1e-9, msg .. " (" .. tostring(a) .. ")") end
t = Stats.FromItemStats({ ITEM_MOD_CRIT_RATING_SHORT = 14, ITEM_MOD_PARRY_RATING_SHORT = 15, ITEM_MOD_STAMINA_SHORT = 18 })
near(t.CritRating, 1, "12639 Stronghold Gauntlets: crit rating 14 = 1 %")
near(t.ParryRating, 1, "...parry rating 15 = 1 %")
eq(t.Stamina, 18, "...stamina unchanged")
near(Stats.FromItemStats({ ITEM_MOD_HIT_RATING_SHORT = 3 }).HitRating, 0.3, "4383 Moonsight Rifle: hit 3 = 0.3 %")
t = Stats.FromItemStats({ ITEM_MOD_CRIT_RATING_SHORT = 210, ITEM_MOD_HASTE_RATING_SHORT = 150 })
near(t.CritRating, 15, "17142 Shard of the Defiler: crit 210 = 15 %")
near(t.HasteRating, 15, "...haste 150 = 15 %")
near(Stats.FromItemStats({ ITEM_MOD_EXPERTISE_RATING_SHORT = 6 }).ExpertiseRating, 0.6, "2907: expertise 6 = 0.6 %")
near(Stats.FromItemStats({ ITEM_MOD_DODGE_RATING_SHORT = 12 }).DodgeRating, 1, "7920: dodge 12 = 1 %")
near(Stats.FromItemStats({ ITEM_MOD_BLOCK_RATING_SHORT = 5 }).BlockRating, 1, "4975: block 5 = 1 %")
eq(Stats.FromItemStats({ ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 4 }).DefenseRating, 4, "7946: defense shows its raw +4")
-- A per-1 % weight scores a 1 % crit item once, not 14 times (the WoWSims Shadow weights).
local crit = Score.Compute(Stats.FromItemStats({ ITEM_MOD_CRIT_RATING_SHORT = 14 }), { weights = { CritRating = 6.419 } })
near(crit.score, 6.419, "1 % crit at 6.419 per 1 % scores 6.419")

done("test_score")
