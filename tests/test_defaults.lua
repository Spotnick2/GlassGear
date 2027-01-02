------------------------------------------------------------
-- test_defaults.lua - GG-120: Glass Gear's default weights
-- (docs/research/default-weights.md, owner decisions 2026-11-01).
--
--   * the shipped table (Data/DefaultWeights.lua, generated) holds only known
--     specs and scored tokens, in Glass Gear's units;
--   * a spec without an import scores with its default, labelled; an import
--     replaces it; the setting turns them off; never stored or synced;
--   * the tooltip tags the row "default weights" and says how to do better;
--     arrows draw normally;
--   * protection is soft: a default upgrade protects, a default "no upgrade"
--     is unchecked (it follows noWeights), never a reason for clear.
------------------------------------------------------------

dofile("tests/wow_stubs.lua")
local H = dofile("tests/harness.lua")

local INT, HEAL, SPI, SP = "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "ITEM_MOD_SPIRIT_SHORT",
    "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"
local function shoulder(name, stats) return { name = name, equipLoc = "INVTYPE_SHOULDER", classID = 4, subclassID = 1, stats = stats } end
WoW.items[50] = shoulder("Old Mantle", { [INT] = 10 })
WoW.items[70] = shoulder("Healer Mantle", { [HEAL] = 30 })      -- Holy (default) up, Shadow down
WoW.items[63] = shoulder("Dim Mantle", { [INT] = 5 })           -- nobody's upgrade
WoW.equipped[3] = 50
WoW.bags[0] = { [1] = { itemID = 70, isBound = true }, [2] = { itemID = 63, isBound = true } }

local GG = WoW.loadAddon({ defaultWeights = true })
local api, D = GG.API, GG.Data.Defaults

-- What ships (Tools/gen_default_weights.py). The numbers change with WoWSims,
-- so only what must hold for any of them is checked.
check(D.Any() and D.REVISION >= 1, "the shipped table has weights, and a revision")
check(D.SOURCE:find("WoWSims Forever v", 1, true) ~= nil, "...and names its source and release")
eq(api.GetCapabilities().features.defaultWeights, true, "...features.defaultWeights")
for key, d in pairs(D.SPECS) do
    check(GG.Data.Classes.Spec(key) ~= nil, "a known spec: " .. key)
    for token, v in pairs(d.weights) do
        local status = GG.Data.Stats.STATUS[token]
        -- OffHandDps isn't scored: it is there for the "not scored" note on weapons.
        check(status == "supported" or status == "derived" or token == "OffHandDps",
            key .. ": a token Glass Gear scores: " .. token)
        check(type(v) == "number" and (v > 0 or token == "OffHandDps"), key .. ": a positive weight: " .. token)
    end
    for _, token in ipairs(d.missing or {}) do
        eq(GG.Data.Stats.STATUS[token], "supported", key .. ": a missing stat is one Glass Gear scores: " .. token)
        eq(d.weights[token], nil, key .. ": ...and has no weight: " .. token)
    end
    -- Per 1 %, not per rating point: 1 % crit is worth several points of the
    -- spec's main stat, and a per-point weight never is.
    local w = d.weights
    local main = key:find("PROTECTION") and math.min(w.Stamina, w.Strength)
        or key:find("FERAL_TANK") and w.Strength or w.Healing or w.SpellDamage and not w.Ap and w.SpellDamage or w.Agility
    check(w.CritRating and w.CritRating > 3 * main, key .. ": crit is per 1 %")
    if w.Rap then check(w.Ap and w.Ap >= w.Rap, key .. ": ranged attack power counts in Ap") end
end
local without = {}
for _, specs in pairs(GG.Data.Classes.SPECS) do
    for _, s in ipairs(specs) do if not D.SPECS[s.key] then without[#without + 1] = s.key end end
end
table.sort(without)
eq(table.concat(without, " "), "DRUID.RESTORATION PALADIN.HOLY SHAMAN.RESTORATION",
    "the specs without defaults (README.md lists them too)")
-- A dual wielder's weapon says that the off hand isn't scored as such.
local fury = D.For("WARRIOR.FURY")
eq(table.concat(GG.Data.Stats.UnscoredTokens(fury, { classID = 2 }), " "), "OffHandDps", "Fury, a weapon: OffHandDps not scored")
eq(#GG.Data.Stats.UnscoredTokens(fury, { classID = 4 }), 0, "...and no note on armor")

-- WoWSims measured Protection Paladin's hit only past the hit cap: no weight, and hit gear says so.
local prot = D.For("PALADIN.PROTECTION")
eq(prot.weights.HitRating, nil, "Protection Paladin: no hit weight")
eq(table.concat(prot.missing, " "), "HitRating", "...hit is listed as missing")
prot.missing[1] = "changed"
eq(D.For("PALADIN.PROTECTION").missing[1], "HitRating", "...and a caller can't change the table")
eq(#fury.missing, 0, "Fury: nothing missing")

-- A measured spec names the release it was measured with, a published one the table's.
check(D.For("MAGE.FROST").origin:find("^Measured with the WoWSims Forever v[%d.]+ sim") ~= nil, "Frost: its own origin")
eq(fury.origin, D.SOURCE, "Fury: the table's source")

-- The rest uses its own tables. First an empty one.
D.SPECS, D.REVISION, D.SOURCE = {}, 0, nil
api._Invalidate("test")
eq(api.GetCapabilities().features.defaultWeights, false, "an empty table: no features.defaultWeights")
SlashCmdList.GLASSGEAR("spec 1 PRIEST.SHADOW")
SlashCmdList.GLASSGEAR('import PRIEST.SHADOW ( Pawn: v1: "Shadow": Class=Priest, Intellect=1, SpellDamage=1 )')
WoW.flush()
local function row(ref, spec)
    for _, r in ipairs(api.Evaluate({ item = ref, scope = "own" }).results) do if r.spec == spec then return r end end
end
eq(row({ bag = 0, slot = 1 }, "PRIEST.HOLY").reasons[1], "NO_WEIGHTS", "no default for it: Holy has no weights")

-- A filled table.
D.SPECS = {
    ["PRIEST.HOLY"] = { weights = { Healing = 1, Intellect = 0.6, Spirit = 0.7 } },
    ["PRIEST.DISCIPLINE"] = { weights = { Healing = 0.1, Intellect = 0.5 } },
}
D.REVISION, D.SOURCE = 1, "test weights"
api._Invalidate("test")
eq(api.GetCapabilities().features.defaultWeights, true, "a filled table: features.defaultWeights")

local holy = row({ bag = 0, slot = 1 }, "PRIEST.HOLY")
eq(holy.status, "upgrade", "Holy scores with its default: the healer mantle is an upgrade")
eq(holy.profile.source, "default", "...profile source default")
eq(holy.profile.id, "default:PRIEST.HOLY", "...id default:<spec>")
eq(holy.profile.version, "defaults-1", "...the table's revision as its version")
check(H.has(holy.limitations, "DEFAULT_WEIGHTS"), "...limitation DEFAULT_WEIGHTS")
eq(H.has(row({ bag = 0, slot = 1 }, "PRIEST.SHADOW").limitations, "DEFAULT_WEIGHTS"), false, "an imported spec: no DEFAULT_WEIGHTS")
eq(api.GetProfile(GG.player.key, "PRIEST.HOLY").source, "default", "GetProfile: what Holy scores with, the default")
local none, why = api.GetProfile("Player-1-NOBODY", "PRIEST.HOLY")
eq(none == nil and why, "UNKNOWN_CHARACTER", "...never a default for a character Glass Gear doesn't know")
none, why = api.GetProfile(GG.player.key, "MAGE.FROST")
eq(none == nil and why, "UNKNOWN_SPEC", "...nor for another class's spec")
D.SPECS["MAGE.FROST"] = { weights = { Intellect = 1 } }
none, why = api.GetProfile(GG.player.key, "MAGE.FROST")
eq(none == nil and why, "UNKNOWN_SPEC", "...even when that spec has a default")
D.SPECS["MAGE.FROST"] = nil
local specs = api.GetSpecs(GG.player.key)
local holySpec
for _, s in ipairs(specs) do if s.key == "PRIEST.HOLY" then holySpec = s end end
eq(holySpec.hasProfile, false, "GetSpecs' hasProfile stays the player's own import")
for id in pairs(GG.db.entries) do check(not id:find("^default:"), "defaults are never stored: " .. id) end
SlashCmdList.GLASSGEAR("")
check(WoW.chatText():find("PRIEST.HOLY: Glass Gear default weights [default]", 1, true) ~= nil, "/gg names the default")

-- The tooltip: no tag and no extra line (GG-123: clutter); /gg, the profiles
-- window and the comparison say it. Every spec shown, to see Holy's row.
GG.db.settings.tooltip.specs = "all"
local function text(ref, key)
    local out = {}
    for _, l in ipairs(GG.TooltipView.Build(GG.Results.Get(ref, key), GG.Tooltip.ViewSettings(), { currentSpec = GG.currentSpec }) or {}) do
        out[#out + 1] = l.left .. (l.right and (" = " .. l.right) or "")
    end
    return table.concat(out, "\n")
end
local t = text({ bag = 0, slot = 1 }, "d1")
check(t:find("\nHoly = +", 1, true) ~= nil, "Holy's default-based row is a plain row: " .. t)
check(t:find("Shadow  " .. GG.TooltipView.BADGE .. " =", 1, true) ~= nil, "...like Shadow's (imported)")
check(not t:lower():find("default weights", 1, true), "...no default-weights tag or line in the tooltip")

-- The comparison names the source.
local cv = GG.CompareView.Build(holy, { specKey = "PRIEST.HOLY", specName = "Holy", candidate = { name = "Healer Mantle", tokens = {} },
    profile = api.GetProfile(GG.player.key, "PRIEST.HOLY") })
local source
for _, i in ipairs(cv and cv.info or {}) do if i.label == "Source" then source = i.text end end
eq(source, "default weights (not tuned to your gear)", "the comparison says the weights are defaults")

-- Protection: soft.
local p = api.AssessProtection({ bag = 0, slot = 1 })
eq(p.verdict, "protect", "a default-based upgrade protects (keeping is the safe direction)")
eq(p.recipients[1].spec, "PRIEST.HOLY", "...for Holy")
eq(p.recipients[1].defaultWeights, true, "...flagged default weights")
p = api.AssessProtection({ bag = 0, slot = 2 })
eq(p.verdict, "clear", "nobody's upgrade: Shadow's real weights decide (clear)")
eq(#p.unchecked, 2, "...the two default specs are unchecked, not reasons for clear")
check(H.has(p.reasons, "UNCHECKED_SPECS"), "...UNCHECKED_SPECS")
p = api.AssessProtection({ bag = 0, slot = 2 }, { noWeights = "keep" })
eq(p.verdict, "unknown", "noWeights keep: a default no-upgrade keeps the item")
check(H.has(p.reasons, "DEFAULT_WEIGHTS"), "...DEFAULT_WEIGHTS")
GG.Prefs.SetTracked(GG.player.key, "PRIEST.SHADOW", false, { "PRIEST.DISCIPLINE", "PRIEST.HOLY", "PRIEST.SHADOW" })
p = api.AssessProtection({ bag = 0, slot = 2 })
eq(p.verdict, "unknown", "only default specs tracked and no upgrade: unknown, never clear")
GG.Prefs.SetTracked(GG.player.key, "PRIEST.SHADOW", true, { "PRIEST.DISCIPLINE", "PRIEST.HOLY", "PRIEST.SHADOW" })

-- Arrows draw normally on a default.
SlashCmdList.GLASSGEAR("spec 1 PRIEST.HOLY")
WoW.flush()
local bag = ContainerFrameContainer.ContainerFrames[1]
WoW.showBag(bag, { { 0, 1 }, { 0, 2 } })
WoW.flush()
local m = GG.BagMarkers._marks[bag.Items[1]]
eq(m and m:IsShown() and m.kind, "green", "Holy current, a default-based upgrade: a normal green arrow")
SlashCmdList.GLASSGEAR("spec 1 PRIEST.SHADOW")
WoW.flush()

-- An import replaces the default; nothing merged.
SlashCmdList.GLASSGEAR('import PRIEST.HOLY ( Pawn: v1: "Holy": Class=Priest, Intellect=1 )')
WoW.flush()
holy = row({ bag = 0, slot = 1 }, "PRIEST.HOLY")
eq(holy.profile.source, "imported-pawn", "an import replaces Holy's default")
eq(holy.status, "no_upgrade", "...its own weights (Intellect only) decide")
eq(H.has(holy.limitations, "DEFAULT_WEIGHTS"), false, "...no DEFAULT_WEIGHTS")

-- The setting: off brings back "no weights".
local disc = row({ bag = 0, slot = 1 }, "PRIEST.DISCIPLINE")
eq(disc.profile.source, "default", "Discipline still on its default")
eq(GG.Prefs.Set("defaults.enabled", false), true, "defaults.enabled can be turned off")
eq(row({ bag = 0, slot = 1 }, "PRIEST.DISCIPLINE").reasons[1], "NO_WEIGHTS", "...then Discipline has no weights")
eq(GG.Prefs.Set("defaults.enabled", "yes"), false, "...the setting takes booleans only")
GG.Prefs.Set("defaults.enabled", true)
eq(row({ bag = 0, slot = 1 }, "PRIEST.DISCIPLINE").profile.source, "default", "...on again: the default")

-- The settings page offers the switch only when there are defaults.
SlashCmdList.GLASSGEAR("options")
local box
for _, f in ipairs(WoW.frames) do
    if f.label and f.label._text == "Default weights for specs without an import" then box = f end
end
check(box ~= nil, "the settings page has the default weights switch")
eq(box and box:GetChecked(), true, "...on")

eq(#WoW.errors, 0, "no errors" .. (WoW.errors[1] and (": " .. tostring(WoW.errors[1])) or ""))
done("test_defaults")
