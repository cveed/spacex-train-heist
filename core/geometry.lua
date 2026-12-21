-- Entity-local <-> world transforms without natives, so the server can place lock, door and loot points on a carriage.
-- Rotations are degrees as GetEntityRotation(entity, 2) returns them: x = pitch, y = roll, z = yaw.
-- The basis is R = Rz(yaw) * Rx(pitch) * Ry(roll). /thdebug geometry compares it with GetOffsetFromEntityInWorldCoords.
-- Inputs only need .x .y .z, so vector3 values pass straight in. Outputs are plain tables.

local Geometry = {}

local rad, sin, cos, sqrt, atan = math.rad, math.sin, math.cos, math.sqrt, math.atan

local function vec(x, y, z) return { x = x, y = y, z = z } end
Geometry.vec = vec

function Geometry.basis(rot)
    local p, r, y = rad(rot.x), rad(rot.y), rad(rot.z)
    local sp, cp, sr, cr, sy, cy = sin(p), cos(p), sin(r), cos(r), sin(y), cos(y)
    local right = vec(cy * cr - sy * sp * sr, sy * cr + cy * sp * sr, -cp * sr)
    local forward = vec(-sy * cp, cy * cp, sp)
    local up = vec(cy * sr + sy * sp * cr, sy * sr - cy * sp * cr, cp * cr)
    return right, forward, up
end

function Geometry.toWorld(pos, rot, offset)
    local right, forward, up = Geometry.basis(rot)
    return vec(
        pos.x + right.x * offset.x + forward.x * offset.y + up.x * offset.z,
        pos.y + right.y * offset.x + forward.y * offset.y + up.y * offset.z,
        pos.z + right.z * offset.x + forward.z * offset.y + up.z * offset.z
    )
end

function Geometry.toLocal(pos, rot, point)
    local right, forward, up = Geometry.basis(rot)
    local dx, dy, dz = point.x - pos.x, point.y - pos.y, point.z - pos.z
    return vec(
        dx * right.x + dy * right.y + dz * right.z,
        dx * forward.x + dy * forward.y + dz * forward.z,
        dx * up.x + dy * up.y + dz * up.z
    )
end

function Geometry.distance(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
    return sqrt(dx * dx + dy * dy + dz * dz)
end

-- GTA heading in degrees [0, 360) of a direction on the ground plane; heading 0 faces +Y.
function Geometry.heading(dx, dy)
    return (math.deg(atan(-dx, dy)) + 360) % 360
end

return Geometry
