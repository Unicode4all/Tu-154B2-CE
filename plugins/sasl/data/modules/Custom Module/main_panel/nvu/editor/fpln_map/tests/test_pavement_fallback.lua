-- Run with LuaJIT from the aircraft root. Uses the real apt.dat index, with
-- temporary scenery files and a private geometry cache.
local modules = "plugins/sasl/data/modules/"
local custom = modules .. "Custom Module/"
package.path = modules .. "3rd-modules/?.lua;" .. package.path
local primary, stock, cache = os.tmpname(), os.tmpname(), os.tmpname()
local function write(path, data)
    local f = assert(io.open(path, "wb"))
    assert(f:write(data))
    f:close()
end
local runway = "100 45 1 0 0 1 0 0 09 50 10 0 0 0 0 0 0 27 50 10.02 0 0 0 0 0 0\n"
local reversed = "100 60 2 0 0 1 0 0 27 50 10.02 0 0 0 0 0 0 09 50 10 0 0 0 0 0 0\n"
local apron = "110 2 0.25 0 Base\n111 50 10\n111 50.01 10\n113 50 10.01\n"
write(primary, "1 0 0 0 MISS Custom\n" .. runway .. "1300 50 10 90 gate jets Local\n" ..
    "1 0 0 0 FULL Custom\n" .. runway .. apron:gsub("Base", "Own") ..
    "1 0 0 0 AWAY Custom\n" .. runway)
write(stock, "1 0 0 0 MISS Stock\n" .. reversed .. apron ..
    "130 Boundary\n111 52 11\n111 52 12\n113 53 12\n1300 50 10 90 gate jets Other\n" ..
    "1 0 0 0 FULL Stock\n" .. runway .. apron ..
    "1 0 0 0 AWAY Stock\n" .. runway:gsub(" 50 ", " 55 ") .. apron ..
    "1 0 0 0 ONLY Stock\n" .. runway .. apron)

sasl = { logInfo = function() end, logWarning = print, getAircraftPath = function() return "." end }
NAV_NOT_FOUND = -1
function findNavAid() return NAV_NOT_FOUND end
-- Exercise the outline-only path even on machines without GEOS.
package.loaded.t154_gis_native = { init = function() return false end }
function request(path)
    if path == "gis/scenery_paths.lua" then
        return { getAptDatPaths = function() return { primary, stock } end,
            getGlobalAptDatPath = function() return stock end }
    elseif path == "gis/init.lua" then
        return { isCacheLoaded = function() return false end,
            geodesic = dofile(custom .. "gis/geodesic.lua"),
            computeBoundingBox = dofile(custom .. "gis/geojson.lua").computeBoundingBox }
    elseif path == "main_panel/nvu/airport_geo_cache.lua" then
        local store = dofile(custom .. path)
        local open = store.open
        store.open = function(_, ...) return open(cache, ...) end
        return store
    end
    return dofile(custom .. path)
end

local geometry = request("main_panel/nvu/airport_geometry.lua")
local function check()
    geometry.setSurfaceAirports({ "MISS", "FULL", "AWAY", "ONLY" })
    local deadline = os.clock() + 5
    repeat
        geometry.pumpAirportGeometryJobs(0.001)
        assert(os.clock() < deadline, "airport load stalled")
    until not geometry.hasPendingJobs()
    local a = assert(geometry.getAirportGeometry("MISS"))
    assert(a.name == "Custom" and #a.runways == 1 and a.runways[1].width_m == 45)
    assert(#a.parking_stands == 1 and a.parking_stands[1].name == "Local")
    assert(#a.pavements == 1 and #a.pavements[1].outline_rings == 1)
    assert(a.bbox.max_lat == 50.01, "stock boundary leaked into airport")
    local full = geometry.getAirportGeometry("FULL")
    assert(#full.pavements == 1 and full.pavements[1].description == "Own")
    assert(#geometry.getAirportGeometry("AWAY").pavements == 0, "unrelated layout imported")
    assert(#geometry.getAirportGeometry("ONLY").pavements == 1)
    geometry.invalidateAirportGeometryCache()
end
local ok, err = pcall(function() check() check() end)
geometry.invalidateAirportGeometryCache()
for _, path in ipairs({ primary, stock, cache }) do os.remove(path) end
assert(ok, err)
print("Airport pavement fallback and cache passed")
