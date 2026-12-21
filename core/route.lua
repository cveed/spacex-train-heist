-- Positions along a data/routes.lua point's approach path. The path starts at the spawn and runs upstream, so a train
-- that will reach the spawn in t seconds is about cruise * t metres up the path, travelling back toward its start.

local Geometry = require 'core.geometry'
local Rng = require 'core.rng'

local Route = {}

local function lerp(a, b, t)
    return Geometry.vec(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
end

function Route.along(point, metres)
    local path = point.approach
    local left = math.max(0, metres)
    for i = 2, #path do
        local a, b = path[i - 1], path[i]
        local seg = Geometry.distance(a, b)
        if left <= seg then
            return lerp(a, b, seg > 0 and left / seg or 0), Geometry.heading(a.x - b.x, a.y - b.y)
        end
        left = left - seg
    end
    local a, b = path[#path - 1], path[#path]
    return Geometry.vec(b.x, b.y, b.z), Geometry.heading(a.x - b.x, a.y - b.y)
end

function Route.spawn(point, atStop)
    if atStop then return Geometry.vec(point.stop.x, point.stop.y, point.stop.z), point.heading end
    local _, heading = Route.along(point, 0)
    return Geometry.vec(point.spawn.x, point.spawn.y, point.spawn.z), heading
end

-- The marked waiting zone sits on the spawn-to-stop line, between sightline and creatorRange metres from the spawn,
-- so whoever waits anywhere inside it can be elected to create the train and still sees it arrive from a distance.
function Route.zone(point, train)
    local spawn, stop = point.spawn, point.stop
    local length = Geometry.distance(spawn, stop)
    local near, far = math.min(train.sightline, length), math.min(train.creatorRange - 5, length + train.zoneRadius)
    return lerp(spawn, stop, (near + far) / 2 / length), math.min(train.zoneRadius, (far - near) / 2)
end

function Route.blip(point, etaAt, cruise, seed, now, cfg)
    local bucket = now // cfg.refreshMs
    local remaining = math.max(0, etaAt - bucket * cfg.refreshMs)
    local pos, heading = Route.along(point, cruise * remaining / 1000)
    local rng = Rng.new(seed * 1000003 + bucket)
    local angle, r = rng:float() * 2 * math.pi, math.sqrt(rng:float()) * cfg.jitter
    return {
        coords = { x = pos.x + math.cos(angle) * r, y = pos.y + math.sin(angle) * r, z = pos.z },
        radius = cfg.radius,
        heading = heading,
    }
end

return Route
