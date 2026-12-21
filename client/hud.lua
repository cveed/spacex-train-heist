local Hud = {}

local sent = {}
local focused = {}
local boxes = {}
local cinematic = false
local lastView

local TITLE = 'TRAIN HEIST'

function Hud.state(action, data)
    local encoded = json.encode(data)
    if sent[action] == encoded then return end
    sent[action] = encoded
    SendNUIMessage({ action = action, data = data })
end

function Hud.event(action, data)
    SendNUIMessage({ action = action, data = data or {} })
end

function Hud.focus(panel, on)
    focused[panel] = on or nil
    local any = next(focused) ~= nil
    SetNuiFocus(any, any)
end

function Hud.ask(panel, action, data)
    local box = { done = false }
    boxes[panel] = box
    Hud.focus(panel, true)
    Hud.event(action, data)
    return box
end

function Hud.answer(panel, value)
    local box = boxes[panel]
    boxes[panel] = nil
    Hud.focus(panel, false)
    if box then
        box.value = value
        box.done = true
    end
end

local function boot()
    Hud.state('boot', { ui = Config.UI, safeZone = GetSafeZoneSize(), colours = Config.Colours })
end

function Hud.track(view)
    lastView = view
    Hud.state('tracker', {
        visible = view ~= nil,
        title = TITLE,
        stage = view and view.stage or nil,
        objectives = view and view.objectives or {},
        timer = view and view.timer or nil,
        consist = view and view.consist or nil,
    })
end

function Hud.toast(toast)
    if Config.UI.toasts then
        Hud.event('toast', toast)
    else
        lib.notify({ title = toast.title, description = toast.text, type = toast.kind == 'danger' and 'error' or 'inform' })
    end
end

function Hud.cinematic(on)
    if on == nil then on = not cinematic end
    cinematic = on
    Hud.state('cinematic', { on = on })
end

-- NUI numbers may arrive as floats; accept whole numbers 0..3 and hand the server integers.
local function rotations(list, max)
    if type(list) ~= 'table' or #list == 0 or #list > max then return false end
    local out = {}
    for i, r in ipairs(list) do
        local n = math.tointeger(r)
        if not n or n < 0 or n > 3 then return false end
        out[i] = n
    end
    return out
end

function Hud.init()
    RegisterNUICallback('ui:ready', function(_, cb)
        cb({ ok = true })
        sent = {}
        boot()
        Hud.state('cinematic', { on = cinematic })
        Hud.track(lastView)
    end)
    RegisterNUICallback('hack:submit', function(data, cb)
        cb({ ok = true })
        Hud.answer('hack', rotations(type(data) == 'table' and data.rotations, 49))
    end)
    RegisterNUICallback('hack:cancel', function(_, cb)
        cb({ ok = true })
        Hud.answer('hack', false)
    end)
    RegisterNUICallback('buyer:confirm', function(_, cb)
        cb({ ok = true })
        Hud.answer('buyer', true)
    end)
    RegisterNUICallback('buyer:cancel', function(_, cb)
        cb({ ok = true })
        Hud.answer('buyer', false)
    end)

    RegisterCommand(Config.UI.cinematicCommand, function() Hud.cinematic() end, false)

    boot()
end

function Hud.reset(stopping)
    for panel in pairs(boxes) do Hud.answer(panel, false) end
    Hud.event('hack:close', { result = 'cancelled' })
    Hud.event('buyer:close', {})
    Hud.track(nil)
    if stopping then
        Hud.event('admin:close', {})
        focused = {}
    end
    for panel in pairs(focused) do
        if panel ~= 'admin' then focused[panel] = nil end
    end
    Hud.focus('none', false)
end

return Hud
