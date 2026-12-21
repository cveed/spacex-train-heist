local cfg = Config.Scenes.search
local ANIM = { dict = cfg.dict, clip = cfg.clip, flag = 1 }

return {
    act = function(_, ctl)
        ctl:anchor(GetEntityCoords(cache.ped))
        ctl:started(GetNetworkTimeAccurate())
        local done = lib.progressCircle({
            duration = cfg.durationMs,
            label = Config.Targets.search.label,
            position = 'bottom',
            canCancel = true,
            disable = { move = true, car = true, combat = true },
            anim = ANIM,
        })
        if not done then return false, ctl.reason or 'cancelled' end
        return true
    end,
}
