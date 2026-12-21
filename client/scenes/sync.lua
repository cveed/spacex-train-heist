-- Synchronised-scene playback shared by the actor and every viewer.
-- A timeline is { dict, origin = { pos, rot }, roles = { role -> entity }, segments = { { from, to, ms, loop?,
-- blendIn?, clips = { role -> clip }, shown? = { role -> { from?, to? } } } },
-- fx = { { role, bone, asset, name, from, to } }, sounds? }.
-- Props follow the network clock through Render.phase, so a late or distant viewer lands on the actor's frame.
-- A role named in a segment's `shown` is visible only inside that phase window, the clip's create and delete tags. A
-- temp prop stays hidden until the scene first shows it. The actor's own ped plays a networked scene per segment;
-- remote players see it through task sync.

local Render = require 'core.render'
local Props = require 'client.props'

local Sync = {}

local open = {}

local Scope = {}
Scope.__index = Scope

function Sync.scope()
    local scope = setmetatable({ temps = {}, borrowed = {}, fx = {}, entities = {}, undo = {} }, Scope)
    open[scope] = true
    return scope
end

-- A closed scope takes nothing new: a reset can close it while a scene still loads, and anything taken after that
-- would outlive it.
function Scope:temp(model, at)
    local hash = lib.requestModel(model, 10000)
    if not open[self] then
        SetModelAsNoLongerNeeded(hash)
        return nil
    end
    local ent = CreateObjectNoOffset(hash, at.x + 0.0, at.y + 0.0, at.z + 0.0, false, false, false)
    SetModelAsNoLongerNeeded(hash)
    SetEntityCollision(ent, false, false)
    SetEntityVisible(ent, false, false)
    self.temps[#self.temps + 1] = ent
    self.entities[#self.entities + 1] = ent
    return ent
end

function Scope:borrow(key)
    if not open[self] then return nil end
    local ent = Props.borrow(key)
    if ent then
        self.borrowed[key] = ent
        self.entities[#self.entities + 1] = ent
    end
    return ent
end

function Scope:release(key)
    local ent = self.borrowed[key]
    if not ent then return end
    self.borrowed[key] = nil
    if DoesEntityExist(ent) then StopSynchronizedEntityAnim(ent, -8.0, true) end
    Props.release(key)
end

-- Runs fn when the scope closes, however the scene ends: finished, cancelled, errored or reset.
function Scope:defer(fn)
    self.undo[#self.undo + 1] = fn
end

function Scope:close()
    if not open[self] then return end
    open[self] = nil
    for _, handle in pairs(self.fx) do StopParticleFxLooped(handle, false) end
    self.fx = {}
    if self.net then
        NetworkStopSynchronisedScene(self.net)
        self.net = nil
    end
    for key in pairs(self.borrowed) do self:release(key) end
    for _, ent in ipairs(self.temps) do
        if DoesEntityExist(ent) then DeleteEntity(ent) end
    end
    self.temps = {}
    for i = #self.undo, 1, -1 do
        local ok, err = pcall(self.undo[i])
        if not ok then lib.print.error(err) end
    end
    self.undo = {}
end

local function startLocal(run, index, phase)
    local tl, seg = run.tl, run.tl.segments[index]
    local o = tl.origin
    local scene = CreateSynchronizedScene(o.pos.x + 0.0, o.pos.y + 0.0, o.pos.z + 0.0, o.rot.x + 0.0, o.rot.y + 0.0,
        o.rot.z + 0.0, 2)
    SetSynchronizedSceneHoldLastFrame(scene, true)
    SetSynchronizedSceneLooped(scene, seg.loop or false)
    for role, clip in pairs(seg.clips) do
        local ent = tl.roles[role]
        if ent and role ~= 'player' then
            PlaySynchronizedEntityAnim(ent, scene, clip, tl.dict, 1000.0, -8.0, 0, 1000.0)
        end
    end
    SetSynchronizedScenePhase(scene, phase)
    SetSynchronizedSceneRate(scene, 1.0)
    return scene
end

local function effects(run, index, phase)
    for i, fx in ipairs(run.tl.fx or {}) do
        local ent = run.tl.roles[fx.role]
        local on = ent and (fx.segment == nil or fx.segment == index) and phase >= fx.from and phase < fx.to
        local handle = run.scope.fx[i]
        if on and not handle then
            UseParticleFxAsset(fx.asset)
            run.scope.fx[i] = StartParticleFxLoopedOnEntityBone(fx.name, ent, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                GetEntityBoneIndexByName(ent, fx.bone), 1.0, false, false, false)
        elseif handle and not on then
            StopParticleFxLooped(handle, false)
            run.scope.fx[i] = nil
        end
    end
    for i, sound in ipairs(run.tl.sounds or {}) do
        if not run.played[i] and phase >= sound.at and (run.lastPhase or 0) < sound.at then
            PlaySoundFromEntity(-1, sound.name, run.tl.roles[run.tl.soundRole], 0, false, 0)
        end
        if phase >= sound.at then run.played[i] = true end
    end
    local shown = run.tl.segments[index].shown or {}
    for role, ent in pairs(run.tl.roles) do
        local w = shown[role]
        local on = not w or (phase >= (w.from or 0.0) and phase < (w.to or math.huge))
        if run.visible[role] ~= on then
            SetEntityVisible(ent, on, false)
            run.visible[role] = on
        end
    end
    run.lastPhase = phase
end

function Sync.prepare(tl)
    lib.requestAnimDict(tl.dict)
    for _, fx in ipairs(tl.fx or {}) do lib.requestNamedPtfxAsset(fx.asset) end
end

function Sync.run(tl, scope, t0)
    return { tl = tl, scope = scope, t0 = t0, played = {}, visible = {} }
end

function Sync.step(run)
    local index, phase, done = Render.phase(run.tl.segments, GetNetworkTimeAccurate() - run.t0)
    if index ~= run.segment then
        run.segment = index
        run.scene = startLocal(run, index, phase)
        if run.onSegment then run.onSegment(index, phase) end
    elseif math.abs(GetSynchronizedScenePhase(run.scene) - phase) > 0.02 then
        SetSynchronizedScenePhase(run.scene, phase)
    end
    if done then SetSynchronizedSceneRate(run.scene, 0.0) end
    effects(run, index, phase)
    return index, phase, done
end

function Sync.duration(dict, clip)
    return GetAnimDuration(dict, clip) * 1000
end

function Sync.view(build, t0, alive)
    local scope = Sync.scope()
    local ok, tl = pcall(build, scope)
    if not ok or not tl then
        scope:close()
        return false
    end
    Sync.prepare(tl)
    local run = Sync.run(tl, scope, t0)
    while alive() do
        Sync.step(run)
        Wait(0)
    end
    scope:close()
    return true
end

function Sync.perform(tl, ctl, ready)
    local ped = cache.ped
    local scope = ctl.scope
    local o, first = tl.origin, tl.segments[1]
    Sync.prepare(tl)

    local start = GetAnimInitialOffsetPosition(tl.dict, first.clips.player, o.pos.x + 0.0, o.pos.y + 0.0, o.pos.z + 0.0,
        o.rot.x + 0.0, o.rot.y + 0.0, o.rot.z + 0.0, first.from + 0.0, 2)
    local face = GetAnimInitialOffsetRotation(tl.dict, first.clips.player, o.pos.x + 0.0, o.pos.y + 0.0, o.pos.z + 0.0,
        o.rot.x + 0.0, o.rot.y + 0.0, o.rot.z + 0.0, first.from + 0.0, 2)
    TaskGoStraightToCoord(ped, start.x, start.y, start.z, 1.0, 3000, face.z, 0.05)
    local deadline = GetGameTimer() + 3000
    while #(GetEntityCoords(ped).xy - start.xy) > 0.3 and GetGameTimer() < deadline do
        if ctl.reason then return false, ctl.reason end
        Wait(0)
    end
    ctl:anchor(start)

    local run = Sync.run(tl, scope, GetNetworkTimeAccurate())
    run.onSegment = function(index, phase)
        local seg = tl.segments[index]
        if scope.net then NetworkStopSynchronisedScene(scope.net) end
        local net = NetworkCreateSynchronisedScene(o.pos.x + 0.0, o.pos.y + 0.0, o.pos.z + 0.0, o.rot.x + 0.0,
            o.rot.y + 0.0, o.rot.z + 0.0, 2, true, seg.loop or false, seg.loop and 1.0 or seg.to + 0.0, phase + 0.0, 1.0)
        NetworkAddPedToSynchronisedScene(ped, net, tl.dict, seg.clips.player, seg.blendIn or 1.5, -4.0, 1, 16, 1000.0, 0)
        NetworkStartSynchronisedScene(net)
        scope.net = net
    end
    ctl:started(run.t0)
    ctl.run = run

    while true do
        if ctl.reason then return false, ctl.reason end
        local index, phase, done = Sync.step(run)
        if done or (ready and ready(index, phase)) then return true end
        Wait(0)
    end
end

function Sync.follow(tl, scope)
    Sync.prepare(tl)
    local run = Sync.run(tl, scope, GetNetworkTimeAccurate())
    local o = tl.origin
    run.onSegment = function(index, phase)
        local seg = tl.segments[index]
        if scope.net then NetworkStopSynchronisedScene(scope.net) end
        local net = NetworkCreateSynchronisedScene(o.pos.x + 0.0, o.pos.y + 0.0, o.pos.z + 0.0, o.rot.x + 0.0,
            o.rot.y + 0.0, o.rot.z + 0.0, 2, false, false, seg.to + 0.0, phase + 0.0, 1.0)
        NetworkAddPedToSynchronisedScene(cache.ped, net, tl.dict, seg.clips.player, 4.0, -4.0, 1, 16, 1000.0, 0)
        NetworkStartSynchronisedScene(net)
        scope.net = net
    end
    repeat
        local _, _, done = Sync.step(run)
        Wait(0)
    until done
end

function Sync.reset()
    for scope in pairs(open) do scope:close() end
end

return Sync
