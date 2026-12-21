-- Record-level helpers around the reducer: the merged config, world points for targets, and recording jumps.
-- Heist.at builds a recording heist by feeding the reducer the same events a crew would send, so every jump is a
-- reachable state. Steps that need the world (the client creating the train, the train coming to a stop) cannot be
-- replayed synchronously: Heist.at stops there and Heist.advance continues once the world has caught up.

local Core = require 'core.reducer'
local Machine = require 'core.machine'
local Claims = require 'core.claims'
local Layout = require 'core.layout'
local Geometry = require 'core.geometry'
local Planner = require 'core.planner'

local Heist = {}

-- ServerConfig plus the shared Config (Layout, Visuals, Colours, Models...). The key sets do not overlap.
function Heist.config(server, shared)
    local cfg = {}
    for k, v in pairs(shared) do cfg[k] = v end
    for k, v in pairs(server) do cfg[k] = v end
    return cfg
end

local function spot(routes, id)
    local s = id and routes.spots[id]
    return s and { x = s.pos.x, y = s.pos.y, z = s.pos.z, flat = true }
end

-- World point a player must be near for `action` on `target`. Ground spots (contact, terminal, buyer) are flat:
-- clients snap their props to the ground, so only the horizontal distance counts.
-- poseOf(heist, car) -> { pos, rot } | nil; car 0 is the engine.
function Heist.point(h, target, action, cfg, routes, poseOf)
    local contact = type(target) == 'string' and target:match('^contact:(.+)$')
    if contact then return cfg.Contacts[contact] and spot(routes, cfg.Contacts[contact].spot) end
    if not h then return nil end
    if target == 'terminal' then return spot(routes, cfg.Depots[h.plan.depot].spot) end
    if target == 'buyer' then return spot(routes, cfg.Buyers[h.plan.buyer].spot) end
    if h.train.status ~= 'live' then return nil end
    if target == 'train' then
        local engine = poseOf(h, 0)
        return engine and Geometry.vec(engine.pos.x, engine.pos.y, engine.pos.z)
    end
    local unit = h.units[Layout.parseLoot(target) or target]
    local car, offset = Layout.point(cfg.Layout, action, target, unit, #h.train.cars)
    local pose = car and poseOf(h, car)
    return pose and Geometry.toWorld(pose.pos, pose.rot, offset)
end

local function ctxAt(actor, point)
    return { src = actor.src, cid = actor.cid, name = actor.name, dead = false, pos = point and { x = point.x, y = point.y, z = point.z } }
end

local function beginEvent(h, action, target, actor, env)
    return { type = 'begin', action = action, target = target, ctx = ctxAt(actor, env.locate(target, action, h)) }
end

local function commitEvent(h, claim, actor, env)
    local result = claim.action == 'hack' and { rotations = h.hack.solution } or nil
    return { type = 'commit', token = claim.token, result = result, ctx = ctxAt(actor, env.locate(claim.target, claim.action, h)) }
end

local function drive(h, nextEvent, env)
    local now = env.now
    for _ = 1, 500 do
        local ev, delay = nextEvent(h, now)
        if not ev then return h end
        now = now + math.max(0, delay or 0)
        local ok, reply, _, after = Core.step(h, ev, setmetatable({ now = now }, { __index = env }))
        if not ok or not reply.ok then return nil, ('%s refused: %s'):format(ev.type, tostring(reply.reason)) end
        h = after
    end
    return nil, 'replay did not settle'
end

-- A recording heist at `stage`, or as close as events alone can bring it (intercept with the train wanted).
-- env.economy must be the economy the heist will use (Rules.resolve('recording', ...).economy).
function Heist.at(stage, opts, env)
    local goal = Machine.index(stage)
    if not goal or stage == 'done' then return nil, 'invalid stage' end
    local actor = { cid = opts.cid, src = opts.src, name = opts.name }
    return drive(nil, function(h, now)
        if not h then
            local contact, depot = Planner.placeFor(env.config, opts.point)
            return {
                type = 'accept', id = opts.id, seed = opts.seed, mode = 'recording', contact = contact, facts = {},
                ctx = ctxAt(actor, env.locate('contact:' .. contact, nil, nil)),
                opts = {
                    depot = depot, point = opts.point, variation = opts.variation, mode = opts.mode, guards = opts.guards,
                    secured = opts.secured, count = opts.count, cargo = opts.cargo, skill = opts.skill, economy = opts.economy,
                    spawnAt = goal > Machine.index('chase') and 'stop' or nil,
                },
            }, 0
        end
        local claim = Claims.of(h, actor.cid, now)
        if claim then return commitEvent(h, claim, actor, env), claim.minAt - now end
        if Machine.index(h.stage) >= goal then return nil end
        if h.stage == 'contract' then return { type = 'start', ctx = ctxAt(actor) }, 0 end
        if h.stage == 'hack' then return beginEvent(h, 'hack', 'terminal', actor, env), 0 end
        if h.stage == 'intercept' and h.train.status == 'virtual' then
            return { type = 'tick', obs = {} }, h.timers.eta - now
        end
    end, env)
end

local function lootNext(actor, env)
    return function(h, now)
        local claim = Claims.of(h, actor.cid, now)
        if claim then return commitEvent(h, claim, actor, env), claim.minAt - now end
        if h.stage ~= 'stopped' then return nil end
        local keys = {}
        for key, u in pairs(h.units) do
            if u.kind == 'secured' then keys[#keys + 1] = key end
        end
        table.sort(keys)
        for _, key in ipairs(keys) do
            local u = h.units[key]
            if u.state == 'sealed' then return beginEvent(h, u.tier == 'high' and 'thermite' or 'cut', key, actor, env), 0 end
            if u.state == 'burning' then return { type = 'tick', obs = {} }, (h.timers['burn:' .. key] or now) - now end
            if u.state == 'cut' then return beginEvent(h, 'open', key, actor, env), 0 end
            for i, slot in ipairs(u.loot) do
                if slot.state == 'available' then return beginEvent(h, 'grab', Layout.lootKey(key, i), actor, env), 0 end
            end
            if u.search == 'pending' then return beginEvent(h, 'search', key, actor, env), 0 end
        end
        return { type = 'tick', obs = {} }, 0
    end
end

function Heist.advance(h, goal, actor, env)
    local g = Machine.index(goal)
    if h.stage == 'chase' and g > Machine.index('chase') and h.train.status == 'live' then
        local sent = false
        return drive(h, function()
            if sent then return nil end
            sent = true
            return { type = 'admin_brake' }, 0
        end, env)
    end
    if h.stage == 'stopped' and g > Machine.index('stopped') then
        return drive(h, lootNext(actor, env), env)
    end
    return h
end

return Heist
