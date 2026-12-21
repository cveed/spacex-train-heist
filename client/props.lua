-- Reconciler for the local heist props: compares Render.desired with what exists on this client and applies the
-- difference. Creation, pose pins, collision swaps, stream-out and cleanup all go through converge().
-- A scene may borrow a prop; the reconciler leaves a borrowed prop alone and re-places it on release.

local Render = require 'core.render'
local Geometry = require 'core.geometry'
local State = require 'client.state'
local Train = require 'client.train'

local Props = {}

local records = {}
local optionsFor
local running, again = false, false
local failedModels = {}

function Props.setup(fn)
    optionsFor = fn
end

local function fmt(v)
    return ('%.3f,%.3f,%.3f'):format(v.x, v.y, v.z)
end

local function placement(spec)
    local pose = spec.pose
    if pose and pose.origin then
        lib.requestAnimDict(pose.dict)
        local p = GetAnimInitialOffsetPosition(pose.dict, pose.clip, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, pose.phase, 2)
        local r = GetAnimInitialOffsetRotation(pose.dict, pose.clip, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, pose.phase, 2)
        local o = pose.origin
        return Geometry.toWorld(o.off, o.rot, p), Geometry.vec(r.x, r.y, o.rot.z + r.z)
    end
    return spec.off, spec.rot
end

local function place(rec)
    local off, rot = placement(rec.spec)
    local collision = rec.spec.collision and true or false
    local where = rec.mode .. fmt(off) .. fmt(rot) .. tostring(collision)
    if rec.applied.where == where then return end
    local ent = rec.entity
    if rec.mode == 'attached' then
        AttachEntityToEntity(ent, rec.parent, 0, off.x + 0.0, off.y + 0.0, off.z + 0.0, rot.x + 0.0, rot.y + 0.0,
            rot.z + 0.0, false, false, collision, false, 2, true)
    else
        local pos, r = off, rot
        if rec.parent then
            pos = GetOffsetFromEntityInWorldCoords(rec.parent, off.x + 0.0, off.y + 0.0, off.z + 0.0)
            local cr = GetEntityRotation(rec.parent, 2)
            r = Geometry.vec(cr.x + rot.x, cr.y + rot.y, cr.z + rot.z)
        end
        if IsEntityAttached(ent) then DetachEntity(ent, false, false) end
        SetEntityCoordsNoOffset(ent, pos.x + 0.0, pos.y + 0.0, pos.z + 0.0, false, false, false)
        SetEntityRotation(ent, r.x + 0.0, r.y + 0.0, r.z + 0.0, 2, false)
        FreezeEntityPosition(ent, true)
    end
    rec.applied.where = where
end

local function pin(rec)
    local pose, ent = rec.spec.pose, rec.entity
    local sig = pose and ('%s/%s@%.3f'):format(pose.dict, pose.clip, pose.phase) or ''
    if rec.applied.pose == sig then return end
    local prev = rec.applied.poseData
    if prev then StopEntityAnim(ent, prev.clip, prev.dict, 3.0) end
    rec.applied.poseData = nil
    if pose then
        lib.requestAnimDict(pose.dict)
        local phase = math.min(pose.phase, 0.999)
        PlayEntityAnim(ent, pose.clip, pose.dict, 1000.0, false, true, false, phase, 0)
        Wait(0)
        if not IsEntityPlayingAnim(ent, pose.dict, pose.clip, 3) then return end
        SetEntityAnimCurrentTime(ent, pose.dict, pose.clip, phase)
        SetEntityAnimSpeed(ent, pose.dict, pose.clip, 0.0)
        rec.applied.poseData = pose
    end
    rec.applied.pose = sig
end

local function effect(rec)
    local fx = rec.spec.fx
    local sig = fx and (fx.asset .. '/' .. fx.name) or ''
    if rec.applied.fx == sig then return end
    if rec.fx then StopParticleFxLooped(rec.fx, false) end
    rec.fx = nil
    if fx then
        lib.requestNamedPtfxAsset(fx.asset)
        UseParticleFxAsset(fx.asset)
        rec.fx = StartParticleFxLoopedOnEntity(fx.name, rec.entity, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, false, false, false)
    end
    rec.applied.fx = sig
end

local function target(rec)
    local spec = rec.spec
    local sig = spec.targets and (spec.targets .. '/' .. tostring(spec.meta.kind)) or nil
    if rec.targets == sig then return end
    if rec.targets then exports.ox_target:removeLocalEntity(rec.entity) end
    if sig then exports.ox_target:addLocalEntity(rec.entity, optionsFor(spec)) end
    rec.targets = sig
end

local function apply(rec)
    local spec, ent = rec.spec, rec.entity
    place(rec)
    if rec.applied.collision ~= spec.collision then
        SetEntityCollision(ent, spec.collision, spec.collision)
        rec.applied.collision = spec.collision
    end
    if spec.tint and rec.applied.tint ~= spec.tint then
        SetObjectTextureVariation(ent, spec.tint)
        rec.applied.tint = spec.tint
    end
    pin(rec)
    effect(rec)
    target(rec)
end

local function destroy(rec)
    if rec.targets then exports.ox_target:removeLocalEntity(rec.entity) end
    if rec.fx then StopParticleFxLooped(rec.fx, false) end
    if DoesEntityExist(rec.entity) then DeleteEntity(rec.entity) end
    records[rec.key] = nil
end

local function create(key, spec, parent, mode)
    if failedModels[spec.model] then return end
    local ok, hash = pcall(lib.requestModel, spec.model, 10000)
    if not ok then
        failedModels[spec.model] = true
        lib.print.error(('cannot load %s for %s'):format(spec.model, key))
        return
    end
    local at = parent and GetEntityCoords(parent) or spec.off
    local ent = CreateObjectNoOffset(hash, at.x + 0.0, at.y + 0.0, at.z + 0.0, false, false, false)
    SetModelAsNoLongerNeeded(hash)
    if ent == 0 then return end
    local rec = { key = key, entity = ent, spec = spec, parent = parent, mode = mode, applied = {} }
    records[key] = rec
    apply(rec)
end

local function modeOf(spec, detach)
    if not spec.car or detach then return 'world' end
    return 'attached'
end

local function convergeOnce()
    local heist = State.heist
    local desired = heist and Render.desired(heist, State.cargo, State.guards, Config) or {}
    local cars = Train.cars()
    local detach = Config.Render.detachWhenStopped and heist and (heist.stage == 'stopped' or heist.stage == 'escape')

    for key, rec in pairs(records) do
        if not rec.borrowed then
            local spec = desired[key]
            local parent = spec and spec.car and cars[spec.car]
            if not spec or spec.model ~= rec.spec.model or parent ~= rec.parent or modeOf(spec, detach) ~= rec.mode
                or not DoesEntityExist(rec.entity) then
                destroy(rec)
            end
        end
    end

    for key, spec in pairs(desired) do
        local parent = spec.car and cars[spec.car]
        local rec = records[key]
        if parent or not spec.car then
            if not rec then
                create(key, spec, parent, modeOf(spec, detach))
            elseif not rec.borrowed then
                rec.spec = spec
                apply(rec)
            end
        end
    end
end

function Props.converge()
    if running then
        again = true
        return
    end
    running = true
    repeat
        again = false
        local ok, err = pcall(convergeOnce)
        if not ok then lib.print.error(err) end
    until not again
    running = false
end

function Props.request()
    if running then
        again = true
    else
        CreateThread(Props.converge)
    end
end

function Props.entity(key)
    local rec = records[key]
    return rec and DoesEntityExist(rec.entity) and rec.entity or nil
end

function Props.borrow(key)
    local rec = records[key]
    if not rec or not DoesEntityExist(rec.entity) then return nil end
    rec.borrowed = (rec.borrowed or 0) + 1
    if IsEntityAttached(rec.entity) then DetachEntity(rec.entity, false, false) end
    FreezeEntityPosition(rec.entity, false)
    rec.applied.where, rec.applied.pose = nil, nil
    return rec.entity
end

function Props.release(key)
    local rec = records[key]
    if not rec or not rec.borrowed then return end
    rec.borrowed = rec.borrowed > 1 and rec.borrowed - 1 or nil
    if not rec.borrowed then Props.request() end
end

function Props.each(fn)
    for key, rec in pairs(records) do
        if DoesEntityExist(rec.entity) then fn(key, rec.entity, rec.spec) end
    end
end

function Props.keyOf(entity)
    for key, rec in pairs(records) do
        if rec.entity == entity then return key end
    end
end

function Props.reset()
    for _, rec in pairs(records) do destroy(rec) end
    failedModels = {}
    if running then again = true end
end

return Props
