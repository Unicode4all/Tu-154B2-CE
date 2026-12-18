-- vertical_profile.lua: Vertical profile calculation for Tu-154B-2
-- Calculates T/C (Top of Climb), T/D (Top of Descent), and altitude at waypoints

--------------------------------------------------------------------------------
-- Tu-154B-2 CLIMB PERFORMANCE (flight manual tables, see climb_performance.lua)
--------------------------------------------------------------------------------

local ClimbPerformance = request("main_panel/nvu/climb_performance.lua")

-- Climb mode constants
local CLIMB_MODE_MKR = ClimbPerformance.MODE_MKR -- Maximum cruise (575 km/h to 9750m, M=0.85)
local CLIMB_MODE_MD  = ClimbPerformance.MODE_MD  -- Maximum range (550 km/h to 9450m, M=0.8)

-- Descent mode constants (same naming as climb for consistency)
local DESCENT_MODE_MKR = "mkr" -- Maximum cruise descent (steeper, faster)
local DESCENT_MODE_MD  = "md"  -- Maximum range descent (shallower, economical)

--- Get climb performance data for given altitude, weight, and mode
-- @param alt_m: target altitude in meters
-- @param weight_t: takeoff weight in tons
-- @param mode: climb mode ("mkr" or "md"), default "mkr"
-- @return: table { s = distance_km, t = time_min, q = fuel_kg } (values may be nil if not available)
function getClimbPerformance(alt_m, weight_t, mode)
    return ClimbPerformance.lookup(alt_m, weight_t, mode or CLIMB_MODE_MKR)
end

--- Get maximum climb altitude for given weight and mode
-- @param weight_t: takeoff weight in tons
-- @param mode: climb mode ("mkr" or "md"), default "mkr"
-- @return: maximum altitude in meters
function getMaxClimbAltitude(weight_t, mode)
    return ClimbPerformance.max_altitude(weight_t, mode or CLIMB_MODE_MKR)
end

--- Get climb distance to altitude (MKr mode only, since MD doesn't provide distance)
-- @param alt_m: target altitude in meters
-- @param weight_t: takeoff weight in tons
-- @return: distance in km, or nil if not available
function getClimbDistanceKm(alt_m, weight_t)
    local perf = getClimbPerformance(alt_m, weight_t, CLIMB_MODE_MKR)
    return perf.s
end

--- Get climb time to altitude
-- @param alt_m: target altitude in meters
-- @param weight_t: takeoff weight in tons
-- @param mode: climb mode ("mkr" or "md"), default "mkr"
-- @return: time in minutes
function getClimbTimeMin(alt_m, weight_t, mode)
    local perf = getClimbPerformance(alt_m, weight_t, mode)
    return perf.t
end

--- Get climb fuel to altitude
-- @param alt_m: target altitude in meters
-- @param weight_t: takeoff weight in tons
-- @param mode: climb mode ("mkr" or "md"), default "mkr"
-- @return: fuel in kg
function getClimbFuelKg(alt_m, weight_t, mode)
    local perf = getClimbPerformance(alt_m, weight_t, mode)
    return perf.q
end

--------------------------------------------------------------------------------
-- LEGACY CLIMB/DESCENT RATE TABLES (ft/min based, kept for compatibility)
--------------------------------------------------------------------------------

-- Tu-154B-2 climb rates by altitude band (ft/min)
-- Derived from flight manual Tables 5.2-1 and 5.2-2 (90t reference weight)

-- MKr mode: IAS 575 km/h (310 kt) to 9750m (32000 ft), then M=0.85
local CLIMB_RATES_MKR = {
    { alt_max = 10000, rate_fpm = 3500, ias_kts = 310 }, -- Initial climb (10000 ft ≈ 3048 m)
    { alt_max = 20000, rate_fpm = 2500, ias_kts = 310 }, -- Climb to FL200 (20000 ft ≈ 6096 m)
    { alt_max = 26000, rate_fpm = 2000, ias_kts = 310 }, -- Climb to FL260 (26000 ft ≈ 7925 m)
    { alt_max = 30000, rate_fpm = 1400, ias_kts = 310 }, -- Climb to FL300 (30000 ft ≈ 9144 m)
    { alt_max = 32000, rate_fpm = 1200, mach = 0.85 },   -- Mach transition (32000 ft ≈ 9754 m)
    { alt_max = 35000, rate_fpm = 900,  mach = 0.85 },   -- High climb (35000 ft ≈ 10668 m)
    { alt_max = 39000, rate_fpm = 800,  mach = 0.85 },   -- Near ceiling (39000 ft ≈ 11887 m)
}

-- MD mode: IAS 550 km/h (297 kt) to 9450m (31000 ft), then M=0.8
local CLIMB_RATES_MD = {
    { alt_max = 10000, rate_fpm = 3200, ias_kts = 297 }, -- Initial climb (10000 ft ≈ 3048 m)
    { alt_max = 20000, rate_fpm = 2200, ias_kts = 297 }, -- Climb to FL200 (20000 ft ≈ 6096 m)
    { alt_max = 26000, rate_fpm = 1800, ias_kts = 297 }, -- Climb to FL260 (26000 ft ≈ 7925 m)
    { alt_max = 31000, rate_fpm = 1400, ias_kts = 297 }, -- Climb to FL310 (31000 ft ≈ 9449 m)
    { alt_max = 33000, rate_fpm = 1100, mach = 0.80 },   -- Mach transition (33000 ft ≈ 10058 m)
    { alt_max = 35000, rate_fpm = 800,  mach = 0.80 },   -- High climb (35000 ft ≈ 10668 m)
    { alt_max = 39000, rate_fpm = 650,  mach = 0.80 },   -- Near ceiling (39000 ft ≈ 11887 m)
}

-- Default climb rates (MKr mode) for backward compatibility
local CLIMB_RATES = CLIMB_RATES_MKR

--- Get climb rates table for specified mode
--- @param mode: climb mode ("mkr" or "md"), default "mkr"
--- @return: climb rates table
local function getClimbRates(mode)
    if mode == CLIMB_MODE_MD then
        return CLIMB_RATES_MD
    else
        return CLIMB_RATES_MKR
    end
end

--- Get default ground speed for climb mode (in knots)
--- @param mode: climb mode ("mkr" or "md"), default "mkr"
--- @return: ground speed in knots
local function getClimbGroundSpeed(mode)
    if mode == CLIMB_MODE_MD then
        return 297  -- 550 km/h
    else
        return 310  -- 575 km/h
    end
end

-- Descent rates by altitude band (ft/min). Metric equivalents shown in comments (m/min and m/s, altitudes in meters).
local DESCENT_RATES = {
    { alt_min = 24000, rate_fpm = 800,  mach = 0.72 },   -- Initial descent from cruise (24000 ft ≈ 7315 m; 800 ft/min ≈ 243.8 m/min ≈ 4.06 m/s)
    { alt_min = 10000, rate_fpm = 2500, ias_kts = 290 }, -- Mid-altitude descent (10000 ft ≈ 3048 m; 2500 ft/min ≈ 762.0 m/min ≈ 12.70 m/s; 290 kt ≈ 537.1 km/h)
    { alt_min = 0,     rate_fpm = 1500, ias_kts = 250 }, -- Below FL100 (0 ft = 0 m; 1500 ft/min ≈ 457.2 m/min ≈ 7.62 m/s; 250 kt ≈ 463.0 km/h)
}

-- Standard cruise altitudes for Tu-154B-2
local CRUISE_ALTITUDES = {
    FL310 = 31000, -- Typical cruise (31000 ft ≈ 9.45 km)
    FL350 = 35000, -- High cruise    (35000 ft ≈ 10.67 km)
    FL390 = 39000, -- Max ceiling    (39000 ft ≈ 11.89 km)
}

--- Get average climb rate for altitude change
--- @param alt_from: starting altitude in feet
--- @param alt_to: ending altitude in feet
--- @param mode: climb mode ("mkr" or "md"), default "mkr"
--- @return: average climb rate in ft/min
local function getAverageClimbRate(alt_from, alt_to, mode)
    if alt_from >= alt_to then return 0 end

    local climb_rates = getClimbRates(mode)
    local total_alt = alt_to - alt_from
    local total_time = 0
    local current_alt = alt_from

    for _, band in ipairs(climb_rates) do
        if current_alt < band.alt_max and current_alt < alt_to then
            local band_top = math.min(band.alt_max, alt_to)
            local alt_in_band = band_top - current_alt
            total_time = total_time + (alt_in_band / band.rate_fpm)
            current_alt = band_top
        end
    end

    if total_time == 0 then return climb_rates[#climb_rates].rate_fpm end
    return total_alt / total_time
end

--- Get average descent rate for altitude change
--- @param alt_from:number starting altitude in feet (higher)
--- @param alt_to: ending altitude in feet (lower)
--- @return: average descent rate in ft/min (positive value)
local function getAverageDescentRate(alt_from, alt_to)
    if alt_from <= alt_to then return 0 end

    local total_alt = alt_from - alt_to
    local total_time = 0
    local current_alt = alt_from

    for _, band in ipairs(DESCENT_RATES) do
        if current_alt > band.alt_min and current_alt > alt_to then
            local band_bottom = math.max(band.alt_min, alt_to)
            local alt_in_band = current_alt - band_bottom
            total_time = total_time + (alt_in_band / band.rate_fpm)
            current_alt = band_bottom
        end
    end

    if total_time == 0 then return DESCENT_RATES[#DESCENT_RATES].rate_fpm end
    return total_alt / total_time
end

-- Calculate climb distance required (in NM)
-- @param alt_from: starting altitude in feet
-- @param alt_to: ending altitude in feet
-- @param ground_speed_kts: ground speed in knots (default based on mode)
-- @param mode: climb mode ("mkr" or "md"), default "mkr"
-- @return: distance in nautical miles
local function calcClimbDistance(alt_from, alt_to, ground_speed_kts, mode)
    mode = mode or CLIMB_MODE_MKR
    ground_speed_kts = ground_speed_kts or getClimbGroundSpeed(mode)
    if alt_from >= alt_to then return 0 end

    local alt_diff = alt_to - alt_from
    local avg_rate = getAverageClimbRate(alt_from, alt_to, mode)
    local time_min = alt_diff / avg_rate
    local distance_nm = (ground_speed_kts / 60) * time_min

    return distance_nm
end

-- Calculate descent distance required (in NM)
-- @param alt_from: starting altitude in feet (cruise)
-- @param alt_to: ending altitude in feet
-- @param ground_speed_kts: ground speed in knots (default 290)
-- @return: distance in nautical miles
local function calcDescentDistance(alt_from, alt_to, ground_speed_kts)
    ground_speed_kts = ground_speed_kts or 290
    if alt_from <= alt_to then return 0 end

    local alt_diff = alt_from - alt_to
    local avg_rate = getAverageDescentRate(alt_from, alt_to)
    local time_min = alt_diff / avg_rate
    local distance_nm = (ground_speed_kts / 60) * time_min

    return distance_nm
end

-- Calculate Top of Climb (T/C) position
-- @param waypoints: array of waypoint objects with lat, lon, altitude
-- @param departure_alt: departure airport elevation in feet
-- @param cruise_alt: target cruise altitude in feet
-- @param mode: climb mode ("mkr" or "md"), default "mkr"
-- @return: table with { distance_from_dep, waypoint_index, offset_in_leg, lat, lon } or nil
function calcTopOfClimb(waypoints, departure_alt, cruise_alt, mode)
    if #waypoints < 2 then return nil end

    departure_alt = departure_alt or 0
    cruise_alt = cruise_alt or 35000
    mode = mode or CLIMB_MODE_MKR

    local climb_dist_nm = calcClimbDistance(departure_alt, cruise_alt, nil, mode)
    local cumulative_dist = 0

    for i = 1, #waypoints - 1 do
        local wp1 = waypoints[i]
        local wp2 = waypoints[i + 1]

        if not wp1.lat or not wp1.lon or not wp2.lat or not wp2.lon then
            goto continue
        end

        local leg_dist_nm = calcGeodesicDistance(wp1.lat, wp1.lon, wp2.lat, wp2.lon)

        if cumulative_dist + leg_dist_nm >= climb_dist_nm then
            -- T/C is within this leg
            local offset_nm = climb_dist_nm - cumulative_dist
            local fraction = offset_nm / leg_dist_nm

            -- Interpolate position
            local tc_lat = wp1.lat + (wp2.lat - wp1.lat) * fraction
            local tc_lon = wp1.lon + (wp2.lon - wp1.lon) * fraction

            return {
                distance_from_dep = climb_dist_nm,
                waypoint_index = i,
                offset_in_leg_nm = offset_nm,
                offset_fraction = fraction,
                lat = tc_lat,
                lon = tc_lon,
                altitude = cruise_alt
            }
        end

        cumulative_dist = cumulative_dist + leg_dist_nm
        ::continue::
    end

    -- T/C beyond route (short route)
    return nil
end

-- Calculate Top of Descent (T/D) position
-- @param waypoints: array of waypoint objects with lat, lon, altitude
-- @param cruise_alt: cruise altitude in feet
-- @param destination_alt: destination airport elevation in feet
-- @return: table with { distance_to_dest, waypoint_index, offset_in_leg, lat, lon } or nil
function calcTopOfDescent(waypoints, cruise_alt, destination_alt)
    if #waypoints < 2 then return nil end

    cruise_alt = cruise_alt or 35000
    destination_alt = destination_alt or 0

    local descent_dist_nm = calcDescentDistance(cruise_alt, destination_alt)

    -- Calculate total route distance first
    local total_dist = 0
    local leg_distances = {}
    for i = 1, #waypoints - 1 do
        local wp1 = waypoints[i]
        local wp2 = waypoints[i + 1]
        if wp1.lat and wp1.lon and wp2.lat and wp2.lon then
            local d = calcGeodesicDistance(wp1.lat, wp1.lon, wp2.lat, wp2.lon)
            leg_distances[i] = d
            total_dist = total_dist + d
        else
            leg_distances[i] = 0
        end
    end

    -- T/D position from end
    local td_from_dest = descent_dist_nm
    local remaining_from_end = 0

    -- Walk backwards from destination
    for i = #waypoints - 1, 1, -1 do
        local leg_dist = leg_distances[i] or 0

        if remaining_from_end + leg_dist >= td_from_dest then
            -- T/D is within this leg
            local offset_from_end = td_from_dest - remaining_from_end
            local offset_from_start = leg_dist - offset_from_end
            local fraction = offset_from_start / leg_dist

            local wp1 = waypoints[i]
            local wp2 = waypoints[i + 1]

            -- Interpolate position
            local td_lat = wp1.lat + (wp2.lat - wp1.lat) * fraction
            local td_lon = wp1.lon + (wp2.lon - wp1.lon) * fraction

            return {
                distance_to_dest = td_from_dest,
                distance_from_dep = total_dist - td_from_dest,
                waypoint_index = i,
                offset_in_leg_nm = offset_from_start,
                offset_fraction = fraction,
                lat = td_lat,
                lon = td_lon,
                altitude = cruise_alt
            }
        end

        remaining_from_end = remaining_from_end + leg_dist
    end

    -- T/D beyond route start (short route)
    return nil
end

-- Calculate altitude at a waypoint given vertical profile
-- @param waypoints: array of waypoint objects with lat, lon
-- @param wp_index: index of waypoint to calculate altitude for
-- @param tc: top of climb result from calcTopOfClimb
-- @param td: top of descent result from calcTopOfDescent
-- @param departure_alt: departure airport elevation in feet
-- @param cruise_alt: cruise altitude in feet
-- @param destination_alt: destination airport elevation in feet
-- @param mode: climb mode ("mkr" or "md"), default "mkr"
-- @return: altitude in feet, phase ("climb", "cruise", "descent")
function calcAltitudeAtWaypoint(waypoints, wp_index, tc, td, departure_alt, cruise_alt, destination_alt, mode)
    if wp_index < 1 or wp_index > #waypoints then
        return nil, nil
    end

    departure_alt = departure_alt or 0
    cruise_alt = cruise_alt or 35000
    destination_alt = destination_alt or 0
    mode = mode or CLIMB_MODE_MKR

    -- Calculate cumulative distance to this waypoint
    local cumulative_dist = 0
    for i = 1, wp_index - 1 do
        local wp1 = waypoints[i]
        local wp2 = waypoints[i + 1]
        if wp1.lat and wp1.lon and wp2.lat and wp2.lon then
            cumulative_dist = cumulative_dist + calcGeodesicDistance(wp1.lat, wp1.lon, wp2.lat, wp2.lon)
        end
    end

    -- Determine phase and calculate altitude
    local tc_dist = tc and tc.distance_from_dep or 0
    local td_dist = td and td.distance_from_dep or 999999

    if cumulative_dist <= tc_dist then
        -- Climbing phase
        local climb_total = calcClimbDistance(departure_alt, cruise_alt, nil, mode)
        if climb_total > 0 then
            local fraction = cumulative_dist / climb_total
            local alt = departure_alt + (cruise_alt - departure_alt) * math.min(fraction, 1)
            return math.floor(alt), "climb"
        end
        return departure_alt, "climb"
    elseif cumulative_dist >= td_dist then
        -- Descending phase
        local descent_total = calcDescentDistance(cruise_alt, destination_alt)
        if descent_total > 0 then
            local dist_past_td = cumulative_dist - td_dist
            local fraction = dist_past_td / descent_total
            local alt = cruise_alt - (cruise_alt - destination_alt) * math.min(fraction, 1)
            return math.floor(alt), "descent"
        end
        return destination_alt, "descent"
    else
        -- Cruise phase
        return cruise_alt, "cruise"
    end
end

-- Calculate full vertical profile for flight plan
-- @param waypoints: array of waypoint objects with lat, lon, altitude (optional constraint)
-- @param departure_alt: departure airport elevation in feet
-- @param cruise_alt: target cruise altitude in feet (or nil to use highest waypoint constraint)
-- @param destination_alt: destination airport elevation in feet
-- @param mode: climb mode ("mkr" or "md"), default "mkr"
-- @return: table with tc, td, and waypoint_altitudes array
function calculateVerticalProfile(waypoints, departure_alt, cruise_alt, destination_alt, mode)
    if #waypoints < 2 then
        return { tc = nil, td = nil, waypoint_altitudes = {} }
    end

    departure_alt = departure_alt or 0
    destination_alt = destination_alt or 0
    mode = mode or CLIMB_MODE_MKR

    -- If no cruise altitude specified, try to infer from waypoint constraints
    if not cruise_alt then
        local max_constraint = 0
        for _, wp in ipairs(waypoints) do
            if wp.altitude and wp.altitude > max_constraint then
                max_constraint = wp.altitude
            end
        end
        cruise_alt = max_constraint > 0 and max_constraint or 35000
    end

    -- Calculate T/C and T/D
    local tc = calcTopOfClimb(waypoints, departure_alt, cruise_alt, mode)
    local td = calcTopOfDescent(waypoints, cruise_alt, destination_alt)

    -- Calculate altitude at each waypoint
    local waypoint_altitudes = {}
    for i, wp in ipairs(waypoints) do
        local alt, phase = calcAltitudeAtWaypoint(
            waypoints, i, tc, td,
            departure_alt, cruise_alt, destination_alt, mode
        )

        -- If waypoint has altitude constraint, check if reachable
        local constraint_met = true
        if wp.altitude and wp.altitude > 0 then
            if alt and math.abs(alt - wp.altitude) > 1000 then
                constraint_met = false
            end
            -- Use constraint altitude if specified
            alt = wp.altitude
        end

        waypoint_altitudes[i] = {
            altitude = alt,
            phase = phase,
            constraint = wp.altitude,
            constraint_met = constraint_met
        }
    end

    return {
        tc = tc,
        td = td,
        cruise_alt = cruise_alt,
        departure_alt = departure_alt,
        destination_alt = destination_alt,
        climb_mode = mode,
        waypoint_altitudes = waypoint_altitudes
    }
end

-- Format altitude for display
-- @param alt_ft: altitude in feet
-- @param use_fl: if true, format as flight level above transition altitude
-- @param transition_alt: transition altitude (default 10000)
-- @return: formatted string (e.g., "FL350" or "8500")
function formatAltitude(alt_ft, use_fl, transition_alt)
    if not alt_ft then return "" end

    transition_alt = transition_alt or 10000

    if use_fl ~= false and alt_ft >= transition_alt then
        local fl = math.floor(alt_ft / 100 + 0.5)
        return string.format("FL%03d", fl)
    else
        return string.format("%d", math.floor(alt_ft))
    end
end

-- Parse altitude string to feet
-- @param alt_str: altitude string (e.g., "FL350", "35000", "A250")
-- @return: altitude in feet or nil
function parseAltitude(alt_str)
    if not alt_str or alt_str == "" then return nil end

    -- Trim whitespace
    alt_str = string.match(alt_str, "^%s*(.-)%s*$") or ""

    -- Flight level format: FL350 -> 35000
    local fl = string.match(alt_str, "^[Ff][Ll](%d+)$")
    if fl then
        return tonumber(fl) * 100
    end

    -- Altitude format with A prefix: A250 -> 25000
    local a_alt = string.match(alt_str, "^[Aa](%d+)$")
    if a_alt then
        return tonumber(a_alt) * 100
    end

    -- Plain number
    local num = tonumber(alt_str)
    if num then
        -- If small number, assume it's hundreds of feet
        if num < 1000 then
            return num * 100
        end
        return num
    end

    return nil
end

-- Export functions to global scope (for SASL include())
_G.calcTopOfClimb = calcTopOfClimb
_G.calcTopOfDescent = calcTopOfDescent
_G.calcAltitudeAtWaypoint = calcAltitudeAtWaypoint
_G.calculateVerticalProfile = calculateVerticalProfile
_G.calcClimbDistance = calcClimbDistance
_G.calcDescentDistance = calcDescentDistance
_G.formatAltitude = formatAltitude
_G.parseAltitude = parseAltitude
_G.getClimbRates = getClimbRates
_G.getClimbGroundSpeed = getClimbGroundSpeed

-- Export new metric climb performance functions (from flight manual tables)
_G.getClimbPerformance = getClimbPerformance
_G.getMaxClimbAltitude = getMaxClimbAltitude
_G.getClimbDistanceKm = getClimbDistanceKm
_G.getClimbTimeMin = getClimbTimeMin
_G.getClimbFuelKg = getClimbFuelKg

-- Export climb mode constants
_G.CLIMB_MODE_MKR = CLIMB_MODE_MKR
_G.CLIMB_MODE_MD = CLIMB_MODE_MD
