-- Great-circle distance helpers for the EFB flight plan.
local FlightPlanDistance = {}

local EARTH_RADIUS_KM = 6371.0

local function coordinate(value)
    value = tonumber(value)
    return value and value == value and value or nil
end

function FlightPlanDistance.from_waypoints(waypoints)
    if type(waypoints) ~= "table" or #waypoints < 2 then
        return nil
    end

    local total_km = 0
    for index = 1, #waypoints - 1 do
        local start = waypoints[index]
        local finish = waypoints[index + 1]
        local lat1 = coordinate(start and start.lat)
        local lon1 = coordinate(start and start.lon)
        local lat2 = coordinate(finish and finish.lat)
        local lon2 = coordinate(finish and finish.lon)
        if not (lat1 and lon1 and lat2 and lon2) then
            return nil
        end

        lat1 = math.rad(lat1)
        lon1 = math.rad(lon1)
        lat2 = math.rad(lat2)
        lon2 = math.rad(lon2)
        local dlon = lon2 - lon1
        local numerator = math.sqrt(
            (math.cos(lat2) * math.sin(dlon)) ^ 2 +
            (math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(dlon)) ^ 2
        )
        local denominator = math.sin(lat1) * math.sin(lat2) + math.cos(lat1) * math.cos(lat2) * math.cos(dlon)
        total_km = total_km + math.atan2(numerator, denominator) * EARTH_RADIUS_KM
    end

    if total_km <= 0 then
        return nil
    end
    return math.floor(total_km + 0.5)
end

function FlightPlanDistance.effective_main_distance(manual_distance, derive_from_flight_plan, flight_plan_distance)
    manual_distance = tonumber(manual_distance) or 0
    flight_plan_distance = tonumber(flight_plan_distance) or 0
    if derive_from_flight_plan and flight_plan_distance > 0 then
        return flight_plan_distance, true
    end
    return manual_distance, false
end

return FlightPlanDistance
