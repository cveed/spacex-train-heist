-- Thermite: the player plants a charge on the lock. The scene origin is solved so the charge's last frame lands on
-- the lock point, facing the door like the player. After commit the reconciler shows the burning charge and smoke.

local Props = require 'client.props'
local Sync = require 'client.scenes.sync'

local cfg = Config.Scenes.thermite
local lockPoint = Config.Layout.lock

local function timeline(scope, slotKey)
    local container = Props.entity(slotKey)
    if not container then return nil end
    lib.requestAnimDict(cfg.dict)
    local lock = GetOffsetFromEntityInWorldCoords(container, lockPoint.x, lockPoint.y, lockPoint.z)
    local heading = GetEntityHeading(container)
    local reach = GetAnimInitialOffsetPosition(cfg.dict, cfg.clips.charge, 0.0, 0.0, 0.0, 0.0, 0.0, heading, 1.0, 2)
    local origin = lock - reach
    return {
        dict = cfg.dict,
        origin = { pos = origin, rot = vec3(0.0, 0.0, heading) },
        roles = { charge = scope:temp(Config.Models.thermite, origin) },
        segments = { {
            from = cfg.from, to = cfg.to, ms = (cfg.to - cfg.from) * Sync.duration(cfg.dict, cfg.clips.player),
            clips = { player = cfg.clips.player, charge = cfg.clips.charge },
        } },
    }
end

local Thermite = {
    act = function(claim, ctl)
        local tl = timeline(ctl.scope, claim.target)
        if not tl then return false, 'missing' end
        return Sync.perform(tl, ctl)
    end,
    view = function(target, entry, alive)
        return Sync.view(function(scope) return timeline(scope, target) end, entry.t, alive)
    end,
}

-- burning -> cut seen live plays the door explosion and its sounds once on every client in range; a late joiner
-- never sees the burning state, so no blast.
function Thermite.transitions(cargo, before)
    if not (cargo and before and cargo.h == before.h) then return end
    for slotKey, unit in pairs(cargo.units) do
        local old = before.units[slotKey]
        local container = Props.entity(slotKey)
        if old and old.state == 'burning' and unit.state == 'cut' and container then
            local at = GetOffsetFromEntityInWorldCoords(container, lockPoint.x, lockPoint.y, lockPoint.z)
            local rot = GetEntityRotation(container, 2)
            lib.requestNamedPtfxAsset(cfg.explosion.asset)
            UseParticleFxAsset(cfg.explosion.asset)
            StartParticleFxNonLoopedAtCoord(cfg.explosion.name, at.x, at.y, at.z, rot.x, rot.y, rot.z, 1.0, false, false, false)
            for _, sound in ipairs(cfg.blast) do
                PlaySoundFromCoord(-1, sound.name, at.x, at.y, at.z, sound.set, false, 0, false)
            end
        end
    end
end

return Thermite
