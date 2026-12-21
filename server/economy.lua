-- Live economy: ox_inventory items and qbx_core money, with the interface core/sandbox.lua also implements
-- (count, canCarry, give, take, pay, charge). Every call is guarded, so a missing export fails the action instead of
-- the step.

local Economy = {}

local REASON = 'spacex-train-heist'

local function call(fn)
    local ok, value = pcall(fn)
    if not ok then
        print(('^1[spacex-train-heist] economy call failed: %s^0'):format(value))
        return nil
    end
    return value
end

function Economy.count(src, item)
    local n = call(function() return exports.ox_inventory:GetItemCount(src, item) end)
    return type(n) == 'number' and n or 0
end

function Economy.canCarry(src, item, n)
    return call(function() return exports.ox_inventory:CanCarryItem(src, item, n) end) == true
end

function Economy.give(src, item, n)
    return call(function() return exports.ox_inventory:AddItem(src, item, n) end) == true
end

function Economy.take(src, item, n)
    if Economy.count(src, item) < n then return false end
    return call(function() return exports.ox_inventory:RemoveItem(src, item, n) end) == true
end

function Economy.pay(src, amount, account)
    if amount <= 0 then return true end
    return call(function() return exports.qbx_core:AddMoney(src, account, amount, REASON) end) == true
end

-- RemoveMoney only refuses a negative balance for accounts in qbx_core's dontAllowMinus, so check first.
function Economy.charge(src, amount, account)
    if amount <= 0 then return true end
    local balance = call(function() return exports.qbx_core:GetMoney(src, account) end)
    if type(balance) ~= 'number' or balance < amount then return false end
    return call(function() return exports.qbx_core:RemoveMoney(src, account, amount, REASON) end) == true
end

return Economy
