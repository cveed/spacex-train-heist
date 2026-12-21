-- Mode differences as data. Resolved once when a record is created; no other code asks whether a heist is a recording.

local Rules = {}

function Rules.resolve(mode, cfg, opts)
    local crew = cfg.Contract.crew
    if mode == 'recording' then
        opts = opts or {}
        local liveEconomy = opts.economy == 'live' and cfg.Admin.allowLiveEconomy == true
        return {
            minPolice = 0, equipment = false, skill = opts.skill ~= false, cooldowns = false, failTimers = false,
            dispatch = 'preview', economy = liveEconomy and 'live' or 'sandbox', minCrew = 1, maxCrew = crew.max,
        }
    end
    return {
        minPolice = cfg.Contract.minPolice, equipment = true, skill = true, cooldowns = true, failTimers = true,
        dispatch = cfg.Dispatch.adapter == 'none' and 'off' or 'live', economy = 'live',
        minCrew = crew.min, maxCrew = crew.max,
    }
end

return Rules
