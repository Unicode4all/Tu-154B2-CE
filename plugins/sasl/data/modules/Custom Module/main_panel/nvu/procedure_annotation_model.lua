-- Pure chart-style procedure annotation model.

local M = {}

local NM_TO_KM = 1.852
local FT_TO_M = 0.3048

local function upper(value)
    return string.upper(tostring(value or "")):gsub("^%s+", ""):gsub("%s+$", "")
end

local function trim(value)
    return tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function valid_point(point)
    return point and tonumber(point.lat) and tonumber(point.lon)
end

local DUPLICATE_CALLOUT_KM = 1.0
local EARTH_RADIUS_KM = 6371.0

-- Equirectangular distance; plenty for "is this the same fix" at sub-km scale.
local function approx_distance_km(a, b)
    local lat1, lat2 = math.rad(tonumber(a.lat)), math.rad(tonumber(b.lat))
    local dlon = math.rad(tonumber(b.lon) - tonumber(a.lon)) * math.cos((lat1 + lat2) * 0.5)
    local dlat = lat2 - lat1
    return math.sqrt(dlat * dlat + dlon * dlon) * EARTH_RADIUS_KM
end

local function copy_point(point)
    if not valid_point(point) then
        return nil
    end
    return { lat = tonumber(point.lat), lon = tonumber(point.lon) }
end

local function leg_endpoint(leg)
    if valid_point(leg and leg.contextLabelPoint) then
        return copy_point(leg.contextLabelPoint)
    end
    if valid_point(leg and leg.endPoint) then
        return copy_point(leg.endPoint)
    end
    local points = leg and leg.geometry and leg.geometry.points or {}
    return copy_point(points[#points])
end

-- Metric first, feet (or the flight level token) in parentheses: "1219 m (4000')".
local function metres(feet)
    return math.floor(feet * FT_TO_M + 0.5)
end

local function secondary_altitude(raw, feet)
    raw = upper(raw)
    if string.match(raw, "^FL%d+$") then
        return raw
    end
    return string.format("%d'", math.floor(feet + 0.5))
end

local function format_altitude_value(raw, feet)
    feet = tonumber(feet)
    if not feet then
        return nil
    end
    return string.format("%d m (%s)", metres(feet), secondary_altitude(raw, feet))
end

function M.formatAltitudeConstraint(constraints)
    constraints = constraints or {}
    local first = format_altitude_value(constraints.altitude1Raw, constraints.altitude1)
    local second = format_altitude_value(constraints.altitude2Raw, constraints.altitude2)
    if not first and not second then
        return nil
    end

    local descriptor = upper(constraints.altitudeDescriptor)
    if first and second and tonumber(constraints.altitude1) == tonumber(constraints.altitude2) then
        second = nil
    end
    if descriptor == "+" then
        return "≥ " .. (first or second)
    end
    if descriptor == "-" then
        return "≤ " .. (first or second)
    end
    if descriptor == "B" and first and second then
        local low, low_raw = tonumber(constraints.altitude1) or 0, constraints.altitude1Raw
        local high, high_raw = tonumber(constraints.altitude2) or 0, constraints.altitude2Raw
        if low > high then
            low, high, low_raw, high_raw = high, low, high_raw, low_raw
        end
        return string.format("%d–%d m (%s–%s)", metres(low), metres(high),
            secondary_altitude(low_raw, low), secondary_altitude(high_raw, high))
    end
    if first and not second then
        return first
    end
    if second and not first then
        return second
    end
    return string.format("%s / %s%s", first, second, descriptor ~= "" and (" [" .. descriptor .. "]") or "")
end

function M.formatSpeedConstraint(constraints)
    local knots = tonumber(constraints and constraints.speedLimit)
    if not knots then
        return nil
    end
    return string.format("%d km/h (%d kt)",
        math.floor(knots * NM_TO_KM + 0.5),
        math.floor(knots + 0.5))
end

function M.formatDistance(distance_nm)
    distance_nm = tonumber(distance_nm)
    if not distance_nm then
        return nil
    end
    return string.format("%.1f km (%.1f NM)", distance_nm * NM_TO_KM, distance_nm)
end

function M.formatDme(radial, radius_nm, navaid)
    radial = tonumber(radial)
    radius_nm = tonumber(radius_nm)
    if not radial or not radius_nm then
        return nil
    end
    local suffix = upper(navaid)
    return string.format("R%03d  %.1f km (%.1f NM)%s",
        math.floor((radial % 360) + 0.5) % 360,
        radius_nm * NM_TO_KM,
        radius_nm,
        suffix ~= "" and ("  " .. suffix) or "")
end

function M.detailLevel(range_km)
    range_km = tonumber(range_km) or math.huge
    if range_km <= 150 then
        return "detail"
    end
    if range_km <= 400 then
        return "standard"
    end
    return "overview"
end

local ROLE_PRIORITY = {
    MAPt = 100,
    FAF = 95,
    HOLD = 90,
    IAF = 85,
    IF = 80,
}

local OVERVIEW_ROLE = {
    MAPt = true,
    FAF = true,
    HOLD = true,
    IAF = true,
}

local function callout_priority(leg, class)
    local priority = ROLE_PRIORITY[leg.role] or 45
    if class == "active" then
        priority = priority + 20
    elseif class == "missed" then
        priority = priority + 10
    end
    if M.formatAltitudeConstraint(leg.constraints) or M.formatSpeedConstraint(leg.constraints) then
        priority = priority + 5
    end
    return priority
end

local function build_callout(leg, class, level)
    local role = leg.role
    local altitude = M.formatAltitudeConstraint(leg.constraints)
    local speed = M.formatSpeedConstraint(leg.constraints)
    if level == "overview" and not OVERVIEW_ROLE[role] then
        return nil
    end
    if level ~= "overview" and not role and not altitude and not speed then
        return nil
    end

    local anchor = leg_endpoint(leg)
    if not anchor then
        return nil
    end

    local ident = upper(leg.fix)
    local title = role and (role .. (ident ~= "" and ("  " .. ident) or "")) or ident
    if title == "" then
        title = upper(leg.pathTerminator)
    end
    local lines = { title }
    if level ~= "overview" then
        if altitude then
            lines[#lines + 1] = altitude
        end
        if speed then
            lines[#lines + 1] = speed
        end
        if leg.contextLabel and trim(leg.contextLabel) ~= "" then
            lines[#lines + 1] = leg.contextLabel
        end
    end

    return {
        kind = "callout",
        anchor = anchor,
        lines = lines,
        role = role,
        priority = callout_priority(leg, class),
        class = class,
        context = class == "context",
        leg = leg,
    }
end

local function published_leg_text(leg)
    local raw = leg.raw or {}
    local path = upper(leg.pathTerminator or raw.pathTerminator)
    local parts = {}
    local course = not (leg.flags and leg.flags.courseDerived) and tonumber(raw.course) or nil
    if course and path ~= "AF" and path ~= "RF" and path ~= "IF" then
        local prefix = (path == "HA" or path == "HF" or path == "HM") and "INB " or ""
        parts[#parts + 1] = string.format("%s%03d M", prefix, math.floor((course % 360) + 0.5) % 360)
    end
    local distance = M.formatDistance(raw.distance)
    if distance then
        parts[#parts + 1] = distance
    end
    if #parts == 0 then
        return nil
    end
    return table.concat(parts, "  ")
end

local function midpoint_segment(points, fraction)
    if #points < 2 then
        return nil
    end
    local index = math.max(1, math.min(#points - 1, math.floor((#points - 1) * fraction) + 1))
    if not valid_point(points[index]) or not valid_point(points[index + 1]) then
        return nil
    end
    return {
        from = copy_point(points[index]),
        to = copy_point(points[index + 1]),
        anchor = {
            lat = (points[index].lat + points[index + 1].lat) * 0.5,
            lon = (points[index].lon + points[index + 1].lon) * 0.5,
        },
    }
end

local function append_leg_annotations(result, leg, class, level)
    local points = leg.geometry and leg.geometry.points or {}
    if level ~= "overview" or class ~= "context" then
        local fractions = leg.role == "HOLD" and { 0.15, 0.65 } or { 0.5 }
        for _, fraction in ipairs(fractions) do
            local sample = midpoint_segment(points, fraction)
            if sample then
                sample.kind = "arrow"
                sample.priority = class == "active" and 70 or (class == "missed" and 60 or 35)
                sample.class = class
                sample.context = class == "context"
                sample.leg = leg
                result[#result + 1] = sample
            end
        end
    end

    if level == "detail" and class ~= "context" then
        local text = published_leg_text(leg)
        local sample = text and midpoint_segment(points, 0.5) or nil
        if sample then
            result[#result + 1] = {
                kind = "leg_text",
                anchor = sample.anchor,
                lines = { text },
                priority = class == "active" and 65 or 55,
                class = class,
                context = false,
                leg = leg,
            }
        end
    end
end

function M.buildForRoute(route, opts)
    route = route or {}
    opts = opts or {}
    local level = M.detailLevel(opts.rangeKm)
    local result = {}

    local function collect(legs, class)
        for _, leg in ipairs(legs or {}) do
            local callout = build_callout(leg, class, level)
            if callout then
                result[#result + 1] = callout
            end
            append_leg_annotations(result, leg, class, level)
        end
    end

    collect(route.contextLegs, "context")
    collect(route.legs, "active")
    collect(route.missedApproach, "missed")

    table.sort(result, function(a, b)
        return (a.priority or 0) > (b.priority or 0)
    end)

    -- A fix may be present both as an alternate-transition IF marker and as
    -- an endpoint of another normalized leg, e.g. a runway transition's CF
    -- ending at the common route's IF. Constructed endpoints land a little off
    -- the published fix, so callouts for the same fix within
    -- DUPLICATE_CALLOUT_KM are one callout: keep the highest-priority one,
    -- while retaining all route arrows.
    local deduplicated = {}
    local seen_callouts = {}
    for _, annotation in ipairs(result) do
        if annotation.kind == "callout" and valid_point(annotation.anchor) then
            local ident = upper(annotation.leg and annotation.leg.fix)
            local identity = ident ~= "" and ident or table.concat(annotation.lines or {}, "\n")
            local anchors = seen_callouts[identity]
            if not anchors then
                anchors = {}
                seen_callouts[identity] = anchors
            end
            local duplicate = false
            for _, other in ipairs(anchors) do
                if approx_distance_km(other, annotation.anchor) <= DUPLICATE_CALLOUT_KM then
                    duplicate = true
                    break
                end
            end
            if not duplicate then
                anchors[#anchors + 1] = annotation.anchor
                deduplicated[#deduplicated + 1] = annotation
            end
        else
            deduplicated[#deduplicated + 1] = annotation
        end
    end
    return {
        detailLevel = level,
        annotations = deduplicated,
    }
end

return M
