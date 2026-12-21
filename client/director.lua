local State = require 'client.state'
local Sync = require 'client.scenes.sync'
local Breach = require 'client.scenes.breach'
local Thermite = require 'client.scenes.thermite'
local Grab = require 'client.scenes.grab'
local Hack = require 'client.scenes.hack'
local Brake = require 'client.scenes.brake'
local Search = require 'client.scenes.search'
local Sale = require 'client.scenes.sale'

local Director = {}

local scenes = {
    cut = Breach.cut,
    open = Breach.open,
    thermite = Thermite,
    grab = Grab,
    hack = Hack,
    brake = Brake,
    search = Search,
    sell = Sale,
}

local RETRY_MS = 1000

local playing = {}

function Director.scene(action)
    return scenes[action]
end

function Director.sync()
    local heist = State.heist
    local active = heist and heist.scenes or {}
    local now = GetGameTimer()
    for target, p in pairs(playing) do
        local s = active[target]
        if not s or s.by ~= p.by or s.t ~= p.t or (p.failedAt and now - p.failedAt > RETRY_MS) then
            p.live = false
            playing[target] = nil
        end
    end
    for target, s in pairs(active) do
        local def = scenes[s.a]
        if s.t and s.by ~= State.me and def and def.view and not playing[target] then
            local p = { by = s.by, t = s.t, live = true }
            playing[target] = p
            CreateThread(function()
                local ok, shown = pcall(def.view, target, s, function() return p.live end)
                if not ok then lib.print.error(shown) end
                if not ok or shown == false then p.failedAt = GetGameTimer() end
            end)
        end
    end
end

function Director.reset()
    for _, p in pairs(playing) do p.live = false end
    playing = {}
    Sync.reset()
end

return Director
