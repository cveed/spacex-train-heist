-- Car-local points for everything a player interacts with on the train, from Config.Layout.
-- The server turns them into world points with core.geometry and the carriage pose to validate distances;
-- the client attaches props at the same offsets. One source, so both sides agree on where a lock is.

local Geometry = require 'core.geometry'

local Layout = {}

function Layout.slotKey(car, slot)
    return ('c%ds%d'):format(car, slot)
end

function Layout.parseSlot(key)
    local car, slot = tostring(key):match('^c(%d+)s(%d)$')
    if not car then return nil end
    return tonumber(car), tonumber(slot)
end

function Layout.lootKey(slotKey, idx)
    return ('%s:%d'):format(slotKey, idx)
end

function Layout.parseLoot(key)
    local slotKey, idx = tostring(key):match('^(c%d+s%d):(%d+)$')
    if not slotKey then return nil end
    return slotKey, tonumber(idx)
end

function Layout.carIndex(car, carCount)
    if car < 0 then return carCount + 1 + car end
    return car
end

function Layout.slotFrame(layout, slot)
    local s = layout.slots[slot]
    return s.off, Geometry.vec(0, 0, s.heading)
end

function Layout.fromContainer(layout, slot, point)
    local off, rot = Layout.slotFrame(layout, slot)
    return Geometry.toWorld(off, rot, point)
end

local function interiorPoint(layout, interior, which, idx)
    local def = layout.interiors[interior]
    if not def then return nil end
    if which == 'slot' then return def.slots[idx] end
    if which == 'search' then return def.search and def.search.off end
end

function Layout.point(layout, action, target, unit, carCount)
    if target == 'brake' then
        return Layout.carIndex(layout.brake.car, carCount), layout.brake.off
    end
    local slotKey, idx = Layout.parseLoot(target)
    if slotKey then
        local car, slot = Layout.parseSlot(slotKey)
        local p = unit and interiorPoint(layout, unit.layout, 'slot', idx)
        if not p then return nil end
        return car, Layout.fromContainer(layout, slot, p)
    end
    local car, slot = Layout.parseSlot(target)
    if not car or not layout.slots[slot] then return nil end
    if action == 'cut' or action == 'thermite' then
        return car, Layout.fromContainer(layout, slot, layout.lock)
    elseif action == 'open' then
        return car, Layout.fromContainer(layout, slot, layout.door)
    elseif action == 'search' then
        local p = unit and interiorPoint(layout, unit.layout, 'search')
        if not p then return nil end
        return car, Layout.fromContainer(layout, slot, p)
    end
    return car, Layout.fromContainer(layout, slot, Geometry.vec(0, 0, 1.4))
end

return Layout
