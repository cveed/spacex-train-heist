-- In-memory economy with the same interface as server/economy.lua. Recording heists use it so nothing reaches
-- ox_inventory or money, and specs use it with a capacity and failure switches to drive the rollback paths.

local Sandbox = {}

function Sandbox.new(opts)
    opts = opts or {}
    local box = { inv = {}, money = {}, capacity = opts.capacity }
    for src, amount in pairs(opts.money or {}) do box.money[src] = amount end

    local function held(src)
        local total = 0
        for _, n in pairs(box.inv[src] or {}) do total = total + n end
        return total
    end

    function box.count(src, item)
        local inv = box.inv[src]
        return inv and inv[item] or 0
    end

    function box.canCarry(src, _, n)
        return box.capacity == nil or held(src) + n <= box.capacity
    end

    function box.give(src, item, n)
        if box.failGive or not box.canCarry(src, item, n) then return false end
        box.inv[src] = box.inv[src] or {}
        box.inv[src][item] = box.count(src, item) + n
        return true
    end

    function box.take(src, item, n)
        if box.failTake or box.count(src, item) < n then return false end
        local left = box.count(src, item) - n
        box.inv[src][item] = left > 0 and left or nil
        return true
    end

    function box.pay(src, amount)
        if box.failPay then return false end
        box.money[src] = (box.money[src] or 0) + amount
        return true
    end

    function box.charge(src, amount)
        if (box.money[src] or 0) < amount then return false end
        box.money[src] = box.money[src] - amount
        return true
    end

    return box
end

function Sandbox.copy(box)
    local out = Sandbox.new({ capacity = box.capacity, money = box.money })
    for src, inv in pairs(box.inv) do
        out.inv[src] = {}
        for item, n in pairs(inv) do out.inv[src][item] = n end
    end
    out.failGive, out.failTake, out.failPay = box.failGive, box.failTake, box.failPay
    return out
end

return Sandbox
