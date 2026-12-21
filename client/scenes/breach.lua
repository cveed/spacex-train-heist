-- Container breach: two windows of one 11.4 s synchronised scene, Config.Scenes.breach.segments. The cut window
-- (grinder, sparks, lock drops) and the open window (doors swing). Origin = container origin and heading.

local Props = require 'client.props'
local State = require 'client.state'
local Sync = require 'client.scenes.sync'

local cfg = Config.Scenes.breach

local DEFAULT_SKILL = { 'easy', 'easy', 'medium' }

local function timeline(scope, slotKey, segment)
    local container = Props.entity(slotKey)
    if not container then return nil end
    local pos, rot = GetEntityCoords(container), GetEntityRotation(container, 2)
    local window = cfg.segments[segment]

    local roles = {
        container = scope:borrow(slotKey),
        lock = scope:borrow(slotKey .. ':lock'),
    }
    if segment == 'cut' then roles.grinder = scope:temp(Config.Models.grinder, pos) end

    local clips = {}
    for role, clip in pairs(cfg.clips) do
        if role == 'player' or roles[role] then clips[role] = clip end
    end
    return {
        dict = cfg.dict,
        origin = { pos = pos, rot = rot },
        roles = roles,
        segments = { {
            from = window.from, to = window.to, ms = (window.to - window.from) * cfg.durationMs,
            blendIn = window.blendIn, clips = clips,
        } },
        fx = segment == 'cut' and {
            { role = 'grinder', bone = cfg.grinderBone, asset = cfg.sparks.asset, name = cfg.sparks.name,
              from = cfg.sparks.from, to = cfg.sparks.to },
        } or nil,
        sounds = cfg.playSounds and cfg.sounds or nil,
        soundRole = 'container',
    }
end

local function scene(segment)
    return {
        act = function(claim, ctl)
            local skill = claim.params.skill
            if skill == nil and not (State.view.rules and State.view.rules.skill == false) then skill = DEFAULT_SKILL end
            if segment == 'cut' and skill then
                if not lib.skillCheck(skill) then return false, 'skill' end
                if ctl.reason then return false, ctl.reason end
            end
            local tl = timeline(ctl.scope, claim.target, segment)
            if not tl then return false, 'missing' end
            return Sync.perform(tl, ctl)
        end,
        view = function(target, entry, alive)
            return Sync.view(function(scope) return timeline(scope, target, segment) end, entry.t, alive)
        end,
    }
end

return { cut = scene('cut'), open = scene('open') }
