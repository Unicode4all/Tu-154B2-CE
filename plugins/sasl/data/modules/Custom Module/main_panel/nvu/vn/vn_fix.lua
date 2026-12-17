-- One-shot position-fix acquisition used by begin_sync() for a mid-flight
-- (airborne) resync. Unlike VN.correction (which trims drift while already
-- TRACKING), this establishes the *initial* along/cross-track position from a
-- radio fix instead of reading sim-truth lat/lon directly. Preference order:
-- RSBN beacon (primary Doppler-nav sensor) -> VOR/DME (KursMP) -> degraded
-- dead-reckoning estimate from truth position if neither locks in time.

local fix_gis = request("gis/init.lua")

local RSBN_SEARCH_RADIUS_KM = 300
local RSBN_LOCK_TIMEOUT = 8
local RSBN_MAX_ATTEMPTS = 3
local VOR_SEARCH_RADIUS_KM = 200
local VOR_LOCK_TIMEOUT = 8
local VOR_MAX_ATTEMPTS = 2
local FIX_ALONG_JITTER_KM = 3.0
local FIX_CROSS_JITTER_KM = 1.5

VN.fix.state = "idle"
VN.fix.leg = nil
VN.fix.on_result = nil
VN.fix.timer = 0
VN.fix.beacon = nil
VN.fix.rsbn_attempts = 0
VN.fix.vor_attempts = 0
VN.fix.tried_rsbn = {}
VN.fix.tried_vor = {}

local function distance_km(lat1, lon1, lat2, lon2)
    return fix_gis.haversineDistance(lat1, lon1, lat2, lon2)
end

local function set_fix_status(state_label, source_label, beacon_label)
    set(vn_fix_state, state_label or "")
    set(vn_fix_source, source_label or "")
    set(vn_fix_beacon, beacon_label or "")
end

-- Converts a beacon's true azimuth+distance to the aircraft into an
-- along/cross-track position on `leg`, expressed relative to the leg end
-- (same convention as the NVU S-counter and vn_correction's sm/zm).
-- Uses XNVU's calc_rsbn_corr geometry: Sm/Zm and the УК decomposition
-- reference are the beacon-relative values on the sphere, so the reference for
-- the true azimuth is the leg direction transported onto the beacon's meridian
-- (map_angle) — not the УК knob (stale at arm time) and not leg.DTK (ОЗМПУ,
-- offset from true by declination).
local function compute_fix_from_polar(leg, beacon_lat, beacon_lon, dist_km, azimuth_true)
    local corr = VN.api.rsbn_correction(leg, beacon_lat, beacon_lon)
    if not corr then
        return nil
    end
    local angle = math.rad(azimuth_true - corr.map_angle)
    return corr.sm + dist_km * math.cos(angle), corr.zm + dist_km * math.sin(angle)
end

local function finish(s_target, z_target, source)
    local on_result = VN.fix.on_result
    VN.fix.state = "idle"
    VN.fix.on_result = nil
    VN.fix.leg = nil
    VN.fix.beacon = nil
    set_fix_status("", source, "")
    if on_result then
        on_result(s_target, z_target, source)
    end
end

local function fallback(reason)
    local leg = VN.fix.leg
    local lat, lon = get(latitude), get(longitude)
    local metrics = VN.api.leg_geometry_metrics(leg, lat, lon)
    local s_target = metrics and (metrics.along_km - (tonumber(leg.S) or 0)) or -(tonumber(leg.S) or 0)
    local z_target = metrics and metrics.cross_km or 0
    if metrics then
        s_target = s_target + (math.random() * 2 - 1) * FIX_ALONG_JITTER_KM
        z_target = z_target + (math.random() * 2 - 1) * FIX_CROSS_JITTER_KM
    end
    VN.api.log_info(t("vn.log.fix.dead_reckoning", { reason = reason and t("vn.fix.reason." .. reason) or "" }))
    finish(s_target, z_target, "dead_reckoning")
end

local function select_rsbn()
    local lat, lon = get(latitude), get(longitude)
    local best, best_dist
    for _, beacon in ipairs(fix_gis.getAllRSBN()) do
        if not VN.fix.tried_rsbn[beacon.channel] then
            local in_box = beacon.lat >= lat - 3 and beacon.lat <= lat + 3 and
                beacon.lon >= lon - 3 and beacon.lon <= lon + 3
            local dist = in_box and distance_km(lat, lon, beacon.lat, beacon.lon) or math.huge
            if dist < RSBN_SEARCH_RADIUS_KM and (best_dist == nil or dist < best_dist) then
                best, best_dist = beacon, dist
            end
        end
    end
    return best
end

local function select_vor()
    local lat, lon = get(latitude), get(longitude)
    local candidates = fix_gis.queryRadius(lat, lon, VOR_SEARCH_RADIUS_KM, { NAV_VOR })
    for _, nav in ipairs(candidates) do
        local key = string.format("%.3f,%.3f", nav.lat, nav.lon)
        if nav.hasDME and not VN.fix.tried_vor[key] then
            return nav
        end
    end
    return nil
end

local start_rsbn_attempt
local start_vor_attempt

start_rsbn_attempt = function()
    local beacon = select_rsbn()
    if not beacon then
        VN.fix.state = "vor_start"
        return
    end
    VN.fix.beacon = beacon
    VN.fix.rsbn_attempts = VN.fix.rsbn_attempts + 1
    VN.fix.timer = 0
    VN.fix.state = "rsbn_tune"
    set_fix_status("vn.fix.state.rsbn_tune", nil, beacon.name or ("ch " .. tostring(beacon.channel)))
end

start_vor_attempt = function()
    local nav = select_vor()
    if not nav then
        fallback("no_beacon")
        return
    end
    VN.fix.beacon = nav
    VN.fix.vor_attempts = VN.fix.vor_attempts + 1
    VN.fix.timer = 0
    VN.fix.state = "vor_tune"
    set_fix_status("vn.fix.state.vor_tune", nil, nav.name or nav.id or "VOR")
end

function VN.fix.busy()
    return VN.fix.state ~= "idle"
end

function VN.fix.request(leg, on_result)
    VN.fix.leg = leg
    VN.fix.on_result = on_result
    VN.fix.tried_rsbn = {}
    VN.fix.tried_vor = {}
    VN.fix.rsbn_attempts = 0
    VN.fix.vor_attempts = 0
    VN.fix.beacon = nil
    VN.fix.timer = 0
    VN.api.log_info(t("vn.log.fix.start"))
    start_rsbn_attempt()
end

function VN.fix.cancel()
    if VN.fix.state == "idle" then
        return
    end
    VN.fix.state = "idle"
    VN.fix.on_result = nil
    VN.fix.leg = nil
    VN.fix.beacon = nil
    set_fix_status("", "", "")
end

function VN.fix.update(passed)
    if VN.fix.state == "idle" then
        return
    end

    if VN.fix.state == "vor_start" then
        start_vor_attempt()
        return
    end

    VN.fix.timer = VN.fix.timer + passed

    if VN.fix.state == "rsbn_tune" then
        local channel = VN.fix.beacon.channel
        local ten, one = math.floor(channel / 10), channel % 10
        if VN.api.apply_switch_action(get(rsbn_ch_ten), rsbn_ch_ten, ten, nil) then return end
        if VN.api.apply_switch_action(get(rsbn_ch_one), rsbn_ch_one, one, nil) then return end
        VN.fix.timer = 0
        VN.fix.state = "rsbn_lock"
        set_fix_status("vn.fix.state.rsbn_lock", nil, VN.fix.beacon.name)
    elseif VN.fix.state == "rsbn_lock" then
        if get(rsbn_rec) > 0 and get(rsbn_distance) > 0.1 then
            local s_target, z_target = compute_fix_from_polar(VN.fix.leg, VN.fix.beacon.lat, VN.fix.beacon.lon,
                get(rsbn_distance), get(rsbn_azimuth))
            if s_target then
                VN.api.log_info(t("vn.log.fix.rsbn_locked", {
                    name = VN.fix.beacon.name or ("ch " .. tostring(VN.fix.beacon.channel)),
                }))
                finish(s_target, z_target, "rsbn")
            else
                VN.fix.tried_rsbn[VN.fix.beacon.channel] = true
                start_rsbn_attempt()
            end
        elseif VN.fix.timer >= RSBN_LOCK_TIMEOUT then
            VN.fix.tried_rsbn[VN.fix.beacon.channel] = true
            if VN.fix.rsbn_attempts >= RSBN_MAX_ATTEMPTS then
                VN.fix.state = "vor_start"
            else
                start_rsbn_attempt()
            end
        end
    elseif VN.fix.state == "vor_tune" then
        if VN.api.apply_switch_action(get(nav1_frequency_hz), nav1_frequency_hz, VN.fix.beacon.freq, nil) then
            return
        end
        VN.fix.timer = 0
        VN.fix.state = "vor_lock"
        set_fix_status("vn.fix.state.vor_lock", nil, VN.fix.beacon.name or VN.fix.beacon.id)
    elseif VN.fix.state == "vor_lock" then
        local nav_ok = get(nav1_fail) == 0 and get(bus36_volt_pts250_2) > 100 and get(nav1_curs_mp_on) == 1
        local distance_nm = get(nav1_dme_distance_nm)
        if nav_ok and distance_nm > 0.1 and get(nav1_flag_from_to) ~= 0 then
            -- Relative bearing + true heading gives the true bearing to the
            -- station (+180 → true azimuth from it). The gyro course must not
            -- be used here: it is referenced to the alignment meridian, not
            -- true north, and would rotate the fix by the gyro-vs-true offset.
            local azimuth_true = (get(true_heading) + get(nav1_relative_bearing_deg) + 180) % 360
            local s_target, z_target = compute_fix_from_polar(VN.fix.leg, VN.fix.beacon.lat, VN.fix.beacon.lon,
                distance_nm * 1.852, azimuth_true)
            if s_target then
                VN.api.log_info(t("vn.log.fix.vor_locked", {
                    name = VN.fix.beacon.name or VN.fix.beacon.id or "VOR",
                }))
                finish(s_target, z_target, "vor")
            else
                VN.fix.tried_vor[string.format("%.3f,%.3f", VN.fix.beacon.lat, VN.fix.beacon.lon)] = true
                start_vor_attempt()
            end
        elseif VN.fix.timer >= VOR_LOCK_TIMEOUT then
            VN.fix.tried_vor[string.format("%.3f,%.3f", VN.fix.beacon.lat, VN.fix.beacon.lon)] = true
            if VN.fix.vor_attempts >= VOR_MAX_ATTEMPTS then
                fallback("no_lock")
            else
                start_vor_attempt()
            end
        end
    end
end
