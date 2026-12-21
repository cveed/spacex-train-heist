-- The stage and unit machines as data. The reducer asks `allowed` before every stage change, and fuzz_spec checks
-- every transition it observes against the same table, so a stage can only follow an edge listed here.

local Const = require 'core.const'

local Machine = {}

Machine.edges = {
    none = { contract = 'live' },
    contract = { hack = 'live', done = 'live' },
    hack = { intercept = 'live', done = 'live' },
    intercept = { chase = 'live', done = 'live' },
    chase = { braking = 'live', done = 'live' },
    braking = { stopped = 'live', chase = 'recording', done = 'live' },
    stopped = { escape = 'live', chase = 'recording', done = 'live' },
    escape = { done = 'live' },
    done = {},
}

Machine.outcomeFrom = {
    failed_hack = { hack = true },
    missed_train = { intercept = true, chase = true },
    sold = { escape = true },
    escaped = { escape = true },
}

function Machine.allowed(from, to, mode, outcome)
    local edge = Machine.edges[from or 'none'][to]
    if not edge or (edge == 'recording' and mode ~= 'recording') then return false end
    if to ~= 'done' then return outcome == nil end
    if not Const.Outcome[outcome] then return false end
    local only = Machine.outcomeFrom[outcome]
    return only == nil or only[from] == true
end

Machine.stageTimers = {
    contract = { 'crewForm' },
    hack = { 'hack' },
    intercept = { 'eta', 'window', 'trainCreate' },
    chase = { 'chase' },
    braking = { 'ramp' },
    stopped = { 'stopped' },
    escape = { 'escape' },
}

Machine.failTimers = { window = true, chase = true, stopped = true, escape = true, wipe = true, hard = true }

Machine.unit = {
    sealed = { cut = 'cut', thermite = 'burning' },
    burning = { burn = 'cut' },
    cut = { open = 'open' },
    open = {},
}

function Machine.unitNext(state, via)
    return Machine.unit[state][via]
end

local index = {}
for i, stage in ipairs(Const.StageOrder) do index[stage] = i end

function Machine.index(stage)
    return index[stage]
end

return Machine
