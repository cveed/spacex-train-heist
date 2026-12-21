local Const = require 'core.const'
local State = require 'client.state'

local Train = {}

local created = {}
local brakeFx = {}
local brakeSound

-- Wheel bones tried first; offsets (car-local) when a carriage model has none of them.
local WHEEL_BONES = { 'wheel_lf', 'wheel_rf', 'wheel_lr', 'wheel_rr' }
local WHEEL_OFFSETS = {
    vec3(-0.75, 7.4, -1.0), vec3(0.75, 7.4, -1.0), vec3(-0.75, -7.4, -1.0), vec3(0.75, -7.4, -1.0),
}

local function tagged(ent, kind, index)
    local tag = Entity(ent).state[Const.Tag]
    local heist = State.heist
    return tag and heist and tag.h == heist.h and tag.k == kind and (index == nil or tag.i == index)
end

local function fromNet(net, kind, index)
    if not net or not NetworkDoesNetworkIdExist(net) then return nil end
    local ent = NetworkGetEntityFromNetworkId(net)
    if ent ~= 0 and DoesEntityExist(ent) and tagged(ent, kind, index) then return ent end
end

function Train.fromNet(net, kind, index)
    return fromNet(net, kind, index)
end

function Train.engine()
    local train = State.heist and State.heist.train
    return train and fromNet(train.engine, 'engine')
end

-- Streamed carriages of the current train, by carriage number. Missing numbers are not streamed here.
function Train.cars()
    local out = {}
    local train = State.heist and State.heist.train
    for i, net in ipairs(train and train.cars or {}) do
        out[i] = fromNet(net, 'car', i)
    end
    return out
end

function Train.carCount()
    local train = State.heist and State.heist.train
    return train and #train.cars or 0
end

function Train.owns(ent)
    return NetworkGetEntityOwner(ent) == cache.playerId
end

-- Owner-gated drive command. A new owner reads the same key, so migration needs no handler.
function Train.drive()
    local drive, engine = State.drive, Train.engine()
    if not drive or not engine or not Train.owns(engine) then return end
    SetTrainCruiseSpeed(engine, drive.cruise + 0.0)
    if drive.hold then SetTrainSpeed(engine, 0.0) end
end

local function wheelFx(ent, fx)
    local handles = {}
    for i, bone in ipairs(WHEEL_BONES) do
        local index = GetEntityBoneIndexByName(ent, bone)
        UseParticleFxAsset(fx.asset)
        if index ~= -1 then
            handles[i] = StartParticleFxLoopedOnEntityBone(fx.name, ent, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, index, 1.0, false, false, false)
        else
            local o = WHEEL_OFFSETS[i]
            handles[i] = StartParticleFxLoopedOnEntity(fx.name, ent, o.x, o.y, o.z, 0.0, 0.0, 0.0, 1.0, false, false, false)
        end
    end
    return handles
end

local function stopBrake()
    for _, handles in pairs(brakeFx) do
        for _, h in pairs(handles) do StopParticleFxLooped(h, false) end
    end
    brakeFx = {}
    if brakeSound then
        StopSound(brakeSound)
        ReleaseSoundId(brakeSound)
        brakeSound = nil
    end
end

function Train.brakeEffects()
    local engine = Train.engine()
    if not (State.drive and State.drive.braking and engine) then return stopBrake() end
    local cfg = Config.Scenes.brake
    lib.requestNamedPtfxAsset(cfg.fx.asset)
    local live = { [engine] = true }
    for _, car in pairs(Train.cars()) do live[car] = true end
    for ent in pairs(live) do
        brakeFx[ent] = brakeFx[ent] or wheelFx(ent, cfg.fx)
    end
    for ent, handles in pairs(brakeFx) do
        if not live[ent] then
            for _, h in pairs(handles) do StopParticleFxLooped(h, false) end
            brakeFx[ent] = nil
        end
    end
    if not brakeSound then
        brakeSound = GetSoundId()
        PlaySoundFromEntity(brakeSound, cfg.sound, engine, 0, false, 0)
    end
end

local function deleteTrain(train)
    if train and DoesEntityExist(train) and Train.owns(train) then DeleteMissionTrain(train) end
end

local function create(job)
    local key = ('%s:%s'):format(job.h, job.attempt)
    local function fail(code, train)
        deleteTrain(train)
        created[key] = nil
        TriggerServerEvent(Const.Event.trainFailed, { h = job.h, attempt = job.attempt, code = code })
    end

    -- models[0] is the engine; integer keys are restored in case the event serializer stringified them.
    local models = {}
    for k, v in pairs(job.models or {}) do
        local i = math.tointeger(tonumber(k))
        if i then models[i] = v end
    end
    local count = #models
    for i = 0, count do
        if type(models[i]) ~= 'string' or not pcall(lib.requestModel, models[i], 10000) then return fail('model') end
    end

    local s = job.spawn
    local train = Citizen.InvokeNative(0x63C6CCA8E68AE8C8, math.tointeger(job.variation), s.x + 0.0, s.y + 0.0, s.z + 0.0,
        job.forward and true or false, true, true, Citizen.ResultAsInteger())
    for i = 0, count do SetModelAsNoLongerNeeded(joaat(models[i])) end
    if not train or train == 0 or not DoesEntityExist(train) then return fail('create') end
    created[key] = train

    local cars = {}
    while true do
        local car = GetTrainCarriage(train, #cars + 1)
        if not car or car == 0 or not DoesEntityExist(car) then break end
        cars[#cars + 1] = car
    end
    if #cars ~= count or GetEntityModel(train) ~= joaat(models[0]) then return fail('models', train) end
    for i, car in ipairs(cars) do
        if GetEntityModel(car) ~= joaat(models[i]) then return fail('models', train) end
    end

    local chain = { train, table.unpack(cars) }
    local deadline = GetGameTimer() + 10000
    while true do
        local pending = false
        for _, ent in ipairs(chain) do
            if not NetworkGetEntityIsNetworked(ent) then
                pending = true
                NetworkRegisterEntityAsNetworked(ent)
            end
        end
        if not pending then break end
        if GetGameTimer() > deadline or created[key] ~= train then return fail('network', train) end
        Wait(100)
    end

    SetTrainStopAtStations(train, false)
    for _, ent in ipairs(chain) do
        NetworkUseHighPrecisionVehicleBlending(ent, true)
        SetVehicleCanBreak(ent, false)
        SetVehicleExplodesOnHighExplosionDamage(ent, false)
        SetEntityProofs(ent, true, true, true, true, true, true, true, true)
    end
    SetTrainCruiseSpeed(train, (job.cruise or 0) + 0.0)

    local nets = {}
    for i, car in ipairs(cars) do nets[i] = NetworkGetNetworkIdFromEntity(car) end
    TriggerServerEvent(Const.Event.trainRegistered, {
        h = job.h, attempt = job.attempt, engine = NetworkGetNetworkIdFromEntity(train), cars = nets,
    })
end

local function discard(job)
    local key = ('%s:%s'):format(job.h, job.attempt)
    deleteTrain(created[key])
    created[key] = nil
    for _, veh in ipairs(GetGamePool('CVehicle')) do
        if NetworkGetEntityIsNetworked(veh) then
            local tag = Entity(veh).state[Const.Tag]
            if tag and tag.h == job.h and tag.k == 'engine' then deleteTrain(veh) end
        end
    end
end

function Train.init()
    RegisterNetEvent(Const.Event.trainCreate, function(job)
        CreateThread(function() create(job) end)
    end)
    RegisterNetEvent(Const.Event.trainDiscard, discard)
end

function Train.debug()
    local engine = Train.engine()
    if not engine then return nil end
    return {
        entity = engine,
        owner = GetPlayerServerId(NetworkGetEntityOwner(engine)),
        speed = GetEntitySpeed(engine),
        drive = State.drive,
    }
end

function Train.reset()
    stopBrake()
    for key, train in pairs(created) do
        deleteTrain(train)
        created[key] = nil
    end
end

return Train
