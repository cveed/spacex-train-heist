-- Public heist documents -> the local props every client shows, when each ox_target option applies, and where a
-- scene timeline is at a given network time. Pure, so render_spec runs it against the shipped config.

local Layout = require 'core.layout'
local Geometry = require 'core.geometry'

local Render = {}

---@class PropSpec
---@field key string            -- 'c3s2', 'c3s2:lock', 'c3s2:charge', 'c3s2:coll', 'c3s2:table', 'c3s2:loot:1', 'c3s2:crate', 'brake', 'brake:cabinet', 'signal'
---@field model string
---@field car? integer          -- parent carriage; nil = world
---@field off table             -- car-local offset (world position when car is nil)
---@field rot table             -- car-local rotation, degrees
---@field collision boolean
---@field pose? { dict: string, clip: string, phase: number, origin?: { off: table, rot: table } }
---                             -- origin: car-local scene origin; the prop then sits where the clip puts it at `phase`
---@field tint? integer         -- SetObjectTextureVariation index (Config.Colours)
---@field fx? { asset: string, name: string }   -- looped effect that lives as long as the prop
---@field targets? string       -- option-set id for client/targets.lua; only on props whose collision stops a ray
---@field meta table            -- slot, target, kind; 'loot' sets add loot = { { slot, target, idx, kind, at? } }

local function current(doc, heist)
    if doc and heist and doc.h == heist.h then return doc end
end

local function yaw(deg) return Geometry.vec(0, 0, deg) end

local function add(out, key, model, car, off, rot, fields)
    local spec = { key = key, model = model, car = car, off = off, rot = rot, collision = true, meta = {} }
    for k, v in pairs(fields or {}) do spec[k] = v end
    out[key] = spec
    return spec
end

local function allTaken(loot)
    for _, slot in ipairs(loot) do
        if not slot.taken then return false end
    end
    return true
end

-- Loot on a table is offered by the table, at each slot's offset: several loot models have no collision, so the
-- target ray passes through them. The table offers every slot it has room for; the collect rule hides empty ones.
local function interior(out, slotKey, car, slot, unit, config)
    local L = config.Layout
    local def = L.interiors[unit.layout]
    if not def or not unit.loot or not unit.loot[1] then return end
    local heading = L.slots[slot].heading
    local surface
    if def.table then
        surface = add(out, slotKey .. ':table', config.Models.table, car, Layout.fromContainer(L, slot, def.table.off),
            yaw(heading + def.table.heading),
            { targets = 'loot', meta = { slot = slotKey, kind = unit.loot[1].kind, loot = {} } })
    end
    for idx, point in ipairs(def.slots) do
        local loot = unit.loot[idx]
        local off = Layout.fromContainer(L, slot, point)
        local option = {
            slot = slotKey, target = Layout.lootKey(slotKey, idx), idx = idx, kind = (loot or unit.loot[1]).kind,
            at = surface and Geometry.toLocal(surface.off, surface.rot, off) or nil,
        }
        if surface then surface.meta.loot[idx] = option end
        local visual = loot and config.Visuals.loot[loot.kind]
        if visual and not loot.taken then
            add(out, ('%s:loot:%d'):format(slotKey, idx), visual.model, car, off, yaw(heading + (visual.yaw or 0)), surface
                and { collision = false, meta = option }
                or { targets = 'loot', meta = { slot = slotKey, kind = loot.kind, loot = { option } } })
        end
    end
    if def.search and unit.search == 'pending' then
        add(out, slotKey .. ':crate', config.Models.searchCrate, car, Layout.fromContainer(L, slot, def.search.off),
            yaw(heading + def.search.heading), { targets = 'search', meta = { slot = slotKey, target = slotKey } })
    end
end

local function container(out, slotKey, car, slot, unit, scene, config)
    local L, breach = config.Layout, config.Scenes.breach
    local frame = L.slots[slot]
    local rot = yaw(frame.heading)
    local meta = { slot = slotKey, target = slotKey }
    local open = unit.state == 'open'

    add(out, slotKey, config.Models.containers[unit.variant], car, frame.off, rot, {
        collision = not open,
        tint = unit.tint,
        targets = not open and 'container' or nil,
        pose = open and { dict = breach.dict, clip = breach.clips.container, phase = 1.0 } or nil,
        meta = meta,
    })

    local closed = unit.state == 'sealed' or unit.state == 'burning'
    if unit.lock and (closed or unit.method ~= 'thermite') then
        add(out, slotKey .. ':lock', config.Models.lock, car, Layout.fromContainer(L, slot, L.lock), rot, {
            collision = false,
            pose = not closed and {
                dict = breach.dict, clip = breach.clips.lock,
                phase = open and 1.0 or breach.segments.cut.to,
                origin = { off = frame.off, rot = rot },
            } or nil,
            meta = meta,
        })
    end

    if unit.state == 'burning' then
        local smoke = config.Scenes.thermite.smoke
        add(out, slotKey .. ':charge', config.Models.thermite, car, Layout.fromContainer(L, slot, L.lock), rot, {
            collision = false,
            fx = { asset = smoke.asset, name = smoke.name },
            meta = meta,
        })
    end

    if open then
        add(out, slotKey .. ':coll', config.Models.containerCollision, car, frame.off, rot, {
            targets = 'container', meta = meta,
        })
    end

    if open or (unit.state == 'cut' and scene and scene.a == 'open') then
        interior(out, slotKey, car, slot, unit, config)
    end
end

---@return table<string, PropSpec>
function Render.desired(heistDoc, cargoDoc, guardsDoc, config)
    local out = {}
    if not heistDoc then return out end
    local L = config.Layout
    local scenes = heistDoc.scenes or {}

    local cargo = current(cargoDoc, heistDoc)
    for slotKey, unit in pairs(cargo and cargo.units or {}) do
        local car, slot = Layout.parseSlot(slotKey)
        if car and L.slots[slot] then
            if unit.kind == 'crates' then
                local c = L.cargoCrates
                add(out, slotKey, config.Models.cargoCrates, car, Layout.fromContainer(L, slot, c.off),
                    yaw(L.slots[slot].heading + c.heading),
                    { targets = 'cargo', meta = { slot = slotKey, target = slotKey } })
            else
                container(out, slotKey, car, slot, unit, scenes[slotKey], config)
            end
        end
    end

    if heistDoc.brake and heistDoc.train then
        local car, cabinet = Layout.carIndex(L.brake.car, #heistDoc.train.cars), L.brake.cabinet
        add(out, 'brake:cabinet', config.Models.brakeCabinet, car, cabinet.off, yaw(cabinet.heading))
        add(out, 'brake', config.Models.brakeBox, car, L.brake.off, yaw(L.brake.heading),
            { targets = 'brake', meta = { target = 'brake' } })
    end

    local signal = heistDoc.signal
    if signal then
        add(out, 'signal', config.Models.signal, nil, Geometry.vec(signal.x, signal.y, signal.z), yaw(signal.w or 0),
            { meta = {} })
    end

    return out
end

-- ox_target options. ctx = { heist, cargo, view, items = { card, grinder, thermite }, me };
-- meta comes from the prop spec or the world site. Reads only these caches.

local function equipped(ctx, view, role)
    if view.rules and view.rules.equipment == false then return true end
    return (ctx.items[role] or 0) > 0
end

local function free(heist, target)
    return not (heist.scenes and heist.scenes[target])
end

local function flaggedTier(view, slotKey)
    for _, f in ipairs(view.manifest and view.manifest.flagged or {}) do
        if f.slot == slotKey then return f.tier end
    end
end

local function unitOf(ctx, slotKey)
    local cargo = current(ctx.cargo, ctx.heist)
    return cargo and cargo.units[slotKey]
end

local rules = {
    inspect = function(_, _, _, _, unit) return unit ~= nil end,
    cargo = function(_, _, _, _, unit) return unit ~= nil end,
    cut = function(ctx, meta, heist, crewView, unit)
        return crewView and unit and heist.stage == 'stopped' and unit.lock and unit.state == 'sealed'
            and flaggedTier(crewView, meta.slot) ~= 'high' and equipped(ctx, crewView, 'grinder')
            and free(heist, meta.slot)
    end,
    thermite = function(ctx, meta, heist, crewView, unit)
        return crewView and unit and heist.stage == 'stopped' and unit.lock and unit.state == 'sealed'
            and equipped(ctx, crewView, 'thermite') and free(heist, meta.slot)
    end,
    open = function(_, meta, heist, crewView, unit)
        return crewView and unit and heist.stage == 'stopped' and unit.state == 'cut' and free(heist, meta.slot)
    end,
    collect = function(_, meta, heist, crewView, unit)
        local slot = unit and unit.loot and unit.loot[meta.idx]
        return crewView and slot and heist.stage == 'stopped' and unit.state == 'open' and not slot.taken
            and free(heist, meta.target)
    end,
    search = function(_, meta, heist, crewView, unit)
        return crewView and unit and heist.stage == 'stopped' and unit.state == 'open' and unit.search == 'pending'
            and allTaken(unit.loot or {}) and free(heist, meta.slot)
    end,
    brake = function(_, _, heist, crewView)
        return crewView and heist.stage == 'chase' and heist.brake and free(heist, 'brake')
    end,
    terminal = function(ctx, meta, heist, crewView)
        return crewView and heist.stage == 'hack' and crewView.depot and crewView.depot.id == meta.depot
            and equipped(ctx, crewView, 'card') and free(heist, 'terminal')
    end,
    sell = function(_, _, heist, crewView) return crewView and heist.stage == 'escape' and free(heist, 'buyer') end,
    ask = function(_, _, heist, crewView) return not crewView and (not heist or heist.stage ~= 'contract') end,
    join = function(_, meta, heist, crewView)
        return not crewView and heist and heist.stage == 'contract' and heist.contact == meta.contact
    end,
    start = function(_, meta, heist, crewView)
        return crewView and crewView.role == 'leader' and heist.stage == 'contract' and heist.contact == meta.contact
    end,
    leave = function(_, _, heist, crewView) return crewView and heist.stage ~= 'done' end,
}

local needsHeist = {
    inspect = true, cargo = true, cut = true, thermite = true, open = true, collect = true, search = true,
    brake = true, terminal = true, sell = true, start = true, leave = true,
}

function Render.visible(option, ctx, meta)
    local heist = ctx.heist
    if needsHeist[option] and not heist then return false end
    local view = current(ctx.view, heist)
    local unit = meta.slot and unitOf(ctx, meta.slot)
    return rules[option](ctx, meta, heist, view, unit) and true or false
end

function Render.phase(segments, elapsedMs)
    local t = math.max(0, elapsedMs)
    for i, seg in ipairs(segments) do
        if seg.loop then
            return i, seg.from + (t % seg.ms) / seg.ms * (seg.to - seg.from), false
        end
        if t < seg.ms then
            return i, seg.from + t / seg.ms * (seg.to - seg.from), false
        end
        t = t - seg.ms
    end
    return #segments, segments[#segments].to, true
end

return Render
