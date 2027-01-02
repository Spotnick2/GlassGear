------------------------------------------------------------
-- Data/Defaults.lua - Glass Gear's own default weights (GG-120,
-- docs/research/default-weights.md). Read-only data, never stored or synced.
--
--   Defaults.For(specKey)  -> profile (the engine's shape) | nil
--   Defaults.Any()         -> true when the table has any spec
--
-- A spec without an imported profile scores with its default, while
-- settings.defaults.enabled is on (Profiles.Effective). Any import replaces
-- it: nothing is merged, deleted or migrated. Results scored with one carry
-- the limitation DEFAULT_WEIGHTS: /gg, the profiles window and the comparison
-- name them (not the tooltip: GG-123, the owner's call), and protection is soft
-- (a default-based upgrade protects, a default-based "no upgrade" is unchecked,
-- never a reason for clear: Policy.Protection).
--
-- The numbers are in Data/DefaultWeights.lua, generated from WoWSims Forever's
-- preset weights by Tools/gen_default_weights.py, which also raises REVISION
-- (the profiles' version: answers built on the old table are never served
-- again after an update) and sets SOURCE, the profile's origin. A spec without
-- an entry keeps "no weights".
------------------------------------------------------------

local GG = GlassGear
local Defaults = {}
GG.Data.Defaults = Defaults

Defaults.REVISION = 0
Defaults.SOURCE = nil       -- e.g. "WoWSims Forever v1.0.185, wowsims.com/forever"

-- [specKey] = { weights = { Token = number, ... }, missing = { Token, ... } | nil,
--               source = string | nil }
-- missing: a stat that matters to the spec but has no usable weight. An item
-- with it says "Not scored" (WEIGHT_MISSING).
-- source: where this spec's weights come from, when it isn't Defaults.SOURCE.
Defaults.SPECS = {}

function Defaults.Any() return next(Defaults.SPECS) ~= nil end

function Defaults.For(specKey)
    local d = type(specKey) == "string" and Defaults.SPECS[specKey]
    if type(d) ~= "table" or type(d.weights) ~= "table" then return nil end
    local weights = {}
    for token, v in pairs(d.weights) do weights[token] = v end
    local missing = {}
    for i, token in ipairs(d.missing or {}) do missing[i] = token end
    return { id = "default:" .. specKey, version = "defaults-" .. Defaults.REVISION, specKey = specKey,
        name = GG.L["Glass Gear default weights"], origin = d.source or Defaults.SOURCE or GG.L["Glass Gear default weights"],
        source = "default", updatedAt = nil,
        weights = weights, ignored = {}, ignoredTokens = {}, missing = missing, armor = nil }
end

return Defaults
