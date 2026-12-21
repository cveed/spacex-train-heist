-- A failed take or payment puts back everything already taken, so a sale is all or nothing.

local Sale = {}

function Sale.quote(economy, src, prices, mult, labels)
    local items = {}
    for item in pairs(prices.items) do items[#items + 1] = item end
    table.sort(items)
    local lines, total = {}, 0
    for _, item in ipairs(items) do
        local n = economy.count(src, item)
        if n > 0 then
            local price = math.floor(prices.items[item] * mult * n + 0.5)
            lines[#lines + 1] = { item = item, label = labels[item] or item, count = n, price = price }
            total = total + price
        end
    end
    return lines, total
end

local function restore(economy, src, taken)
    for _, line in ipairs(taken) do economy.give(src, line.item, line.count) end
end

function Sale.sell(economy, src, lines, total, account)
    local taken = {}
    for _, line in ipairs(lines) do
        if not economy.take(src, line.item, line.count) then
            restore(economy, src, taken)
            return nil, 'state'
        end
        taken[#taken + 1] = line
    end
    if not economy.pay(src, total, account) then
        restore(economy, src, taken)
        return nil, 'payment'
    end
    return taken
end

return Sale
