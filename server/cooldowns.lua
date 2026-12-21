-- Cooldowns live in resource KVP as epoch seconds, so a restart keeps them.

local Cooldowns = {}

local GLOBAL = 'th:cd:global'

local function key(cid)
    return 'th:cd:' .. cid
end

local function extend(name, untilSec)
    if untilSec > GetResourceKvpInt(name) then SetResourceKvpInt(name, untilSec) end
end

function Cooldowns.remainingMs(cid)
    local now = os.time()
    local left = GetResourceKvpInt(GLOBAL) - now
    if cid then left = math.max(left, GetResourceKvpInt(key(cid)) - now) end
    return math.max(0, left) * 1000
end

function Cooldowns.apply(effect)
    local now = os.time()
    if (effect.global or 0) > 0 then extend(GLOBAL, now + effect.global // 1000) end
    if (effect.ms or 0) > 0 then
        for _, cid in ipairs(effect.cids or {}) do extend(key(cid), now + effect.ms // 1000) end
    end
end

function Cooldowns.clear(cid)
    SetResourceKvpInt(GLOBAL, 0)
    if cid then SetResourceKvpInt(key(cid), 0) end
end

return Cooldowns
