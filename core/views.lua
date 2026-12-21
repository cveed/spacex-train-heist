-- Everything that leaves the server is derived here from the record: the four public GlobalState documents, the
-- crew-private view, the container card, the summary and the train creation request. Public documents never say
-- whether a unit is secured beyond its visible lock bar, never carry loot of a closed unit, tokens or prices.

local Machine = require 'core.machine'
local Layout = require 'core.layout'
local Threat = require 'core.threat'
local Route = require 'core.route'
local Actions = require 'core.actions'

local Views = {}

local function sorted(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return out
end

local function xyz(p) return { x = p.x, y = p.y, z = p.z } end

local function live(h) return h ~= nil and h.stage ~= 'done' end
local function trainLive(h) return live(h) and h.train.status == 'live' end
local function between(h, from, to)
    local i = Machine.index(h.stage)
    return i >= Machine.index(from) and i <= Machine.index(to)
end

-- Deterministic encoding (sorted keys), so the shell can publish a document only when its content changed.
function Views.encode(v)
    local t = type(v)
    if t == 'table' then
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b)
            if type(a) ~= type(b) then return type(a) < type(b) end
            return a < b
        end)
        local parts = {}
        for i, k in ipairs(keys) do parts[i] = Views.encode(k) .. '=' .. Views.encode(v[k]) end
        return '{' .. table.concat(parts, ',') .. '}'
    elseif t == 'string' then
        return ('%q'):format(v)
    elseif t == 'number' then
        return math.type(v) == 'integer' and tostring(v) or ('%.17g'):format(v)
    end
    return tostring(v)
end

function Views.world(cfg, routes)
    local function entries(list, modelOf)
        local out = {}
        for _, id in ipairs(sorted(list)) do
            local s = routes.spots[list[id].spot]
            if s then
                out[#out + 1] = {
                    id = id, label = list[id].label, model = modelOf(list[id]),
                    pos = { x = s.pos.x, y = s.pos.y, z = s.pos.z, w = s.pos.w },
                }
            end
        end
        return out
    end
    return {
        contacts = entries(cfg.Contacts, function(c) return c.model end),
        depots = entries(cfg.Depots, function() return cfg.Models.terminal end),
    }
end

function Views.heist(h, routes)
    if not live(h) then return nil end
    local doc = { h = h.id, stage = h.stage, mode = h.mode, contact = h.plan.contact, scenes = {} }
    if trainLive(h) and h.train.nets then
        local cars = {}
        for i, net in ipairs(h.train.nets.cars) do cars[i] = net end
        doc.train = { engine = h.train.nets.engine, cars = cars }
    end
    for target, c in pairs(h.claims) do
        doc.scenes[target] = { a = c.action, by = c.src, t = c.startNet }
    end
    if h.plan.mode == 'chase' and trainLive(h) then doc.brake = true end
    if h.plan.mode == 'signal' and between(h, 'intercept', 'braking') then
        doc.signal = xyz(routes.points[h.plan.point].stop)
    end
    return doc
end

function Views.drive(h)
    if not trainLive(h) then return nil end
    local d = h.train.drive
    return { h = h.id, seq = d.seq, cruise = d.cruise, hold = d.hold, braking = d.braking }
end

local function lootVisible(h, key, u)
    if u.state == 'open' then return true end
    local c = h.claims[key]
    return c ~= nil and c.action == 'open'
end

function Views.cargo(h)
    if not trainLive(h) then return nil end
    local units = {}
    for key, u in pairs(h.units) do
        local pub = {
            kind = u.kind == 'crates' and 'crates' or 'container',
            variant = u.variant, tint = u.tint, state = u.state, method = u.method,
            lock = u.kind == 'secured', search = 'none',
        }
        if lootVisible(h, key, u) then
            pub.layout = u.layout
            pub.loot = {}
            for i, slot in ipairs(u.loot) do pub.loot[i] = { kind = slot.kind, taken = slot.state == 'taken' } end
            if u.state == 'open' then pub.search = u.search end
        end
        units[key] = pub
    end
    return { h = h.id, units = units }
end

-- The owner client applies each profile's combat stats; models and weapons stay on the server.
function Views.guards(h, cfg)
    if not live(h) or Machine.index(h.stage) < Machine.index('chase') then return nil end
    local list = {}
    for _, g in ipairs(h.guards) do
        if g.net and not g.dead then
            list[#list + 1] = {
                net = g.net, profile = g.profile, car = Layout.carIndex(g.anchor.car, #h.train.cars),
                off = xyz(g.anchor.off), heading = g.anchor.heading, mode = g.mode, ground = g.anchor.ground,
            }
        end
    end
    local profiles = {}
    for name, p in pairs(cfg.Guards.profiles) do
        profiles[name] = {
            health = p.health, accuracy = p.accuracy, combatAbility = p.combatAbility, combatRange = p.combatRange,
            combatMovement = p.combatMovement,
        }
    end
    return {
        h = h.id, alarm = h.threat.alarm, hostiles = Threat.list(h), list = list,
        profiles = profiles, engageRadius = cfg.Guards.engageRadius,
    }
end

local compass = { 'North', 'Northeast', 'East', 'Southeast', 'South', 'Southwest', 'West', 'Northwest' }

local function unitValue(u, prices)
    local v = 0
    for _, slot in ipairs(u.loot) do v = v + slot.count * (prices.items[slot.item] or 0) end
    return v
end

function Views.manifest(h, cfg, routes)
    local point = routes.points[h.plan.point]
    local best = 0
    for _, u in pairs(h.units) do
        if u.kind == 'secured' then best = math.max(best, unitValue(u, cfg.Prices)) end
    end
    local flagged = {}
    for _, key in ipairs(sorted(h.units)) do
        local u = h.units[key]
        if u.kind == 'secured' then
            local car, slot = Layout.parseSlot(key)
            flagged[#flagged + 1] = {
                slot = key, car = car, ['end'] = slot == 1 and 'front' or 'rear', code = u.code,
                colour = cfg.Colours[u.tint], cargo = u.cargo, tier = u.tier, highValue = unitValue(u, cfg.Prices) >= best,
            }
        end
    end
    local area = cfg.Points[h.plan.point]
    return {
        code = h.plan.code, shipment = h.plan.shipment,
        direction = compass[math.floor((point.bearing + 22.5) / 45) % 8 + 1],
        area = area and area.label or h.plan.point, approx = cfg.Train.blip.radius,
        speedMph = math.floor(h.plan.cruise * 2.236936 + 0.5),
        cars = #cfg.Train.variations[h.train.variation].models,
        flagged = flagged,
    }
end

-- Container card for Inspect Container. Only the crew learns the cargo and tier.
function Views.card(h, key, crew, cfg)
    local u = h.units[key]
    local car, slot = Layout.parseSlot(key)
    return {
        code = u.code, colour = cfg.Colours[u.tint], car = car, ['end'] = slot == 1 and 'front' or 'rear',
        cargo = crew and u.cargo or nil, tier = crew and u.tier or nil, state = u.state,
    }
end

-- hint says where, in a few words; mark names the carriage end it points at, for the tracker's train drawing.
local function row(id, icon, label, have, need, hint, mark)
    return { id = id, icon = icon, label = label, hint = hint, mark = mark, have = have, need = need, done = have >= need }
end

local ends = { 'front', 'rear' }

local function place(car, slot)
    return ('car %d %s'):format(car, ends[slot])
end

-- The first secured unit in carriage order that passes `pred`.
local function firstUnit(h, pred)
    for _, key in ipairs(sorted(h.units)) do
        local u = h.units[key]
        if u.kind == 'secured' and pred(u) then
            local car, slot = Layout.parseSlot(key)
            return u, car, slot
        end
    end
end

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- Loot counts stay zero until a unit is open, as in the public cargo document. An open unit's crates still to search
-- count as one more slot, so neither the drawing nor the loot row reads done before they are searched.
local function securedUnits(h)
    local out = {}
    for _, key in ipairs(sorted(h.units)) do
        local u = h.units[key]
        if u.kind == 'secured' then
            local car, slot = Layout.parseSlot(key)
            local taken, total = 0, 0
            if u.state == 'open' then
                total = #u.loot
                for _, s in ipairs(u.loot) do
                    if s.state == 'taken' then taken = taken + 1 end
                end
                if u.search ~= 'none' then
                    total = total + 1
                    if u.search == 'done' then taken = taken + 1 end
                end
            end
            out[#out + 1] = { car = car, slot = slot, state = u.state, taken = taken, total = total }
        end
    end
    return out
end

local objectives = {}

function objectives.contract(h, cfg)
    return {
        row('crew', 'fa-solid fa-users', 'Assemble the crew', count(h.crew), h.rules.minCrew,
            ('Meet the %s'):format(cfg.Contacts[h.plan.contact].label)),
        row('start', 'fa-solid fa-play', 'Start the job', 0, 1, 'Leader, at the contact'),
    }
end

function objectives.hack(h, cfg)
    return { row('hack', 'fa-solid fa-laptop-code', 'Hack the terminal', 0, 1, cfg.Depots[h.plan.depot].label) }
end

function objectives.intercept()
    return { row('intercept', 'fa-solid fa-location-dot', 'Intercept the train', 0, 1, 'Wait in the zone on your map') }
end

function objectives.chase(h, cfg)
    if h.plan.mode == 'signal' then
        return { row('signal', 'fa-solid fa-traffic-light', 'Wait for the signal', 0, 1, 'The train stops at the signal') }
    end
    local brake = cfg.Layout.brake
    local car = Layout.carIndex(brake.car, #cfg.Train.variations[h.train.variation].models)
    local slot = brake.off.y >= 0 and 1 or 2
    return {
        row('brake', 'fa-solid fa-hand', 'Pull the brake', 0, 1, ('Lever box, %s of carriage %d'):format(ends[slot], car),
            { car = car, slot = slot }),
    }
end

function objectives.braking()
    return { row('stop', 'fa-solid fa-hand', 'Hold on', 0, 1, 'The train is stopping') }
end

local function inState(state)
    return function(u) return u.state == state end
end

local function hasPiles(u)
    if u.state ~= 'open' then return false end
    for _, s in ipairs(u.loot) do
        if s.state ~= 'taken' then return true end
    end
    return false
end

local function hasCrates(u)
    return u.state == 'open' and u.search == 'pending'
end

-- Hints say the next step and where, short enough to fit the tracker row beside a side counter (dev/ui/mock.html
-- hint-fit measures them). A cut lock comes first: its doors are the next step where the player already stands.
local function breachHint(h)
    local u, car, slot = firstUnit(h, inState('cut'))
    if u then return 'Open doors, ' .. place(car, slot), { car = car, slot = slot } end
    u, car, slot = firstUnit(h, inState('sealed'))
    if u then return (u.tier == 'high' and 'Thermite, ' or 'Cut the lock, ') .. place(car, slot), { car = car, slot = slot } end
    u, car, slot = firstUnit(h, inState('burning'))
    if u then return 'Burning, ' .. place(car, slot), { car = car, slot = slot } end
end

local function lootHint(h)
    local u, car, slot = firstUnit(h, hasPiles)
    if u then return 'Container, ' .. place(car, slot), { car = car, slot = slot } end
    u, car, slot = firstUnit(h, hasCrates)
    if u then return 'Search crates, ' .. place(car, slot), { car = car, slot = slot } end
end

-- A container counts as breached once its doors are open. The loot row sums the units, crates included.
function objectives.stopped(h)
    local opened, taken, slots = 0, 0, 0
    local units = securedUnits(h)
    for _, u in ipairs(units) do
        if u.state == 'open' then opened = opened + 1 end
        taken, slots = taken + u.taken, slots + u.total
    end
    local out = {}
    if #h.guards > 0 then
        local down = 0
        for _, g in ipairs(h.guards) do
            if g.dead then down = down + 1 end
        end
        out[1] = row('guards', 'fa-solid fa-shield-halved', 'Neutralize security', down, #h.guards, 'Guards around the train')
    end
    out[#out + 1] = row('breach', 'fa-solid fa-bolt', 'Breach containers', opened, #units, breachHint(h))
    if slots > 0 then out[#out + 1] = row('loot', 'fa-solid fa-sack-dollar', 'Collect valuables', taken, slots, lootHint(h)) end
    return out
end

function objectives.escape(h, cfg)
    local granted, sold = 0, 0
    for item, n in pairs(h.haul.granted) do
        granted = granted + n
        sold = sold + math.min(n, h.haul.sold[item] or 0)
    end
    return { row('sell', 'fa-solid fa-handshake', 'Sell the haul', sold, granted, cfg.Buyers[h.plan.buyer].label) }
end

local stageTimer = {
    contract = { name = 'crewForm', label = 'Crew departs' },
    hack = { name = 'hack', label = 'Terminal access', danger = true },
    chase = { name = 'chase', label = 'Train leaves the area', danger = true },
    stopped = { name = 'stopped', label = 'Police response', danger = true },
    escape = { name = 'escape', label = 'Escape window', danger = true },
}

local function timerFor(h, now)
    local t = stageTimer[h.stage]
    if h.stage == 'intercept' then
        t = h.timers.eta and { name = 'eta', label = 'Train arriving' }
            or { name = 'window', label = 'Interception window', danger = true }
    end
    local at = t and h.timers[t.name]
    if not at then return nil end
    return { label = t.label, ms = math.max(0, at - now), danger = t.danger == true }
end

local function spotCoords(routes, id)
    local s = routes.spots[id]
    return s and xyz(s.pos)
end

function Views.crew(h, cid, env)
    local cfg, routes, now = env.config, env.routes, env.now
    local labels = Actions.labels(cfg)
    local members = {}
    local order = sorted(h.crew)
    table.sort(order, function(a, b) return h.crew[a].joined < h.crew[b].joined end)
    for i, id in ipairs(order) do
        local m = h.crew[id]
        members[i] = { name = m.name, online = m.src ~= nil, dead = m.dead }
    end
    local haul = {}
    for _, item in ipairs(sorted(h.haul.granted)) do
        haul[#haul + 1] = { item = item, label = labels[item] or item, count = h.haul.granted[item] }
    end
    local known = {}
    for key in pairs(h.known) do known[key] = true end
    local view = {
        h = h.id, rev = h.rev, mode = h.mode, stage = h.stage, outcome = h.outcome,
        role = h.leader == cid and 'leader' or 'member', members = members,
        objectives = objectives[h.stage] and objectives[h.stage](h, cfg) or {},
        timer = timerFor(h, now), haul = haul, known = known,
        rules = { equipment = h.rules.equipment, skill = h.rules.skill },
    }
    local point = routes.points[h.plan.point]
    if h.stage == 'contract' or h.stage == 'hack' then
        local depot = cfg.Depots[h.plan.depot]
        view.depot = { id = h.plan.depot, label = depot.label, coords = spotCoords(routes, depot.spot) }
    end
    if Machine.index(h.stage) >= Machine.index('intercept') then
        view.manifest = Views.manifest(h, cfg, routes)
        view.consist = { cars = view.manifest.cars, units = securedUnits(h) }
    end
    if h.stage == 'intercept' or h.stage == 'chase' then
        local area = cfg.Points[h.plan.point]
        local centre, radius = Route.zone(point, cfg.Train)
        view.zone = { label = area and area.label or h.plan.point, coords = xyz(centre), radius = radius }
    end
    if h.stage == 'intercept' then
        view.trainBlip = Route.blip(point, h.timers.eta or now, h.plan.cruise, h.seed, now, cfg.Train.blip)
    end
    if h.stage == 'escape' then
        local buyer = cfg.Buyers[h.plan.buyer]
        view.buyer = { label = buyer.label, coords = spotCoords(routes, buyer.spot), model = buyer.model }
    end
    return view
end

local titles = {
    sold = 'Heist Complete', escaped = 'Got Away', failed_hack = 'Hack Failed', missed_train = 'Train Missed',
    abandoned = 'Job Abandoned', wiped = 'Crew Down', timeout = 'Out of Time', system = 'Job Cancelled',
    admin_reset = 'Scene Reset',
}

function Views.summary(h, cfg, now)
    local labels = Actions.labels(cfg)
    local haul = {}
    for _, item in ipairs(sorted(h.haul.granted)) do
        haul[#haul + 1] = { label = labels[item] or item, count = h.haul.granted[item] }
    end
    return { outcome = h.outcome, title = titles[h.outcome], haul = haul, paid = h.haul.paid, durationMs = now - h.startedAt }
end

function Views.trainCreate(h, cfg, routes)
    local point = routes.points[h.plan.point]
    local atStop = h.plan.spawnAt == 'stop'
    local spawn, heading = Route.spawn(point, atStop)
    local models = {}
    for i, model in pairs(cfg.Train.variations[h.train.variation].models) do models[i] = model end
    return {
        h = h.id, attempt = h.train.attempt, variation = h.train.variation, spawn = spawn, heading = heading,
        forward = point.forward, models = models, cruise = atStop and 0 or h.plan.cruise,
    }
end

return Views
