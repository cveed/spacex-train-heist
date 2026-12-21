-- The action table. Each row is data (stages, range, min/max scene time, required item) plus pure functions:
--   can(heist, target, ctx, env)        precondition on the target; false + reason when it does not hold
--   carry(heist, target)                item, count a granting action will hand out (capacity check at begin)
--   begin(heist, claim, k)              side effects of starting, returns the params sent to the actor
--   commit(heist, claim, k, result)     applies the action; returns a reply, or nil + reason (+ extra reply fields)
-- The reducer runs every common check (crew, alive, stage, distance, item, capacity, claims) once, so rows hold only
-- what differs. `k` is the reducer's step kit: k.env, k.cfg, k:enter, k:finish, k:timer, k:dispatch, k:toast, k:raise.

local Const = require 'core.const'
local Machine = require 'core.machine'
local Layout = require 'core.layout'
local Threat = require 'core.threat'
local Hack = require 'core.hackpuzzle'
local Sale = require 'core.sale'

local R = Const.Reason

local Actions = {}

local function secured(heist, key)
    local u = heist.units[key]
    if u and u.kind == 'secured' then return u end
end

local function lootAt(heist, key)
    local slotKey, idx = Layout.parseLoot(key)
    local u = slotKey and secured(heist, slotKey)
    return u, u and u.loot[idx]
end

local function allTaken(unit)
    for _, slot in ipairs(unit.loot) do
        if slot.state ~= 'taken' then return false end
    end
    return true
end

function Actions.labels(cfg)
    local out = {}
    for _, entry in ipairs(cfg.Cargo.loot) do out[entry.item] = cfg.Visuals.loot[entry.kind].label end
    return out
end

local function kindOf(cfg, item)
    for _, entry in ipairs(cfg.Cargo.loot) do
        if entry.item == item then return entry.kind end
    end
end

function Actions.carriesLoot(economy, src, cfg)
    for item in pairs(cfg.Prices.items) do
        if economy.count(src, item) > 0 then return true end
    end
    return false
end

local function grant(heist, claim, k, item, count)
    if not k.env.economy.give(claim.src, item, count) then return false end
    heist.haul.granted[item] = (heist.haul.granted[item] or 0) + count
    local kind = kindOf(k.cfg, item)
    local visual = kind and k.cfg.Visuals.loot[kind]
    k:toast(claim.cid, {
        kind = 'loot', title = visual and visual.label or item, text = ('x%d'):format(count),
        icon = visual and visual.icon or 'fa-solid fa-box', value = count,
    })
    return true
end

local function breachBegin(heist, claim, k)
    k:dispatch('breach')
    k:raise()
    Threat.mark(heist, claim.src, 'breach')
end

Actions.hack = {
    stages = { hack = true }, range = 2.0, minMs = 4000, maxMs = 150000,
    item = function(cfg) return cfg.Items.card end,
    can = function(heist, target)
        if target ~= 'terminal' then return false, R.invalid end
        if heist.hack.attemptsLeft <= 0 then return false, R.attempts end
        return true
    end,
    begin = function(heist, _, k)
        local cfg = k.cfg
        if not heist.hack.puzzle then
            local used = cfg.Hack.attempts - heist.hack.attemptsLeft
            heist.hack.puzzle, heist.hack.solution = Hack.generate(heist.seed * 31 + used, cfg.Hack.size, cfg.Hack.seconds)
        end
        return { puzzle = heist.hack.puzzle, terminal = cfg.Depots[heist.plan.depot].label, freight = heist.plan.code }
    end,
    commit = function(heist, claim, k, result)
        local rotations = type(result) == 'table' and result.rotations
        local solved = not heist.rules.skill or (heist.hack.puzzle and Hack.verify(heist.hack.puzzle, rotations))
        if solved then
            if heist.rules.equipment and not k.env.economy.take(claim.src, k.cfg.Items.card, 1) then
                return nil, R.item
            end
            heist.hack.puzzle, heist.hack.solution = nil, nil
            k:enter('intercept')
            return { ok = true }
        end
        heist.hack.attemptsLeft = heist.hack.attemptsLeft - 1
        heist.hack.puzzle, heist.hack.solution = nil, nil
        k:dispatch('hack_failed')
        if heist.hack.attemptsLeft <= 0 then k:finish('failed_hack') end
        return nil, R.solution, { attemptsLeft = heist.hack.attemptsLeft }
    end,
}

Actions.brake = {
    stages = { chase = true }, range = 4.0, minMs = 2000, maxMs = 10000,
    can = function(heist, target)
        if target ~= 'brake' then return false, R.invalid end
        if heist.train.status ~= 'live' or heist.plan.mode ~= 'chase' then return false, R.state end
        return true
    end,
    commit = function(_, _, k)
        k:brake()
        return { ok = true }
    end,
}

Actions.cut = {
    stages = { stopped = true }, range = 1.6, minMs = 4500, maxMs = 25000,
    item = function(cfg) return cfg.Items.grinder end,
    can = function(heist, target)
        local u = secured(heist, target)
        if not u then return false, R.invalid end
        if u.state ~= 'sealed' or u.tier ~= 'standard' then return false, R.state end
        return true
    end,
    begin = function(heist, claim, k)
        breachBegin(heist, claim, k)
        return { skill = heist.rules.skill and k.cfg.Breach.skill.standard or false }
    end,
    commit = function(heist, claim)
        local u = heist.units[claim.target]
        u.state, u.method = Machine.unitNext(u.state, 'cut'), 'grinder'
        return { ok = true }
    end,
}

Actions.thermite = {
    stages = { stopped = true }, range = 1.6, minMs = 2500, maxMs = 15000,
    item = function(cfg) return cfg.Items.thermite end,
    can = function(heist, target)
        local u = secured(heist, target)
        if not u then return false, R.invalid end
        if u.state ~= 'sealed' then return false, R.state end
        return true
    end,
    begin = function(heist, claim, k)
        breachBegin(heist, claim, k)
        return { burnMs = k.cfg.Breach.burnSeconds * 1000 }
    end,
    commit = function(heist, claim, k)
        if heist.rules.equipment and not k.env.economy.take(claim.src, k.cfg.Items.thermite, 1) then return nil, R.item end
        local u = heist.units[claim.target]
        u.state, u.method = Machine.unitNext(u.state, 'thermite'), 'thermite'
        k:timer('burn:' .. claim.target, k.cfg.Breach.burnSeconds * 1000)
        return { ok = true }
    end,
}

Actions.open = {
    stages = { stopped = true }, range = 2.2, minMs = 3000, maxMs = 12000,
    can = function(heist, target)
        local u = secured(heist, target)
        if not u then return false, R.invalid end
        if u.state ~= 'cut' then return false, R.state end
        return true
    end,
    commit = function(heist, claim)
        local u = heist.units[claim.target]
        u.state = Machine.unitNext(u.state, 'open')
        return { ok = true }
    end,
}

Actions.grab = {
    stages = { stopped = true }, range = 1.6, maxMs = 15000,
    -- The grab style's own floor (Config.Scenes.grab[style].minMs), so no grab lands without its animation. A kind
    -- with no style grabs as generic, as on the client.
    minMs = function(heist, target, cfg)
        local _, slot = lootAt(heist, target)
        local visual = cfg.Visuals.loot[slot.kind]
        return cfg.Scenes.grab[visual and visual.grab or 'generic'].minMs
    end,
    can = function(heist, target)
        local u, slot = lootAt(heist, target)
        if not slot then return false, R.invalid end
        if u.state ~= 'open' or slot.state ~= 'available' then return false, R.state end
        return true
    end,
    carry = function(heist, target)
        local _, slot = lootAt(heist, target)
        return slot.item, slot.count
    end,
    commit = function(heist, claim, k)
        local _, slot = lootAt(heist, claim.target)
        if not grant(heist, claim, k, slot.item, slot.count) then return nil, R.inventory_full end
        slot.state, slot.by = 'taken', claim.cid
        return { ok = true, reward = { item = slot.item, count = slot.count } }
    end,
}

Actions.search = {
    stages = { stopped = true }, range = 2.0, minMs = 4000, maxMs = 15000,
    can = function(heist, target)
        local u = secured(heist, target)
        if not u then return false, R.invalid end
        if u.state ~= 'open' or u.search ~= 'pending' or not allTaken(u) then return false, R.state end
        return true
    end,
    carry = function(heist, target)
        local r = heist.units[target].residual
        if r then return r.item, r.count end
    end,
    commit = function(heist, claim, k)
        local u = heist.units[claim.target]
        local r = u.residual
        if r and not grant(heist, claim, k, r.item, r.count) then return nil, R.inventory_full end
        u.search = 'done'
        if not r then
            k:toast(claim.cid, { kind = 'info', title = 'Nothing else', text = 'The rest is worthless.', icon = 'fa-solid fa-box-open' })
        end
        return { ok = true, reward = r and { item = r.item, count = r.count } or nil }
    end,
}

local function quote(heist, src, k)
    local buyer = k.cfg.Buyers[heist.plan.buyer]
    local lines, total = Sale.quote(k.env.economy, src, k.cfg.Prices, buyer.priceMult, Actions.labels(k.cfg))
    return lines, total, buyer
end

Actions.sell = {
    stages = { escape = true }, range = 3.0, minMs = 1500, maxMs = 10000,
    can = function(_, target, ctx, env)
        if target ~= 'buyer' then return false, R.invalid end
        if not Actions.carriesLoot(env.economy, ctx.src, env.config) then return false, R.nothing end
        return true
    end,
    begin = function(heist, claim, k)
        local lines, total, buyer = quote(heist, claim.src, k)
        return { buyer = buyer.label, lines = lines, total = total }
    end,
    commit = function(heist, claim, k)
        local lines, total = quote(heist, claim.src, k)
        local sold, why = Sale.sell(k.env.economy, claim.src, lines, total, k.cfg.Prices.account)
        if not sold then return nil, why == 'payment' and R.payment or R.state end
        for _, line in ipairs(sold) do
            heist.haul.sold[line.item] = (heist.haul.sold[line.item] or 0) + line.count
        end
        heist.haul.paid = heist.haul.paid + total
        local everything = next(heist.haul.granted) ~= nil
        for item, n in pairs(heist.haul.granted) do
            if (heist.haul.sold[item] or 0) < n then everything = false end
        end
        if everything then k:finish('sold') end
        return { ok = true, reward = { paid = total, lines = sold } }
    end,
}

return Actions
