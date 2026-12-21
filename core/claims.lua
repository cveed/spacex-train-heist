-- Claims: the only transitional state. One claim per target, keyed by target, so two players can never hold the
-- same lock, door or loot slot. A claim past its expiry is dead: it blocks nothing and the next tick removes it.

local Claims = {}

function Claims.live(claim, now)
    return claim ~= nil and now <= claim.expiresAt
end

function Claims.on(heist, target, now)
    local c = heist.claims[target]
    if Claims.live(c, now) then return c end
end

function Claims.of(heist, cid, now)
    for _, c in pairs(heist.claims) do
        if c.cid == cid and Claims.live(c, now) then return c end
    end
end

function Claims.byToken(heist, token)
    for _, c in pairs(heist.claims) do
        if c.token == token then return c end
    end
end

function Claims.take(heist, action, target, ctx, now, minMs, maxMs, rng)
    local claim = {
        token = ('%016x%016x'):format(rng:next(), rng:next()),
        action = action, target = target, cid = ctx.cid, src = ctx.src,
        at = now, minAt = now + minMs, expiresAt = now + maxMs,
    }
    heist.claims[target] = claim
    return claim
end

function Claims.dropWhere(heist, pred)
    local changed = false
    for target, c in pairs(heist.claims) do
        if pred(c) then
            heist.claims[target] = nil
            changed = true
        end
    end
    return changed
end

function Claims.dropOf(heist, cid)
    return Claims.dropWhere(heist, function(c) return c.cid == cid end)
end

function Claims.expire(heist, now)
    return Claims.dropWhere(heist, function(c) return not Claims.live(c, now) end)
end

return Claims
