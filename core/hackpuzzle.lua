-- Signal-routing puzzle for the depot hack. The server generates it and checks answers; the NUI only renders tiles
-- and returns the rotation of every tile. Masks: N = 1, E = 2, S = 4, W = 8; each rot step turns a tile 90 degrees
-- clockwise. The signal enters the source row of column 1 from the west and must leave the target row of the last
-- column through the east edge.

local Rng = require 'core.rng'

local Hack = {}

local N, E, S, W = 1, 2, 4, 8
local base = { straight = N | S, corner = N | E, tee = N | E | S, cross = N | E | S | W, empty = 0 }
local steps = {
    { bit = N, dr = -1, dc = 0, back = S },
    { bit = E, dr = 0, dc = 1, back = W },
    { bit = S, dr = 1, dc = 0, back = N },
    { bit = W, dr = 0, dc = -1, back = E },
}
local fill = { 'straight', 'corner', 'corner', 'tee', 'cross', 'empty' }

function Hack.mask(kind, rot)
    local m = base[kind]
    for _ = 1, rot % 4 do m = ((m << 1) | (m >> 3)) & 15 end
    return m
end

-- True when the rotations route the signal from source to target. Rejects anything that is not one integer 0..3
-- per tile, since the rotations come from a client.
function Hack.verify(puzzle, rotations)
    local n = puzzle.size
    if type(rotations) ~= 'table' then return false end
    local masks = {}
    for i = 1, n * n do
        local r = rotations[i]
        r = type(r) == 'number' and math.tointeger(r)
        if not r or r < 0 or r > 3 then return false end
        masks[i] = Hack.mask(puzzle.tiles[i].kind, r)
    end
    if rotations[n * n + 1] ~= nil then return false end
    local function at(row, col) return (row - 1) * n + col end
    local start, goal = at(puzzle.source.row, 1), at(puzzle.target.row, n)
    if masks[start] & W == 0 then return false end
    local seen, queue, head = { [start] = true }, { { puzzle.source.row, 1 } }, 1
    while queue[head] do
        local row, col = queue[head][1], queue[head][2]
        head = head + 1
        local i = at(row, col)
        if i == goal and masks[i] & E ~= 0 then return true end
        for _, d in ipairs(steps) do
            local r2, c2 = row + d.dr, col + d.dc
            if masks[i] & d.bit ~= 0 and r2 >= 1 and r2 <= n and c2 >= 1 and c2 <= n then
                local j = at(r2, c2)
                if not seen[j] and masks[j] & d.back ~= 0 then
                    seen[j] = true
                    queue[#queue + 1] = { r2, c2 }
                end
            end
        end
    end
    return false
end

local function carve(rng, n, fromRow, toRow)
    local function at(row, col) return (row - 1) * n + col end
    local function order()
        local o = rng:shuffled({ 1, 2, 3, 4 })
        if rng:float() < 0.5 then
            for i, d in ipairs(o) do
                if d == 2 then table.remove(o, i) table.insert(o, 1, 2) break end
            end
        end
        return { dirs = o, i = 0 }
    end
    local stack, tries, seen = { { fromRow, 1 } }, { order() }, { [at(fromRow, 1)] = true }
    while true do
        local top = stack[#stack]
        if top[1] == toRow and top[2] == n then return stack end
        local t = tries[#stack]
        t.i = t.i + 1
        local d = steps[t.dirs[t.i]]
        if not d then
            stack[#stack], tries[#tries] = nil, nil
        else
            local row, col = top[1] + d.dr, top[2] + d.dc
            if row >= 1 and row <= n and col >= 1 and col <= n and not seen[at(row, col)] then
                seen[at(row, col)] = true
                stack[#stack + 1] = { row, col }
                tries[#stack] = order()
            end
        end
    end
end

local function sideTowards(a, b)
    for _, d in ipairs(steps) do
        if a[1] + d.dr == b[1] and a[2] + d.dc == b[2] then return d.bit end
    end
end

local function fit(kind, need)
    for rot = 0, 3 do
        if Hack.mask(kind, rot) & need == need then return rot end
    end
end

local function rotations(tiles)
    local out = {}
    for i, t in ipairs(tiles) do out[i] = t.rot end
    return out
end

-- Returns the puzzle (sent to the client) and one solution (kept on the server).
function Hack.generate(seed, size, seconds)
    local rng = Rng.new(seed)
    local n = math.max(4, math.min(7, size))
    local puzzle = {
        size = n, seconds = seconds, tiles = {},
        source = { row = rng:int(1, n) }, target = { row = rng:int(1, n) },
    }
    local path = carve(rng, n, puzzle.source.row, puzzle.target.row)
    local solution, onPath = {}, {}
    for k, cell in ipairs(path) do
        local need = (k == 1 and W or sideTowards(cell, path[k - 1])) | (k == #path and E or sideTowards(cell, path[k + 1]))
        local kind = (need == N | S or need == E | W) and 'straight' or 'corner'
        if rng:float() < 0.15 then kind = 'tee' end
        local i = (cell[1] - 1) * n + cell[2]
        puzzle.tiles[i] = { kind = kind }
        solution[i] = fit(kind, need)
        onPath[i] = true
    end
    for i = 1, n * n do
        if not puzzle.tiles[i] then
            puzzle.tiles[i] = { kind = fill[rng:int(1, #fill)] }
        end
    end
    for _ = 1, 20 do
        for i, t in ipairs(puzzle.tiles) do t.rot = rng:int(0, 3) end
        if not Hack.verify(puzzle, rotations(puzzle.tiles)) then break end
    end
    if Hack.verify(puzzle, rotations(puzzle.tiles)) then
        for i, t in ipairs(puzzle.tiles) do
            if not onPath[i] then t.kind, t.rot = 'empty', 0 end
        end
        local first = (puzzle.source.row - 1) * n + 1
        local tile = puzzle.tiles[first]
        for rot = 0, 3 do
            if Hack.mask(tile.kind, rot) & W == 0 then tile.rot = rot break end
        end
    end
    for i, t in ipairs(puzzle.tiles) do
        if not onPath[i] then solution[i] = t.rot end
    end
    return puzzle, solution
end

return Hack
