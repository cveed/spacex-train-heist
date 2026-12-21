-- Who the guards fight. Guards are neutral to everyone; they attack only the players listed here: every crew member
-- once the alarm is up, plus anyone marked hostile (crew who started a breach, anyone who damaged a guard).
-- Non-crew aggressors carry an expiry. `passive` (admin) suppresses both until it is cleared.

local Threat = {}

function Threat.raise(heist)
    local t = heist.threat
    if t.passive or t.alarm then return false end
    t.alarm = true
    return true
end

function Threat.mark(heist, src, cause, untilMs)
    local t = heist.threat
    local cur = t.hostiles[src]
    if t.passive or (cur and (not cur.untilMs or (untilMs and cur.untilMs >= untilMs))) then return false end
    t.hostiles[src] = { cause = cause, untilMs = untilMs }
    return true
end

function Threat.expire(heist, now)
    local changed = false
    for src, h in pairs(heist.threat.hostiles) do
        if h.untilMs and h.untilMs <= now then
            heist.threat.hostiles[src] = nil
            changed = true
        end
    end
    return changed
end

function Threat.calm(heist)
    heist.threat.alarm, heist.threat.hostiles, heist.threat.passive = false, {}, true
end

function Threat.list(heist)
    local set = {}
    for src in pairs(heist.threat.hostiles) do set[src] = true end
    if heist.threat.alarm then
        for _, m in pairs(heist.crew) do
            if m.src then set[m.src] = true end
        end
    end
    local out = {}
    for src in pairs(set) do out[#out + 1] = src end
    table.sort(out)
    return out
end

return Threat
