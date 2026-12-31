-- Offline checks for the map_view setters (normalisation, derived fields, invalidation).
-- Run from the aircraft root: luajit "plugins/sasl/.../fpln_map/tests/test_view_setters.lua"

MAP_RANGE_KM_MIN = 0.1
MAP_RANGE_KM_MAX = 100000
MAP_RANGE_KM_POLAR_MIN = 2000

local fallback_variation = 0
function getMagVarEast() return fallback_variation end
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
local held = false
function mapShiftDown() return held end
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

-- Exercise the mouse dispatch with real projection references and view setters.
local dir = "plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/fpln_map/"
dofile(dir .. "projection.lua")
local ac_lat, ac_lon = 55.5, 37.5
function get(ref)
    if ref == latitude then return ac_lat end
    if ref == longitude then return ac_lon end
    return { 0, 0, 1010, 640 }
end
MB_LEFT, MB_RIGHT = 1, 2
toolbar_state = { active_tool = "pan", toggles = {} }
tool_drag, interaction_preview_state = {}, {}
static_map_refresh_state, map_layers = {}, { base = {} }
function handleInfoCardMouseDown() return false end
gis = projections
NAV_AIRPORT, NAV_VOR, NAV_NDB, NAV_FIX = 1, 2, 3, 4
dofile(dir .. "config.lua")
dofile(dir .. "chrome_layout.lua")
toolbar_icon_funcs, toolbar_state.btn_rects = {}, {}
dofile(dir .. "ui.lua")
theme = { colors = {} }
sasl.gl = { measureText = function(_, text) return #text * 6 end }
function t(key) return key end
function getRouteLayer() end
function isMeasuringTool() return false end
function resetZoomPreviewState() end
local function rotate(projection, mode)
    setMapViewHard({ projection = projection, center_mode = mode, range_km = 1000,
        polar_rot = 0, eq_rot = -179, persp_lat = 10, persp_lon = 20 })
    held = true
    assert(onMouseDown(nil, 505, 335, MB_LEFT) and is_rotating and not is_dragging)
    held = false
    static_map_refresh_state.worker = true
    assert(onMouseMove(nil, 555, 355, MB_LEFT))
    assert(onMouseMove(nil, 605, 385, MB_LEFT))
    local a, b = getMapParams()
    assert(a == rotate_start_lat and b == rotate_start_lon)
    static_map_refresh_state.worker = nil
    if mode ~= "polar" then updateRotationDrag(false) end -- polar flushes on release
    assert(onMouseUp(nil, 605, 385, MB_LEFT) and not is_rotating)
    assert(map_view.pan_x == 0 and map_view.pan_y == 0)
    local lat, lon = getMapParams()
    local a, b = getViewCenterGeo()
    assert(near(lat, a) and near(normalizeLongitude180(lon - b), 0))
    return lat, lon
end
local lat, lon = rotate("perspective", "start")
assert(lat < 10 and lon < 20)
lat, lon = rotate("gnomonic", "equatorial")
assert(lat == 0 and lon > 170 and lon < 180)
lat, lon = rotate("gnomonic", "polar")
assert(lat == 90 and lon == 324)
lat, lon = rotate("gnomonic", "start")
assert(lat < 10 and lon < 20, "Shift-drag starts at the route origin")
centerMapOnAircraft()
lat, lon = getMapParams()
assert(lat == 10 and lon == 20, "aircraft centering must restore the route tangent point")
lat, lon = getViewCenterGeo()
assert(near(lat, 55.5) and near(lon, 37.5), "aircraft must be at the viewport centre")
resetPan()
assert(onMouseDown(nil, 505, 335, MB_LEFT) and is_dragging and not is_rotating)
assert(onMouseUp(nil, 505, 335, MB_LEFT) and not is_dragging)

-- A loaded NVU initial position takes precedence over waypoint 1. Moving the
-- aircraft (or panning to it) must leave the chart fixed.
nvu_navplan = { init_pos = { 52, 13 }, Legs = { { startLat = 49, startLon = 11 } } }
updateRouteProjection()
resetPan()
lat, lon = getProjectionReference("gnomonic", "start", map_view, 61, 43)
assert(lat == 52 and lon == 13)
setMapPan(220, -410)
lat0, lon0 = getViewCenterGeo()
setMapProjection("grid", "start")
lat1, lon1 = getViewCenterGeo()
assert(near(lat1, lat0) and near(lon1, lon0), "turning the grid must preserve the viewport centre")
assert(map_view.grid_rot > 15 and map_view.grid_rot < 25)
local function checkMeridian(meridian)
    local a, b, scale, cx, cy = getMapParams()
    local x1, y1 = geoToMap(a, b, 45, meridian, cx, cy, scale)
    local x2, y2 = geoToMap(a, b, 65, meridian, cx, cy, scale)
    assert(near(x1, x2) and y2 > y1, "reference meridian must point straight up")
    local u, v = getReverseProjectionFunc("grid")(a, b, x2, y2, cx, cy, scale)
    assert(near(u, 65) and near(v, meridian))
end
checkMeridian(13)
-- A close-range click must not collapse to the tangent point. Also exercise a
-- reference meridian across the date line in the southern hemisphere.
local angle = projections.gridRotationDeg(-54, 179, -160)
local x, y = projections.geoToGrid(-54, 179, -54.001, 179.002, 402, 320, 1000, angle)
local u, v = projections.gridToGeo(-54, 179, x, y, 402, 320, 1000, angle)
assert(near(u, -54.001) and near(v, 179.002))
local x1, y1 = projections.geoToGrid(-54, 179, -65, -160, 402, 320, 1, angle)
local x2, y2 = projections.geoToGrid(-54, 179, -45, -160, 402, 320, 1, angle)
assert(near(x1, x2) and y2 > y1)
nvu_navplan.init_pos[2] = 50
updateRouteProjection()
assert(map_view.grid_rot < 0)
checkMeridian(50)
centerMapOnAircraft()
checkMeridian(50)
setMapProjection("gnomonic", "start")
assert(map_view.grid_rot == 0)
resetPan()
lat, lon = getViewCenterGeo()
assert(lat == 52 and lon == 50)
nvu_navplan.init_pos = { nil, 10 }
lat, lon = getMapRouteOrigin()
assert(lat == 49 and lon == 11, "do not mix partial coordinate pairs")
nvu_navplan.Legs = {}
normal_fpln.initPosLat, normal_fpln.initPosLon = 0, 0
lat, lon = getMapRouteOrigin()
assert(lat == 0 and lon == 0)
normal_fpln = { waypoints = {} }
updateRouteProjection()
lat, lon = getMapParams()
assert(lat == 55.5 and lon == 37.5)
setMapProjection("grid", "start")
assert(map_view.grid_rot == 0, "no reference meridian means true north")

-- Click both real grid buttons, including the text side of each hit target.
local function clickGrid(ref)
    local x, y = getProjectionWidgetRect(getMapViewportRect())
    for i, choice in ipairs(proj_widget.choices) do
        if choice.grid_ref == ref then
            local r = proj_widget.state.rects[i]
            assert(onMouseDown(nil, x + r.x + r.w - 3, y + r.y + r.h / 2, MB_LEFT))
        end
    end
    assert(map_view.projection == "grid" and map_view.grid_ref == ref)
    for _, choice in ipairs(proj_widget.choices) do
        assert(isProjectionChoiceActive(choice) == (choice.grid_ref == ref))
    end
end

nvu_navplan = { init_pos = { 52, 13 }, Legs = { { endLat = 50, endLon = 30 }, { endLat = 57, endLon = 62 } } }
normal_fpln.waypoints = { { lat = 52, lon = 14 }, { lat = 54, lon = 49 } }
updateRouteProjection()
setMapPan(170, -285)
lat0, lon0 = getViewCenterGeo()
ac_lat, ac_lon = 56, 38
clickGrid("arr")
assert(map_view.start_lat == 55.5 and map_view.start_lon == 37.5, "switching must keep the original chart")
checkMeridian(62)
lat, lon = getMapReferenceMeridian(map_view)
assert(lat == 57 and lon == 62)
lat, lon = getViewCenterGeo()
assert(near(lat0, lat) and near(lon0, lon))
reset()
nvu_navplan.init_pos[2] = 15
updateRouteProjection()
assert(#calls == 0, "inactive meridian change must not rotate the chart")
nvu_navplan.Legs[2].endLon = 65
updateRouteProjection()
assert(#calls == 1 and calls[1].name == "hard")
checkMeridian(65)
lat, lon = getViewCenterGeo()
assert(near(lat0, lat) and near(lon0, lon))
clickGrid("dep")
checkMeridian(15)
lat, lon = getViewCenterGeo()
assert(near(lat0, lat) and near(lon0, lon))
clickGrid("arr")
centerMapOnAircraft()
assert(map_view.start_lat == ac_lat and map_view.start_lon == ac_lon)
checkMeridian(65)
nvu_navplan.Legs[2].endLat = nil
updateRouteProjection()
lat, lon = getMapReferenceMeridian(map_view)
assert(lat == 54 and lon == 49, "partial NVU endpoint must use the final waypoint pair")
checkMeridian(49)
normal_fpln.waypoints = {}
updateRouteProjection()
assert(map_view.grid_rot == 0 and not getMapReferenceMeridian(map_view))
setMapProjection("grid", "start")
checkMeridian(15)

-- A great circle leaving the endpoint along its magnetic north must project
-- vertically even when the endpoint is well away from the chart centre.
local geo = dofile("plugins/sasl/data/modules/Custom Module/gis/geodesic.lua")
local function checkMagnetic(lat, lon, variation)
    local a, b, scale, cx, cy = getMapParams()
    local north, east = geo.destinationPoint(lat, lon, variation, 300)
    local x1, y1 = geoToMap(a, b, lat, lon, cx, cy, scale)
    local x2, y2 = geoToMap(a, b, north, east, cx, cy, scale)
    assert(near(x1, x2) and y2 > y1, "magnetic north must point straight up")
end
nvu_navplan.magvar_departure = 12.18
nvu_navplan.magvar_arrival = -7.5
nvu_navplan.Legs[2].endLat = 57
setMapPan(170, -285)
lat0, lon0 = getViewCenterGeo()
updateRouteProjection()
checkMagnetic(52, 15, 12.18)
clickGrid("arr")
checkMagnetic(57, 65, -7.5)
lat, lon = getViewCenterGeo()
assert(near(lat0, lat) and near(lon0, lon))
fallback_variation = 8
nvu_navplan.magvar_arrival = 0
updateRouteProjection()
checkMagnetic(57, 65, 0)
nvu_navplan.magvar_arrival = nil
updateRouteProjection()
checkMagnetic(57, 65, 8)

print("test_view_setters: OK")
