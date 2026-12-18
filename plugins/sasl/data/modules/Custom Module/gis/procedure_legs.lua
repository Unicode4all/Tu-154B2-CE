-- gis/procedure_legs.lua: CIFP procedure leg normalization and preview geometry

local M = {}

local geodesic = request("gis/geodesic.lua")
local format_dme_fix_label

local NM_TO_KM = 1.852
local DEFAULT_VECTOR_NM = 25
local DEFAULT_ALTITUDE_VECTOR_NM = 6
local DEFAULT_HOLD_NM = 4
local DEFAULT_TURN_RADIUS_NM = 1.5
local MAX_PREVIEW_LEG_KM = 1200

local OPEN_ENDED_TERMINATORS = {
    CA = true,
    CD = true,
    CI = true,
    CR = true,
    FM = true,
    VA = true,
    VD = true,
    VI = true,
    VM = true,
    VR = true,
}

local ARC_TERMINATORS = {
    AF = true,
    RF = true,
}

local HOLD_TERMINATORS = {
    HA = true,
    HF = true,
    HM = true,
}

local COURSE_DISTANCE_TERMINATORS = {
    CA = true,
    CD = true,
    FA = true,
    FC = true,
    FD = true,
    FM = true,
    VA = true,
    VD = true,
    VI = true,
    VM = true,
    VR = true,
}

local function upper(value)
    return string.upper(tostring(value or "")):gsub("^%s+", ""):gsub("%s+$", "")
end

local function cifp_decimal(value)
    local n = tonumber(value)
    if not n then
        return nil
    end
    if type(value) == "string" then
        local text = upper(value)
        local unsigned = text:gsub("^[+-]", "")
        if not string.find(unsigned, "%.") and string.match(unsigned, "^%d%d%d+") then
            return n / 10
        end
    end
    return n
end

local function cifp_course(value)
    -- cifp_decimal already converts the raw tenths encoding (e.g. "0730" -> 73.0),
    -- so the value handed to us is already in degrees. A second ">= 360" division
    -- here would corrupt a legitimate 360.0 (north) course into 36.0.
    local n = cifp_decimal(value)
    if not n then
        return nil
    end
    return n % 360
end

local function cifp_nm(value)
    return cifp_decimal(value)
end

local function normalize_runway(value)
    local original = upper(value)
    local had_prefix = string.match(original, "^RUNWAY") or string.match(original, "^RWY") or
        string.match(original, "^RW")
    value = original:gsub("^RUNWAY", ""):gsub("^RWY", ""):gsub("^RW", ""):gsub("%s+", "")
    if not had_prefix and not string.match(value, "^%d%d?[LRC]?$") then
        return ""
    end
    value = value:gsub("[^0-9LRC]", "")
    if value == "" then
        return ""
    end
    return "RW" .. value
end

local function valid_point(point)
    return point and tonumber(point.lat) and tonumber(point.lon)
end

local function distance_km(a, b)
    if not valid_point(a) or not valid_point(b) then
        return nil
    end
    return geodesic.haversineDistance(a.lat, a.lon, b.lat, b.lon)
end

local function copy_point(point)
    if not valid_point(point) then
        return nil
    end
    return {
        lat = tonumber(point.lat),
        lon = tonumber(point.lon),
        ident = point.ident,
        source = point.source,
        dmeRadial = point.dmeRadial,
        dmeRadiusNm = point.dmeRadiusNm,
        dmeNavaid = point.dmeNavaid,
        chartMarker = point.chartMarker,
    }
end

local function destination(point, course, distance_nm)
    if not valid_point(point) then
        return nil
    end
    course = tonumber(course) or 0
    distance_nm = tonumber(distance_nm) or DEFAULT_VECTOR_NM
    local lat, lon = geodesic.destinationPoint(point.lat, point.lon, course, distance_nm * NM_TO_KM)
    return { lat = lat, lon = lon }
end

local function magnetic_variation_east(point, opts)
    if not valid_point(point) then
        return 0
    end

    if opts and type(opts.getMagneticVariationEast) == "function" then
        return tonumber(opts.getMagneticVariationEast(point.lat, point.lon)) or 0
    end
    if opts and tonumber(opts.magneticVariationEast) then
        return tonumber(opts.magneticVariationEast)
    end
    if opts and opts.disableSaslLookup then
        return 0
    end

    -- X-Plane/SASL reports easterly variation with the opposite sign used by
    -- the conventional true = magnetic + east-variation formula.
    return -sasl.getMagneticVariation(point.lat, point.lon)
end

local function magnetic_to_true(course, point, opts)
    course = cifp_course(course)
    if not course then
        return nil
    end
    return (course + magnetic_variation_east(point, opts)) % 360
end

local function line_geometry(points, flags)
    local clean = {}
    for _, point in ipairs(points or {}) do
        if valid_point(point) then
            clean[#clean + 1] = {
                lat = tonumber(point.lat),
                lon = tonumber(point.lon),
                ident = point.ident,
                source = point.source,
                dmeRadial = point.dmeRadial,
                dmeRadiusNm = point.dmeRadiusNm,
                dmeNavaid = point.dmeNavaid,
                chartMarker = point.chartMarker,
            }
        end
    end

    local bbox = nil
    for _, point in ipairs(clean) do
        if not bbox then
            bbox = { minLat = point.lat, maxLat = point.lat, minLon = point.lon, maxLon = point.lon }
        else
            bbox.minLat = math.min(bbox.minLat, point.lat)
            bbox.maxLat = math.max(bbox.maxLat, point.lat)
            bbox.minLon = math.min(bbox.minLon, point.lon)
            bbox.maxLon = math.max(bbox.maxLon, point.lon)
        end
    end

    return {
        type = #clean > 1 and "line" or "point",
        points = clean,
        bbox = bbox,
        flags = flags or {},
    }
end

local function resolve_from_context(ident, context, record)
    ident = upper(ident)
    if ident == "" then
        return nil
    end

    local runway = normalize_runway(ident)
    if runway ~= "" and context and context.airport and context.airport.runways then
        local rwy = context.airport.runways[runway]
        if rwy and rwy.latitude and rwy.longitude then
            return { lat = rwy.latitude, lon = rwy.longitude, ident = runway, source = "runway" }
        end
    end

    if context and context.fixIndex then
        local point = context.fixIndex[ident]
        if valid_point(point) then
            local copy = copy_point(point)
            copy.ident = copy.ident or ident
            copy.source = copy.source or "context"
            return copy
        end
    end

    if record and record.latitude and record.longitude then
        return { lat = record.latitude, lon = record.longitude, ident = ident, source = "record" }
    end

    return nil
end

local function lookup_reference_point(context)
    return (context and (context.referencePoint or context.lookupPoint or context.startPoint)) or nil
end

local function find_nav_aid_near(ident, nav_type, reference)
    if reference and reference.lat and reference.lon then
        return findNavAid(nil, ident, reference.lat, reference.lon, nil, nav_type)
    end
    return findNavAid(nil, ident, nil, nil, nil, nav_type)
end

local function resolve_with_sasl(ident, record, context, opts)
    ident = upper(ident)
    if ident == "" then
        return nil
    end

    local reference = lookup_reference_point(context)
    local nav_types = { NAV_FIX, NAV_VOR, NAV_NDB, NAV_AIRPORT }
    local section = upper(record and record.fixSection or "")
    local subsection = upper(record and record.fixSubsection or "")
    if subsection == "B" then
        nav_types = { NAV_NDB, NAV_FIX, NAV_VOR, NAV_AIRPORT }
    elseif section == "D" or subsection == "V" then
        nav_types = { NAV_VOR, NAV_FIX, NAV_NDB, NAV_AIRPORT }
    elseif string.sub(ident, 1, 2) == "RW" then
        nav_types = { NAV_AIRPORT, NAV_FIX, NAV_VOR, NAV_NDB }
    end

    for _, nav_type in ipairs(nav_types) do
        if nav_type then
            local ref = find_nav_aid_near(ident, nav_type, reference)
            if ref and ref ~= NAV_NOT_FOUND then
                local _, lat, lon, _, _, _, id = getNavAidInfo(ref)
                if lat and lon and upper(id) == ident then
                    local candidate = { lat = lat, lon = lon, ident = ident, source = "xplane" }

                    -- Reject duplicate global idents that are nowhere near this procedure.
                    -- Keep this generous: 300 km is enough for terminal/approach procedures.
                    if valid_point(reference) then
                        local d = distance_km(reference, candidate)
                        if not (d and d > tonumber(opts and opts.maxLookupDistanceKm or 300)) then
                            return candidate
                        end
                    else
                        return candidate
                    end
                end
            end
        end
    end

    return nil
end

local function resolve_fix(ident, context, record, opts)
    opts = opts or {}
    ident = upper(ident)
    if ident == "" then
        return nil
    end

    if type(opts.resolveFix) == "function" then
        local point = opts.resolveFix(ident, record, context)
        if valid_point(point) then
            local copy = copy_point(point)
            copy.ident = copy.ident or ident
            copy.source = copy.source or "resolver"
            return copy
        end
    end

    local point = resolve_from_context(ident, context, record)
    if point then
        return point
    end

    if opts.disableSaslLookup then
        return nil
    end

    return resolve_with_sasl(ident, record, context, opts)
end

local function lookup_record_for(source, section, subsection)
    local record = {}
    for key, value in pairs(source or {}) do
        record[key] = value
    end
    record.fixSection = upper(section)
    record.fixSubsection = upper(subsection)
    return record
end

local function resolve_recommended_navaid(record, context, opts)
    if not (record and record.recommendedNavaidIdent) then
        return nil
    end
    return resolve_fix(record.recommendedNavaidIdent, context, lookup_record_for(
        record,
        record.recommendedNavaidSection,
        record.recommendedNavaidSubsection
    ), opts)
end

local function dme_point_from_center(center, radial, distance_nm, ident, opts)
    local bearing = cifp_course(radial)
    distance_nm = cifp_nm(distance_nm)
    if not valid_point(center) or not distance_nm or not bearing then
        return nil
    end

    local true_bearing = magnetic_to_true(bearing, center, opts)
    local point = destination(center, true_bearing, distance_nm)
    if point then
        point.ident = upper(ident)
        point.source = "dme"
        point.dmeRadial = bearing
        point.dmeRadialTrue = true_bearing
        point.dmeRadiusNm = distance_nm
        point.dmeNavaid = upper(center.ident)
    end
    return point
end

local function resolve_dme_fix(record, context, opts, radial)
    if not record then
        return nil
    end

    if not tonumber(record.rho) or not tonumber(radial) then
        return nil
    end

    return dme_point_from_center(
        resolve_recommended_navaid(record, context, opts),
        radial,
        record.rho,
        record.fixIdent,
        opts
    )
end

local function has_dme_coordinates(record)
    return record
        and upper(record.recommendedNavaidIdent) ~= ""
        and tonumber(record.rho)
        and (tonumber(record.theta) or tonumber(record.course))
end

local function resolve_record_fix(record, context, opts)
    -- Procedure-coded DME fixes like D020L/D291L/CD14R should be built
    -- from recommended navaid + radial + DME, not looked up globally first.
    if has_dme_coordinates(record) then
        local radial = record.theta

        if ARC_TERMINATORS[upper(record.pathTerminator)] then
            radial = record.theta
        end

        local point = resolve_dme_fix(record, context, opts, radial)
        if point then
            return point
        end
    end

    local point = resolve_fix(record.fixIdent, context, record, opts)
    if point then
        return point
    end

    point = resolve_fix(record.recommendedNavaidIdent, context, record, opts)
    if point then
        return point
    end

    return nil
end

local function resolve_center_fix(record, context, opts)
    local point = resolve_fix(record.centerFixIdent, context, lookup_record_for(
        record,
        record.centerFixSection,
        record.centerFixSubsection
    ), opts)
    if point then
        return point
    end
    return resolve_recommended_navaid(record, context, opts)
end

local function build_direct_geometry(start_point, end_point, path_terminator)
    if valid_point(start_point) and valid_point(end_point) and
        (start_point.lat ~= end_point.lat or start_point.lon ~= end_point.lon) then
        local segments = geodesic.getArcSegments(start_point.lat, start_point.lon, end_point.lat, end_point.lon)
        local points = geodesic.subdivideGreatCircle(
            start_point.lat,
            start_point.lon,
            end_point.lat,
            end_point.lon,
            segments
        )
        if #points > 0 then
            points[1] = copy_point(start_point) or points[1]
            points[#points] = copy_point(end_point) or points[#points]
        end
        return line_geometry(points, { pathTerminator = path_terminator })
    end

    return line_geometry({ end_point or start_point }, { pathTerminator = path_terminator })
end

local function bearing_from_center(center, point)
    if not valid_point(center) or not valid_point(point) then
        return nil
    end
    return geodesic.initialBearing(center.lat, center.lon, point.lat, point.lon)
end

local function add_turn_step(angle, end_angle, clockwise)
    if clockwise then
        if end_angle < angle then
            end_angle = end_angle + 360
        end
        return 10, end_angle
    end
    if end_angle > angle then
        end_angle = end_angle - 360
    end
    return -10, end_angle
end

local function build_arc_geometry(center, start_point, end_point, record)
    if not valid_point(center) or not valid_point(start_point) or not valid_point(end_point) then
        return nil
    end

    local radius_nm = cifp_nm(record.rho)
    local radius_km = radius_nm and radius_nm * NM_TO_KM or
        geodesic.haversineDistance(center.lat, center.lon, start_point.lat, start_point.lon)
    if radius_km <= 0.01 then
        return nil
    end

    local start_angle = bearing_from_center(center, start_point)
    local end_angle = bearing_from_center(center, end_point)
    if not start_angle or not end_angle then
        return nil
    end

    local clockwise = upper(record.turnDirection) ~= "L"
    local step, normalized_end = add_turn_step(start_angle, end_angle, clockwise)
    step = step > 0 and 2 or -2
    local points = { copy_point(start_point) }
    local angle = start_angle + step
    local guard = 0

    while (clockwise and angle < normalized_end) or ((not clockwise) and angle > normalized_end) do
        guard = guard + 1
        if guard > 180 then
            break
        end
        local wrapped = angle % 360
        local lat, lon = geodesic.destinationPoint(center.lat, center.lon, wrapped, radius_km)
        points[#points + 1] = { lat = lat, lon = lon }
        angle = angle + step
    end
    points[#points + 1] = copy_point(end_point)

    local flags = {
        pathTerminator = upper(record.pathTerminator),
        arcCenter = { lat = center.lat, lon = center.lon },
        arcRadiusNm = radius_km / NM_TO_KM,
        arcNavaid = upper(record.recommendedNavaidIdent) ~= "" and upper(record.recommendedNavaidIdent) or
            upper(record.centerFixIdent),
        turnDirection = upper(record.turnDirection),
        arcStartIdent = upper((start_point and start_point.ident) or record.arcStartIdent),
        arcEndIdent = upper((end_point and end_point.ident) or record.fixIdent),
        arcStartRadial = cifp_course(record.course),
        arcEndRadial = cifp_course(record.theta),
    }

    local sweep = math.abs(normalized_end - start_angle)
    flags.arcSweepDegrees = sweep

    return line_geometry(points, flags)
end

local point_to_xy
local xy_to_point

local function build_hold_geometry(fix_point, record, opts)
    if not valid_point(fix_point) then
        return nil
    end

    -- Published hold courses are magnetic; a course taken from the drawn track is already true
    local inbound
    if record.courseIsTrue then
        inbound = cifp_course(record.course) or 0
    else
        inbound = magnetic_to_true(record.course, fix_point, opts) or 0
    end
    local outbound = (inbound + 180) % 360
    local turn_right = upper(record.turnDirection) ~= "L"
    -- The outbound leg lies on the turning side of the inbound track: right of it for
    -- right-hand holds
    local offset_course = (inbound + (turn_right and 90 or -90)) % 360
    local turn_radius_nm = 1.5
    local turn_diameter_nm = turn_radius_nm * 2
    local out = destination(fix_point, outbound, DEFAULT_HOLD_NM)
    local out_offset = destination(out, offset_course, turn_diameter_nm)
    local fix_offset = destination(fix_point, offset_course, turn_diameter_nm)

    local function append_line(points, from_point, to_point, segments, include_first)
        if include_first then
            points[#points + 1] = copy_point(from_point)
        end
        local bearing = geodesic.initialBearing(from_point.lat, from_point.lon, to_point.lat, to_point.lon)
        local distance = geodesic.haversineDistance(from_point.lat, from_point.lon, to_point.lat, to_point.lon)
        for step = 1, segments do
            local t = step / segments
            local lat, lon = geodesic.destinationPoint(from_point.lat, from_point.lon, bearing, distance * t)
            points[#points + 1] = { lat = lat, lon = lon }
        end
    end

    local function append_semicircle(points, start_point, end_point, segments)
        local diameter_km = geodesic.haversineDistance(
            start_point.lat,
            start_point.lon,
            end_point.lat,
            end_point.lon
        )
        local center_bearing = geodesic.initialBearing(
            start_point.lat,
            start_point.lon,
            end_point.lat,
            end_point.lon
        )
        local center_lat, center_lon = geodesic.destinationPoint(
            start_point.lat,
            start_point.lon,
            center_bearing,
            diameter_km * 0.5
        )
        local radius_km = geodesic.haversineDistance(
            center_lat,
            center_lon,
            start_point.lat,
            start_point.lon
        )
        local start_radial = geodesic.initialBearing(
            center_lat,
            center_lon,
            start_point.lat,
            start_point.lon
        )
        -- Drawn from the fix outward along the inbound line, so the turns run the other way
        -- round from the ones flown
        local sweep = turn_right and -180 or 180

        for step = 1, segments do
            local t = step / segments
            local lat, lon = geodesic.destinationPoint(
                center_lat,
                center_lon,
                (start_radial + sweep * t) % 360,
                radius_km
            )
            points[#points + 1] = { lat = lat, lon = lon }
        end
        points[#points] = copy_point(end_point)
    end

    local points = {}
    append_line(points, fix_point, out, 8, true)
    append_semicircle(points, out, out_offset, 18)
    append_line(points, out_offset, fix_offset, 8, false)
    append_semicircle(points, fix_offset, fix_point, 18)

    return line_geometry(points, {
        pathTerminator = upper(record.pathTerminator),
        hold = true,
        turnDirection = turn_right and "R" or "L",
    })
end

local function build_procedure_turn_geometry(start_point, fix_point, record)
    if not valid_point(start_point) or not valid_point(fix_point) then
        return build_direct_geometry(start_point, fix_point, upper(record.pathTerminator))
    end

    local course = tonumber(record.course)
    if not course then
        course = geodesic.initialBearing(start_point.lat, start_point.lon, fix_point.lat, fix_point.lon)
    end
    local outbound = (course + 180) % 360
    local turn_right = upper(record.turnDirection) ~= "L"
    local outbound_point = destination(fix_point, outbound, record.distance or 6)
    local offset_point = destination(outbound_point, outbound + (turn_right and 45 or -45), 3)

    return line_geometry({
        start_point,
        fix_point,
        outbound_point,
        offset_point,
        fix_point,
    }, {
        pathTerminator = "PI",
        procedureTurn = true,
        turnDirection = turn_right and "R" or "L",
    })
end

local function make_end_by_course(start_point, record, default_nm)
    if not valid_point(start_point) then
        return nil
    end

    local course = cifp_course(record.course) or cifp_course(record.theta) or 0
    local distance_nm = cifp_nm(record.distance) or cifp_nm(record.rho) or default_nm or DEFAULT_VECTOR_NM

    return destination(start_point, course, distance_nm)
end

local function suspicious_preview_span(start_point, end_point, opts)
    if not valid_point(start_point) or not valid_point(end_point) then
        return false
    end
    local limit_km = tonumber(opts and opts.maxPreviewLegKm) or MAX_PREVIEW_LEG_KM
    return geodesic.haversineDistance(start_point.lat, start_point.lon, end_point.lat, end_point.lon) > limit_km
end

local function build_vector_geometry(start_point, record)
    local default_nm = record.altitude1 and DEFAULT_ALTITUDE_VECTOR_NM or DEFAULT_VECTOR_NM
    local end_point = make_end_by_course(start_point, record, default_nm)
    return line_geometry({ start_point, end_point }, {
        pathTerminator = upper(record.pathTerminator),
        openEnded = true,
        termination = {
            altitude = record.altitude1,
            distance = record.distance,
            navaid = record.recommendedNavaidIdent,
        },
    }), end_point
end

function point_to_xy(origin, point)
    if not valid_point(origin) or not valid_point(point) then
        return nil
    end
    local distance = geodesic.haversineDistance(origin.lat, origin.lon, point.lat, point.lon)
    local bearing = math.rad(geodesic.initialBearing(origin.lat, origin.lon, point.lat, point.lon))
    return distance * math.sin(bearing), distance * math.cos(bearing)
end

function xy_to_point(origin, x, y)
    local distance = math.sqrt(x * x + y * y)
    local bearing = math.deg(math.atan2(x, y)) % 360
    local lat, lon = geodesic.destinationPoint(origin.lat, origin.lon, bearing, distance)
    return { lat = lat, lon = lon }
end

local function build_course_to_dme_geometry(start_point, record, context, opts)
    local center = resolve_recommended_navaid(record, context, opts)
    local published_course = cifp_course(record.course)
    local course = magnetic_to_true(published_course, start_point, opts)
    local radius_nm = cifp_nm(record.distance) or cifp_nm(record.rho)
    if not valid_point(start_point) or not valid_point(center) or not course or not radius_nm then
        return nil
    end

    local sx, sy = point_to_xy(center, start_point)
    if not sx or not sy then
        return nil
    end

    local course_rad = math.rad(course)
    local vx = math.sin(course_rad)
    local vy = math.cos(course_rad)
    local radius_km = radius_nm * NM_TO_KM
    local b = 2 * (sx * vx + sy * vy)
    local c = sx * sx + sy * sy - radius_km * radius_km
    local discriminant = b * b - 4 * c
    if discriminant < 0 then
        return nil
    end

    local root = math.sqrt(discriminant)
    local candidates = { (-b - root) / 2, (-b + root) / 2 }
    local forward = nil
    for _, t in ipairs(candidates) do
        if t and t >= -0.05 and (not forward or t < forward) then
            forward = math.max(0, t)
        end
    end
    if not forward then
        return nil
    end

    local end_point = xy_to_point(center, sx + vx * forward, sy + vy * forward)
    end_point.ident = upper(record.fixIdent)
    end_point.source = "dme"
    end_point.dmeRadial = geodesic.initialBearing(center.lat, center.lon, end_point.lat, end_point.lon)
    end_point.dmeRadiusNm = radius_nm
    end_point.dmeNavaid = upper(record.recommendedNavaidIdent)
    end_point.chartMarker = false

    return line_geometry({ start_point, end_point }, {
        pathTerminator = upper(record.pathTerminator),
        courseToDme = {
            center = { lat = center.lat, lon = center.lon },
            course = published_course,
            trueCourse = course,
            radiusNm = radius_nm,
            navaid = upper(record.recommendedNavaidIdent),
        },
    }), end_point
end

local function angle_difference(a, b)
    return math.abs(((a - b + 180) % 360) - 180)
end

local function build_turn_preview_geometry(start_point, end_point, record, incoming_course)
    if not valid_point(start_point) or not valid_point(end_point) then
        return nil
    end

    local course = cifp_course(incoming_course)
    local turn_right = upper(record.turnDirection) ~= "L"
    local radius_km = DEFAULT_TURN_RADIUS_NM * NM_TO_KM
    local center_lat, center_lon = geodesic.destinationPoint(
        start_point.lat,
        start_point.lon,
        (course or 0) + (turn_right and 90 or -90),
        radius_km
    )
    local center_to_end = geodesic.haversineDistance(center_lat, center_lon, end_point.lat, end_point.lon)
    if not course or center_to_end <= radius_km + 0.05 then
        return line_geometry({ start_point, end_point }, {
            pathTerminator = upper(record.pathTerminator),
            turnPreview = true,
            turnDirection = upper(record.turnDirection),
        }), end_point
    end

    local center_to_end_bearing = geodesic.initialBearing(
        center_lat,
        center_lon,
        end_point.lat,
        end_point.lon
    )
    local tangent_offset = math.deg(math.acos(radius_km / center_to_end))
    local start_radial = (course + (turn_right and -90 or 90)) % 360
    local best = nil

    for _, radial in ipairs({
        (center_to_end_bearing + tangent_offset) % 360,
        (center_to_end_bearing - tangent_offset) % 360,
    }) do
        local tangent_lat, tangent_lon = geodesic.destinationPoint(
            center_lat,
            center_lon,
            radial,
            radius_km
        )
        local direct_course = geodesic.initialBearing(tangent_lat, tangent_lon, end_point.lat, end_point.lon)
        local expected_course = (radial + (turn_right and 90 or -90)) % 360
        local sweep = turn_right and ((radial - start_radial) % 360) or ((start_radial - radial) % 360)
        local score = angle_difference(direct_course, expected_course) + sweep * 0.001
        if not best or score < best.score then
            best = {
                radial = radial,
                lat = tangent_lat,
                lon = tangent_lon,
                sweep = sweep,
                score = score,
            }
        end
    end

    local points = { copy_point(start_point) }
    local arc_segments = math.max(4, math.ceil(best.sweep / 5))
    local sweep_sign = turn_right and 1 or -1
    for step = 1, arc_segments do
        local radial = start_radial + sweep_sign * best.sweep * (step / arc_segments)
        local lat, lon = geodesic.destinationPoint(center_lat, center_lon, radial % 360, radius_km)
        points[#points + 1] = { lat = lat, lon = lon }
    end
    points[#points] = { lat = best.lat, lon = best.lon }

    local direct_segments = geodesic.getArcSegments(best.lat, best.lon, end_point.lat, end_point.lon)
    local direct_points = geodesic.subdivideGreatCircle(
        best.lat,
        best.lon,
        end_point.lat,
        end_point.lon,
        direct_segments
    )
    for index = 2, #direct_points do
        points[#points + 1] = direct_points[index]
    end

    local end_copy = copy_point(end_point)
    if end_copy then
        end_copy.chartMarker = false
        points[#points] = end_copy
    end

    return line_geometry(points, {
        pathTerminator = upper(record.pathTerminator),
        turnPreview = true,
        turnDirection = turn_right and "R" or "L",
        turnRadiusNm = DEFAULT_TURN_RADIUS_NM,
        incomingCourse = course,
        turnArcPointCount = arc_segments + 1,
    }), end_point
end

local function record_marks_derived_hold(record)
    if not (record and record.isMissedApproach == true) then
        return false
    end
    if HOLD_TERMINATORS[upper(record.pathTerminator)] then
        return false
    end
    -- The holding indicator lives in the last column of the ARINC 424 waypoint
    -- description code. The parser trims the field, so match the final character
    -- rather than searching anywhere (which false-triggers on an 'H' elsewhere).
    return string.sub(upper(record.waypointDescription or ""), -1) == "H"
end

local function geometry_final_bearing(geometry)
    local points = geometry and geometry.points or {}
    for index = #points - 1, 1, -1 do
        local from_point = points[index]
        local to_point = points[index + 1]
        if valid_point(from_point) and valid_point(to_point) and
            geodesic.haversineDistance(from_point.lat, from_point.lon, to_point.lat, to_point.lon) > 0.001 then
            return geodesic.initialBearing(from_point.lat, from_point.lon, to_point.lat, to_point.lon)
        end
    end
    return nil
end

local function make_derived_hold_leg(record, context, fix_point, incoming_course, opts)
    if not valid_point(fix_point) then
        return nil
    end

    local published_hold_course = cifp_course(record.course)
    local hold_course = published_hold_course or incoming_course
    -- No hold record means no published turn direction: take the last turn the missed
    -- approach specifies (UWUU: "turn LEFT to RG ... hold"), else the ICAO standard right
    local turn = upper(record.turnDirection)
    local turn_derived = false
    if turn ~= "L" and turn ~= "R" then
        turn = context and context.lastMissedTurn or "R"
        turn_derived = true
    end
    local hold_record = {
        pathTerminator = "HM",
        fixIdent = record.fixIdent,
        recommendedNavaidIdent = record.recommendedNavaidIdent,
        course = hold_course,
        courseIsTrue = published_hold_course == nil,
        turnDirection = turn,
        waypointDescription = record.waypointDescription,
        isMissedApproach = true,
    }
    local geometry = build_hold_geometry(fix_point, hold_record, opts)
    if not geometry then
        return nil
    end
    geometry.flags.derivedHold = true

    return {
        kind = "hold",
        pathTerminator = "HM",
        fix = upper(record.fixIdent),
        navaid = upper(record.recommendedNavaidIdent),
        course = hold_course,
        distance = DEFAULT_HOLD_NM,
        turn = hold_record.turnDirection,
        role = "HOLD",
        constraints = {},
        geometry = geometry,
        flags = {
            openEnded = false,
            missedApproach = true,
            derivedHold = true,
            courseDerived = published_hold_course == nil,
            turnDerived = turn_derived,
            routeType = record.routeType,
            waypointDescription = record.waypointDescription,
        },
        raw = hold_record,
        endPoint = fix_point,
        procedure = context and context.procedure or nil,
    }
end

local function leg_kind(path_terminator)
    path_terminator = upper(path_terminator)
    if OPEN_ENDED_TERMINATORS[path_terminator] then
        return "vector"
    end
    if HOLD_TERMINATORS[path_terminator] then
        return "hold"
    end
    if ARC_TERMINATORS[path_terminator] then
        return "arc"
    end
    if path_terminator == "PI" then
        return "procedure_turn"
    end
    if path_terminator == "IF" then
        return "initial_fix"
    end
    return "leg"
end

local function procedure_fix_role(record, context)
    local code = string.sub(upper(record and record.waypointDescription or ""), -1)
    if code == "H" then
        return "HOLD"
    end
    if upper(context and context.procedure and context.procedure.kind) ~= "APPCH" then
        return nil
    end
    if code == "A" or code == "C" then
        return "IAF"
    end
    if code == "I" then
        return "IF"
    end
    if code == "F" then
        return "FAF"
    end
    if code == "M" then
        return "MAPt"
    end
    return nil
end

local function build_leg_geometry(record, context, prev_point, opts)
    local pt = upper(record.pathTerminator)
    local fix_point = resolve_record_fix(record, context, opts)
    local start_point = prev_point or context.startPoint or fix_point

    if suspicious_preview_span(start_point, fix_point, opts) then
        local synthetic = nil
        if record.course or record.theta or record.distance or record.rho then
            synthetic = make_end_by_course(start_point, record, record.distance or DEFAULT_VECTOR_NM)
        end
        fix_point = synthetic
    end

    if pt == "CD" then
        local geometry, end_point = build_course_to_dme_geometry(start_point, record, context, opts)
        if geometry then
            return geometry, end_point
        end
    end

    if OPEN_ENDED_TERMINATORS[pt] then
        return build_vector_geometry(start_point, record)
    end

    if HOLD_TERMINATORS[pt] then
        local geometry = build_hold_geometry(fix_point or start_point, record, opts)
        return geometry, fix_point or start_point
    end

    if ARC_TERMINATORS[pt] then
        local center = resolve_center_fix(record, context, opts)
        local radius_nm = cifp_nm(record.rho)
        local dme_radius_km = radius_nm and radius_nm * NM_TO_KM or nil

        local start_ident = upper(start_point and start_point.ident)
        if start_ident == "" or start_ident == upper(record.fixIdent) then
            start_ident = upper(record.transitionIdent)
        end

        -- X-Plane CIFP AF rows encode the start radial in course and the
        -- terminating fix radial in theta.
        local start_radial = record.course
        local end_radial = record.theta

        local dme_end_point = dme_point_from_center(center, end_radial, record.rho, record.fixIdent, opts)
        local dme_start_point = dme_point_from_center(center, start_radial, record.rho, start_ident, opts)

        if dme_end_point then
            fix_point = dme_end_point
        end

        local start_radius_error = 0
        if valid_point(center) and valid_point(start_point) and dme_radius_km then
            start_radius_error = math.abs(
                geodesic.haversineDistance(center.lat, center.lon, start_point.lat, start_point.lon) - dme_radius_km
            )
        end

        if dme_start_point then
            start_point = dme_start_point
        elseif not valid_point(start_point) or
            (valid_point(start_point) and valid_point(fix_point) and
                geodesic.haversineDistance(start_point.lat, start_point.lon, fix_point.lat, fix_point.lon) < 0.05) or
            (valid_point(center) and valid_point(start_point) and
                geodesic.haversineDistance(center.lat, center.lon, start_point.lat, start_point.lon) < 0.05) or
            start_radius_error > NM_TO_KM then
            start_point = dme_start_point or start_point
        end

        local end_point = fix_point or make_end_by_course(start_point, record, record.distance or DEFAULT_VECTOR_NM)
        local geometry = build_arc_geometry(center, start_point, end_point, record)
        if geometry then
            geometry.flags.arcStartBearingTrue = magnetic_to_true(start_radial, center, opts)
            geometry.flags.arcEndBearingTrue = magnetic_to_true(end_radial, center, opts)
            return geometry, end_point
        end

        return build_direct_geometry(start_point, end_point, pt), end_point
    end

    if pt == "PI" then
        local geometry = build_procedure_turn_geometry(start_point, fix_point, record)
        return geometry, fix_point or start_point
    end

    if pt == "DF" and upper(record.turnDirection) ~= "" then
        local geometry, end_point = build_turn_preview_geometry(
            start_point,
            fix_point,
            record,
            context.incomingCourse
        )
        if geometry then
            return geometry, end_point
        end
    end

    if COURSE_DISTANCE_TERMINATORS[pt] and not fix_point then
        local end_point = make_end_by_course(start_point, record, record.distance or DEFAULT_VECTOR_NM)
        return build_direct_geometry(start_point, end_point, pt), end_point
    end

    if not fix_point and start_point then
        fix_point = make_end_by_course(start_point, record, record.distance or DEFAULT_VECTOR_NM)
    end

    return build_direct_geometry(start_point, fix_point, pt), fix_point or start_point
end

function M.normalizeLeg(record, context, prev_point, opts)
    context = context or {}
    opts = opts or {}
    record = record or {}

    local path_terminator = upper(record.pathTerminator)
    local geometry, end_point = build_leg_geometry(record, context, prev_point, opts)
    return {
        kind = leg_kind(path_terminator),
        pathTerminator = path_terminator,
        fix = upper(record.fixIdent),
        navaid = upper(record.recommendedNavaidIdent),
        course = record.course,
        distance = record.distance,
        turn = upper(record.turnDirection),
        constraints = record.constraints or {
            altitudeDescriptor = record.altitudeDescriptor,
            altitude1Raw = record.altitude1Raw,
            altitude2Raw = record.altitude2Raw,
            altitude1 = record.altitude1,
            altitude2 = record.altitude2,
            transitionAltitude = record.transitionAltitude,
            speedLimitDescriptor = record.speedLimitDescriptor,
            speedLimit = record.speedLimit,
            verticalAngle = record.verticalAngle,
        },
        role = procedure_fix_role(record, context),
        geometry = geometry,
        flags = {
            openEnded = OPEN_ENDED_TERMINATORS[path_terminator] == true,
            missedApproach = record.isMissedApproach == true,
            routeType = record.routeType,
            waypointDescription = record.waypointDescription,
        },
        raw = record,
        endPoint = end_point,
    }
end

local function append_records(out, records)
    for _, record in ipairs(records or {}) do
        out[#out + 1] = record
    end
end

-- Records in flying order (ARINC 424): a SID is runway transition -> common route ->
-- enroute transition, a STAR is enroute transition -> common route -> runway transition.
-- Each leg starts where the previous one ended, so out-of-order segments produce legs
-- anchored at the wrong end of the procedure.
local function select_sid_star_records(selection)
    local procedure = selection.procedure
    local records = {}

    local runway = normalize_runway(selection.runway)
    local runway_legs = runway ~= "" and procedure.segments[runway] and procedure.segments[runway].legs or nil
    local transition = upper(selection.transition)
    local transition_legs = transition ~= "" and transition ~= runway and procedure.segments[transition] and
        procedure.segments[transition].legs or nil

    local first_legs, last_legs = runway_legs, transition_legs
    if upper(selection.kind or procedure.kind) == "STAR" then
        first_legs, last_legs = transition_legs, runway_legs
    end
    append_records(records, first_legs)
    append_records(records, procedure.commonLegs)
    append_records(records, last_legs)

    if #records == 0 then
        append_records(records, procedure.allLegs)
    end

    return records
end

local function select_appch_records(selection)
    local procedure = selection.procedure
    local records = {}
    local transition = upper(selection.transition)
    if transition ~= "" and procedure.initialTransitions[transition] then
        append_records(records, procedure.initialTransitions[transition].legs)
    end
    append_records(records, procedure.finalLegs)
    return records, procedure.missedApproachLegs
end

local function runway_record_point(record, endpoint)
    if not record then
        return nil
    end
    if endpoint == 1 and record.lat1 and record.lon1 then
        return { lat = record.lat1, lon = record.lon1, ident = normalize_runway(record.id1), source = "runway" }
    end
    if endpoint == 2 and record.lat2 and record.lon2 then
        return { lat = record.lat2, lon = record.lon2, ident = normalize_runway(record.id2), source = "runway" }
    end
    if record.latitude and record.longitude then
        return { lat = record.latitude, lon = record.longitude, ident = normalize_runway(record.id or record.ident), source = "runway" }
    end
    return nil
end

local function selection_runway_point(selection, opposite_end)
    if not selection or not selection.airport or not selection.airport.runways then
        return nil
    end
    local runway = normalize_runway(selection.runway)
    if runway == "" then
        return nil
    end

    local keyed = selection.airport.runways[runway] or selection.airport.runways["RW" .. runway]
    local point = runway_record_point(keyed)
    if point then
        point.ident = runway
        return point
    end

    for _, record in pairs(selection.airport.runways) do
        local id1 = normalize_runway(record.id1)
        local id2 = normalize_runway(record.id2)
        if id1 == runway then
            return runway_record_point(record, opposite_end and 2 or 1)
        end
        if id2 == runway then
            return runway_record_point(record, opposite_end and 1 or 2)
        end
    end

    return nil
end

local function selection_airport_point(selection)
    if not selection or not selection.airport or not selection.airport.runways then
        return nil
    end

    local sum_lat, sum_lon, count = 0, 0, 0
    for ident, runway in pairs(selection.airport.runways) do
        if runway.latitude and runway.longitude then
            sum_lat = sum_lat + runway.latitude
            sum_lon = sum_lon + runway.longitude
            count = count + 1
        end
    end
    if count > 0 then
        return {
            lat = sum_lat / count,
            lon = sum_lon / count,
            ident = selection.airport.icao,
            source = "airport",
        }
    end
    return nil
end

local function normalize_record_list(records, context, opts)
    local legs = {}
    local prev = context.startPoint
    for _, record in ipairs(records or {}) do
        context.referencePoint = prev or context.lookupPoint
        local leg = M.normalizeLeg(record, context, prev, opts)
        leg.procedure = context.procedure
        legs[#legs + 1] = leg
        if valid_point(leg.endPoint) then
            prev = leg.endPoint
        end
        context.incomingCourse = geometry_final_bearing(leg.geometry) or context.incomingCourse
        local turn = upper(record.turnDirection)
        if record.isMissedApproach == true and (turn == "L" or turn == "R") then
            context.lastMissedTurn = turn
        end
        if record_marks_derived_hold(record) then
            local hold_leg = make_derived_hold_leg(
                record,
                context,
                leg.endPoint,
                geometry_final_bearing(leg.geometry),
                opts
            )
            if hold_leg then
                legs[#legs + 1] = hold_leg
            end
        end
    end
    return legs, prev
end

local function arc_leg_key(leg)
    local flags = leg and leg.geometry and leg.geometry.flags or {}
    if not leg or not (leg.kind == "arc" or flags.arcCenter ~= nil) then
        return nil
    end
    local raw = leg.raw or {}
    return table.concat({
        upper(flags.arcNavaid or raw.recommendedNavaidIdent or raw.centerFixIdent),
        tostring(cifp_nm(raw.rho) or flags.arcRadiusNm or ""),
        tostring(cifp_course(raw.course) or flags.arcStartRadial or ""),
        tostring(cifp_course(raw.theta) or flags.arcEndRadial or ""),
        upper(leg.turn or flags.turnDirection or raw.turnDirection),
    }, ":")
end

local function transition_has_dme_arc(transition)
    for _, record in ipairs(transition and transition.legs or {}) do
        if ARC_TERMINATORS[upper(record.pathTerminator)] then
            return true
        end
    end
    return false
end

local function build_approach_context_legs(selection, opts, active_legs, lookup_point)
    local procedure = selection and selection.procedure
    if not procedure or not procedure.initialTransitions then
        return {}
    end

    local selected_transition = upper(selection.transition)
    local seen = {}
    for _, leg in ipairs(active_legs or {}) do
        local key = arc_leg_key(leg)
        if key then
            seen["ARC:" .. key] = true
        end
    end

    local names = {}
    for name, transition in pairs(procedure.initialTransitions) do
        if upper(name) ~= selected_transition and transition_has_dme_arc(transition) then
            names[#names + 1] = name
        end
    end
    table.sort(names)

    local result = {}
    for _, name in ipairs(names) do
        local context = {
            airport = selection.airport,
            lookupPoint = lookup_point,
            fixIndex = opts.fixIndex,
            procedure = procedure,
        }
        local branch = procedure.initialTransitions[name]
        local branch_legs = normalize_record_list(branch.legs, context, opts)
        for index, leg in ipairs(branch_legs) do
            if upper(leg.pathTerminator) == "IF" then
                for next_index = index + 1, #branch_legs do
                    local next_leg = branch_legs[next_index]
                    local next_flags = next_leg.geometry and next_leg.geometry.flags or {}
                    if next_leg.kind == "arc" or next_flags.arcCenter ~= nil then
                        local raw = next_leg.raw or {}
                        leg.contextLabel = format_dme_fix_label(
                            cifp_course(raw.course) or next_flags.arcStartRadial,
                            cifp_nm(raw.rho) or next_flags.arcRadiusNm,
                            next_flags.arcNavaid or raw.recommendedNavaidIdent or raw.centerFixIdent
                        )
                        local start_point = next_leg.geometry and next_leg.geometry.points and
                            next_leg.geometry.points[1]
                        if valid_point(start_point) then
                            leg.contextLabelPoint = copy_point(start_point)
                        end
                        break
                    end
                end
            end
            local key = arc_leg_key(leg)
            if key then
                key = "ARC:" .. key
            elseif upper(leg.pathTerminator) == "IF" then
                key = "IF:" .. upper(leg.fix)
            end
            if key and not seen[key] then
                seen[key] = true
                leg.context = true
                leg.contextTransition = upper(name)
                result[#result + 1] = leg
            end
        end
    end
    return result
end

function M.buildSelection(selection, opts)
    opts = opts or {}
    if not selection or not selection.procedure then
        return { legs = {}, missedApproach = {}, selection = selection }
    end

    local context = {
        airport = selection.airport,
        startPoint = opts.startPoint or (selection.kind == "SID" and selection_runway_point(selection) or nil),
        lookupPoint = selection_runway_point(selection) or selection_airport_point(selection),
        fixIndex = opts.fixIndex,
        procedure = selection.procedure,
    }

    local active_records, missed_records
    if selection.kind == "APPCH" then
        active_records, missed_records = select_appch_records(selection)
    else
        active_records = select_sid_star_records(selection)
        missed_records = {}
    end

    local legs, final_point = normalize_record_list(active_records, context, opts)
    local context_legs = {}
    if selection.kind == "APPCH" then
        context_legs = build_approach_context_legs(selection, opts, legs, context.lookupPoint)
    end
    local missed_start = selection.kind == "APPCH" and selection_runway_point(selection, true) or nil
    context.startPoint = missed_start or final_point or context.startPoint

    local missed_tagged = {}
    for _, record in ipairs(missed_records or {}) do
        local copy = {}
        for key, value in pairs(record) do
            copy[key] = value
        end
        copy.isMissedApproach = true
        missed_tagged[#missed_tagged + 1] = copy
    end
    local missed_legs = normalize_record_list(missed_tagged, context, opts)

    return {
        legs = legs,
        contextLegs = context_legs,
        missedApproach = missed_legs,
        selection = selection,
        procedure = selection.procedure,
    }
end

function M.buildSelectedProceduresRoute(fpln, opts)
    opts = opts or {}
    local result = {
        legs = {},
        contextLegs = {},
        missedApproach = {},
        selections = {},
    }
    if not fpln or not fpln.procedures then
        return result
    end

    for _, key in ipairs({ "sid", "star", "approach" }) do
        local selection = fpln.procedures[key]
        if selection and selection.procedure then
            local built = M.buildSelection(selection, opts)
            result.selections[#result.selections + 1] = selection
            for _, leg in ipairs(built.legs or {}) do
                result.legs[#result.legs + 1] = leg
            end
            for _, leg in ipairs(built.contextLegs or {}) do
                result.contextLegs[#result.contextLegs + 1] = leg
            end
            for _, leg in ipairs(built.missedApproach or {}) do
                result.missedApproach[#result.missedApproach + 1] = leg
            end
        end
    end
    return result
end

-- Ported verbatim from pa3_chart_model.lua so FPLN and PA-3 arc labels match
-- byte-for-byte (NM_TO_KM == KM_PER_NM == 1.852).
format_dme_fix_label = function(radial, radius_nm, navaid)
    radial = tonumber(radial)
    radius_nm = tonumber(radius_nm)
    navaid = upper(navaid)
    if not radial or not radius_nm then
        return nil
    end
    local rounded_radial = math.floor((radial % 360) + 0.5) % 360
    local suffix = navaid ~= "" and (" " .. navaid) or ""
    return string.format("R%03d° D%.1f km / %.1f NM%s",
        rounded_radial, radius_nm * NM_TO_KM, radius_nm, suffix)
end

-- Reconstruct a smooth arc from just the two chord endpoints + radius, for the
-- common in-sim case where the DME center navaid did not resolve during the
-- build (so build_arc_geometry produced a straight chord with no arcCenter
-- flag). Mirrors PA-3's screen-space makeScreenArcPoints, but in geo space so
-- the result is a real lat/lon curve. Works in a local tangent plane around the
-- first endpoint; both endpoints lie on the reconstructed circle by construction.
local function arc_points_from_chord(a, b, radius_km, clockwise)
    if not (valid_point(a) and valid_point(b)) then
        return nil
    end
    local bx, by = point_to_xy(a, b)
    if not bx or not by then
        return nil
    end
    local chord = math.sqrt(bx * bx + by * by)
    if chord < 0.05 or not radius_km or radius_km <= 0 then
        return nil
    end

    local r = radius_km
    local half = chord / 2
    if r < half then
        r = half
    end
    local h = math.sqrt(math.max(0, r * r - half * half))
    local mx, my = bx / 2, by / 2
    local nx, ny = -by / chord, bx / chord

    local function angle_at(cx, cy, x, y)
        return math.atan2(y - cy, x - cx)
    end
    local function signed_sweep(cx, cy)
        local a1 = angle_at(cx, cy, 0, 0)
        local a2 = angle_at(cx, cy, bx, by)
        local d = a2 - a1
        if clockwise then
            while d > 0 do d = d - 2 * math.pi end
            while d <= -2 * math.pi do d = d + 2 * math.pi end
        else
            while d < 0 do d = d + 2 * math.pi end
            while d >= 2 * math.pi do d = d - 2 * math.pi end
        end
        return d
    end

    local c1x, c1y = mx + nx * h, my + ny * h
    local c2x, c2y = mx - nx * h, my - ny * h
    local s1 = signed_sweep(c1x, c1y)
    local s2 = signed_sweep(c2x, c2y)
    local cx, cy, sweep
    if math.abs(s1) <= math.abs(s2) then
        cx, cy, sweep = c1x, c1y, s1
    else
        cx, cy, sweep = c2x, c2y, s2
    end

    local start_angle = angle_at(cx, cy, 0, 0)
    local steps = math.max(8, math.ceil(math.abs(sweep) / math.rad(2)))
    local pts = {}
    for i = 0, steps do
        local t = i / steps
        local ang = start_angle + sweep * t
        pts[#pts + 1] = xy_to_point(a, cx + math.cos(ang) * r, cy + math.sin(ang) * r)
    end
    -- Snap exact endpoints so the arc joins the neighbouring legs cleanly.
    pts[1] = { lat = a.lat, lon = a.lon }
    pts[#pts] = { lat = b.lat, lon = b.lon }
    return pts, xy_to_point(a, cx, cy)
end

-- Projection-agnostic DME-arc reconstruction for renderers that only draw a
-- polyline (e.g. the FPLN editor map). Regenerates a smooth 2-degree geodesic
-- arc from the arc center + radials (the same data PA-3's chart model uses), or
-- reconstructs the curve from the chord + radius when the center did not
-- resolve, and returns geo points plus preformatted endpoint labels. Returns nil
-- for non-arc legs. Pure: no projection, SASL or screen dependencies.
function M.buildArcRenderPoints(leg)
    if not leg then
        return nil
    end
    local flags = (leg.geometry and leg.geometry.flags) or {}
    local raw = leg.raw or {}
    if not (leg.kind == "arc" or flags.arcCenter ~= nil) then
        return nil
    end

    local radius_nm = cifp_nm(raw.rho) or tonumber(flags.arcRadiusNm)
    local start_radial = cifp_course(raw.course) or tonumber(flags.arcStartRadial)
    local end_radial = cifp_course(raw.theta) or tonumber(flags.arcEndRadial)
    local start_bearing = tonumber(flags.arcStartBearingTrue) or start_radial
    local end_bearing = tonumber(flags.arcEndBearingTrue) or end_radial
    local navaid = upper(flags.arcNavaid or raw.recommendedNavaidIdent or raw.centerFixIdent or "")
    local turn = upper(leg.turn or flags.turnDirection or raw.turnDirection or "")
    local start_ident = upper(flags.arcStartIdent or "")
    local end_ident = upper(flags.arcEndIdent or raw.fixIdent or "")

    local start_label = format_dme_fix_label(start_radial, radius_nm, navaid)
    local end_label = format_dme_fix_label(end_radial, radius_nm, navaid)

    local center = flags.arcCenter
    local center_out = nil
    local points = {}

    if center and tonumber(center.lat) and tonumber(center.lon)
        and radius_nm and start_bearing and end_bearing then
        center_out = { lat = tonumber(center.lat), lon = tonumber(center.lon) }
        local clockwise = turn ~= "L"
        local start_angle = start_bearing
        local end_angle = end_bearing
        if clockwise then
            if end_angle < start_angle then
                end_angle = end_angle + 360
            end
        elseif end_angle > start_angle then
            end_angle = end_angle - 360
        end

        local step = clockwise and 2 or -2
        local radius_km = radius_nm * NM_TO_KM
        local slat, slon = geodesic.destinationPoint(center.lat, center.lon, start_angle % 360, radius_km)
        points[#points + 1] = { lat = slat, lon = slon, ident = start_ident, dmeLabel = start_label, source = "dme" }

        local angle = start_angle + step
        local guard = 0
        while (clockwise and angle < end_angle) or ((not clockwise) and angle > end_angle) do
            guard = guard + 1
            if guard > 180 then
                break
            end
            local lat, lon = geodesic.destinationPoint(center.lat, center.lon, angle % 360, radius_km)
            points[#points + 1] = { lat = lat, lon = lon, source = "dme" }
            angle = angle + step
        end

        local elat, elon = geodesic.destinationPoint(center.lat, center.lon, end_angle % 360, radius_km)
        points[#points + 1] = { lat = elat, lon = elon, ident = end_ident, dmeLabel = end_label, source = "dme" }
    else
        -- No arc center resolved: the build produced a straight chord. Rebuild the
        -- curve from the chord endpoints + radius so the polyline is a real arc.
        local src = (leg.geometry and leg.geometry.points) or {}
        if #src < 2 then
            return nil
        end
        local a = src[1]
        local b = src[#src]
        local recon, recon_center = nil, nil
        if radius_nm then
            recon, recon_center = arc_points_from_chord(a, b, radius_nm * NM_TO_KM, turn ~= "L")
        end
        center_out = recon_center
        if recon and #recon >= 2 then
            for _, p in ipairs(recon) do
                points[#points + 1] = p
            end
        else
            for _, p in ipairs(src) do
                points[#points + 1] = { lat = p.lat, lon = p.lon, ident = p.ident, source = p.source }
            end
        end
        points[1].source = points[1].source or "dme"
        points[1].dmeLabel = start_label
        if not points[1].ident or points[1].ident == "" then
            points[1].ident = start_ident
        end
        points[#points].source = points[#points].source or "dme"
        points[#points].dmeLabel = end_label
        if not points[#points].ident or points[#points].ident == "" then
            points[#points].ident = end_ident
        end
    end

    if #points < 2 then
        return nil
    end

    return {
        points = points,
        startLabel = start_label,
        endLabel = end_label,
        startRadial = start_radial,
        endRadial = end_radial,
        navaid = navaid,
        radiusNm = radius_nm,
        startIdent = start_ident,
        endIdent = end_ident,
        center = center_out,
    }
end

M.OPEN_ENDED_TERMINATORS = OPEN_ENDED_TERMINATORS
M.SUPPORTED_PATH_TERMINATORS = {
    "AF", "CA", "CD", "CF", "CI", "CR", "DF", "FA", "FC", "FD", "FM", "HA", "HF", "HM",
    "IF", "PI", "RF", "TF", "VA", "VD", "VI", "VM", "VR",
}

return M
