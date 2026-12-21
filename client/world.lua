local State = require 'client.state'

local World = {}

local SPAWN, DESPAWN = 120.0, 150.0
local BUYER_MODEL = 'g_m_m_armboss_01'
local BLIP = {
    zone = { colour = 5, alpha = 90 },
    train = { colour = 1, alpha = 110 },
    depot = { sprite = 521, colour = 5 },
    buyer = { sprite = 500, colour = 2 },
}

local sites = {}
local blips = {}
local optionsFor
local misses = {}

function World.setup(fn)
    optionsFor = fn
end

function World.entity(key)
    local site = sites[key]
    return site and DoesEntityExist(site.entity) and site.entity or nil
end

local function vec(p) return vector3(p.x + 0.0, p.y + 0.0, p.z + 0.0) end

function World.nearest(kind, coords, range)
    local best, bestDist
    for _, site in pairs(sites) do
        local d = #(coords - vec(site.pos))
        if site.kind == kind and DoesEntityExist(site.entity) and d <= range and (not bestDist or d < bestDist) then
            best, bestDist = site.entity, d
        end
    end
    return best
end

-- Ground under a point, from a downward probe against map collision.
function World.ground(x, y, z)
    local probe = StartExpensiveSynchronousShapeTestLosProbe(x, y, z + 3.0, x, y, z - 30.0, 1, 0, 7)
    local _, hit, at = GetShapeTestResult(probe)
    if hit and hit ~= 0 then return at.z end
end

local function wanted()
    local out = {}
    local world = State.world
    for _, c in ipairs(world and world.contacts or {}) do
        out['contact:' .. c.id] = { kind = 'contact', ped = true, model = c.model, pos = c.pos,
            meta = { contact = c.id, label = c.label } }
    end
    for _, d in ipairs(world and world.depots or {}) do
        out['terminal:' .. d.id] = { kind = 'terminal', model = d.model or Config.Models.terminal, pos = d.pos,
            meta = { depot = d.id, label = d.label, target = 'terminal' } }
    end
    local buyer = State.view and State.view.buyer
    if buyer and State.heist.stage == 'escape' then
        local c = buyer.coords
        out.buyer = { kind = 'buyer', ped = true, model = buyer.model or BUYER_MODEL,
            pos = { x = c.x, y = c.y, z = c.z, w = c.w or buyer.heading or 0.0 },
            meta = { label = buyer.label, target = 'buyer' } }
    end
    return out
end

local function remove(key)
    local site = sites[key]
    sites[key] = nil
    if site and DoesEntityExist(site.entity) then
        exports.ox_target:removeLocalEntity(site.entity)
        DeleteEntity(site.entity)
    end
end

local function spawn(key, want)
    local p = want.pos
    RequestCollisionAtCoord(p.x + 0.0, p.y + 0.0, p.z + 0.0)
    local z = World.ground(p.x + 0.0, p.y + 0.0, p.z + 0.0)
    if not z then
        misses[key] = (misses[key] or 0) + 1
        if misses[key] < 5 then return end
        z = p.z
    end
    misses[key] = nil
    local ok, hash = pcall(lib.requestModel, want.model, 10000)
    if not ok then return end
    local heading = (p.w or 0.0) + 0.0
    local ent
    if want.ped then
        ent = CreatePed(4, hash, p.x + 0.0, p.y + 0.0, z + 0.0, heading, false, false)
        SetEntityInvincible(ent, true)
        SetBlockingOfNonTemporaryEvents(ent, true)
        SetPedCanRagdoll(ent, false)
        SetPedFleeAttributes(ent, 0, false)
    else
        ent = CreateObjectNoOffset(hash, p.x + 0.0, p.y + 0.0, z + 0.0, false, false, false)
        SetEntityHeading(ent, heading)
    end
    FreezeEntityPosition(ent, true)
    SetModelAsNoLongerNeeded(hash)
    exports.ox_target:addLocalEntity(ent, optionsFor(want.kind, want.meta))
    sites[key] = { entity = ent, model = want.model, pos = p, kind = want.kind }
end

function World.converge()
    local me = GetEntityCoords(cache.ped)
    local want = wanted()
    for key, site in pairs(sites) do
        local w = want[key]
        if not w or w.model ~= site.model or #(me - vec(site.pos)) > DESPAWN or not DoesEntityExist(site.entity) then
            remove(key)
        end
    end
    for key, w in pairs(want) do
        if not sites[key] and #(me - vec(w.pos)) < SPAWN then spawn(key, w) end
    end
end

local function name(blip, label)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(label)
    EndTextCommandSetBlipName(blip)
end

local function make(w)
    local c, style = w.coords, BLIP[w.style]
    local handles = {}
    if w.radius then
        local area = AddBlipForRadius(c.x + 0.0, c.y + 0.0, c.z + 0.0, w.radius + 0.0)
        SetBlipColour(area, style.colour)
        SetBlipAlpha(area, style.alpha)
        handles[#handles + 1] = area
    end
    if w.label then
        local point = AddBlipForCoord(c.x + 0.0, c.y + 0.0, c.z + 0.0)
        if style.sprite then SetBlipSprite(point, style.sprite) end
        SetBlipColour(point, style.colour)
        SetBlipAsShortRange(point, false)
        if w.route then
            SetBlipRoute(point, true)
            SetBlipRouteColour(point, style.colour)
        end
        name(point, w.label)
        handles[#handles + 1] = point
    end
    return handles
end

local function signature(w)
    return ('%.1f,%.1f,%.1f,%s,%s,%s'):format(w.coords.x, w.coords.y, w.coords.z, w.radius, w.label, w.route)
end

function World.blips()
    local v = State.view
    local want = {}
    local stage = v and v.stage
    if v and v.zone then
        want.zone = { style = 'zone', coords = v.zone.coords, radius = v.zone.radius, label = v.zone.label, route = stage == 'intercept' }
    end
    if v and v.trainBlip then want.train = { style = 'train', coords = v.trainBlip.coords, radius = v.trainBlip.radius } end
    if v and v.depot then want.depot = { style = 'depot', coords = v.depot.coords, label = v.depot.label, route = stage == 'hack' } end
    if v and v.buyer then want.buyer = { style = 'buyer', coords = v.buyer.coords, label = v.buyer.label, route = true } end

    for key, b in pairs(blips) do
        local w = want[key]
        local sig = w and signature(w)
        if sig ~= b.sig then
            for _, h in ipairs(b.handles) do RemoveBlip(h) end
            blips[key] = nil
        end
    end
    for key, w in pairs(want) do
        if not blips[key] then
            blips[key] = {
                handles = make(w),
                sig = signature(w),
            }
        end
    end
end

function World.reset(stopping)
    for key, site in pairs(sites) do
        if stopping or site.kind == 'buyer' then remove(key) end
    end
    for _, b in pairs(blips) do
        for _, h in ipairs(b.handles) do RemoveBlip(h) end
    end
    blips = {}
    misses = {}
end

return World
