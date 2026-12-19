-- Integration check using the same plans/options as render.lua; requires its local nav caches.
-- Compares visible primitives in every tile against an uncropped, single-pass reference.
local dir = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*[/\\])") or ""
RENDER_NO_EXIT = true
dofile(dir .. "render.lua")
local rec, headless = PA3_RENDER.recorder, PA3_RENDER.headless
local layout = request("main_panel/nvu/pa3_scroll_layout.lua")
local prototype = getmetatable(layout.newPlacer(8))
local fits, searches = prototype.fits, 0
prototype.fits = function(...)
    searches = searches + 1
    return fits(...)
end

local function upvalue(name, value)
    for i = 1, 100 do
        local key, old = debug.getupvalue(drawMap, i)
        if not key then break end
        if key == name then
            if value ~= nil then debug.setupvalue(drawMap, i, value) end
            return old
        end
    end
    error("missing drawMap upvalue: " .. name)
end

local function capture()
    invalidateMap()
    rec.items, rec.clips = {}, {}
    rec.stats = { line = 0, text = 0, rect = 0, circle = 0, other = 0 }
    searches = 0
    headless.captureEnabled = true
    local t = os.clock()
    drawMap()
    headless.captureEnabled = false
    return rec.items, searches, os.clock() - t
end

local function intersect(a, b)
    if not a then return b end
    local x, y = math.max(a.x, b.x), math.max(a.y, b.y)
    local w = math.min(a.x + a.w, b.x + b.w) - x
    local h = math.min(a.y + a.h, b.y + b.h) - y
    if w <= 0 or h <= 0 then return nil end
    return { x = x, y = y, w = w, h = h }
end

local function bounds(it)
    if it.k == "line" then
        local p = it.w / 2
        return { x = math.min(it.x1, it.x2) - p, y = math.min(it.y1, it.y2) - p,
            w = math.abs(it.x2 - it.x1) + 2 * p, h = math.abs(it.y2 - it.y1) + 2 * p }
    elseif it.k == "rect" then
        local p = it.filled and 0 or it.lw / 2
        return { x = it.x - p, y = it.y - p, w = it.w + 2 * p, h = it.h + 2 * p }
    elseif it.k == "circle" then
        local r = it.r + (it.filled and 0 or it.lw / 2)
        return { x = it.x - r, y = it.y - r, w = 2 * r, h = 2 * r }
    end
    local points = it.pts
    if it.k == "text" then
        local w = rec:measure(it.text, it.size, it.font) * (it.bold and 1.04 or 1)
        local x0 = it.align == TEXT_ALIGN_RIGHT and -w or it.align == TEXT_ALIGN_CENTER and -w / 2 or 0
        local a = math.rad(-(it.angle or 0))
        points = {}
        for _, x in ipairs({ x0 - it.size * 0.2, x0 + w + it.size * 0.2 }) do
            for _, y in ipairs({ -it.size * 0.3, it.size }) do
                points[#points + 1] = it.x + x * math.cos(a) - y * math.sin(a)
                points[#points + 1] = it.y + x * math.sin(a) + y * math.cos(a)
            end
        end
    end
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for i = 1, #points, 2 do
        x0, y0 = math.min(x0, points[i]), math.min(y0, points[i + 1])
        x1, y1 = math.max(x1, points[i]), math.max(y1, points[i + 1])
    end
    return { x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end

local fields = { "k", "x", "y", "x1", "y1", "x2", "y2", "w", "h", "r", "filled",
    "text", "size", "bold", "italic", "align", "font", "angle" }
local function key(it, clip)
    local out = {}
    local function add(v) out[#out + 1] = type(v) == "number" and string.format("%.6f", v) or tostring(v) end
    for _, field in ipairs(fields) do add(it[field]) end
    if not it.filled then add(it.lw) end
    for _, v in ipairs(it.pts or {}) do add(v) end
    for _, v in ipairs(it.color) do add(v) end
    for _, v in ipairs({ clip.x, clip.y, clip.w, clip.h }) do add(v) end
    return table.concat(out, "|")
end

local function check()
    local tileHeight, tiles, width = upvalue("TILE_HEIGHT"), upvalue("NUM_TILES"), upvalue("PA3_MAP_WIDTH")
    assert(tiles == #upvalue("pa3_map_tiles"), "tile count differs from allocated targets")
    assert(tiles * tileHeight >= MAP_END, "scroll end is outside allocated tiles")
    local actual, actualSearches, seconds = capture()
    local ending = MAP_END
    local translate = sasl.gl.setTranslateTransform
    sasl.gl.setTranslateTransform = function(...)
        translate(...)
        rec.tileClip, rec.currentClip = nil, nil
    end
    upvalue("TILE_HEIGHT", 1e9)
    upvalue("NUM_TILES", 1)
    local reference, referenceSearches = capture()
    upvalue("TILE_HEIGHT", tileHeight)
    upvalue("NUM_TILES", tiles)
    sasl.gl.setTranslateTransform = translate
    assert(MAP_END == ending, "culling changed scroll length")
    assert(actualSearches == referenceSearches, "label collision searches repeated between tiles")
    local visible = 0
    for tile = 1, tiles do
        local viewport = { x = 0, y = (tile - 1) * tileHeight, w = width, h = tileHeight }
        local function items(list)
            local out = {}
            for _, it in ipairs(list) do
                local clip = intersect(it.clip, viewport)
                if clip and intersect(bounds(it), clip) then out[#out + 1] = key(it, clip) end
            end
            return out
        end
        local expected, drawn = items(reference), items(actual)
        assert(#drawn == #expected, string.format("tile %d: expected %d visible primitives, got %d", tile, #expected, #drawn))
        for i, item in ipairs(expected) do
            assert(item == drawn[i], string.format("tile %d primitive %d changed", tile, i))
        end
        visible = visible + #drawn
    end
    local baseline = #reference * tiles
    print(string.format("PASS: %d tiles, %d visible primitives match; %d placement searches (once per redraw); " ..
        "%d submissions vs %d before culling (%.1f%% fewer), %.3fs headless redraw",
        tiles, visible, actualSearches, #actual, baseline, (1 - #actual / baseline) * 100, seconds))
end

check()
setPA3Visibility("FIXes", not getPA3Visibility("FIXes"))
check() -- A new redraw must not reuse the previous visibility's placements.
rec.items = {}
headless.captureEnabled = true
drawMap()
assert(#rec.items == 0, "clean map should not redraw")
PA3.isCustomScrollActive = true
invalidateMap()
drawMap()
assert(#rec.items == 0, "custom scroll should bypass procedural drawing")
headless.captureEnabled = false
PA3.isCustomScrollActive = false
-- Replay the UKBB-UACC scroll length independently of local navigation data.
-- Its end marker crosses another tile boundary. A shorter plan must release the surplus.
local ending = drawMapEnding
local tiles = upvalue("pa3_map_tiles")
local first = tiles[1]
for _, height in ipairs({ 193871.71789712, 10000, 193871.71789712 }) do
    drawMapEnding = function() ending(height) end
    invalidateMap()
    drawMap()
    assert(#tiles == (height == 10000 and 15 or 49), "incorrect scroll resize")
    assert(tiles[1] == first, "resize discarded existing tiles")
end
drawMapEnding = ending
print("PASS: scroll resized to 49, 15 and 49 tiles in one draw each")
prototype.fits = fits
io.stdout:flush()
io.stderr:flush()
-- Same native-helper teardown workaround as render.lua.
local ffi = require("ffi")
if ffi.os == "Windows" then
    ffi.cdef[[void* __stdcall GetCurrentProcess(void); int __stdcall TerminateProcess(void*, unsigned int);]]
    ffi.C.TerminateProcess(ffi.C.GetCurrentProcess(), 0)
end
