-- Offline checks for the map chrome layout: corner zones never overlap, the legend follows
-- the enabled layers and dims range-hidden ones, and its key tracks what it depends on.
-- Run from the aircraft root: luajit "plugins/sasl/.../fpln_map/tests/test_chrome_layout.lua"

NAV_AIRPORT, NAV_VOR, NAV_NDB, NAV_FIX = 1, 2, 3, 4
NAV_RSBN, NAV_VLF_ALPHA, NAV_VLF_OMEGA = 100, 101, 102

sasl = { gl = { measureText = function(_, text) return #text * 6 end } }
font = {}
theme = { colors = { warning = { 1, 1, 0, 1 }, text = { 1, 1, 1, 1 } } }
ROUTE_COLOR_LINE, ROUTE_COLOR_WAYPOINT, ROUTE_COLOR_FIRST_WPT, NVU_ROUTE_COLOR = {}, {}, {}, {}
map_view = { range_km = 500 }
gis = { EARTH_RADIUS_KM = 6371 }
dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/config.lua")
navaid_layers = {
    { type = NAV_VOR, enabled = true, maxRangeKm = 1000, pointRadius = 4, color = {} },
    { type = NAV_NDB, enabled = true, maxRangeKm = 400, pointRadius = 3, color = {} },
    { type = NAV_FIX, enabled = false, maxRangeKm = 400, pointRadius = 3, color = {} },
    { type = NAV_AIRPORT, enabled = true, maxRangeKm = 1200, pointRadius = 4, color = {} },
}
TOOLBAR_BTN_SIZE, TOOLBAR_BTN_MARGIN, TOOLBAR_PADDING, TOOLBAR_RIGHT_MARGIN = 32, 2, 4, 8
toolbar_items = {}
for i = 1, 15 do toolbar_items[i] = {} end
local route_layers = { fpln_route = { enabled = true }, nvu_route = { enabled = true } }
function getRouteLayer(id) return route_layers[id] end
local lang = "en"
function t(key) return lang .. ":" .. key end

dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/chrome_layout.lua")

local function overlaps(a, b)
    return a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y
end
local function inside(r, x, y, w, h)
    return r.x >= x and r.y >= y and r.x + r.w <= x + w and r.y + r.h <= y + h
end

-- Legend rows: 3 FPLN + NVU + aircraft + VOR, NDB, airport (FIX disabled).
local rows = getLegendRows()
assert(#rows == 8, "unexpected legend row count " .. #rows)
local by_label = {}
for _, r in ipairs(rows) do by_label[r.label] = r end
assert(by_label["en:map.legend.ndb"].dim, "NDB is hidden above 400 km and must be dimmed")
assert(not by_label["en:map.legend.vor"].dim, "VOR is visible at 500 km")
assert(not by_label["en:map.legend.fix"], "disabled layer has no legend row")

-- Key tracks language, layer toggles and range visibility.
local k1 = buildLegendKey()
lang = "ru"; assert(buildLegendKey() ~= k1, "language change must change the legend key"); lang = "en"
navaid_layers[3].enabled = true; assert(buildLegendKey() ~= k1, "layer toggle must change the key")
navaid_layers[3].enabled = false
map_view.range_km = 300; assert(buildLegendKey() ~= k1, "range crossing maxRangeKm must change the key")
map_view.range_km = 500; assert(buildLegendKey() == k1)

-- Zones stay inside the viewport and apart, at the screenshot's size and a small one.
function registerMapLayer() end
function get(p) return p end
dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/render.lua")
for _, size in ipairs({ { 1358, 822 }, { 790, 730 }, { 530, 430 } }) do
    position = { 0, 34, size[1], size[2] }
    local x, y, w, h = getMapViewportRect()
    assert(x == 5 and y == 5 and x + w == size[1] - 5 and y + h == size[2] - 5, "uniform map inset")
    local L = getMapChromeLayout(x, y, w, h)
    local zones = {
        busy = L.busy,
        legend = L.legend,
        reset = L.reset,
        proj = L.proj,
        scale = { x = L.scale.x, y = L.scale.y - 3, w = 120, h = 18 },
        rose = L.rose,
    }
    for name, r in pairs(zones) do
        assert(inside(r, x, y, w, h), name .. " escapes the viewport at " .. w .. "x" .. h)
    end
    local names = {}
    for name in pairs(zones) do names[#names + 1] = name end
    for i = 1, #names do
        for j = i + 1, #names do
            assert(not overlaps(zones[names[i]], zones[names[j]]),
                names[i] .. " overlaps " .. names[j] .. " at " .. w .. "x" .. h)
        end
    end
    assert(L.hint.y > L.proj.y + L.proj.h, "hint sits above the projection widget")
    assert(not overlaps(L.rose, L.toolbar), "compass must clear the toolbar")
    assert(L.reset.y > L.scale.y + 5 + 15 * 0.75, "reset clears the scale label")

    -- Projection tooltip: wrapped to its slot, above the hint, left of the toolbar.
    local body = "Projection centre at the poles, great circles are drawn as straight lines.\n" ..
        "Used for planning routes at high latitudes and near the poles."
    local tip = layoutMapTooltip("Polar gnomonic", body, L.proj_tip.max_w)
    local tip_rect = { x = L.proj_tip.right - tip.w, y = L.proj_tip.bottom, w = tip.w, h = tip.h }
    assert(tip.w <= L.proj_tip.max_w, "tooltip must wrap to its max width")
    assert(#tip.lines >= 3 and tip.lines[1].title, "title line plus wrapped body expected")
    assert(not overlaps(tip_rect, L.proj), "tooltip must not cover the projection widget")
    assert(not overlaps(tip_rect, L.toolbar), "tooltip must not run under the toolbar at " .. w .. "x" .. h)
    assert(inside(tip_rect, x, y, w, h), "tooltip escapes the viewport at " .. w .. "x" .. h)
end

-- Wrapping keeps explicit line breaks and never splits a word.
local wrapped = wrapMapText("aaaa bbbb cccc\ndd", 9, 30) -- stub: 6 px/char, so one word per line
assert(#wrapped == 4 and wrapped[1] == "aaaa" and wrapped[4] == "dd", "unexpected wrap: " .. table.concat(wrapped, "|"))

print("test_chrome_layout: OK")
