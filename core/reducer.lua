-- Core.step(heist, event, env) -> ok, reply, effects, heist
-- The only code that changes a Heist record. Player requests, timer expiries and world observations are all events.
-- ok is true when the event was accepted. A rejected event changes nothing; its reply is { ok = false, reason }.
-- An accepted event can still fail its purpose (a full inventory consumes the claim and grants nothing), so the reply
-- carries its own ok. The fourth value is the record after the step: the new one for `accept`.
-- env = { now, rng, economy, locate = fun(target, action, heist): point|nil, config, routes }.

local Const = require 'core.const'
local Machine = require 'core.machine'
local Rules = require 'core.rules'
local Planner = require 'core.planner'
local Claims = require 'core.claims'
local Actions = require 'core.actions'
local Threat = require 'core.threat'
local Limits = require 'core.limits'
local Brake = require 'core.brake'
local Geometry = require 'core.geometry'
local Layout = require 'core.layout'
local Route = require 'core.route'
local Rng = require 'core.rng'
local Views = require 'core.views'

local R = Const.Reason

local Core = {}

local CONTACT_RANGE_M = 4.0
local INSPECT_RANGE_M = 5.0
local GUNFIRE_RANGE_M = 150.0
local STOP_SPEED_MPS = 0.15
local STOP_SAMPLES = 3
local LOST_SAMPLES = 3
local START_SLACK_MS = 3000

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function sorted(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return out
end

local function reach(pos, point, range)
    if not pos or not point then return false end
    if point.flat then
        local dx, dy = pos.x - point.x, pos.y - point.y
        return dx * dx + dy * dy <= range * range
    end
    return Geometry.distance(pos, point) <= range
end

local function memberBySrc(h, src)
    for _, m in pairs(h.crew) do
        if m.src == src then return m end
    end
end

local Kit = {}
Kit.__index = Kit
local onEnter = {}

function Kit:effect(e)
    self.effects[#self.effects + 1] = e
end

function Kit:timer(name, ms)
    if Machine.failTimers[name] and not self.heist.rules.failTimers then return end
    self.heist.timers[name] = self.now + ms
end

function Kit:dispatch(code)
    local h = self.heist
    if h.rules.dispatch == 'off' then return end
    if Limits.dispatch(h.alerts, code, self.now, self.cfg.Dispatch) then
        self:effect({ type = 'dispatch', code = code })
    end
end

function Kit:toast(to, toast)
    toast.type, toast.to = 'toast', to
    self:effect(toast)
end

function Kit:raise()
    if Threat.raise(self.heist) and self.heist.stage == 'stopped' then self:dispatch('security') end
end

function Kit:enter(to, outcome)
    local h = self.heist
    local from = h.stage
    assert(Machine.allowed(from, to, h.mode, outcome), ('no stage edge %s -> %s'):format(tostring(from), to))
    for _, name in ipairs(Machine.stageTimers[from] or {}) do h.timers[name] = nil end
    h.stage, h.stageAt = to, self.now
    self:effect({ type = 'audit', text = ('%s %s -> %s%s'):format(h.id, from or 'none', to, outcome and (' ' .. outcome) or '') })
    if onEnter[to] then onEnter[to](self, from, outcome) end
end

function Kit:finish(outcome)
    self:enter('done', outcome)
end

function Kit:brake()
    self:enter('braking')
    self:raise()
    self:dispatch('train')
end

local function vec(p) return Geometry.vec(p.x, p.y, p.z) end

local function addGuard(h, anchor, mode, wave)
    h.guardSeq = h.guardSeq + 1
    h.guards[#h.guards + 1] = {
        id = h.guardSeq, profile = h.plan.guards.profile, mode = mode, wave = wave, dead = false,
        anchor = { car = anchor.car, off = vec(anchor.off), heading = anchor.heading, ground = anchor.ground == true },
    }
end

local function addGuards(k, set, n, mode)
    local anchors = k.cfg.Layout.guards[set]
    for i = 1, n do addGuard(k.heist, anchors[(i - 1) % #anchors + 1], mode, 0) end
end

local function nearestPose(poses, pos)
    local best
    for _, p in pairs(poses or {}) do
        local d = Geometry.distance(p.pos, pos)
        if not best or d < best then best = d end
    end
    return best
end

local function crewPositions(k)
    local out = {}
    for cid, m in pairs(k.heist.crew) do
        local o = k.obs.crew and k.obs.crew[cid]
        if m.src and o and o.pos then out[#out + 1] = o.pos end
    end
    return out
end

local function farEnd(k)
    local poses, cars = k.heist.train.pose, #k.heist.train.cars
    local crew = crewPositions(k)
    if not poses or not poses[1] or not poses[cars] or not crew[1] then return -1 end
    local front, back = 0, 0
    for _, pos in ipairs(crew) do
        front = front + Geometry.distance(pos, poses[1].pos)
        back = back + Geometry.distance(pos, poses[cars].pos)
    end
    return front > back and 1 or -1
end

local function spawnWave(k, n)
    local h = k.heist
    h.timers['wave:' .. n] = nil
    local car = farEnd(k)
    local anchors = k.cfg.Layout.guards.reinforce
    for i = 1, k.cfg.Guards.waves.perWave do
        local a = anchors[(i - 1) % #anchors + 1]
        local sign = car == 1 and 1 or -1
        addGuard(h, {
            car = car, off = { x = a.off.x * sign, y = a.off.y * sign, z = a.off.z },
            heading = car == 1 and a.heading or (a.heading + 180) % 360, ground = a.ground,
        }, 'free', n)
    end
    if n < h.plan.guards.waves then k:timer('wave:' .. (n + 1), k.cfg.Guards.waves.everySeconds * 1000) end
end

local function lastWave(h)
    local n = 0
    for _, g in ipairs(h.guards) do n = math.max(n, g.wave) end
    return n
end

function onEnter.contract(k)
    local t = k.cfg.Timers
    k:timer('crewForm', t.crewForm * 1000)
    k:timer('hard', t.hard * 1000)
end

function onEnter.hack(k)
    k:timer('hack', k.cfg.Timers.hack * 1000)
end

function onEnter.intercept(k)
    local h = k.heist
    h.train.status = 'virtual'
    k:timer('eta', h.plan.etaMs)
    k:timer('window', k.cfg.Timers.window * 1000)
    k:toast('crew', { kind = 'info', title = 'Manifest received', text = h.plan.code, icon = 'fa-solid fa-file-lines' })
end

function onEnter.chase(k, from)
    local h, t = k.heist, k.heist.train
    local hold = from == 'intercept' and h.plan.spawnAt == 'stop'
    t.ramp, t.pose, t.still = nil, nil, 0
    t.drive = { seq = t.drive.seq + 1, cruise = hold and 0 or h.plan.cruise, hold = hold, braking = false }
    if from == 'intercept' then addGuards(k, 'riders', h.plan.guards.riders, 'riding') end
    k:timer('chase', k.cfg.Timers.chase * 1000)
end

function onEnter.braking(k)
    local t = k.heist.train
    t.ramp = { startedAt = k.now, steps = Brake.plan(t.drive.cruise, k.cfg.Train.brake), i = 0 }
    t.drive.braking, t.drive.seq, t.still = true, t.drive.seq + 1, 0
    k:timer('ramp', k.cfg.Timers.ramp * 1000)
end

function onEnter.stopped(k)
    local h, t = k.heist, k.heist.train
    t.ramp = nil
    t.drive = { seq = t.drive.seq + 1, cruise = 0, hold = true, braking = false }
    if k.obs.train and k.obs.train.poses then t.pose = k.obs.train.poses end
    for _, g in ipairs(h.guards) do g.mode = 'free' end
    addGuards(k, 'deploy', h.plan.guards.deploy, 'free')
    if h.plan.guards.waves >= 1 then k:timer('wave:1', k.cfg.Guards.waves.everySeconds * 1000) end
    k:timer('stopped', k.cfg.Timers.stopped * 1000)
    if h.threat.alarm then k:dispatch('security') end
end

function onEnter.escape(k)
    local h = k.heist
    for name in pairs(h.timers) do
        if name:match('^wave:') then h.timers[name] = nil end
    end
    k:timer('escape', k.cfg.Timers.escape * 1000)
    k:timer('linger', k.cfg.Timers.linger * 1000)
end

local cooldownKey = {
    sold = 'player', escaped = 'player', abandoned = 'player', wiped = 'player', timeout = 'player',
    failed_hack = 'failedHack', missed_train = 'missedTrain',
}

function onEnter.done(k, from, outcome)
    local h, cfg = k.heist, k.cfg
    h.outcome = outcome
    h.claims, h.timers = {}, {}
    if h.train.status ~= 'virtual' then h.train.status = 'gone' end
    local key = cooldownKey[outcome]
    if h.rules.cooldowns and key and not (outcome == 'abandoned' and from == 'contract') then
        local cd = cfg.Contract.cooldowns
        k:effect({ type = 'cooldown', cids = sorted(h.crew), ms = cd[key] * 60000, global = cd.global * 60000 })
    end
    if outcome == 'system' and h.fee then
        local payer = h.crew[h.fee.cid]
        local refunded = payer and payer.src and k.env.economy.pay(payer.src, h.fee.amount, h.fee.account)
        k:effect({ type = 'audit', text = ('%s fee %s %d to %s'):format(h.id, refunded and 'refunded' or 'NOT refunded', h.fee.amount, h.fee.cid) })
    end
    k:effect({ type = 'summary' })
end

local function failAttempt(k)
    local h, t = k.heist, k.heist.train
    t.tries, t.creator, h.timers.trainCreate = t.tries + 1, nil, nil
    t.status = 'wanted'
    if t.tries < k.cfg.Train.createAttempts then return end
    local order, nextVariation = k.cfg.Train.order, nil
    for i, v in ipairs(order) do
        if v == t.variation then nextVariation = order[i + 1] end
    end
    if not nextVariation then return k:finish('system') end
    local from, to = k.cfg.Train.variations[t.variation].slotCars, k.cfg.Train.variations[nextVariation].slotCars
    local moved = {}
    for key, unit in pairs(h.units) do
        local car, slot = Layout.parseSlot(key)
        for i, c in ipairs(from) do
            if c == car then moved[Layout.slotKey(to[i], slot)] = unit end
        end
    end
    h.units = moved
    t.variation, t.tries = nextVariation, 0
end

local function elect(k)
    local h, t = k.heist, k.heist.train
    local spawn = Route.spawn(k.env.routes.points[h.plan.point], h.plan.spawnAt == 'stop')
    local best, bestD
    for _, cid in ipairs(sorted(h.crew)) do
        local m, o = h.crew[cid], k.obs.crew and k.obs.crew[cid]
        if m.src and not m.dead and o and o.pos then
            local d = Geometry.distance(o.pos, spawn)
            if d <= k.cfg.Train.creatorRange and (not bestD or d < bestD) then best, bestD = m, d end
        end
    end
    if not best then return false end
    t.attempt, t.creator, t.status = t.attempt + 1, best.src, 'creating'
    k:timer('trainCreate', k.cfg.Timers.trainCreate * 1000)
    return true
end

local fired = {
    crewForm = function(k)
        if count(k.heist.crew) >= k.heist.rules.minCrew then k:enter('hack') else k:finish('abandoned') end
    end,
    hack = function(k) k:finish('failed_hack') end,
    eta = function(k) k.heist.train.status = 'wanted' end,
    window = function(k) k:finish('missed_train') end,
    trainCreate = failAttempt,
    chase = function(k) k:finish('missed_train') end,
    ramp = function(k) k:enter('stopped') end,
    stopped = function(k) k:enter('escape') end,
    escape = function(k) k:finish('escaped') end,
    linger = function(k) k.heist.train.status, k.heist.guards = 'gone', {} end,
    wipe = function(k) k:finish('wiped') end,
    hard = function(k) k:finish('timeout') end,
}

local function fire(k, name)
    local slot = name:match('^burn:(.+)$')
    if slot then
        local u = k.heist.units[slot]
        if u and u.state == 'burning' then u.state = Machine.unitNext(u.state, 'burn') end
        return
    end
    local wave = name:match('^wave:(%d+)$')
    if wave then return spawnWave(k, tonumber(wave)) end
    fired[name](k)
end

local function fireTimers(k)
    local h = k.heist
    local due = {}
    for name, at in pairs(h.timers) do
        if at <= k.now then due[#due + 1] = name end
    end
    table.sort(due, function(a, b)
        if h.timers[a] ~= h.timers[b] then return h.timers[a] < h.timers[b] end
        return a < b
    end)
    for _, name in ipairs(due) do
        if h.stage == 'done' then break end
        if h.timers[name] and h.timers[name] <= k.now then
            h.timers[name] = nil
            fire(k, name)
        end
    end
    return due[1] ~= nil
end

-- Tick rules: each returns true when it changed something the crew view shows.

local function observeCrew(k)
    local changed = false
    for cid, m in pairs(k.heist.crew) do
        local o = k.obs.crew and k.obs.crew[cid]
        if m.src and o and (o.dead == true) ~= m.dead then
            m.dead = o.dead == true
            if m.dead then Claims.dropOf(k.heist, cid) end
            changed = true
        end
    end
    return changed
end

local function observeGuards(k)
    local changed = false
    for _, g in ipairs(k.heist.guards) do
        local o = k.obs.guards and k.obs.guards[g.id]
        if g.ped and not g.dead and o and (o.dead or not o.exists) then
            g.dead, changed = true, true
        end
    end
    return changed
end

local function watchWipe(k)
    local h = k.heist
    for _, m in pairs(h.crew) do
        if m.src and not m.dead then
            local was = h.timers.wipe ~= nil
            h.timers.wipe = nil
            return was
        end
    end
    if h.timers.wipe then return false end
    k:timer('wipe', k.cfg.Timers.wipe * 1000)
    return h.timers.wipe ~= nil
end

local function watchTrain(k)
    local h, t, o = k.heist, k.heist.train, k.obs.train
    if t.status ~= 'live' or not o then return false end
    if o.exists then
        t.miss = 0
        return false
    end
    t.miss = (t.miss or 0) + 1
    if t.miss < LOST_SAMPLES then return false end
    t.status = 'gone'
    if h.stage == 'chase' then
        k:finish('missed_train')
    elseif h.stage ~= 'escape' then
        k:finish('system')
    end
    return true
end

local function clampEta(k)
    local h = k.heist
    local cap = k.now + k.cfg.Train.maxWaitOnArrival * 1000
    if not h.timers.eta or h.timers.eta <= cap then return false end
    local centre, radius = Route.zone(k.env.routes.points[h.plan.point], k.cfg.Train)
    for _, pos in ipairs(crewPositions(k)) do
        if Geometry.distance(pos, centre) <= radius then
            h.timers.eta = cap
            return true
        end
    end
    return false
end

local function nearAny(pos, points, radius)
    for _, p in ipairs(points) do
        if Geometry.distance(pos, p) <= radius then return true end
    end
    return false
end

-- A living crew member walking up to a guard or a container raises the alarm.
local function alarmNear(k)
    local h = k.heist
    if h.threat.alarm then return false end
    local crew = {}
    for cid, m in pairs(h.crew) do
        local o = m.src and not m.dead and k.obs.crew and k.obs.crew[cid]
        if o and o.pos then crew[#crew + 1] = o.pos end
    end
    if not crew[1] then return false end
    local guards, cargo = {}, {}
    for _, g in ipairs(h.guards) do
        local o = k.obs.guards and k.obs.guards[g.id]
        if not g.dead and o and o.pos then guards[#guards + 1] = o.pos end
    end
    for key in pairs(h.units) do cargo[#cargo + 1] = k.env.locate(key, 'inspect', h) end
    for _, pos in ipairs(crew) do
        if nearAny(pos, guards, k.cfg.Guards.alarmRadius) or nearAny(pos, cargo, k.cfg.Guards.cargoRadius) then
            k:raise()
            return h.threat.alarm
        end
    end
    return false
end

local function signalStop(k)
    local h, o = k.heist, k.obs.train
    if h.plan.mode ~= 'signal' or not o or not o.exists or not o.pos then return false end
    local stop = k.env.routes.points[h.plan.point].stop
    local within = Brake.distance(h.train.drive.cruise, k.cfg.Train.brake) + k.cfg.Train.signalMargin
    if Geometry.distance(o.pos, stop) > within then return false end
    k:enter('braking')
    return true
end

local function stepRamp(k)
    local t = k.heist.train
    local ramp = t.ramp
    while ramp and ramp.steps[ramp.i + 1] and k.now - ramp.startedAt >= ramp.steps[ramp.i + 1].atMs do
        ramp.i = ramp.i + 1
        local s = ramp.steps[ramp.i]
        t.drive.cruise, t.drive.hold, t.drive.seq = s.cruise, s.hold == true, t.drive.seq + 1
    end
end

local function detectStop(k)
    local t, o = k.heist.train, k.obs.train
    if not t.drive.hold or not o or not o.exists then
        t.still = 0
        return false
    end
    t.still = (o.speed or math.huge) < STOP_SPEED_MPS and o.clientOwned and t.still + 1 or 0
    if t.still < STOP_SAMPLES then return false end
    k:enter('stopped')
    return true
end

local function emptied(h)
    for _, u in pairs(h.units) do
        if u.kind == 'secured' then
            if u.state ~= 'open' or u.search == 'pending' then return false end
            for _, slot in ipairs(u.loot) do
                if slot.state ~= 'taken' then return false end
            end
        end
    end
    return true
end

local function allBeyond(k, radius)
    local h, anyone = k.heist, false
    for cid, m in pairs(h.crew) do
        if m.src and not m.dead then
            local o = k.obs.crew and k.obs.crew[cid]
            local d = o and o.pos and nearestPose(h.train.pose, o.pos)
            if not d or d <= radius then return false end
            anyone = true
        end
    end
    return anyone
end

local function leftWithLoot(k)
    local h = k.heist
    if not h.train.pose or not allBeyond(k, k.cfg.Escape.leaveRadius) then return false end
    for _, m in pairs(h.crew) do
        if m.src and not m.dead and Actions.carriesLoot(k.env.economy, m.src, k.cfg) then return true end
    end
    return false
end

local function reinforce(k)
    local h = k.heist
    local n = lastWave(h) + 1
    if n > h.plan.guards.waves then return false end
    local living = 0
    for _, g in ipairs(h.guards) do
        if not g.dead then living = living + 1 end
    end
    if living >= k.cfg.Guards.waves.belowAlive then return false end
    spawnWave(k, n)
    return true
end

local stageRules = {}

function stageRules.intercept(k)
    local changed = clampEta(k)
    if k.heist.train.status == 'wanted' then changed = elect(k) or changed end
    return changed
end

function stageRules.chase(k)
    if watchTrain(k) or signalStop(k) then return true end
    return alarmNear(k)
end

function stageRules.braking(k)
    if watchTrain(k) then return true end
    local alarmed = alarmNear(k)
    stepRamp(k)
    return detectStop(k) or alarmed
end

function stageRules.stopped(k)
    if watchTrain(k) then return true end
    if emptied(k.heist) or leftWithLoot(k) then
        k:enter('escape')
        return true
    end
    local alarmed = alarmNear(k)
    return reinforce(k) or alarmed
end

function stageRules.escape(k)
    local h = k.heist
    if watchTrain(k) then return true end
    if h.train.status == 'live' and h.train.pose and allBeyond(k, k.cfg.Escape.despawnRadius) then
        h.train.status, h.guards, h.timers.linger = 'gone', {}, nil
        return true
    end
    return false
end

-- Handlers. Each validates everything first and only then mutates. Return a reply table, or nil + reason to reject.

local handlers = {}

local function rulesFor(ev, cfg)
    return Rules.resolve(ev.mode == 'recording' and 'recording' or 'live', cfg, ev.opts)
end

function Core.blockers(heist, ev, env)
    local rules, facts, out = rulesFor(ev, env.config), ev.facts or {}, {}
    if heist and heist.stage ~= 'done' then out[#out + 1] = R.active end
    if rules.cooldowns and (facts.cooldownMs or 0) > 0 then out[#out + 1] = R.cooldown end
    if (facts.police or 0) < rules.minPolice then out[#out + 1] = R.police end
    if rules.equipment then
        for item, n in pairs(env.config.Contract.requiredItems) do
            if env.economy.count(ev.ctx.src, item) < n then
                out[#out + 1] = R.item
                break
            end
        end
    end
    if ev.ctx.dead then out[#out + 1] = R.dead end
    return out
end

function handlers.accept(k, ev)
    local cfg, env, ctx = k.cfg, k.env, ev.ctx
    if not cfg.Contacts[ev.contact] then return nil, R.invalid end
    local blocked = Core.blockers(k.heist, ev, env)
    if blocked[1] then return nil, blocked[1] end
    if not reach(ctx.pos, env.locate('contact:' .. ev.contact, nil, nil), CONTACT_RANGE_M) then return nil, R.distance end
    local rules = rulesFor(ev, cfg)
    local giveCard = rules.equipment and cfg.Contract.giveHackItem
    if giveCard and not env.economy.canCarry(ctx.src, cfg.Items.card, 1) then return nil, R.inventory_full end
    local fee = cfg.Contract.fee
    local charged = ev.mode ~= 'recording' and fee.amount > 0
    if charged and not env.economy.charge(ctx.src, fee.amount, fee.account) then return nil, R.payment end
    if giveCard and not env.economy.give(ctx.src, cfg.Items.card, 1) then
        if charged then env.economy.pay(ctx.src, fee.amount, fee.account) end
        return nil, R.inventory_full
    end
    local plan, units = Planner.roll(ev.seed, ev.contact, cfg, ev.opts)
    k.heist = {
        id = ev.id, mode = ev.mode == 'recording' and 'recording' or 'live', seed = ev.seed, rules = rules,
        stageAt = k.now, startedAt = k.now, leader = ctx.cid,
        crew = { [ctx.cid] = { cid = ctx.cid, src = ctx.src, name = ctx.name or ctx.cid, dead = false, joined = 1 } },
        joinSeq = 1, plan = plan, hack = { attemptsLeft = cfg.Hack.attempts },
        train = {
            status = 'virtual', attempt = 0, tries = 0, variation = plan.variation, cars = {}, still = 0, miss = 0,
            drive = { seq = 0, cruise = 0, hold = false, braking = false },
        },
        units = units, guards = {}, guardSeq = 0,
        threat = { alarm = false, hostiles = {}, passive = false },
        claims = {}, timers = {}, haul = { granted = {}, sold = {}, paid = 0 }, alerts = { last = {}, count = 0 },
        known = {}, rev = 0,
        fee = charged and { cid = ctx.cid, amount = fee.amount, account = fee.account } or nil,
    }
    k:enter('contract')
    return { ok = true, h = ev.id }
end

function handlers.join(k, ev)
    local h, ctx = k.heist, ev.ctx
    if h.stage ~= 'contract' then return nil, R.stage end
    if h.crew[ctx.cid] then return nil, R.active end
    if count(h.crew) >= h.rules.maxCrew then return nil, R.crew_full end
    if ctx.dead then return nil, R.dead end
    if h.rules.cooldowns and ev.facts and (ev.facts.cooldownMs or 0) > 0 then return nil, R.cooldown end
    if not reach(ctx.pos, k.env.locate('contact:' .. h.plan.contact, nil, h), CONTACT_RANGE_M) then return nil, R.distance end
    h.joinSeq = h.joinSeq + 1
    h.crew[ctx.cid] = { cid = ctx.cid, src = ctx.src, name = ctx.name or ctx.cid, dead = false, joined = h.joinSeq }
    return { ok = true }
end

function handlers.start(k, ev)
    local h = k.heist
    if not h.crew[ev.ctx.cid] then return nil, R.not_crew end
    if h.leader ~= ev.ctx.cid then return nil, R.leader end
    if h.stage ~= 'contract' then return nil, R.stage end
    if count(h.crew) < h.rules.minCrew then return nil, R.state end
    k:enter('hack')
    return { ok = true }
end

local function passLeader(h)
    local best
    for cid, m in pairs(h.crew) do
        local better = not best or (m.src ~= nil and best.src == nil)
            or ((m.src ~= nil) == (best.src ~= nil) and m.joined < best.joined)
        if cid ~= h.leader and better then best = m end
    end
    if best then h.leader = best.cid end
end

local function releaseCreator(h, src)
    if h.train.status == 'creating' and h.train.creator == src then
        h.train.status, h.train.creator, h.timers.trainCreate = 'wanted', nil, nil
    end
end

function handlers.leave(k, ev)
    local h, cid = k.heist, ev.ctx.cid
    local m = h.crew[cid]
    if not m then return nil, R.not_crew end
    if count(h.crew) == 1 or (cid == h.leader and h.stage == 'contract') then
        k:finish('abandoned')
        return { ok = true }
    end
    Claims.dropOf(h, cid)
    releaseCreator(h, m.src)
    if h.leader == cid then passLeader(h) end
    h.crew[cid] = nil
    return { ok = true }
end

function handlers.hello(k, ev)
    local h, ctx = k.heist, ev.ctx
    local m = h.crew[ctx.cid]
    if not m then return nil, R.not_crew end
    if not m.src and m.rejoinUntil and k.now > m.rejoinUntil then return nil, R.expired end
    m.src, m.rejoinUntil = ctx.src, nil
    if ctx.name then m.name = ctx.name end
    return { ok = true }
end

function handlers.dropped(k, ev)
    local h = k.heist
    local m = h.crew[ev.cid]
    if not m or not m.src then return nil, R.not_crew end
    local src = m.src
    m.src, m.rejoinUntil = nil, k.now + k.cfg.Timers.rejoin * 1000
    Claims.dropOf(h, ev.cid)
    releaseCreator(h, src)
    h.threat.hostiles[src] = nil
    if h.leader == ev.cid then passLeader(h) end
    return { ok = true }
end

function handlers.inspect(k, ev)
    local h, ctx = k.heist, ev.ctx
    if not h.units[ev.slot] or h.train.status ~= 'live' then return nil, R.invalid end
    if not reach(ctx.pos, k.env.locate(ev.slot, 'inspect', h), INSPECT_RANGE_M) then return nil, R.distance end
    local crew = h.crew[ctx.cid] ~= nil
    if crew then h.known[ev.slot] = true end
    return { ok = true, card = Views.card(h, ev.slot, crew, k.cfg) }
end

local function check(k, def, action, target, ctx)
    local h = k.heist
    local m = h.crew[ctx.cid]
    if not m or m.src ~= ctx.src then return R.not_crew end
    if ctx.dead or m.dead then return R.dead end
    if not def.stages[h.stage] then return R.stage end
    local can, reason = def.can(h, target, ctx, k.env)
    if not can then return reason end
    if not reach(ctx.pos, k.env.locate(target, action, h), def.range) then return R.distance end
end

function handlers.begin(k, ev)
    local h, ctx, env = k.heist, ev.ctx, k.env
    local def = Const.Action[ev.action] and Actions[ev.action]
    if not def or type(ev.target) ~= 'string' then return nil, R.invalid end
    local reason = check(k, def, ev.action, ev.target, ctx)
    if reason then return nil, reason end
    local item = def.item and def.item(k.cfg)
    if item and h.rules.equipment and env.economy.count(ctx.src, item) < 1 then return nil, R.item end
    if def.carry then
        local give, n = def.carry(h, ev.target)
        if give and not env.economy.canCarry(ctx.src, give, n) then return nil, R.inventory_full end
    end
    if Claims.on(h, ev.target, k.now) then return nil, R.claimed end
    if Claims.of(h, ctx.cid, k.now) then return nil, R.busy end
    local minMs = type(def.minMs) == 'function' and def.minMs(h, ev.target, k.cfg) or def.minMs
    local claim = Claims.take(h, ev.action, ev.target, ctx, k.now, minMs, def.maxMs, env.rng)
    local params = def.begin and def.begin(h, claim, k) or {}
    return { ok = true, token = claim.token, expiresMs = def.maxMs, params = params }
end

local function ownClaim(h, token, ctx)
    local claim = type(token) == 'string' and Claims.byToken(h, token)
    if claim and claim.cid == ctx.cid and claim.src == ctx.src then return claim end
end

function handlers.commit(k, ev)
    local h, ctx = k.heist, ev.ctx
    local claim = ownClaim(h, ev.token, ctx)
    if not claim then return nil, R.token end
    if k.now > claim.expiresAt then return nil, R.expired end
    if k.now < claim.minAt then return nil, R.too_fast end
    local def = Actions[claim.action]
    local reason = check(k, def, claim.action, claim.target, ctx)
    if reason then return nil, reason end
    Claims.dropWhere(h, function(c) return c == claim end)
    local reply, why, extra = def.commit(h, claim, k, ev.result)
    if reply then return reply end
    local out = { ok = false, reason = why }
    for key, v in pairs(extra or {}) do out[key] = v end
    return out
end

function handlers.cancel(k, ev)
    local claim = ownClaim(k.heist, ev.token, ev.ctx)
    if not claim then return nil, R.token end
    Claims.dropWhere(k.heist, function(c) return c == claim end)
    return { ok = true }
end

function handlers.started(k, ev)
    local claim = ownClaim(k.heist, ev.token, ev.ctx)
    if not claim or claim.startNet or type(ev.net) ~= 'number' then return nil, R.token end
    local net = math.floor(ev.net)
    if ev.ref then net = math.max(ev.ref - START_SLACK_MS, math.min(ev.ref + START_SLACK_MS, net)) end
    claim.startNet = net
    return { ok = true }
end

function handlers.gunfire(k, ev)
    local h, ctx = k.heist, ev.ctx
    if not h.crew[ctx.cid] then return nil, R.not_crew end
    if h.train.status ~= 'live' or not reach(ctx.pos, k.env.locate('train', nil, h), GUNFIRE_RANGE_M) then
        return nil, R.distance
    end
    k:dispatch('gunfire')
    k:raise()
    return { ok = true }
end

-- The shell validated the entities (natives); the record checks the stage, the creator and the attempt.
function handlers.train_registered(k, ev)
    local h, t = k.heist, k.heist.train
    if h.stage ~= 'intercept' or t.status ~= 'creating' then return nil, R.state end
    if ev.src ~= t.creator or ev.attempt ~= t.attempt then return nil, R.stale end
    t.status, t.engine, t.cars, t.nets, t.miss = 'live', ev.engine, ev.cars, ev.nets, 0
    k:enter('chase')
    return { ok = true }
end

function handlers.train_failed(k, ev)
    local h, t = k.heist, k.heist.train
    if h.stage ~= 'intercept' or t.status ~= 'creating' then return nil, R.state end
    if ev.src ~= t.creator or ev.attempt ~= t.attempt then return nil, R.stale end
    failAttempt(k)
    return { ok = true }
end

local function guardById(h, id)
    for _, g in ipairs(h.guards) do
        if g.id == id then return g end
    end
end

function handlers.guard_spawned(k, ev)
    local g = guardById(k.heist, ev.id)
    if not g or g.ped or g.dead then return nil, R.state end
    g.ped, g.net = ev.ped, ev.net
    return { ok = true }
end

function handlers.guard_hit(k, ev)
    local h = k.heist
    local g = guardById(h, ev.guard)
    if not g or g.dead then return nil, R.invalid end
    k:raise()
    local untilMs = not memberBySrc(h, ev.src) and k.now + k.cfg.Guards.aggressorSeconds * 1000 or nil
    Threat.mark(h, ev.src, 'damage', untilMs)
    return { ok = true }
end

function handlers.system(k)
    k:finish('system')
    return { ok = true }
end

function handlers.tick(k, ev)
    k.obs = ev.obs or {}
    local h = k.heist
    local changed = observeCrew(k)
    changed = observeGuards(k) or changed
    changed = Claims.expire(h, k.now) or changed
    changed = Threat.expire(h, k.now) or changed
    changed = fireTimers(k) or changed
    if h.stage ~= 'done' and stageRules[h.stage] then changed = stageRules[h.stage](k) or changed end
    if h.stage ~= 'done' then changed = watchWipe(k) or changed end
    k.quiet = not changed
    return { ok = true }
end

local admin = {}

function admin.admin_reset(k)
    k:finish('admin_reset')
    return { ok = true }
end

function admin.admin_brake(k)
    local h = k.heist
    if h.stage ~= 'chase' or h.train.status ~= 'live' then return nil, R.stage end
    k:brake()
    return { ok = true }
end

function admin.admin_resume(k)
    local h = k.heist
    if h.stage ~= 'braking' and h.stage ~= 'stopped' then return nil, R.stage end
    if h.train.status ~= 'live' then return nil, R.state end
    k:enter('chase')
    return { ok = true }
end

local function dropUnitClaims(h, key)
    Claims.dropWhere(h, function(c) return c.target == key or Layout.parseLoot(c.target) == key end)
end

function admin.admin_guards(k, ev)
    local h = k.heist
    if ev.guards == 'passive' then
        Threat.calm(h)
        return { ok = true }
    end
    local n = ev.guards == 'clear' and 0 or math.tointeger(ev.guards)
    if not n or n < 0 then return nil, R.invalid end
    h.guards, h.threat.passive = {}, false
    h.plan.guards = Planner.guardPlan(k.cfg, n)
    for name in pairs(h.timers) do
        if name:match('^wave:') then h.timers[name] = nil end
    end
    if h.stage == 'chase' or h.stage == 'braking' then
        addGuards(k, 'riders', n, 'riding')
    elseif Machine.index(h.stage) > Machine.index('braking') then
        addGuards(k, 'deploy', n, 'free')
    end
    return { ok = true }
end

function admin.admin_cargo(k, ev)
    local h = k.heist
    local kind = ev.kind
    local known = false
    for _, entry in ipairs(k.cfg.Cargo.loot) do known = known or entry.kind == kind end
    if not known then return nil, R.invalid end
    h.rerolls = (h.rerolls or 0) + 1
    local rng = Rng.new(h.seed * 7919 + h.rerolls)
    h.units = Planner.units(rng, h.train.variation, k.cfg, { cargo = kind, secured = ev.count })
    Claims.dropWhere(h, function(c) return c.target ~= 'terminal' and c.target ~= 'brake' and c.target ~= 'buyer' end)
    h.known = {}
    for name in pairs(h.timers) do
        if name:match('^burn:') then h.timers[name] = nil end
    end
    return { ok = true }
end

local function securedSlot(h, slot)
    if slot then return h.units[slot] and h.units[slot].kind == 'secured' and slot or nil end
    for _, key in ipairs(sorted(h.units)) do
        if h.units[key].kind == 'secured' then return key end
    end
end

function admin.admin_breach(k, ev)
    local h = k.heist
    local key = securedSlot(h, ev.slot)
    if not key then return nil, R.invalid end
    local u = h.units[key]
    dropUnitClaims(h, key)
    h.timers['burn:' .. key] = nil
    u.state, u.method, u.tier = 'sealed', nil, ev.method == 'thermite' and 'high' or 'standard'
    for _, slot in ipairs(u.loot) do slot.state, slot.by = 'available', nil end
    u.search = k.cfg.Cargo.residual[1] and 'pending' or 'none'
    return { ok = true, slot = key }
end

function admin.admin_loot(k, ev)
    local h = k.heist
    local key = securedSlot(h, ev.slot)
    if not key then return nil, R.invalid end
    local u = h.units[key]
    dropUnitClaims(h, key)
    h.timers['burn:' .. key] = nil
    h.rerolls = (h.rerolls or 0) + 1
    local rng = Rng.new(h.seed * 7919 + h.rerolls)
    local entry
    for _, e in ipairs(k.cfg.Cargo.loot) do
        if e.kind == u.loot[1].kind then entry = e end
    end
    Planner.fill(rng, u, entry or rng:weighted(k.cfg.Cargo.loot), k.cfg)
    u.state, u.method = 'open', u.method or 'grinder'
    return { ok = true, slot = key }
end

function admin.admin_dispatch(k, ev)
    if not k.cfg.Dispatch.text[ev.code] then return nil, R.invalid end
    k:effect({ type = 'dispatch', code = ev.code, preview = true })
    return { ok = true }
end

for name, fn in pairs(admin) do handlers[name] = fn end

function Core.step(heist, event, env)
    local handler = handlers[event.type]
    local reject = function(reason) return false, { ok = false, reason = reason }, {}, heist end
    if not handler then return reject(R.invalid) end
    if event.type == 'accept' then
        if heist and heist.stage ~= 'done' then return reject(R.active) end
    else
        if not heist or heist.stage == 'done' then return reject(R.stale) end
        if admin[event.type] and event.type ~= 'admin_reset' and heist.mode ~= 'recording' then return reject(R.denied) end
    end
    local current = event.type ~= 'accept' and heist or nil
    local k = setmetatable({ heist = current, env = env, cfg = env.config, now = env.now, effects = {}, obs = {} }, Kit)
    local reply, reason = handler(k, event)
    if not reply then return reject(reason) end
    if not k.quiet then k.heist.rev = k.heist.rev + 1 end
    return true, reply, k.effects, k.heist
end

function Core.availability(heist, ev, env)
    local reasons = Core.blockers(heist, ev, env)
    return { ok = true, available = reasons[1] == nil, reasons = reasons, cooldownMs = (ev.facts and ev.facts.cooldownMs) or 0 }
end

return Core
