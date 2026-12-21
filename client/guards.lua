-- Guard AI on the client that owns each guard ped: profile once per ownership gain, riding/free attachment, and
-- combat against the server's hostile set only, with the target picked by core/tactics.lua.

local State = require 'client.state'
local Train = require 'client.train'
local World = require 'client.world'
local Geometry = require 'core.geometry'
local Tactics = require 'core.tactics'

local Guards = {}

local GROUP = 'TH_GUARD'
local NEUTRAL = 3
local DEFAULT_ENGAGE_M = 60.0
local SNAP_RANGE = 2.0
local SENSE_M = 200.0
local RETASK_MS = 4000
local VOLLEY_MS = 6000
local NEVER_LOSE_TARGET = 1
local FALLBACK = { accuracy = 35, combatAbility = 1, combatRange = 1, combatMovement = 2 }
-- Use cover, always fight, flank, fight unarmed, charge a target that stays in cover, never flee from combat.
local COMBAT_ATTRIBUTES = { 0, 5, 42, 46, 50, 58 }

local owned = {}
local group

local function relationship()
    if group then return group end
    local hash = joaat(GROUP)
    if not DoesRelationshipGroupExist(hash) then AddRelationshipGroup(GROUP) end
    local player = joaat('PLAYER')
    SetRelationshipBetweenGroups(NEUTRAL, hash, player)
    SetRelationshipBetweenGroups(NEUTRAL, player, hash)
    group = hash
    return hash
end

local function profile(ped, doc, name)
    local p = doc.profiles and doc.profiles[name] or FALLBACK
    SetPedRelationshipGroupHash(ped, relationship())
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedFleeAttributes(ped, 0, false)
    for _, attribute in ipairs(COMBAT_ATTRIBUTES) do SetPedCombatAttributes(ped, attribute, true) end
    SetPedCombatMovement(ped, math.tointeger(p.combatMovement) or FALLBACK.combatMovement)
    SetPedTargetLossResponse(ped, NEVER_LOSE_TARGET)
    SetPedSeeingRange(ped, SENSE_M)
    SetPedHearingRange(ped, SENSE_M)
    SetPedKeepTask(ped, true)
    SetPedAccuracy(ped, math.tointeger(p.accuracy) or FALLBACK.accuracy)
    SetPedCombatAbility(ped, math.tointeger(p.combatAbility) or FALLBACK.combatAbility)
    SetPedCombatRange(ped, math.tointeger(p.combatRange) or FALLBACK.combatRange)
    -- Max health doubles as the "already applied" mark, so a migration does not heal the guard.
    local health = math.tointeger(p.health)
    if health and GetEntityMaxHealth(ped) ~= health then
        SetEntityMaxHealth(ped, health)
        SetEntityHealth(ped, health)
    end
end

local function anchorOf(car, g)
    return Geometry.toWorld(GetEntityCoords(car), GetEntityRotation(car, 2), g.off)
end

local function onGround(g)
    if g.ground ~= nil then return g.ground end
    return g.off.z <= 0.0
end

local function ride(ped, car, g)
    if IsEntityAttachedToEntity(ped, car) then return end
    ClearPedTasksImmediately(ped)
    AttachEntityToEntity(ped, car, 0, g.off.x + 0.0, g.off.y + 0.0, g.off.z + 0.0, 0.0, 0.0, (g.heading or 0.0) + 0.0,
        false, false, false, true, 2, true)
end

local function snap(ped, car, g)
    if not (car and onGround(g)) then return true end
    local at = anchorOf(car, g)
    local pos = GetEntityCoords(ped)
    if math.sqrt((pos.x - at.x) ^ 2 + (pos.y - at.y) ^ 2) > SNAP_RANGE then return true end
    local z = World.ground(at.x, at.y, at.z)
    if not z then return false end
    SetEntityCoordsNoOffset(ped, pos.x, pos.y, z, false, false, false)
    return true
end

local function hostilesOf(doc)
    local out = {}
    for _, id in ipairs(doc.hostiles or {}) do
        local player = GetPlayerFromServerId(id)
        local ped = player ~= -1 and GetPlayerPed(player) or 0
        if ped ~= 0 and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) then
            out[#out + 1] = { id = id, ped = ped, pos = GetEntityCoords(ped) }
        end
    end
    return out
end

local function carPositions(cars)
    local out = {}
    for _, car in pairs(cars) do out[#out + 1] = GetEntityCoords(car) end
    return out
end

local function pedOf(hostiles, id)
    for _, h in ipairs(hostiles) do
        if h.id == id then return h.ped end
    end
end

-- A rider fires volleys from where it stands. A guard on the ground runs the game's combat task, which takes cover,
-- advances and flanks on its own, so restarting it early only resets those decisions.
local function fight(ped, rec, id, target, now)
    if rec.target == id then
        local due
        if rec.riding then
            due = now - rec.at >= VOLLEY_MS
        else
            due = now - rec.at >= RETASK_MS and not IsPedInCombat(ped, target)
        end
        if not due then return end
    end
    if rec.riding then
        TaskShootAtEntity(ped, target, VOLLEY_MS, joaat('FIRING_PATTERN_BURST_FIRE'))
    else
        TaskCombatPed(ped, target, 0, 16)
    end
    rec.target, rec.at, rec.holding = id, now, false
end

-- A guard that just changed hands may still run the task its last owner gave it, so its first idle clears that too.
local function hold(ped, rec)
    if rec.holding then return end
    if rec.target or rec.inherited or not rec.riding then ClearPedTasks(ped) end
    if not rec.riding then TaskGuardCurrentPosition(ped, 10.0, 10.0, true) end
    rec.target, rec.holding, rec.inherited = nil, true, nil
end

function Guards.tick()
    local doc = State.guards
    local seen = {}
    if doc then
        local cars = Train.cars()
        local hostiles, carPos = hostilesOf(doc), carPositions(cars)
        local range, now = doc.engageRadius or DEFAULT_ENGAGE_M, GetGameTimer()
        for _, g in ipairs(doc.list or {}) do
            local ped = Train.fromNet(g.net, 'guard')
            if ped and Train.owns(ped) and not IsPedDeadOrDying(ped, true) then
                seen[g.net] = true
                local rec = owned[g.net]
                if not rec or rec.ped ~= ped then
                    rec = { ped = ped, inherited = true }
                    owned[g.net] = rec
                    profile(ped, doc, g.profile)
                end
                local riding, car = g.mode == 'riding', cars[g.car]
                if rec.riding ~= riding then rec.riding, rec.target, rec.holding = riding, nil, false end
                if riding then
                    if car then ride(ped, car, g) end
                else
                    if IsEntityAttached(ped) then DetachEntity(ped, true, true) end
                    if not rec.snapped then rec.snapped = snap(ped, car, g) end
                end
                local id = Tactics.target({ pos = GetEntityCoords(ped), riding = riding, target = rec.target }, hostiles, carPos, range)
                if id then fight(ped, rec, id, pedOf(hostiles, id), now) else hold(ped, rec) end
            end
        end
    end
    for net in pairs(owned) do
        if not seen[net] then owned[net] = nil end
    end
end

-- What the overlay needs to tell why a guard is idle: no alarm, no hostiles, a guard this client cannot find, an owner
-- elsewhere, no weapon, or no combat task.
function Guards.debug()
    local doc = State.guards or {}
    local out = { alarm = doc.alarm == true, hostiles = doc.hostiles or {}, listed = #(doc.list or {}), guards = {} }
    for _, g in ipairs(doc.list or {}) do
        local ped = Train.fromNet(g.net, 'guard')
        if ped then
            local rec = owned[g.net]
            out.guards[#out.guards + 1] = {
                ped = ped, net = g.net, mode = g.mode, profile = g.profile,
                owner = GetPlayerServerId(NetworkGetEntityOwner(ped)),
                target = rec and rec.target,
                armed = GetSelectedPedWeapon(ped) ~= joaat('WEAPON_UNARMED'),
                combat = IsPedInCombat(ped, 0),
            }
        end
    end
    return out
end

function Guards.reset()
    owned = {}
end

return Guards
