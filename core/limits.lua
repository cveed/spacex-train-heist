local Limits = {}

function Limits.dispatch(alerts, code, now, cfg)
    if not cfg.triggers[code] or alerts.count >= cfg.maxPerHeist then return false end
    local last = alerts.last[code]
    if last then
        if cfg.once and cfg.once[code] then return false end
        if now - last < (cfg.minIntervalSeconds[code] or 0) * 1000 then return false end
    end
    alerts.last[code] = now
    alerts.count = alerts.count + 1
    return true
end

return Limits
