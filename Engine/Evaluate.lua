------------------------------------------------------------
-- Engine/Evaluate.lua - one (item, character, spec) evaluation (adr/0003). Pure.
--
--   Evaluate.One(input) -> result   (the per-result shape of docs/API.md)
--
-- input = {
--   item      = { ready, itemID, itemString, equipLoc, classID, subclassID,
--                 reqLevel, setID, hasSpell, effect, unique = {key,max}, tokens, unsupported },
--                 (effect: Data.Stats.Effect, an on-use average, #99)
--   recipient = { key, name, realm, provenance, class, level, knownArmor, canDualWield },
--   spec      = "PRIEST.HOLY", current = bool,
--   profile   = { id, weights, ignored, source, version, updatedAt, armor = {subclass,...} } | nil,
--   baseline  = { source, capturedAt, complete, stale, maybeBehind,
--                 slots = { [slot] = { state, itemID, itemString, equipLoc, tokens, unique, setID } } } | nil,
--   settings  = { threshold = 0.005, levelWindow = { enabled = true, lookAhead = 0 }, specArmor = true },
--   companion = { [16|17] = baseline-shaped item } | nil,      (one candidate per slot)
--   companions = { [16|17] = { item, ... } } | nil,           (several; `worn` marks the worn one)
--   setThresholds = Data.ItemSets,
-- }
------------------------------------------------------------

local GG = GlassGear
local Score = GG.Engine.Score
local SlotCompare = GG.Engine.SlotCompare
local SetBonus = GG.Engine.SetBonus
local Classes = GG.Data.Classes
local Stats = GG.Data.Stats
local Evaluate = {}
GG.Engine.Evaluate = Evaluate

Evaluate.DEFAULT_SETTINGS = {
    threshold = 0.005,
    levelWindow = { enabled = true, lookAhead = 0 },
    specArmor = true,
}

-- Body-armor types the spec rule applies to (not cloaks, jewellery, shields, relics).
local BODY_ARMOR = { [1] = true, [2] = true, [3] = true, [4] = true }

local function newResult(input)
    local r = input.recipient or {}
    local p = input.profile
    return {
        status = "unknown",
        -- current: true for the logged-in character, false for one of its
        -- alts (GG-203: the surfaces tell alt rows by it).
        character = { key = r.key, name = r.name, realm = r.realm, provenance = r.provenance, current = r.current },
        spec = input.spec,
        current = input.current == true,
        profile = p and { id = p.id, source = p.source, version = p.version, updatedAt = p.updatedAt } or nil,
        candidate = { itemString = input.item and input.item.itemString, instance = input.instance },
        baseline = nil,
        replaces = nil,
        score = nil,
        method = "weights-linear",
        eligibility = { equipNow = true, reasons = {} },
        transfer = input.transfer or { state = "unknown", reasons = {} },
        reasons = {},
        -- Scored with Glass Gear's default weights (GG-120): said, and soft in protection.
        limitations = (p and p.source == "default") and { "DEFAULT_WEIGHTS" } or {},
    }
end

local function add(list, v) list[#list + 1] = v end

-- An item's effects (#99): an on-use average that counted in the score (`use`,
-- Score.Compute's) is an estimate; anything else it does is named as not
-- scored, a use effect this profile gives no weight to included.
local function effectLimits(item, profile, prefix, out, use)
    local average, _, partial = Stats.EffectParts(item.effect, profile)
    if use then add(out, prefix .. "EFFECT_ESTIMATED")
    elseif next(average) then partial = true end
    if partial or (item.hasSpell and not item.effect) then add(out, prefix .. "EFFECT_NOT_SCORED") end
end

local function isUpgrade(best, settings)
    if best.emptySlot then return best.candScore > 0 end
    if best.baseScore > 0 then return best.delta / best.baseScore >= settings.threshold end
    return best.delta > 0
end

-- What a profile can't score on this item: weighted-but-unscored tokens and
-- WoWSims weights that are missing for stats the item has.
local function scoringGaps(item, profile, prefix, out)
    for _, token in ipairs(Stats.UnscoredTokens(profile, item)) do add(out, prefix .. "TOKEN_NOT_SCORED:" .. token) end
    for _, token in ipairs(profile.missing or {}) do
        if item.tokens and (item.tokens[token] or 0) ~= 0 then add(out, prefix .. "WEIGHT_MISSING:" .. token) end
    end
end

-- Class gate, spec armor rule and level window. Returns a terminal status or nil.
local function eligibility(input, res)
    local item, r, s = input.item, input.recipient or {}, input.settings
    local ok, why, learnAt = Classes.CanUse(r.class, r.level, item, r.knownArmor)
    if not ok then
        add(res.eligibility.reasons, why)
        if learnAt then res.eligibility.atLevel = learnAt end
        return "ineligible"
    end
    -- The level at which the character could equip it: item level requirement,
    -- or the level the armor type is learned.
    local needLevel = item.reqLevel or 0
    if why == "LATER_LEVEL" and learnAt and learnAt > needLevel then needLevel = learnAt end

    if s.specArmor and item.classID == 4 and BODY_ARMOR[item.subclassID]
        and item.equipLoc ~= "INVTYPE_CLOAK" then
        local allowed = Classes.AllowedArmor(input.spec, input.profile and input.profile.armor,
            r.class, r.level, r.knownArmor)
        if allowed then
            local found = false
            for _, a in ipairs(allowed) do if a == item.subclassID then found = true end end
            if not found then
                add(res.eligibility.reasons, "NOT_SPEC_ARMOR")
                return "ineligible"
            end
        end
    end

    local level = r.level or 0
    if needLevel > level then
        local window = s.levelWindow or {}
        local away = needLevel - level
        if window.enabled ~= false and away > (window.lookAhead or 0) then
            add(res.eligibility.reasons, "ABOVE_LEVEL_WINDOW")
            res.eligibility.levelsAway = away
            res.eligibility.atLevel = needLevel
            return "ineligible"
        end
        res.eligibility.equipNow = false
        res.eligibility.levelsAway = away
        res.eligibility.atLevel = needLevel
        add(res.eligibility.reasons, "LATER_LEVEL")
    end
    return nil
end

function Evaluate.One(input)
    local settings = {}
    for k, v in pairs(Evaluate.DEFAULT_SETTINGS) do settings[k] = v end
    for k, v in pairs(input.settings or {}) do settings[k] = v end
    input.settings = settings

    local res = newResult(input)
    local item = input.item

    if not item or not item.ready then
        res.status = "pending"
        add(res.reasons, "ITEM_DATA_PENDING")
        return res
    end
    if not GG.Data.Slots.IsEquippable(item.equipLoc) then
        res.status = "ineligible"
        add(res.eligibility.reasons, "NOT_EQUIPPABLE")
        return res
    end
    local terminal = eligibility(input, res)
    if terminal then res.status = terminal return res end

    local profile = input.profile
    if not profile then
        res.status = "unknown"
        add(res.reasons, "NO_WEIGHTS")
        return res
    end

    -- Limitations that do not stop scoring.
    for _, key in ipairs(item.unsupported or {}) do add(res.limitations, "UNSUPPORTED_STAT:" .. key) end
    scoringGaps(item, profile, "", res.limitations)
    local cand = Score.Compute(item.tokens, profile, item.effect)
    effectLimits(item, profile, "", res.limitations, cand.use)
    if cand.ignoredHit then
        res.status = "ineligible"
        local kind = cand.ignoredHit:match("^Is%u") and "IGNORED_TYPE:" or "IGNORED_STAT:"
        add(res.eligibility.reasons, kind .. cand.ignoredHit)
        return res
    end
    if cand.noSupported then add(res.limitations, "NO_SUPPORTED_STATS") end

    local baseline = input.baseline
    if not baseline then
        res.status = "unknown"
        add(res.reasons, "NO_BASELINE")
        return res
    end
    res.baseline = {
        source = baseline.source, capturedAt = baseline.capturedAt,
        complete = baseline.complete ~= false, stale = baseline.stale == true,
        maybeBehind = baseline.maybeBehind == true, expiresAt = baseline.expiresAt,
    }

    -- Score every baseline item with this profile (enchants already stripped).
    -- An item without data becomes an unknown slot, and the baseline incomplete.
    local slots = {}
    for slot, b in pairs(baseline.slots or {}) do
        local copy = {}
        for k, v in pairs(b) do copy[k] = v end
        if b.state == "occupied" then
            if b.tokens then
                local scored = Score.Compute(b.tokens, profile, b.effect)
                copy.score, copy.use = scored.score, scored.use
            else copy.state = "unknown" end
        end
        if copy.state == "unknown" then res.baseline.complete = false end
        slots[slot] = copy
    end
    local candidate = { itemID = item.itemID, equipLoc = item.equipLoc, score = cand.score,
        unique = item.unique, setID = item.setID, itemString = item.itemString }
    -- Companions (a 1H against a 2H): each hand slot's candidates, the worn
    -- one marked `worn` (GG-122 adds the bags). The highest-scoring usable
    -- one wins; on a tie the worn one; two bag items tied at the top are
    -- never chosen (no coin toss).
    local lists = input.companions
    if not lists and input.companion then
        lists = {}
        for s, c in pairs(input.companion) do lists[s] = { c } end
    end
    local companion
    if lists then
        companion = {}
        local r = input.recipient or {}
        for s, list in pairs(lists) do
            local best, bestScore, tie = nil, nil, false
            local wornAny
            for _, c in ipairs(list) do
                if c.worn then wornAny = c end
                -- A companion counts only if it is fully known and wearable now under
                -- this profile: class gate, required level, no Pawn X on it; and a
                -- legal partner for the candidate: that hand, never a two-hander,
                -- never the candidate's unique category.
                local okUse, why = false, nil
                if c.classID and c.tokens and type(c.reqLevel) == "number" then
                    okUse, why = Classes.CanUse(r.class, r.level, c, r.knownArmor)
                    okUse = okUse and why == nil and c.reqLevel <= (r.level or 0)
                end
                okUse = okUse and not GG.Data.Slots.TWO_HAND[c.equipLoc or ""]
                    and SlotCompare.HandLegal(c, s, r.canDualWield)
                    and not (item.unique and c.unique and c.unique.key == item.unique.key)
                local scored = okUse and Score.Compute(c.tokens, profile, c.effect)
                if scored and not scored.ignoredHit then
                    if not best or scored.score > bestScore then
                        best, bestScore, tie = c, scored.score, false
                    elseif scored.score == bestScore then
                        if c.worn then best, tie = c, false
                        elseif not best.worn and c.itemString ~= best.itemString then tie = true end
                    end
                end
            end
            -- Nothing legal: the worn one still goes to SlotCompare, which
            -- reports why it can't pair (COMPANION_NOT_LEGAL / _DATA_MISSING).
            if not best and wornAny then
                local okUse = false
                if wornAny.classID and wornAny.tokens and type(wornAny.reqLevel) == "number" then
                    local why
                    okUse, why = Classes.CanUse(r.class, r.level, wornAny, r.knownArmor)
                    okUse = okUse and why == nil and wornAny.reqLevel <= (r.level or 0)
                end
                local scored = okUse and Score.Compute(wornAny.tokens, profile, wornAny.effect)
                if scored and not scored.ignoredHit then best, bestScore = wornAny, scored.score end
            end
            if best and not tie then
                local copy = {}
                for k, v in pairs(best) do copy[k] = v end
                copy.score = bestScore
                copy.use = Score.Compute(best.tokens, profile, best.effect).use
                copy.worn = nil
                companion[s] = copy
            end
        end
    end
    local ctx = { canDualWield = (input.recipient or {}).canDualWield, companion = companion }
    local best = SlotCompare.Best(candidate, slots, ctx)

    if best.state == "illegal" then
        res.status = "ineligible"
        add(res.eligibility.reasons, best.reason)
        return res
    elseif best.state == "unknown" then
        res.status = "unknown"
        add(res.reasons, best.reason)
        return res
    end

    res.replaces = { slots = best.slots, items = {}, companion = best.companion and best.companion.itemString }
    for _, d in ipairs(best.displaced) do add(res.replaces.items, d.itemString) end

    -- What the displaced items (and a companion) carry that the score can't see.
    local involved = {}
    for _, d in ipairs(best.displaced) do involved[#involved + 1] = d end
    if best.companion then involved[#involved + 1] = best.companion end
    for _, d in ipairs(involved) do
        effectLimits(d, profile, "BASELINE_", res.limitations, d.use)
        for _, key in ipairs(d.unsupported or {}) do add(res.limitations, "BASELINE_UNSUPPORTED_STAT:" .. key) end
        scoringGaps(d, profile, "BASELINE_", res.limitations)
    end

    -- Set bonuses: thresholds gained/lost, and any touched set without data.
    local thresholds = input.setThresholds or GG.Data.ItemSets
    local touched = {}
    if item.setID then touched[item.setID] = true end
    for _, d in ipairs(involved) do if d.setID then touched[d.setID] = true end end
    if next(touched) then
        local before = {}
        for _, b in pairs(slots) do if b.state == "occupied" then add(before, b) end end
        local diff = SetBonus.Diff(before, best.result, thresholds)
        for _, g in ipairs(diff.gained) do add(res.limitations, "SET_BONUS_GAINED:" .. g.setID .. ":" .. g.pieces) end
        for _, l in ipairs(diff.lost) do add(res.limitations, "SET_BONUS_LOST:" .. l.setID .. ":" .. l.pieces) end
        local unknown = false
        for setID in pairs(touched) do if not thresholds[setID] then unknown = true end end
        if unknown then add(res.limitations, "SET_BONUS_NOT_SCORED") end
    end

    local pct
    if best.emptySlot then
        add(res.reasons, "EMPTY_SLOT")
    elseif best.baseScore > 0 then
        pct = best.delta / best.baseScore
    else
        add(res.reasons, "BASELINE_NONPOSITIVE")
    end
    res.score = { candidate = best.candScore, baseline = best.baseScore, delta = best.delta, pct = pct }

    local upgrade = isUpgrade(best, settings)
    res.status = upgrade and "upgrade" or "no_upgrade"
    -- The comparison skipped a worn item because of its on-use average (the
    -- other trinket scored less): when the candidate beats that item without
    -- the average, the estimate is what says "no upgrade".
    if not upgrade then
        local floor, changed = {}, false
        for slot, b in pairs(slots) do
            floor[slot] = b
            if b.use and b.use > 0 then
                local copy = {}
                for k, v in pairs(b) do copy[k] = v end
                copy.score, floor[slot], changed = b.score - b.use, copy, true
            end
        end
        if changed then
            local sure = SlotCompare.Best(candidate, floor, ctx)
            if sure.state == "legal" and isUpgrade(sure, settings) then add(res.limitations, "ESTIMATE_DECIDES") end
        end
    end
    res.score.use = cand.use
    -- Another compatible slot couldn't be evaluated: a known upgrade stands,
    -- but "no upgrade" can't be concluded from the slots we could see.
    if not upgrade and best.unresolved then
        res.status = "unknown"
        add(res.reasons, "ALTERNATIVE_SLOT_UNKNOWN")
    end
    if res.baseline.stale then add(res.reasons, "BASELINE_STALE") end
    if not res.baseline.complete then add(res.reasons, "BASELINE_INCOMPLETE") end
    if res.baseline.source == "fallback-current" then add(res.reasons, "BASELINE_FALLBACK") end
    if res.baseline.maybeBehind then add(res.reasons, "MAYBE_BEHIND") end
    return res
end

-- "Better gear already owned" (GG-122): `owned` = { { item, link, result }, ... },
-- each an owned item's own evaluation for the same spec and baseline. An
-- owned item competes only when its configuration replaces a slot the
-- candidate's does, and never when it only wins by pairing with the
-- candidate itself. A unique item counts at most its unique limit. When the
-- better owned items plus `opts.wornBetter` (worn items in the other
-- positions that already beat the candidate) fill `positions` (2 for rings,
-- trinkets and dual-wield one-handers), the candidate isn't presented as an
-- upgrade: no_upgrade, OWNED_BETTER, with the best owned one named. When they
-- fill them only thanks to an on-use average (#99; `opts.wornSure`: the worn
-- ones that win without theirs), it also says ESTIMATE_DECIDES.
local function overlaps(a, b)
    for _, x in ipairs(a or {}) do for _, y in ipairs(b or {}) do if x == y then return true end end end
    return false
end

function Evaluate.ApplyOwned(res, owned, positions, opts)
    opts = opts or {}
    if res.status ~= "upgrade" or not res.score or type(res.score.delta) ~= "number" then return res end
    if res.eligibility and res.eligibility.equipNow == false then return res end
    local better, perUnique, sure = {}, {}, 0
    for _, o in ipairs(owned or {}) do
        local r = o.result
        if r and r.status == "upgrade" and r.score and type(r.score.delta) == "number"
            and not (r.eligibility and r.eligibility.equipNow == false) and r.score.delta > res.score.delta
            and overlaps(r.replaces and r.replaces.slots, res.replaces and res.replaces.slots)
            and not (opts.candidate and r.replaces and r.replaces.companion == opts.candidate) then
            local u = o.item.unique
            local key = u and u.key
            if key then perUnique[key] = (perUnique[key] or 0) + 1 end
            if not key or perUnique[key] <= (u.max or 1) then
                better[#better + 1] = o
                local estimated = false
                for _, l in ipairs(r.limitations or {}) do
                    if l == "BASELINE_EFFECT_ESTIMATED" then estimated = true end
                end
                if not estimated and r.score.delta - math.max(0, r.score.use or 0) > res.score.delta then
                    sure = sure + 1
                end
            end
        end
    end
    if #better == 0 or #better + (opts.wornBetter or 0) < (positions or 1) then return res end
    table.sort(better, function(x, y) return x.result.score.delta > y.result.score.delta end)
    local top = better[1]
    res.status = "no_upgrade"
    add(res.reasons, "OWNED_BETTER")
    if sure + (opts.wornSure or opts.wornBetter or 0) < (positions or 1) then
        add(res.limitations, "ESTIMATE_DECIDES")
    end
    res.ownedBetter = { itemID = top.item.itemID, itemString = top.item.itemString, link = top.link,
        delta = top.result.score.delta, pct = top.result.score.pct }
    return res
end

-- Aggregate display status (API.md precedence). Never a protection verdict.
local ORDER = { "upgrade", "pending", "unknown", "no_upgrade", "ineligible" }
function Evaluate.Aggregate(results)
    local seen = {}
    for _, r in ipairs(results or {}) do seen[r.status] = true end
    for _, s in ipairs(ORDER) do if seen[s] then return s end end
    return "unsupported"
end

return Evaluate
