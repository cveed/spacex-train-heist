local Const = require 'core.const'
local State = require 'client.state'
local Hud = require 'client.hud'
local Director = require 'client.director'
local Sync = require 'client.scenes.sync'

local Interact = {}

local CANCEL_KEY = 73       -- X, the same key ox_lib binds to cancel a progress bar
local SETTLE_MS = 1500

local TEXT = {
    stale = 'That job is over.',
    not_crew = 'You are not part of this crew.',
    dead = 'You are in no state to do that.',
    stage = 'Not at this point of the job.',
    state = 'That has already been dealt with.',
    distance = 'Get closer.',
    item = 'You are missing the right equipment.',
    inventory_full = 'You cannot carry any more.',
    claimed = 'Someone else is already on it.',
    busy = 'Finish what you are doing first.',
    expired = 'You took too long.',
    too_fast = 'Slow down.',
    solution = 'Wrong routing. The terminal rejected the attempt.',
    attempts = 'The terminal has locked you out.',
    rate = 'Slow down.',
    cooldown = 'Nothing for you right now. Come back later.',
    police = 'Not enough police on duty.',
    crew_full = 'The crew is full.',
    active = 'A job is already running.',
    leader = 'Only the crew leader can do that.',
    payment = 'The payment did not go through.',
    nothing = 'You have nothing the buyer wants.',
    token = 'That attempt is no longer valid.',
    disabled = 'This job is switched off.',
    denied = 'You are not allowed to do that.',
    invalid = 'Not possible right now.',
    skill = 'The cut slipped.',
    moved = 'You moved away.',
    ragdoll = 'You lost your footing.',
    missing = 'You cannot reach it from here.',
}

function Interact.say(reason)
    lib.notify({ type = 'error', description = TEXT[reason] or 'Not possible right now.' })
end

local busy = false
local current

local Ctl = {}
Ctl.__index = Ctl

function Ctl:anchor(at)
    self.at = at
end

function Ctl:started(net)
    if self.sent then return end
    self.sent = true
    TriggerServerEvent(Const.Event.started, { token = self.claim.token, net = net })
end

function Ctl:interrupt(reason)
    if self.reason then return end
    self.reason = reason
    if lib.progressActive() then lib.cancelProgress() end
    if lib.skillCheckActive() then lib.cancelSkillCheck() end
end

function Ctl:check()
    local ped, heist, claim = cache.ped, State.heist, self.claim
    if not heist or heist.h ~= claim.h then return 'stale' end
    if IsPedDeadOrDying(ped, true) or LocalPlayer.state.isDead then return 'dead' end
    if IsPedRagdoll(ped) then return 'ragdoll' end
    if IsControlJustPressed(0, CANCEL_KEY) then return 'cancelled' end
    if GetGameTimer() > claim.deadline then return 'expired' end
    local entry = heist.scenes and heist.scenes[claim.target]
    if entry and entry.by == State.me then
        self.seen = true
    elseif self.seen then
        return 'expired'
    end
    if self.at then
        local point, radius = self.at, 1.5
        if type(self.at) == 'function' then point, radius = self.at() end
        if #(GetEntityCoords(ped) - point) > radius then return 'moved' end
    end
end

local function controller(claim)
    local ctl = setmetatable({ claim = claim, scope = Sync.scope(), live = true }, Ctl)
    CreateThread(function()
        while ctl.live and not ctl.reason do
            local reason = ctl:check()
            if reason then ctl:interrupt(reason) end
            Wait(0)
        end
    end)
    return ctl
end

local function settle(target)
    local deadline = GetGameTimer() + SETTLE_MS
    while GetGameTimer() < deadline do
        local scenes = State.heist and State.heist.scenes
        if not (scenes and scenes[target]) then return end
        Wait(50)
    end
end

local function commit(token, result)
    local res = lib.callback.await(Const.Callback.commit, false, { token = token, result = result })
    if res and not res.ok and res.reason == Const.Reason.too_fast then
        Wait(500)
        res = lib.callback.await(Const.Callback.commit, false, { token = token, result = result })
    end
    return res
end

local function run(action, target, meta)
    local scene = Director.scene(action)
    local heist = State.heist
    if not (scene and heist) then return end
    local reply = lib.callback.await(Const.Callback.begin, false, { h = heist.h, action = action, target = target })
    if not (reply and reply.ok) then return Interact.say(reply and reply.reason) end

    local claim = {
        h = heist.h, token = reply.token, action = action, target = target, params = reply.params or {},
        meta = meta or {}, deadline = GetGameTimer() + (reply.expiresMs or 15000),
    }
    local ctl = controller(claim)
    current = ctl
    local ok, ready, value, finish = pcall(scene.act, claim, ctl)
    ctl.live = false
    if not ok then
        lib.print.error(ready)
        ready, value = false, 'error'
    end

    if ready and not ctl.reason then
        local res = commit(claim.token, value)
        -- A refusal the server stops at before the commit (too_fast, a stale ctx) leaves the claim holding the target.
        if not (res and res.ok) then TriggerServerEvent(Const.Event.cancel, { token = claim.token, reason = 'refused' }) end
        settle(target)
        if finish then
            local fine, err = pcall(finish, res and res.ok, res)
            if not fine then lib.print.error(err) end
        end
        if not (res and res.ok) then Interact.say(res and res.reason) end
        ctl.scope:close()
    else
        local reason = ctl.reason or value or 'cancelled'
        TriggerServerEvent(Const.Event.cancel, { token = claim.token, reason = reason })
        ctl.scope:close()
        ClearPedTasks(cache.ped)
        if reason ~= 'cancelled' and reason ~= 'stale' and reason ~= 'reset' then Interact.say(reason) end
    end
end

function Interact.busy()
    return busy
end

-- Target onSelect entry point. ox_target calls in from another resource, so the work runs in its own thread.
function Interact.run(action, target, meta)
    if busy then return end
    busy = true
    CreateThread(function()
        local ok, err = pcall(run, action, target, meta)
        if not ok then
            lib.print.error(err)
            if current then
                current.scope:close()
                ClearPedTasks(cache.ped)
            end
        end
        current = nil
        busy = false
    end)
end

function Interact.inspect(meta)
    CreateThread(function()
        if not State.heist then return end
        local reply = lib.callback.await(Const.Callback.inspect, false, { h = State.heist.h, slot = meta.slot })
        if not (reply and reply.ok) then return Interact.say(reply and reply.reason) end
        Hud.event('cargo', { open = true, card = reply.card })
    end)
end

local function unavailable(info)
    local lines = { 'Not right now.' }
    for _, r in ipairs(info.reasons or {}) do lines[#lines + 1] = '- ' .. (TEXT[r] or r) end
    if (info.cooldownMs or 0) > 0 then
        lines[#lines + 1] = ('Come back in %d minutes.'):format(math.ceil(info.cooldownMs / 60000))
    end
    return table.concat(lines, '  \n')
end

local function pitch(info)
    local where = #(info.depots or {}) > 0 and table.concat(info.depots, ' or ') or 'a rail yard'
    return table.concat({
        'A freight service is hauling secured containers through the county tonight.',
        ('Its routing sits on the dispatch terminal at **%s**.'):format(where),
        info.card and 'Take this cloned dispatch card, pull the manifest, and it will tell you which containers to hit.'
            or 'Bring a dispatch card, pull the manifest, and it will tell you which containers to hit.',
        '',
        'Take the job?',
    }, '  \n')
end

local function contract(name, payload)
    return lib.callback.await(name, false, payload)
end

local function intro(label)
    Hud.event('intro', {
        title = 'TRAIN HEIST',
        subtitle = label,
        lines = { 'Bring your crew to the contact.', 'The leader starts the job when everyone is in.' },
    })
end

-- Contact flows. Each runs in its own thread for the same reason as Interact.run.
function Interact.contact(option, meta)
    CreateThread(function()
        if option == 'ask' then
            local info = contract(Const.Callback.contractInfo, { contact = meta.contact })
            if not (info and info.ok) then return Interact.say(info and info.reason) end
            if not info.available then
                lib.alertDialog({ header = meta.label, content = unavailable(info), centered = true })
                return
            end
            local answer = lib.alertDialog({
                header = meta.label,
                content = pitch(info),
                centered = true, cancel = true,
                labels = { confirm = 'Take the Job', cancel = 'Not Now' },
            })
            if answer ~= 'confirm' then return end
            local res = contract(Const.Callback.contractAccept, { contact = meta.contact })
            if not (res and res.ok) then return Interact.say(res and res.reason) end
            intro(meta.label)
        elseif not State.heist then
            return
        elseif option == 'join' then
            local res = contract(Const.Callback.contractJoin, { h = State.heist.h })
            if not (res and res.ok) then return Interact.say(res and res.reason) end
            intro(meta.label)
        elseif option == 'start' then
            local res = contract(Const.Callback.contractStart, { h = State.heist.h })
            if not (res and res.ok) then return Interact.say(res and res.reason) end
        elseif option == 'leave' then
            local answer = lib.alertDialog({
                header = 'Leave the Job',
                content = 'Walk away from this job?',
                centered = true, cancel = true,
                labels = { confirm = 'Leave', cancel = 'Stay' },
            })
            if answer ~= 'confirm' then return end
            local res = contract(Const.Callback.contractLeave, { h = State.heist.h })
            if not (res and res.ok) then return Interact.say(res and res.reason) end
            State.setView(nil)
        end
    end)
end

function Interact.reset()
    if current then current:interrupt('reset') end
    if lib.progressActive() then lib.cancelProgress() end
end

return Interact
