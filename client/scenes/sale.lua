-- The quote's line price is the line total (core/sale.lua); the panel takes a per-unit price and the total as sent.

local Hud = require 'client.hud'
local State = require 'client.state'
local World = require 'client.world'

local cfg = Config.Scenes.sale
local HANDOVER_MS = 1600     -- above the action's 1.5 s minimum

local function panel(params)
    local lines, sum = {}, 0
    for i, l in ipairs(params.lines or {}) do
        lines[i] = { item = l.item, label = l.label, count = l.count, price = l.count > 0 and l.price / l.count or 0 }
        sum = sum + l.price
    end
    return {
        buyer = params.buyer or (State.view and State.view.buyer and State.view.buyer.label) or '',
        lines = lines,
        total = params.total or sum,
    }
end

return {
    act = function(claim, ctl)
        local buyer = World.entity('buyer')
        if not buyer then return false, 'missing' end
        ctl:anchor(GetEntityCoords(cache.ped))

        local box = Hud.ask('buyer', 'buyer:open', panel(claim.params))
        while not box.done do
            if ctl.reason then
                Hud.answer('buyer', false)
                break
            end
            Wait(0)
        end
        Hud.event('buyer:close', {})
        if ctl.reason then return false, ctl.reason end
        if not box.value then return false, 'cancelled' end

        lib.requestAnimDict(cfg.dict)
        TaskPlayAnim(cache.ped, cfg.dict, cfg.player, 8.0, -8.0, -1, 0, 0.0, false, false, false)
        TaskPlayAnim(buyer, cfg.dict, cfg.buyer, 8.0, -8.0, -1, 0, 0.0, false, false, false)
        ctl:started(GetNetworkTimeAccurate())
        local untilAt = GetGameTimer() + HANDOVER_MS
        while GetGameTimer() < untilAt do
            if ctl.reason then return false, ctl.reason end
            Wait(0)
        end
        return true
    end,
    view = function(_, _, alive)
        local buyer = World.entity('buyer')
        if not buyer then return false end
        lib.requestAnimDict(cfg.dict)
        TaskPlayAnim(buyer, cfg.dict, cfg.buyer, 8.0, -8.0, -1, 0, 0.0, false, false, false)
        while alive() do Wait(100) end
        return true
    end,
}
