-- Admin client: the panel bridge, teleports, dispatch previews and the /thdebug tools. The server sends every event
-- here only after its ACE check, so the debug drawing is admin-only by construction.

local Const = require 'core.const'
local Geometry = require 'core.geometry'
local Layout = require 'core.layout'
local State = require 'client.state'
local Hud = require 'client.hud'
local Train = require 'client.train'
local Props = require 'client.props'
local Guards = require 'client.guards'

local Admin = {}

local DEBUG_EVENT = Const.Event.adminDebug
local TOPICS = { train = true, targets = true, scenes = true, guards = true, geometry = true, nudge = true }
local PREVIEW_MS = 60000
local NUDGE_STEP = 0.01

local on = {}
local previews = {}
local ray = {}
local casting = false
local nudgeSlot = 1
local drawing = false

local function text3d(at, str, r, g, b)
    SetDrawOrigin(at.x + 0.0, at.y + 0.0, at.z + 0.0, 0)
    SetTextScale(0.0, 0.3)
    SetTextFont(4)
    SetTextCentre(true)
    SetTextOutline()
    SetTextColour(r or 255, g or 255, b or 255, 230)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(str)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

local function text2d(x, y, str)
    SetTextScale(0.0, 0.3)
    SetTextFont(4)
    SetTextOutline()
    SetTextColour(255, 255, 255, 230)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(str)
    EndTextCommandDisplayText(x, y)
end

local function sphere(at, radius, r, g, b)
    DrawMarker(28, at.x + 0.0, at.y + 0.0, at.z + 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        radius + 0.0, radius + 0.0, radius + 0.0, r, g, b, 70, false, false, 2, false, nil, nil, false)
end

local function fmt(n) return ('%.3f'):format(n) end

local function drawTrain()
    local d = Train.debug()
    if not d then return end
    local drive = d.drive or {}
    local at = GetEntityCoords(d.entity)
    text3d(vector3(at.x, at.y, at.z + 3.0), ('engine owner %s  %.1f m/s  seq %s  cruise %s  hold %s  braking %s'):format(
        d.owner, d.speed, drive.seq, drive.cruise, drive.hold, drive.braking))
    for i, car in pairs(Train.cars()) do
        local c = GetEntityCoords(car)
        text3d(vector3(c.x, c.y, c.z + 2.5), ('car %d  owner %d'):format(i, GetPlayerServerId(NetworkGetEntityOwner(car))))
    end
end

local function drawTargets()
    local L = Config.Layout
    Props.each(function(_, ent, spec)
        if spec.targets == 'container' and spec.collision then
            sphere(GetOffsetFromEntityInWorldCoords(ent, L.lock.x, L.lock.y, L.lock.z), L.lockSize, 255, 80, 80)
            sphere(GetOffsetFromEntityInWorldCoords(ent, L.door.x, L.door.y, L.door.z), L.doorSize, 80, 160, 255)
        elseif spec.targets == 'loot' then
            for _, slot in ipairs(spec.meta.loot) do
                local p = slot.at
                if p then sphere(GetOffsetFromEntityInWorldCoords(ent, p.x, p.y, p.z), Config.Targets.collect.offsetSize, 255, 200, 0) end
            end
        end
    end)
    if ray.at then
        sphere(ray.at, 0.05, 255, 255, 0)
        local key = ray.entity and Props.keyOf(ray.entity)
        text3d(ray.at, ('%s  entity %s  model %s'):format(key or 'not a heist prop', ray.entity or 0,
            ray.entity and ray.entity ~= 0 and GetEntityModel(ray.entity) or '-'), 255, 255, 0)
    end
end

local function drawScenes()
    local heist = State.heist
    local now = GetNetworkTimeAccurate()
    local y = 0.30
    text2d(0.01, y, 'scenes')
    for target, s in pairs(heist and heist.scenes or {}) do
        y = y + 0.022
        local elapsed = s.t and ('%.2f s'):format((now - s.t) / 1000) or 'not started'
        text2d(0.01, y, ('%s  %s  by %s  %s'):format(target, s.a, s.by, elapsed))
    end
end

local function drawGuards()
    local d = Guards.debug()
    text2d(0.01, 0.21, ('guards  alarm %s  hostiles %s  found %d of %d'):format(d.alarm and 'ON' or 'off',
        d.hostiles[1] and table.concat(d.hostiles, ',') or 'none', #d.guards, d.listed))
    for _, g in ipairs(d.guards) do
        local at = GetEntityCoords(g.ped)
        local colour = g.owner == cache.serverId and 120 or 255
        text3d(vector3(at.x, at.y, at.z + 1.1), ('guard %s %s  owner %s  %s  %s  %s  target %s'):format(
            g.net, g.profile, g.owner, g.mode, g.armed and 'armed' or 'UNARMED', g.combat and 'fighting' or 'calm',
            g.target or '-'), 255, colour, colour)
    end
end

local function drawGeometry()
    local L = Config.Layout
    for i, car in pairs(Train.cars()) do
        local pos, rot = GetEntityCoords(car), GetEntityRotation(car, 2)
        for slot in pairs(L.slots) do
            local p = Layout.fromContainer(L, slot, L.lock)
            local mine = Geometry.toWorld(pos, rot, p)
            local game = GetOffsetFromEntityInWorldCoords(car, p.x + 0.0, p.y + 0.0, p.z + 0.0)
            local err = Geometry.distance(mine, game) * 100
            sphere(game, 0.06, err < 1 and 80 or 255, err < 1 and 255 or 80, 80)
            text3d(vector3(game.x, game.y, game.z + 0.25), ('%s  err %.2f cm'):format(Layout.slotKey(i, slot), err))
        end
    end
end

local function drawNudge()
    local slot = Config.Layout.slots[nudgeSlot]
    if not slot then return end
    text2d(0.01, 0.25, ('nudge slot %d  off %s %s %s  (arrows XY, PgUp/PgDn Z, Shift x10, 1/2 slot)'):format(
        nudgeSlot, fmt(slot.off.x), fmt(slot.off.y), fmt(slot.off.z)))
end

local function nudgeInput()
    local L = Config.Layout
    for _, c in ipairs({ 10, 11, 157, 158, 172, 173, 174, 175 }) do DisableControlAction(0, c, true) end
    if IsDisabledControlJustPressed(0, 157) or IsDisabledControlJustPressed(0, 158) then
        local count = #L.slots
        nudgeSlot = IsDisabledControlJustPressed(0, 157) and (nudgeSlot - 2) % count + 1 or nudgeSlot % count + 1
    end
    local step = IsControlPressed(0, 21) and NUDGE_STEP * 10 or NUDGE_STEP
    local dx, dy, dz = 0, 0, 0
    if IsDisabledControlJustPressed(0, 172) then dy = step end
    if IsDisabledControlJustPressed(0, 173) then dy = -step end
    if IsDisabledControlJustPressed(0, 174) then dx = -step end
    if IsDisabledControlJustPressed(0, 175) then dx = step end
    if IsDisabledControlJustPressed(0, 10) then dz = step end
    if IsDisabledControlJustPressed(0, 11) then dz = -step end
    if dx == 0 and dy == 0 and dz == 0 then return end
    local slot = L.slots[nudgeSlot]
    slot.off = vec3(slot.off.x + dx, slot.off.y + dy, slot.off.z + dz)
    Props.request()
    print(('[%d] = { off = vec3(%s, %s, %s), heading = %s },'):format(
        nudgeSlot, fmt(slot.off.x), fmt(slot.off.y), fmt(slot.off.z), slot.heading))
end

local DRAW = {
    train = drawTrain, targets = drawTargets, scenes = drawScenes, guards = drawGuards,
    geometry = drawGeometry, nudge = drawNudge,
}

local function rayLoop()
    if casting then return end
    casting = true
    CreateThread(function()
        while on.targets do
            local hit, entity, at = lib.raycast.fromCamera(511, 4, 20.0)
            ray = hit and { entity = entity, at = at } or {}
            Wait(100)
        end
        ray = {}
        casting = false
    end)
end

local function drawLoop()
    if drawing then return end
    drawing = true
    CreateThread(function()
        while next(on) do
            for topic in pairs(on) do DRAW[topic]() end
            if on.nudge then nudgeInput() end
            Wait(0)
        end
        drawing = false
    end)
end

local function nearestCar(pos)
    local best, bestIndex, bestDist
    for i, car in pairs(Train.cars()) do
        local d = #(GetEntityCoords(car) - pos)
        if not bestDist or d < bestDist then best, bestIndex, bestDist = car, i, d end
    end
    return best, bestIndex
end

local function capture()
    local ped = cache.ped
    local pos, heading = GetEntityCoords(ped), GetEntityHeading(ped)
    local lines = { ('vec4(%s, %s, %s, %s)'):format(fmt(pos.x), fmt(pos.y), fmt(pos.z), fmt(heading)) }
    local car, index = nearestCar(pos)
    if car and #(GetEntityCoords(car) - pos) < 25.0 then
        local off = Geometry.toLocal(GetEntityCoords(car), GetEntityRotation(car, 2), pos)
        local rel = (heading - GetEntityHeading(car)) % 360
        lines[#lines + 1] = ('{ car = %d, off = vec3(%s, %s, %s), heading = %s }'):format(
            index, fmt(off.x), fmt(off.y), fmt(off.z), fmt(rel))
    end
    local out = table.concat(lines, '\n')
    lib.setClipboard(out)
    print(out)
    lib.notify({ title = 'Captured', description = out, duration = 8000 })
end

local function toggle(topic)
    if topic == 'capture' then return capture() end
    if topic == 'cinematic' then return Hud.cinematic() end
    if not TOPICS[topic] then
        lib.notify({ description = 'Topics: train, targets, scenes, guards, geometry, nudge, capture, cinematic' })
        return
    end
    on[topic] = not on[topic] or nil
    if on.targets then rayLoop() end
    lib.notify({ description = ('debug %s %s'):format(topic, on[topic] and 'on' or 'off') })
    drawLoop()
end

local function teleport(data)
    local c = data and data.coords
    if not c then return end
    local ped = cache.ped
    DoScreenFadeOut(300)
    local deadline = GetGameTimer() + 1000
    while not IsScreenFadedOut() and GetGameTimer() < deadline do Wait(0) end
    RequestCollisionAtCoord(c.x + 0.0, c.y + 0.0, c.z + 0.0)
    SetEntityCoords(ped, c.x + 0.0, c.y + 0.0, c.z + 0.0, false, false, false, false)
    if data.heading then SetEntityHeading(ped, data.heading + 0.0) end
    deadline = GetGameTimer() + 3000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < deadline do Wait(0) end
    DoScreenFadeIn(300)
end

local function preview(alert)
    lib.notify({
        title = ('Dispatch preview %s'):format(alert.code or ''),
        description = ('%s  \n%s'):format(alert.title or '', alert.description or ''),
        duration = 8000,
    })
    local c = alert.coords
    if not c then return end
    local blip = AddBlipForRadius(c.x + 0.0, c.y + 0.0, c.z + 0.0, (alert.radius or 150) + 0.0)
    SetBlipColour(blip, 1)
    SetBlipAlpha(blip, 120)
    previews[blip] = true
    SetTimeout(math.min(alert.durationMs or PREVIEW_MS, PREVIEW_MS), function()
        if previews[blip] then
            RemoveBlip(blip)
            previews[blip] = nil
        end
    end)
end

local function open(data)
    Hud.focus('admin', true)
    Hud.event('admin:open', data)
end

local function refresh()
    local reg = lib.callback.await(Const.Callback.adminRegistry, false)
    if reg and reg.commands then open(reg) end
end

function Admin.init()
    RegisterNetEvent(Const.Event.adminOpen, open)
    RegisterNetEvent(Const.Event.adminTeleport, function(data) CreateThread(function() teleport(data) end) end)
    RegisterNetEvent(Const.Event.dispatchPreview, preview)
    RegisterNetEvent(DEBUG_EVENT, function(data) toggle(type(data) == 'table' and data.topic or data) end)

    RegisterNUICallback('admin:run', function(data, cb)
        if type(data) ~= 'table' or type(data.name) ~= 'string' or (data.args ~= nil and type(data.args) ~= 'table') then
            return cb({ ok = false, msg = 'Malformed command.' })
        end
        local res = lib.callback.await(Const.Callback.adminInvoke, false, { name = data.name, args = data.args or {} })
        cb({ ok = res and res.ok ~= false or false, msg = res and res.msg or 'No reply from the server.' })
        refresh()
    end)
    RegisterNUICallback('admin:close', function(_, cb)
        cb({ ok = true })
        Hud.focus('admin', false)
    end)
end

function Admin.reset(stopping)
    for blip in pairs(previews) do RemoveBlip(blip) end
    previews = {}
    if stopping then
        on = {}
        ray = {}
    end
end

return Admin
