-- Run from the aircraft root with LuaJIT. Check actual projected line coverage.
local root = "plugins/sasl/data/modules/Custom Module/"
local dir = root .. "main_panel/nvu/editor/fpln_map/"
projections = dofile(root .. "gis/projections.lua")
gis = projections
NAV_AIRPORT, NAV_VOR, NAV_NDB, NAV_FIX = 1, 2, 3, 4
function registerMapLayer() end
function beginMapLayerBake() end
function isValidCoord(v) return math.abs(v) < 1e6 end
dofile(dir .. "config.lua")
dofile(dir .. "view.lua")
dofile(dir .. "projection.lua")
dofile(dir .. "render.lua")

map_view = { projection = "grid", center_mode = "start", pan_x = 0, pan_y = 0 }
map_layers, layer_source_gen = { base = {} }, { base = 1 }
toolbar_state = { toggles = { grid_toggle = true } }
map_rt_state = { width = 1792, height = 1056, view_w = 1120, view_h = 660 }
local function build(lat, lon, range, angle)
    map_view.start_lat, map_view.start_lon = lat, lon
    map_view.pan_x, map_view.pan_y = 0, 0
    map_view.grid_rot, map_view.range_km = angle, range
    local approx, mult, spacing = computeGridParams()
    updateGridCache(lat, lon, 896, 528, 330 / range, approx, mult, spacing, 0, 0, 1792, 1056)
end

-- Count distinct grid curves passing within 0.6 px of a geographic intersection.
local function crossing(lat, lon)
    local x, y = geoToMap(map_view.start_lat, map_view.start_lon, lat, lon, 896, 528, 330 / map_view.range_km)
    local count = 0
    for _, line in ipairs(grid_cache.polylines) do
        for i = 3, #line, 2 do
            local ax, ay = line[i-2], line[i-1]
            local dx, dy = line[i] - ax, line[i+1] - ay
            local t = math.max(0, math.min(1, ((x-ax)*dx + (y-ay)*dy) / (dx*dx + dy*dy)))
            if (ax + t*dx - x)^2 + (ay + t*dy - y)^2 < 0.36 then
                count = count + 1
                break
            end
        end
    end
    assert(count >= 2, string.format("missing grid crossing at %.1f, %.1f", lat, lon))
end

-- At full disk scale, the far side of the pole includes every longitude.
for _, sign in ipairs({1, -1}) do
    build(56 * sign, 37, 18000, 21)
    for lon = -180, 170, 10 do crossing(80 * sign, lon) end
    local rim = 6371 * math.tan(math.rad(70)) * 330 / 18000
    local meridians = 0
    for _, line in ipairs(grid_cache.polylines) do
        if #line == 4 then
            local i = sign == 1 and 1 or 3
            local radius = math.sqrt((line[i]-896)^2 + (line[i+1]-528)^2)
            assert(math.abs(radius - rim) < 1e-5, "meridian stops short of the rim")
            meridians = meridians + 1
        end
    end
    assert(meridians == 36)
end

-- Recenter by a pan-only layer bake, without a projection worker or zoom.
local function pan(lat, lon)
    local x, y = geoToMap(map_view.start_lat, map_view.start_lon, lat, lon, 0, 0, 1)
    map_view.pan_x, map_view.pan_y = -x, -y
    beginLayerBake("base", "test")
end
local dep = projections.gridRotationDeg(55.97, 37.42, 37.42, 55.97, 12.18)
local arr = projections.gridRotationDeg(55.97, 37.42, 55.86, 54.56, 13.80)
for _, angle in ipairs({dep, arr}) do
    build(55.97, 37.42, 80, angle)
    pan(56.0633, 46.5181) -- NAMER
    for lon = 45, 48, 0.5 do crossing(56, lon) end
    pan(54.56, 55.86)
    crossing(54.5, 56)
end
build(68, 179, 80, -38)
pan(68, -180)
crossing(68, 179.5)
crossing(68, -179.5)
print("test_grid_coverage: OK")
