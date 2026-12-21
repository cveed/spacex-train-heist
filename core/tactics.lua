-- Which hostile a guard fights, from what its owner client sees. Pure: positions in, a server id or nil out.
-- `hostiles` is the server's list, so a player it does not name is never a target. A guard off the train defends the
-- cargo: a hostile within `range` of any carriage is fair game wherever the guard stands. A rider cannot leave the
-- train and shoots only at hostiles within `range` of itself. A guard keeps its target while that target qualifies.

local Geometry = require 'core.geometry'

local Tactics = {}

local function near(pos, points, range)
    for _, p in ipairs(points) do
        if Geometry.distance(pos, p) <= range then return true end
    end
    return false
end

---@param guard { pos: table, riding: boolean, target?: integer }
---@param hostiles { id: integer, pos: table }[]
---@param cars table[]       carriage positions
---@param range number
---@return integer|nil
function Tactics.target(guard, hostiles, cars, range)
    local best, bestDist
    for _, h in ipairs(hostiles) do
        local d = Geometry.distance(h.pos, guard.pos)
        if d <= range or (not guard.riding and near(h.pos, cars, range)) then
            if h.id == guard.target then return h.id end
            if not bestDist or d < bestDist then best, bestDist = h.id, d end
        end
    end
    return best
end

return Tactics
