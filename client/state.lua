-- Every document except th:world is exposed only while it belongs to the current heist, so a late write from an
-- older heist never reaches the reconciler or a target. State itself is the ctx Render.visible reads.

local Const = require 'core.const'

local Items = Config.Items

local State = {
    world = nil, heist = nil, drive = nil, cargo = nil, guards = nil, view = nil,
    items = {},
    me = cache.serverId,
}

local raw = {}
local listeners = {}

local function current(doc, heist)
    if doc and heist and doc.h == heist.h then return doc end
end

function State.on(fn)
    listeners[#listeners + 1] = fn
end

local function emit(name, new, old)
    for _, fn in ipairs(listeners) do fn(name, new, old) end
end

local function set(name, value)
    local before = {
        heist = State.heist, drive = State.drive, cargo = State.cargo, guards = State.guards, view = State.view,
        world = State.world,
    }
    raw[name] = value
    local heist = raw.heist
    State.world = raw.world
    State.heist = heist
    State.drive = current(raw.drive, heist)
    State.cargo = current(raw.cargo, heist)
    State.guards = current(raw.guards, heist)
    State.view = current(raw.view, heist)

    local ended = before.heist and (not heist or heist.h ~= before.heist.h)
    if ended then emit('end', nil, before.heist) end
    for _, key in ipairs({ 'world', 'heist', 'drive', 'cargo', 'guards', 'view' }) do
        if State[key] ~= before[key] then emit(key, State[key], before[key]) end
    end
end

-- viewAt: when the crew view arrived. Its timer counts from then.
function State.setView(view)
    State.viewAt = GetGameTimer()
    set('view', type(view) == 'table' and view or nil)
end

function State.itemName(role)
    return Items[role]
end

local function count(name)
    local ok, n = pcall(function() return exports.ox_inventory:GetItemCount(name) end)
    return ok and n or 0
end

local function refreshItems()
    for role, name in pairs(Items) do State.items[role] = count(name) end
    emit('items', State.items)
end

function State.init()
    for name, key in pairs(Const.Key) do
        raw[name] = GlobalState[key]
        AddStateBagChangeHandler(key, 'global', function(_, _, value) set(name, value) end)
    end
    set('heist', raw.heist)

    RegisterNetEvent(Const.Event.crewView, State.setView)
    AddEventHandler('ox_inventory:itemCount', function(name, n)
        for role, item in pairs(Items) do
            if item == name then
                State.items[role] = n
                emit('items', State.items)
            end
        end
    end)
    AddEventHandler('ox_inventory:updateInventory', refreshItems)

    local function hello()
        refreshItems()
        State.setView(lib.callback.await(Const.Callback.hello, false))
    end
    RegisterNetEvent('QBCore:Client:OnPlayerLoaded', function() CreateThread(hello) end)
    RegisterNetEvent('QBCore:Client:OnPlayerUnload', function() State.setView(nil) end)
    CreateThread(hello)
end

return State
