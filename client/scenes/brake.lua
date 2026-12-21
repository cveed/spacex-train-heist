-- Emergency brake: a plain task animation with a progress circle, the lever box playing its own clip. The carriage
-- moves, so instead of a synchronised scene the player is attached to it where the lever clip starts, relative to the
-- box. The scene's scope lets go of the player however the pull ends. Viewers pull the lever on their copy of the box.

local Props = require 'client.props'

local cfg = Config.Scenes.brake

local function lever(box, clip, phase)
    lib.requestAnimDict(cfg.dict)
    PlayEntityAnim(box, clip, cfg.dict, 1000.0, false, true, false, 0.0, 0)
    if phase and phase > 0 then
        Wait(0)
        SetEntityAnimCurrentTime(box, cfg.dict, clip, math.min(phase, 0.999))
    end
end

local function pin(ped, box, scope)
    local car = GetEntityAttachedTo(box)
    if car == 0 then return end
    local bp, br = GetEntityCoords(box), GetEntityRotation(box, 2)
    local p = GetAnimInitialOffsetPosition(cfg.dict, cfg.clips.enter, bp.x, bp.y, bp.z, br.x, br.y, br.z, 0.0, 2)
    local r = GetAnimInitialOffsetRotation(cfg.dict, cfg.clips.enter, bp.x, bp.y, bp.z, br.x, br.y, br.z, 0.0, 2)
    local at = GetOffsetFromEntityGivenWorldCoords(car, p.x, p.y, p.z)
    local yaw = r.z - GetEntityRotation(car, 2).z
    AttachEntityToEntity(ped, car, 0, at.x, at.y, at.z, 0.0, 0.0, yaw, false, false, false, false, 2, true)
    scope:defer(function()
        if IsEntityAttachedToEntity(ped, car) then DetachEntity(ped, true, false) end
    end)
end

return {
    act = function(_, ctl)
        local box = Props.entity('brake')
        if not box then return false, 'missing' end
        local ped = cache.ped
        lib.requestAnimDict(cfg.dict)
        if ctl.reason then return false, ctl.reason end
        pin(ped, box, ctl.scope)
        local reach = #(GetEntityCoords(ped) - GetEntityCoords(box)) + 1.5
        ctl:anchor(function() return GetEntityCoords(box), reach end)

        TaskPlayAnim(ped, cfg.dict, cfg.clips.enter, 4.0, -4.0, -1, 2, 0.0, false, false, false)
        lever(box, cfg.clips.leverEnter)
        ctl:started(GetNetworkTimeAccurate())
        local done = lib.progressCircle({
            duration = cfg.durationMs,
            label = Config.Targets.brake.label,
            position = 'bottom',
            canCancel = true,
            disable = { move = true, car = true, combat = true },
        })
        if not done then
            StopAnimTask(ped, cfg.dict, cfg.clips.enter, 2.0)
            if DoesEntityExist(box) then lever(box, cfg.clips.leverExit) end
            return false, ctl.reason or 'cancelled'
        end
        return true, nil, function()
            TaskPlayAnim(ped, cfg.dict, cfg.clips.exit, 4.0, -4.0, -1, 0, 0.0, false, false, false)
            if DoesEntityExist(box) then lever(box, cfg.clips.leverExit) end
            local untilAt = GetGameTimer() + math.floor(GetAnimDuration(cfg.dict, cfg.clips.exit) * 1000)
            while GetGameTimer() < untilAt and not IsPedDeadOrDying(ped, true) and not IsPedRagdoll(ped) do Wait(50) end
        end
    end,
    view = function(_, entry, alive)
        local box = Props.entity('brake')
        if not box then return false end
        lib.requestAnimDict(cfg.dict)
        local ms = GetAnimDuration(cfg.dict, cfg.clips.leverEnter) * 1000
        lever(box, cfg.clips.leverEnter, (GetNetworkTimeAccurate() - entry.t) / ms)
        while alive() do Wait(100) end
        if DoesEntityExist(box) then lever(box, cfg.clips.leverExit) end
        return true
    end,
}
