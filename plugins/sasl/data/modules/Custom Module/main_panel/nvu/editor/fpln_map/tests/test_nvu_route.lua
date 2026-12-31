-- Run with LuaJIT from the aircraft root. Exercise the real map cache, projections
-- and renderer, capturing the labels and lines sent to SASL.
local root = "plugins/sasl/data/modules/Custom Module/"
local map = root .. "main_panel/nvu/editor/fpln_map/"
function request(path) return dofile(root .. path) end
function registerMapLayer() end
local function noop() end
local labels, strokes
local function recordLine(_, _, _, _, width, color)
    if width == NVU_ROUTE_LINE_WIDTH then strokes[color] = true end
end
sasl = { getMagneticVariation = function() return -12.18 end, gl = {
    drawCircle = noop, drawWideLine = recordLine, drawPolyLine = noop, drawLine = noop,
    drawWideBezierLineQAdaptive = noop, drawFrame = noop, drawRectangle = noop,
    saveInternalLineState = noop, setInternalLineWidth = noop, restoreInternalLineState = noop,
    measureText = function(_, text) return #text * 6 end,
    drawText = function(_, _, _, text) labels[text] = true end,
    drawRotatedText = function(_, _, _, _, _, _, text) labels[text] = true end,
} }
NAV_AIRPORT, NAV_VOR, NAV_NDB, NAV_FIX = 1, 2, 3, 4
TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER, TEXT_ALIGN_RIGHT = 0, 1, 2
gis = { EARTH_RADIUS_KM = 6371 }
request("nav_funcs.lua")
projections, geodesic = request("gis/projections.lua"), request("gis/geodesic.lua")
geoToMapMercator = projections.geoToMercator
subdivideGreatCircle, getArcSegments = geodesic.subdivideGreatCircle, geodesic.getArcSegments
local funcs = request("gis/map_funcs.lua")
subdividePoints, pointDistance = funcs.subdividePoints, funcs.pointDistance
isValidPoint, calcNVUConvergenceE = funcs.isValidPoint, funcs.calcNVUConvergenceE
computeNVULegEndpoint, computeNVULegEndpoint_XNVU = funcs.computeNVULegEndpoint, funcs.computeNVULegEndpoint_XNVU
getMagVarEast = funcs.getMagVarEast
dofile(map .. "config.lua")
dofile(map .. "helpers.lua")
dofile(map .. "view.lua")
dofile(map .. "projection.lua")
dofile(map .. "routes.lua")

-- UUEE to UWUU, with the change at NAMER.
local legs = {
    { NAME="UUEE-KOGOM", S=140.2, DTK=76.04, endLat=55.9925, endLon=39.6678 },
    { NAME="KOGOM-EKPIR", S=8.6, DTK=47.99, endLat=56.0286, endLon=39.7897 },
    { NAME="EKPIR-INKEB", S=302.1, DTK=72.06, endLat=56.1128, endLon=44.6556 },
    { NAME="INKEB-NAMER", S=115.7, DTK=73.76, endLat=56.0633, endLon=46.5181, prefix_sigma=6.01 },
    { NAME="NAMER-GEMKI", S=329.5, DTK=68.54, endLat=56.0389, endLon=51.8256, suffix_sigma=7.73, OZMPU_p=82.20 },
    { NAME="GEMKI-NATBI", S=49.2, DTK=62.12, endLat=56.0653, endLon=52.6164 },
    { NAME="NATBI-OGMEL", S=155.7, DTK=103.50, endLat=55.1822, endLon=54.5417 },
    { NAME="OGMEL-UWUU", S=109.4, DTK=102.43, endLat=54.5584, endLon=55.8635 },
}
nvu_navplan = { Legs=legs, init_pos={55.971478,37.415184}, vilka=13.66, magvar_departure=12.18, magvar_arrival=13.80 }
nvu_route_screen_cache = {}
map_view = { range_km=250, grid_rot=15, persp_lat=56, persp_lon=46, persp_alt_km=5000 }
function getProjectionParams()
    return 56, 46, 2, 1300, 500, nil, nil, nil, nil, getProjectionFunc(map_view.projection)
end
local function draw(proj)
    map_view.projection = proj
    labels, strokes = {}, {}
    updateNVURouteCache(legs, 56, 46, 1300, 500, 2)
    renderNVURouteCache(0, 0, {}, proj, 0, 0, 2600, 1000)
    return nvu_route_screen_cache.legs
end
for _, proj in ipairs({"gnomonic", "grid", "mercator", "perspective"}) do
    local cache = draw(proj)
    assert(nvu_route_screen_cache.transition.leg == 4 and labels["Вилка +13.66°"])
    assert(labels["ОЗМПУв 073.8°"] and labels["ОЗМПУп 082.2°"], proj)
    assert(not cache[4].arrival and cache[5].arrival and cache[8].arrival)
    assert(cache[4].end_px == cache[5].start_px and cache[4].end_py == cache[5].start_py)
    assert(math.abs(cache[6].dtk - 75.78) < 0.001 and legs[5].DTK == 68.54)
    assert(cache[4].convergence == 6.01 and cache[5].convergence == -7.73)
    assert(math.abs(cache[5].true_track - 88.27) < 0.001 and nvu_route_screen_cache.end_sigma == 0)
end
getRouteLayer("nvu_construction").enabled = true
draw("gnomonic")
assert(strokes[NVU_ROUTE_COLOR] and strokes[NVU_LABEL_COLOR])
assert(labels["MagVar 13.8°"] and labels["Conv -7.73°"] and labels["σ=-7.7°"])
getRouteLayer("nvu_construction").enabled = false

local en = request("i18n/lang/en.lua")
function t(id) return assert(en[id], id) end
draw("gnomonic")
assert(labels["OZMPUv 073.8°"] and labels["OZMPUp 082.2°"] and labels["Fork +13.66°"])
legs[4].DTK, legs[6].DTK = 200, 200
draw("gnomonic")
assert(not nvu_route_screen_cache.transition and not labels["Fork +13.66°"] and labels["OZMPUv 068.5°"])
legs[4].DTK, legs[6].DTK = 73.76, 62.12
t = nil

local function key() return buildNVURouteKey(legs, nvu_navplan.init_pos) end
local original = key()
legs[5].OZMPU_p = 82.4
assert(key() ~= original and draw("grid")[5].dtk == 82.4)
legs[5].OZMPU_p = nil
nvu_navplan.vilka = -70
assert(draw("grid")[5].dtk == 358.54 and labels["Вилка -70.00°"])
local negative = key()
nvu_navplan.vilka = 0
assert(key() ~= negative and not draw("grid")[5].arrival)
assert(labels["ОЗМПУв 068.5°"] and not nvu_route_screen_cache.transition)

-- A clipped departure must leave the visible arrival indexed to the original plan.
local project = geoToMap
function geoToMap(a, b, lat, lon, ...)
    if lon >= 46 then return project(a, b, lat, lon, ...) end
end
nvu_navplan.vilka = 13.66
local visible = draw("gnomonic")
assert(visible[1].index == 5 and labels["ОЗМПУп 082.2°"] and labels["Вилка +13.66°"])
geoToMap = project

-- Legacy S/Z plans must give the same geographic endpoint on either reference.
for _, leg in ipairs(legs) do leg.endLat, leg.endLon = nil, nil end
legs[6].Z = -2
for _, mode in ipairs({"std", "xnvu"}) do
    nvu_navplan.calcMode, nvu_navplan.vilka = mode, 0
    local before = draw("grid")[8]
    nvu_navplan.vilka = 13.66
    local after = draw("grid")[8]
    assert(after.arrival and after.end_lat == before.end_lat and after.end_lon == before.end_lon)
end
print("test_nvu_route: OK")
