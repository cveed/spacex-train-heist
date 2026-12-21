local Const = require 'core.const'
local Core = require 'core.reducer'
local Heist = require 'core.heist'
local Net = require 'server.net'
local World = require 'server.world'
local Runtime = require 'server.runtime'
local Economy = require 'server.economy'
local Dispatch = require 'server.dispatch'
local Cooldowns = require 'server.cooldowns'
local Admin = require 'server.admin'

local C, E, R = Const.Callback, Const.Event, Const.Reason

local TICK_MS = 250
local GUARD_HIT_MS = 1000     -- one guard_hit per attacker and guard per second; weaponDamageEvent fires per hit

local cfg = Heist.config(ServerConfig, Config)
local routes = require 'data.routes'

World.init(cfg, routes, function(ev) return (Runtime.step(ev)) end)
Runtime.init(cfg, routes)
Dispatch.init(cfg)
Net.init(function() return Runtime.heist end)

local function policeOnDuty()
    local ok, n = pcall(function() return exports.qbx_core:GetDutyCountType(cfg.Contract.policeJobType or 'leo') end)
    return ok and type(n) == 'number' and n or 0
end

local function facts(cid)
    return { police = policeOnDuty(), cooldownMs = Cooldowns.remainingMs(cid) }
end

local function stepReply(ev)
    local _, reply = Runtime.step(ev)
    return reply
end

Net.handle(C.hello, nil, function(ctx)
    local h = Runtime.heist
    if not h or h.stage == 'done' or not h.crew[ctx.cid] then return nil end
    if not Runtime.step({ type = 'hello', ctx = ctx }) then return nil end
    return Runtime.view(ctx.cid)
end)

Net.handle(C.contractInfo, { contact = 'string' }, function(ctx, p)
    local contact = cfg.Contacts[p.contact]
    if not contact then return { ok = false, reason = R.invalid } end
    local reply = Core.availability(Runtime.heist, { ctx = ctx, facts = facts(ctx.cid) }, Runtime.env(Economy))
    reply.depots = {}
    for i, id in ipairs(contact.depots) do reply.depots[i] = cfg.Depots[id].label end
    reply.card = cfg.Contract.giveHackItem == true
    return reply
end)

Net.handle(C.contractAccept, { contact = 'string' }, function(ctx, p)
    return stepReply({
        type = 'accept', id = ('TH-%06X'):format(math.random(0, 0xFFFFFF)), seed = math.random(1, 0x7FFFFFFF),
        contact = p.contact, ctx = ctx, facts = facts(ctx.cid),
    })
end)

Net.handle(C.contractJoin, { h = 'string' }, function(ctx)
    return stepReply({ type = 'join', ctx = ctx, facts = facts(ctx.cid) })
end)

Net.handle(C.contractStart, { h = 'string' }, function(ctx)
    return stepReply({ type = 'start', ctx = ctx })
end)

Net.handle(C.contractLeave, { h = 'string' }, function(ctx)
    local reply = stepReply({ type = 'leave', ctx = ctx })
    if reply.ok then Runtime.release(ctx.src) end
    return reply
end)

Net.handle(C.inspect, { h = 'string', slot = 'string' }, function(ctx, p)
    return stepReply({ type = 'inspect', slot = p.slot, ctx = ctx })
end)

Net.handle(C.begin, { h = 'string', action = Const.Action, target = 'string' }, function(ctx, p)
    return stepReply({ type = 'begin', action = p.action, target = p.target, ctx = ctx })
end)

Net.handle(C.commit, { token = 'string', result = '?any' }, function(ctx, p)
    return stepReply({ type = 'commit', token = p.token, result = p.result, ctx = ctx })
end)

Net.handle(E.started, { token = 'string', net = 'number' }, function(ctx, p)
    Runtime.step({ type = 'started', token = p.token, net = p.net, ctx = ctx })
end)

Net.handle(E.cancel, { token = 'string', reason = '?string' }, function(ctx, p)
    Runtime.step({ type = 'cancel', token = p.token, ctx = ctx })
end)

Net.handle(E.reportGunfire, { h = 'string' }, function(ctx)
    Runtime.step({ type = 'gunfire', ctx = ctx })
end)

Net.handle(E.trainFailed, { h = 'string', attempt = 'integer', code = '?string' }, function(ctx, p)
    print(('[spacex-train-heist] %s train attempt %d failed on %d: %s'):format(p.h, p.attempt, ctx.src, tostring(p.code)))
    Runtime.step({ type = 'train_failed', src = ctx.src, attempt = math.tointeger(p.attempt) })
end)

Net.handle(E.trainRegistered, { h = 'string', attempt = 'integer', engine = 'integer', cars = 'table' }, function(ctx, p)
    local ev, why = World.validate(Runtime.heist, ctx.src, p)
    if not ev then
        print(('[spacex-train-heist] %s train from %d refused: %s'):format(p.h, ctx.src, why))
        World.refuse(ctx.src, p)
        Runtime.step({ type = 'train_failed', src = ctx.src, attempt = math.tointeger(p.attempt) })
        return
    end
    if Runtime.step(ev) then
        World.adopt(Runtime.heist)
    else
        World.refuse(ctx.src, p)
    end
end)

local hits, hitsFor = {}, nil
AddEventHandler('weaponDamageEvent', function(sender, data)
    local h = Runtime.heist
    if not h or h.stage == 'done' or type(data) ~= 'table' then return end
    if hitsFor ~= h.id then hits, hitsFor = {}, h.id end
    local attacker = tonumber(sender)
    local victims = type(data.hitGlobalIds) == 'table' and data.hitGlobalIds or { data.hitGlobalId }
    for _, net in ipairs(victims) do
        for _, g in ipairs(h.guards) do
            if g.net == net and not g.dead then
                local key, now = ('%s:%d'):format(attacker, g.id), GetGameTimer()
                if not hits[key] or now - hits[key] >= GUARD_HIT_MS then
                    hits[key] = now
                    Runtime.step({ type = 'guard_hit', src = attacker, guard = g.id })
                end
            end
        end
    end
end)

AddEventHandler('playerDropped', function()
    local src = source
    Net.forget(src)
    Runtime.dropped(src)
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(src)
    Runtime.dropped(src)
end)

AddEventHandler('onResourceStop', function(name)
    if name == GetCurrentResourceName() then Runtime.stop() end
end)

World.sweep(nil)
World.clearKeys()
World.publishStatic()
Admin.init(cfg, routes)

CreateThread(function()
    while true do
        Wait(TICK_MS)
        local ok, err = pcall(Runtime.tick)
        if not ok then print(('^1[spacex-train-heist] tick failed: %s^0'):format(err)) end
    end
end)
