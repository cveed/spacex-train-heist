-- The server half of convergence: what the record says should exist (train, guards, public documents) against what
-- does, and the observations each tick feeds back into the record. Cleanup is convergence to no record.
-- Only entities carrying this resource's `th` tag are ever deleted, and no global train or track native is called.

local Const = require 'core.const'
local Views = require 'core.views'
local Geometry = require 'core.geometry'
local Layout = require 'core.layout'
local Route = require 'core.route'

local World = {}

local REGISTER_RANGE_M = 150.0
local GUARDS_PER_PASS = 2
local SWEEP_DELAY_MS = 2000
local SPAWN_WAIT_MS = 2000

local cfg, routes, report
local published = {}
local pending
local trains = {}
local peds = {}
local spawning = {}

function World.init(config, routeData, step)
    cfg, routes, report = config, routeData, step
end

local function tagOf(ent)
    local t = Entity(ent).state[Const.Tag]
    return type(t) == 'table' and t or nil
end

local function setTag(ent, h, kind, i)
    Entity(ent).state:set(Const.Tag, { h = h, k = kind, i = i }, true)
end

local function sameModel(ent, model)
    return (GetEntityModel(ent) & 0xFFFFFFFF) == (joaat(model) & 0xFFFFFFFF)
end

local function exists(ent)
    return ent ~= nil and ent ~= 0 and DoesEntityExist(ent)
end

-- Published in this order, the heist last: a client that sees a scene end in th:heist already holds the cargo and
-- guards it changed, so a viewer never puts back loot that was just taken.
local docs = {
    { 'cargo', function(h) return Views.cargo(h) end },
    { 'guards', function(h) return Views.guards(h, cfg) end },
    { 'drive', function(h) return Views.drive(h) end },
    { 'heist', function(h) return Views.heist(h, routes) end },
}

function World.publish(h)
    for _, d in ipairs(docs) do
        local name, build = d[1], d[2]
        local doc = h and build(h) or nil
        local encoded = doc and Views.encode(doc) or ''
        if published[name] ~= encoded then
            published[name] = encoded
            GlobalState:set(Const.Key[name], doc, true)
        end
    end
end

function World.publishStatic()
    GlobalState:set(Const.Key.world, Views.world(cfg, routes), true)
end

function World.clearKeys()
    for _, d in ipairs(docs) do
        local name = d[1]
        published[name] = ''
        GlobalState:set(Const.Key[name], nil, true)
    end
end

local function entityPose(ent)
    if not exists(ent) then return nil end
    return { pos = GetEntityCoords(ent), rot = GetEntityRotation(ent) }
end

function World.poseOf(h, car)
    if h.train.pose then return h.train.pose[car] end
    return entityPose(car == 0 and h.train.engine or h.train.cars[car])
end

function World.alertCoords(h, code)
    local engine = h.train.status == 'live' and World.poseOf(h, 0)
    if engine then return engine.pos end
    local spot = code == 'hack_failed' and routes.spots[cfg.Depots[h.plan.depot].spot]
    local p = spot and spot.pos or routes.points[h.plan.point].stop
    return vector3(p.x, p.y, p.z)
end

function World.observe(h)
    local obs = { crew = {}, guards = {} }
    for cid, m in pairs(h.crew) do
        if m.src then
            local ped = GetPlayerPed(m.src)
            obs.crew[cid] = { pos = ped ~= 0 and GetEntityCoords(ped) or nil, dead = Player(m.src).state.isDead == true }
        end
    end
    local t = h.train
    if t.status == 'live' and t.engine then
        local engine = entityPose(t.engine)
        if engine then
            local poses = { [0] = engine }
            for i, car in ipairs(t.cars) do poses[i] = entityPose(car) end
            local owner = NetworkGetEntityOwner(t.engine)
            obs.train = {
                exists = true, pos = engine.pos, speed = #GetEntityVelocity(t.engine),
                clientOwned = (owner or -1) > 0, poses = poses,
            }
        else
            obs.train = { exists = false }
        end
    end
    for _, g in ipairs(h.guards) do
        if g.ped then
            local alive = exists(g.ped)
            obs.guards[g.id] = {
                exists = alive, pos = alive and GetEntityCoords(g.ped) or nil,
                dead = alive and (GetEntityHealth(g.ped) <= 0 or GetPedSourceOfDeath(g.ped) ~= 0),
            }
        end
    end
    return obs
end

local function owned(id)
    return function(ent)
        local t = tagOf(ent)
        return t ~= nil and (id == nil or t.h == id), t
    end
end

-- Deletes the tagged vehicles of heist `id` (every heist when nil): engines with DeleteTrain, which takes their
-- carriages, then whatever is left. Returns the clients that owned a tagged engine.
local function sweepVehicles(id)
    local mine, owners = owned(id), {}
    for _, veh in ipairs(GetAllVehicles()) do
        local hit, t = mine(veh)
        if hit and t.k == 'engine' and exists(veh) then
            local owner = NetworkGetEntityOwner(veh)
            if (owner or -1) > 0 then owners[#owners + 1] = { src = owner, h = t.h } end
            DeleteTrain(veh)
        end
    end
    for _, veh in ipairs(GetAllVehicles()) do
        if exists(veh) and mine(veh) then DeleteEntity(veh) end
    end
    return owners
end

function World.sweep(id)
    local mine = owned(id)
    local owners = sweepVehicles(id)
    for _, ped in ipairs(GetAllPeds()) do
        if mine(ped) then DeleteEntity(ped) end
    end
    for _, obj in ipairs(GetAllObjects()) do
        if mine(obj) then DeleteEntity(obj) end
    end
    return owners
end

local function discardPending()
    if pending then TriggerClientEvent(Const.Event.trainDiscard, pending.src, { h = pending.h, attempt = pending.attempt }) end
    pending = nil
end

local function retire(id, train)
    if exists(train.engine) then
        local t = tagOf(train.engine)
        if t and t.h == id then DeleteTrain(train.engine) end
    end
    SetTimeout(SWEEP_DELAY_MS, function()
        for _, owner in ipairs(sweepVehicles(id)) do
            TriggerClientEvent(Const.Event.trainDiscard, owner.src, { h = id, attempt = train.attempt })
        end
    end)
end

local function convergeTrain(h)
    local t = h and h.stage ~= 'done' and h.train or nil
    if pending then
        local same = t and h.id == pending.h and t.attempt == pending.attempt
        if same and t.status == 'live' then
            pending = nil
        elseif not (same and t.status == 'creating') then
            discardPending()
        end
    end
    if t and h.stage == 'intercept' and t.status == 'creating' and t.creator and not pending then
        pending = { h = h.id, attempt = t.attempt, src = t.creator }
        TriggerClientEvent(Const.Event.trainCreate, t.creator, Views.trainCreate(h, cfg, routes))
    end
    for id, train in pairs(trains) do
        if not (t and h.id == id and t.status == 'live' and t.engine == train.engine) then
            trains[id] = nil
            retire(id, train)
        end
    end
end

function World.validate(h, src, payload)
    local t = h.train
    if h.stage ~= 'intercept' or t.status ~= 'creating' then return nil, 'no train wanted' end
    if src ~= t.creator or payload.attempt ~= t.attempt then return nil, 'stale attempt' end
    local models = cfg.Train.variations[t.variation].models
    local engineNet = math.tointeger(payload.engine)
    local engine = engineNet and NetworkGetEntityFromNetworkId(engineNet) or 0
    if not exists(engine) then return nil, 'engine missing' end
    if GetVehicleType(engine) ~= 'train' then return nil, 'engine is not a train' end
    if NetworkGetFirstEntityOwner(engine) ~= src then return nil, 'engine not created by the sender' end
    if not sameModel(engine, models[0]) then return nil, 'engine model' end
    if #payload.cars ~= #models then return nil, 'carriage count' end
    local cars, nets = {}, {}
    for i, raw in ipairs(payload.cars) do
        local net = math.tointeger(raw)
        local car = net and NetworkGetEntityFromNetworkId(net) or 0
        if not exists(car) then return nil, 'carriage missing' end
        if not sameModel(car, models[i]) then return nil, 'carriage model' end
        if GetTrainCarriageEngine(car) ~= engine then return nil, 'carriage not on the engine' end
        cars[i], nets[i] = car, net
    end
    local spawn = Route.spawn(routes.points[h.plan.point], h.plan.spawnAt == 'stop')
    if Geometry.distance(GetEntityCoords(engine), spawn) > REGISTER_RANGE_M then return nil, 'engine far from the spawn' end
    return {
        type = 'train_registered', src = src, attempt = t.attempt, engine = engine, cars = cars,
        nets = { engine = engineNet, cars = nets },
    }
end

-- After the record accepted the train: keep it when its creator leaves, tag every entity.
function World.adopt(h)
    local t = h.train
    SetEntityOrphanMode(t.engine, 2)
    setTag(t.engine, h.id, 'engine', 0)
    for i, car in ipairs(t.cars) do setTag(car, h.id, 'car', i) end
    trains[h.id] = { engine = t.engine, attempt = t.attempt }
    pending = nil
end

-- A registration the record refused: the creator deletes its own attempt (the server never deletes an untagged train).
function World.refuse(src, payload)
    TriggerClientEvent(Const.Event.trainDiscard, src, { h = payload.h, attempt = payload.attempt })
end

local function guardKey(hid, id)
    return ('%s:%d'):format(hid, id)
end

local function wanted(h, p)
    if not h or h.stage == 'done' or h.id ~= p.h then return false end
    for _, g in ipairs(h.guards) do
        if g.id == p.id then return g.ped == p.ped end
    end
    return false
end

local function spawnGuard(h, g)
    local key = guardKey(h.id, g.id)
    local pose = World.poseOf(h, Layout.carIndex(g.anchor.car, #h.train.cars))
    if not pose then return end
    local at = Geometry.toWorld(pose.pos, pose.rot, g.anchor.off)
    local heading = ((pose.rot.z or 0) + g.anchor.heading) % 360
    local profile = cfg.Guards.profiles[g.profile] or cfg.Guards.profiles[cfg.Guards.difficulty]
    local model = profile.models[(g.id - 1) % #profile.models + 1]
    local hid, id = h.id, g.id
    spawning[key] = true
    CreateThread(function()
        Wait(0)
        local ped = CreatePed(26, joaat(model), at.x, at.y, at.z, heading, true, false)
        local deadline = GetGameTimer() + SPAWN_WAIT_MS
        while not exists(ped) and GetGameTimer() < deadline do Wait(0) end
        spawning[key] = nil
        if not exists(ped) then return end
        SetEntityOrphanMode(ped, 2)
        GiveWeaponToPed(ped, joaat(profile.weapon), 250, false, true)
        SetPedArmour(ped, profile.armour)
        setTag(ped, hid, 'guard', id)
        if report({ type = 'guard_spawned', id = id, ped = ped, net = NetworkGetNetworkIdFromEntity(ped) }) then
            peds[key] = { h = hid, id = id, ped = ped }
        else
            DeleteEntity(ped)
        end
    end)
end

local function convergeGuards(h)
    for key, p in pairs(peds) do
        if not wanted(h, p) then
            peds[key] = nil
            if exists(p.ped) then DeleteEntity(p.ped) end
        end
    end
    if not h or h.stage == 'done' or h.train.status ~= 'live' then return end
    local budget = GUARDS_PER_PASS
    for _, g in ipairs(h.guards) do
        if budget == 0 then break end
        if not g.ped and not g.dead and not spawning[guardKey(h.id, g.id)] then
            budget = budget - 1
            spawnGuard(h, g)
        end
    end
end

-- Applies the difference between the record and the world. Idempotent; runs after every step and every tick.
function World.converge(h)
    convergeTrain(h)
    convergeGuards(h)
end

-- Resource stop: everything goes now, because timers will not fire again.
function World.shutdown()
    for id, train in pairs(trains) do
        if exists(train.engine) then DeleteTrain(train.engine) end
        trains[id] = nil
    end
    discardPending()
    World.sweep(nil)
    peds = {}
    World.clearKeys()
end

return World
