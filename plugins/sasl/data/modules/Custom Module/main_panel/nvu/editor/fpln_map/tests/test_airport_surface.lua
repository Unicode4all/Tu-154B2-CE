-- Run with LuaJIT from the aircraft root.
local base = "plugins/sasl/data/modules/Custom Module/main_panel/nvu/"
airport_surface_async = dofile(base .. "editor/editor_tab_fpln_map_airport_surface.lua")
airport_surface_state = airport_surface_async.create_query_state()
airport_surface_query_state, airport_surface_rebuild_state = {}, {}
airport_surface_screen_cache = { airports = {}, visible_order = {} }
airport_surface_layers = { { id = "airport_surfaces", enabled = true } }
map_view = { range_km = 10, projection = "mercator" }
AIRPORT_SURFACE_MAX_RANGE_KM, AIRPORT_SURFACE_SEARCH_RADIUS_KM = 35, 80
AIRPORT_SURFACE_VIEW_MARGIN_PX, AIRPORT_SURFACE_MAX_VISIBLE = 32, 1
AIRPORT_SURFACE_QUERY_BATCH_SIZE = 1
AIRPORT_SURFACE_QUERY_BUDGET_SEC, AIRPORT_SURFACE_REBUILD_BUDGET_SEC = 1, 1
AIRPORT_SURFACE_HOLD_LINE_MAX_RANGE_KM, AIRPORT_SURFACE_TAXI_MAX_RANGE_KM = 30, 15
local function noop() end
clearInfoSelection, invalidateMapCaches, bumpLayerGen = noop, noop, noop
logError = error
function getMapViewportRect() return 0, 0, 400, 200 end
function getStaticCanvasParams() return 100, 100, 600, 400 end
function getMapCenterRefreshThresholdDeg() return 0.01 end
function getMapRangeRefreshThresholdKm() return 0.1 end
function buildStaticMapProjectionKey() return "mercator" end
function isActiveCoroutineThread(worker) return worker and coroutine.status(worker) ~= "dead" end
function buildMapRenderContext()
    return { center_lat = 0, center_lon = 0, map_center_x = 300, map_center_y = 200,
        eff_center_x = 0, eff_center_y = 200, scale = 10 }
end
function geoToMapMercator(_, _, lat, lon, x, y, scale) return x + lon * scale, y + lat * scale end
function getReverseProjectionFunc()
    return function(_, _, x, y, cx, cy, scale) return (y - cy) / scale, (x - cx) / scale end
end
geodesic = { haversineDistance = function() return 23 end }
local wanted, pumps, queries = {}, 0, 0
local function airport(id, lat, lon)
    return { icao = id, lat = lat, lon = lon, version = 0, pavements = {}, runways = {} }
end
local ready = airport("EDGE", 0, 49)
airport_geometry = {
    getAirportCandidates = function(_, _, _, limit)
        queries = queries + 1
        assert(not limit, "limit must apply after viewport filtering")
        return { airport("MARGIN", 15, 30), airport("EDGE", 0, 49), airport("OTHER", 0, 50) }, "ok"
    end,
    setSurfaceAirports = function(order) wanted = order end,
    getAirportGeometry = function(id)
        if pumps >= 2 and id == "EDGE" then return ready, "ok" end
        return nil, "pending"
    end,
    pumpAirportGeometryJobs = function() pumps = pumps + 1 end,
}
dofile(base .. "editor/fpln_map/surface.lua")
local function update() updateAirportSurfaceAsyncState(0, 0, 400, 200, 0, 0) end
update()
assert(#wanted == 1 and wanted[1] == "EDGE")
assert(airport_surface_screen_cache.airports.EDGE.airport ~= ready)
update()
assert(airport_surface_screen_cache.airports.EDGE.airport == ready and queries == 1)
map_view.range_km = 100
update()
assert(#wanted == 0 and pumps == 2 and queries == 1)
print("Airport surface viewport, deferred publication and zoom cancellation passed")
