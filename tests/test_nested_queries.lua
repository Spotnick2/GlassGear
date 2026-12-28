------------------------------------------------------------
-- test_nested_queries.lua - #106: another addon hooks C_Item.GetItemInfo and
-- builds a hidden tooltip the first time it sees an item. That tooltip runs
-- our post-call inside our own query: evaluating it there started a bag scan
-- inside the bag scan, once per item ("C stack overflow" at login).
------------------------------------------------------------

dofile("tests/wow_stubs.lua")
dofile("tests/harness.lua")

local INT = "ITEM_MOD_INTELLECT_SHORT"
local LOCS = { "HEAD", "SHOULDER", "WAIST", "LEGS", "FEET", "WRIST", "HAND", "CHEST", "CLOAK", "FINGER" }
local WORN = { 1, 3, 6, 7, 8, 9, 10, 5, 15, 11 }
local function gear(id, i, int)
    WoW.items[id] = { name = "Item " .. id, equipLoc = "INVTYPE_" .. LOCS[i], classID = 4,
        subclassID = i >= 9 and 0 or 1, stats = { [INT] = int } }
end
WoW.bags[0], WoW.equipped = {}, {}
for i = 1, #LOCS do
    gear(500 + i, i, 10)
    WoW.equipped[WORN[i]] = 500 + i
    for copy = 0, 2 do
        local id = 100 + copy * 10 + i
        gear(id, i, 11 + copy)
        WoW.bags[0][copy * 10 + i] = { itemID = id, isBound = true }
    end
end

-- The other addon: once per item, a hidden tooltip, then whatever `inside` does.
local real = C_Item.GetItemInfo
local seen, depth, deepest, hidden = {}, 0, 0, {}
local inside
C_Item.GetItemInfo = function(item, ...)
    local out = { n = select("#", real(item, ...)), real(item, ...) }
    local id = tonumber(tostring(item):match("item:(%d+)") or item)
    if id and out[1] and not seen[id] then
        seen[id] = true
        depth = depth + 1
        deepest = math.max(deepest, depth)
        local tip = WoW.newTooltip("OtherAddonScanner")
        tip.hooks = 0
        function tip:HookScript() self.hooks = self.hooks + 1 end
        hidden[#hidden + 1] = tip
        WoW.showItem(tip, { type = 0, id = id, hyperlink = "item:" .. id })
        if inside then inside(id) end
        depth = depth - 1
    end
    return unpack(out, 1, out.n)
end
local function forget() seen, deepest, hidden = {}, 0, {} end

local GG = WoW.loadAddon()
local api = GG.API
check(#hidden >= 30, "(the other addon built a tooltip for each bag item: " .. #hidden .. ")")
eq(GG.Owned.scans, 1, "login: one bag scan, whatever is built meanwhile")
eq(deepest, 1, "...no tooltip of ours nests another")
local rows, hooks = 0, 0
for _, t in ipairs(hidden) do rows, hooks = rows + #t.lines - 1, hooks + t.hooks end
eq(rows, 0, "a tooltip built during our query gets no rows")
eq(hooks, 0, "...and isn't followed as an open one (the reveal key, GG-123)")
eq(#GG.Owned.Items(), 30, "the bag index is whole")

SlashCmdList.GLASSGEAR("spec 1 PRIEST.SHADOW")
SlashCmdList.GLASSGEAR('import PRIEST.SHADOW ( Pawn: v1: "Shadow": Class=Priest, Intellect=1 )')
WoW.flush()

-- A visible tooltip, first seen now: its rows, and still nothing nested.
forget()
local tip = WoW.newTooltip("GameTooltip")
WoW.showItem(tip, { type = 0, id = 101, hyperlink = "item:101" })
check(#tip.lines > 1, "a tooltip the player opens still gets its rows")
eq(deepest, 1, "...and evaluating it nests nothing")

-- Another addon asking the API from inside our query: not ready, never kept.
forget()
api._cache.clear()
local mid, protect
inside = function(id)
    if mid then return end
    mid = api.Evaluate({ item = "item:" .. id, scope = "current" })
    protect = api.AssessProtection("item:" .. id)
end
-- (the best of the three copies in the bags: a lesser one reads "owned better")
local answer = api.Evaluate({ item = "item:122", scope = "current" })
inside = nil
eq(mid and mid.status, "unknown", "asked during our query: unknown")
eq(mid and mid.results[1].reasons[1], "NOT_READY", "...NOT_READY, so it is asked again")
eq(protect and protect.verdict .. " " .. protect.reasons[1], "unknown NOT_READY", "protection too: unknown, the item is kept")
eq(answer.results[1].status, "upgrade", "the outer answer is the real one")
eq(api.Evaluate({ item = "item:122", scope = "current" }).results[1].status, "upgrade", "...and so is the next")

-- Each query that hands a link to the game is covered, and gives its answer.
for name, call in pairs({
    ItemFacts = function() return GG.Compat.ItemFacts("item:103").ready end,
    ItemName = function() return GG.Compat.ItemName("item:103") == "Item 103" end,
    ItemLoaded = function() return GG.Compat.ItemLoaded(103) end,
    BindType = function() GG.Compat.BindType("item:103"); return true end,
}) do
    forget()
    local during
    inside = function() during = GG.Compat.Asking() end
    check(call(), name .. ": its answer comes through")
    eq(during, true, name .. ": counts as our query while it runs")
    eq(GG.Compat.Asking(), false, name .. ": and no longer after it")
end

-- A failed query doesn't leave the addon mute, not even for its own frame:
-- the next bag buttons still get their answers.
forget()
inside = function() error("other addon") end
local ok, err = pcall(GG.Compat.ItemFacts, "item:104")
check(not ok and tostring(err):find("other addon", 1, true) ~= nil, "a query's error is still raised, with its message")
inside = nil
eq(GG.Compat.Asking(), false, "a failed query is over at once, in the same frame")
eq(api.Evaluate({ item = "item:124", scope = "current" }).results[1].status, "upgrade", "...and answers go on")

done("test_nested_queries")
