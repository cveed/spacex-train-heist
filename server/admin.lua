-- One registry of { name, label, group, params, run } entries. lib.addCommand registers each, and the panel
-- (/thadmin) renders forms from the same registry through th:admin:registry and th:admin:invoke. Every entry point
-- checks ServerConfig.Admin.enabled and the ACE, parses args against params, logs an audit line, then runs.
-- params use the panel's shape: { name, label, type = number|string|select|bool, options, default, optional, min, max }.

local Const = require 'core.const'
local Heist = require 'core.heist'
local Layout = require 'core.layout'
local Geometry = require 'core.geometry'
local Net = require 'server.net'
local Runtime = require 'server.runtime'
local World = require 'server.world'
local Dispatch = require 'server.dispatch'

local Admin = {}

local cfg, routes
local registry, byName = {}, {}
local current
local seq = 0

local function sortedKeys(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = tostring(k) end
    table.sort(out)
    return out
end

local function notify(src, ok, msg)
    TriggerClientEvent('ox_lib:notify', src, {
        title = 'Train heist', description = msg, type = ok and 'success' or 'error', duration = 6000,
    })
end

local function teleport(src, p, heading)
    TriggerClientEvent(Const.Event.adminTeleport, src, { coords = { x = p.x, y = p.y, z = p.z }, heading = heading })
end

-- A point offset in the frame of something at `pos` facing `heading` (x right, y forward, z up).
local function offset(pos, heading, x, y, z)
    return Geometry.toWorld(pos, Geometry.vec(0, 0, heading or 0), Geometry.vec(x, y, z))
end

local function atSpot(id)
    local s = routes.spots[id]
    if not s then return nil end
    local w = s.pos.w or 0
    return offset(s.pos, w, 0, 1.5, 0.5), (w + 180) % 360
end

-- Beside the track at an interception point, within creator range of both spawns.
local function atZone(pointId)
    local point = routes.points[pointId]
    if not point then return nil end
    return offset(point.stop, point.heading, 6, 0, 1), point.heading
end

local function besideCar(h, car, side)
    local pose = h and h.train.status == 'live' and World.poseOf(h, car)
    if not pose then return nil end
    return Geometry.toWorld(pose.pos, pose.rot, Geometry.vec(side, 0, 1)), pose.rot.z
end

local function running()
    local h = Runtime.heist
    if h and h.stage ~= 'done' then return h end
end

local function options(over)
    local out = {}
    for k, v in pairs(current or cfg.Admin.defaults) do out[k] = v end
    out.economy = nil -- only an explicit /thstart may ask for live; jumps fast-forward grants and must stay sandboxed
    for k, v in pairs(over or {}) do out[k] = v end
    out.seed = out.seed or math.random(1, 0x7FFFFFFF)
    return out
end

local function landing(h, stage)
    if stage == 'contract' then return atSpot(cfg.Contacts[h.plan.contact].spot) end
    if stage == 'hack' then return atSpot(cfg.Depots[h.plan.depot].spot) end
    return atZone(h.plan.point)
end

local function jump(src, stage, over, arrive)
    local cid, name = Net.player(src)
    if not cid then return false, 'No character loaded.' end
    local opts = options(over)
    current = opts
    seq = seq + 1
    local full = { id = ('TH-REC-%d'):format(seq), cid = cid, src = src, name = name }
    for k, v in pairs(opts) do full[k] = v end
    local h, err = Runtime.record(stage, full, {
        actor = { cid = cid, src = src, name = name }, arrive = arrive,
        fail = function(why) notify(src, false, ('Jump to %s stopped: %s'):format(stage, tostring(why))) end,
    })
    if not h then return false, ('Could not build the scene: %s'):format(tostring(err)) end
    local p, heading = landing(h, stage)
    if p then teleport(src, p, heading) end
    local waiting = h.stage ~= stage and (' (continuing to %s once the train is up)'):format(stage) or ''
    return true, ('%s seed %d at %s%s'):format(h.id, opts.seed, h.stage, waiting)
end

local function adminStep(ev)
    if not running() then return false, 'No heist is running.' end
    local ok, reply = Runtime.step(ev)
    if not ok or reply.ok == false then return false, ('Refused: %s'):format(tostring(reply.reason)) end
    return true, reply
end

local function gotoTarget(h, target, arg)
    local plan = h and h.plan
    if target == 'contact' then
        local id = arg or (plan and plan.contact) or sortedKeys(cfg.Contacts)[1]
        return cfg.Contacts[id] and atSpot(cfg.Contacts[id].spot)
    elseif target == 'depot' then
        local id = arg or (plan and plan.depot) or sortedKeys(cfg.Depots)[1]
        return cfg.Depots[id] and atSpot(cfg.Depots[id].spot)
    elseif target == 'zone' then
        return atZone(arg or (plan and plan.point) or cfg.Admin.defaults.point)
    elseif target == 'train' then
        return besideCar(h, 0, 4)
    elseif target == 'car' then
        return besideCar(h, tonumber(arg) or 1, 4)
    elseif target == 'container' then
        local key = arg or ''
        local p = h and h.units[key] and Heist.point(h, key, 'inspect', cfg, routes, World.poseOf)
        return p and Geometry.vec(p.x, p.y, p.z + 0.5)
    elseif target == 'buyer' then
        local id = arg or (plan and plan.buyer)
        return id and cfg.Buyers[id] and atSpot(cfg.Buyers[id].spot)
    end
end

local function snapshot()
    local h = Runtime.heist
    if not h then return {} end
    local claims = 0
    for _ in pairs(h.claims) do claims = claims + 1 end
    return {
        heist = h.id, stage = h.stage, mode = h.mode, outcome = h.outcome, point = h.plan.point,
        variation = h.train.variation, train = h.train.status, drive = h.train.drive, guards = #h.guards,
        alarm = h.threat.alarm, claims = claims, timers = sortedKeys(h.timers), seed = h.seed,
        goal = Runtime.goal and Runtime.goal.stage or nil,
    }
end

local function public()
    local out = {}
    for i, e in ipairs(registry) do out[i] = { name = e.name, label = e.label, group = e.group, params = e.params } end
    return out
end

local function open(src)
    TriggerClientEvent(Const.Event.adminOpen, src, { commands = public(), snapshot = snapshot() })
    return true, 'Panel opened.'
end

local function define()
    local stages = {}
    for _, s in ipairs(Const.StageOrder) do
        if s ~= 'done' then stages[#stages + 1] = s end
    end
    local points, variations, kinds = sortedKeys(routes.points), {}, {}
    for i, v in ipairs(cfg.Train.order) do variations[i] = tostring(v) end
    for i, e in ipairs(cfg.Cargo.loot) do kinds[i] = e.kind end
    local codes = sortedKeys(cfg.Dispatch.text)
    local slot = { name = 'slot', label = 'Container slot (c3s1)', type = 'string', optional = true }

    registry = {
        { name = 'thadmin', label = 'Open the panel', group = 'Panel', params = {}, run = open },
        { name = 'thstart', label = 'New recording heist', group = 'Scene', params = {
            { name = 'point', label = 'Interception point', type = 'select', options = points, optional = true },
            { name = 'variation', label = 'Train variation', type = 'select', options = variations, optional = true },
            { name = 'secured', label = 'Secured containers', type = 'number', min = 1, max = 6, optional = true },
            { name = 'guards', label = 'Guards', type = 'number', min = 0, max = 16, optional = true },
            { name = 'mode', label = 'Stop mode', type = 'select', options = { 'chase', 'signal' }, optional = true },
            { name = 'seed', label = 'Seed', type = 'number', min = 1, optional = true },
            { name = 'economy', label = 'Economy', type = 'select', options = { 'sandbox', 'live' }, optional = true },
        }, run = function(src, a)
            current = nil
            return jump(src, 'contract', {
                point = a.point, variation = tonumber(a.variation), secured = a.secured, guards = a.guards,
                mode = a.mode, seed = a.seed, economy = a.economy,
            })
        end },
        { name = 'thstage', label = 'Jump to a stage', group = 'Scene', params = {
            { name = 'stage', label = 'Stage', type = 'select', options = stages },
        }, run = function(src, a) return jump(src, a.stage) end },
        { name = 'thspawn', label = 'Spawn the train', group = 'Scene', params = {
            { name = 'point', label = 'Interception point', type = 'select', options = points, optional = true },
        }, run = function(src, a) return jump(src, 'chase', { point = a.point }) end },
        { name = 'thbuyer', label = 'Jump to the buyer', group = 'Scene', params = {}, run = function(src)
            return jump(src, 'escape', nil, function(h)
                local p, heading = atSpot(cfg.Buyers[h.plan.buyer].spot)
                if p then teleport(src, p, heading) end
                notify(src, true, 'At the buyer with a sandbox haul.')
            end)
        end },
        { name = 'threset', label = 'Reset the scene', group = 'Scene', params = {}, run = function()
            if running() then return adminStep({ type = 'admin_reset' }) end
            World.sweep(nil)
            World.clearKeys()
            return true, 'Nothing running; swept tagged entities.'
        end },
        { name = 'thgoto', label = 'Teleport', group = 'Move', params = {
            { name = 'target', label = 'Target', type = 'select',
              options = { 'contact', 'depot', 'zone', 'train', 'car', 'container', 'buyer' } },
            { name = 'arg', label = 'Car number, slot or id', type = 'string', optional = true },
        }, run = function(src, a)
            local p, heading = gotoTarget(Runtime.heist, a.target, a.arg)
            if not p then return false, ('No %s to go to.'):format(a.target) end
            teleport(src, p, heading)
            return true, 'Teleported.'
        end },
        { name = 'thboard', label = 'Board a carriage', group = 'Move', params = {
            { name = 'car', label = 'Carriage', type = 'number', min = 0, max = 12, optional = true },
        }, run = function(src, a)
            local h = running()
            local pose = h and h.train.status == 'live' and World.poseOf(h, a.car or 1)
            if not pose then return false, 'No train to board.' end
            teleport(src, Geometry.toWorld(pose.pos, pose.rot, Geometry.vec(0, 7.6, 1.6)), pose.rot.z)
            return true, 'Boarded.'
        end },
        { name = 'thstop', label = 'Pull the brake', group = 'Train', params = {}, run = function()
            return adminStep({ type = 'admin_brake' })
        end },
        { name = 'thresume', label = 'Resume the train', group = 'Train', params = {}, run = function()
            return adminStep({ type = 'admin_resume' })
        end },
        { name = 'thguards', label = 'Replace guards', group = 'Guards', params = {
            { name = 'guards', label = 'Count, passive or clear', type = 'string' },
        }, run = function(_, a)
            return adminStep({ type = 'admin_guards', guards = math.tointeger(tonumber(a.guards)) or a.guards })
        end },
        { name = 'thcargo', label = 'Re-roll cargo', group = 'Cargo', params = {
            { name = 'kind', label = 'Loot kind', type = 'select', options = kinds },
            { name = 'count', label = 'Secured containers', type = 'number', min = 1, max = 6, optional = true },
        }, run = function(_, a) return adminStep({ type = 'admin_cargo', kind = a.kind, count = a.count }) end },
        { name = 'thbreach', label = 'Reset a breach', group = 'Cargo', params = {
            slot, { name = 'method', label = 'Method', type = 'select', options = { 'grinder', 'thermite' }, optional = true },
        }, run = function(src, a)
            local ok, reply = adminStep({ type = 'admin_breach', slot = a.slot, method = a.method })
            if not ok then return ok, reply end
            local h = Runtime.heist
            local car, n = Layout.parseSlot(reply.slot)
            local pose = World.poseOf(h, car)
            if pose then
                local start = Layout.fromContainer(cfg.Layout, n, cfg.Layout.breachStart)
                teleport(src, Geometry.toWorld(pose.pos, pose.rot, start), pose.rot.z + cfg.Layout.slots[n].heading)
            end
            return true, ('%s reset to sealed.'):format(reply.slot)
        end },
        { name = 'thloot', label = 'Reset loot', group = 'Cargo', params = { slot }, run = function(_, a)
            local ok, reply = adminStep({ type = 'admin_loot', slot = a.slot })
            if not ok then return ok, reply end
            return true, ('%s open with fresh loot.'):format(reply.slot)
        end },
        { name = 'thdispatch', label = 'Preview an alert', group = 'Dispatch', params = {
            { name = 'code', label = 'Alert', type = 'select', options = codes, optional = true },
        }, run = function(src, a)
            local code = a.code or codes[1]
            local h = running()
            if h and h.mode == 'recording' then return adminStep({ type = 'admin_dispatch', code = code }) end
            local ped = GetPlayerPed(src)
            Dispatch.send(Dispatch.alert(code, GetEntityCoords(ped), h and h.id), src)
            return true, 'Preview sent.'
        end },
        { name = 'thdebug', label = 'Debug overlay', group = 'Debug', params = {
            { name = 'topic', label = 'Topic', type = 'select', optional = true,
              options = { 'train', 'targets', 'scenes', 'guards', 'geometry', 'nudge', 'capture', 'cinematic' } },
        }, run = function(src, a)
            TriggerClientEvent(Const.Event.adminDebug, src, { topic = a.topic })
            return true, ('Debug %s toggled.'):format(a.topic or 'overlay')
        end },
    }
    byName = {}
    for _, e in ipairs(registry) do byName[e.name] = e end
end

local function contains(list, v)
    for _, x in ipairs(list) do
        if x == v then return true end
    end
    return false
end

local function parse(entry, args)
    local out = {}
    for _, p in ipairs(entry.params) do
        local v = args[p.name]
        if v == '' then v = nil end
        if v == nil then
            if not p.optional then return nil, ('%s is required.'):format(p.label) end
            v = p.default
        elseif p.type == 'number' then
            v = tonumber(v)
            if not v or (p.min and v < p.min) or (p.max and v > p.max) then
                return nil, ('%s must be a number between %s and %s.'):format(p.label, p.min or '-', p.max or '-')
            end
            v = math.tointeger(v) or v
        elseif p.type == 'bool' then
            v = v == true or v == 'true' or v == '1' or v == 'on'
        elseif p.type == 'select' then
            v = tostring(v)
            if not contains(p.options, v) then return nil, ('%s must be one of %s.'):format(p.label, table.concat(p.options, ', ')) end
        else
            v = tostring(v):sub(1, 64)
        end
        out[p.name] = v
    end
    return out
end

local function allowed(src)
    return cfg.Admin.enabled == true and src > 0 and IsPlayerAceAllowed(src, cfg.Admin.ace)
end

local function invoke(src, name, args)
    local entry = byName[name]
    if not entry then return { ok = false, msg = 'Unknown command.' } end
    if not allowed(src) then return { ok = false, msg = 'Not allowed.' } end
    local parsed, err = parse(entry, type(args) == 'table' and args or {})
    if not parsed then return { ok = false, msg = err } end
    print(('[spacex-train-heist] admin %s (%d): /%s %s'):format(GetPlayerName(src) or '?', src, name, json.encode(parsed)))
    local pass, ok, msg = pcall(entry.run, src, parsed)
    if not pass then
        print(('^1[spacex-train-heist] /%s failed: %s^0'):format(name, ok))
        return { ok = false, msg = 'Command failed; see the server console.' }
    end
    if type(msg) ~= 'string' then msg = ok == false and 'Refused.' or 'Done.' end
    return { ok = ok ~= false, msg = msg }
end

local function commandParams(params)
    local out = {}
    for i, p in ipairs(params) do
        out[i] = { name = p.name, help = p.label, type = p.type == 'number' and 'number' or nil, optional = p.optional }
    end
    return out
end

function Admin.init(config, routeData)
    cfg, routes = config, routeData
    if not cfg.Admin.enabled then return end
    define()
    for _, entry in ipairs(registry) do
        lib.addCommand(entry.name, { help = entry.label, params = commandParams(entry.params) }, function(src, args)
            if src == 0 then return print('[spacex-train-heist] admin commands run in game only') end
            local res = invoke(src, entry.name, args)
            if entry.name ~= 'thadmin' or not res.ok then notify(src, res.ok, res.msg) end
        end)
    end
    Net.handle(Const.Callback.adminRegistry, nil, function(ctx)
        if not allowed(ctx.src) then return { ok = false, reason = Const.Reason.denied } end
        return { ok = true, commands = public(), snapshot = snapshot() }
    end)
    Net.handle(Const.Callback.adminInvoke, { name = 'string', args = '?table' }, function(ctx, payload)
        return invoke(ctx.src, payload.name, payload.args)
    end)
end

return Admin
