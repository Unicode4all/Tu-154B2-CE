-- Offline checks for the aircraft symbol's screen heading in every projection: it must point
-- along the projected flight direction, including across the antimeridian and near the poles.
-- Run from the aircraft root: luajit "plugins/sasl/.../fpln_map/tests/test_aircraft_heading.lua"

local CM = "plugins/sasl/data/modules/Custom Module/"
projections = dofile(CM .. "gis/projections.lua")
geodesic = dofile(CM .. "gis/geodesic.lua")
EARTH_RADIUS_KM = 6371
geoToMapMercator = projections.geoToMercator
map_view = { projection = "gnomonic", center_mode = "start", range_km = 500, grid_rot = 0,
    persp_lat = 0, persp_lon = 0, persp_alt_km = 5000 }

dofile(CM .. "main_panel/nvu/editor/fpln_map/projection.lua")

local CX, CY, SCALE = 400, 300, 0.5

local function angleDiff(a, b)
    return math.abs((a - b + 180) % 360 - 180)
end

-- Reference: direction of a 1 m step along the heading, through the same projection.
local function projectedHeading(clat, clon, lat, lon, hdg)
    local x0, y0 = geoToMap(clat, clon, lat, lon, CX, CY, SCALE)
    local lat1, lon1 = geodesic.destinationPoint(lat, lon, hdg, 0.001)
    local x1, y1 = geoToMap(clat, clon, lat1, lon1, CX, CY, SCALE)
    if not (x0 and x1) then return nil end
    return math.deg(math.atan2(x1 - x0, y1 - y0)) % 360
end

local function setView(proj, mode, extra)
    map_view.projection, map_view.center_mode = proj, mode
    for k, v in pairs(extra or {}) do map_view[k] = v end
end

local views = {
    { "polar", "gnomonic", "polar", function() return 90, 40 end },
    { "equatorial", "gnomonic", "equatorial", function() return 0, 30 end },
    { "start", "gnomonic", "start", function(lat, lon) return lat, lon end },
    { "grid", "grid", "start", function(lat, lon) return lat, lon end, { grid_rot = 17 } },
    { "perspective", "perspective", "start", function() return 0, 0 end,
        { persp_lat = 50, persp_lon = 20, persp_alt_km = 20000 } },
}

for _, v in ipairs(views) do
    setView(v[2], v[3], v[5])
    for lat = -84, 89, 7 do
        for lon = -179.9995, 180, 13 do
            local clat, clon = v[4](lat, lon)
            for hdg = 0, 359, 30 do
                local exp = projectedHeading(clat, clon, lat, lon, hdg)
                if exp then
                    local got = getAircraftScreenHeading(lat, lon, hdg, clat, clon, CX, CY, SCALE)
                    assert(angleDiff(got, exp) < 0.5, string.format("%s lat=%.1f lon=%.4f hdg=%d: got %.2f, want %.2f",
                        v[1], lat, lon, hdg, got, exp))
                end
            end
        end
    end
end

-- Polar: a northbound aircraft points at the pole.
setView("gnomonic", "polar")
local pole_x, pole_y = geoToMap(90, 40, 90, 0, CX, CY, SCALE)
local ac_x, ac_y = geoToMap(90, 40, 60, 100, CX, CY, SCALE)
local to_pole = math.deg(math.atan2(pole_x - ac_x, pole_y - ac_y)) % 360
assert(angleDiff(getAircraftScreenHeading(60, 100, 0, 90, 40, CX, CY, SCALE), to_pole) < 0.01,
    "polar: northbound symbol must point at the pole")

-- Mercator is conformal and north-up: screen heading is true heading everywhere, including
-- on the antimeridian (tangent samples wrap to the far edge) and above the 85.05° clamp.
setView("mercator", "equatorial")
for _, c in ipairs({ { 10, 179.9999, 90 }, { 10, -179.9999, 270 }, { 88, 37, 0 }, { -88, 37, 45 },
    { 55, 37, 64 } }) do
    local got = getAircraftScreenHeading(c[1], c[2], c[3], 0, 0, CX, CY, SCALE)
    assert(angleDiff(got, c[3]) < 1e-9, string.format("mercator lat=%g lon=%g hdg=%g: got %.2f", c[1], c[2], c[3], got))
end

-- The compass follows the point under the centre, even when panned away from
-- the projection reference. Check both needles against independent 1 m steps.
dofile(CM .. "main_panel/nvu/editor/fpln_map/view.lua")
local variation, sample_lat, sample_lon
function getMagVarEast(lat, lon)
    sample_lat, sample_lon = lat, lon
    return variation
end
map_view.polar_rot, map_view.eq_rot = 40, 30
map_view.start_lat, map_view.start_lon = 54, 15
for _, v in ipairs({
    { "mercator", "equatorial" }, { "gnomonic", "equatorial" }, { "gnomonic", "polar" },
    { "gnomonic", "start" }, { "perspective", "start" },
    { "grid", "start", 17 }, { "grid", "start", -23 },
}) do
    setView(v[1], v[2], { grid_rot = v[3] or 0 })
    local clat, clon = getProjectionReference(v[1], v[2], map_view)
    local project = getProjectionFunc(v[1])
    local lat, lon = 56, 48
    local x, y = project(clat, clon, lat, lon, 0, 0, 1)
    map_view.pan_x, map_view.pan_y = -x, -y
    for _, var in ipairs({ -13, 0, 11 }) do
        variation = var
        local tn, mn = getMapNorthHeadings(clat, clon)
        assert(math.abs(sample_lat - lat) < 1e-6 and angleDiff(sample_lon, lon) < 1e-6)
        local function expected(hdg)
            if v[1] == "mercator" then return hdg end
            return projectedHeading(clat, clon, lat, lon, hdg)
        end
        assert(angleDiff(tn, expected(0)) < 0.01 and angleDiff(mn, expected(var)) < 0.01,
            v[1] .. " " .. v[2] .. ": incorrect compass headings")
    end
end
setView("gnomonic", "polar")
map_view.pan_x, map_view.pan_y = 0, 0
local tn, mn = getMapNorthHeadings(90, 40)
assert(angleDiff(tn, 0) < 0.01 and angleDiff(mn, variation) < 0.01, "pole reference meridian")
setView("perspective", "start")
map_view.pan_x = 20000
tn, mn = getMapNorthHeadings(map_view.persp_lat, map_view.persp_lon)
assert(sample_lat == map_view.persp_lat and sample_lon == map_view.persp_lon, "off-globe reference")

print("test_aircraft_heading: OK")
