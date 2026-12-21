-- ox_target option sets for each kind of local entity. canInteract reads only the client caches.

local Render = require 'core.render'
local Const = require 'core.const'
local State = require 'client.state'
local Interact = require 'client.interact'

local Targets = {}

local T = Config.Targets
local L = Config.Layout
local A = Const.Action

local function option(rule, cfg, meta, select, extra)
    local opt = {
        name = 'th:' .. rule,
        label = cfg.label,
        icon = cfg.icon,
        distance = cfg.distance,
        canInteract = function() return Render.visible(rule, State, meta) end,
        onSelect = function() select(meta) end,
    }
    for k, v in pairs(extra or {}) do opt[k] = v end
    return opt
end

local function act(action)
    return function(meta) Interact.run(action, meta.target, meta) end
end

local atLock = { offset = L.lock, absoluteOffset = true, offsetSize = L.lockSize }
local atDoor = { offset = L.door, absoluteOffset = true, offsetSize = L.doorSize }

local sets = {
    container = function(meta)
        return {
            option('inspect', T.inspect, meta, Interact.inspect),
            option('cut', T.cut, meta, act(A.cut), atLock),
            option('thermite', T.thermite, meta, act(A.thermite), atLock),
            option('open', T.open, meta, act(A.open), atDoor),
        }
    end,
    cargo = function(meta)
        return { option('cargo', T.cargo, meta, Interact.inspect) }
    end,
    loot = function(meta)
        local out = {}
        for _, slot in ipairs(meta.loot) do
            local look = Config.Visuals.loot[slot.kind] or {}
            local cfg = {
                label = T.collect.label:format(look.label or slot.kind),
                icon = look.icon or T.collect.icon,
                distance = T.collect.distance,
            }
            local p = slot.at
            local at = p and { offset = vec3(p.x, p.y, p.z), absoluteOffset = true, offsetSize = T.collect.offsetSize }
            out[#out + 1] = option('collect', cfg, slot, act(A.grab), at)
        end
        return out
    end,
    search = function(meta)
        return { option('search', T.search, meta, act(A.search)) }
    end,
    brake = function(meta)
        return { option('brake', T.brake, meta, act(A.brake)) }
    end,
    contact = function(meta)
        local c = T.contact
        local out = {}
        for _, name in ipairs({ 'ask', 'join', 'start', 'leave' }) do
            local cfg = { label = c[name].label, icon = c[name].icon, distance = c.distance }
            out[#out + 1] = option(name, cfg, meta, function(m) Interact.contact(name, m) end)
        end
        return out
    end,
    terminal = function(meta)
        return { option('terminal', T.terminal, meta, act(A.hack)) }
    end,
    buyer = function(meta)
        return { option('sell', T.sell, meta, act(A.sell)) }
    end,
}

function Targets.forProp(spec)
    local build = spec.targets and sets[spec.targets]
    return build and build(spec.meta or {})
end

function Targets.forSite(kind, meta)
    return sets[kind](meta)
end

return Targets
