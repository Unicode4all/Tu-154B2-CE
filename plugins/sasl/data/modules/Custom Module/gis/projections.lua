-- gis/projections.lua: Map projection functions
-- Provides forward and reverse projection transformations for geographic coordinates

local M = {}

-- Earth radius in km (used for all projections)
M.EARTH_RADIUS_KM = 6371.0

--------------------------------------------------------------------------------
-- Gnomonic Projection
--------------------------------------------------------------------------------
-- Great circles appear as straight lines in this projection.
-- Useful for aviation route planning where orthodromic routes are preferred.

-- Maximum angular distance from projection center (in degrees)
-- Points beyond this distance will not be projected.
-- 70° matches the polar mode limit (MIN_LAT = 20° means 90° - 20° = 70° from pole)
M.GNOMONIC_MAX_ANGULAR_DIST = 70

--- Convert lat/lon to map coordinates using gnomonic projection
--- @param ref_lat number
--- @param ref_lon number
--- @param target_lat number
--- @param target_lon number
--- @param center_x number
--- @param center_y number
--- @param scale number
function M.geoToGnomonic(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale)
    local lat0 = math.rad(ref_lat)
    local lon0 = math.rad(ref_lon)
    local lat = math.rad(target_lat)
    local lon = math.rad(target_lon)

    local dlon = lon - lon0

    -- Angular distance from center (cos of great circle distance)
    local cos_c = math.sin(lat0) * math.sin(lat) + math.cos(lat0) * math.cos(lat) * math.cos(dlon)

    -- Gnomonic projection only works for points in front of the projection plane
    -- Points beyond ~90° from center cannot be projected (cos_c <= 0)
    -- Use small positive threshold to avoid numerical issues near the limit
    if cos_c <= 0.001 then
        return nil, nil
    end

    -- Gnomonic projection formulas
    local x = math.cos(lat) * math.sin(dlon) / cos_c
    local y = (math.cos(lat0) * math.sin(lat) - math.sin(lat0) * math.cos(lat) * math.cos(dlon)) / cos_c

    -- Convert from radians to km
    local x_km = x * M.EARTH_RADIUS_KM
    local y_km = y * M.EARTH_RADIUS_KM

    -- Map to screen coordinates (x = east, y = north)
    local px = center_x + x_km * scale
    local py = center_y + y_km * scale

    return px, py
end

--- Reverse gnomonic projection: convert screen coordinates to lat/lon
--- @param ref_lat number
--- @param ref_lon number
--- @param px number
--- @param py number
--- @param center_x number
--- @param center_y number
--- @param scale number
function M.gnomonicToGeo(ref_lat, ref_lon, px, py, center_x, center_y, scale)
    -- Convert screen coords to km offset from center
    local x_km = (px - center_x) / scale
    local y_km = (py - center_y) / scale

    -- Convert to radians on unit sphere
    local x = x_km / M.EARTH_RADIUS_KM
    local y = y_km / M.EARTH_RADIUS_KM

    -- Reference point in radians
    local lat0 = math.rad(ref_lat)
    local lon0 = math.rad(ref_lon)

    -- Distance from center on projection plane
    local rho = math.sqrt(x * x + y * y)

    if rho < 1e-12 then
        -- At center point
        return ref_lat, ref_lon
    end

    -- Angular distance from center
    local c = math.atan(rho)
    local sin_c = math.sin(c)
    local cos_c = math.cos(c)

    -- Reverse gnomonic formulas
    local lat = math.asin(cos_c * math.sin(lat0) + (y * sin_c * math.cos(lat0)) / rho)
    local lon = lon0 + math.atan2(x * sin_c, rho * math.cos(lat0) * cos_c - y * math.sin(lat0) * sin_c)

    -- Convert to degrees
    local lat_deg = math.deg(lat)
    local lon_deg = math.deg(lon)

    -- Normalize longitude to [-180, 180]
    while lon_deg > 180 do lon_deg = lon_deg - 360 end
    while lon_deg < -180 do lon_deg = lon_deg + 360 end

    return lat_deg, lon_deg
end

--------------------------------------------------------------------------------
-- Mercator Projection
--------------------------------------------------------------------------------
-- Preserves angles but distorts distances; great circles appear curved.
-- Standard for nautical charts and web maps.

--- Convert lat/lon to map coordinates using Mercator projection
--- @param ref_lat number
--- @param ref_lon number
--- @param target_lat number
--- @param target_lon number
--- @param center_x number
--- @param center_y number
--- @param scale number
function M.geoToMercator(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale)
    -- Clamp latitude to avoid infinity (Mercator limit ~85.05 degrees)
    local MAX_LAT = 85.05
    -- Maximum longitude difference: 180 ensures no repetition (full world shown once)
    local MAX_LON_DIFF = 180

    local clamped_lat = math.max(-MAX_LAT, math.min(MAX_LAT, target_lat))

    -- Calculate longitude difference
    local lon_diff = target_lon - ref_lon

    -- Normalize to [-180, 180] for proper handling of any center longitude.
    -- This ensures points "wrap around" correctly when the map center is not at 0°.
    -- For example, with center at 100°E, a point at -170°W should appear
    -- as lon_diff = 90° (not -270°), since that's the shorter angular distance.
    if lon_diff > 180 then lon_diff = lon_diff - 360 end
    if lon_diff < -180 then lon_diff = lon_diff + 360 end

    -- Reject points beyond horizontal limit to prevent repetition.
    -- After normalization, lon_diff is always in [-180, 180], so this check
    -- only rejects points exactly at the antimeridian seam (very rare).
    if math.abs(lon_diff) > MAX_LON_DIFF then
        return nil, nil
    end

    local lat = math.rad(clamped_lat)
    local lat0 = math.rad(math.max(-MAX_LAT, math.min(MAX_LAT, ref_lat)))

    -- Standard Mercator: x = lon_diff, y = ln(tan(pi/4 + lat/2))
    local x = math.rad(lon_diff)
    local y = math.log(math.tan(math.pi / 4 + lat / 2)) - math.log(math.tan(math.pi / 4 + lat0 / 2))

    -- Convert to km
    local x_km = x * M.EARTH_RADIUS_KM
    local y_km = y * M.EARTH_RADIUS_KM

    local px = center_x + x_km * scale
    local py = center_y + y_km * scale

    return px, py
end

--- Reverse Mercator projection: convert screen coordinates to lat/lon
--- @param ref_lat number
--- @param ref_lon number
--- @param px number
--- @param py number
--- @param center_x number
--- @param center_y number
--- @param scale number
function M.mercatorToGeo(ref_lat, ref_lon, px, py, center_x, center_y, scale)
    local MAX_LAT = 85.05

    -- Convert screen coords to km offset from center
    local x_km = (px - center_x) / scale
    local y_km = (py - center_y) / scale

    -- Convert km to radians
    local x = x_km / M.EARTH_RADIUS_KM
    local y = y_km / M.EARTH_RADIUS_KM

    -- Reference latitude in radians (clamped)
    local lat0 = math.rad(math.max(-MAX_LAT, math.min(MAX_LAT, ref_lat)))

    -- Reverse Mercator: lat = 2 * atan(exp(y + log(tan(pi/4 + lat0/2)))) - pi/2
    local y_merc = y + math.log(math.tan(math.pi / 4 + lat0 / 2))
    local lat = 2 * math.atan(math.exp(y_merc)) - math.pi / 2

    -- Longitude is simply ref_lon + x (in radians)
    local lon = math.rad(ref_lon) + x

    -- Convert to degrees
    local lat_deg = math.deg(lat)
    local lon_deg = math.deg(lon)

    -- Normalize longitude to [-180, 180]
    while lon_deg > 180 do lon_deg = lon_deg - 360 end
    while lon_deg < -180 do lon_deg = lon_deg + 360 end

    -- Clamp latitude
    lat_deg = math.max(-MAX_LAT, math.min(MAX_LAT, lat_deg))

    return lat_deg, lon_deg
end

--------------------------------------------------------------------------------
-- General Perspective (Vertical Perspective) Projection
--------------------------------------------------------------------------------
-- Simulates viewing the Earth from a specific altitude above the surface.
-- At altitude → ∞: becomes orthographic projection
-- At altitude → 0: approaches gnomonic projection
-- Useful for realistic "satellite view" visualization.

--- Convert lat/lon to map coordinates using general perspective projection
--- @param ref_lat number
--- @param ref_lon number
--- @param target_lat number
--- @param target_lon number
--- @param center_x number
--- @param center_y number
--- @param scale number
--- @param altitude_km number
function M.geoToPerspective(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale, altitude_km)
    altitude_km = altitude_km or 35786 -- geostationary orbit default

    local lat0 = math.rad(ref_lat)
    local lon0 = math.rad(ref_lon)
    local lat = math.rad(target_lat)
    local lon = math.rad(target_lon)

    local dlon = lon - lon0

    -- P = viewing distance from Earth center in Earth radii
    local P = 1 + altitude_km / M.EARTH_RADIUS_KM

    -- Angular distance from center (cosine of great circle distance)
    local cos_c = math.sin(lat0) * math.sin(lat) + math.cos(lat0) * math.cos(lat) * math.cos(dlon)

    -- Point is visible only if cos_c >= 1/P (on the visible hemisphere from viewing point)
    -- For P = 1 (surface), this means cos_c >= 1, i.e., only the center point
    -- For P → ∞ (orthographic), this means cos_c >= 0, i.e., one hemisphere
    if cos_c < 1 / P then
        return nil, nil
    end

    -- General perspective projection formulas
    -- k is the scaling factor based on viewing geometry
    local k = (P - 1) / (P - cos_c)

    local x = k * math.cos(lat) * math.sin(dlon)
    local y = k * (math.cos(lat0) * math.sin(lat) - math.sin(lat0) * math.cos(lat) * math.cos(dlon))

    -- Convert from unit sphere to km
    local x_km = x * M.EARTH_RADIUS_KM
    local y_km = y * M.EARTH_RADIUS_KM

    -- Map to screen coordinates (x = east, y = north)
    local px = center_x + x_km * scale
    local py = center_y + y_km * scale

    return px, py
end

--- Reverse general perspective projection: convert screen coordinates to lat/lon
--- @param ref_lat number
--- @param ref_lon number
--- @param px number
--- @param py number
--- @param center_x number
--- @param center_y number
--- @param scale number
--- @param altitude_km number
function M.perspectiveToGeo(ref_lat, ref_lon, px, py, center_x, center_y, scale, altitude_km)
    altitude_km = altitude_km or 35786

    -- Convert screen coords to km offset from center
    local x_km = (px - center_x) / scale
    local y_km = (py - center_y) / scale

    -- Convert to unit sphere coordinates
    local x = x_km / M.EARTH_RADIUS_KM
    local y = y_km / M.EARTH_RADIUS_KM

    -- Reference point in radians
    local lat0 = math.rad(ref_lat)
    local lon0 = math.rad(ref_lon)

    -- P = viewing distance from Earth center in Earth radii
    local P = 1 + altitude_km / M.EARTH_RADIUS_KM

    -- Distance from center on projection plane
    local rho = math.sqrt(x * x + y * y)

    if rho < 0.0001 then
        -- At center point
        return ref_lat, ref_lon
    end

    -- For general perspective, the reverse formula involves solving a quadratic
    -- rho = (P-1) * sin(c) / (P - cos(c))
    -- Let t = tan(c/2), then sin(c) = 2t/(1+t²), cos(c) = (1-t²)/(1+t²)
    -- This gives: rho * (P - (1-t²)/(1+t²)) = (P-1) * 2t/(1+t²)
    -- Simplifying: rho * (P*(1+t²) - (1-t²)) = 2*(P-1)*t
    -- rho * ((P+1)*t² + (P-1)) = 2*(P-1)*t
    -- (P+1)*rho*t² - 2*(P-1)*t + (P-1)*rho = 0
    -- Using quadratic formula: t = ((P-1) ± sqrt((P-1)² - (P+1)*(P-1)*rho²)) / ((P+1)*rho)

    local P_minus_1 = P - 1
    local P_plus_1 = P + 1
    local discriminant = P_minus_1 * P_minus_1 - P_plus_1 * P_minus_1 * rho * rho

    if discriminant < 0 then
        -- Point is outside the visible Earth disk
        return nil, nil
    end

    local sqrt_disc = math.sqrt(discriminant)
    -- Take the smaller root (closer to nadir)
    local t = (P_minus_1 - sqrt_disc) / (P_plus_1 * rho)

    -- Convert t = tan(c/2) back to c
    local c = 2 * math.atan(t)
    local sin_c = math.sin(c)
    local cos_c = math.cos(c)

    -- Standard azimuthal reverse formulas
    local lat = math.asin(cos_c * math.sin(lat0) + (y * sin_c * math.cos(lat0)) / rho)
    local lon = lon0 + math.atan2(x * sin_c, rho * math.cos(lat0) * cos_c - y * math.sin(lat0) * sin_c)

    -- Convert to degrees
    local lat_deg = math.deg(lat)
    local lon_deg = math.deg(lon)

    -- Normalize longitude to [-180, 180]
    while lon_deg > 180 do lon_deg = lon_deg - 360 end
    while lon_deg < -180 do lon_deg = lon_deg + 360 end

    return lat_deg, lon_deg
end

--------------------------------------------------------------------------------
-- Projection Selection Helpers
--------------------------------------------------------------------------------

-- A gnomonic chart maps the great circle through the endpoint along magnetic
-- north to a line. Project its plane normal onto the chart axes and turn the
-- line north-up. Adding variation directly to convergence only works locally.
function M.gridRotationDeg(ref_lat, ref_lon, meridian_lon, meridian_lat, variation_east)
    if not meridian_lon then return 0 end
    local delta = math.rad(meridian_lon - ref_lon)
    local phi0, phi = math.rad(ref_lat), math.rad(meridian_lat or 0)
    local d = math.rad(variation_east or 0)
    local sd, cd = math.sin(delta), math.cos(delta)
    local x = -math.sin(phi0) * sd * math.cos(d)
        + (math.sin(phi0) * math.sin(phi) * cd + math.cos(phi0) * math.cos(phi)) * math.sin(d)
    local y = cd * math.cos(d) + math.sin(phi) * sd * math.sin(d)
    if math.abs(x) + math.abs(y) < 1e-12 then return 0 end -- meridian at horizon
    return math.deg(math.atan2(x, y))
end

local function rotate(x, y, degrees)
    if not degrees or degrees == 0 then return x, y end
    local a = math.rad(degrees)
    local c, s = math.cos(a), math.sin(a)
    return x * c - y * s, x * s + y * c
end

--- Convert lat/lon to map coordinates using grid-north-up gnomonic projection
--- @param ref_lat number
--- @param ref_lon number
--- @param target_lat number
--- @param target_lon number
--- @param center_x number
--- @param center_y number
--- @param scale number
--- @param grid_rotation_deg number
function M.geoToGrid(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale, grid_rotation_deg)
    local x, y = M.geoToGnomonic(ref_lat, ref_lon, target_lat, target_lon, 0, 0, scale)
    if not x then return nil, nil end
    x, y = rotate(x, y, grid_rotation_deg)
    return center_x + x, center_y + y
end

--- Reverse grid-north-up projection to lat/lon
--- @param ref_lat number
--- @param ref_lon number
--- @param px number
--- @param py number
--- @param center_x number
--- @param center_y number
--- @param scale number
--- @param grid_rotation_deg number
function M.gridToGeo(ref_lat, ref_lon, px, py, center_x, center_y, scale, grid_rotation_deg)
    local x, y = rotate(px - center_x, py - center_y, -(grid_rotation_deg or 0))
    return M.gnomonicToGeo(ref_lat, ref_lon, x, y, 0, 0, scale)
end

--- Get the appropriate forward projection function based on projection type
--- @param proj_type string
--- @param altitude_km number
function M.getProjectionFunc(proj_type, altitude_km)
    if proj_type == "mercator" then
        return M.geoToMercator
    elseif proj_type == "grid" then
        return function(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale)
            return M.geoToGrid(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale, 0)
        end
    elseif proj_type == "perspective" then
        return function(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale)
            return M.geoToPerspective(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale, altitude_km)
        end
    else
        return M.geoToGnomonic -- gnomonic is the default
    end
end

--- Get the appropriate reverse projection function based on projection type
--- @param proj_type string
--- @param altitude_km number
function M.getReverseProjectionFunc(proj_type, altitude_km)
    if proj_type == "mercator" then
        return M.mercatorToGeo
    elseif proj_type == "grid" then
        return function(ref_lat, ref_lon, px, py, center_x, center_y, scale)
            return M.gridToGeo(ref_lat, ref_lon, px, py, center_x, center_y, scale, 0)
        end
    elseif proj_type == "perspective" then
        return function(ref_lat, ref_lon, px, py, center_x, center_y, scale)
            return M.perspectiveToGeo(ref_lat, ref_lon, px, py, center_x, center_y, scale, altitude_km)
        end
    else
        return M.gnomonicToGeo -- gnomonic is the default
    end
end

-- Aliases for backward compatibility
M.geoToMap = M.geoToGnomonic
M.mapToGeo = M.gnomonicToGeo
M.geoToMapMercator = M.geoToMercator
M.mapToGeoMercator = M.mercatorToGeo

return M