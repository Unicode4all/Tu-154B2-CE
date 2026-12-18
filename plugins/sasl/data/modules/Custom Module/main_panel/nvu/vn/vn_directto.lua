-- Direct-To sub-state machine: skip ahead to a flight-plan waypoint.

include("nav_funcs")

local DT_IDLE, DT_VALIDATE, DT_WRITE, DT_DONE, DT_ABORTED = 0, 1, 2, 3, 4

-- include() does not share virtual_navigator.lua's Lua locals, so these
-- mirror its ZPU_EXACT_EPSILON/ZPU_FAST_THRESHOLD values directly.
local ZPU_EXACT_EPSILON = 0.08
local ZPU_FAST_THRESHOLD = 1.0

VN.directto.state = DT_IDLE
VN.directto.timer = 0
VN.directto.requested = false
VN.directto.target_leg_index = nil
VN.directto.leg = nil

local function set_state(state)
    VN.directto.state = state
    VN.directto.timer = 0
    set(vn_directto_state, state)
end

local function abort(reason)
    set_state(DT_ABORTED)
    VN.directto.leg = nil
    set(vn_last_error, tostring(reason or ""))
    VN.api.log_info(t("vn.log.directto.aborted", { reason = reason or "" }))
end

function VN.directto.busy()
    return VN.directto.state > DT_IDLE and VN.directto.state < DT_DONE
end

function VN.directto.request(leg_index)
    VN.directto.requested = true
    VN.directto.target_leg_index = leg_index
end

function VN.directto.stop(reason)
    if VN.directto.busy() then
        abort(reason or "interlock")
    end
end

local function start_direct_to(target_index)
    local target_leg = VN.api.validate_leg(target_index)
    if not target_leg or target_leg.endLat == nil or target_leg.endLon == nil then
        abort(t("vn.log.directto.invalid_target"))
        return
    end

    local lat, lon = get(latitude), get(longitude)
    -- calcBearing is a TRUE bearing, but the ЗПУ counters work in the gyro
    -- frame (НВУ compares ЗПУ against ГПК course + курсовой корректор). Dial
    -- the bearing shifted by the current gyro-vs-true offset so the new leg
    -- is frame-consistent with the plan's ОЗМПУ values.
    local dtk_true = VN.api.heading_normalize(calcBearing(lat, lon, target_leg.endLat, target_leg.endLon))
    local gyro_offset = get(course_gpk) + get(compas_knob) - get(true_heading)
    local dtk = VN.api.heading_normalize(dtk_true + gyro_offset)
    local s_km = calcDistance(lat, lon, target_leg.endLat, target_leg.endLon) * 1.852

    local count = VN.api.plan_count()
    local next_index = target_index + 1
    local resume_leg = nil
    if next_index <= count then
        resume_leg = VN.api.validate_leg(next_index)
        if not resume_leg then
            VN.api.log_info(t("vn.log.directto.resume_leg_invalid", { leg = next_index }))
        end
    end

    VN.directto.leg = {
        DTK = dtk,
        reference_resolved = true,
        S = s_km,
        startLat = lat,
        startLon = lon,
        endLat = target_leg.endLat,
        endLon = target_leg.endLon,
    }

    local active_set = VN.api.normalized_active_set()
    local inactive_set = VN.api.opposite_set(active_set)

    local steps = {
        { kind = "zpu", set_id = active_set, field = "zpu",
            target = dtk, tolerance = ZPU_EXACT_EPSILON, fast_threshold = ZPU_FAST_THRESHOLD },
        { kind = "nvu", set_id = active_set, selector = 3, field = "active_current_s",
            target = -s_km, tolerance = 0.25, fast_threshold = 4 },
        { kind = "nvu", set_id = active_set, selector = 4, field = "active_current_z",
            target = 0, tolerance = 0.25, fast_threshold = 4 },
    }

    if resume_leg then
        steps[#steps + 1] = { kind = "zpu", set_id = inactive_set, field = "zpu",
            target = VN.api.leg_course(resume_leg), tolerance = ZPU_EXACT_EPSILON,
            fast_threshold = ZPU_FAST_THRESHOLD }
        steps[#steps + 1] = { kind = "nvu", set_id = inactive_set, selector = 1, field = "next_s",
            target = -resume_leg.S, tolerance = 0.25, fast_threshold = 4 }
        steps[#steps + 1] = { kind = "nvu", set_id = inactive_set, selector = 2, field = "next_z",
            target = 0, tolerance = 0.25, fast_threshold = 4 }
    end

    set(vn_directto_target_leg, target_index)
    set(vn_directto_dtk, dtk)
    set(vn_directto_distance_km, s_km)
    VN.api.log_info(t("vn.log.directto.start", {
        leg = target_index,
        dtk = string.format("%.1f", dtk),
        dist = string.format("%.1f", s_km),
    }))

    set_state(DT_WRITE)
    VN.api.start_writer(steps, function()
        set(vn_active_leg_index, target_index)
        set(vn_prefilled_leg_index, resume_leg and next_index or 0)
        VN.api.set_active_expectation(active_set, { DTK = dtk, reference_resolved = true })
        VN.api.set_prefill_expectation(inactive_set, resume_leg)
        VN.api.log_info(t("vn.log.directto.applied", {
            leg = target_index,
            dtk = string.format("%.1f", dtk),
            dist = string.format("%.1f", s_km),
        }))
        set_state(DT_DONE)
    end)
end

function VN.directto.update(passed)
    VN.directto.timer = VN.directto.timer + passed

    -- Direct-To only ever runs while TRACKING; any departure from it means
    -- someone else owns the panel now (same interlock vn_correction uses).
    if VN.directto.busy() and (get(vn_armed) ~= 1 or get(nvu_changing_ort) ~= 0 or get(vn_state) ~= 3) then
        abort("interlock")
        return
    end

    if VN.directto.state == DT_DONE or VN.directto.state == DT_ABORTED then
        if VN.directto.timer >= vn_hum.action_delay() then
            set_state(DT_IDLE)
            set(vn_directto_target_leg, 0)
        end
        return
    end

    if VN.directto.state == DT_IDLE then
        if not VN.directto.requested then
            return
        end
        local target_index = VN.directto.target_leg_index
        VN.directto.requested = false
        VN.directto.target_leg_index = nil

        if get(vn_armed) ~= 1 or get(vn_state) ~= 3 or VN.api.writer_active() then
            return
        end

        local target_leg = tonumber(target_index) and VN.api.validate_leg(target_index)
        if not target_leg then
            VN.api.log_info(t("vn.log.directto.no_leg_selected"))
            return
        end

        if VN.correction.busy() then
            VN.correction.stop("direct to priority")
        end

        set_state(DT_VALIDATE)
        start_direct_to(target_index)
    elseif VN.directto.state == DT_VALIDATE then
        -- start_direct_to() moves us straight to DT_WRITE (or aborts); nothing
        -- to poll here, this branch exists only for state-machine symmetry.
    elseif VN.directto.state == DT_WRITE then
        if not VN.api.writer_active() and VN.directto.timer > 1 then
            abort("write interrupted")
        end
    end
end
