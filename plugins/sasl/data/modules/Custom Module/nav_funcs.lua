-- this is a set of functions for navigational systems


-- distance by coords in degrees
function calc_range(lat1, lon1, lat2, lon2)
    lat1 = math.rad(lat1)
    lon1 = math.rad(lon1)
    lat2 = math.rad(lat2)
    lon2 = math.rad(lon2)


    local d = math.acos(math.sin(lat1) * math.sin(lat2) + math.cos(lat1) * math.cos(lat2) * math.cos(lon1 - lon2))
    return math.abs(math.deg(d) * 60), math.abs(d) -- in nm and radians
end

-- true course by coords in deg
function calc_true_course(lat1, lon1, lat2, lon2, dist)
    -- dist must be in miles
    local tc = 0
    local foo, d = 0, 1

    if dist == nil then
        foo, d = calc_range(lat1, lon1, lat2, lon2)
    else
        d = math.rad(dist / 60)
    end

    d = math.abs(d)

    if d < 0.00001 then return 0 end

    --if d <= 0.00001 and d >= -0.00001 then return 0 end

    if lat1 > 89.9 then
        tc = math.pi
    elseif lat1 < -89.9 then
        tc = 0
    elseif math.sin(math.rad(lon2 - lon1)) > 0 then
        tc = math.acos((math.sin(math.rad(lat2)) - math.sin(math.rad(lat1)) * math.cos(d)) /
            (math.sin(d) * math.cos(math.rad(lat1))))
    else
        tc = 2 * math.pi -
            math.acos((math.sin(math.rad(lat2)) - math.sin(math.rad(lat1)) * math.cos(d)) /
                (math.sin(d) * math.cos(math.rad(lat1))))
    end

    tc = math.deg(tc)

    while tc > 180 do tc = tc - 360 end
    while tc < -180 do tc = tc + 360 end

    return tc -- return degrees
end

function dist_new(speed, passed_time)
    return speed * passed_time / 3600 -- distane in miles
end

function deg2deg_min_sec(dd)
    dd = math.abs(dd)

    local d = math.floor(dd)
    local m = math.floor((dd - d) * 60)
    local s = math.floor((dd - d - m / 60) * 3600)

    return d, m, s
end

local R = 6378.145 / 1.852 -- NM

-- calculate distance in nautical miles.   cords in radians
function calcDistanceRad(lat1, lon1, lat2, lon2)
    local d = math.acos(math.sin(lat1) * math.sin(lat2) +
        math.cos(lat1) * math.cos(lat2) *
        math.cos(lon2 - lon1)) * R
    return d
end

-- calculate distance in nautical miles.   cords in degreese
function calcDistance(lat1, lon1, lat2, lon2)
    lat1 = math.rad(lat1)
    lon1 = math.rad(lon1)
    lat2 = math.rad(lat2)
    lon2 = math.rad(lon2)

    return calcDistanceRad(lat1, lon1, lat2, lon2)
end

------------ Geodesic variants of distance and bearing calculation, used for NVU calcs -----------------------

-- WGS-84
local a = 6378137
local f = 1 / 298.257223563
local b = a * (1 - f)
local e2 = 2 * f - f * f

-- WGS-84 Vincenty inverse formula for geodesic distance
-- returns distance in nautical miles
function calcGeodesicDistance(lat1, lon1, lat2, lon2)
    -- if same point
    if lat1 == lat2 and lon1 == lon2 then
        return 0
    end

    local rad = math.pi / 180.0

    -- Convert to radians
    local phi1 = math.rad(lat1)
    local phi2 = math.rad(lat2)
    local L = math.rad(lon2 - lon1)

    -- Ellipsoid parameters (WGS-84) are defined above: a (meters), f
    local A = a
    local F = f
    local B = A * (1 - F)

    -- Reduced latitude
    local U1 = math.atan((1 - F) * math.tan(phi1))
    local U2 = math.atan((1 - F) * math.tan(phi2))

    local sinU1 = math.sin(U1)
    local cosU1 = math.cos(U1)
    local sinU2 = math.sin(U2)
    local cosU2 = math.cos(U2)

    local lambda = L
    local lambdaPrev = 0
    local iterLimit = 200
    local converged = false
    local sinSigma, cosSigma, sigma, sinAlpha, cos2SigmaM, cosLambda, sinLambda

    for i = 1, iterLimit do
        sinLambda = math.sin(lambda)
        cosLambda = math.cos(lambda)
        local t1 = cosU2 * sinLambda
        local t2 = cosU1 * sinU2 - sinU1 * cosU2 * cosLambda
        sinSigma = math.sqrt(t1 * t1 + t2 * t2)

        if sinSigma == 0 then
            -- coincident points
            return 0
        end

        cosSigma = sinU1 * sinU2 + cosU1 * cosU2 * cosLambda
        sigma = math.atan2(sinSigma, cosSigma)
        sinAlpha = (cosU1 * cosU2 * sinLambda) / sinSigma
        cos2SigmaM = 1 - sinAlpha * sinAlpha
        -- protect against division by zero when cos2SigmaM ~ 0 (equatorial)
        if cos2SigmaM ~= 0 then
            cos2SigmaM = cosSigma - (2 * sinU1 * sinU2) / cos2SigmaM
        else
            cos2SigmaM = 0
        end

        local Cc = (F / 16) * (cos2SigmaM + 2) * (cos2SigmaM + 2)
        lambdaPrev = lambda
        lambda = L + (1 - Cc) * F * sinAlpha *
            (sigma + Cc * sinSigma * (cos2SigmaM + Cc * cosSigma * (-1 + 2 * cos2SigmaM * cos2SigmaM)))

        if math.abs(lambda - lambdaPrev) < 1e-12 then
            converged = true
            break
        end
    end

    if not converged then
        -- fallback to spherical great-circle distance (approximate) in NM
        return calcDistance(lat1, lon1, lat2, lon2)
    end

    local uSq = ((A * A) - (B * B)) / (B * B) * (1 - sinAlpha * sinAlpha)
    local bigA = 1 + (uSq / 16384) * (4096 + uSq * (-768 + uSq * (320 - 175 * uSq)))
    local bigB = (uSq / 1024) * (256 + uSq * (-128 + uSq * (74 - 47 * uSq)))
    local deltaSigma = bigB * sinSigma * (cos2SigmaM + (bigB / 4) * (cosSigma * (-1 + 2 * cos2SigmaM * cos2SigmaM) -
        (bigB / 6) * cos2SigmaM * (-3 + 4 * sinSigma * sinSigma) * (-3 + 4 * cos2SigmaM * cos2SigmaM)))

    local s = B * bigA * (sigma - deltaSigma) -- distance in meters

    -- convert meters to nautical miles (1 NM = 1852 m)
    local nm = s / 1852.0

    return nm
end

-- Calculate geodesic (ellipsoidal) bearing from point 1 to point 2
-- Uses Vincenty's inverse formula
-- Returns forward azimuth (bearing) in radians
function calcBearingWGS84Rad(lat1, lon1, lat2, lon2)
    -- Handle coincident points
    if (lat1 == lat2) and (lon1 == lon2) then
        return 0
    end

    local U1 = math.atan((1 - f) * math.tan(lat1)) -- reduced latitude
    local U2 = math.atan((1 - f) * math.tan(lat2))
    local L = lon2 - lon1                          -- difference in longitude

    local sinU1, cosU1 = math.sin(U1), math.cos(U1)
    local sinU2, cosU2 = math.sin(U2), math.cos(U2)

    local lambda = L
    local lambdaPrev
    local iterLimit = 100

    local sinLambda, cosLambda
    local sinSigma, cosSigma, sigma
    local sinAlpha, cos2Alpha
    local cos2SigmaM
    local C

    -- Iterative solution
    repeat
        sinLambda = math.sin(lambda)
        cosLambda = math.cos(lambda)

        local sinSqSigma = (cosU2 * sinLambda) ^ 2 +
            (cosU1 * sinU2 - sinU1 * cosU2 * cosLambda) ^ 2
        sinSigma = math.sqrt(sinSqSigma)

        if sinSigma == 0 then
            return 0 -- coincident points
        end

        cosSigma = sinU1 * sinU2 + cosU1 * cosU2 * cosLambda
        sigma = math.atan2(sinSigma, cosSigma)

        sinAlpha = cosU1 * cosU2 * sinLambda / sinSigma
        cos2Alpha = 1 - sinAlpha ^ 2

        if cos2Alpha ~= 0 then
            cos2SigmaM = cosSigma - 2 * sinU1 * sinU2 / cos2Alpha
        else
            cos2SigmaM = 0 -- equatorial line
        end

        C = f / 16 * cos2Alpha * (4 + f * (4 - 3 * cos2Alpha))

        lambdaPrev = lambda
        lambda = L + (1 - C) * f * sinAlpha *
            (sigma + C * sinSigma *
                (cos2SigmaM + C * cosSigma * (-1 + 2 * cos2SigmaM ^ 2)))

        iterLimit = iterLimit - 1
    until (math.abs(lambda - lambdaPrev) < 1e-12) or (iterLimit == 0)

    -- Calculate forward azimuth
    local alpha1 = math.atan2(cosU2 * sinLambda,
        cosU1 * sinU2 - sinU1 * cosU2 * cosLambda)

    return alpha1
end

-- Wrapper that accepts degrees, returns degrees
function calcBearingWGS84(lat1, lon1, lat2, lon2)
    lat1 = math.rad(lat1)
    lon1 = math.rad(lon1)
    lat2 = math.rad(lat2)
    lon2 = math.rad(lon2)

    local bearing = math.deg(calcBearingWGS84Rad(lat1, lon1, lat2, lon2))

    -- Normalize to 0-360
    if bearing < 0 then
        bearing = bearing + 360
    end

    return bearing
end

-- calculate bearing from first point to second in radians
function calcBearingRad(lat1, lon1, lat2, lon2)
    if (lat1 == lat2) and (lon1 == lon2) then
        return 0
    end

    local dLon = lon2 - lon1

    local y = math.sin(dLon) * math.cos(lat2)
    local x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon)
    return math.atan2(y, x)
end

-- calculate bearing from first point to second
function calcBearing(lat1, lon1, lat2, lon2)
    lat1 = math.rad(lat1)
    lon1 = math.rad(lon1)
    lat2 = math.rad(lat2)
    lon2 = math.rad(lon2)

    return math.deg(calcBearingRad(lat1, lon1, lat2, lon2))
end

-- calculate midpoint
function calcMidpoint(lat1, lon1, lat2, lon2)
    lat1 = math.rad(lat1)
    lon1 = math.rad(lon1)
    lat2 = math.rad(lat2)
    lon2 = math.rad(lon2)

    local dLon = lon2 - lon1
    local Bx = math.cos(lat2) * math.cos(dLon)
    local By = math.cos(lat2) * math.sin(dLon)
    local lat3 = math.atan2(math.sin(lat1) + math.sin(lat2),
        math.sqrt((math.cos(lat1) + Bx) * (math.cos(lat1) + Bx) + By * By))
    local lon3 = lon1 + math.atan2(By, math.cos(lat1) + Bx)

    return math.deg(lat3), math.deg(lon3)
end

-- calculate cross track error
-- positive value means right of course, negative means left
-- returns cross track error and along track distance
function calcCrossTrackError(lat1, lon1, lat2, lon2, lat, lon)
    if (lat1 == lat2) and (lon1 == lon2) then
        return 0, 0
    end

    if (lat1 == lat) and (lon1 == lon) then
        return 0, 0
    end

    if (lat2 == lat) and (lon2 == lon) then
        return 0, 0
    end

    lat1 = math.rad(lat1)
    lon1 = math.rad(lon1)

    lat2 = math.rad(lat2)
    lon2 = math.rad(lon2)

    lat = math.rad(lat)
    lon = math.rad(lon)

    local distAD = (math.pi / (180.0 * 60.0)) *
        calcDistanceRad(lat1, lon1, lat, lon)
    local crsAB = calcBearingRad(lat1, lon1, lat2, lon2)
    local crsAD = calcBearingRad(lat1, lon1, lat, lon)

    local xtd

    local deg90 = math.pi / 2.0
    if (0.00001 >= math.abs(lat1 - deg90)) then     -- assuming north pole
        xtd = math.asin(math.sin(distAD) * math.sin(lon - lon2))
    elseif (0.00001 >= math.abs(lat1 + deg90)) then -- assuming south pole
        xtd = math.asin(math.sin(distAD) * math.sin(lon2 - lon))
    else
        xtd = math.asin(math.sin(distAD) * math.sin(crsAD - crsAB))
    end

    local sd2 = math.sin(distAD)
    local sx2 = math.sin(xtd)
    local atd = math.asin(math.sqrt(sd2 * sd2 - sx2 * sx2) / math.cos(xtd))

    return ((180.0 * 60.0) / math.pi) * xtd,
        ((180.0 * 60.0) / math.pi) * atd
end

-- calculate destination from point
-- returns new point lat and lon
-- disttance in NM
function calcDest(lat, lon, bearing, distance)
    local lat1 = math.rad(lat)
    local lon1 = math.rad(lon)
    local d = distance
    local brng = math.rad(bearing)

    local lat2 = math.asin(math.sin(lat1) * math.cos(d / R) +
        math.cos(lat1) * math.sin(d / R) * math.cos(brng))
    local lon2 = lon1 + math.atan2(math.sin(brng) * math.sin(d / R) * math.cos(lat1),
        math.cos(d / R) - math.sin(lat1) * math.sin(lat2))
    return math.deg(lat2), math.deg(lon2)
end

---- Functions specifically for local great circle navigation

--- calculate spatial (grid) convergence - OLD IMPLEMENTATION (BACKUP)
--- @param lat1 number Latitude of point 1 (reference) in degrees
--- @param lon1 number Longitude of point 1 (reference)  in degrees
--- @param lat2 number Latitude of point 2 in degrees
--- @param lon2 number Longitude of point 2 in degrees
--- @return number convergence in degrees
function grid_convergence(lat1, lon1, lat2, lon2)
    if (lat1 == lat2) and (lon1 == lon2) then
        return 0
    end

    local rad = math.pi / 180
    local deg = 180 / math.pi

    -- Convert to radians
    local lat1_rad = lat1 * rad
    local lat2_rad = lat2 * rad
    local dlon = (lon2 - lon1) * rad

    -- Normalize dlon to [-pi, pi] for date line crossing
    while dlon > math.pi do dlon = dlon - 2 * math.pi end
    while dlon < -math.pi do dlon = dlon + 2 * math.pi end

    local sin_lat1 = math.sin(lat1_rad)
    local tan_lat1 = math.tan(lat1_rad)
    local cos_lat2 = math.cos(lat2_rad)
    local tan_lat2 = math.tan(lat2_rad)

    -- Handle equator case (lat1 near 0) - use simplified formula
    if math.abs(lat1) < 0.01 then
        -- At equator, convergence is approximately dlon * sin(lat2)
        local convergence = deg * dlon * math.sin(lat2_rad)
        return convergence
    end

    -- Handle near-polar cases (avoid tan blowing up)
    if math.abs(lat1) > 89.9 or math.abs(lat2) > 89.9 then
        -- Near poles, use simplified spherical approximation
        local convergence = deg * dlon * sin_lat1
        return convergence
    end

    -- Core convergence calculation
    local term1 = sin_lat1 ^ (-2)
    local term2 = (tan_lat1 * cos_lat2) ^ (-2)
    local term3 = 2 * tan_lat2 * math.cos(dlon) / tan_lat1
    local term4 = (tan_lat2 / tan_lat1) ^ 2

    local acos_arg = sin_lat1 * tan_lat1 * cos_lat2 / 2 *
        (term1 + term2 + term3 - term4 - 1)

    -- Clamp acos_arg to [-1, 1] to avoid NaN from numerical precision issues
    acos_arg = math.max(-1, math.min(1, acos_arg))

    local convergence = deg * math.acos(acos_arg)

    -- Apply sign based on normalized longitude difference
    if dlon >= 0 then
        return convergence
    else
        return -convergence
    end
end

--- calculate spatial (grid) convergence - NEW IMPLEMENTATION
--- Uses standard geodetic formula: 2 * atan( tan(dlon) * sin((lat1 + lat2)/2) / cos((lat1 - lat2)/2) )
--- @param lat1 number Latitude of point 1 (reference) in degrees
--- @param lon1 number Longitude of point 1 (reference)  in degrees
--- @param lat2 number Latitude of point 2 in degrees
--- @param lon2 number Longitude of point 2 in degrees
--- @return number convergence in degrees
function old_grid_convergence(lat1, lon1, lat2, lon2)
    if (lat1 == lat2) and (lon1 == lon2) then
        return 0
    end

    local rad = math.pi / 180
    local deg = 180 / math.pi

    -- Convert to radians
    local lat1_rad = lat1 * rad
    local lat2_rad = lat2 * rad
    local dlon = (lon2 - lon1) * rad

    -- Normalize dlon to [-pi, pi] for date line crossing
    while dlon > math.pi do dlon = dlon - 2 * math.pi end
    while dlon < -math.pi do dlon = dlon + 2 * math.pi end

    -- Standard geodetic formula for meridian convergence
    local convergence = 2 * math.atan(
        math.tan(dlon) * math.sin((lat1_rad + lat2_rad) / 2) / math.cos((lat1_rad - lat2_rad) / 2)
    )

    return convergence * deg
end

function calcDestOrtho(lat, lon, grid_bearing, distance, ref_lat, ref_lon)
    -- Calculate grid convergence at starting point
    local convergence = grid_convergence(ref_lat, ref_lon, lat, lon)

    -- Convert grid bearing to true bearing
    local true_bearing = grid_bearing + convergence

    -- Convert to radians
    local lat1 = math.rad(lat)
    local lon1 = math.rad(lon)
    local d = distance
    local brng = math.rad(true_bearing)

    -- Calculate destination using great circle formula
    local lat2 = math.asin(math.sin(lat1) * math.cos(d / R) +
        math.cos(lat1) * math.sin(d / R) * math.cos(brng))
    local lon2 = lon1 + math.atan2(math.sin(brng) * math.sin(d / R) * math.cos(lat1),
        math.cos(d / R) - math.sin(lat1) * math.sin(lat2))

    return math.deg(lat2), math.deg(lon2)
end

--------------------------------------------------------------------------------
-- Spherical distance calculation (numerically stable atan2 formula)
-- Based on Vincenty's formula for great-circle distance on a sphere
-- More stable than haversine or law of cosines for both short and long distances
--------------------------------------------------------------------------------

-- Earth's mean radius in km
local EARTH_RADIUS_KM = 6371.0

--- Calculate great-circle distance using numerically stable atan2 formula
--- This is more accurate than haversine for antipodal points and more stable
--- than the spherical law of cosines for very short distances
--- @param lat1 number: latitude of point 1 in degrees
--- @param lon1 number: longitude of point 1 in degrees
--- @param lat2 number: latitude of point 2 in degrees
--- @param lon2 number: longitude of point 2 in degrees
--- @return number: distance in kilometers
function calcDistanceSpherical(lat1, lon1, lat2, lon2)
    -- Convert to radians
    lat1 = math.rad(lat1)
    lon1 = math.rad(lon1)
    lat2 = math.rad(lat2)
    lon2 = math.rad(lon2)

    local dlon = lon2 - lon1

    -- Vincenty formula components
    local cos_lat1 = math.cos(lat1)
    local sin_lat1 = math.sin(lat1)
    local cos_lat2 = math.cos(lat2)
    local sin_lat2 = math.sin(lat2)
    local cos_dlon = math.cos(dlon)
    local sin_dlon = math.sin(dlon)

    -- Numerator (cross product magnitude squared)
    local a = (cos_lat2 * sin_dlon) ^ 2 +
        (cos_lat1 * sin_lat2 - sin_lat1 * cos_lat2 * cos_dlon) ^ 2

    -- Denominator (dot product)
    local b = sin_lat1 * sin_lat2 + cos_lat1 * cos_lat2 * cos_dlon

    -- Central angle using atan2 for numerical stability
    local angle = math.atan2(math.sqrt(a), b)

    return angle * EARTH_RADIUS_KM
end

--- Calculate great-circle distance with altitude correction
--- @param lat1 number: latitude of point 1 in degrees
--- @param lon1 number: longitude of point 1 in degrees
--- @param lat2 number: latitude of point 2 in degrees
--- @param lon2 number: longitude of point 2 in degrees
--- @param altitude_m number: average flight altitude in meters (optional, default 0)
--- @return number: distance in kilometers, corrected for altitude
function calcDistanceSphericalAtAltitude(lat1, lon1, lat2, lon2, altitude_m)
    -- Convert to radians
    lat1 = math.rad(lat1)
    lon1 = math.rad(lon1)
    lat2 = math.rad(lat2)
    lon2 = math.rad(lon2)

    local dlon = lon2 - lon1

    -- Vincenty formula components
    local cos_lat1 = math.cos(lat1)
    local sin_lat1 = math.sin(lat1)
    local cos_lat2 = math.cos(lat2)
    local sin_lat2 = math.sin(lat2)
    local cos_dlon = math.cos(dlon)
    local sin_dlon = math.sin(dlon)

    local a = (cos_lat2 * sin_dlon) ^ 2 +
        (cos_lat1 * sin_lat2 - sin_lat1 * cos_lat2 * cos_dlon) ^ 2
    local b = sin_lat1 * sin_lat2 + cos_lat1 * cos_lat2 * cos_dlon
    local angle = math.atan2(math.sqrt(a), b)

    -- Apply altitude correction: at altitude h, effective radius is (R + h)
    local altitude_km = (altitude_m or 0) / 1000.0
    local effective_radius = EARTH_RADIUS_KM + altitude_km

    return angle * effective_radius
end

--------------------------------------------------------------------------------
-- Altitude-corrected distance calculations (for WGS-84 geodesic)
-- When flying at altitude, the path traced is at a larger radius from Earth's
-- center, resulting in a longer actual flight path than the surface distance.
--------------------------------------------------------------------------------

--- Calculate altitude correction factor for distance
--- At altitude h, the effective radius is (R + h), so the arc length scales by (R + h) / R
--- @param altitude_m: average flight altitude in meters
--- @return: correction factor (multiplier for surface distance)
function calcAltitudeCorrectionFactor(altitude_m)
    if not altitude_m or altitude_m <= 0 then
        return 1.0
    end
    local altitude_km = altitude_m / 1000.0
    return (EARTH_RADIUS_KM + altitude_km) / EARTH_RADIUS_KM
end

--- Calculate geodesic distance with altitude correction
--- @param lat1, lon1: start point coordinates (degrees)
--- @param lat2, lon2: end point coordinates (degrees)
--- @param altitude_m: average flight altitude in meters (optional, default 0)
--- @return: distance in nautical miles, corrected for altitude
function calcGeodesicDistanceAtAltitude(lat1, lon1, lat2, lon2, altitude_m)
    local surface_dist_nm = calcGeodesicDistance(lat1, lon1, lat2, lon2)
    local correction = calcAltitudeCorrectionFactor(altitude_m)
    return surface_dist_nm * correction
end

--- Calculate flight path angle between two points at different altitudes
--- This is the vertical angle of the flight path (climb/descent angle)
--- @param horizontal_dist_nm: horizontal distance in nautical miles
--- @param alt1_ft: altitude at start point in feet
--- @param alt2_ft: altitude at end point in feet
--- @return: flight path angle in degrees (positive = climbing, negative = descending)
function calcFlightPathAngle(horizontal_dist_nm, alt1_ft, alt2_ft)
    if not horizontal_dist_nm or horizontal_dist_nm <= 0 then
        return 0
    end
    if not alt1_ft then alt1_ft = 0 end
    if not alt2_ft then alt2_ft = 0 end

    -- Convert horizontal distance to feet (1 NM = 6076.12 ft)
    local horizontal_dist_ft = horizontal_dist_nm * 6076.12
    -- Altitude difference
    local alt_diff_ft = alt2_ft - alt1_ft

    -- Flight path angle = arctan(vertical / horizontal)
    local fpa_rad = math.atan(alt_diff_ft / horizontal_dist_ft)
    return math.deg(fpa_rad)
end

--- Calculate slant range (3D distance) between two points at different altitudes
--- This is the actual distance traveled through 3D space
--- @param horizontal_dist_nm: horizontal distance in nautical miles
--- @param alt1_ft: altitude at start point in feet
--- @param alt2_ft: altitude at end point in feet
--- @return: slant range in nautical miles
function calcSlantRange(horizontal_dist_nm, alt1_ft, alt2_ft)
    if not horizontal_dist_nm then return 0 end
    if not alt1_ft then alt1_ft = 0 end
    if not alt2_ft then alt2_ft = 0 end

    -- Convert everything to nautical miles for consistency
    -- 1 NM = 6076.12 ft
    local horizontal_nm = horizontal_dist_nm
    local alt_diff_nm = math.abs(alt2_ft - alt1_ft) / 6076.12

    -- Pythagorean theorem for slant range
    return math.sqrt(horizontal_nm * horizontal_nm + alt_diff_nm * alt_diff_nm)
end

--------------------------------------------------------------------------------
-- Leg-relative coordinate geometry (for NVU strip chart / PA-3 moving map)
--------------------------------------------------------------------------------

-- Calculate meridian convergence (сближение меридианов)
-- Angle between the local meridian at a point and a reference meridian
-- refLon: reference longitude (degrees)
-- endLon: target longitude (degrees)
-- avgLat: average latitude for the calculation (degrees)
-- Returns convergence in degrees
function calcMeridianConvergence(refLon, endLat, endLon, avgLat)
    local deltaLon = endLon - refLon
    local convergence = deltaLon * math.sin(math.rad(avgLat))
    return convergence
end

-- Convert geographic coords to leg-relative S/Z (from leg START point)
-- S = distance along track (km), Z = cross-track offset (km, positive = right)
-- leg: table with startLat, startLon, endLat, endLon fields
-- lat, lon: navaid position (degrees)
-- Returns S_offset (km), Z_offset (km)
function geoToLegCoords(leg, lat, lon)
    if not leg.startLat or not leg.startLon or not leg.endLat or not leg.endLon then
        return 0, 0
    end

    local distToStart = calcDistance(leg.startLat, leg.startLon, lat, lon)
    local bearingToPoint = calcBearing(leg.startLat, leg.startLon, lat, lon)
    local legBearing = calcBearing(leg.startLat, leg.startLon, leg.endLat, leg.endLon)

    local angleDiff = math.rad(bearingToPoint - legBearing)

    local S_offset = distToStart * math.cos(angleDiff) * 1.852 -- NM to km
    local Z_offset = distToStart * math.sin(angleDiff) * 1.852 -- NM to km

    return S_offset, Z_offset
end

-- Convert geographic coords to S/Z relative to leg END point (for NVU navfix)
-- Returns slant range components (as displayed by RSBN), not ground distance
-- S = along-track from end (km, negative = before waypoint), Z = cross-track (km)
-- leg: table with startLat, startLon, endLat, endLon fields
-- lat, lon: beacon position (degrees)
-- beaconElev: beacon elevation in meters (optional, default 0)
-- Returns S_offset (km), Z_offset (km) as slant range components
function geoToLegEndCoords(leg, lat, lon, beaconElev)
    if not leg.startLat or not leg.startLon or not leg.endLat or not leg.endLon then
        return 0, 0
    end

    local distToEnd = calcDistance(leg.endLat, leg.endLon, lat, lon)
    local bearingToPoint = calcBearing(leg.endLat, leg.endLon, lat, lon)
    local legBearing = calcBearing(leg.startLat, leg.startLon, leg.endLat, leg.endLon)

    local angleDiff = math.rad(bearingToPoint - legBearing)

    local S_ground = distToEnd * math.cos(angleDiff) * 1.852 -- NM to km
    local Z_ground = distToEnd * math.sin(angleDiff) * 1.852 -- NM to km

    -- Convert to slant range for RSBN navigation
    local cruiseAltFt = 36417.32
    local cruiseAltM = cruiseAltFt * 0.3048
    local beaconElevM = beaconElev or 0
    local altitudeDiff = cruiseAltM - beaconElevM
    local altitudeDiffKm = altitudeDiff / 1000

    local groundDist = math.sqrt(S_ground * S_ground + Z_ground * Z_ground)
    local slantRange = math.sqrt(groundDist * groundDist + altitudeDiffKm * altitudeDiffKm)

    local S_offset, Z_offset
    if groundDist > 0.001 then
        local ratio = slantRange / groundDist
        S_offset = S_ground * ratio
        Z_offset = Z_ground * ratio
    else
        S_offset = 0
        Z_offset = altitudeDiffKm
    end

    return S_offset, Z_offset
end

-- Calculate leg endpoint coordinates from start position, bearing (DTK),
-- distance (S), and cross-track offset (Z).
-- Uses Soviet NVU DTK conversion:
--   Flight plan creation: TTA -> iOMTA = TTA - InitMagVar -> DTK = iOMTA + Fork
--   Reversal:             DTK -> iOMTA = DTK - Fork -> TTA = iOMTA + InitMagVar
-- legIdx: leg index (for logging)
-- leg: table with DTK, S, Z fields
-- startLat, startLon: leg start position (degrees)
-- routeFork: pre-calculated Fork value for entire route
-- initialMagVar: magnetic variation at route start point
-- initLat, initLon: route initial position (for orthodromic projection)
-- Returns endLat, endLon (degrees) or nil, nil on failure
function calculateLegCoordsFromOffset(legIdx, leg, startLat, startLon, routeFork, initialMagVar, initLat, initLon)
    if not startLat or not startLon then
        return nil, nil
    end

    local dtk = leg.DTK or 0
    local s_km = leg.S or 0
    local z_km = leg.Z or 0

    local s_nm = s_km / 1.852

    local trueTrack = dtk - initialMagVar

    local endLat, endLon
    if s_nm > 0.001 then
        endLat, endLon = calcDest(startLat, startLon, trueTrack, s_nm)
    else
        endLat, endLon = startLat, startLon
    end

    endLat, endLon = calcDestOrtho(startLat, startLon, trueTrack, s_nm, initLat, initLon)
    sasl.logDebug(string.format(
        "PA-3: Resolved Leg %i: Start=(%.4f,%.4f) DTK=%.1f, initMD=%.1f, TTA=%.1f | S=%.1fkm Z=%.1fkm -> (%.4f,%.4f)",
        legIdx, startLat, startLon, dtk, initialMagVar, trueTrack, s_km, z_km, endLat, endLon))

    return endLat, endLon
end

--------------------------------------------------------------------------------
-- Waypoint resolution
-- Searches X-Plane navdata for a waypoint name and returns its coordinates
--------------------------------------------------------------------------------

-- Resolve a waypoint name to coordinates
-- Searches in order based on name format:
-- - 4-letter codes: try Airport first (ICAO codes like UUEE, KJFK)
-- - 2-3 letter codes: try VOR/NDB first
-- - 5-letter codes: try FIX first (waypoints like ANIKI)
function resolveWaypointCoords(name)
    if not name or name == "" then return nil, nil end

    name = string.upper(string.match(name, "^%s*(.-)%s*$") or name)
    if name == "" then return nil, nil end

    local ref = NAV_NOT_FOUND
    local nameLen = #name

    if nameLen == 4 then
        ref = findNavAid(nil, name, nil, nil, nil, NAV_AIRPORT)
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(name, name, nil, nil, nil, NAV_FIX)
        end
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(name, name, nil, nil, nil, NAV_VOR)
        end
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(name, name, nil, nil, nil, NAV_NDB)
        end
    elseif nameLen == 2 or nameLen == 3 then
        ref = findNavAid(name, name, nil, nil, nil, NAV_VOR)
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(name, name, nil, nil, nil, NAV_NDB)
        end
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(name, name, nil, nil, nil, NAV_FIX)
        end
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(nil, name, nil, nil, nil, NAV_AIRPORT)
        end
    else
        ref = findNavAid(name, name, nil, nil, nil, NAV_FIX)
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(name, name, nil, nil, nil, NAV_VOR)
        end
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(name, name, nil, nil, nil, NAV_NDB)
        end
        if ref == NAV_NOT_FOUND then
            ref = findNavAid(nil, name, nil, nil, nil, NAV_AIRPORT)
        end
    end

    if ref ~= NAV_NOT_FOUND then
        local navType, lat, lon = getNavAidInfo(ref)
        local typeNames = {
            [NAV_AIRPORT] = "Airport",
            [NAV_VOR] = "VOR",
            [NAV_NDB] = "NDB",
            [NAV_FIX] = "FIX"
        }
        local typeName = typeNames[navType] or "Unknown"
        sasl.logDebug("NAV: Resolved '" .. name .. "' as " .. typeName ..
            " to lat=" .. tostring(lat) .. ", lon=" .. tostring(lon))
        return lat, lon
    end

    sasl.logWarning("NAV: Could not resolve waypoint '" .. name .. "'")
    return nil, nil
end
