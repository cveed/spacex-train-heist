local Const = require 'core.const'
local State = require 'client.state'
local Hud = require 'client.hud'
local Props = require 'client.props'
local World = require 'client.world'
local Targets = require 'client.targets'
local Interact = require 'client.interact'
local Director = require 'client.director'
local Train = require 'client.train'
local Guards = require 'client.guards'
local Admin = require 'client.admin'
local Tablet = require 'client.tablet'
local Thermite = require 'client.scenes.thermite'

local GUNFIRE_STAGES = { chase = true, braking = true, stopped = true, escape = true }
local GUNFIRE_EVERY = 10000

Props.setup(Targets.forProp)
World.setup(Targets.forSite)

local function resetAll(stopping)
    for _, reset in ipairs({
        Interact.reset, Tablet.reset, Director.reset, Props.reset, Train.reset, Guards.reset,
        function() World.reset(stopping) end,
        function() Hud.reset(stopping) end,
        function() Admin.reset(stopping) end,
    }) do
        local ok, err = pcall(reset)
        if not ok then lib.print.error(err) end
    end
end

State.on(function(name, new, old)
    if name == 'end' then
        resetAll(false)
    elseif name == 'heist' then
        Props.request()
        Director.sync()
        World.blips()
    elseif name == 'cargo' then
        Thermite.transitions(new, old)
        Props.request()
    elseif name == 'drive' then
        Train.drive()
    elseif name == 'view' or name == 'world' then
        Hud.track(State.view)
        Tablet.sync(State.view)
        World.blips()
        World.converge()
    end
end)

Hud.init()
Tablet.init()
Train.init()
Admin.init()
State.init()

RegisterNetEvent(Const.Event.toast, function(toast)
    if type(toast) == 'table' then Hud.toast(toast) end
end)

RegisterNetEvent(Const.Event.summary, function(summary)
    if type(summary) == 'table' then Hud.event('summary', summary) end
end)

-- Reconciler and viewer scenes: streaming changes (carriages in and out of range) have no state event.
CreateThread(function()
    while true do
        Props.request()
        Director.sync()
        Wait(Config.Render.loopMs)
    end
end)

CreateThread(function()
    while true do
        if State.heist and State.heist.train then
            Train.drive()
            Train.brakeEffects()
            Wait(250)
        else
            Wait(1000)
        end
    end
end)

CreateThread(function()
    while true do
        if State.guards then Guards.tick() end
        Wait(750)
    end
end)

CreateThread(function()
    while true do
        World.converge()
        Wait(1000)
    end
end)

-- Crew gunfire near the train may raise a dispatch alert; the server decides, the client only reports, throttled.
CreateThread(function()
    local last = 0
    while true do
        local heist = State.heist
        if heist and State.view and GUNFIRE_STAGES[heist.stage] then
            if IsPedShooting(cache.ped) and GetGameTimer() - last > GUNFIRE_EVERY then
                last = GetGameTimer()
                TriggerServerEvent(Const.Event.reportGunfire, { h = heist.h })
            end
            Wait(0)
        else
            Wait(1000)
        end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource == cache.resource then resetAll(true) end
end)
