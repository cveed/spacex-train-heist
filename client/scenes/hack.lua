-- Depot hack: the USB stick goes into the terminal and the puzzle runs on the phone while the loop plays; the exit is
-- the success or failure reaction. Each prop plays <clip>_<model>. Closing the NUI cancels the claim.

local Hud = require 'client.hud'
local Sync = require 'client.scenes.sync'
local World = require 'client.world'

local cfg = Config.Scenes.hack
local ORIGIN = cfg.origin

local function segment(name, loop)
    local clip = cfg.clips[name]
    local clips = { player = clip }
    for _, role in ipairs(cfg.props) do clips[role] = clip .. '_' .. Config.Models[role] end
    return {
        from = 0.0, to = 1.0, ms = Sync.duration(cfg.dict, clip), loop = loop, clips = clips, shown = cfg.shown[name],
    }
end

local function timeline(scope, terminal)
    if not terminal then return nil end
    lib.requestAnimDict(cfg.dict)
    local pos = GetOffsetFromEntityInWorldCoords(terminal, ORIGIN.x, ORIGIN.y, ORIGIN.z)
    local roles = {}
    for _, role in ipairs(cfg.props) do roles[role] = scope:temp(Config.Models[role], pos) end
    return {
        dict = cfg.dict,
        origin = { pos = pos, rot = vec3(0.0, 0.0, GetEntityHeading(terminal)) },
        roles = roles,
        segments = { segment('enter', false), segment('loop', true) },
    }
end

local function close(result)
    Hud.event('hack:close', { result = result })
end

return {
    act = function(claim, ctl)
        local tl = timeline(ctl.scope, World.entity('terminal:' .. tostring(claim.meta.depot)))
        if not tl then return false, 'missing' end
        local ready, reason = Sync.perform(tl, ctl, function(index) return index == 2 end)
        if not ready then return false, reason end

        local p = claim.params
        local box = Hud.ask('hack', 'hack:open', { puzzle = p.puzzle, terminal = p.terminal or claim.meta.label, freight = p.freight or '' })
        while not box.done do
            if ctl.reason then
                Hud.answer('hack', false)
                close('cancelled')
                return false, ctl.reason
            end
            Sync.step(ctl.run)
            Wait(0)
        end
        if not box.value then
            close('cancelled')
            return false, 'cancelled'
        end
        return true, { rotations = box.value }, function(ok)
            close(ok and 'solved' or 'failed')
            tl.segments = { segment(ok and 'solved' or 'failed', false) }
            Sync.follow(tl, ctl.scope)
        end
    end,
    view = function(_, entry, alive)
        local actor = GetPlayerFromServerId(entry.by)
        if actor == -1 then return false end
        local terminal = World.nearest('terminal', GetEntityCoords(GetPlayerPed(actor)), 5.0)
        return Sync.view(function(scope) return timeline(scope, terminal) end, entry.t, alive)
    end,
}
