-- Offline checks for navaid label decluttering: density filter, same-type symbol
-- thinning, priority placement, route reservation and the fallback candidates.
-- Run from the aircraft root: luajit "plugins/sasl/.../fpln_map/tests/test_label_declutter.lua"

NAV_AIRPORT, NAV_VOR, NAV_NDB, NAV_FIX = 1, 2, 3, 4
NAV_RSBN, NAV_VLF_ALPHA, NAV_VLF_OMEGA = 100, 101, 102

-- 6 px per character at any size keeps the geometry easy to reason about.
sasl = { gl = { measureText = function(_, text) return #text * 6 end } }
font = {}

NAVAID_DECLUTTER_ENABLED = true
NAVAID_DECLUTTER_SLICE_ITEMS = 200
NAVAID_LABEL_GRID_CELL_PX = 32
NAVAID_LABEL_PAD_PX = 2
NAVAID_SYMBOL_MIN_SEP_PX = 6
AIRPORT_MINOR_MAX_RANGE_KM = 300
NAVAID_LABEL_PRIORITY = { [NAV_AIRPORT] = 1, [NAV_VOR] = 2, [NAV_RSBN] = 2, [NAV_NDB] = 3, [NAV_FIX] = 5 }
NAVAID_LABEL_PRIORITY_MINOR_AIRPORT = 4
NAVAID_LABEL_PRIORITY_DEFAULT = 6

navaid_screen_cache = { valid = true, layers = {} }
navaid_label_layout = { valid = false, list = {} }
route_screen_cache = { valid = false, legs = {} }

dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/label_declutter.lua")

local function layer(t, items)
    navaid_screen_cache.layers[t] = { type = t, items = items, pointRadius = 3, labelSize = 8 }
end
local function item(id, px, py) return { id = id, px = px, py = py, label = id } end
local function find(list, id)
    for _, e in ipairs(list) do
        if e.item.id == id then return e end
    end
end
local function reset()
    navaid_screen_cache.layers = {}
    route_screen_cache = { valid = false, legs = {} }
end

-- Ident classification.
assert(isMajorAirportIdent("UUEE"))
assert(not isMajorAirportIdent("XUBS"), "X-prefixed pseudo ICAO is minor")
assert(not isMajorAirportIdent("XU0020"))
assert(not isMajorAirportIdent("UU12"), "digits are minor")

-- Density: minor airports vanish above AIRPORT_MINOR_MAX_RANGE_KM, stay below it.
reset()
layer(NAV_AIRPORT, { item("UUEE", 0, 0), item("XUM000D", 200, 200) })
local far = buildDeclutteredNavaidList(500, {}, {})
assert(find(far, "UUEE") and not find(far, "XUM000D"), "minor airport must be hidden at 500 km")
local near = buildDeclutteredNavaidList(200, {}, {})
assert(find(near, "XUM000D"), "minor airport must be shown at 200 km")

-- Same-type thinning collapses coincident duplicates; other types keep their symbol.
reset()
layer(NAV_VOR, { item("MOS", 100, 100), item("MOS", 102, 101) })
layer(NAV_NDB, { item("MO", 101, 100) })
local thin = buildDeclutteredNavaidList(500, {}, {})
local vor_count = 0
for _, e in ipairs(thin) do
    if e.layer.type == NAV_VOR then vor_count = vor_count + 1 end
end
assert(vor_count == 1, "coincident VOR duplicates must collapse to one symbol")
assert(find(thin, "MO"), "a co-located NDB keeps its symbol")

-- Priority: an airport label wins the space; a FIX right on top loses its label.
reset()
layer(NAV_AIRPORT, { item("UUEE", 100, 100) })
layer(NAV_FIX, { item("KOGOM", 100, 112) })
local pri = buildDeclutteredNavaidList(200, {}, {})
local apt, fix = find(pri, "UUEE"), find(pri, "KOGOM")
assert(apt.label_x == 110 and apt.label_y == 97, "airport keeps the default right-hand label slot")
assert(fix, "fix symbol is still drawn")
assert(fix.label_x ~= 110 or fix.label_y ~= 109, "fix label must not take the overlapping right slot")

-- Fallback: blocked on the right, the label moves left.
reset()
layer(NAV_VOR, { item("AAA", 100, 100) })
local blocked = buildDeclutteredNavaidList(200, { { x1 = 105, y1 = 80, x2 = 160, y2 = 120 } }, {})
local a = find(blocked, "AAA")
assert(a.label_x == 100 - 10 - 18, "label falls back to the left candidate")

-- Totally boxed in: symbol only.
local boxed = buildDeclutteredNavaidList(200, { { x1 = 0, y1 = 0, x2 = 99, y2 = 200 },
    { x1 = 101, y1 = 0, x2 = 200, y2 = 200 } }, {})
assert(find(boxed, "AAA").label_x == nil, "label with no free slot is dropped")

-- Route waypoints: their ident suppresses the navaid label, their label area is reserved.
reset()
layer(NAV_AIRPORT, { item("UUEE", 0, 0) })
layer(NAV_VOR, { item("BBB", 5, 10) })
route_screen_cache = { valid = true, legs = { { wp_px = 0, wp_py = 0, wp_name = "UUEE" } } }
rebuildNavaidLabelLayout(200)
assert(navaid_label_layout.valid)
local r_apt = find(navaid_label_layout.list, "UUEE")
assert(r_apt and r_apt.label_x == nil, "route waypoint ident gets no duplicate navaid label")
local r_vor = find(navaid_label_layout.list, "BBB")
assert(r_vor.label_x ~= 15, "navaid label must avoid the route label box")

-- Deterministic: same input, same layout.
local l1 = buildDeclutteredNavaidList(200, {}, {})
local l2 = buildDeclutteredNavaidList(200, {}, {})
for i = 1, #l1 do
    assert(l1[i].item == l2[i].item and l1[i].label_x == l2[i].label_x, "layout must be stable")
end

print("test_label_declutter: OK")
