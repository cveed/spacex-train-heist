-- The one Heist record and everything around a step: the env, a lock so steps never interleave, effects,
-- convergence, publication and crew views. Core.step stays the only writer of the record.

local Const = require 'core.const'
local Core = require 'core.reducer'
local Heist = require 'core.heist'
local Machine = require 'core.machine'
local Rules = require 'core.rules'
local Rng = require 'core.rng'
local Sandbox = require 'core.sandbox'
local Views = require 'core.views'
local World = require 'server.world'
local Economy = require 'server.economy'
local Dispatch = require 'server.dispatch'
local Cooldowns = require 'server.cooldowns'

local R = Const.Reason

local Runtime = {
    heist = nil,   -- the record, kept after `done` until the next accept so late requests read `stale`
    goal = nil,
}

local cfg, routes, rng
local sandbox
local busy = false
local pushed = {}

function Runtime.init(config, routeData)
    cfg, routes = config, routeData
    rng = Rng.new(os.time() * 7919 + GetGameTimer())
end

local function locate(target, action, h)
    return Heist.point(h, target, action, cfg, routes, World.poseOf)
end

local function economyOf(h)
    if h and h.rules.economy == 'sandbox' and sandbox then return sandbox end
    return Economy
end

function Runtime.env(economy)
    return {
        now = GetGameTimer(), rng = rng, economy = economy or economyOf(Runtime.heist),
        config = cfg, routes = routes, locate = locate,
    }
end

-- Runs fn with the lock held, so no two steps interleave even if an export yields. Returns pcall's results.
local function locked(fn, ...)
    while busy do Wait(0) end
    busy = true
    local result = table.pack(pcall(fn, ...))
    busy = false
    if not result[1] then print(('^1[spacex-train-heist] %s^0'):format(result[2])) end
    return table.unpack(result, 1, result.n)
end

local function online(h)
    local out = {}
    for cid, m in pairs(h.crew) do
        if m.src then out[cid] = m.src end
    end
    return out
end

local function leaderSrc(h)
    local m = h.crew[h.leader]
    return m and m.src
end

local function send(h, alertCode, preview)
    local alert = Dispatch.alert(alertCode, World.alertCoords(h, alertCode), h.id)
    if not preview then return Dispatch.send(alert) end
    local to = leaderSrc(h)
    if to then Dispatch.send(alert, to) end
end

local function apply(h, fx, now)
    for _, e in ipairs(fx) do
        if e.type == 'dispatch' then
            send(h, e.code, e.preview or h.rules.dispatch == 'preview')
        elseif e.type == 'toast' then
            local toast = { kind = e.kind, title = e.title, text = e.text, icon = e.icon, value = e.value }
            local targets = e.to == 'crew' and online(h) or { h.crew[e.to] and h.crew[e.to].src }
            for _, src in pairs(targets) do TriggerClientEvent(Const.Event.toast, src, toast) end
        elseif e.type == 'cooldown' then
            Cooldowns.apply(e)
        elseif e.type == 'audit' then
            print(('[spacex-train-heist] %s'):format(e.text))
        elseif e.type == 'summary' then
            local summary = Views.summary(h, cfg, now)
            for _, src in pairs(online(h)) do TriggerClientEvent(Const.Event.summary, src, summary) end
        end
    end
end

local function viewKey(h, now)
    local bucket = h.stage == 'intercept' and now // cfg.Train.blip.refreshMs or 0
    return ('%s:%d:%d'):format(h.id, h.rev, bucket)
end

local function pushViews(h)
    if not h then return end
    local env = Runtime.env()
    local key = viewKey(h, env.now)
    for cid, m in pairs(h.crew) do
        if m.src and pushed[m.src] ~= key then
            pushed[m.src] = key
            TriggerClientEvent(Const.Event.crewView, m.src, Views.crew(h, cid, env))
        end
    end
end

function Runtime.view(cid)
    local h = Runtime.heist
    local m = h and h.crew[cid]
    if not m then return nil end
    local env = Runtime.env()
    if m.src then pushed[m.src] = viewKey(h, env.now) end
    return Views.crew(h, cid, env)
end

function Runtime.release(src)
    pushed[src] = nil
    TriggerClientEvent(Const.Event.crewView, src, false)
end

function Runtime.sync()
    local h = Runtime.heist
    World.converge(h)
    World.publish(h)
    pushViews(h)
end

-- A contract taken through the network is live: its fee and card never come from a previous recording's sandbox.
local function step(ev, economy)
    local before = Runtime.heist
    local env = Runtime.env(economy or (ev.type == 'accept' and Economy or nil))
    local ok, reply, fx, after = Core.step(before, ev, env)
    if ok then
        Runtime.heist = after
        if ev.type == 'accept' and after.mode == 'live' then sandbox = nil end
        apply(after, fx, env.now)
    end
    return ok, reply
end

function Runtime.step(ev, economy)
    local pass, ok, reply = locked(step, ev, economy)
    if not pass then ok, reply = false, { ok = false, reason = R.invalid } end
    Runtime.sync()
    return ok, reply
end

function Runtime.tick()
    local h = Runtime.heist
    if h and h.stage ~= 'done' then
        Runtime.step({ type = 'tick', obs = World.observe(h) })
        Runtime.advance()
    else
        Runtime.sync()
    end
end

function Runtime.memberBySrc(src)
    local h = Runtime.heist
    if not h then return nil end
    for cid, m in pairs(h.crew) do
        if m.src == src then return cid, m end
    end
end

function Runtime.dropped(src)
    pushed[src] = nil
    local h = Runtime.heist
    local cid = h and h.stage ~= 'done' and Runtime.memberBySrc(src)
    if cid then Runtime.step({ type = 'dropped', cid = cid }) end
end

-- Resource stop: done `system` and converge to nothing in this same call (no waiting while stopping).
function Runtime.stop()
    local h = Runtime.heist
    if h and h.stage ~= 'done' then
        busy = false
        local ok, err = pcall(step, { type = 'system' })
        if not ok then print(('^1[spacex-train-heist] stop failed: %s^0'):format(err)) end
    end
    World.shutdown()
end

function Runtime.record(stage, opts, goal)
    local current = Runtime.heist
    if current and current.stage ~= 'done' and current.mode == 'live' then return nil, 'a live heist is running' end
    local pass, h, why = locked(function()
        if current and current.stage ~= 'done' then step({ type = 'admin_reset' }) end
        local rules = Rules.resolve('recording', cfg, opts)
        local economy = rules.economy == 'live' and Economy or Sandbox.new()
        local rec, err = Heist.at(stage, opts, Runtime.env(economy))
        if not rec then return nil, err end
        Runtime.heist, sandbox = rec, economy ~= Economy and economy or nil
        Runtime.goal = nil
        if Machine.index(rec.stage) < Machine.index(stage) then
            Runtime.goal = { h = rec.id, stage = stage, actor = goal.actor, arrive = goal.arrive, fail = goal.fail }
        end
        return rec
    end)
    Runtime.sync()
    if not pass then return nil, tostring(h) end
    if h and not Runtime.goal and goal.arrive then goal.arrive(h) end
    return h, why
end

function Runtime.advance()
    local goal, h = Runtime.goal, Runtime.heist
    if not goal then return end
    if not h or h.id ~= goal.h or h.stage == 'done' then
        Runtime.goal = nil
        return
    end
    if Machine.index(h.stage) >= Machine.index(goal.stage) then
        Runtime.goal = nil
        if goal.arrive then goal.arrive(h) end
        return
    end
    local pass, after, why = locked(function()
        if Runtime.heist ~= h then return Runtime.heist end
        return Heist.advance(h, goal.stage, goal.actor, Runtime.env())
    end)
    if pass and after then
        Runtime.heist = after
    else
        Runtime.goal = nil
        if goal.fail then goal.fail(pass and why or tostring(after)) end
    end
    Runtime.sync()
end

return Runtime
