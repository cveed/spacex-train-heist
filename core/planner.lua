-- cfg is the merged config (Heist.config): ServerConfig plus the shared Layout, Visuals and Colours.

local Rng = require 'core.rng'
local Layout = require 'core.layout'

local Planner = {}

local function pick(rng, list) return list[rng:int(1, #list)] end

local function sorted(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return out
end

local function contains(list, value)
    for _, v in ipairs(list) do
        if v == value then return true end
    end
    return false
end

function Planner.placeFor(cfg, point)
    local depots = sorted(cfg.Depots)
    local depot = depots[1]
    for _, id in ipairs(depots) do
        if contains(cfg.Depots[id].points, point) then depot = id break end
    end
    local contacts = sorted(cfg.Contacts)
    for _, id in ipairs(contacts) do
        if contains(cfg.Contacts[id].depots, depot) then return id, depot end
    end
    return contacts[1], depot
end

function Planner.guardPlan(cfg, n)
    local g = cfg.Guards
    if not n then return { riders = g.riders, deploy = g.deploy, waves = g.waves.max, profile = g.difficulty } end
    local riders = math.min(g.riders, n)
    return { riders = riders, deploy = n - riders, waves = 0, profile = g.difficulty }
end

local function code(rng, prefixes, used)
    while true do
        local c = ('%s %06d'):format(pick(rng, prefixes), rng:int(0, 999999))
        if not used[c] then used[c] = true return c end
    end
end

function Planner.fill(rng, unit, entry, cfg)
    local layout = cfg.Visuals.loot[entry.kind].layout
    unit.layout = layout
    unit.loot = {}
    local slots = math.min(rng:int(entry.slots[1], entry.slots[2]), #cfg.Layout.interiors[layout].slots)
    for i = 1, slots do
        unit.loot[i] = { kind = entry.kind, item = entry.item, count = rng:int(entry.count[1], entry.count[2]), state = 'available' }
    end
    local pool = cfg.Cargo.residual
    if pool and pool[1] then
        local r = rng:weighted(pool)
        unit.residual = r.item and { item = r.item, count = rng:int(r.count[1], r.count[2]) } or false
        unit.search = 'pending'
    else
        unit.residual, unit.search = false, 'none'
    end
end

local function lootEntry(cfg, kind)
    for _, entry in ipairs(cfg.Cargo.loot) do
        if entry.kind == kind then return entry end
    end
end

function Planner.unit(rng, kind, cfg, opts, used)
    local c = cfg.Cargo
    local unit = {
        kind = kind, code = code(rng, c.codePrefixes, used), variant = rng:int(1, 9), tint = rng:int(0, 3),
        state = 'sealed', loot = {}, search = 'none',
    }
    if kind == 'secured' then
        local entry = (opts.cargo and lootEntry(cfg, opts.cargo)) or rng:weighted(c.loot)
        unit.tier = rng:float() < c.highTierChance and 'high' or 'standard'
        unit.cargo = entry.cargo
        Planner.fill(rng, unit, entry, cfg)
    else
        unit.cargo = pick(rng, c.decoyCargo)
    end
    return unit
end

function Planner.units(rng, variation, cfg, opts)
    opts = opts or {}
    local slots = {}
    for _, car in ipairs(cfg.Train.variations[variation].slotCars) do
        slots[#slots + 1] = Layout.slotKey(car, 1)
        slots[#slots + 1] = Layout.slotKey(car, 2)
    end
    slots = rng:shuffled(slots)
    local c = cfg.Cargo
    local secured = math.min(opts.secured or rng:int(c.secured.min, c.secured.max), #slots)
    local containers = math.min(math.max(opts.count or secured + rng:int(c.decoys.min, c.decoys.max), secured), #slots)
    local crates = math.min(rng:int(c.crates.min, c.crates.max), #slots - containers)
    local units, used = {}, {}
    for i, key in ipairs(slots) do
        local kind = (i <= secured and 'secured') or (i <= containers and 'decoy') or (i <= containers + crates and 'crates')
        if kind then units[key] = Planner.unit(rng, kind, cfg, opts, used) end
    end
    return units
end

function Planner.roll(seed, contactId, cfg, opts)
    opts = opts or {}
    local rng = Rng.new(seed)
    local depotId = opts.depot or pick(rng, cfg.Contacts[contactId].depots)
    local depot = cfg.Depots[depotId]
    local train = cfg.Train
    local variation = opts.variation or train.order[1]
    local plan = {
        contact = contactId,
        depot = depotId,
        point = opts.point or pick(rng, depot.points),
        variation = variation,
        mode = opts.mode or train.mode,
        cruise = opts.cruise or math.floor((train.cruise.min + rng:float() * (train.cruise.max - train.cruise.min)) * 10 + 0.5) / 10,
        etaMs = rng:int(train.etaSeconds.min, train.etaSeconds.max) * 1000,
        code = ('FREIGHT %02d'):format(rng:int(1, 99)),
        shipment = ('SHP-%04d-%s%s'):format(rng:int(0, 9999), string.char(rng:int(65, 90)), string.char(rng:int(65, 90))),
        buyer = pick(rng, depot.buyers),
        guards = Planner.guardPlan(cfg, opts.guards),
        spawnAt = opts.spawnAt,
    }
    return plan, Planner.units(rng, variation, cfg, opts)
end

return Planner
