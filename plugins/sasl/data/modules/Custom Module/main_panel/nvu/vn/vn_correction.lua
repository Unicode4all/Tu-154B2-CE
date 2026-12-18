-- RSBN automatic correction sub-state machine.

local corr_gis = request("gis/init.lua")
local CORR_IDLE, CORR_SELECT, CORR_TUNE, CORR_LOCK, CORR_DIAL = 0, 1, 2, 3, 4
local CORR_MAP, CORR_ENGAGE, CORR_MONITOR, CORR_DISENGAGE = 5, 6, 7, 8
local CORR_DONE, CORR_ABORTED = 9, 10

-- Reception envelope from NVU-B3 description (10-350 km); the bottom of that
-- range is an equipment limit, not a usable correction distance, so a much
-- higher floor is applied below.
local RSBN_MAX_USABLE_KM = 350
-- Below this the beacon's overhead cone and RSBN's slant-range-as-planar-range
-- error both grow; instructional material puts the practical minimum around
-- 30-50 km.
local RSBN_MIN_USABLE_KM = 30
local RSBN_PREFERRED_MIN_KM = 50
-- Conservative distance that further suppresses the slant-range effect at
-- cruise altitude without pushing into long-range signal/azimuth error.
local RSBN_IDEAL_KM = 100
local RSBN_PREFERRED_MAX_KM = 250
-- B-52 counter ranges the computed leg-relative sm/zm must fit within.
local NVU_S_LIMIT_KM = 950
local NVU_Z_LIMIT_KM = 500

VN.correction.state = CORR_IDLE
VN.correction.timer = 0
VN.correction.requested = false
VN.correction.beacon = nil
VN.correction.bad_channels = {}
VN.correction.stable_time = 0
VN.correction.loss_time = 0
VN.correction.growth_time = 0
VN.correction.last_residual = nil
VN.correction.backoff = 0

local function set_state(state)
    VN.correction.state = state
    VN.correction.timer = 0
    set(vn_correction_state, state)
end

local function distance_km(lat1, lon1, lat2, lon2)
    return corr_gis.haversineDistance(lat1, lon1, lat2, lon2)
end

local function publish_bad_channels()
    local parts = {}
    for channel in pairs(VN.correction.bad_channels) do
        parts[#parts + 1] = tostring(channel)
    end
    table.sort(parts)
    set(vn_corr_bad_channels, table.concat(parts, ","))
end

local function abort(reason)
    set(nvu_corr_on, 0)
    set_state(CORR_ABORTED)
    VN.correction.backoff = 600
    set(vn_corr_backoff, VN.correction.backoff)
    set(vn_last_error, tostring(reason or ""))
    VN.api.log_info(t("vn.log.corr.aborted", { reason = reason or "" }))
end

local function select_beacon()
    local lat, lon = get(latitude), get(longitude)
    -- During a Direct-To the flown geometry is the ad-hoc leg, not the plan leg.
    local leg = VN.directto.leg or VN.api.plan_leg(get(vn_active_leg_index))
    local best, best_score
    for _, beacon in ipairs(corr_gis.getAllRSBN()) do
        local in_box = beacon.lat >= lat - 3 and beacon.lat <= lat + 3 and
            beacon.lon >= lon - 3 and beacon.lon <= lon + 3
        local dist = in_box and distance_km(lat, lon, beacon.lat, beacon.lon) or math.huge
        -- Reject beacons outside the reliable reception envelope and anything
        -- too close (unstable overhead cone, and RSBN slant range read as
        -- planar range distorts sm/zm at short distance and cruise altitude).
        if dist >= RSBN_MIN_USABLE_KM and dist <= RSBN_MAX_USABLE_KM and
            not VN.correction.bad_channels[beacon.channel] then
            -- XNVU-faithful beacon-relative geometry (Sm/Zm) for the active leg.
            local corr = leg and VN.api.rsbn_correction(leg, beacon.lat, beacon.lon) or nil
            -- The beacon must be geometrically programmable for the active
            -- leg and its sm/zm must fit the B-52 counters.
            if corr and math.abs(corr.sm) <= NVU_S_LIMIT_KM and math.abs(corr.zm) <= NVU_Z_LIMIT_KM then
                -- Score favors a moderate stand-off distance around the
                -- conservative ideal, penalizing both the too-close cone/
                -- slant-range zone and the long-range signal/azimuth edge.
                local score
                if dist < RSBN_PREFERRED_MIN_KM then
                    score = (RSBN_PREFERRED_MIN_KM - dist) * 3 + math.abs(RSBN_PREFERRED_MIN_KM - RSBN_IDEAL_KM)
                elseif dist > RSBN_PREFERRED_MAX_KM then
                    score = (dist - RSBN_PREFERRED_MAX_KM) + math.abs(RSBN_PREFERRED_MAX_KM - RSBN_IDEAL_KM)
                else
                    score = math.abs(dist - RSBN_IDEAL_KM)
                end
                -- Mild preference for a beacon abeam the current leg (its foot
                -- falls within the leg span, 0 <= d <= 1) over one off the ends.
                if corr.d >= 0 and corr.d <= 1 then
                    score = score * 0.85
                end
                if best_score == nil or score < best_score then
                    best, best_score = beacon, score
                    best.distance = dist
                end
            end
        end
    end
    return best
end

local function active_values()
    if VN.api.normalized_active_set() == 2 then
        return get(current_S2), get(current_Z2), get(next_S2), get(next_Z2)
    end
    return get(current_S1), get(current_Z1), get(next_S1), get(next_Z1)
end

local function residual()
    local cur_s, cur_z, sm, zm = active_values()
    local angle = math.rad(get(rsbn_azimuth) - get(map_angle))
    local target_s = sm + get(rsbn_distance) * math.cos(angle)
    local target_z = zm + get(rsbn_distance) * math.sin(angle)
    return math.max(math.abs(cur_s - target_s), math.abs(cur_z - target_z))
end

function VN.correction.busy()
    return VN.correction.state > CORR_IDLE and VN.correction.state < CORR_DONE
end

function VN.correction.request()
    VN.correction.requested = true
end

function VN.correction.stop(reason)
    if VN.correction.busy() or get(nvu_corr_on) == 1 then
        abort(reason or "interlock")
    end
end

function VN.correction.update(passed)
    VN.correction.timer = VN.correction.timer + passed
    VN.correction.backoff = math.max(0, VN.correction.backoff - passed)
    set(vn_corr_backoff, VN.correction.backoff)

    -- Correction only ever runs while TRACKING (state 3); any departure from it
    -- (pause, fault, waiting on power, a resync writer flipping to SYNCING)
    -- means someone else owns the panel now.
    if VN.correction.busy() and (get(vn_armed) ~= 1 or get(nvu_changing_ort) ~= 0 or get(vn_state) ~= 3) then
        abort("interlock")
        return
    end

    if VN.correction.state == CORR_DONE or VN.correction.state == CORR_ABORTED then
        if VN.correction.timer >= vn_hum.action_delay() then
            set_state(CORR_IDLE)
            set(vn_correction_beacon, "")
        end
        return
    end

    if VN.correction.state == CORR_IDLE then
        local due = get(cfg_vn_auto_correction) == 1 and
            (VN.drift.est_km > 8 or VN.drift.last_correction_t == -math.huge or
                VN.api.now() - VN.drift.last_correction_t > 1200)
        if not VN.correction.requested and not due then
            return
        end
        local manual = VN.correction.requested
        VN.correction.requested = false
        if get(vn_armed) ~= 1 or get(vn_state) ~= 3 or get(on_ground) ~= 0 or
            get(nvu_changing_ort) ~= 0 or VN.api.writer_active() or
            (VN.correction.backoff > 0 and not manual) then
            return
        end
        local current_s = VN.api.normalized_active_set() == 2 and get(current_S2) or get(current_S1)
        local detent = math.max(get(nvu_turn_sel), 0) * 5
        if current_s >= -(detent + 10) then
            return
        end
        set_state(CORR_SELECT)
        set(vn_last_error, "")
        VN.api.log_info(t("vn.log.corr.start"))
    elseif VN.correction.state == CORR_SELECT then
        local beacon = select_beacon()
        if not beacon then
            abort(t("vn.log.corr.no_beacon"))
            return
        end
        VN.correction.beacon = beacon
        set(vn_correction_beacon, string.format("%s ch %02d", beacon.name or beacon.id or "RSBN", beacon.channel))
        VN.api.log_info(t("vn.log.corr.beacon_selected", {
            name = beacon.name or beacon.id or "RSBN",
            channel = beacon.channel,
            dist = string.format("%.0f", beacon.distance),
        }))
        set_state(CORR_TUNE)
    elseif VN.correction.state == CORR_TUNE then
        local channel = VN.correction.beacon.channel
        local ten, one = math.floor(channel / 10), channel % 10
        if VN.api.apply_switch_action(get(rsbn_ch_ten), rsbn_ch_ten, ten, nil) then return end
        if VN.api.apply_switch_action(get(rsbn_ch_one), rsbn_ch_one, one, t("vn.log.corr.tuned")) then return end
        set_state(CORR_LOCK)
    elseif VN.correction.state == CORR_LOCK then
        if get(rsbn_rec) > 0 and get(rsbn_distance) > 0.1 then
            local leg = VN.directto.leg or VN.api.plan_leg(get(vn_active_leg_index))
            local corr = VN.api.rsbn_correction(leg, VN.correction.beacon.lat, VN.correction.beacon.lon)
            if not corr then
                abort("invalid leg geometry")
                return
            end
            VN.correction.sm = corr.sm
            VN.correction.zm = corr.zm
            VN.correction.map_angle = corr.map_angle
            VN.correction.start_s, VN.correction.start_z = active_values()
            set_state(CORR_DIAL)
            local active_set = VN.api.normalized_active_set()
            VN.api.start_writer({
                { kind = "nvu", set_id = active_set, selector = -1, field = "next_s",
                    target = VN.correction.sm, tolerance = 0.25, fast_threshold = 4 },
                { kind = "nvu", set_id = active_set, selector = -2, field = "next_z",
                    target = VN.correction.zm, tolerance = 0.25, fast_threshold = 4 },
            }, function()
                VN.api.log_info(t("vn.log.corr.sm_zm", {
                    s = string.format("%.1f", VN.correction.sm),
                    z = string.format("%.1f", VN.correction.zm),
                }))
                set_state(CORR_MAP)
            end)
        elseif VN.correction.timer >= 30 then
            VN.correction.bad_channels[VN.correction.beacon.channel] = true
            publish_bad_channels()
            abort(t("vn.log.corr.no_lock"))
        end
    elseif VN.correction.state == CORR_DIAL then
        if not VN.api.writer_active() and VN.correction.timer > 1 then
            abort("counter entry interrupted")
        end
    elseif VN.correction.state == CORR_MAP then
        -- УК references the beacon's true meridian (XNVU calc_rsbn_corr): the
        -- sim's RSBN azimuth is a true bearing measured at the beacon, so the
        -- leg direction must be transported onto the beacon's meridian. Using
        -- the leg's own course (or ОЗМПУ leg.DTK) would rotate the corrected
        -- position around the beacon by the meridian convergence. Computed and
        -- stored at CORR_LOCK; recompute as a fallback, DTK as last resort.
        local target = VN.correction.map_angle
        if target == nil then
            local leg = VN.directto.leg or VN.api.plan_leg(get(vn_active_leg_index))
            local corr = leg and VN.api.rsbn_correction(leg, VN.correction.beacon.lat, VN.correction.beacon.lon) or nil
            target = corr and corr.map_angle or tonumber(leg and leg.DTK) or 0
        end
        local delta = VN.api.heading_delta(target, get(map_angle))
        if math.abs(delta) <= 0.2 then
            set(map_angle, target % 360)
            VN.api.log_info(t("vn.log.corr.map_angle", { value = string.format("%.1f", target) }))
            set_state(CORR_ENGAGE)
        else
            local rate = math.abs(delta) > 3 and 10 or 1
            set(map_angle, (get(map_angle) + math.max(-rate * passed, math.min(rate * passed, delta))) % 360)
        end
    elseif VN.correction.state == CORR_ENGAGE then
        if VN.api.apply_switch_action(get(nvu_corr_on), nvu_corr_on, 1, t("vn.log.corr.engaged")) then return end
        VN.correction.stable_time, VN.correction.loss_time, VN.correction.growth_time = 0, 0, 0
        VN.correction.last_residual = residual()
        set(vn_corr_residual, VN.correction.last_residual)
        set(vn_corr_stable_time, 0)
        set(vn_corr_loss_time, 0)
        set(vn_corr_growth_time, 0)
        set_state(CORR_MONITOR)
    elseif VN.correction.state == CORR_MONITOR then
        if get(rsbn_rec) <= 0 then
            VN.correction.loss_time = VN.correction.loss_time + passed
            set(vn_corr_loss_time, VN.correction.loss_time)
            if VN.correction.loss_time > 5 then abort("reception lost") end
            return
        end
        local value = residual()
        VN.correction.stable_time = value < 0.5 and (VN.correction.stable_time + passed) or 0
        if VN.correction.last_residual and value > VN.correction.last_residual + 0.05 then
            VN.correction.growth_time = VN.correction.growth_time + passed
        else
            VN.correction.growth_time = 0
        end
        VN.correction.last_residual = value
        set(vn_corr_residual, value)
        set(vn_corr_stable_time, VN.correction.stable_time)
        set(vn_corr_growth_time, VN.correction.growth_time)
        if VN.correction.growth_time >= 5 then
            abort(t("vn.log.corr.diverged"))
        elseif VN.correction.stable_time >= 3 then
            set_state(CORR_DISENGAGE)
        elseif VN.correction.timer >= 60 then
            abort("timeout")
        end
    elseif VN.correction.state == CORR_DISENGAGE then
        if VN.api.apply_switch_action(get(nvu_corr_on), nvu_corr_on, 0, nil) then return end
        local cur_s, cur_z = active_values()
        VN.api.log_info(t("vn.log.corr.applied", {
            ds = string.format("%.1f", cur_s - VN.correction.start_s),
            dz = string.format("%.1f", cur_z - VN.correction.start_z),
        }))
        VN.drift.last_correction_t = VN.api.now()
        VN.drift.reset(1)
        set(vn_last_error, "")
        set_state(CORR_DONE)
    end
end
