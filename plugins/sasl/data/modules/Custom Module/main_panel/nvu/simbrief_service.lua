local SimBrief = {}

local json = require("json")
local Loadout = request("main_panel/nvu/loadout_core.lua")
local geodesic = request("gis/geodesic.lua")

local NM_TO_KM = 1.852

local fallback_state = nil

local function debug_log(message)
    sasl.logDebug("[SimBrief] " .. tostring(message))
end

local payload_props = {
    zone_1 = globalPropertyi("tu154b2/custom/payload/zone_1"),
    zone_2 = globalPropertyi("tu154b2/custom/payload/zone_2"),
    zone_4 = globalPropertyi("tu154b2/custom/payload/zone_4"),
    zone_5 = globalPropertyi("tu154b2/custom/payload/zone_5"),
    zone_6 = globalPropertyi("tu154b2/custom/payload/zone_6"),
    cargo_1 = globalPropertyi("tu154b2/custom/payload/cargo_1"),
    cargo_2 = globalPropertyi("tu154b2/custom/payload/cargo_2"),
    kitchens = globalPropertyi("tu154b2/custom/payload/kitchens"),
    main_dist = globalPropertyi("tu154b2/custom/payload/main_dist"),
    alt_dist = globalPropertyi("tu154b2/custom/payload/alt_dist"),
    main_fl = globalPropertyi("tu154b2/custom/payload/main_fl"),
    alt_fl = globalPropertyi("tu154b2/custom/payload/alt_fl"),
    nav_fuel = globalPropertyi("tu154b2/custom/payload/nav_fuel"),
    taxi_fuel = globalPropertyi("tu154b2/custom/payload/taxi_fuel"),
    tank_1 = globalPropertyi("tu154b2/custom/payload/tank_1"),
    tank_4 = globalPropertyi("tu154b2/custom/payload/tank_4"),
    tank_2L = globalPropertyi("tu154b2/custom/payload/tank_2L"),
    tank_2R = globalPropertyi("tu154b2/custom/payload/tank_2R"),
    tank_3L = globalPropertyi("tu154b2/custom/payload/tank_3L"),
    tank_3R = globalPropertyi("tu154b2/custom/payload/tank_3R"),
    fc_wind_corr = globalPropertyi("sim/custom/t154_efb/fc_wind_corr"),
    fc_wind_corr_alt = globalPropertyi("sim/custom/t154_efb/fc_wind_corr_alt"),
    empty_weight = globalPropertyf("sim/aircraft/weight/acf_m_empty"),
}

local PAX_CAPACITY = {
    zone_1 = 18,
    zone_2 = 44,
    zone_4 = 48,
    zone_5 = 42,
    zone_6 = 14,
}

local CARGO_CAPACITY = {
    cargo_1 = 12900,
    cargo_2 = 10400,
}

local NOTAM_TYPE_GROUPS = {
    A = "Airspace",
    C = "Communications",
    F = "Airport services",
    G = "GNSS",
    I = "Instrument landing",
    L = "Lighting",
    M = "Movement area",
    N = "Navigation aid",
    O = "Operations",
    P = "Procedures",
    R = "Restricted airspace",
    W = "Warnings",
}

local NOTAM_SUBJECT_LABELS = {
    AR = "ATS route",
    AT = "Terminal control area",
    AX = "Significant point",
    AE = "Control area",
    AF = "Flight information region",
    GA = "GNSS airfield operations",
    GW = "GNSS area-wide operations",
    IC = "ILS",
    ID = "ILS DME",
    IG = "ILS glide path",
    IL = "ILS localizer",
    IN = "Localizer",
    LA = "Approach lighting system",
    LC = "Runway centerline lights",
    LE = "Runway edge lights",
    LG = "Pilot-controlled lighting",
    LP = "PAPI",
    MA = "Movement area",
    MB = "Bearing strength",
    MC = "Taxiway",
    MD = "Apron",
    MG = "Parking area",
    MR = "Runway",
    MS = "Stopway",
    MT = "Threshold",
    MU = "Runway turning bay",
    MW = "Strip or shoulder",
    MX = "Taxiway intersection",
    NA = "Navigation aid",
    NB = "NDB",
    ND = "DME",
    NF = "Fan marker",
    NG = "Glide path",
    NM = "VOR",
    NQ = "RNP",
    NV = "VORTAC",
    OA = "Operational status",
    OB = "Obstacle",
    OL = "Obstacle lights",
    PA = "Procedures",
    PB = "SID",
    PC = "STAR",
    PD = "Instrument approach procedure",
    PE = "Transition level",
    PF = "Flow control procedure",
    PH = "Holding procedure",
    PI = "IFR procedure",
    PK = "VFR procedure",
    PL = "Flight plan processing",
    PR = "Radio failure procedure",
    RT = "Restricted area",
    RD = "Danger area",
    RM = "Military operating area",
    RO = "Overflight restriction",
    RP = "Prohibited area",
    RR = "Temporary reserved airspace",
    WA = "Air display",
    WB = "Aerobatics",
    WC = "Captive balloon or kite",
    WD = "Demolition",
    WE = "Exercises",
    WF = "Air refueling",
    WG = "Glider flying",
    WH = "Blasting",
    WJ = "Radioactive materials",
    WK = "Balloon or kite",
    WL = "Ascent of free balloon",
    WM = "Missile or rocket activity",
    WP = "Parachute jumping",
    WR = "Radiation source",
    WS = "Burning or blowing gas",
    WT = "Mass movement of aircraft",
    WU = "Unmanned aircraft activity",
    WV = "Formation flight",
    WW = "Volcanic activity",
    WY = "Aerial survey",
    WZ = "Model flying",
}

local NOTAM_STATUS_LABELS = {
    AC = "Withdrawn for maintenance",
    AD = "Available for daylight operation",
    AF = "Flight checked and reliable",
    AG = "Ground checked only",
    AH = "Hours changed",
    AK = "Resumed normal operations",
    AL = "Operative with published limitations",
    AM = "Military operations only",
    AN = "Available for night operation",
    AO = "Operational",
    AP = "Available with prior permission",
    AR = "Available on request",
    AS = "Unserviceable",
    AU = "Not available",
    AW = "Completely withdrawn",
    AX = "Shutdown canceled",
    CA = "Activated",
    CC = "Completed",
    CD = "Deactivated",
    CE = "Erected",
    CF = "Frequency changed",
    CG = "Downgraded",
    CH = "Changed",
    CI = "Identification changed",
    CL = "Realigned",
    CM = "Displaced",
    CN = "Canceled",
    CO = "Operating",
    CP = "Operating on reduced power",
    CR = "Temporarily replaced",
    CS = "Installed",
    CT = "On test, do not use",
    HA = "Poor braking action",
    HB = "Friction coefficient reported",
    HC = "Compacted snow",
    HD = "Dry snow",
    HE = "Water covering surface",
    HF = "Free of snow and ice",
    HG = "Grass cutting in progress",
    HH = "Hazard due to activity",
    HI = "Ice covering surface",
    HK = "Bird migration in progress",
    HL = "Snow clearance completed",
    HN = "Wet snow or slush",
    HO = "Obscured by snow",
    HP = "Snow clearance in progress",
    HQ = "Operation canceled",
    HR = "Standing water",
    HS = "Sanding in progress",
    HV = "Work completed",
    HW = "Work in progress",
    HX = "Concentration of birds",
    HY = "Snow banks present",
    HZ = "Frozen ruts and ridges",
    LC = "Closed",
    LD = "Unsafe",
    LH = "Unserviceable for heavier aircraft",
    LI = "Closed to IFR operations",
    LL = "Usable with reduced dimensions",
    LN = "Closed to night operations",
    LP = "Prohibited",
    LR = "Restricted to runway and taxiway use",
    LS = "Subject to interruption",
    LT = "Limited",
    LV = "Closed to VFR operations",
    LX = "Operational, caution advised",
    XX = "Other information",
}

local NOTAM_CLOSED_STATUS_CODES = {
    LC = true,
    LI = true,
    LN = true,
    LV = true,
    AU = true,
    AW = true,
    AS = true,
    LP = true,
}

local NOTAM_LIMITED_STATUS_CODES = {
    LT = true,
    LR = true,
    LL = true,
    LD = true,
    LH = true,
    LX = true,
    LS = true,
}

local NOTAM_HAZARD_SUBJECT_CODES = {
    RD = true,
    RM = true,
    RO = true,
    RP = true,
    RR = true,
    RT = true,
    WA = true,
    WB = true,
    WC = true,
    WD = true,
    WE = true,
    WF = true,
    WG = true,
    WH = true,
    WJ = true,
    WK = true,
    WL = true,
    WM = true,
    WP = true,
    WR = true,
    WS = true,
    WT = true,
    WU = true,
    WV = true,
    WW = true,
    WY = true,
    WZ = true,
}

local NOTAM_SEVERITY_ORDER = {
    info = 1,
    advisory = 2,
    limited = 3,
    hazard = 4,
    closed = 5,
}

local NOTAM_SEVERITY_LABELS = {
    info = "Info",
    advisory = "Advisory",
    limited = "Limited",
    hazard = "Hazard",
    closed = "Closed",
}

local function trim(value)
    if type(value) ~= "string" then
        return ""
    end
    return string.match(value, "^%s*(.-)%s*$") or ""
end

local function upper_trim(value)
    local normalized = trim(value)
    if normalized == "" then
        return ""
    end
    return string.upper(normalized)
end

local function num(value, fallback)
    value = tonumber(value)
    if value == nil then
        return fallback or 0
    end
    return value
end

local function round(value)
    return math.floor(num(value) + 0.5)
end

local function clamp(value, min_value, max_value)
    value = num(value)
    if value < min_value then
        return min_value
    end
    if value > max_value then
        return max_value
    end
    return value
end

local function shallow_copy(value)
    if type(value) ~= "table" then
        return value
    end

    local copy = {}
    for key, nested in pairs(value) do
        copy[key] = nested
    end
    return copy
end

local function compact_whitespace(value)
    if type(value) ~= "string" then
        return ""
    end
    value = string.gsub(value, "[\r\n\t]+", " ")
    value = string.gsub(value, "%s+", " ")
    return trim(value)
end

local function as_array(value)
    if type(value) ~= "table" then
        return {}
    end
    if value[1] ~= nil then
        return value
    end
    return { value }
end

local function normalize_lon_delta_deg(delta)
    while delta > 180 do
        delta = delta - 360
    end
    while delta < -180 do
        delta = delta + 360
    end
    return delta
end

local function qline_coord_to_decimal(deg_text, min_text, hemi)
    local degrees = tonumber(deg_text)
    local minutes = tonumber(min_text)
    if degrees == nil or minutes == nil then
        return nil
    end
    local sign = (hemi == "S" or hemi == "W") and -1 or 1
    return sign * (degrees + minutes / 60)
end

local function parse_qline_line(text)
    if type(text) ~= "string" then
        return nil
    end

    local line = string.match(text, "Q%)%s*([^\r\n]+)")
    if not line then
        return nil
    end

    line = trim(line)
    local region, qcode, traffic, purpose, scope, lower, upper, latd, latm, lat_hemi, lond, lonm, lon_hemi, radius_text =
        string.match(
            line,
            "^([A-Z0-9]+)/([A-Z0-9]+)/([A-Z]+)/([A-Z]+)/([A-Z]+)/(%d%d%d)/(%d%d%d)/(%d%d)(%d%d)([NS])(%d%d%d)(%d%d)([EW])(%d+)$"
        )

    if not region then
        return nil
    end

    local center_lat = qline_coord_to_decimal(latd, latm, lat_hemi)
    local center_lon = qline_coord_to_decimal(lond, lonm, lon_hemi)
    local radius_nm = tonumber(radius_text)
    if center_lat == nil or center_lon == nil or radius_nm == nil then
        return nil
    end

    return {
        region = upper_trim(region),
        qcode = upper_trim(qcode),
        traffic = upper_trim(traffic),
        purpose = upper_trim(purpose),
        scope = upper_trim(scope),
        lower = tonumber(lower),
        upper = tonumber(upper),
        center_lat = center_lat,
        center_lon = center_lon,
        radius_nm = radius_nm,
        line = line,
    }
end

local function parse_qline(record)
    if type(record) ~= "table" then
        return nil
    end

    local candidates = {
        record.notam_text,
        record.notam_raw,
        record.notam_report,
        record.raw,
    }

    for _, candidate in ipairs(candidates) do
        local parsed = parse_qline_line(candidate)
        if parsed then
            return parsed
        end
    end

    return nil
end

local function airport_display_name(section)
    if type(section) ~= "table" then
        return ""
    end

    local candidates = {
        section.name,
        section.airport_name,
        section.icao_name,
        section.location_name,
        section.icao_code,
    }

    for _, candidate in ipairs(candidates) do
        local normalized = trim(candidate)
        if normalized ~= "" then
            return normalized
        end
    end

    return ""
end

local function signed_distance_to_route_segment_km(lat, lon, wp1, wp2)
    if type(wp1) ~= "table" or type(wp2) ~= "table" then
        return math.huge
    end

    local mean_lat = math.rad((num(lat) + num(wp1.lat) + num(wp2.lat)) / 3)
    local x1 = math.rad(normalize_lon_delta_deg(num(wp1.lon) - lon)) * math.cos(mean_lat) * geodesic.EARTH_RADIUS_KM
    local y1 = math.rad(num(wp1.lat) - lat) * geodesic.EARTH_RADIUS_KM
    local x2 = math.rad(normalize_lon_delta_deg(num(wp2.lon) - lon)) * math.cos(mean_lat) * geodesic.EARTH_RADIUS_KM
    local y2 = math.rad(num(wp2.lat) - lat) * geodesic.EARTH_RADIUS_KM
    local dx = x2 - x1
    local dy = y2 - y1
    local len_sq = dx * dx + dy * dy

    if len_sq <= 1e-6 then
        return math.sqrt(x1 * x1 + y1 * y1)
    end

    local t = -(x1 * dx + y1 * dy) / len_sq
    if t < 0 then
        t = 0
    elseif t > 1 then
        t = 1
    end

    local proj_x = x1 + dx * t
    local proj_y = y1 + dy * t
    return math.sqrt(proj_x * proj_x + proj_y * proj_y)
end

local function area_matches_route(route, center_lat, center_lon, radius_nm)
    if type(route) ~= "table" or type(route.waypoints) ~= "table" or #route.waypoints < 2 then
        return false
    end

    local corridor_km = 100 * NM_TO_KM
    local radius_km = math.max(0, num(radius_nm)) * NM_TO_KM
    local threshold_km = corridor_km + radius_km

    for index = 1, #route.waypoints - 1 do
        local wp1 = route.waypoints[index]
        local wp2 = route.waypoints[index + 1]
        local distance_km = signed_distance_to_route_segment_km(center_lat, center_lon, wp1, wp2)
        if distance_km <= threshold_km then
            return true
        end
    end

    return false
end

local function severity_label(severity)
    return NOTAM_SEVERITY_LABELS[trim(severity)] or "Info"
end

local function severity_rank(severity)
    return NOTAM_SEVERITY_ORDER[trim(severity)] or 0
end

local function count_decode_fallback(stats)
    if type(stats) ~= "table" then
        return
    end
    stats.decode_fallbacks = num(stats.decode_fallbacks) + 1
end

local function add_severity_count(stats, severity)
    if type(stats) ~= "table" then
        return
    end
    local severity_counts = type(stats.severity) == "table" and stats.severity or {}
    stats.severity = severity_counts
    severity_counts[severity] = num(severity_counts[severity]) + 1
end

local function current_utc_epoch()
    return os.time()
end

local function utc_offset_seconds(epoch)
    epoch = num(epoch, os.time())
    local local_table = os.date("*t", epoch)
    local utc_table = os.date("!*t", epoch)
    if type(local_table) ~= "table" or type(utc_table) ~= "table" then
        return 0
    end
    local_table.isdst = false
    utc_table.isdst = false
    return os.difftime(os.time(local_table), os.time(utc_table))
end

local function utc_epoch_from_parts(year, month, day, hour, minute, second)
    local local_epoch = os.time({
        year = num(year),
        month = num(month),
        day = num(day),
        hour = num(hour),
        min = num(minute),
        sec = num(second),
        isdst = false,
    })
    if local_epoch == nil then
        return nil
    end
    return local_epoch + utc_offset_seconds(local_epoch)
end

local function parse_notam_year(two_digit_year)
    local year = tonumber(two_digit_year)
    if year == nil then
        return nil
    end
    if year >= 80 then
        return 1900 + year
    end
    return 2000 + year
end

local function parse_notam_dtg_utc(value)
    local normalized = upper_trim(value)
    if normalized == "" or normalized == "PERM" then
        return nil
    end

    local year, month, day, hour, minute, second = string.match(normalized,
        "^(%d%d%d%d)%-(%d%d)%-(%d%d)%s+(%d%d):(%d%d):?(%d%d?)?$")
    if year then
        return utc_epoch_from_parts(year, month, day, hour, minute, second or 0)
    end

    year, month, day, hour, minute, second = string.match(normalized, "^(%d%d%d%d)(%d%d)(%d%d)(%d%d)(%d%d)(%d%d?)$")
    if year then
        return utc_epoch_from_parts(year, month, day, hour, minute, second or 0)
    end

    year, month, day, hour, minute = string.match(normalized, "^(%d%d%d%d)(%d%d)(%d%d)(%d%d)(%d%d)$")
    if year then
        return utc_epoch_from_parts(year, month, day, hour, minute, 0)
    end

    local short_year
    short_year, month, day, hour, minute = string.match(normalized, "^(%d%d)(%d%d)(%d%d)(%d%d)(%d%d)$")
    if short_year then
        return utc_epoch_from_parts(parse_notam_year(short_year), month, day, hour, minute, 0)
    end

    return nil
end

local function format_notam_epoch_utc(epoch)
    if epoch == nil then
        return ""
    end
    return os.date("!%Y-%m-%d %H:%M UTC", epoch)
end

local function format_notam_dtg(raw_value, epoch)
    local raw = upper_trim(raw_value)
    if raw == "PERM" then
        return "Permanent"
    end
    if epoch ~= nil then
        return format_notam_epoch_utc(epoch)
    end
    return trim(raw_value)
end

local function build_notam_window(effective_raw, expire_raw, effective_epoch, expire_epoch)
    local parts = {}
    local effective_display = format_notam_dtg(effective_raw, effective_epoch)
    local expire_display = format_notam_dtg(expire_raw, expire_epoch)

    if effective_display ~= "" and effective_display ~= "Permanent" then
        parts[#parts + 1] = "Effective: " .. effective_display
    end
    if upper_trim(expire_raw) == "PERM" then
        parts[#parts + 1] = "Permanent"
    elseif expire_display ~= "" then
        parts[#parts + 1] = "Expires: " .. expire_display
    end
    if #parts == 0 then
        return "Validity: not specified"
    end
    return table.concat(parts, " | ")
end

local function is_notam_expired(expire_raw, expire_epoch, snapshot_epoch)
    local normalized_expire = upper_trim(expire_raw)
    if normalized_expire == "" or normalized_expire == "PERM" then
        return false
    end
    if expire_epoch == nil or snapshot_epoch == nil then
        return false
    end
    return snapshot_epoch >= expire_epoch
end

local function decode_notam_qcode(qcode, fallback_category, stats)
    qcode = upper_trim(qcode)
    local subject_code = ""
    local status_code = ""
    if string.sub(qcode, 1, 1) == "Q" and #qcode >= 5 then
        subject_code = string.sub(qcode, 2, 3)
        status_code = string.sub(qcode, 4, 5)
    end

    local category_code = string.sub(subject_code, 1, 1)
    if category_code == "" then
        category_code = upper_trim(fallback_category)
    end

    local type_group = NOTAM_TYPE_GROUPS[category_code] or "Other"
    local subject_label = NOTAM_SUBJECT_LABELS[subject_code]
    local status_label = NOTAM_STATUS_LABELS[status_code]

    if subject_code ~= "" and subject_label == nil then
        count_decode_fallback(stats)
    end
    if status_code ~= "" and status_label == nil then
        count_decode_fallback(stats)
    end

    if subject_label == nil or subject_label == "" then
        if subject_code ~= "" then
            subject_label = string.format("%s (%s)", type_group, subject_code)
        else
            subject_label = type_group
        end
    end

    if status_label == nil or status_label == "" then
        if status_code ~= "" then
            status_label = string.format("Status %s", status_code)
        else
            status_label = "Status unknown"
        end
    end

    local severity = "info"
    if NOTAM_CLOSED_STATUS_CODES[status_code] then
        severity = "closed"
    elseif string.sub(status_code, 1, 1) == "H" or NOTAM_HAZARD_SUBJECT_CODES[subject_code] then
        severity = "hazard"
    elseif NOTAM_LIMITED_STATUS_CODES[status_code] then
        severity = "limited"
    elseif string.sub(status_code, 1, 1) == "A" or string.sub(status_code, 1, 1) == "C" then
        severity = "advisory"
    end

    return {
        subject_code = subject_code,
        status_code = status_code,
        subject_label = subject_label,
        status_label = status_label,
        type_group = type_group,
        severity = severity,
        display_title = string.format("%s - %s", subject_label, status_label),
    }
end

local function normalize_airport_notam_record(record, snapshot_epoch, stats, airport_icao, label, index)
    if type(record) ~= "table" then
        return nil
    end

    local qcode = upper_trim(record.notam_qcode)
    local text = compact_whitespace(record.notam_text)
    local raw = compact_whitespace(record.notam_raw)
    local effective = trim(record.date_effective)
    local expire = trim(record.date_expire)
    local effective_epoch = parse_notam_dtg_utc(effective)
    local expire_epoch = parse_notam_dtg_utc(expire)
    local decoded = decode_notam_qcode(qcode, record.notam_qcode_category, stats)
    local is_expired = is_notam_expired(expire, expire_epoch, snapshot_epoch)

    if type(stats) == "table" then
        stats.total_airport = num(stats.total_airport) + 1
    end
    if is_expired then
        if type(stats) == "table" then
            stats.expired_airport = num(stats.expired_airport) + 1
        end
        debug_log(string.format(
            "normalize_notams: airport[%s] skip index=%d id=%s expired snapshot=%s expire=%s icao=%s",
            label ~= "" and label or "?",
            num(index),
            trim(record.notam_id),
            format_notam_epoch_utc(snapshot_epoch),
            format_notam_dtg(expire, expire_epoch),
            upper_trim(airport_icao)
        ))
        return nil
    end

    if type(stats) == "table" then
        stats.active_airport = num(stats.active_airport) + 1
    end
    add_severity_count(stats, decoded.severity)

    return {
        id = trim(record.notam_id),
        qcode = qcode,
        category = upper_trim(record.notam_qcode_category),
        subject = upper_trim(record.notam_qcode_subject),
        status = upper_trim(record.notam_qcode_status),
        subject_code = decoded.subject_code,
        status_code = decoded.status_code,
        subject_label = decoded.subject_label,
        status_label = decoded.status_label,
        type_group = decoded.type_group,
        severity = decoded.severity,
        severity_label = severity_label(decoded.severity),
        display_title = decoded.display_title,
        effective = effective,
        effective_epoch_utc = effective_epoch,
        expire = expire,
        expire_epoch_utc = expire_epoch,
        display_window = build_notam_window(effective, expire, effective_epoch, expire_epoch),
        is_expired = false,
        schedule = trim(record.notam_schedule),
        text = text ~= "" and text or raw,
        raw = raw ~= "" and raw or text,
    }
end

local function normalize_airport_notam_group(section, label, snapshot_epoch, stats)
    section = type(section) == "table" and section or {}
    label = trim(label)

    local records = {}
    for index, record in ipairs(as_array(section.notam)) do
        local normalized = normalize_airport_notam_record(record, snapshot_epoch, stats, section.icao_code, label, index)
        if normalized then
            records[#records + 1] = normalized
        end
    end

    debug_log(string.format(
        "normalize_notams: airport[%s] icao=%s name=%s records=%d",
        label ~= "" and label or "?",
        upper_trim(section.icao_code),
        airport_display_name(section),
        #records
    ))

    return {
        icao = upper_trim(section.icao_code),
        name = airport_display_name(section),
        lat = tonumber(section.pos_lat),
        lon = tonumber(section.pos_long),
        records = records,
        highest_severity = "info",
    }
end

local function normalize_area_notam_record(record, route, snapshot_epoch, stats, index)
    if type(record) ~= "table" then
        debug_log(string.format("normalize_notams: area[%d] skip non-table record", num(index)))
        return nil
    end

    if type(stats) == "table" then
        stats.total_area = num(stats.total_area) + 1
    end

    local qline = parse_qline(record)
    if not qline or qline.scope == "" then
        debug_log(string.format(
            "normalize_notams: area[%d] skip id=%s missing_or_invalid_qline",
            num(index),
            trim(record.notam_id)
        ))
        return nil
    end

    if not string.find(qline.scope, "E", 1, true) and not string.find(qline.scope, "W", 1, true) then
        debug_log(string.format(
            "normalize_notams: area[%d] skip id=%s scope=%s airport_only",
            num(index),
            trim(record.notam_id),
            qline.scope
        ))
        return nil
    end

    local text = compact_whitespace(record.notam_text)
    local raw = compact_whitespace(record.notam_report)
    local effective = trim(record.notam_effective_dtg)
    local expire = trim(record.notam_expire_dtg)
    local effective_epoch = parse_notam_dtg_utc(effective)
    local expire_epoch = parse_notam_dtg_utc(expire)
    local decoded = decode_notam_qcode(qline.qcode ~= "" and qline.qcode or upper_trim(record.notam_qcode), qline.qcode, stats)
    local is_expired = is_notam_expired(expire, expire_epoch, snapshot_epoch)

    if is_expired then
        if type(stats) == "table" then
            stats.expired_area = num(stats.expired_area) + 1
        end
        debug_log(string.format(
            "normalize_notams: area[%d] skip id=%s expired snapshot=%s expire=%s icao=%s",
            num(index),
            trim(record.notam_id),
            format_notam_epoch_utc(snapshot_epoch),
            format_notam_dtg(expire, expire_epoch),
            upper_trim(record.icao_id ~= nil and record.icao_id or qline.region)
        ))
        return nil
    end

    local matches_route = area_matches_route(route, qline.center_lat, qline.center_lon, qline.radius_nm)
    if type(stats) == "table" then
        stats.active_area = num(stats.active_area) + 1
        if matches_route then
            stats.route_relevant_area = num(stats.route_relevant_area) + 1
        end
    end
    add_severity_count(stats, decoded.severity)

    debug_log(string.format(
        "normalize_notams: area[%d] accept id=%s qcode=%s scope=%s severity=%s center=%.4f,%.4f radius_nm=%s matches_route=%s icao=%s text=%s",
        num(index),
        trim(record.notam_id),
        qline.qcode,
        qline.scope,
        decoded.severity,
        qline.center_lat,
        qline.center_lon,
        tostring(qline.radius_nm),
        tostring(matches_route),
        upper_trim(record.icao_id ~= nil and record.icao_id or qline.region),
        string.sub(text ~= "" and text or raw, 1, 96)
    ))

    return {
        id = trim(record.notam_id),
        qcode = qline.qcode ~= "" and qline.qcode or upper_trim(record.notam_qcode),
        scope = qline.scope,
        icao = upper_trim(record.icao_id ~= nil and record.icao_id or qline.region),
        subject_code = decoded.subject_code,
        status_code = decoded.status_code,
        subject_label = decoded.subject_label,
        status_label = decoded.status_label,
        type_group = decoded.type_group,
        severity = decoded.severity,
        severity_label = severity_label(decoded.severity),
        display_title = decoded.display_title,
        effective = effective,
        effective_epoch_utc = effective_epoch,
        expire = expire,
        expire_epoch_utc = expire_epoch,
        display_window = build_notam_window(effective, expire, effective_epoch, expire_epoch),
        is_expired = false,
        schedule = trim(record.notam_schedule),
        text = text ~= "" and text or raw,
        raw = raw ~= "" and raw or text,
        center_lat = qline.center_lat,
        center_lon = qline.center_lon,
        radius_nm = qline.radius_nm,
        matches_route = matches_route,
    }
end

local function normalize_notams(data, route, snapshot_epoch)
    data = type(data) == "table" and data or {}
    local notams = type(data.notams) == "table" and data.notams or {}
    local areas = {}
    local area_source = as_array(notams.notamdrec)
    snapshot_epoch = num(snapshot_epoch, current_utc_epoch())
    local route_waypoint_count = 0
    local stats = {
        total_airport = 0,
        expired_airport = 0,
        active_airport = 0,
        total_area = 0,
        expired_area = 0,
        active_area = 0,
        route_relevant_area = 0,
        decode_fallbacks = 0,
        severity = {
            closed = 0,
            hazard = 0,
            limited = 0,
            advisory = 0,
            info = 0,
        },
    }
    if type(route) == "table" and type(route.waypoints) == "table" then
        route_waypoint_count = #route.waypoints
    end

    debug_log(string.format(
        "normalize_notams: begin route_waypoints=%d top_level_area_records=%d snapshot=%s",
        route_waypoint_count,
        #area_source,
        format_notam_epoch_utc(snapshot_epoch)
    ))

    for index, record in ipairs(area_source) do
        local normalized = normalize_area_notam_record(record, route, snapshot_epoch, stats, index)
        if normalized then
            areas[#areas + 1] = normalized
        end
    end

    local origin_group = normalize_airport_notam_group(data.origin, "origin", snapshot_epoch, stats)
    local destination_group = normalize_airport_notam_group(data.destination, "destination", snapshot_epoch, stats)
    local alternate_group = normalize_airport_notam_group(data.alternate, "alternate", snapshot_epoch, stats)
    local route_relevant = 0
    for _, record in ipairs(areas) do
        if record.matches_route then
            route_relevant = route_relevant + 1
        end
    end
    for _, group in ipairs({ origin_group, destination_group, alternate_group }) do
        local highest = "info"
        for _, record in ipairs(group.records or {}) do
            if severity_rank(record.severity) > severity_rank(highest) then
                highest = record.severity
            end
        end
        group.highest_severity = highest
    end

    debug_log(string.format(
        "normalize_notams: summary origin=%d destination=%d alternate=%d area_kept=%d area_route_relevant=%d",
        #(origin_group.records or {}),
        #(destination_group.records or {}),
        #(alternate_group.records or {}),
        #areas,
        route_relevant
    ))
    debug_log(string.format(
        "normalize_notams: filter airport_total=%d airport_expired=%d airport_active=%d area_total=%d area_expired=%d area_active=%d area_route_relevant=%d decode_fallbacks=%d severity=closed:%d hazard:%d limited:%d advisory:%d info:%d",
        num(stats.total_airport),
        num(stats.expired_airport),
        num(stats.active_airport),
        num(stats.total_area),
        num(stats.expired_area),
        num(stats.active_area),
        num(stats.route_relevant_area),
        num(stats.decode_fallbacks),
        num(stats.severity.closed),
        num(stats.severity.hazard),
        num(stats.severity.limited),
        num(stats.severity.advisory),
        num(stats.severity.info)
    ))

    return {
        airports = {
            origin = origin_group,
            destination = destination_group,
            alternate = alternate_group,
        },
        areas = areas,
        stats = stats,
    }
end

local function read_num(prop, fallback)
    local value = get(prop)
    if type(value) == "number" then
        return value
    end
    return fallback or 0
end

local function write_num(prop, value)
    set(prop, round(value))
end

local function total_capacity(capacities)
    local total = 0
    for _, capacity in pairs(capacities or {}) do
        total = total + num(capacity)
    end
    return total
end

local function split_proportionally(total, capacities)
    total = math.max(0, round(total))
    capacities = capacities or {}

    local keys = {}
    local max_total = 0
    for key, capacity in pairs(capacities) do
        keys[#keys + 1] = key
        max_total = max_total + math.max(0, round(capacity))
    end
    table.sort(keys)

    if total <= 0 or #keys == 0 or max_total <= 0 then
        local empty = {}
        for _, key in ipairs(keys) do
            empty[key] = 0
        end
        return empty, total > max_total
    end

    local clamped_total = math.min(total, max_total)
    local remaining = clamped_total
    local result = {}
    local fractions = {}

    for _, key in ipairs(keys) do
        local capacity = math.max(0, round(capacities[key]))
        local exact = clamped_total * capacity / max_total
        local base = math.min(capacity, math.floor(exact))
        result[key] = base
        remaining = remaining - base
        fractions[#fractions + 1] = {
            key = key,
            capacity = capacity,
            fraction = exact - base,
        }
    end

    table.sort(fractions, function(left, right)
        if left.fraction == right.fraction then
            return left.key < right.key
        end
        return left.fraction > right.fraction
    end)

    while remaining > 0 do
        local progressed = false
        for _, item in ipairs(fractions) do
            if remaining <= 0 then
                break
            end
            if result[item.key] < item.capacity then
                result[item.key] = result[item.key] + 1
                remaining = remaining - 1
                progressed = true
            end
        end
        if not progressed then
            break
        end
    end

    return result, total > max_total
end

local function url_encode(value)
    local encoded = tostring(value or "")
    encoded = string.gsub(encoded, "\n", "\r\n")
    encoded = string.gsub(encoded, "([^%w%-_%.~])", function(char)
        return string.format("%%%02X", string.byte(char))
    end)
    return encoded
end

local function count_array_items(items)
    if type(items) ~= "table" then
        return 0
    end
    local count = 0
    for _ in ipairs(items) do
        count = count + 1
    end
    return count
end

local function describe_table_keys(value, limit)
    if type(value) ~= "table" then
        return "<non-table>"
    end

    local keys = {}
    local max_keys = math.max(1, round(limit or 8))
    for key in pairs(value) do
        keys[#keys + 1] = tostring(key)
        if #keys >= max_keys then
            break
        end
    end
    table.sort(keys)

    if #keys == 0 then
        return "<empty>"
    end
    return table.concat(keys, ",")
end

local function describe_fix(fix)
    if type(fix) ~= "table" then
        return "<non-table fix>"
    end
    return string.format(
        "ident=%s name=%s type=%s lat=%s lon=%s via=%s alt=%s",
        tostring(fix.ident),
        tostring(fix.name),
        tostring(fix.type),
        tostring(fix.pos_lat),
        tostring(fix.pos_long),
        tostring(fix.via_airway),
        tostring(fix.altitude_feet)
    )
end

local function is_runway_pseudo_fix(ident)
    ident = upper_trim(ident)
    if ident == "" then
        return false
    end
    return string.match(ident, "^DE%d%d?[LRC]?$") ~= nil
end

local function airport_waypoint(section)
    if type(section) ~= "table" then
        return nil
    end

    local ident = upper_trim(section.icao_code)
    local lat = tonumber(section.pos_lat)
    local lon = tonumber(section.pos_long)
    if ident == "" or lat == nil or lon == nil then
        return nil
    end

    return {
        name = ident,
        lat = lat,
        lon = lon,
        wpType = 1,
        altitude = round(section.elevation or 0),
        via = nil,
    }
end

local function summarize_flight(data)
    local general = type(data.general) == "table" and data.general or {}
    local origin = type(data.origin) == "table" and data.origin or {}
    local destination = type(data.destination) == "table" and data.destination or {}

    local flight_id = upper_trim(general.icao_airline) .. trim(general.flight_number)
    flight_id = trim(flight_id)
    local route_id = upper_trim(origin.icao_code)
    if route_id ~= "" and upper_trim(destination.icao_code) ~= "" then
        route_id = route_id .. "-" .. upper_trim(destination.icao_code)
    elseif route_id == "" then
        route_id = upper_trim(destination.icao_code)
    end

    if flight_id ~= "" and route_id ~= "" then
        return flight_id .. " " .. route_id
    end
    if route_id ~= "" then
        return route_id
    end
    if flight_id ~= "" then
        return flight_id
    end
    return "SimBrief"
end

local function ensure_app_state(session)
    if session then
        session.services = session.services or {}
        return session.services
    end
    fallback_state = fallback_state or {}
    return fallback_state
end

local function reset_state_fields(state)
    state.status = "idle"
    state.last_error = nil
    state.last_summary = nil
    state.last_payload = nil
    state.last_warnings = {}
    state.last_username = ""
    return state
end

function SimBrief.get_state(session)
    local app_state = ensure_app_state(session)
    app_state.simbrief = app_state.simbrief or {
        status = "idle",
        request_serial = 0,
        last_username = "",
        last_summary = nil,
        last_error = nil,
        last_payload = nil,
        last_warnings = {},
    }
    return app_state.simbrief
end

function SimBrief.reset_state(session)
    local state = SimBrief.get_state(session)
    reset_state_fields(state)
    return state
end

function SimBrief.build_url(username)
    return "https://www.simbrief.com/api/xml.fetcher.php?username=" .. url_encode(trim(username)) .. "&json=1"
end

function SimBrief.normalize_route(data)
    data = type(data) == "table" and data or {}
    local navlog = type(data.navlog) == "table" and data.navlog or {}
    local fixes = type(navlog.fix) == "table" and navlog.fix or {}
    local waypoints = {}
    local previous_ident = nil

    debug_log(string.format(
        "normalize_route: navlog.fix type=%s array_items=%d keys=%s",
        type(navlog.fix),
        count_array_items(fixes),
        describe_table_keys(fixes)
    ))

    for index, fix in ipairs(fixes) do
        if type(fix) == "table" then
            local ident = upper_trim(fix.ident ~= nil and fix.ident or fix.name)
            local fix_type = trim(fix.type)
            local lat = tonumber(fix.pos_lat)
            local lon = tonumber(fix.pos_long)

            if ident == "" then
                debug_log(string.format("normalize_route: skip fix[%d] missing ident (%s)", index, describe_fix(fix)))
            elseif lat == nil or lon == nil then
                debug_log(string.format("normalize_route: skip fix[%d] missing coordinates (%s)", index, describe_fix(fix)))
            elseif fix_type ~= "wpt" and fix_type ~= "apt" then
                debug_log(string.format("normalize_route: skip fix[%d] unsupported type=%s (%s)", index, tostring(fix.type), describe_fix(fix)))
            elseif is_runway_pseudo_fix(ident) then
                debug_log(string.format("normalize_route: skip fix[%d] runway pseudo-fix (%s)", index, describe_fix(fix)))
            elseif ident == previous_ident then
                debug_log(string.format("normalize_route: skip fix[%d] consecutive duplicate ident=%s", index, ident))
            else
                waypoints[#waypoints + 1] = {
                    name = ident,
                    lat = lat,
                    lon = lon,
                    wpType = fix_type == "apt" and 1 or 11,
                    altitude = round(fix.altitude_feet or 0),
                    via = trim(fix.via_airway),
                }
                previous_ident = ident
                debug_log(string.format(
                    "normalize_route: accepted fix[%d] ident=%s wpType=%s lat=%.6f lon=%.6f via=%s",
                    index,
                    ident,
                    tostring(fix_type == "apt" and 1 or 11),
                    lat,
                    lon,
                    trim(fix.via_airway)
                ))
            end
        else
            debug_log(string.format("normalize_route: skip non-table fix[%d] type=%s", index, type(fix)))
        end
    end

    local origin_wp = airport_waypoint(data.origin)
    local destination_wp = airport_waypoint(data.destination)

    if origin_wp then
        if #waypoints == 0 or waypoints[1].name ~= origin_wp.name then
            table.insert(waypoints, 1, origin_wp)
            debug_log(string.format("normalize_route: inserted origin airport ident=%s", origin_wp.name))
        else
            waypoints[1].wpType = 1
            debug_log(string.format("normalize_route: normalized first waypoint as origin airport ident=%s", origin_wp.name))
        end
    else
        debug_log("normalize_route: origin airport could not be derived from payload")
    end

    if destination_wp then
        if #waypoints == 0 or waypoints[#waypoints].name ~= destination_wp.name then
            waypoints[#waypoints + 1] = destination_wp
            debug_log(string.format("normalize_route: appended destination airport ident=%s", destination_wp.name))
        else
            waypoints[#waypoints].wpType = 1
            debug_log(string.format("normalize_route: normalized last waypoint as destination airport ident=%s", destination_wp.name))
        end
    else
        debug_log("normalize_route: destination airport could not be derived from payload")
    end

    for index = #waypoints, 2, -1 do
        if waypoints[index].name == waypoints[index - 1].name then
            debug_log(string.format(
                "normalize_route: removing duplicate final waypoint pair ident=%s at indexes %d/%d",
                tostring(waypoints[index].name),
                index - 1,
                index
            ))
            table.remove(waypoints, index)
        end
    end

    local names = {}
    for _, waypoint in ipairs(waypoints) do
        names[#names + 1] = waypoint.name
    end

    debug_log(string.format(
        "normalize_route: produced %d waypoints route=\"%s\"",
        #waypoints,
        table.concat(names, " ")
    ))

    return {
        waypoints = waypoints,
        route_string = table.concat(names, " "),
    }
end

function SimBrief.map_perfload(data)
    data = type(data) == "table" and data or {}
    local general = type(data.general) == "table" and data.general or {}
    local alternate = type(data.alternate) == "table" and data.alternate or {}
    local fuel = type(data.fuel) == "table" and data.fuel or {}
    local weights = type(data.weights) == "table" and data.weights or {}

    local warnings = {}
    local main_dist_nm = tonumber(general.route_distance)
    local alt_dist_nm = tonumber(alternate.distance)
    local main_altitude_ft = tonumber(general.initial_altitude)
    local alt_altitude_ft = tonumber(alternate.cruise_altitude)
    local taxi_fuel = tonumber(fuel.taxi)
    local requested_total_fuel = tonumber(fuel.plan_ramp)
    if requested_total_fuel == nil then
        local plan_takeoff = tonumber(fuel.plan_takeoff)
        if plan_takeoff ~= nil and taxi_fuel ~= nil then
            requested_total_fuel = plan_takeoff + taxi_fuel
        end
    end

    if main_dist_nm == nil or main_altitude_ft == nil or taxi_fuel == nil or requested_total_fuel == nil then
        warnings[#warnings + 1] = "missing_perfload"
        return nil, warnings
    end

    local zone_split, pax_clamped = split_proportionally(
        tonumber(weights.pax_count) or tonumber(general.passengers) or 0,
        PAX_CAPACITY
    )
    local cargo_split, cargo_clamped = split_proportionally(tonumber(weights.cargo) or 0, CARGO_CAPACITY)
    if pax_clamped then
        warnings[#warnings + 1] = "pax_clamped"
    end
    if cargo_clamped then
        warnings[#warnings + 1] = "cargo_clamped"
    end

    local tank_values = Loadout.distribute_fuel(requested_total_fuel)
    local target_total_fuel = Loadout.sum_tanks(tank_values)

    if alt_dist_nm == nil then
        alt_dist_nm = 0
        warnings[#warnings + 1] = "missing_alternate"
    end
    if alt_altitude_ft == nil then
        alt_altitude_ft = main_altitude_ft
        warnings[#warnings + 1] = "missing_alternate_altitude"
    end

    return {
        main_dist = round(main_dist_nm * NM_TO_KM),
        alt_dist = round(alt_dist_nm * NM_TO_KM),
        main_fl = clamp(round(main_altitude_ft / 100), 200, 390),
        alt_fl = clamp(round(alt_altitude_ft / 100), 200, 390),
        taxi_fuel = math.max(0, round(taxi_fuel)),
        requested_total_fuel = math.max(0, round(requested_total_fuel)),
        target_total_fuel = math.max(0, round(target_total_fuel)),
        zone_1 = zone_split.zone_1 or 0,
        zone_2 = zone_split.zone_2 or 0,
        zone_4 = zone_split.zone_4 or 0,
        zone_5 = zone_split.zone_5 or 0,
        zone_6 = zone_split.zone_6 or 0,
        cargo_1 = cargo_split.cargo_1 or 0,
        cargo_2 = cargo_split.cargo_2 or 0,
        tank_1 = tank_values.tank_1 or 0,
        tank_4 = tank_values.tank_4 or 0,
        tank_2L = tank_values.tank_2L or 0,
        tank_2R = tank_values.tank_2R or 0,
        tank_3L = tank_values.tank_3L or 0,
        tank_3R = tank_values.tank_3R or 0,
    }, warnings
end

function SimBrief.build_import_payload(data, fetched_at_epoch_utc)
    data = type(data) == "table" and data or {}
    fetched_at_epoch_utc = num(fetched_at_epoch_utc, current_utc_epoch())

    local route = SimBrief.normalize_route(data)
    local perfload, perf_warnings = SimBrief.map_perfload(data)
    local notams = normalize_notams(data, route, fetched_at_epoch_utc)
    local warnings = {}

    debug_log(string.format(
        "build_import_payload: summary=%s route_waypoints=%d perfload=%s area_notams=%d fetched_at=%s",
        summarize_flight(data),
        #(route.waypoints or {}),
        tostring(type(perfload) == "table"),
        #(notams.areas or {}),
        format_notam_epoch_utc(fetched_at_epoch_utc)
    ))

    if #route.waypoints == 0 then
        warnings[#warnings + 1] = "missing_route"
        debug_log("build_import_payload: route missing after normalization")
    end
    for _, warning in ipairs(perf_warnings or {}) do
        warnings[#warnings + 1] = warning
        debug_log("build_import_payload: perf warning=" .. tostring(warning))
    end

    return {
        summary = summarize_flight(data),
        fetched_at_epoch_utc = fetched_at_epoch_utc,
        warnings = warnings,
        route = route,
        perfload = perfload,
        notams = notams,
        flight = {
            airline = upper_trim(data.general and data.general.icao_airline),
            flight_number = trim(data.general and data.general.flight_number),
            origin = upper_trim(data.origin and data.origin.icao_code),
            destination = upper_trim(data.destination and data.destination.icao_code),
            alternate = upper_trim(data.alternate and data.alternate.icao_code),
        },
    }
end

local function set_error_state(state, username, message)
    state.status = "error"
    state.last_username = trim(username)
    state.last_error = message
    state.last_payload = nil
    state.last_summary = nil
    state.last_warnings = {}
end

local function parse_error_message(contents, fallback)
    if type(contents) ~= "string" or contents == "" then
        return fallback
    end

    local candidates = {
        string.match(contents, "<message>([^<]+)</message>"),
        string.match(contents, "<error>([^<]+)</error>"),
        string.match(contents, "<description>([^<]+)</description>"),
    }

    for _, candidate in ipairs(candidates) do
        candidate = trim(candidate)
        if candidate ~= "" then
            return candidate
        end
    end

    return fallback
end

function SimBrief.fetch_latest_ofp(session, username, on_complete)
    local state = SimBrief.get_state(session)
    username = trim(username)
    if username == "" then
        set_error_state(state, username, "username_required")
        if type(on_complete) == "function" then
            on_complete(false, nil, state)
        end
        return false
    end

    state.request_serial = num(state.request_serial) + 1
    local request_serial = state.request_serial
    state.status = "loading"
    state.last_username = username
    state.last_error = nil
    state.last_payload = nil
    state.last_summary = nil
    state.last_warnings = {}

    local url = SimBrief.build_url(username)
    debug_log("fetch_latest_ofp: requesting " .. url)
    sasl.net.downloadFileContentsAsync(url, function(_, contents, is_ok, response_code_or_error)
        local callback_state = SimBrief.get_state(session)
        if num(callback_state.request_serial) ~= request_serial then
            debug_log(string.format(
                "fetch_latest_ofp: stale callback ignored request_serial=%s current=%s",
                tostring(request_serial),
                tostring(callback_state.request_serial)
            ))
            return
        end

        if not is_ok then
            debug_log(string.format(
                "fetch_latest_ofp: request failed code_or_error=%s body_preview=%s",
                tostring(response_code_or_error),
                tostring(type(contents) == "string" and string.sub(contents, 1, 160) or contents)
            ))
            set_error_state(
                callback_state,
                username,
                parse_error_message(contents, tostring(response_code_or_error or "download_failed"))
            )
            if type(on_complete) == "function" then
                on_complete(false, nil, callback_state)
            end
            return
        end

        local ok, decoded = pcall(json.decode, contents)
        if not ok or type(decoded) ~= "table" then
            debug_log(string.format(
                "fetch_latest_ofp: json decode failed ok=%s decoded_type=%s body_preview=%s",
                tostring(ok),
                type(decoded),
                tostring(type(contents) == "string" and string.sub(contents, 1, 160) or contents)
            ))
            set_error_state(callback_state, username, "invalid_response")
            if type(on_complete) == "function" then
                on_complete(false, nil, callback_state)
            end
            return
        end

        debug_log(string.format(
            "fetch_latest_ofp: decoded payload keys=%s",
            describe_table_keys(decoded, 12)
        ))
        local payload = SimBrief.build_import_payload(decoded, current_utc_epoch())
        callback_state.status = "ready"
        callback_state.last_username = username
        callback_state.last_summary = payload.summary
        callback_state.last_payload = payload
        callback_state.last_error = nil
        callback_state.last_warnings = shallow_copy(payload.warnings)

        if type(on_complete) == "function" then
            on_complete(true, payload, callback_state)
        end
    end)

    return true
end

function SimBrief.apply_import_to_fpln(_session, payload)
    payload = type(payload) == "table" and payload or {}
    local route = payload.route
    if type(route) ~= "table" or type(route.waypoints) ~= "table" or #route.waypoints == 0 then
        debug_log("apply_import_to_fpln: no route payload available")
        return false, "missing_route"
    end
    if type(normal_fpln) ~= "table" then
        debug_log("apply_import_to_fpln: normal_fpln table unavailable")
        return false, "route_unavailable"
    end

    local imported = {}
    for index, waypoint in ipairs(route.waypoints) do
        imported[index] = {
            name = waypoint.name,
            lat = waypoint.lat,
            lon = waypoint.lon,
            wpType = waypoint.wpType,
            altitude = waypoint.altitude,
            via = waypoint.via,
        }
        debug_log(string.format(
            "apply_import_to_fpln: waypoint[%d] name=%s lat=%s lon=%s wpType=%s alt=%s via=%s",
            index,
            tostring(waypoint.name),
            tostring(waypoint.lat),
            tostring(waypoint.lon),
            tostring(waypoint.wpType),
            tostring(waypoint.altitude),
            tostring(waypoint.via)
        ))
    end

    normal_fpln.waypoints = imported
    normal_fpln.routeString = route.route_string or ""
    debug_log(string.format(
        "apply_import_to_fpln: wrote %d waypoints routeString=\"%s\"",
        #imported,
        tostring(normal_fpln.routeString)
    ))
    if type(updateFplnViaFields) == "function" then
        updateFplnViaFields()
        debug_log("apply_import_to_fpln: updateFplnViaFields() completed")
    else
        debug_log("apply_import_to_fpln: updateFplnViaFields() unavailable")
    end
    return true
end

function SimBrief.apply_import_to_perfload(_session, payload)
    payload = type(payload) == "table" and payload or {}
    local perfload = payload.perfload
    if type(perfload) ~= "table" then
        return false, "missing_perfload"
    end

    local solver_values = {
        zone_1 = perfload.zone_1,
        zone_2 = perfload.zone_2,
        zone_4 = perfload.zone_4,
        zone_5 = perfload.zone_5,
        zone_6 = perfload.zone_6,
        cargo_1 = perfload.cargo_1,
        cargo_2 = perfload.cargo_2,
        kitchens = read_num(payload_props.kitchens),
        main_dist = perfload.main_dist,
        alt_dist = perfload.alt_dist,
        main_fl = perfload.main_fl,
        alt_fl = perfload.alt_fl,
        nav_fuel = 0,
        taxi_fuel = perfload.taxi_fuel,
        tank_1 = perfload.tank_1,
        tank_4 = perfload.tank_4,
        tank_2L = perfload.tank_2L,
        tank_2R = perfload.tank_2R,
        tank_3L = perfload.tank_3L,
        tank_3R = perfload.tank_3R,
        fc_wind_corr = read_num(payload_props.fc_wind_corr),
        fc_wind_corr_alt = read_num(payload_props.fc_wind_corr_alt),
        empty_weight = read_num(payload_props.empty_weight),
    }

    local nav_fuel = Loadout.solve_nav_fuel(solver_values, perfload.target_total_fuel or perfload.requested_total_fuel or 0)
    write_num(payload_props.zone_1, perfload.zone_1)
    write_num(payload_props.zone_2, perfload.zone_2)
    write_num(payload_props.zone_4, perfload.zone_4)
    write_num(payload_props.zone_5, perfload.zone_5)
    write_num(payload_props.zone_6, perfload.zone_6)
    write_num(payload_props.cargo_1, perfload.cargo_1)
    write_num(payload_props.cargo_2, perfload.cargo_2)
    write_num(payload_props.main_dist, perfload.main_dist)
    write_num(payload_props.alt_dist, perfload.alt_dist)
    write_num(payload_props.main_fl, perfload.main_fl)
    write_num(payload_props.alt_fl, perfload.alt_fl)
    write_num(payload_props.taxi_fuel, perfload.taxi_fuel)
    write_num(payload_props.nav_fuel, nav_fuel)
    write_num(payload_props.tank_1, perfload.tank_1)
    write_num(payload_props.tank_4, perfload.tank_4)
    write_num(payload_props.tank_2L, perfload.tank_2L)
    write_num(payload_props.tank_2R, perfload.tank_2R)
    write_num(payload_props.tank_3L, perfload.tank_3L)
    write_num(payload_props.tank_3R, perfload.tank_3R)

    return true
end

return SimBrief
