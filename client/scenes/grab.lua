-- Loot grab. Table loot: a two-handed grab, the player between the doors and the table. The pile stays on the table
-- and vanishes as the hands close on it, which is when the grab commits; a grab that does not commit shows it again.
-- Generic loot (crates): a progress circle over a pickup clip.

local Geometry = require 'core.geometry'
local Layout = require 'core.layout'
local Props = require 'client.props'
local State = require 'client.state'
local Sync = require 'client.scenes.sync'

local scenes = Config.Scenes.grab

local function styleOf(kind)
    local visual = Config.Visuals.loot[kind]
    return visual and visual.grab or 'generic'
end

local function lootOf(lootKey)
    local slotKey, idx = Layout.parseLoot(lootKey)
    local unit = State.cargo and State.cargo.units[slotKey]
    return unit and unit.loot and unit.loot[idx]
end

local function timeline(scope, lootKey)
    local s = scenes.table
    local slotKey, idx = Layout.parseLoot(lootKey)
    local pile = Props.entity(('%s:loot:%d'):format(slotKey, idx))
    if not pile then return nil end
    lib.requestAnimDict(s.dict)
    local pos, rot = GetEntityCoords(pile), GetEntityRotation(pile, 2)
    local tl = {
        dict = s.dict,
        origin = { pos = Geometry.toWorld(pos, rot, s.stand), rot = rot },
        roles = { pile = pile },
        segments = { {
            from = 0.0, to = 1.0, ms = Sync.duration(s.dict, s.clip),
            clips = { player = s.clip }, shown = { pile = { to = s.takeAt } },
        } },
    }
    scope:defer(function()
        local loot = lootOf(lootKey)
        if not tl.taken and loot and not loot.taken and DoesEntityExist(pile) then SetEntityVisible(pile, true, false) end
    end)
    return tl
end

local function generic(claim, ctl)
    local s = scenes.generic
    ctl:anchor(GetEntityCoords(cache.ped))
    ctl:started(GetNetworkTimeAccurate())
    local done = lib.progressCircle({
        duration = s.durationMs,
        label = Config.Targets.collect.label:format(Config.Visuals.loot[claim.meta.kind].label),
        position = 'bottom',
        canCancel = true,
        disable = { move = true, car = true, combat = true },
        anim = { dict = s.dict, clip = s.clip, flag = 0 },
    })
    if not done then return false, ctl.reason or 'cancelled' end
    return true
end

return {
    act = function(claim, ctl)
        if styleOf(claim.meta.kind) == 'generic' then return generic(claim, ctl) end
        local tl = timeline(ctl.scope, claim.target)
        if not tl then return false, 'missing' end
        local ready, reason = Sync.perform(tl, ctl, function(_, phase) return phase >= scenes.table.takeAt end)
        if not ready then return false, reason end
        return true, nil, function(ok)
            tl.taken = ok
            repeat
                local _, _, done = Sync.step(ctl.run)
                Wait(0)
            until done
        end
    end,
    view = function(target, entry, alive)
        local loot = lootOf(target)
        if not loot then return false end
        if styleOf(loot.kind) == 'generic' then return true end
        return Sync.view(function(scope) return timeline(scope, target) end, entry.t, alive)
    end,
}
