-- Names shared by server, client and tests. A string used across the network boundary is defined here once.

local Const = {}

Const.Stage = {
    contract = 'contract', hack = 'hack', intercept = 'intercept', chase = 'chase',
    braking = 'braking', stopped = 'stopped', escape = 'escape', done = 'done',
}

Const.StageOrder = { 'contract', 'hack', 'intercept', 'chase', 'braking', 'stopped', 'escape', 'done' }

Const.Outcome = {
    sold = 'sold', escaped = 'escaped', failed_hack = 'failed_hack', missed_train = 'missed_train',
    abandoned = 'abandoned', wiped = 'wiped', timeout = 'timeout', system = 'system', admin_reset = 'admin_reset',
}

Const.Action = {
    hack = 'hack', brake = 'brake', cut = 'cut', thermite = 'thermite', open = 'open',
    grab = 'grab', search = 'search', sell = 'sell',
}

-- GlobalState keys (server writes, everyone reads).
Const.Key = {
    world = 'th:world',
    heist = 'th:heist',
    drive = 'th:drive',
    cargo = 'th:cargo',
    guards = 'th:guards',
}

-- Entity state bag set by the server on every heist entity: { h = HeistId, k = kind, i = index }.
Const.Tag = 'spacexTrainHeist'

Const.Callback = {
    hello = 'th:hello',
    contractInfo = 'th:contract:info',
    contractAccept = 'th:contract:accept',
    contractJoin = 'th:contract:join',
    contractStart = 'th:contract:start',
    contractLeave = 'th:contract:leave',
    inspect = 'th:inspect',
    begin = 'th:begin',
    commit = 'th:commit',
    adminRegistry = 'th:admin:registry',
    adminInvoke = 'th:admin:invoke',
}

Const.Event = {
    -- client -> server
    started = 'th:started',
    cancel = 'th:cancel',
    trainRegistered = 'th:train:registered',
    trainFailed = 'th:train:failed',
    reportGunfire = 'th:report:gunfire',
    -- server -> client
    crewView = 'th:crew:view',
    toast = 'th:crew:toast',
    trainCreate = 'th:train:create',
    trainDiscard = 'th:train:discard',
    adminOpen = 'th:admin:open',
    adminTeleport = 'th:admin:teleport',
    adminDebug = 'th:admin:debug',
    dispatchPreview = 'th:dispatch:preview',
    summary = 'th:summary',
}

Const.Reason = {
    stale = 'stale', not_crew = 'not_crew', dead = 'dead', stage = 'stage', state = 'state', distance = 'distance',
    item = 'item', inventory_full = 'inventory_full', claimed = 'claimed', busy = 'busy', token = 'token',
    expired = 'expired', too_fast = 'too_fast', solution = 'solution', attempts = 'attempts', rate = 'rate',
    cooldown = 'cooldown', police = 'police', crew_full = 'crew_full', active = 'active', leader = 'leader',
    payment = 'payment', nothing = 'nothing', disabled = 'disabled', denied = 'denied', invalid = 'invalid',
}

return Const
