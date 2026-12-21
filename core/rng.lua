-- Seeded generator (splitmix64) so a recording take can be rolled again from its seed.
-- math.random is one global stream, which other resources and the game share, so it cannot replay a heist.

local Rng = {}
Rng.__index = Rng

function Rng.new(seed)
    return setmetatable({ state = math.tointeger(seed) or 0 }, Rng)
end

function Rng:next()
    self.state = self.state + 0x9E3779B97F4A7C15
    local z = self.state
    z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
    z = (z ~ (z >> 27)) * 0x94D049BB133111EB
    return z ~ (z >> 31)
end

-- Uniform float in [0, 1).
function Rng:float()
    return (self:next() >> 11) * (1.0 / 9007199254740992.0)
end

-- Uniform integer in [lo, hi].
function Rng:int(lo, hi)
    return lo + math.floor(self:float() * (hi - lo + 1))
end

function Rng:weighted(list)
    local total = 0
    for _, entry in ipairs(list) do total = total + entry.weight end
    local roll = self:float() * total
    for _, entry in ipairs(list) do
        roll = roll - entry.weight
        if roll < 0 then return entry end
    end
    return list[#list]
end

function Rng:shuffled(list)
    local out = table.move(list, 1, #list, 1, {})
    for i = #out, 2, -1 do
        local j = self:int(1, i)
        out[i], out[j] = out[j], out[i]
    end
    return out
end

return Rng
