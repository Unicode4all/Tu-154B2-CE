-- gis/geodesic.lua: Geodesic (great circle) calculations
-- Functions for computing distances and interpolating along great circle paths

local M = {}

math.atan2 = math.atan2 or math.atan

-- Earth radius in km
M.EARTH_RADIUS_KM = 6371.0

--------------------------------------------------------------------------------
-- Distance Calculations
--------------------------------------------------------------------------------

--- Calculate great circle distance between two points using Haversine formula
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.haversineDistance(lat1, lon1, lat2, lon2)
    local lat1r = math.rad(lat1)
    local lat2r = math.rad(lat2)
    local lon1r = math.rad(lon1)
    local lon2r = math.rad(lon2)

    local dlat = lat2r - lat1r
    local dlon = lon2r - lon1r

    local a = math.sin(dlat / 2) ^ 2 + math.cos(lat1r) * math.cos(lat2r) * math.sin(dlon / 2) ^ 2
    local c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))

    return c * M.EARTH_RADIUS_KM
end

--- Calculate initial bearing from point 1 to point 2
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.initialBearing(lat1, lon1, lat2, lon2)
    local lat1r = math.rad(lat1)
    local lat2r = math.rad(lat2)
    local dlon = math.rad(lon2 - lon1)

    local x = math.sin(dlon) * math.cos(lat2r)
    local y = math.cos(lat1r) * math.sin(lat2r) - math.sin(lat1r) * math.cos(lat2r) * math.cos(dlon)

    local bearing = math.deg(math.atan2(x, y))
    return (bearing + 360) % 360
end

--- Calculate final bearing arriving at point 2 from point 1
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.finalBearing(lat1, lon1, lat2, lon2)
    -- Final bearing is reverse of initial bearing from point 2 to point 1
    local bearing = M.initialBearing(lat2, lon2, lat1, lon1)
    return (bearing + 180) % 360
end

--------------------------------------------------------------------------------
-- Great Circle Interpolation
--------------------------------------------------------------------------------

--- Subdivide great circle path into intermediate points for arc visualization
-- Uses spherical linear interpolation (slerp) on the great circle
--- @param lat1 number Latitude of point 1
--- @param lon1 number Longitude of point 1
--- @param lat2 number Latitude of point 2
--- @param lon2 number Longitude of point 2
--- @param num_segments number
function M.subdivideGreatCircle(lat1, lon1, lat2, lon2, num_segments)
    local points = { { lat = lat1, lon = lon1 } }

    -- Calculate angular distance in radians
    local lat1r, lon1r = math.rad(lat1), math.rad(lon1)
    local lat2r, lon2r = math.rad(lat2), math.rad(lon2)
    local dlon = lon2r - lon1r

    -- Haversine formula for angular distance
    local a = math.sin((lat2r - lat1r) / 2) ^ 2 + math.cos(lat1r) * math.cos(lat2r) * math.sin(dlon / 2) ^ 2
    local d = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))

    -- Handle very short distances (less than ~100m)
    if d < 0.00001 then
        table.insert(points, { lat = lat2, lon = lon2 })
        return points
    end

    for i = 1, num_segments - 1 do
        local f = i / num_segments
        -- Spherical linear interpolation coefficients
        local a_coef = math.sin((1 - f) * d) / math.sin(d)
        local b_coef = math.sin(f * d) / math.sin(d)

        local x = a_coef * math.cos(lat1r) * math.cos(lon1r) + b_coef * math.cos(lat2r) * math.cos(lon2r)
        local y = a_coef * math.cos(lat1r) * math.sin(lon1r) + b_coef * math.cos(lat2r) * math.sin(lon2r)
        local z = a_coef * math.sin(lat1r) + b_coef * math.sin(lat2r)

        local lat = math.deg(math.atan2(z, math.sqrt(x * x + y * y)))
        local lon = math.deg(math.atan2(y, x))

        table.insert(points, { lat = lat, lon = lon })
    end

    table.insert(points, { lat = lat2, lon = lon2 })
    return points
end

--- Determine optimal segment count based on distance between points
-- More segments for longer distances to show curvature accurately
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.getArcSegments(lat1, lon1, lat2, lon2)
    local dist_km = M.haversineDistance(lat1, lon1, lat2, lon2)

    if dist_km < 100 then return 4 end
    if dist_km < 500 then return 8 end
    if dist_km < 1000 then return 16 end
    if dist_km < 3000 then return 24 end
    return 32
end

--- Calculate midpoint on great circle between two points
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.midpoint(lat1, lon1, lat2, lon2)
    local lat1r = math.rad(lat1)
    local lon1r = math.rad(lon1)
    local lat2r = math.rad(lat2)
    local lon2r = math.rad(lon2)

    local dlon = lon2r - lon1r

    local Bx = math.cos(lat2r) * math.cos(dlon)
    local By = math.cos(lat2r) * math.sin(dlon)

    local lat3 = math.atan2(
        math.sin(lat1r) + math.sin(lat2r),
        math.sqrt((math.cos(lat1r) + Bx) ^ 2 + By ^ 2)
    )
    local lon3 = lon1r + math.atan2(By, math.cos(lat1r) + Bx)

    return math.deg(lat3), math.deg(lon3)
end

--- Calculate destination point given start point, bearing, and distance
--- @param lat number
--- @param lon number
--- @param bearing number
--- @param distance number
function M.destinationPoint(lat, lon, bearing, distance)
    local latr = math.rad(lat)
    local lonr = math.rad(lon)
    local bearingr = math.rad(bearing)
    local d = distance / M.EARTH_RADIUS_KM -- Angular distance in radians

    local lat2 = math.asin(
        math.sin(latr) * math.cos(d) +
        math.cos(latr) * math.sin(d) * math.cos(bearingr)
    )

    local lon2 = lonr + math.atan2(
        math.sin(bearingr) * math.sin(d) * math.cos(latr),
        math.cos(d) - math.sin(latr) * math.sin(lat2)
    )

    -- Normalize longitude
    local lon_deg = math.deg(lon2)
    while lon_deg > 180 do lon_deg = lon_deg - 360 end
    while lon_deg < -180 do lon_deg = lon_deg + 360 end

    return math.deg(lat2), lon_deg
end

--------------------------------------------------------------------------------
-- Rhumb Line (Loxodrome) Calculations
--------------------------------------------------------------------------------

--- Calculate rhumb line distance between two points
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.rhumbDistance(lat1, lon1, lat2, lon2)
    local phi1 = math.rad(lat1)
    local phi2 = math.rad(lat2)
    local dphi = phi2 - phi1
    local dlambda = math.rad(lon2 - lon1)

    if dlambda > math.pi then dlambda = dlambda - 2 * math.pi end
    if dlambda < -math.pi then dlambda = dlambda + 2 * math.pi end

    local dpsi = math.log(math.tan(math.pi / 4 + phi2 / 2) / math.tan(math.pi / 4 + phi1 / 2))
    local q = math.abs(dpsi) > 1e-12 and (dphi / dpsi) or math.cos(phi1)

    local dist = math.sqrt(dphi * dphi + q * q * dlambda * dlambda) * M.EARTH_RADIUS_KM
    return dist
end

--- Calculate rhumb line bearing from point 1 to point 2
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.rhumbBearing(lat1, lon1, lat2, lon2)
    local phi1 = math.rad(lat1)
    local phi2 = math.rad(lat2)
    local dlambda = math.rad(lon2 - lon1)

    if dlambda > math.pi then dlambda = dlambda - 2 * math.pi end
    if dlambda < -math.pi then dlambda = dlambda + 2 * math.pi end

    local dpsi = math.log(math.tan(math.pi / 4 + phi2 / 2) / math.tan(math.pi / 4 + phi1 / 2))
    local theta = math.atan2(dlambda, dpsi)
    return (math.deg(theta) + 360) % 360
end

--- Calculate destination point given start point, rhumb bearing, and distance
--- @param lat number
--- @param lon number
--- @param bearing number
--- @param distance number
function M.rhumbDestination(lat, lon, bearing, distance)
    local phi1 = math.rad(lat)
    local lambda1 = math.rad(lon)
    local theta = math.rad(bearing)
    local d = distance / M.EARTH_RADIUS_KM

    local phi2 = phi1 + d * math.cos(theta)
    if phi2 > math.pi / 2 then phi2 = math.pi / 2 end
    if phi2 < -math.pi / 2 then phi2 = -math.pi / 2 end

    local dpsi = math.log(math.tan(math.pi / 4 + phi2 / 2) / math.tan(math.pi / 4 + phi1 / 2))
    local q = math.abs(dpsi) > 1e-12 and (phi2 - phi1) / dpsi or math.cos(phi1)

    local dlambda = d * math.sin(theta) / q
    local lambda2 = lambda1 + dlambda

    local lon_deg = math.deg(lambda2)
    while lon_deg > 180 do lon_deg = lon_deg - 360 end
    while lon_deg < -180 do lon_deg = lon_deg + 360 end

    return math.deg(phi2), lon_deg
end

--- Calculate cross-track distance from point to great circle path
--- @param lat number
--- @param lon number
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.crossTrackDistance(lat, lon, lat1, lon1, lat2, lon2)
    local d13 = M.haversineDistance(lat1, lon1, lat, lon) / M.EARTH_RADIUS_KM
    local bearing13 = math.rad(M.initialBearing(lat1, lon1, lat, lon))
    local bearing12 = math.rad(M.initialBearing(lat1, lon1, lat2, lon2))

    local dxt = math.asin(math.sin(d13) * math.sin(bearing13 - bearing12)) * M.EARTH_RADIUS_KM
    return dxt
end

--- Calculate along-track distance from start to closest point on path to given point
--- @param lat number
--- @param lon number
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.alongTrackDistance(lat, lon, lat1, lon1, lat2, lon2)
    local d13 = M.haversineDistance(lat1, lon1, lat, lon) / M.EARTH_RADIUS_KM
    local dxt = M.crossTrackDistance(lat, lon, lat1, lon1, lat2, lon2) / M.EARTH_RADIUS_KM

    local dat = math.acos(math.cos(d13) / math.cos(dxt)) * M.EARTH_RADIUS_KM
    return dat
end

return M
