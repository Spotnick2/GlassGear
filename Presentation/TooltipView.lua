------------------------------------------------------------
-- Presentation/TooltipView.lua - the tooltip block as plain lines (GG-107,
-- adr/0004). Pure: an API response in, colored text lines out. UI/Tooltip.lua
-- only adds them to the tooltip; it never restyles GameTooltip.
--
--   TooltipView.Build(response, tooltipSettings, ctx) -> lines | nil
--     ctx   = { currentSpec = key|nil }
--     tooltipSettings also carry the reveal key (`reveal`) and whether it is
--     held (`revealed`): GG-123.
--     lines = { { left, right|nil, lc = {r,g,b}, rc = {r,g,b}|nil }, ... }
--
-- Layout (mockup 01): "Glass Gear", the current spec first and marked
-- CURRENT, the other specs compact (GG-123: unless the scope is "all", they
-- fold into one "+ 2 other specs (hold Alt)" line naming the best hidden
-- upgrade, and the reveal key unfolds them), then the tracked alts' upgrades for an
-- item that can reach them ("Wanda · Frost", mockup 03, GG-203), notes (set
-- bonus, unscored effects, spec not set), then the footer
-- "Weighted item score · estimates".
------------------------------------------------------------

local GG = GlassGear
local L = GG.L
local View = {}
GG.TooltipView = View

View.COLORS = {
    title = { 1, 0.82, 0 },
    current = { 1, 1, 1 },
    spec = { 0.82, 0.82, 0.82 },
    good = { 0.25, 1, 0.25 },
    bad = { 1, 0.35, 0.35 },
    later = { 1, 0.82, 0 },
    muted = { 0.55, 0.55, 0.55 },
}
local C = View.COLORS
View.BADGE = "|cff7fd4ff" .. L["CURRENT"] .. "|r"
-- The reveal key's name on the folded line (GG-123).
local KEY_NAME = { CTRL = L["Ctrl"], ALT = L["Alt"] }

-- Short texts for terminal reasons (ineligible / unknown). First match wins.
local REASON_TEXT = {
    NO_WEIGHTS = L["no weights"],
    UNKNOWN_SPEC = L["spec not set"],
    NOT_SPEC_ARMOR = L["not for this spec"],
    PROFICIENCY = L["can't use"],
    WRONG_CLASS = L["can't use"],
    NEEDS_TRAINING = L["needs training"],
    NOT_EQUIPPABLE = L["can't use"],
    UNIQUE_EQUIPPED = L["unique, equipped"],
    NEEDS_COMPANION = L["needs an off-hand"],
    COMPANION_DATA_MISSING = L["needs an off-hand"],
    COMPANION_NOT_LEGAL = L["needs an off-hand"],
    NO_LEGAL_SLOT = L["no free slot"],
    NO_SUPPORTED_STATS = L["no scored stats"],
    ITEM_DATA_UNAVAILABLE = L["item data unavailable"],
    ITEM_QUEUE_FULL = L["busy, hover again"],
    OVERLOADED = L["busy, hover again"],
}

local function has(list, v) for _, x in ipairs(list or {}) do if x == v then return true end end end

local function pctText(pct)
    local v = pct * 100
    if v > -0.05 and v < 0.05 then return "0.0%" end
    return string.format("%+.1f%%", v)
end

-- "at level 40 (in 3)"; with `verdict`, "+2.0% at level 40 (in 3)".
local function laterText(row, verdict)
    if not row.atLevel then return verdict end
    local away = row.levelsAway and row.levelsAway > 0 and row.levelsAway
    if verdict then
        if away then return L["%s at level %d (in %d)"]:format(verdict, row.atLevel, away) end
        return L["%s at level %d"]:format(verdict, row.atLevel)
    end
    if away then return L["at level %d (in %d)"]:format(row.atLevel, away) end
    return L["at level %d"]:format(row.atLevel)
end

-- The right-hand text and color of one row.
local function rightOf(row)
    if row.status == "pending" then return L["checking..."], C.muted end
    if row.status == "upgrade" then
        local text = row.pct and pctText(row.pct) or (row.label or L["upgrade"])
        if row.laterLevel then return laterText(row, text), C.later end
        return text, C.good
    end
    if row.status == "no_upgrade" then
        if has(row.reasons, "OWNED_BETTER") then return L["you own better"], C.muted end
        -- An item for a later level keeps saying so, whatever the score.
        local function later(text) return row.laterLevel and laterText(row, text) or text end
        if row.pct and row.pct < 0 then return later(pctText(row.pct)), C.bad end
        if row.pct then return later(pctText(row.pct)), C.muted end
        return later(L["no upgrade"]), C.muted
    end
    if row.status == "ineligible" then
        if has(row.why, "ABOVE_LEVEL_WINDOW") then return laterText(row) or L["later level"], C.muted end
        for _, list in ipairs({ row.why, row.reasons }) do
            for _, r in ipairs(list) do
                if REASON_TEXT[r] then return REASON_TEXT[r], C.muted end
            end
        end
        return L["can't use"], C.muted
    end
    -- unknown (and anything else)
    for _, r in ipairs(row.reasons) do
        if REASON_TEXT[r] then return REASON_TEXT[r], C.muted end
    end
    return L["can't tell yet"], C.muted
end

local function specName(key)
    local s = GG.Data.Classes.Spec(key)
    return s and s.name or tostring(key)
end

-- A row's name: the spec, or for an alt "Name · Spec" (its first name only:
-- AltStable's names carry the surname).
local function rowName(row)
    if row.kind ~= "alt" then return specName(row.spec) end
    local name = row.character and row.character.name
    name = type(name) == "string" and name:match("^%S+") or "?"
    return L["%s \194\183 %s"]:format(name, specName(row.spec))
end

-- Stats a profile can't score, per side (the item / the replaced item).
local function statGap(l, side)
    local p = side == "baseline" and "BASELINE_" or ""
    local token = l:match("^" .. p .. "TOKEN_NOT_SCORED:(.+)$") or l:match("^" .. p .. "WEIGHT_MISSING:(.+)$")
    if token then return token end
    if l:match("^" .. p .. "UNSUPPORTED_STAT:") then return L["an unrecognised stat"] end
end

-- Notes shared by the rows, deduplicated, in a fixed order. Anything the
-- score leaves out - on the item or on the gear it replaces - is named, since
-- it can reverse the comparison. A note that isn't about every row names its
-- rows ("... (Discipline, Holy)", #101). Rows without a verdict (no weights,
-- still loading) raise none, so they don't count as left out; the current
-- spec always does, or a note could be read as its own.
local function notes(rows, setWarnings)
    local gained, lost, gaps, baseGaps = {}, {}, {}, {}
    local flags, raised = {}, {}       -- [limitation] / [row index] = who raised it
    local function mark(set, key, i)
        set[key] = set[key] or {}
        set[key][i], raised[i] = true, true
    end
    for i, row in ipairs(rows) do
        local specific, general = false, false      -- this row's set notes: a named bonus, the general one
        for _, l in ipairs(row.limitations) do
            local g = l:match("^SET_BONUS_GAINED:[^:]+:(%d+)$")
            local x = l:match("^SET_BONUS_LOST:[^:]+:(%d+)$")
            if g and setWarnings then mark(gained, tonumber(g), i); specific = true end
            if x and setWarnings then mark(lost, tonumber(x), i); specific = true end
            if l == "SET_BONUS_NOT_SCORED" then general = true end
            if l == "EFFECT_NOT_SCORED" or l == "BASELINE_EFFECT_NOT_SCORED"
                or l == "EFFECT_ESTIMATED" or l == "BASELINE_EFFECT_ESTIMATED" then mark(flags, l, i) end
            local gap, baseGap = statGap(l, "item"), statGap(l, "baseline")
            if gap then mark(gaps, gap, i) end
            if baseGap then mark(baseGaps, baseGap, i) end
        end
        if general and not specific then mark(flags, "SET_BONUS_NOT_SCORED", i) end
    end
    -- The rows a note is about, or nil when it's about all of them.
    local function names(who)
        local list, all = {}, true
        for i, row in ipairs(rows) do
            if who[i] then list[#list + 1] = rowName(row)
            elseif raised[i] or row.emphasis or row.status == "upgrade" or row.status == "no_upgrade" then all = false end
        end
        return not all and table.concat(list, ", ") or nil
    end
    local function named(text, who)
        local n = names(who)
        return n and L["%s (%s)"]:format(text, n) or text
    end
    local function sorted(set)
        local ks = {}
        for k in pairs(set) do ks[#ks + 1] = k end
        table.sort(ks)
        return ks
    end
    local out = {}
    local function flag(l, text) if flags[l] then out[#out + 1] = named(text, flags[l]) end end
    -- Stats: the rows once at the end when they're the same for each, else per
    -- stat, "(all)" for one that is about every row: "Alpha (all), Beta (Holy)".
    local function stats(format, set)
        local list, same, first = sorted(set), true, nil
        if #list == 0 then return end
        for i, k in ipairs(list) do
            local n = names(set[k]) or ""
            if i == 1 then first = n elseif n ~= first then same = false end
        end
        if same then
            out[#out + 1] = named(format:format(table.concat(list, ", ")), set[list[1]])
        else
            local each = {}
            for _, k in ipairs(list) do each[#each + 1] = L["%s (%s)"]:format(k, names(set[k]) or L["all"]) end
            out[#out + 1] = format:format(table.concat(each, ", "))
        end
    end
    for _, n in ipairs(sorted(gained)) do
        out[#out + 1] = named(L["Completes a %d-piece set bonus (not scored)"]:format(n), gained[n])
    end
    for _, n in ipairs(sorted(lost)) do
        out[#out + 1] = named(L["Breaks a %d-piece set bonus (not scored)"]:format(n), lost[n])
    end
    flag("SET_BONUS_NOT_SCORED", L["Set item: bonus not scored"])
    flag("EFFECT_ESTIMATED", L["Use effect counted as its average over the cooldown"])
    flag("BASELINE_EFFECT_ESTIMATED", L["The replaced item's use effect is counted as its average"])
    flag("EFFECT_NOT_SCORED", L["Has an effect that isn't scored"])
    flag("BASELINE_EFFECT_NOT_SCORED", L["The replaced item has an effect that isn't scored"])
    stats(L["Not scored: %s"], gaps)
    stats(L["Not scored on the replaced item: %s"], baseGaps)
    return out
end

-- One result's short verdict ("+3.1%", "no weights", "can't tell yet"), and
-- the notes for a set of rows: shared with the comparison (GG-113).
function View.ResultText(result)
    local rows = GG.Engine.Policy.TooltipRows({ current = result, own = {} }, { specs = "current" }, false)
    return rows[1] and (rightOf(rows[1])) or ""
end
function View.Notes(rows, setWarnings) return notes(rows, setWarnings) end

function View.Build(response, settings, ctx)
    if type(response) ~= "table" or type(response.results) ~= "table" then return nil end
    ctx = ctx or {}
    local view = { own = {}, alts = {} }
    for _, r in ipairs(response.results) do
        if r.status ~= "unsupported" and r.spec then
            if r.character and r.character.current == false then
                view.alts[#view.alts + 1] = r
            elseif r.current and not view.current then
                view.current = r
            else
                view.own[#view.own + 1] = r
            end
        end
    end
    -- Alt rows: only upgrades for alts the item can reach (Policy.TooltipRows
    -- checks each row's transfer state, so a bound item never lists one).
    settings = settings or {}
    local Policy = GG.Engine.Policy
    local rows = Policy.TooltipRows(view, settings, true)
    -- GG-123: the specs the scope leaves out fold behind the reveal key. With
    -- no current spec there is nothing to fold to: "current" shows them all.
    local hidden = {}
    if settings.specs ~= "all" and #view.own > 0 then
        local all = Policy.TooltipRows(view, { specs = "all", alts = settings.alts }, true)
        local key = KEY_NAME[settings.reveal]
        if (not view.current and settings.specs == "current") or (key and settings.revealed) then
            rows = all
        elseif key then
            local shownSpec = {}
            for _, r in ipairs(rows) do if r.kind ~= "alt" then shownSpec[r.spec] = true end end
            for _, r in ipairs(all) do
                if r.kind == "spec" and not shownSpec[r.spec] then hidden[#hidden + 1] = r end
            end
        end
    end
    if #rows == 0 then return nil end

    local lines = { { left = "Glass Gear", lc = C.title } }
    local offSpecVsCurrentGear, altVsLastSeen = false, false
    local function add(row)
        local right, rc = rightOf(row)
        local left = rowName(row)
        if row.emphasis then left = left .. "  " .. View.BADGE end
        lines[#lines + 1] = { left = left, right = right, lc = row.emphasis and C.current or C.spec, rc = rc }
    end
    -- The best upgrade among the folded specs: named on the folded line, and
    -- its warnings (set bonus, unscored effects, stale or estimated gear) kept
    -- with the shown rows' (PR #78 review).
    local best
    for _, h in ipairs(hidden) do
        if h.status == "upgrade" and (not best or (h.pct or 0) > (best.pct or 0)) then best = h end
    end
    local shown = {}
    for _, row in ipairs(rows) do shown[#shown + 1] = row end
    if best then shown[#shown + 1] = best end
    for i, row in ipairs(rows) do
        add(row)
        -- The folded specs, right under the current one; the best upgrade among them on the right.
        if i == 1 and #hidden > 0 then
            local text = #hidden == 1 and L["+ 1 other spec (hold %s)"]:format(KEY_NAME[settings.reveal])
                or L["+ %d other specs (hold %s)"]:format(#hidden, KEY_NAME[settings.reveal])
            local l = { left = text, lc = C.muted }
            if best then
                local right, rc = rightOf(best)
                l.right, l.rc = L["%s %s"]:format(specName(best.spec), right), rc
            end
            lines[#lines + 1] = l
        end
    end
    for _, row in ipairs(shown) do
        if row.kind == "alt" then
            if has(row.reasons, "BASELINE_FALLBACK") then altVsLastSeen = true end
        elseif not row.emphasis and has(row.reasons, "BASELINE_FALLBACK")
            and (row.status == "upgrade" or row.status == "no_upgrade") then
            offSpecVsCurrentGear = true
        end
    end
    for _, n in ipairs(notes(shown, (settings or {}).setBonusWarnings ~= false)) do
        lines[#lines + 1] = { left = n, lc = C.later }
    end
    -- Better gear already owned (GG-122): name it.
    for _, row in ipairs(rows) do
        local o = row.ownedBetter
        local name = o and o.link and o.link:match("%[(.-)%]")
        if name then
            lines[#lines + 1] = { left = L["You own better for %s: %s"]:format(specName(row.spec), name), lc = C.later }
        end
    end
    -- A spec compared with gear recorded too long ago says so (GG-108).
    local stale = {}
    for _, row in ipairs(shown) do
        if has(row.reasons, "BASELINE_STALE") then stale[#stale + 1] = rowName(row) end
    end
    if #stale > 0 then
        lines[#lines + 1] = { left = L["Gear recorded over 14 days ago: %s"]:format(table.concat(stale, ", ")), lc = C.later }
    end
    -- An alt that never played that spec with Glass Gear is compared with what
    -- AltStable last saw it wear (GG-203).
    if altVsLastSeen then
        lines[#lines + 1] = { left = L["Alts: compared with the gear AltStable last saw them wear"], lc = C.muted }
    end
    if not ctx.currentSpec then
        lines[#lines + 1] = { left = L["Current spec not set: /gg options"], lc = C.muted }
    end
    local footer = offSpecVsCurrentGear
        and L["Weighted item score \194\183 estimates \194\183 other specs vs current gear"]
        or L["Weighted item score \194\183 estimates"]
    lines[#lines + 1] = { left = footer, lc = C.muted }
    return lines
end

return View
