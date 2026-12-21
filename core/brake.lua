-- Emergency brake ramp, stepped by the server so a change of train owner mid-ramp lands on the latest step.
-- Cruise speed only syncs as a target, so the ramp lowers the target to a floor, then holds at zero (cruise 0 and
-- SetTrainSpeed 0), the stop recipe from the train research. cfg = { decel = m/s^2, floor = m/s, stepMs = ms }.

local Brake = {}

function Brake.plan(v0, cfg)
    local steps = {}
    local dv = cfg.decel * cfg.stepMs / 1000
    local v, at = v0, 0
    while v - dv > cfg.floor do
        v = v - dv
        at = at + cfg.stepMs
        steps[#steps + 1] = { atMs = at, cruise = v }
    end
    at = at + cfg.stepMs
    steps[#steps + 1] = { atMs = at, cruise = math.min(v0, cfg.floor) }
    steps[#steps + 1] = { atMs = at + cfg.stepMs, cruise = 0, hold = true }
    return steps
end

-- Metres covered while following the plan, assuming the train holds each commanded speed until the next step.
function Brake.distance(v0, cfg)
    local metres, v, last = 0, v0, 0
    for _, step in ipairs(Brake.plan(v0, cfg)) do
        metres = metres + v * (step.atMs - last) / 1000
        v, last = step.cruise, step.atMs
    end
    return metres
end

return Brake
