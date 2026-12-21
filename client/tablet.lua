-- The manifest tablet. After the hack each crew member on foot takes out a tablet (a held prop and an upper-body clip)
-- and reads the manifest on it. It takes no NUI focus, so the player can still walk; Escape, Backspace or right mouse
-- put it away, and so do a fall, death, getting hit, getting into a vehicle or starting an interaction.

local State = require 'client.state'
local Hud = require 'client.hud'
local Interact = require 'client.interact'

local cfg = Config.Scenes.tablet
local COMMAND = 'thmanifest'
local PAUSE, CANCEL = 200, 177 -- Escape (pause menu); Backspace, Escape or right mouse
local BLOCKED = { 24, 25, 37, 44, 140, 141, 142, 199, 200, 257, 263 } -- attack, aim, weapon wheel, cover, melee, pause
local ANIM_FLAGS = 49 -- loop, upper body, keep control

local Tablet = {}

-- The tablet in hand, or nil when it is put away. A thread that outlives its session cleans up after itself.
local session
local shownFor

local function putAway(s)
    if s.prop and DoesEntityExist(s.prop) then DeleteEntity(s.prop) end
    s.prop = nil
    if s.anim then StopAnimTask(cache.ped, cfg.dict, cfg.clip, 2.0) end
    s.anim = false
end

function Tablet.close()
    local s = session
    if not s then return end
    session = nil
    Hud.event('manifest', { open = false })
    putAway(s)
end

-- Without the clip or the prop the manifest still shows, just not in the player's hands.
local function hold(s)
    local ped = cache.ped
    local dict = pcall(lib.requestAnimDict, cfg.dict)
    local model, hash = pcall(lib.requestModel, Config.Models.tablet)
    if session ~= s then
        if model then SetModelAsNoLongerNeeded(hash) end
        return
    end
    if not (dict and model) then
        s.showAt = GetGameTimer()
        return
    end
    TaskPlayAnim(ped, cfg.dict, cfg.clip, 3.0, 3.0, -1, ANIM_FLAGS, 0.0, false, false, false)
    s.anim = true
    local at = GetEntityCoords(ped)
    s.prop = CreateObject(hash, at.x, at.y, at.z + 0.2, false, false, false)
    SetModelAsNoLongerNeeded(hash)
    SetEntityCollision(s.prop, false, false)
    local o, r = cfg.offset, cfg.rotation
    AttachEntityToEntity(s.prop, ped, GetPedBoneIndex(ped, cfg.bone), o.x, o.y, o.z, r.x, r.y, r.z,
        true, false, false, false, 2, true)
    s.showAt = GetGameTimer() + cfg.raiseMs
end

-- True when the player lost health or armour since the last frame.
local function hurt(s, ped)
    local health, armour = GetEntityHealth(ped), GetPedArmour(ped)
    local hit = s.health and (health < s.health or armour < s.armour)
    s.health, s.armour = health, armour
    return hit
end

local function interrupted(s, ped)
    return IsDisabledControlJustPressed(0, PAUSE) or IsControlJustPressed(0, CANCEL)
        or IsPedDeadOrDying(ped, true) or LocalPlayer.state.isDead or IsPedRagdoll(ped) or Interact.busy()
        or hurt(s, ped)
        or (s.onFoot and (IsPedInAnyVehicle(ped, true) or GetVehiclePedIsTryingToEnter(ped) ~= 0))
end

-- The arrival countdown, which only means something until the train is caught. Its ms was counted when the view
-- arrived, so the time since then comes off.
local function timerOf(view)
    local t = view.stage == 'intercept' and view.timer
    if not t then return nil end
    local since = GetGameTimer() - (State.viewAt or GetGameTimer())
    return { label = t.label, danger = t.danger, ms = math.max(0, t.ms - since) }
end

-- auto: the first showing after the hack, which waits for the hack scene to finish before the tablet comes out.
function Tablet.open(auto)
    local view = State.view
    if session or not (view and view.manifest) then return end
    if not auto and Interact.busy() then return end
    local s = { anim = false, recheck = 0 }
    session = s
    CreateThread(function()
        while auto and Interact.busy() and session == s do Wait(100) end
        if session ~= s then return end
        s.onFoot = not IsPedInAnyVehicle(cache.ped, false)
        if s.onFoot then
            CreateThread(function() hold(s) end)
        else
            s.showAt = GetGameTimer()
        end
        while session == s do
            for _, control in ipairs(BLOCKED) do DisableControlAction(0, control, true) end
            local ped = cache.ped
            if interrupted(s, ped) then
                Tablet.close()
                break
            end
            local now = GetGameTimer()
            if not s.shown and s.showAt and now >= s.showAt then
                s.shown = true
                view = State.view or view
                Hud.event('manifest', { open = true, manifest = view.manifest, timer = timerOf(view) })
            end
            if s.anim and now >= s.recheck then
                s.recheck = now + 500
                if not IsEntityPlayingAnim(ped, cfg.dict, cfg.clip, 3) then
                    TaskPlayAnim(ped, cfg.dict, cfg.clip, 3.0, 3.0, -1, ANIM_FLAGS, 0.0, false, false, false)
                end
            end
            Wait(0)
        end
    end)
end

-- Called with every crew view. The tablet comes out once per heist, when the manifest first arrives.
function Tablet.sync(view)
    if not (view and view.manifest) then
        Tablet.close()
        return
    end
    if session and session.shown then Hud.event('manifest:timer', { timer = timerOf(view) }) end
    if view.stage ~= 'intercept' or shownFor == view.h then return end
    shownFor = view.h
    if IsPedInAnyVehicle(cache.ped, false) then
        Hud.toast({ kind = 'info', title = 'Manifest received', text = ('Read it with /%s'):format(COMMAND), icon = 'fa-solid fa-laptop' })
    else
        Tablet.open(true)
    end
end

function Tablet.init()
    RegisterCommand(COMMAND, function()
        if session then Tablet.close() else Tablet.open(false) end
    end, false)
end

function Tablet.reset()
    Tablet.close()
    shownFor = nil
end

return Tablet
