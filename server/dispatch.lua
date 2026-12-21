-- Police alerts through the adapter named in ServerConfig.Dispatch.adapter. Throttling (minimum interval, once flags,
-- per-heist cap) already happened in core/limits.lua; this only delivers.

local Const = require 'core.const'

local Dispatch = {}

local cfg

function Dispatch.init(config)
    cfg = config
end

local function jittered(coords)
    local j = cfg.Dispatch.jitter or 0
    local a, r = math.random() * math.pi * 2, math.random() * j
    return vector3(coords.x + math.cos(a) * r, coords.y + math.sin(a) * r, coords.z)
end

-- Follows qbx_truckrobbery's alertPolice: every on-duty officer of the job type gets the qbx_police alert and the
-- phone alert.
local function qbxPolice(alert)
    local ok, _, cops = pcall(function() return exports.qbx_core:GetDutyCountType(cfg.Contract.policeJobType or 'leo') end)
    if not ok then return end
    local text = ('%s: %s'):format(alert.title, alert.description)
    for _, cop in ipairs(cops or {}) do
        TriggerClientEvent('police:client:policeAlert', cop, alert.coords, text)
        TriggerClientEvent('qb-phone:client:addPoliceAlert', cop, {
            title = alert.title, description = alert.description,
            coords = { x = alert.coords.x, y = alert.coords.y, z = alert.coords.z },
        })
    end
end

local adapters = {
    qbx_police = qbxPolice,
    custom = function(alert)
        if type(cfg.Dispatch.custom) ~= 'function' then return end
        local ok, err = pcall(cfg.Dispatch.custom, alert)
        if not ok then print(('^1[spacex-train-heist] custom dispatch failed: %s^0'):format(err)) end
    end,
    none = function() end,
}

-- The alert for `code` at `coords` (the train's position, never a player's).
function Dispatch.alert(code, coords, heistId)
    local text = cfg.Dispatch.text[code] or { title = code, description = '' }
    return {
        code = code, title = text.title, description = text.description, coords = jittered(coords),
        radius = cfg.Dispatch.radius, durationMs = (cfg.Dispatch.durationSeconds or 180) * 1000, heistId = heistId,
    }
end

function Dispatch.send(alert, previewTo)
    if previewTo then
        TriggerClientEvent(Const.Event.dispatchPreview, previewTo, alert)
        return
    end
    local adapter = adapters[cfg.Dispatch.adapter] or adapters.none
    adapter(alert)
end

return Dispatch
