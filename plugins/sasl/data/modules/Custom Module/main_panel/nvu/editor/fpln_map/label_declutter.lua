--------------------------------------------------------------------------------
-- Flight Planner Map - navaid label decluttering and density control
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Turns the navaid screen cache into the ordered render list the navaids layer bakes:
--
--   1. density: minor airports (non-ICAO / X-prefixed pseudo idents) are dropped above
--      AIRPORT_MINOR_MAX_RANGE_KM; same-type symbols closer than NAVAID_SYMBOL_MIN_SEP_PX
--      collapse to the first one (duplicate VOR/DME records, FIX clusters).
--   2. reservation: every kept symbol and each FPLN route waypoint (symbol + label) is
--      marked occupied, so labels never print over a symbol.
--   3. placement: labels are placed in NAVAID_LABEL_PRIORITY order, trying right / left /
--      above / below the symbol; a label that fits nowhere is dropped (symbol stays).
--      Navaids that are route waypoints get no label -- the routes layer prints it.
--
-- All of this runs in cache space (pan-independent), so the chosen layout is stable while
-- panning; it is recomputed by the worker whenever the navaid screen cache or the route
-- cache is rebuilt (render.lua). Coordinates of placed labels are stored on the render
-- entry (label_x/label_y) and offset by the bake's pan at draw time.
--------------------------------------------------------------------------------

-- Measured label sizes, keyed by size, then text (two lookups, no key string to build).
-- Labels repeat across rebuilds, so this saves most measureText calls after the first
-- build of an area.
local label_metrics_cache = {}
local label_metrics_count = 0
local LABEL_METRICS_CACHE_MAX = 20000

--- Width/height of a (possibly multi-line) map label, and its line count.
-- Returns text_w, ascent, descent_total, where the box spans
-- [baseline - descent_total, baseline + ascent] for a label drawn at baseline.
function measureNavaidLabel(text, size)
    local by_text = label_metrics_cache[size]
    if not by_text then
        by_text = {}
        label_metrics_cache[size] = by_text
    end
    local m = by_text[text]
    if m then
        return m[1], m[2], m[3]
    end
    local font_px = size * 1.5 -- drawMapText scales the size the same way
    local w, lines = 0, 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        lines = lines + 1
        if line ~= "" then
            w = math.max(w, sasl.gl.measureText(font, line, font_px, false, false))
        end
    end
    lines = math.max(lines, 1)
    local ascent = font_px * 0.75
    local descent = font_px * 0.25 + (lines - 1) * font_px
    if label_metrics_count >= LABEL_METRICS_CACHE_MAX then
        label_metrics_cache = { [size] = {} }
        by_text = label_metrics_cache[size]
        label_metrics_count = 0
    end
    by_text[text] = { w, ascent, descent }
    label_metrics_count = label_metrics_count + 1
    return w, ascent, descent
end

-- isMajorAirportIdent results; the ident set is bounded by the airport database.
local major_airport_ident_cache = {}

--- True for a real ICAO airport ident (4 letters, no X region prefix). X-Plane assigns
-- pseudo idents (XUM000D, XU0020, XUBS, ...) to strips and heliports without one.
function isMajorAirportIdent(id)
    if type(id) ~= "string" then
        return false
    end
    local major = major_airport_ident_cache[id]
    if major == nil then
        major = id:match("^[A-WYZ][A-Z][A-Z][A-Z]$") ~= nil
        major_airport_ident_cache[id] = major
    end
    return major
end

--------------------------------------------------------------------------------
-- Occupancy grid: rects bucketed into square cells for O(1)-ish overlap tests.
--------------------------------------------------------------------------------

-- Plain nested loops, no per-call closures: closure creation is not JIT-compiled by
-- LuaJIT, and these run tens of thousands of times per layout.
local floor = math.floor

local function newOccupancyGrid(cell)
    return { inv = 1 / cell, cells = {} }
end

local function occupancyHits(grid, x1, y1, x2, y2, owner)
    local cells, inv = grid.cells, grid.inv
    local cy1, cy2 = floor(y1 * inv), floor(y2 * inv)
    for cx = floor(x1 * inv), floor(x2 * inv) do
        local base = cx * 1000003
        for cy = cy1, cy2 do
            local bucket = cells[base + cy]
            if bucket then
                for i = 1, #bucket do
                    local r = bucket[i]
                    if r.owner ~= owner and x1 < r.x2 and x2 > r.x1 and y1 < r.y2 and y2 > r.y1 then
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function occupancyInsert(grid, x1, y1, x2, y2, owner)
    local rect = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, owner = owner }
    local cells, inv = grid.cells, grid.inv
    local cy1, cy2 = floor(y1 * inv), floor(y2 * inv)
    for cx = floor(x1 * inv), floor(x2 * inv) do
        local base = cx * 1000003
        for cy = cy1, cy2 do
            local key = base + cy
            local bucket = cells[key]
            if not bucket then
                bucket = {}
                cells[key] = bucket
            end
            bucket[#bucket + 1] = rect
        end
    end
end

--------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------

local function navaidPriority(item, layer_type)
    if layer_type == NAV_AIRPORT and not isMajorAirportIdent(item.id) then
        return NAVAID_LABEL_PRIORITY_MINOR_AIRPORT
    end
    return NAVAID_LABEL_PRIORITY[layer_type] or NAVAID_LABEL_PRIORITY_DEFAULT
end

local function symbolHalfExtent(layer)
    return math.max(3, (layer.pointRadius or 3) * 2)
end

-- Layout order: priority, then ident, then position. The keys are copied onto the entry
-- when it is gathered so a comparison is four flat field reads.
local function entryBefore(a, b)
    if a.prio ~= b.prio then
        return a.prio < b.prio
    end
    if a.id ~= b.id then
        return a.id < b.id
    end
    if a.px ~= b.px then
        return a.px < b.px
    end
    return a.py < b.py
end

-- True when the item's symbol lies in rect r (no rect: everything does).
local function inRect(item, r)
    return not r or (item.px >= r.x1 and item.px <= r.x2 and item.py >= r.y1 and item.py <= r.y2)
end

--- Route waypoints from the FPLN route cache: their symbol/label boxes (in cache space)
-- and their idents (navaids with these idents get no label of their own).
function collectRouteLabelReservations()
    local rects, idents = {}, {}
    if not (route_screen_cache and route_screen_cache.valid) then
        return rects, idents
    end
    for _, leg in pairs(route_screen_cache.legs or {}) do
        if leg.wp_px and leg.wp_py then
            local px, py = leg.wp_px, leg.wp_py
            rects[#rects + 1] = { x1 = px - 7, y1 = py - 7, x2 = px + 7, y2 = py + 7 }
            local name = leg.wp_name
            if name and name ~= "" then
                idents[name] = true
                -- Matches renderRouteCache: drawMapText(px + 8, py + 4, name, 10).
                local w, asc, desc = measureNavaidLabel(name, 10)
                rects[#rects + 1] = { x1 = px + 8, y1 = py + 4 - desc, x2 = px + 8 + w, y2 = py + 4 + asc }
            end
        end
    end
    return rects, idents
end

--- Build the decluttered render list from navaid_screen_cache.
-- Returns an array of { layer, item, label_x, label_y } (label_x == nil: symbol only).
-- Yields every NAVAID_DECLUTTER_SLICE_ITEMS items when run inside the worker coroutine.
-- cover (optional): only symbols inside this cache-space rect are considered.
function buildDeclutteredNavaidList(range_km, reserved_rects, suppressed_idents, cover)
    local out = {}
    if not navaid_screen_cache.valid then
        return out
    end
    local yieldable = coroutine.running() ~= nil
    local slice = NAVAID_DECLUTTER_SLICE_ITEMS
    local work = 0
    local function tick()
        work = work + 1
        if yieldable and work % slice == 0 then
            coroutine.yield()
        end
    end

    -- Gather + density filter.
    local drop_minor_airports = range_km > AIRPORT_MINOR_MAX_RANGE_KM
    local entries = {}
    for layer_type, layer in pairs(navaid_screen_cache.layers) do
        for _, item in ipairs(layer.items or {}) do
            local prio = navaidPriority(item, layer_type)
            if inRect(item, cover) and not (drop_minor_airports and prio == NAVAID_LABEL_PRIORITY_MINOR_AIRPORT) then
                entries[#entries + 1] = { layer = layer, item = item, prio = prio, ltype = layer_type,
                    id = item.id or "", px = item.px, py = item.py }
            end
        end
    end

    -- Deterministic order: priority, then ident, then position (stable layout across
    -- rebuilds, so labels don't hop between equal-priority neighbours).
    table.sort(entries, entryBefore)

    -- Pass 1: same-type symbol thinning + symbol reservation.
    local occupied = newOccupancyGrid(NAVAID_LABEL_GRID_CELL_PX)
    local symbols_by_type = {}
    local sep = NAVAID_SYMBOL_MIN_SEP_PX
    for _, r in ipairs(reserved_rects or {}) do
        occupancyInsert(occupied, r.x1, r.y1, r.x2, r.y2, false)
    end
    local kept = {}
    for _, e in ipairs(entries) do
        local px, py = e.item.px, e.item.py
        local grid = symbols_by_type[e.ltype]
        if not grid then
            grid = newOccupancyGrid(NAVAID_LABEL_GRID_CELL_PX)
            symbols_by_type[e.ltype] = grid
        end
        if not occupancyHits(grid, px - sep, py - sep, px + sep, py + sep, nil) then
            occupancyInsert(grid, px - 0.5, py - 0.5, px + 0.5, py + 0.5, e)
            local s = symbolHalfExtent(e.layer)
            occupancyInsert(occupied, px - s, py - s, px + s, py + s, e)
            e.sym = s
            kept[#kept + 1] = e
        end
        tick()
    end

    -- Pass 2: label placement in priority order.
    local pad = NAVAID_LABEL_PAD_PX
    suppressed_idents = suppressed_idents or {}
    for _, e in ipairs(kept) do
        local item = e.item
        local entry = { layer = e.layer, item = item }
        local text = item.label
        if text and text ~= "" and not suppressed_idents[item.id or ""] then
            local w, asc, desc = measureNavaidLabel(text, e.layer.labelSize or 8)
            local px, py, s = item.px, item.py, e.sym
            -- Side labels clear the symbol body (an azimuth ring is 0.78 of the extent).
            local side = math.max(10, s * 0.78 + 4)
            local candidates = {
                px + side, py - 3,                       -- right (the historical default)
                px - side - w, py - 3,                   -- left
                px - w * 0.5, py + s + 2 + desc,         -- above
                px - w * 0.5, py - s - 2 - asc,          -- below
            }
            for c = 1, #candidates, 2 do
                local lx, ly = candidates[c], candidates[c + 1]
                local x1, y1, x2, y2 = lx - pad, ly - desc - pad, lx + w + pad, ly + asc + pad
                if not occupancyHits(occupied, x1, y1, x2, y2, e) then
                    occupancyInsert(occupied, x1, y1, x2, y2, e)
                    entry.label_x, entry.label_y = lx, ly
                    break
                end
            end
        end
        out[#out + 1] = entry
        tick()
    end
    return out
end

--- Cache-space rect of symbols the bake canvas (rt_w x rt_h at a pan offset in px)
-- draws, with drawNavaidItem's 50 px margin, grown by grow_x/grow_y per side.
function navaidCanvasRect(pan_px_x, pan_px_y, rt_w, rt_h, grow_x, grow_y)
    local mx, my = 50 + (grow_x or 0), 50 + (grow_y or 0)
    return { x1 = -pan_px_x - mx, y1 = -pan_px_y - my, x2 = rt_w - pan_px_x + mx, y2 = rt_h - pan_px_y + my }
end

--- True when the current layout holds every symbol the canvas at this pan can show.
function navaidLayoutCovers(pan_px_x, pan_px_y, rt_w, rt_h)
    local c = navaid_label_layout.cover
    if not c then
        return true -- unculled
    end
    local r = navaidCanvasRect(pan_px_x, pan_px_y, rt_w, rt_h)
    return r.x1 >= c.x1 and r.x2 <= c.x2 and r.y1 >= c.y1 and r.y2 <= c.y2
end

--- Worker stage: rebuild navaid_label_layout from the current navaid + route caches.
-- cover (optional, from navaidCanvasRect): lay out only the symbols inside it. The
-- screen cache spans the whole 2.5x query window, typically twice what the canvas shows,
-- and layout cost grows with the entry count; the worker re-lays out once a pan leaves
-- the cover (navaidLayoutCovers).
function rebuildNavaidLabelLayout(range_km, cover)
    local reserved, idents = collectRouteLabelReservations()
    local list
    if NAVAID_DECLUTTER_ENABLED then
        list = buildDeclutteredNavaidList(range_km, reserved, idents, cover)
    else
        list = {}
        for _, layer in pairs(navaid_screen_cache.layers) do
            for _, item in ipairs(layer.items or {}) do
                if inRect(item, cover) then
                    list[#list + 1] = { layer = layer, item = item, label_x = item.px + 10, label_y = item.py - 3 }
                end
            end
        end
    end
    navaid_label_layout.list = list
    navaid_label_layout.valid = navaid_screen_cache.valid
    navaid_label_layout.source_seq = navaid_screen_cache.build_seq
    navaid_label_layout.cover = cover or false
end
