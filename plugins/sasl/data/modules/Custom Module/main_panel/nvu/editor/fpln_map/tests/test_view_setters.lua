-- Offline checks for the map_view setters (normalisation, derived fields, invalidation).
-- Run from the aircraft root: luajit "plugins/sasl/.../fpln_map/tests/test_view_setters.lua"

MAP_RANGE_KM_MIN = 0.1
MAP_RANGE_KM_MAX = 100000
MAP_RANGE_KM_POLAR_MIN = 2000

local calls = {}
local function record(name, arg) calls[#calls + 1] = { name = name, arg = arg } end
local function reset() calls = {} end

sasl = { logWarning = function(msg) record("warn", msg) end }
function markStaticMapDirty(reason) record("dirty", reason) end
function invalidateAllCaches() record("hard") end
function startZoomPreview(previous) record("zoom_preview", previous) end
function computePerspectiveAltitude(range_km) return range_km * 10 end
function normalizeLongitude180(lon)
    while lon > 180 do lon = lon - 360 end
    while lon < -180 do lon = lon + 360 end
    return lon
end

map_view = {
    range_km = 500, center_mode = "polar", projection = "gnomonic", persp_alt_km = 35786,
    pan_x = 0, pan_y = 0, polar_rot = 0, eq_rot = 0, grid_rot = 0,
    persp_lat = 0, persp_lon = 0,
}

-- Perspective seed sources
latitude, longitude = "lat_ref", "lon_ref"
function get(ref) return ref == "lat_ref" and 55.5 or 37.5 end
normal_fpln = { waypoints = {} }

-- Real projections (setMapProjection keeps the view centre through them). The map's
-- wrappers only special-case grid/perspective, which these tests don't reverse through.
projections = dofile("plugins/sasl/data/modules/Custom Module/gis/projections.lua")
EARTH_RADIUS_KM = projections.EARTH_RADIUS_KM
MIN_LAT = 20
getProjectionFunc = projections.getProjectionFunc
getReverseProjectionFunc = projections.getReverseProjectionFunc
local function near(a, b, eps) return math.abs(a - b) < (eps or 1e-6) end

dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/view.lua")

-- Pan: marks dirty with the given reason; no-op when unchanged.
reset()
assert(setMapPan(10, -5, "pan") == true)
assert(map_view.pan_x == 10 and map_view.pan_y == -5)
assert(#calls == 1 and calls[1].name == "dirty" and calls[1].arg == "pan")
reset()
assert(setMapPan(10, -5, "pan") == false and #calls == 0, "unchanged pan must not invalidate")
reset()
resetPan()
assert(map_view.pan_x == 0 and map_view.pan_y == 0 and calls[1].name == "dirty" and calls[1].arg == nil)

-- Range: clamped; "zoom" starts the preview with the previous range; altitude only
-- follows in perspective.
reset()
setMapRange(1e9, "zoom")
assert(map_view.range_km == MAP_RANGE_KM_MAX)
assert(calls[1].name == "zoom_preview" and calls[1].arg == 500 and calls[2].arg == "zoom")
assert(map_view.persp_alt_km == 35786, "altitude must not change outside perspective")
reset()
setMapRange(250)
assert(#calls == 1 and calls[1].name == "dirty", "non-zoom range change has no preview")
reset()
assert(setMapRange(250) == false and #calls == 0)

-- Off-centre wheel zoom, including an existing pan and a clamped step.
function getMapViewportRect() return 5, 35, 1000, 600 end
setMapPan(10, -5)
reset()
setMapRange(125, "zoom", 745, 215)
assert(near(map_view.pan_x, -90) and near(map_view.pan_y, 45))
assert(#calls == 2 and calls[1].arg == 250 and calls[2].arg == "zoom")
setMapRange(250, "zoom", 745, 215)
assert(near(map_view.pan_x, 10) and near(map_view.pan_y, -5))
setMapRange(0, "zoom", 745, 215)
assert(near(map_view.pan_x, 10 + (MAP_RANGE_KM_MIN - 250) * 0.8))
reset()
assert(not setMapRange(0, "zoom", 745, 215) and #calls == 0)
setMapRange(250)
resetPan()

-- Rotations: wrapped into their ranges.
setPolarRotation(-10)
assert(map_view.polar_rot == 350)
setEquatorialRotation(190)
assert(map_view.eq_rot == -170)

-- Perspective centre: lat clamped, lon wrapped.
setPerspectiveCenter(95, 200)
assert(map_view.persp_lat == 89 and map_view.persp_lon == -160)

-- Projection switch: polar enforces min range, resets rotation, one refresh. The view
-- centre (the pole, unpanned polar view) stays centred: pan stays 0.
map_view.pan_x, map_view.pan_y = 0, 0
reset()
setMapProjection("gnomonic", "polar")
assert(map_view.range_km == MAP_RANGE_KM_POLAR_MIN and map_view.polar_rot == 0)
assert(near(map_view.pan_x, 0) and near(map_view.pan_y, 0))
assert(#calls == 1 and calls[1].name == "dirty")

-- Panned polar view -> start: the point under the centre is kept, not the aircraft.
setMapPan(-1500, -2500)
local lat0, lon0 = getViewCenterGeo()
setMapProjection("gnomonic", "start")
local lat1, lon1 = getViewCenterGeo()
assert(near(lat0, lat1) and near(lon0, lon1), "start view must keep the centre point")
assert(map_view.pan_x ~= 0 or map_view.pan_y ~= 0)

-- -> equatorial: rotates to the point's longitude, pans only north/south.
setMapProjection("gnomonic", "equatorial")
assert(near(map_view.eq_rot, lon0) and near(map_view.pan_x, 0))
lat1, lon1 = getViewCenterGeo()
assert(near(lat0, lat1) and near(lon0, lon1), "equatorial view must keep the centre point")

-- -> mercator: same point.
setMapProjection("mercator", "equatorial")
lat1, lon1 = getViewCenterGeo()
assert(near(lat0, lat1, 1e-4) and near(lon0, lon1, 1e-4), "mercator view must keep the centre point")

-- -> polar with a southern-hemisphere centre: outside the polar disk, falls back to the pole.
setMapPan(0, 3000) -- centre is at -pan: 3000 km south of the equator
assert(select(1, getViewCenterGeo()) < 0)
setMapProjection("gnomonic", "polar")
assert(map_view.pan_x == 0 and map_view.pan_y == 0)

-- Switching to perspective syncs altitude and looks at the current view centre...
setMapPan(-1500, -2500)
lat0, lon0 = getViewCenterGeo()
setMapProjection("perspective", "start")
assert(map_view.persp_alt_km == MAP_RANGE_KM_POLAR_MIN * 10)
assert(near(map_view.persp_lat, lat0) and near(map_view.persp_lon, lon0))
assert(map_view.pan_x == 0 and map_view.pan_y == 0)
-- ...or at the route start when the centre can't be resolved.
normal_fpln.waypoints = { { lat = 10, lon = 20 } }
local saved_reverse = getReverseProjectionFunc
getReverseProjectionFunc = function() return function() return nil, nil end end
setMapProjection("perspective", "start")
getReverseProjectionFunc = saved_reverse
assert(map_view.persp_lat == 10 and map_view.persp_lon == 20)
setMapRange(1000)
assert(map_view.persp_alt_km == 10000, "range change in perspective must move the altitude")

-- Drive the wheel handler with a known geographic point in perspective.
dofile("plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/input.lua")
function requestMapRedraw() end
function isVisible() return true end
function handleInfoCardWheel() return false end
layers_panel_state = { dropdown = {} }
function get() return { 0, 0, 1010, 640 } end
local function marker()
    local scale = 300 / map_view.range_km
    return projections.geoToPerspective(10, 20, 13, 26,
        505 + map_view.pan_x * scale, 335 + map_view.pan_y * scale, scale, map_view.persp_alt_km)
end
local mx, my = marker()
for _, step in ipairs({1, 1, -1, -1}) do
    assert(onMouseWheel(nil, mx, my, nil, nil, nil, step))
    local x, y = marker()
    assert(near(x, mx) and near(y, my), "perspective anchor drifted")
end

-- Hard change: one full flush; derived/unknown fields are refused with a warning.
reset()
setMapViewHard({ center_mode = "start", pan_x = 0, pan_y = 0, grid_rot = 45 })
assert(map_view.center_mode == "start" and map_view.grid_rot == 0)
assert(calls[1].name == "warn" and calls[#calls].name == "hard")

print("test_view_setters: OK")
