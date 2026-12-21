-- Net.handle(name, schema, fn): the one boundary for client requests. In order: resolve the player and citizenid,
-- rate-limit per (source, name) with a token bucket, check payload types and enums against `schema`, compare `h` with
-- the active heist (`stale` on mismatch), build ctx and call fn(ctx, payload). Callback or event is inferred from
-- core/const.lua. fn's return value is the callback reply; events drop it.
-- schema: { field = 'string'|'number'|'integer'|'table'|'boolean'|'any' (prefix '?' for optional) | enumSet }.

local Const = require 'core.const'

local R = Const.Reason

local Net = {}

local isCallback = {}
for _, name in pairs(Const.Callback) do isCallback[name] = true end

local LIMITS = {
    default = { burst = 6, perSec = 3 },
    [Const.Event.reportGunfire] = { burst = 2, perSec = 0.5 },
    [Const.Callback.contractInfo] = { burst = 4, perSec = 1 },
    [Const.Callback.adminInvoke] = { burst = 6, perSec = 2 },
}

local MAX_STRING = 64

local buckets = {}
local active = function() return nil end

function Net.init(activeHeist)
    active = activeHeist
end

function Net.forget(src)
    buckets[src] = nil
end

local function allow(src, name)
    local limit = LIMITS[name] or LIMITS.default
    local now = GetGameTimer()
    local mine = buckets[src] or {}
    buckets[src] = mine
    local b = mine[name] or { tokens = limit.burst, at = now }
    mine[name] = b
    b.tokens = math.min(limit.burst, b.tokens + (now - b.at) / 1000 * limit.perSec)
    b.at = now
    if b.tokens < 1 then return false end
    b.tokens = b.tokens - 1
    return true
end

local function fits(spec, v)
    if type(spec) == 'table' then return v ~= nil and spec[v] ~= nil end
    local optional = spec:sub(1, 1) == '?'
    local kind = optional and spec:sub(2) or spec
    if v == nil then return optional end
    if kind == 'any' then return true end
    if kind == 'integer' then return math.type(v) == 'integer' or (type(v) == 'number' and v == math.floor(v)) end
    if type(v) ~= kind then return false end
    return kind ~= 'string' or #v <= MAX_STRING
end

local function valid(schema, payload)
    if not schema then return true end
    if type(payload) ~= 'table' then return false end
    for field, spec in pairs(schema) do
        if not fits(spec, payload[field]) then return false end
    end
    return true
end

function Net.player(src)
    local ok, player = pcall(function() return exports.qbx_core:GetPlayer(src) end)
    local data = ok and player and player.PlayerData
    if not data or not data.citizenid then return nil end
    local info = data.charinfo
    local name = info and info.firstname and ('%s %s'):format(info.firstname, info.lastname or '') or GetPlayerName(src)
    return data.citizenid, name
end

function Net.ctx(src)
    local cid, name = Net.player(src)
    if not cid then return nil end
    local ped = GetPlayerPed(src)
    return {
        src = src, cid = cid, name = name, now = GetGameTimer(),
        pos = ped ~= 0 and GetEntityCoords(ped) or nil, dead = Player(src).state.isDead == true,
    }
end

local function run(name, schema, fn, src, payload)
    if not allow(src, name) then return { ok = false, reason = R.rate } end
    if not valid(schema, payload) then return { ok = false, reason = R.invalid } end
    local ctx = Net.ctx(src)
    if not ctx then return { ok = false, reason = R.not_crew } end
    if schema and schema.h then
        local h = active()
        if not h or h.stage == 'done' or h.id ~= payload.h then return { ok = false, reason = R.stale } end
    end
    local ok, reply = pcall(fn, ctx, payload or {})
    if not ok then
        print(('^1[spacex-train-heist] %s failed: %s^0'):format(name, reply))
        return { ok = false, reason = R.invalid }
    end
    return reply
end

function Net.handle(name, schema, fn)
    if isCallback[name] then
        lib.callback.register(name, function(src, payload) return run(name, schema, fn, src, payload) end)
    else
        RegisterNetEvent(name, function(payload) run(name, schema, fn, source, payload) end)
    end
end

return Net
