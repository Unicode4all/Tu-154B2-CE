-- Virtual Navigator: aircraft-level NVU automation service

defineProperty("frame_time", globalPropertyf("tu154b2/custom/time/frame_time"))

defineProperty("cfg_vn_enabled", globalPropertyi("tu154b2/custom/config/vn_enabled"))
defineProperty("cfg_vn_selected_leg_policy", globalPropertyi("tu154b2/custom/config/vn_selected_leg_policy"))
defineProperty("cfg_vn_arm_mode", globalPropertyi("tu154b2/custom/config/vn_arm_mode"))
defineProperty("cfg_vn_debug_level", globalPropertyi("tu154b2/custom/config/vn_debug_level"))
defineProperty("cfg_vn_auto_correction", globalPropertyi("tu154b2/custom/config/vn_auto_correction"))
defineProperty("cfg_vn_wind_fallback", globalPropertyi("tu154b2/custom/config/vn_wind_fallback"))

defineProperty("nvu_power_on", globalPropertyi("tu154b2/custom/switchers/console/nvu_power_on"))
defineProperty("nvu_calc_on", globalPropertyi("tu154b2/custom/switchers/console/nvu_calc_on"))
defineProperty("nvu_param_sel", globalPropertyi("tu154b2/custom/switchers/console/nvu_param_sel"))
defineProperty("nvu_turn_sel", globalPropertyi("tu154b2/custom/switchers/console/nvu_turn_sel"))
defineProperty("nvu_corr_on", globalPropertyi("tu154b2/custom/switchers/console/nvu_corr_on"))
defineProperty("diss_on", globalPropertyi("tu154b2/custom/switchers/ovhd/diss_on"))
defineProperty("diss_mode_sw", globalPropertyi("tu154b2/custom/switchers/ovhd/diss_mode"))
defineProperty("nvu_calc_set", globalPropertyi("tu154b2/custom/switchers/ovhd/nvu_calc_set"))
defineProperty("nvu_left_btn", globalPropertyi("tu154b2/custom/buttons/nvu/nvu_left_btn"))
defineProperty("nvu_ctr_btn", globalPropertyi("tu154b2/custom/buttons/nvu/nvu_ctr_btn"))
defineProperty("nvu_right_btn", globalPropertyi("tu154b2/custom/buttons/nvu/nvu_right_btn"))
defineProperty("zpu_1_left_btn", globalPropertyi("tu154b2/custom/buttons/nvu/zpu_1_left_btn"))
defineProperty("zpu_1_ctr_btn", globalPropertyi("tu154b2/custom/buttons/nvu/zpu_1_ctr_btn"))
defineProperty("zpu_1_right_btn", globalPropertyi("tu154b2/custom/buttons/nvu/zpu_1_right_btn"))
defineProperty("zpu_2_left_btn", globalPropertyi("tu154b2/custom/buttons/nvu/zpu_2_left_btn"))
defineProperty("zpu_2_ctr_btn", globalPropertyi("tu154b2/custom/buttons/nvu/zpu_2_ctr_btn"))
defineProperty("zpu_2_right_btn", globalPropertyi("tu154b2/custom/buttons/nvu/zpu_2_right_btn"))

defineProperty("nvu_mode", globalPropertyi("tu154b2/custom/nvu/nvu_mode"))
defineProperty("nvu_active", globalPropertyi("tu154b2/custom/nvu/nvu_active"))
defineProperty("nvu_changing_ort", globalPropertyi("tu154b2/custom/nvu/nvu_changing_ort"))
defineProperty("diss_mode_ind", globalPropertyi("tu154b2/custom/nvu/diss_mode"))
defineProperty("diss_groundspeed", globalPropertyf("tu154b2/custom/nvu/diss_groundspeed"))
defineProperty("rsbn_distance", globalPropertyf("tu154b2/custom/rsbn/distance"))
defineProperty("rsbn_azimuth", globalPropertyf("tu154b2/custom/rsbn/azimuth"))
defineProperty("rsbn_rec", globalPropertyi("tu154b2/custom/failures/rsbn_rec"))
defineProperty("rsbn_ch_ten", globalPropertyi("tu154b2/custom/buttons/ovhd/rsbn_ch_ten"))
defineProperty("rsbn_ch_one", globalPropertyi("tu154b2/custom/buttons/ovhd/rsbn_ch_one"))
defineProperty("map_angle", globalPropertyf("tu154b2/custom/gauges/console/map_angle"))
defineProperty("course_gpk", globalPropertyf("tu154b2/custom/tks/course_gpk"))
defineProperty("course_ga_1", globalPropertyf("tu154b2/custom/tks/course_ga_1"))
defineProperty("course_ga_2", globalPropertyf("tu154b2/custom/tks/course_ga_2"))
defineProperty("tks_mode", globalPropertyi("tu154b2/custom/switchers/ovhd/tks_mode"))
defineProperty("tks_source", globalPropertyi("tu154b2/custom/switchers/ovhd/tks_mode_right"))
defineProperty("tks_course_set", globalPropertyi("tu154b2/custom/switchers/ovhd/tks_course_set"))
defineProperty("tks_fail_left", globalPropertyi("tu154b2/custom/tks/fail_left"))
defineProperty("tks_fail_right", globalPropertyi("tu154b2/custom/tks/fail_right"))
defineProperty("absu_nav_on", globalPropertyi("tu154b2/custom/switchers/console/absu_nav_on"))
defineProperty("nav1_frequency_hz", globalPropertyf("sim/cockpit2/radios/actuators/nav1_frequency_hz"))
defineProperty("nav1_dme_distance_nm", globalPropertyf("sim/cockpit2/radios/indicators/nav1_dme_distance_nm"))
defineProperty("nav1_relative_bearing_deg", globalPropertyf("sim/cockpit2/radios/indicators/nav1_relative_bearing_deg"))
defineProperty("nav1_flag_from_to", globalPropertyf("sim/cockpit2/radios/indicators/nav1_flag_from_to_pilot"))
defineProperty("nav1_curs_mp_on", globalPropertyi("tu154b2/custom/switchers/ovhd/sd75_1_on"))
defineProperty("nav1_fail", globalPropertyi("tu154b2/custom/failures/nav1_fail"))
defineProperty("bus36_volt_pts250_2", globalPropertyf("tu154b2/custom/elec/bus36_volt_pts250_2"))
defineProperty("true_heading", globalPropertyf("sim/flightmodel/position/psi"))
defineProperty("vertical_speed_fpm", globalPropertyf("sim/flightmodel/position/vh_ind_fpm"))
defineProperty("compas_knob", globalPropertyf("tu154b2/custom/gauges/misc/compas_knob"))
defineProperty("local_x", globalPropertyf("sim/flightmodel/position/local_x"))
defineProperty("local_y", globalPropertyf("sim/flightmodel/position/local_y"))
defineProperty("local_z", globalPropertyf("sim/flightmodel/position/local_z"))
defineProperty("roll_deg", globalPropertyf("sim/flightmodel/position/phi"))
defineProperty("ambient_wind_dir", globalPropertyf("sim/weather/aircraft/wind_now_direction_degt"))
defineProperty("ambient_wind_spd", globalPropertyf("sim/weather/aircraft/wind_now_speed_msc"))
defineProperty("wind_course_left", globalPropertyi("tu154b2/custom/button/console/wind_course_left"))
defineProperty("wind_course_ctr", globalPropertyi("tu154b2/custom/button/console/wind_course_ctr"))
defineProperty("wind_course_right", globalPropertyi("tu154b2/custom/button/console/wind_course_right"))
defineProperty("wind_spd_left", globalPropertyi("tu154b2/custom/button/console/wind_spd_left"))
defineProperty("wind_spd_ctr", globalPropertyi("tu154b2/custom/button/console/wind_spd_ctr"))
defineProperty("wind_spd_right", globalPropertyi("tu154b2/custom/button/console/wind_spd_right"))
defineProperty("diss_wind_course", globalPropertyf("tu154b2/custom/nvu/diss_wind_course"))
defineProperty("diss_wind_spd", globalPropertyf("tu154b2/custom/nvu/diss_wind_spd"))
defineProperty("bus27_volt_left", globalPropertyf("tu154b2/custom/elec/bus27_volt_left"))
defineProperty("bus36_volt_left", globalPropertyf("tu154b2/custom/elec/bus36_volt_left"))
defineProperty("bus115_1_volt", globalPropertyf("tu154b2/custom/elec/bus115_1_volt"))
defineProperty("throttle_1", globalPropertyf("tu154b2/custom/controlls/throttle_1"))
defineProperty("throttle_2", globalPropertyf("tu154b2/custom/controlls/throttle_2"))
defineProperty("throttle_3", globalPropertyf("tu154b2/custom/controlls/throttle_3"))
defineProperty("on_ground", globalPropertyi("sim/flightmodel/failures/onground_all"))
defineProperty("latitude", globalPropertyd("sim/flightmodel/position/latitude"))
defineProperty("longitude", globalPropertyd("sim/flightmodel/position/longitude"))
defineProperty("current_S1", globalPropertyf("tu154b2/custom/nvu/current_S1"))
defineProperty("current_Z1", globalPropertyf("tu154b2/custom/nvu/current_Z1"))
defineProperty("next_S1", globalPropertyf("tu154b2/custom/nvu/next_S1"))
defineProperty("next_Z1", globalPropertyf("tu154b2/custom/nvu/next_Z1"))
defineProperty("current_S2", globalPropertyf("tu154b2/custom/nvu/current_S2"))
defineProperty("current_Z2", globalPropertyf("tu154b2/custom/nvu/current_Z2"))
defineProperty("next_S2", globalPropertyf("tu154b2/custom/nvu/next_S2"))
defineProperty("next_Z2", globalPropertyf("tu154b2/custom/nvu/next_Z2"))
defineProperty("zpu1", globalPropertyf("tu154b2/custom/nvu/zpu1"))
defineProperty("zpu2", globalPropertyf("tu154b2/custom/nvu/zpu2"))

defineProperty("vn_armed", globalPropertyi("tu154b2/custom/nvu/vn/armed"))
defineProperty("vn_state", globalPropertyi("tu154b2/custom/nvu/vn/state"))
defineProperty("vn_active_leg_index", globalPropertyi("tu154b2/custom/nvu/vn/active_leg_index"))
defineProperty("vn_prefilled_leg_index", globalPropertyi("tu154b2/custom/nvu/vn/prefilled_leg_index"))
defineProperty("vn_selected_leg_index", globalPropertyi("tu154b2/custom/nvu/vn/selected_leg_index"))
defineProperty("vn_target_set", globalPropertyi("tu154b2/custom/nvu/vn/target_set"))
defineProperty("vn_initialized_active_set", globalPropertyi("tu154b2/custom/nvu/vn/initialized_active_set"))
defineProperty("vn_status_code", globalPropertys("tu154b2/custom/nvu/vn/status_code"))
defineProperty("vn_reason_code", globalPropertys("tu154b2/custom/nvu/vn/reason_code"))
defineProperty("vn_status_text", globalPropertys("tu154b2/custom/nvu/vn/status_text"))
defineProperty("vn_pause_reason", globalPropertys("tu154b2/custom/nvu/vn/pause_reason"))
defineProperty("vn_last_error", globalPropertys("tu154b2/custom/nvu/vn/last_error"))
defineProperty("vn_action_log_text", globalPropertys("tu154b2/custom/nvu/vn/action_log"))
defineProperty("vn_write_in_progress", globalPropertyi("tu154b2/custom/nvu/vn/write_in_progress"))
defineProperty("vn_manual_override_detected", globalPropertyi("tu154b2/custom/nvu/vn/manual_override_detected"))
defineProperty("vn_dead_reckoning_on", globalPropertyi("tu154b2/custom/nvu/vn/dead_reckoning_on"))
defineProperty("vn_possible_drift_warning", globalPropertyi("tu154b2/custom/nvu/vn/possible_drift_warning"))
defineProperty("vn_correction_state", globalPropertyi("tu154b2/custom/nvu/vn/correction_state"))
defineProperty("vn_correction_beacon", globalPropertys("tu154b2/custom/nvu/vn/correction_beacon"))
defineProperty("vn_directto_state", globalPropertyi("tu154b2/custom/nvu/vn/directto_state"))
defineProperty("vn_directto_target_leg", globalPropertyi("tu154b2/custom/nvu/vn/directto_target_leg"))
defineProperty("vn_directto_dtk", globalPropertyf("tu154b2/custom/nvu/vn/directto_dtk"))
defineProperty("vn_directto_distance_km", globalPropertyf("tu154b2/custom/nvu/vn/directto_distance_km"))
defineProperty("vn_drift_estimate_km", globalPropertyf("tu154b2/custom/nvu/vn/drift_estimate_km"))
defineProperty("vn_wind_fallback_active", globalPropertyi("tu154b2/custom/nvu/vn/wind_fallback_active"))
defineProperty("vn_diss_ready", globalPropertyi("tu154b2/custom/nvu/vn/diss_ready"))
defineProperty("vn_turn_selector", globalPropertyi("tu154b2/custom/nvu/vn/turn_selector"))

-- Diagnostics tab exposure: mirrors internal state from VN.drift / VN.correction /
-- VN.lur / VN.wind / vn_hum / the writer, for the editor's Diagnostics subtab.
defineProperty("vn_drift_memory_time", globalPropertyf("tu154b2/custom/nvu/vn/drift_memory_time"))
defineProperty("vn_corr_residual", globalPropertyf("tu154b2/custom/nvu/vn/corr_residual"))
defineProperty("vn_corr_backoff", globalPropertyf("tu154b2/custom/nvu/vn/corr_backoff"))
defineProperty("vn_corr_bad_channels", globalPropertys("tu154b2/custom/nvu/vn/corr_bad_channels"))
defineProperty("vn_corr_stable_time", globalPropertyf("tu154b2/custom/nvu/vn/corr_stable_time"))
defineProperty("vn_corr_loss_time", globalPropertyf("tu154b2/custom/nvu/vn/corr_loss_time"))
defineProperty("vn_corr_growth_time", globalPropertyf("tu154b2/custom/nvu/vn/corr_growth_time"))
defineProperty("vn_lur_km_raw", globalPropertyf("tu154b2/custom/nvu/vn/lur_km_raw"))
defineProperty("vn_lur_forced", globalPropertyi("tu154b2/custom/nvu/vn/lur_forced"))
defineProperty("vn_lur_crossing_time", globalPropertyf("tu154b2/custom/nvu/vn/lur_crossing_time"))
defineProperty("vn_lur_override_time", globalPropertyf("tu154b2/custom/nvu/vn/lur_override_time"))
defineProperty("vn_wind_phase", globalPropertys("tu154b2/custom/nvu/vn/wind_phase"))
defineProperty("vn_wind_bad_time", globalPropertyf("tu154b2/custom/nvu/vn/wind_bad_time"))
defineProperty("vn_wind_probing", globalPropertyi("tu154b2/custom/nvu/vn/wind_probing"))
defineProperty("vn_wind_probe_timer", globalPropertyf("tu154b2/custom/nvu/vn/wind_probe_timer"))
defineProperty("vn_wind_target_course", globalPropertyf("tu154b2/custom/nvu/vn/wind_target_course"))
defineProperty("vn_wind_target_speed", globalPropertyf("tu154b2/custom/nvu/vn/wind_target_speed"))
defineProperty("vn_hum_switch_wait", globalPropertyf("tu154b2/custom/nvu/vn/hum_switch_wait"))
defineProperty("vn_writer_pre_timer", globalPropertyf("tu154b2/custom/nvu/vn/writer_pre_timer"))
defineProperty("vn_writer_settle_timer", globalPropertyf("tu154b2/custom/nvu/vn/writer_settle_timer"))
defineProperty("vn_switch_interaction_timer", globalPropertyf("tu154b2/custom/nvu/vn/switch_interaction_timer"))
defineProperty("vn_power_recovery_timer", globalPropertyf("tu154b2/custom/nvu/vn/power_recovery_timer"))
defineProperty("vn_plan_refresh_timer", globalPropertyf("tu154b2/custom/nvu/vn/plan_refresh_timer"))
defineProperty("vn_landing_timer", globalPropertyf("tu154b2/custom/nvu/vn/landing_timer"))
defineProperty("vn_leg_cross_km", globalPropertyf("tu154b2/custom/nvu/vn/leg_cross_km"))
defineProperty("vn_leg_along_km", globalPropertyf("tu154b2/custom/nvu/vn/leg_along_km"))
defineProperty("vn_leg_distance_km", globalPropertyf("tu154b2/custom/nvu/vn/leg_distance_km"))
defineProperty("vn_pacing_active", globalPropertyi("tu154b2/custom/nvu/vn/pacing_active"))
defineProperty("vn_fix_state", globalPropertys("tu154b2/custom/nvu/vn/fix_state"))
defineProperty("vn_fix_source", globalPropertys("tu154b2/custom/nvu/vn/fix_source"))
defineProperty("vn_fix_beacon", globalPropertys("tu154b2/custom/nvu/vn/fix_beacon"))
defineProperty("vn_reference_mode", globalPropertyi("tu154b2/custom/nvu/vn/reference_mode"))
defineProperty("vn_fork_target", globalPropertyf("tu154b2/custom/nvu/vn/fork_target"))
defineProperty("vn_fork_descent_timer", globalPropertyf("tu154b2/custom/nvu/vn/fork_descent_timer"))
defineProperty("vn_fork_phase", globalPropertys("tu154b2/custom/nvu/vn/fork_phase"))

local STATE_IDLE = 0
local STATE_WAITING = 1
local STATE_SYNCING = 2
local STATE_TRACKING = 3
local STATE_PAUSED = 4
local STATE_COMPLETE = 5
local STATE_FAULT = 6
local STATE_AWAITING_TAKEOFF = 7

local ZPU_FINE_ENTRY_RATE = 0.5
local ZPU_FAST_ENTRY_RATE = 30.5
local ZPU_FAST_THRESHOLD = 1.0
local ZPU_EXACT_EPSILON = 0.08
local ACTION_LOG_LIMIT = 40
local TAKEOFF_THROTTLE_THRESHOLD = 0.8
local PLAN_REFRESH_INTERVAL = 1.0
local POWER_RECOVERY_SETTLE_TIME = 1.5
local MANUAL_OVERRIDE_HOLD_TIME = 0.3
local MANUAL_NEXT_VALUE_DEVIATION_THRESHOLD = 0.5
local MANUAL_ZPU_DEVIATION_THRESHOLD = 1.0
local ACTIVE_SET_DTK_MATCH_THRESHOLD_DEG = 10.0
local ACTIVE_SET_S_MATCH_THRESHOLD_KM = 20.0
local NEAREST_LEG_CROSS_TRACK_LIMIT_KM = 15.0
local NEAREST_LEG_ALONG_START_LIMIT_KM = -10.0
local NEAREST_LEG_ALONG_END_LIMIT_KM = 30.0
local ARM_MODE_SELECTED_LEG = 0
local ARM_MODE_FIRST_LEG = 1
local ARM_MODE_ACTIVE_SET = 2
local ARM_MODE_NEAREST_LEG = 3

local STATUS = {
    ready = "vn.status.ready",
    disarmed = "vn.status.disarmed",
    disabled = "vn.status.disabled",
    waiting = "vn.status.waiting",
    syncing = "vn.status.syncing",
    acquiring_fix = "vn.status.acquiring_fix",
    refreshing = "vn.status.refreshing",
    prefill = "vn.status.prefill",
    prefill_wait = "vn.status.prefill_wait",
    fork_transition = "vn.status.fork_transition",
    tracking = "vn.status.tracking",
    tracking_final = "vn.status.tracking_final",
    paused = "vn.status.paused",
    complete = "vn.status.complete",
    fault = "vn.status.fault",
    awaiting_takeoff = "vn.status.awaiting_takeoff",
}

local REASON = {
    none = "",
    waiting_plan = "vn.reason.waiting_plan",
    waiting_power = "vn.reason.waiting_power",
    settling_power = "vn.reason.settling_power",
    invalid_selected_leg = "vn.reason.invalid_selected_leg",
    leg_missing = "vn.reason.leg_missing",
    leg_invalid = "vn.reason.leg_invalid",
    pause_command = "vn.reason.pause_command",
    active_set_changed_sync = "vn.reason.active_set_changed_sync",
    active_set_changed_before_takeoff = "vn.reason.active_set_changed_before_takeoff",
    manual_zpu_active = "vn.reason.manual_zpu_active",
    manual_zpu_inactive = "vn.reason.manual_zpu_inactive",
    manual_next_s = "vn.reason.manual_next_s",
    manual_next_z = "vn.reason.manual_next_z",
    plan_panel_mismatch = "vn.reason.plan_panel_mismatch",
    manual_turn_sel = "vn.reason.manual_turn_sel",
    waiting_tks = "vn.reason.waiting_tks",
    fork_manual_override = "vn.reason.fork_manual_override",
}

VN = {
    api = {},
    writer = {},
    switches = {},
    lur = {},
    drift = { est_km = 0, memory_time = 0, last_correction_t = -math.huge },
    correction = {},
    directto = {},
    wind = {},
    fix = {},
    fork = {},
}
vn_hum = {}
include("vn/vn_humanizer.lua")

-- Shared great-circle primitives (haversine distance / initial bearing) live in
-- the GIS module; reuse them rather than re-deriving the formulas here.
local vn_gis = request("gis/init.lua")
vn_fork_model = request("main_panel/nvu/vn/vn_fork_model.lua")

local writer = {
    active = false,
    steps = {},
    index = 1,
    logged_index = 0,
    settle_timer = 0,
    grace_timer = 0,
    on_complete = nil,
}

local expected = {
    [1] = { zpu = nil, next_s = nil, next_z = nil },
    [2] = { zpu = nil, next_s = nil, next_z = nil },
}

local last_plan_signature = ""
local last_known_active_set = 1
local last_switch_flag = 0
local last_arm_mode = get(cfg_vn_arm_mode)
local takeoff_calc_applied = false
local takeoff_calc_requested = false
local calc_source_set_done = false
local landing_timer = 0
local was_on_ground = get(on_ground) > 0
local landing_candidate = false
local plan_refresh_timer = PLAN_REFRESH_INTERVAL
local pending_plan_refresh = false
local power_recovery_timer = 0
local waiting_for_power_recovery = false
local pending_prefill = nil
local pending_fix = nil
local begin_sync
local finish_begin_sync
local override_timers = {
    zpu = { [1] = 0, [2] = 0 },
    next_s = { [1] = 0, [2] = 0 },
    next_z = { [1] = 0, [2] = 0 },
}
local last_calc_on = get(nvu_calc_on) == 1
local calc_dropout_retry_used = false
local switch_interaction_timer = 0
local current_control_state = {
    nvu_param_sel = 0,
    nvu_left_btn = 0,
    nvu_ctr_btn = 0,
    nvu_right_btn = 0,
    zpu_1_left_btn = 0,
    zpu_1_ctr_btn = 0,
    zpu_1_right_btn = 0,
    zpu_2_left_btn = 0,
    zpu_2_ctr_btn = 0,
    zpu_2_right_btn = 0,
}

local function log_enabled(level)
    return get(cfg_vn_debug_level) >= level
end

local function append_action_log(level, message)
    message = tostring(message or "")
    if message == "" then
        return
    end

    if level == "debug" then
        message = "[DBG] " .. message
    end

    local previous_blob = tostring(get(vn_action_log_text) or "")
    local updated_lines = { message }

    for line in string.gmatch(previous_blob, "[^\n]+") do
        if #updated_lines >= ACTION_LOG_LIMIT then
            break
        end
        if line ~= "" then
            updated_lines[#updated_lines + 1] = line
        end
    end

    set(vn_action_log_text, table.concat(updated_lines, "\n"))
end

local function log_info(message)
    append_action_log("info", message)
    if log_enabled(1) then
        sasl.logInfo("VN: " .. tostring(message))
    end
end

local function log_debug(message)
    if log_enabled(2) then
        append_action_log("debug", message)
    end
    if log_enabled(2) then
        sasl.logDebug("VN: " .. tostring(message))
    end
end

local function describe_step(step)
    if not step then
        return nil
    end

    if step.kind == "zpu" then
        return t("vn.log.step.adjust_zpu", {
            set = step.set_id or 0,
            value = string.format("%.1f", tonumber(step.target) or 0),
        })
    end

    if step.field == "active_current_s" then
        return t("vn.log.step.active_current_s", {
            set = step.set_id or 0,
            value = string.format("%.1f", tonumber(step.target) or 0),
        })
    elseif step.field == "active_current_z" then
        return t("vn.log.step.active_current_z", {
            set = step.set_id or 0,
            value = string.format("%.1f", tonumber(step.target) or 0),
        })
    elseif step.field == "next_s" then
        return t("vn.log.step.next_s", {
            set = step.set_id or 0,
            value = string.format("%.1f", tonumber(step.target) or 0),
        })
    elseif step.field == "next_z" then
        return t("vn.log.step.next_z", {
            set = step.set_id or 0,
            value = string.format("%.1f", tonumber(step.target) or 0),
        })
    end

    return nil
end

local function opposite_set(set_id)
    if set_id == 2 then
        return 1
    end
    return 2
end

local function normalized_active_set()
    if get(nvu_active) == 2 then
        return 2
    end
    return 1
end

local function heading_normalize(value)
    local numeric = tonumber(value) or 0
    numeric = numeric % 360
    if numeric < 0 then
        numeric = numeric + 360
    end
    return numeric
end

local function heading_delta(target, current)
    local delta = heading_normalize(target) - heading_normalize(current)
    if delta > 180 then
        delta = delta - 360
    elseif delta < -180 then
        delta = delta + 360
    end
    return delta
end

local function zpu_step_size(passed, fast_mode)
    local rate = fast_mode and ZPU_FAST_ENTRY_RATE or ZPU_FINE_ENTRY_RATE
    return math.max(passed or 0, 0) * rate
end

local function zpu_can_improve(target, current, passed, fast_mode)
    local abs_delta = math.abs(heading_delta(target, current))
    if abs_delta <= ZPU_EXACT_EPSILON then
        return false
    end

    local step = zpu_step_size(passed, fast_mode)
    if step <= 0 then
        return false
    end

    -- Can still make progress unless the next press would overshoot the
    -- target by more than it currently misses it by (which would just make
    -- things worse, e.g. a big fast-mode step landing right at the target).
    return step < abs_delta + ZPU_EXACT_EPSILON
end

local function zpu_is_best_available(target, current, passed)
    local abs_delta = math.abs(heading_delta(target, current))
    if abs_delta <= ZPU_EXACT_EPSILON then
        return true
    end

    return not zpu_can_improve(target, current, passed, false)
end

local function heading_abs_delta(target, current)
    return math.abs(heading_delta(target, current))
end

local function leg_course(leg, mode)
    return vn_fork_model.courseForMode(leg, nvu_navplan and nvu_navplan.vilka,
        mode == nil and get(vn_reference_mode) or mode)
end

local function set_status(state, status_code, reason_code, status_text, pause_reason, last_error)
    set(vn_state, state)
    set(vn_status_code, status_code or "")
    set(vn_reason_code, reason_code or "")
    if status_text ~= nil then
        set(vn_status_text, status_text)
    end
    if pause_reason ~= nil then
        set(vn_pause_reason, pause_reason)
    end
    if last_error ~= nil then
        set(vn_last_error, last_error)
    end
end

local function set_tracking_status()
    if get(vn_prefilled_leg_index) > 0 then
        set_status(STATE_TRACKING, STATUS.tracking, REASON.none, "Virtual Navigator tracking leg progression", "", "")
    else
        set_status(STATE_TRACKING, STATUS.tracking_final, REASON.none, "Virtual Navigator tracking final leg", "", "")
    end
end

local function set_post_sync_status()
    if get(on_ground) > 0 then
        set_status(STATE_AWAITING_TAKEOFF, STATUS.awaiting_takeoff, REASON.none,
            "Virtual Navigator awaiting takeoff before route tracking", "", "")
    else
        set_tracking_status()
    end
end

local function nvu_selector_label(selector)
    if selector == 1 then
        return t("vn.log.selector.next_s")
    elseif selector == 2 then
        return t("vn.log.selector.next_z")
    elseif selector == 3 then
        return t("vn.log.selector.current_s")
    elseif selector == 4 then
        return t("vn.log.selector.current_z")
    elseif selector == -1 then
        return t("vn.log.selector.prev_s")
    elseif selector == -2 then
        return t("vn.log.selector.prev_z")
    elseif selector == -3 then
        return t("vn.log.selector.current_s_alt")
    elseif selector == -4 then
        return t("vn.log.selector.current_z_alt")
    end
    return t("vn.log.selector.off")
end

local function build_control_log_message(state)
    local parts = {}

    if state.nvu_param_sel ~= 0 then
        parts[#parts + 1] = t("vn.log.control.selector", {
            selector = nvu_selector_label(state.nvu_param_sel),
        })
    end

    local function button_phrase(left_key, right_key, ctr_key, device_key)
        local direction = nil
        if state[right_key] == 1 then
            direction = t("vn.log.direction.right")
        elseif state[left_key] == 1 then
            direction = t("vn.log.direction.left")
        end

        if not direction then
            return nil
        end

        local speed = state[ctr_key] == 1
            and t("vn.log.speed.fast")
            or t("vn.log.speed.fine")
        return t("vn.log.control.button", {
            device = t(device_key),
            direction = direction,
            speed = speed,
        })
    end

    local nvu_phrase = button_phrase("nvu_left_btn", "nvu_right_btn", "nvu_ctr_btn", "vn.log.device.nvu")
    if nvu_phrase then
        parts[#parts + 1] = nvu_phrase
    end

    local zpu1_phrase = button_phrase("zpu_1_left_btn", "zpu_1_right_btn", "zpu_1_ctr_btn", "vn.log.device.zpu1")
    if zpu1_phrase then
        parts[#parts + 1] = zpu1_phrase
    end

    local zpu2_phrase = button_phrase("zpu_2_left_btn", "zpu_2_right_btn", "zpu_2_ctr_btn", "vn.log.device.zpu2")
    if zpu2_phrase then
        parts[#parts + 1] = zpu2_phrase
    end

    if #parts == 0 then
        return t("vn.log.control.release")
    end

    return t("vn.log.control.set", {
        actions = table.concat(parts, " | "),
    })
end

local function apply_control_state(state)
    local next_state = {
        nvu_param_sel = state.nvu_param_sel or 0,
        nvu_left_btn = state.nvu_left_btn or 0,
        nvu_ctr_btn = state.nvu_ctr_btn or 0,
        nvu_right_btn = state.nvu_right_btn or 0,
        zpu_1_left_btn = state.zpu_1_left_btn or 0,
        zpu_1_ctr_btn = state.zpu_1_ctr_btn or 0,
        zpu_1_right_btn = state.zpu_1_right_btn or 0,
        zpu_2_left_btn = state.zpu_2_left_btn or 0,
        zpu_2_ctr_btn = state.zpu_2_ctr_btn or 0,
        zpu_2_right_btn = state.zpu_2_right_btn or 0,
    }

    local changed = false
    for key, value in pairs(next_state) do
        if current_control_state[key] ~= value then
            changed = true
            break
        end
    end

    if not changed then
        return
    end

    set(nvu_param_sel, next_state.nvu_param_sel)
    set(nvu_left_btn, next_state.nvu_left_btn)
    set(nvu_ctr_btn, next_state.nvu_ctr_btn)
    set(nvu_right_btn, next_state.nvu_right_btn)
    set(zpu_1_left_btn, next_state.zpu_1_left_btn)
    set(zpu_1_ctr_btn, next_state.zpu_1_ctr_btn)
    set(zpu_1_right_btn, next_state.zpu_1_right_btn)
    set(zpu_2_left_btn, next_state.zpu_2_left_btn)
    set(zpu_2_ctr_btn, next_state.zpu_2_ctr_btn)
    set(zpu_2_right_btn, next_state.zpu_2_right_btn)

    current_control_state = next_state
    log_info(build_control_log_message(next_state))
end

local function release_controls()
    apply_control_state({})
end

local function stop_writer()
    writer.active = false
    writer.steps = {}
    writer.index = 1
    writer.logged_index = 0
    writer.settle_timer = 0
    writer.on_complete = nil
    set(vn_write_in_progress, 0)
    set(vn_target_set, 0)
    release_controls()
end

local function plan_count()
    if not nvu_navplan or type(nvu_navplan.Legs) ~= "table" then
        return 0
    end
    return #nvu_navplan.Legs
end

local function plan_leg(index)
    if not nvu_navplan or type(nvu_navplan.Legs) ~= "table" then
        return nil
    end
    return nvu_navplan.Legs[index]
end

local function clamp_selected_leg()
    local count = plan_count()
    if count <= 0 then
        set(vn_selected_leg_index, 0)
        return 0
    end

    local selected = get(vn_selected_leg_index)
    if get(cfg_vn_selected_leg_policy) == 0 and get(vn_armed) == 0 then
        selected = 1
    end

    if selected < 1 then
        selected = 1
    elseif selected > count then
        selected = count
    end

    set(vn_selected_leg_index, selected)
    return selected
end

local function build_leg_signature(index, leg)
    if not leg then
        return tostring(index) .. "|"
    end

    return table.concat({
        tostring(index),
        tostring(leg.NAME or ""),
        tostring(leg.S or ""),
        tostring(leg.Z or ""),
        tostring(leg.DTK or ""),
        tostring(leg.OZMPU_p or ""),
        tostring(leg.fpa or ""),
        tostring(leg.startLat or ""),
        tostring(leg.startLon or ""),
        tostring(leg.endLat or ""),
        tostring(leg.endLon or ""),
    }, "|")
end

local function build_plan_signature()
    if not nvu_navplan or type(nvu_navplan.Legs) ~= "table" then
        return ""
    end

    local parts = { tostring(nvu_navplan.Name or "") }
    for index, leg in ipairs(nvu_navplan.Legs) do
        parts[#parts + 1] = build_leg_signature(index, leg)
    end
    return table.concat(parts, ";")
end

local function build_managed_plan_signature(active_leg_index)
    if active_leg_index == nil or active_leg_index <= 0 then
        return ""
    end

    local parts = {
        tostring(active_leg_index),
        tostring(nvu_navplan and nvu_navplan.vilka or ""),
        tostring(get(vn_reference_mode)),
        build_leg_signature(active_leg_index, plan_leg(active_leg_index)),
        build_leg_signature(active_leg_index + 1, plan_leg(active_leg_index + 1)),
    }
    return table.concat(parts, ";")
end

local function clear_expectations()
    expected[1].zpu = nil
    expected[1].next_s = nil
    expected[1].next_z = nil
    expected[2].zpu = nil
    expected[2].next_s = nil
    expected[2].next_z = nil
end

local function reset_plan_refresh_tracking()
    plan_refresh_timer = PLAN_REFRESH_INTERVAL
    pending_plan_refresh = false
end

local function reset_power_recovery_tracking()
    power_recovery_timer = 0
    waiting_for_power_recovery = false
end

local function reset_manual_input_tracking()
    override_timers.zpu[1] = 0
    override_timers.zpu[2] = 0
    override_timers.next_s[1] = 0
    override_timers.next_s[2] = 0
    override_timers.next_z[1] = 0
    override_timers.next_z[2] = 0
end

local function reset_takeoff_management()
    takeoff_calc_applied = false
    takeoff_calc_requested = false
    calc_source_set_done = false
    landing_timer = 0
    landing_candidate = false
end

local function reset_calc_tracking()
    set(vn_possible_drift_warning, 0)
    calc_dropout_retry_used = false
    last_calc_on = get(nvu_calc_on) == 1
end

local function reset_interaction_timing()
    switch_interaction_timer = 0
end

local function apply_switch_action(current_value, property_ref, target_value, log_message)
    if current_value == target_value then
        return false
    end

    if switch_interaction_timer > 0 then
        return true
    end

    set(property_ref, target_value)
    switch_interaction_timer = vn_hum.action_delay()
    if log_message then
        log_info(log_message)
    end
    return true
end

local function set_active_expectation(set_id, leg)
    expected[set_id].zpu = leg and leg_course(leg) or nil
end

local function set_prefill_expectation(set_id, leg)
    if leg then
        expected[set_id].zpu = leg_course(leg)
        -- NVU derives the newly active current-S directly from the opposite set's next-S.
        -- Prefill it as negative leg length so a leg switch starts the next leg at -S, not +S.
        expected[set_id].next_s = -(tonumber(leg.S) or 0)
        expected[set_id].next_z = 0
    else
        expected[set_id].zpu = nil
        expected[set_id].next_s = nil
        expected[set_id].next_z = nil
    end
end

local function nvu_has_electrical_power()
    return get(nvu_power_on) == 1
        and get(bus27_volt_left) > 13
        and get(bus36_volt_left) > 30
        and get(bus115_1_volt) > 100
end

local function max_takeoff_throttle()
    return math.max(get(throttle_1), math.max(get(throttle_2), get(throttle_3)))
end

local function is_calc_expected()
    return get(vn_armed) == 1 and (
        get(vn_initialized_active_set) > 0 or
        get(vn_active_leg_index) > 0 or
        get(vn_state) == STATE_SYNCING or
        get(vn_state) == STATE_TRACKING or
        get(vn_state) == STATE_AWAITING_TAKEOFF or
        get(vn_state) == STATE_COMPLETE
    )
end

local function sync_dead_reckoning_state()
    local calc_on = get(nvu_calc_on) == 1
    set(vn_dead_reckoning_on, calc_on and 1 or 0)
    return calc_on
end

local function latch_takeoff_calc_request(calc_expected)
    if takeoff_calc_applied or not calc_expected then
        return
    end

    local grounded = get(on_ground) > 0
    local takeoff_thrust = grounded and max_takeoff_throttle() > TAKEOFF_THROTTLE_THRESHOLD
    local liftoff_from_awaiting = (not grounded) and get(vn_state) == STATE_AWAITING_TAKEOFF

    if takeoff_thrust or liftoff_from_awaiting then
        takeoff_calc_requested = true
    end
end

local function manage_takeoff_calc_request(calc_expected)
    latch_takeoff_calc_request(calc_expected)

    if takeoff_calc_applied then
        return false
    end

    if get(nvu_calc_on) == 1 then
        takeoff_calc_requested = false
        takeoff_calc_applied = true
        return false
    end

    if not takeoff_calc_requested then
        return false
    end

    if apply_switch_action(get(nvu_calc_on), nvu_calc_on, 1, t("vn.log.switch.calc_takeoff")) then
        return true
    end

    if get(nvu_calc_on) == 1 then
        takeoff_calc_requested = false
        takeoff_calc_applied = true
    end
    return false
end

local function manage_nvu_switches(passed)
    VN.switches.publish_diss_ready()
    if get(vn_armed) ~= 1 then
        return
    end

    local calc_expected = is_calc_expected()
    latch_takeoff_calc_request(calc_expected)

    if apply_switch_action(get(nvu_power_on), nvu_power_on, 1, t("vn.log.switch.nvu_power_on")) then
        return
    end

    if get(nvu_power_on) == 1 then
        if apply_switch_action(get(diss_on), diss_on, 1, t("vn.log.switch.diss_power_on")) then
            return
        end

        local desired_surface = VN.switches.desired_diss_surface(passed)
        if desired_surface ~= nil then
            if apply_switch_action(get(diss_mode_sw), diss_mode_sw, desired_surface,
                    t(desired_surface == 0 and "vn.log.switch.diss_sea_mode" or "vn.log.switch.diss_land_mode")) then
                return
            end
        end

        if VN.switches.should_set_calc_source(calc_source_set_done) then
            if apply_switch_action(get(nvu_calc_set), nvu_calc_set, 1, t("vn.log.switch.nvu_calc_diss")) then
                return
            end
            calc_source_set_done = true
        end
    end

    if manage_takeoff_calc_request(calc_expected) then
        return
    end

    local calc_on = sync_dead_reckoning_state()
    local power_available = nvu_has_electrical_power()

    if calc_on then
        calc_dropout_retry_used = false
    elseif last_calc_on and calc_expected and power_available then
        set(vn_possible_drift_warning, 1)
        if not calc_dropout_retry_used then
            if apply_switch_action(get(nvu_calc_on), nvu_calc_on, 1, t("vn.log.switch.calc_reenable")) then
                calc_dropout_retry_used = true
                return
            end
        end
    end

    last_calc_on = get(nvu_calc_on) == 1
    set(vn_dead_reckoning_on, last_calc_on and 1 or 0)
end

local function is_nvu_available()
    return nvu_has_electrical_power()
end

local function validate_leg(index)
    local leg = plan_leg(index)
    if not leg then
        return nil, REASON.leg_missing, "Managed leg is missing"
    end

    local leg_s = tonumber(leg.S)
    local leg_dtk = tonumber(leg.DTK)
    if leg_s == nil or leg_dtk == nil then
        return nil, REASON.leg_invalid, "Managed leg has invalid S or DTK"
    end

    return {
        NAME = leg.NAME or ("LEG " .. tostring(index)),
        S = leg_s,
        DTK = leg_dtk,
        OZMPU_v = tonumber(leg.OZMPU_v),
        OZMPU_p = tonumber(leg.OZMPU_p),
        fpa = tonumber(leg.fpa),
        startLat = tonumber(leg.startLat),
        startLon = tonumber(leg.startLon),
        endLat = tonumber(leg.endLat),
        endLon = tonumber(leg.endLon),
    }
end

local function panel_set_values(set_id)
    if set_id == 2 then
        return {
            current_s = get(current_S2),
            next_s = get(next_S2),
            next_z = get(next_Z2),
            zpu = get(zpu2),
        }
    end

    return {
        current_s = get(current_S1),
        next_s = get(next_S1),
        next_z = get(next_Z1),
        zpu = get(zpu1),
    }
end

local function candidate_tie_break(index, best_index, current_active_leg, current_selected_leg)
    if best_index == nil then
        return true
    end

    local active_delta = math.abs(index - current_active_leg)
    local best_active_delta = math.abs(best_index - current_active_leg)
    if active_delta ~= best_active_delta then
        return active_delta < best_active_delta
    end

    local selected_delta = math.abs(index - current_selected_leg)
    local best_selected_delta = math.abs(best_index - current_selected_leg)
    if selected_delta ~= best_selected_delta then
        return selected_delta < best_selected_delta
    end

    return index < best_index
end

local function leg_geometry_metrics(leg, lat, lon)
    if not leg or leg.startLat == nil or leg.startLon == nil or leg.endLat == nil or leg.endLon == nil then
        return nil
    end

    local avg_lat_rad = math.rad((leg.startLat + leg.endLat) * 0.5)
    local lon_scale = 111.32 * math.max(math.cos(avg_lat_rad), 0.01)
    local end_x = (leg.endLon - leg.startLon) * lon_scale
    local end_y = (leg.endLat - leg.startLat) * 111.32
    local point_x = (lon - leg.startLon) * lon_scale
    local point_y = (lat - leg.startLat) * 111.32
    local leg_len_sq = (end_x * end_x) + (end_y * end_y)
    if leg_len_sq <= 0.0001 then
        return nil
    end

    local leg_len = math.sqrt(leg_len_sq)
    local along_km = ((point_x * end_x) + (point_y * end_y)) / leg_len
    local cross_km = ((point_x * end_y) - (point_y * end_x)) / leg_len
    local past_endpoint = 0
    if along_km < 0 then
        past_endpoint = -along_km
    elseif along_km > leg_len then
        past_endpoint = along_km - leg_len
    end

    return {
        along_km = along_km,
        cross_km = cross_km,
        leg_length_km = leg_len,
        distance_km = math.sqrt((cross_km * cross_km) + (past_endpoint * past_endpoint)),
    }
end

-- True course of the leg in the same flat frame leg_geometry_metrics uses.
-- This is the reference angle for decomposing true-referenced radio bearings
-- (RSBN azimuth, VOR) into along/cross-track components; leg.DTK cannot be
-- used for that because plan DTKs are ОЗМПУ (referenced to the initial
-- magnetic meridian), which differs from true by declination + convergence.
local function leg_true_course(leg)
    if not leg or leg.startLat == nil or leg.startLon == nil or leg.endLat == nil or leg.endLon == nil then
        return nil
    end

    local avg_lat_rad = math.rad((leg.startLat + leg.endLat) * 0.5)
    local lon_scale = 111.32 * math.max(math.cos(avg_lat_rad), 0.01)
    local dx = (leg.endLon - leg.startLon) * lon_scale
    local dy = (leg.endLat - leg.startLat) * 111.32
    if (dx * dx) + (dy * dy) <= 0.0001 then
        return nil
    end

    return heading_normalize(math.deg(math.atan2(dx, dy)))
end

-- n-vector helpers for reproducing XNVU's chord-projection geometry. The
-- great-circle distance / bearing themselves come from the shared GIS module
-- (vn_gis.haversineDistance / vn_gis.initialBearing), which use the same
-- formulas as XNVU's LMATH.
local function nvu_nvec(lat_rad, lon_rad)
    local cl = math.cos(lat_rad)
    return cl * math.cos(lon_rad), cl * math.sin(lon_rad), math.sin(lat_rad)
end

local function nvu_vec_to_latlon_deg(x, y, z)
    return math.deg(math.atan2(z, math.sqrt(x * x + y * y))), math.deg(math.atan2(y, x))
end

-- Exact reproduction of XNVU NVUPOINT::calc_rsbn_corr (nvupoint.cpp): the
-- reference algorithm and conventions for programming an RSBN correction. Given
-- the leg (start -> end) and a beacon, returns the beacon expressed relative to
-- the leg:
--   sm            - signed along-track distance from the leg END to the
--                   beacon's foot point on the leg line; negative when the foot
--                   lies short of the endpoint (the NVU S-counter convention).
--   zm            - signed cross-track distance beacon -> foot; negative when
--                   the beacon is left of course.
--   map_angle     - УК: the leg direction referenced to the BEACON's true
--                   meridian (not the leg's), so the azimuth+distance
--                   decomposition matches the beacon-measured RSBN azimuth.
--   d             - projection scalar along the chord (0 at leg start, 1 at leg
--                   end); the beacon is abeam the leg iff 0 <= d <= 1.
--   leg_length_km - spherical leg length.
local function rsbn_correction(leg, beacon_lat, beacon_lon)
    if not leg or leg.startLat == nil or leg.startLon == nil or leg.endLat == nil or leg.endLon == nil then
        return nil
    end

    local p1x, p1y, p1z = nvu_nvec(math.rad(leg.startLat), math.rad(leg.startLon))
    local p2x, p2y, p2z = nvu_nvec(math.rad(leg.endLat), math.rad(leg.endLon))
    local prx, pry, prz = nvu_nvec(math.rad(beacon_lat), math.rad(beacon_lon))

    -- Chord vectors from the leg start.
    local vx, vy, vz = p2x - p1x, p2y - p1y, p2z - p1z
    local vrx, vry, vrz = prx - p1x, pry - p1y, prz - p1z
    local vdot = vx * vx + vy * vy + vz * vz
    if vdot <= 0 then
        return nil
    end

    -- Foot of the perpendicular dropped from the beacon onto the leg line.
    local d = (vrx * vx + vry * vy + vrz * vz) / vdot
    local foot_lat, foot_lon = nvu_vec_to_latlon_deg(p1x + vx * d, p1y + vy * d, p1z + vz * d)

    -- Sm: leg end -> foot, negative when the foot is short of the endpoint.
    local sm = vn_gis.haversineDistance(leg.endLat, leg.endLon, foot_lat, foot_lon)
    if d < 1.0 then
        sm = -sm
    end

    -- Zm: beacon -> foot, negative when the beacon is left of course. The sign
    -- test reproduces XNVU: right-hand normal of the chord's x/y components
    -- (z ignored), dotted with the beacon chord.
    local zm = vn_gis.haversineDistance(beacon_lat, beacon_lon, foot_lat, foot_lon)
    if (vry * vx - vrx * vy) > 0 then
        zm = -zm
    end

    -- УК: bearing from the beacon toward the leg-chord direction transported
    -- onto the beacon (N(p2) - N(p1) + N(beacon)).
    local m_lat, m_lon = nvu_vec_to_latlon_deg(vx + prx, vy + pry, vz + prz)
    local map_angle = vn_gis.initialBearing(beacon_lat, beacon_lon, m_lat, m_lon)

    return {
        sm = sm,
        zm = zm,
        map_angle = map_angle,
        d = d,
        leg_length_km = vn_gis.haversineDistance(leg.startLat, leg.startLon, leg.endLat, leg.endLon),
    }
end

local function resolve_leg_from_active_panel_set()
    local active_set = normalized_active_set()
    local panel_values = panel_set_values(active_set)
    local current_active_leg = math.max(get(vn_active_leg_index), 1)
    local current_selected_leg = math.max(get(vn_selected_leg_index), 1)
    local best_index = nil
    local best_score = nil

    for index = 1, plan_count() do
        local leg = validate_leg(index)
        if leg then
            local dtk_delta = heading_abs_delta(leg_course(leg), panel_values.zpu)
            -- The S counter holds the (negative) distance remaining, so a leg
            -- matches anywhere along its length: from the full leg length at
            -- the start down to slightly past the endpoint. Score by how far
            -- the counter falls outside that span; ties (mid-leg panel state
            -- fits several legs) go to the leg closest to the active or
            -- selected one via candidate_tie_break.
            local remaining = -panel_values.current_s
            local over_start = remaining - leg.S
            local past_end = -remaining
            if dtk_delta <= ACTIVE_SET_DTK_MATCH_THRESHOLD_DEG and
                over_start <= ACTIVE_SET_S_MATCH_THRESHOLD_KM and
                past_end <= ACTIVE_SET_S_MATCH_THRESHOLD_KM then
                local score = math.max(over_start, 0) + math.max(past_end, 0)
                if best_score == nil or score < best_score - 0.001 or
                    (math.abs(score - best_score) <= 0.001 and
                        candidate_tie_break(index, best_index, current_active_leg, current_selected_leg)) then
                    best_index = index
                    best_score = score
                end
            end
        end
    end

    if best_index == nil then
        return nil, REASON.plan_panel_mismatch, "Current NVU panel state does not match the loaded plan"
    end

    return best_index, REASON.none, ""
end

local function resolve_nearest_leg_index()
    local aircraft_lat = get(latitude)
    local aircraft_lon = get(longitude)
    local current_active_leg = math.max(get(vn_active_leg_index), 1)
    local current_selected_leg = math.max(get(vn_selected_leg_index), 1)
    local best_index = nil
    local best_distance = nil

    for index = 1, plan_count() do
        local leg = validate_leg(index)
        local metrics = leg and leg_geometry_metrics(leg, aircraft_lat, aircraft_lon) or nil
        if metrics and
            math.abs(metrics.cross_km) <= NEAREST_LEG_CROSS_TRACK_LIMIT_KM and
            metrics.along_km >= NEAREST_LEG_ALONG_START_LIMIT_KM and
            metrics.along_km <= (metrics.leg_length_km + NEAREST_LEG_ALONG_END_LIMIT_KM) then
            if best_distance == nil or metrics.distance_km < best_distance or
                (math.abs(metrics.distance_km - best_distance) <= 0.001 and
                    candidate_tie_break(index, best_index, current_active_leg, current_selected_leg)) then
                best_index = index
                best_distance = metrics.distance_km
            end
        end
    end

    return best_index
end

local function resolve_arm_mode_start_index()
    local arm_mode = get(cfg_vn_arm_mode)
    if arm_mode == ARM_MODE_FIRST_LEG then
        if plan_count() > 0 then
            return 1, REASON.none, ""
        end
        return 0, REASON.waiting_plan, "Waiting for NVU plan"
    end

    if arm_mode == ARM_MODE_ACTIVE_SET then
        return resolve_leg_from_active_panel_set()
    end

    if arm_mode == ARM_MODE_NEAREST_LEG then
        local nearest_index = resolve_nearest_leg_index()
        if nearest_index ~= nil and nearest_index > 0 then
            return nearest_index, REASON.none, ""
        end

        local active_set_index = resolve_leg_from_active_panel_set()
        if active_set_index ~= nil and active_set_index > 0 then
            return active_set_index, REASON.none, ""
        end
    end

    local selected_index = clamp_selected_leg()
    if selected_index > 0 then
        return selected_index, REASON.none, ""
    end

    return 0, REASON.invalid_selected_leg, "Waiting for valid selected leg"
end

local function read_step_value(step)
    if step.kind == "zpu" then
        if step.set_id == 2 then
            return get(zpu2)
        end
        return get(zpu1)
    end

    if step.field == "active_current_s" then
        if step.set_id == 2 then
            return get(current_S2)
        end
        return get(current_S1)
    end

    if step.field == "active_current_z" then
        if step.set_id == 2 then
            return get(current_Z2)
        end
        return get(current_Z1)
    end

    if step.field == "next_s" then
        if step.set_id == 2 then
            return get(next_S2)
        end
        return get(next_S1)
    end

    if step.field == "next_z" then
        if step.set_id == 2 then
            return get(next_Z2)
        end
        return get(next_Z1)
    end

    return 0
end

local function start_writer(steps, on_complete)
    reset_manual_input_tracking()
    writer.active = true
    writer.steps = VN.writer.expand_steps(steps)
    writer.index = 1
    writer.logged_index = 0
    writer.settle_timer = 0
    writer.pre_timer = VN.writer.batch_pause()
    writer.step_elapsed = 0
    writer.on_complete = on_complete
    writer.grace_timer = 0.4
    set(vn_write_in_progress, 1)
end

local function pause_runtime(reason_code, reason_text, mark_manual)
    -- detect_manual_override() re-fires the same reason every frame for as
    -- long as the deviation persists (e.g. a manual counter button held
    -- down), so this must be a no-op once already paused for that reason,
    -- or it floods the action log every tick the button is held.
    if get(vn_state) == STATE_PAUSED and get(vn_reason_code) == (reason_code or REASON.none) then
        return
    end
    VN.correction.stop("manual override")
    VN.directto.stop("manual override")
    VN.fix.cancel()
    pending_fix = nil
    pending_prefill = nil
    stop_writer()
    if VN.fork and VN.fork.busy and VN.fork.busy() then VN.fork.suspend() end
    reset_manual_input_tracking()
    set(vn_manual_override_detected, mark_manual and 1 or 0)
    set_status(STATE_PAUSED, STATUS.paused, reason_code or REASON.none, "Virtual Navigator paused", reason_text or "", "")
    log_info(t("vn.log.state.paused", { reason = reason_code ~= REASON.none and t(reason_code) or "" }))
end

local function enter_sync_wait(reason_code, reason_text)
    stop_writer()
    if VN.fork and VN.fork.busy and VN.fork.busy() then VN.fork.suspend() end
    set(vn_armed, 1)
    set(vn_manual_override_detected, 0)
    clear_expectations()
    pending_plan_refresh = false
    waiting_for_power_recovery = reason_code == REASON.waiting_power
    if not waiting_for_power_recovery then
        power_recovery_timer = 0
    end

    local next_reason = reason_text or ""
    if get(vn_state) ~= STATE_WAITING or get(vn_reason_code) ~= (reason_code or REASON.none) or
        get(vn_status_code) ~= STATUS.waiting then
        set_status(STATE_WAITING, STATUS.waiting, reason_code or REASON.none,
            "Virtual Navigator waiting for NVU readiness", next_reason, "")
        log_info(t("vn.log.state.waiting", { reason = reason_code ~= REASON.none and t(reason_code) or "" }))
    end
end

local function fault_runtime(reason_code, reason_text)
    VN.correction.stop("fault")
    VN.directto.stop("fault")
    VN.wind.stop()
    VN.lur.reset()
    VN.fix.cancel()
    if VN.fork and VN.fork.suspend then VN.fork.suspend() end
    pending_prefill = nil
    pending_fix = nil
    stop_writer()
    set(vn_armed, 0)
    set(vn_prefilled_leg_index, 0)
    set(vn_active_leg_index, 0)
    set(vn_initialized_active_set, 0)
    set(vn_manual_override_detected, 0)
    clear_expectations()
    reset_plan_refresh_tracking()
    reset_power_recovery_tracking()
    reset_manual_input_tracking()
    reset_takeoff_management()
    reset_calc_tracking()
    reset_interaction_timing()
    set_status(STATE_FAULT, STATUS.fault, reason_code or REASON.none, "Virtual Navigator fault", "",
        reason_text or "")
    log_info(t("vn.log.state.fault", { reason = reason_code ~= REASON.none and t(reason_code) or "" }))
end

local function disarm_runtime(status_text)
    VN.correction.stop("disarm")
    VN.directto.stop("disarm")
    VN.wind.stop()
    VN.lur.reset()
    VN.fix.cancel()
    if VN.fork and VN.fork.suspend then VN.fork.suspend() end
    pending_prefill = nil
    pending_fix = nil
    stop_writer()
    set(vn_armed, 0)
    set(vn_active_leg_index, 0)
    set(vn_prefilled_leg_index, 0)
    set(vn_initialized_active_set, 0)
    set(vn_manual_override_detected, 0)
    clear_expectations()
    reset_plan_refresh_tracking()
    reset_power_recovery_tracking()
    reset_manual_input_tracking()
    reset_takeoff_management()
    reset_calc_tracking()
    reset_interaction_timing()

    if get(cfg_vn_enabled) == 0 then
        set_status(STATE_WAITING, STATUS.disabled, REASON.none, "Virtual Navigator disabled by aircraft config", "",
            "")
    else
        set_status(STATE_IDLE, STATUS.disarmed, REASON.none, status_text or "Virtual Navigator disarmed", "", "")
    end
end

local function sync_leg_selection_after_switch(new_active_leg_index)
    set(vn_active_leg_index, new_active_leg_index)
    set(vn_selected_leg_index, new_active_leg_index)
end

begin_sync = function(start_index)
    reset_plan_refresh_tracking()
    reset_calc_tracking()

    if get(cfg_vn_enabled) == 0 then
        set_status(STATE_WAITING, STATUS.disabled, REASON.none, "Virtual Navigator disabled by aircraft config", "",
            "")
        return false
    end

    if VN.fork and VN.fork.busy and VN.fork.busy() and VN.fork.resume() then
        set(vn_armed, 1)
        return true
    end

    set(vn_armed, 1)

    if plan_count() <= 0 then
        enter_sync_wait(REASON.waiting_plan, "Waiting for NVU plan")
        return false
    end

    if not is_nvu_available() then
        enter_sync_wait(REASON.waiting_power, "Waiting for NVU electrical power")
        return false
    end

    local selected = tonumber(start_index)
    if selected == nil then
        local reason_code
        local reason_text
        selected, reason_code, reason_text = resolve_arm_mode_start_index()
        if selected == nil or selected <= 0 then
            enter_sync_wait(reason_code or REASON.invalid_selected_leg, reason_text or "Waiting for valid selected leg")
            return false
        end
    end

    local count = plan_count()
    if selected < 1 or selected > count then
        enter_sync_wait(REASON.invalid_selected_leg, "Waiting for valid selected leg")
        return false
    end

    local active_leg, error_code, error_message = validate_leg(selected)
    if not active_leg then
        enter_sync_wait(error_code, error_message)
        return false
    end

    local next_leg = nil
    local next_index = selected + 1
    if next_index <= count then
        next_leg, error_code, error_message = validate_leg(next_index)
        if not next_leg then
            enter_sync_wait(error_code, error_message)
            return false
        end
    end

    local active_set = normalized_active_set()
    local inactive_set = opposite_set(active_set)
    local airborne = get(on_ground) == 0

    if VN.fork and VN.fork.reconcile then VN.fork.reconcile(selected, active_set) end

    set(vn_armed, 1)
    set(vn_active_leg_index, selected)
    set(vn_prefilled_leg_index, next_leg and next_index or 0)
    set(vn_selected_leg_index, selected)
    set(vn_initialized_active_set, active_set)
    set(vn_manual_override_detected, 0)

    clear_expectations()
    set_active_expectation(active_set, active_leg)
    set_prefill_expectation(inactive_set, next_leg)

    last_plan_signature = build_managed_plan_signature(selected)
    last_known_active_set = active_set
    last_switch_flag = get(nvu_changing_ort)
    last_arm_mode = get(cfg_vn_arm_mode)
    VN.elapsed = VN.elapsed or 0
    VN.drift.reset(0)
    VN.drift.last_correction_t = VN.elapsed
    VN.lur.reset()

    if not airborne then
        finish_begin_sync(selected, active_leg, next_leg, next_index, active_set, inactive_set, airborne, nil, nil)
        return true
    end

    set_status(STATE_SYNCING, STATUS.acquiring_fix, REASON.none,
        "Acquiring position fix for Virtual Navigator", "", "")
    pending_fix = { selected = selected }
    -- VN.fix returns the along-track position already expressed relative to the
    -- leg end (matching the S-counter convention), same as vn_correction's sm/zm.
    VN.fix.request(active_leg, function(s_target, z_target, source)
        pending_fix = nil
        finish_begin_sync(selected, active_leg, next_leg, next_index, active_set, inactive_set, airborne,
            { s_target = s_target, z_target = z_target }, source)
    end)

    return true
end

finish_begin_sync = function(selected, active_leg, next_leg, next_index, active_set, inactive_set, airborne,
    metrics, fix_source)
    local sync_started = VN.elapsed or 0
    local active_s_target = metrics and metrics.s_target or -active_leg.S
    local active_z_target = metrics and metrics.z_target or 0
    if metrics then
        log_info(t("vn.log.event.midflight_arm", {
            along = string.format("%.1f", active_s_target + active_leg.S),
            cross = string.format("%.1f", active_z_target),
            source = fix_source and t("vn.fix.source." .. fix_source) or "",
        }))
    end
    local steps = {
        {
            kind = "zpu",
            set_id = active_set,
            field = "zpu",
            target = leg_course(active_leg),
            tolerance = ZPU_EXACT_EPSILON,
            fast_threshold = ZPU_FAST_THRESHOLD,
        },
        {
            kind = "nvu",
            set_id = active_set,
            selector = 3,
            field = "active_current_s",
            target = active_s_target,
            target_fn = airborne and function()
                return active_s_target + (get(diss_groundspeed) / 3600) *
                    ((VN.elapsed or sync_started) - sync_started)
            end or nil,
            tolerance = airborne and 0.5 or 0.25,
            fast_threshold = 4,
        },
        {
            kind = "nvu",
            set_id = active_set,
            selector = 4,
            field = "active_current_z",
            target = active_z_target,
            tolerance = airborne and 0.5 or 0.25,
            fast_threshold = 4,
        },
    }

    if next_leg then
        steps[#steps + 1] = {
            kind = "zpu",
            set_id = inactive_set,
            field = "zpu",
            target = leg_course(next_leg),
            tolerance = ZPU_EXACT_EPSILON,
            fast_threshold = ZPU_FAST_THRESHOLD,
        }
        steps[#steps + 1] = {
            kind = "nvu",
            set_id = inactive_set,
            selector = 1,
            field = "next_s",
            target = -next_leg.S,
            tolerance = 0.25,
            fast_threshold = 4,
        }
        steps[#steps + 1] = {
            kind = "nvu",
            set_id = inactive_set,
            selector = 2,
            field = "next_z",
            target = 0,
            tolerance = 0.25,
            fast_threshold = 4,
        }
    end

    set_status(STATE_SYNCING, STATUS.syncing, REASON.none, "Synchronizing Virtual Navigator", "", "")

    start_writer(steps, function()
        set_post_sync_status()
        VN.lur.apply(selected, false)
        log_info(t("vn.log.sync.armed", {
            leg = selected,
            set = active_set,
        }))
    end)
end

local function begin_prefill_after_switch(active_set, active_leg_index)
    local count = plan_count()
    local next_index = active_leg_index + 1
    local inactive_set = opposite_set(active_set)
    local next_leg = nil

    if next_index <= count then
        local error_code
        local error_message
        next_leg, error_code, error_message = validate_leg(next_index)
        if not next_leg then
            fault_runtime(error_code, error_message)
            return
        end
    end

    set(vn_prefilled_leg_index, next_leg and next_index or 0)
    set_active_expectation(active_set, plan_leg(active_leg_index))
    set_prefill_expectation(inactive_set, next_leg)

    if not next_leg then
        set_tracking_status()
        VN.lur.apply(active_leg_index, false)
        log_info(t("vn.log.lur.final_leg"))
        return
    end

    set_status(STATE_SYNCING, STATUS.prefill, REASON.none, "Prefilling next NVU set", "", "")
    start_writer({
        {
            kind = "zpu",
            set_id = inactive_set,
            field = "zpu",
            target = leg_course(next_leg),
            tolerance = ZPU_EXACT_EPSILON,
            fast_threshold = ZPU_FAST_THRESHOLD,
        },
        {
            kind = "nvu",
            set_id = inactive_set,
            selector = 1,
            field = "next_s",
            target = -next_leg.S,
            tolerance = 0.25,
            fast_threshold = 4,
        },
        {
            kind = "nvu",
            set_id = inactive_set,
            selector = 2,
            field = "next_z",
            target = 0,
            tolerance = 0.25,
            fast_threshold = 4,
        },
    }, function()
        set_post_sync_status()
        VN.lur.apply(active_leg_index, false)
        log_debug(t("vn.log.sync.prefilled", {
            leg = next_index,
            set = inactive_set,
        }))
    end)
end

local function handle_set_switch()
    VN.correction.stop("set switch")
    VN.directto.stop("set switch")
    VN.directto.leg = nil
    if writer.active or pending_fix or pending_prefill then
        pause_runtime(REASON.active_set_changed_sync, "NVU switched active sets during synchronization", false)
        return
    end

    if get(vn_state) == STATE_AWAITING_TAKEOFF then
        pause_runtime(REASON.active_set_changed_before_takeoff, "NVU switched active sets before takeoff", false)
        return
    end

    local prefilled_index = get(vn_prefilled_leg_index)
    local active_set = normalized_active_set()
    last_known_active_set = active_set

    if prefilled_index <= 0 then
        set_status(STATE_COMPLETE, STATUS.complete, REASON.none, "Virtual Navigator completed final managed leg", "",
            "")
        return
    end

    sync_leg_selection_after_switch(prefilled_index)
    VN.lur.on_set_switch(prefilled_index)
    pending_prefill = {
        active_set = active_set,
        active_leg_index = prefilled_index,
        delay = nil,
    }
    vn_hum.begin_post_switch_wait()
    set_status(STATE_SYNCING, STATUS.prefill_wait, REASON.none,
        "Waiting to prefill next NVU set", "", "")
end

local function update_override_timer(bucket, set_id, exceeds_threshold, passed)
    if not exceeds_threshold then
        bucket[set_id] = 0
        return false
    end

    bucket[set_id] = bucket[set_id] + passed
    return bucket[set_id] >= MANUAL_OVERRIDE_HOLD_TIME
end

local function detect_manual_override(passed)
    if writer.active or pending_prefill or pending_fix or writer.grace_timer > 0 or power_recovery_timer > 0 then
        reset_manual_input_tracking()
        return nil, nil
    end

    local active_set = normalized_active_set()
    local inactive_set = opposite_set(active_set)
    override_timers.next_s[active_set] = 0
    override_timers.next_z[active_set] = 0

    for set_id = 1, 2 do
        if expected[set_id].zpu ~= nil then
            local panel_values = panel_set_values(set_id)
            if update_override_timer(
                    override_timers.zpu,
                    set_id,
                    heading_abs_delta(expected[set_id].zpu, panel_values.zpu) > MANUAL_ZPU_DEVIATION_THRESHOLD,
                    passed) then
                if set_id == active_set then
                    return REASON.manual_zpu_active, "Active set ZPU changed outside Virtual Navigator"
                end
                return REASON.manual_zpu_inactive, "Inactive set ZPU changed outside Virtual Navigator"
            end
        else
            override_timers.zpu[set_id] = 0
        end
    end

    local inactive_values = panel_set_values(inactive_set)
    if expected[inactive_set].next_s ~= nil then
        if update_override_timer(
                override_timers.next_s,
                inactive_set,
                math.abs(inactive_values.next_s - expected[inactive_set].next_s) > MANUAL_NEXT_VALUE_DEVIATION_THRESHOLD,
                passed) then
            return REASON.manual_next_s, "Inactive set next S changed outside Virtual Navigator"
        end
    else
        override_timers.next_s[inactive_set] = 0
    end

    if expected[inactive_set].next_z ~= nil then
        if update_override_timer(
                override_timers.next_z,
                inactive_set,
                math.abs(inactive_values.next_z - expected[inactive_set].next_z) > MANUAL_NEXT_VALUE_DEVIATION_THRESHOLD,
                passed) then
            return REASON.manual_next_z, "Inactive set next Z changed outside Virtual Navigator"
        end
    else
        override_timers.next_z[inactive_set] = 0
    end

    return nil, nil
end

local function update_writer(passed)
    if not writer.active then
        if writer.grace_timer > 0 then
            writer.grace_timer = math.max(0, writer.grace_timer - passed)
        end
        return
    end

    local step = writer.steps[writer.index]
    if not step then
        local on_complete = writer.on_complete
        stop_writer()
        writer.grace_timer = VN.writer.completion_grace()
        if on_complete then
            on_complete()
        end
        return
    end

    if writer.logged_index ~= writer.index then
        local description = describe_step(step)
        if description then
            log_info(description)
        end
        writer.logged_index = writer.index
    end

    if (writer.pre_timer or 0) > 0 then
        writer.pre_timer = writer.pre_timer - passed
        release_controls()
        return
    end

    if writer.settle_timer > 0 then
        writer.settle_timer = writer.settle_timer - passed
        release_controls()
        if writer.settle_timer <= 0 then
            local settled_step = writer.steps[writer.index]
            local settled_target = settled_step.target_fn and
                settled_step.target_fn(writer.step_elapsed or 0) or settled_step.target
            local settled_current = read_step_value(settled_step)
            local settled = settled_step.kind == "zpu" and
                zpu_is_best_available(settled_target, settled_current, passed) or
                (settled_step.kind ~= "zpu" and
                    math.abs(settled_target - settled_current) <= settled_step.tolerance)
            if settled then
                writer.index = writer.index + 1
                writer.step_elapsed = 0
            end
        end
        return
    end

    writer.step_elapsed = (writer.step_elapsed or 0) + passed
    local target = VN.writer.target(step, writer.step_elapsed)
    local current = read_step_value(step)
    local delta = step.kind == "zpu" and heading_delta(target, current) or (target - current)
    if (step.kind == "zpu" and zpu_is_best_available(target, current, passed)) or
        (step.kind ~= "zpu" and math.abs(delta) <= step.tolerance) then
        release_controls()
        writer.settle_timer = vn_hum.action_delay()
        return
    end

    set(vn_target_set, step.set_id)

    local direction = delta > 0 and 1 or -1
    local fast = VN.writer.counter_fast(delta, step, passed)

    if step.kind == "zpu" then
        fast = fast and zpu_can_improve(target, current, passed, true)
        if step.set_id == 2 then
            apply_control_state({
                zpu_2_right_btn = direction > 0 and 1 or 0,
                zpu_2_left_btn = direction < 0 and 1 or 0,
                zpu_2_ctr_btn = fast and 1 or 0,
            })
        else
            apply_control_state({
                zpu_1_right_btn = direction > 0 and 1 or 0,
                zpu_1_left_btn = direction < 0 and 1 or 0,
                zpu_1_ctr_btn = fast and 1 or 0,
            })
        end
        return
    end

    apply_control_state({
        nvu_param_sel = step.selector,
        nvu_right_btn = direction > 0 and 1 or 0,
        nvu_left_btn = direction < 0 and 1 or 0,
        nvu_ctr_btn = fast and 1 or 0,
    })
end

local function refresh_tracking_from_plan(signature)
    local active_leg_index = get(vn_active_leg_index)
    if active_leg_index <= 0 then
        return begin_sync()
    end

    local active_leg, error_code, error_message = validate_leg(active_leg_index)
    if not active_leg then
        return begin_sync()
    end

    local next_leg = nil
    local next_index = active_leg_index + 1
    local count = plan_count()
    if next_index <= count then
        next_leg, error_code, error_message = validate_leg(next_index)
        if not next_leg then
            enter_sync_wait(error_code, error_message)
            return false
        end
    end

    local active_set = normalized_active_set()
    local inactive_set = opposite_set(active_set)
    local steps = {
        {
            kind = "zpu",
            set_id = active_set,
            field = "zpu",
            target = leg_course(active_leg),
            tolerance = ZPU_EXACT_EPSILON,
            fast_threshold = ZPU_FAST_THRESHOLD,
        },
    }

    if next_leg then
        steps[#steps + 1] = {
            kind = "zpu",
            set_id = inactive_set,
            field = "zpu",
            target = leg_course(next_leg),
            tolerance = ZPU_EXACT_EPSILON,
            fast_threshold = ZPU_FAST_THRESHOLD,
        }
        steps[#steps + 1] = {
            kind = "nvu",
            set_id = inactive_set,
            selector = 1,
            field = "next_s",
            target = -next_leg.S,
            tolerance = 0.25,
            fast_threshold = 4,
        }
        steps[#steps + 1] = {
            kind = "nvu",
            set_id = inactive_set,
            selector = 2,
            field = "next_z",
            target = 0,
            tolerance = 0.25,
            fast_threshold = 4,
        }
    end

    set(vn_prefilled_leg_index, next_leg and next_index or 0)
    set(vn_selected_leg_index, active_leg_index)
    set(vn_initialized_active_set, active_set)
    clear_expectations()
    set_active_expectation(active_set, active_leg)
    set_prefill_expectation(inactive_set, next_leg)
    last_plan_signature = signature or build_managed_plan_signature(active_leg_index)
    pending_plan_refresh = false
    set(vn_manual_override_detected, 0)

    set_status(STATE_SYNCING, STATUS.refreshing, REASON.none, "Refreshing Virtual Navigator from NVU plan", "", "")

    start_writer(steps, function()
        set_post_sync_status()
        VN.lur.apply(active_leg_index, false)
        log_info(t("vn.log.sync.refresh", {
            leg = active_leg_index,
        }))
    end)

    return true
end

local function can_recover_from_panel()
    if writer.active or plan_count() <= 0 then
        return false
    end

    local state = get(vn_state)
    if state ~= STATE_PAUSED and state ~= STATE_FAULT then
        return false
    end

    if get(vn_manual_override_detected) == 1 or get(vn_possible_drift_warning) == 1 then
        return true
    end

    local reason_code = tostring(get(vn_reason_code) or "")
    return reason_code == REASON.active_set_changed_sync or
        reason_code == REASON.active_set_changed_before_takeoff or
        reason_code == REASON.plan_panel_mismatch
end

local function recover_from_panel()
    if not can_recover_from_panel() then
        return false
    end

    local matched_index, error_code, error_message = resolve_leg_from_active_panel_set()
    if not matched_index then
        stop_writer()
        set(vn_armed, 1)
        set(vn_manual_override_detected, 0)
        set_status(STATE_PAUSED, STATUS.paused, error_code or REASON.plan_panel_mismatch, "Virtual Navigator paused",
            error_message or "Current NVU panel state does not match the loaded plan", "")
        return false
    end

    local active_set = normalized_active_set()
    local inactive_set = opposite_set(active_set)
    local next_index = matched_index + 1
    local next_leg = nil
    if next_index <= plan_count() then
        local next_error_code
        local next_error_message
        next_leg, next_error_code, next_error_message = validate_leg(next_index)
        if not next_leg then
            fault_runtime(next_error_code, next_error_message)
            return false
        end
    end

    stop_writer()
    set(vn_armed, 1)
    set(vn_active_leg_index, matched_index)
    set(vn_selected_leg_index, matched_index)
    set(vn_prefilled_leg_index, next_leg and next_index or 0)
    set(vn_initialized_active_set, active_set)
    set(vn_manual_override_detected, 0)
    clear_expectations()
    set_active_expectation(active_set, plan_leg(matched_index))
    set_prefill_expectation(inactive_set, next_leg)
    reset_plan_refresh_tracking()
    reset_power_recovery_tracking()
    reset_manual_input_tracking()
    reset_calc_tracking()
    last_plan_signature = build_managed_plan_signature(matched_index)
    last_known_active_set = active_set
    last_switch_flag = get(nvu_changing_ort)
    last_arm_mode = get(cfg_vn_arm_mode)

    if not next_leg then
        set_post_sync_status()
        VN.lur.apply(matched_index, false)
        log_info(t("vn.log.sync.recover_final", {
            leg = matched_index,
        }))
        return true
    end

    set_status(STATE_SYNCING, STATUS.prefill, REASON.none, "Prefilling next NVU set", "", "")
    start_writer({
        {
            kind = "zpu",
            set_id = inactive_set,
            field = "zpu",
            target = leg_course(next_leg),
            tolerance = ZPU_EXACT_EPSILON,
            fast_threshold = ZPU_FAST_THRESHOLD,
        },
        {
            kind = "nvu",
            set_id = inactive_set,
            selector = 1,
            field = "next_s",
            target = -next_leg.S,
            tolerance = 0.25,
            fast_threshold = 4,
        },
        {
            kind = "nvu",
            set_id = inactive_set,
            selector = 2,
            field = "next_z",
            target = 0,
            tolerance = 0.25,
            fast_threshold = 4,
        },
    }, function()
        set_post_sync_status()
        VN.lur.apply(matched_index, false)
        log_info(t("vn.log.sync.recover_prefill", {
            leg = matched_index,
            next_leg = next_index,
        }))
    end)

    return true
end

VN.api.plan_leg = plan_leg
VN.api.plan_count = plan_count
VN.api.validate_leg = validate_leg
VN.api.heading_delta = heading_delta
VN.api.heading_normalize = heading_normalize
VN.api.leg_course = leg_course
VN.api.leg_geometry_metrics = leg_geometry_metrics
VN.api.leg_true_course = leg_true_course
VN.api.rsbn_correction = rsbn_correction
VN.api.normalized_active_set = normalized_active_set
VN.api.opposite_set = opposite_set
VN.api.apply_switch_action = apply_switch_action
VN.api.set_active_expectation = set_active_expectation
VN.api.set_prefill_expectation = set_prefill_expectation
VN.api.start_writer = function(steps, on_complete)
    if VN.correction.busy and VN.correction.busy() and VN.correction.state ~= 4 then
        VN.correction.stop("leg data priority")
    end
    if VN.directto.busy and VN.directto.busy() and VN.directto.state ~= 2 then
        VN.directto.stop("leg data priority")
    end
    start_writer(steps, on_complete)
end
VN.api.writer_active = function() return writer.active end
VN.api.log_info = log_info
VN.api.now = function() return VN.elapsed or 0 end
VN.api.set_status = set_status
VN.api.set_tracking_status = set_tracking_status
VN.api.pause_runtime = pause_runtime
VN.api.STATE_SYNCING = STATE_SYNCING
VN.api.STATUS = STATUS
VN.api.REASON = REASON
VN.api.ZPU_EXACT_EPSILON = ZPU_EXACT_EPSILON
VN.api.ZPU_FAST_THRESHOLD = ZPU_FAST_THRESHOLD

include("vn/vn_writer.lua")
include("vn/vn_switches.lua")
include("vn/vn_lur.lua")
include("vn/vn_drift.lua")
include("vn/vn_wind.lua")
include("vn/vn_correction.lua")
include("vn/vn_directto.lua")
include("vn/vn_fix.lua")
include("vn/vn_fork.lua")

local function attempt_sync_recovery()
    if VN.fork.busy() and VN.fork.resume() then return true end
    if get(vn_active_leg_index) > 0 and get(vn_initialized_active_set) > 0 then
        return refresh_tracking_from_plan(build_managed_plan_signature(get(vn_active_leg_index)))
    end

    return begin_sync()
end

local function arm_command_handler(phase)
    if phase == 0 then
        begin_sync()
    end
    return 0
end

local function disarm_command_handler(phase)
    if phase == 0 then
        disarm_runtime("Virtual Navigator disarmed")
    end
    return 0
end

local function toggle_arm_command_handler(phase)
    if phase == 0 then
        if get(vn_armed) == 1 then
            disarm_runtime("Virtual Navigator disarmed")
        else
            begin_sync()
        end
    end
    return 0
end

local function resync_command_handler(phase)
    if phase == 0 then
        begin_sync()
    end
    return 0
end

local function pause_command_handler(phase)
    if phase == 0 and get(vn_armed) == 1 then
        pause_runtime(REASON.pause_command, "Paused by command", false)
    end
    return 0
end

local function resume_command_handler(phase)
    if phase == 0 then
        if VN.fork.busy() and VN.fork.resume() then
            set(vn_armed, 1)
            return 0
        end
        local start_index = get(vn_active_leg_index)
        if start_index <= 0 then
            start_index = clamp_selected_leg()
        end
        begin_sync(start_index)
    end
    return 0
end

local function recover_from_panel_command_handler(phase)
    if phase == 0 then
        recover_from_panel()
    end
    return 0
end

local function select_next_leg_command_handler(phase)
    if phase == 0 then
        local count = plan_count()
        if count <= 0 then
            set(vn_selected_leg_index, 0)
        else
            local selected = clamp_selected_leg()
            if selected < count then
                set(vn_selected_leg_index, selected + 1)
            end
        end
    end
    return 0
end

local function select_prev_leg_command_handler(phase)
    if phase == 0 then
        local count = plan_count()
        if count <= 0 then
            set(vn_selected_leg_index, 0)
        else
            local selected = clamp_selected_leg()
            if selected > 1 then
                set(vn_selected_leg_index, selected - 1)
            end
        end
    end
    return 0
end

local function correct_now_command_handler(phase)
    if phase == 0 then
        VN.correction.request()
    end
    return 0
end

local function direct_to_command_handler(phase)
    if phase == 0 then
        VN.directto.request(get(vn_selected_leg_index))
    end
    return 0
end

local arm_command = sasl.createCommand("tu154b2/custom/nvu/vn/arm", "Arm Virtual Navigator")
local disarm_command = sasl.createCommand("tu154b2/custom/nvu/vn/disarm", "Disarm Virtual Navigator")
local toggle_arm_command = sasl.createCommand("tu154b2/custom/nvu/vn/toggle_arm", "Toggle Virtual Navigator arm")
local resync_command = sasl.createCommand("tu154b2/custom/nvu/vn/resync", "Resynchronize Virtual Navigator")
local pause_command = sasl.createCommand("tu154b2/custom/nvu/vn/pause", "Pause Virtual Navigator")
local resume_command = sasl.createCommand("tu154b2/custom/nvu/vn/resume", "Resume Virtual Navigator")
local recover_from_panel_command = sasl.createCommand("tu154b2/custom/nvu/vn/recover_from_panel",
    "Recover Virtual Navigator from current NVU panel state")
local select_next_leg_command = sasl.createCommand("tu154b2/custom/nvu/vn/select_next_leg", "Select next Virtual Navigator leg")
local select_prev_leg_command = sasl.createCommand("tu154b2/custom/nvu/vn/select_prev_leg", "Select previous Virtual Navigator leg")
local correct_now_command = sasl.createCommand("tu154b2/custom/nvu/vn/correct_now", "Run an RSBN correction now")
local direct_to_command = sasl.createCommand("tu154b2/custom/nvu/vn/direct_to", "Direct-To selected Virtual Navigator leg")

sasl.registerCommandHandler(arm_command, 0, arm_command_handler)
sasl.registerCommandHandler(disarm_command, 0, disarm_command_handler)
sasl.registerCommandHandler(toggle_arm_command, 0, toggle_arm_command_handler)
sasl.registerCommandHandler(resync_command, 0, resync_command_handler)
sasl.registerCommandHandler(pause_command, 0, pause_command_handler)
sasl.registerCommandHandler(resume_command, 0, resume_command_handler)
sasl.registerCommandHandler(recover_from_panel_command, 0, recover_from_panel_command_handler)
sasl.registerCommandHandler(select_next_leg_command, 0, select_next_leg_command_handler)
sasl.registerCommandHandler(select_prev_leg_command, 0, select_prev_leg_command_handler)
sasl.registerCommandHandler(correct_now_command, 0, correct_now_command_handler)
sasl.registerCommandHandler(direct_to_command, 0, direct_to_command_handler)

set(vn_dead_reckoning_on, get(nvu_calc_on))
set(vn_possible_drift_warning, 0)
set_status(STATE_IDLE, STATUS.ready, REASON.none, "Virtual Navigator ready", "", "")

function update()
    local passed = math.max(get(frame_time), 0)
    VN.elapsed = (VN.elapsed or 0) + passed
    sync_dead_reckoning_state()
    switch_interaction_timer = math.max(0, switch_interaction_timer - passed)
    local grounded = get(on_ground) > 0
    if grounded and not was_on_ground then
        landing_timer = 0
        landing_candidate = true
    elseif grounded and landing_candidate and get(diss_groundspeed) < 50 and landing_timer >= 0 then
        landing_timer = landing_timer + passed
        if landing_timer >= 10 then
            -- Real procedure switches СЧИСЛЕНИЕ off after the landing rollout
            -- so the counters stop integrating taxi movement. last_calc_on is
            -- cleared alongside so manage_nvu_switches does not read the
            -- commanded switch-off as a dropout and re-enable it.
            if get(vn_armed) == 1 and get(nvu_calc_on) == 1 then
                apply_switch_action(get(nvu_calc_on), nvu_calc_on, 0, t("vn.log.switch.calc_landing"))
            end
            if get(vn_armed) == 0 or get(nvu_calc_on) == 0 then
                takeoff_calc_applied = false
                takeoff_calc_requested = false
                last_calc_on = false
                calc_dropout_retry_used = false
                landing_timer = -1
                landing_candidate = false
                log_info(t("vn.log.event.landing_reset"))
            end
        end
    elseif not grounded then
        landing_timer = 0
        landing_candidate = false
    end
    was_on_ground = grounded
    VN.fork.observe_route()

    if get(vn_selected_leg_index) == 0 and plan_count() > 0 then
        clamp_selected_leg()
    elseif get(vn_armed) == 0 then
        clamp_selected_leg()
    end

    if get(cfg_vn_enabled) == 0 and get(vn_armed) == 0 and get(vn_state) ~= STATE_WAITING then
        set_status(STATE_WAITING, STATUS.disabled, REASON.none, "Virtual Navigator disabled by aircraft config", "", "")
    elseif get(cfg_vn_enabled) == 1 and get(vn_armed) == 0 and get(vn_state) == STATE_WAITING and
        get(vn_status_code) == STATUS.disabled then
        set_status(STATE_IDLE, STATUS.ready, REASON.none, "Virtual Navigator ready", "", "")
    end

    if get(vn_armed) == 1 then
        manage_nvu_switches(passed)
        VN.drift.update(passed)
        VN.wind.update(passed)

        if get(cfg_vn_arm_mode) ~= last_arm_mode then
            last_arm_mode = get(cfg_vn_arm_mode)
            begin_sync()
            return
        end

        plan_refresh_timer = plan_refresh_timer - passed
        local refresh_due = false
        if plan_refresh_timer <= 0 then
            plan_refresh_timer = PLAN_REFRESH_INTERVAL
            refresh_due = true
        end

        if plan_count() <= 0 then
            enter_sync_wait(REASON.waiting_plan, "Waiting for NVU plan")
            return
        end

        if get(vn_active_leg_index) > plan_count() then
            begin_sync()
            return
        end

        local power_available = is_nvu_available()
        if waiting_for_power_recovery and power_available then
            waiting_for_power_recovery = false
            power_recovery_timer = POWER_RECOVERY_SETTLE_TIME
            set_status(STATE_WAITING, STATUS.waiting, REASON.settling_power,
                "Virtual Navigator waiting for NVU readiness", "Settling after NVU power-up", "")
            log_info(t("vn.log.state.waiting", { reason = t(REASON.settling_power) }))
        end

        if not power_available then
            enter_sync_wait(REASON.waiting_power, "Waiting for NVU electrical power")
            return
        end

        if power_recovery_timer > 0 then
            power_recovery_timer = math.max(0, power_recovery_timer - passed)
            if power_recovery_timer > 0 then
                if get(vn_state) ~= STATE_WAITING or get(vn_reason_code) ~= REASON.settling_power then
                    set_status(STATE_WAITING, STATUS.waiting, REASON.settling_power,
                        "Virtual Navigator waiting for NVU readiness", "Settling after NVU power-up", "")
                end
                return
            end

            if get(vn_state) == STATE_WAITING then
                attempt_sync_recovery()
                return
            end
        end

        if get(vn_state) == STATE_WAITING then
            if refresh_due then
                attempt_sync_recovery()
            end
            return
        end

        if get(vn_state) == STATE_AWAITING_TAKEOFF and get(on_ground) == 0 then
            set_tracking_status()
            log_info(t("vn.log.event.takeoff_tracking"))
        end

        local fork_busy = VN.fork.update(passed)

        if refresh_due and not fork_busy then
            local active_leg_index = get(vn_active_leg_index)
            if active_leg_index <= 0 then
                attempt_sync_recovery()
                return
            end

            local signature = build_managed_plan_signature(active_leg_index)
            if last_plan_signature ~= "" and signature ~= last_plan_signature then
                if writer.active or pending_prefill or pending_fix or VN.correction.busy() or VN.directto.busy() then
                    pending_plan_refresh = true
                    if VN.correction.busy() then
                        VN.correction.stop("flight plan changed")
                    end
                    if VN.directto.busy() then
                        VN.directto.stop("flight plan changed")
                    end
                    log_debug(t("vn.log.event.refresh_queued"))
                else
                    refresh_tracking_from_plan(signature)
                    return
                end
            elseif last_plan_signature == "" then
                last_plan_signature = signature
            end
        end
    else
        VN.switches.publish_diss_ready()
        reset_plan_refresh_tracking()
        last_plan_signature = build_plan_signature()
        calc_dropout_retry_used = false
        last_calc_on = get(nvu_calc_on) == 1
        last_arm_mode = get(cfg_vn_arm_mode)
    end

    update_writer(passed)
    VN.correction.update(passed)
    VN.directto.update(passed)
    if pending_fix then
        VN.fix.update(passed)
    end

    if VN.fork.busy() then
        return
    end

    if get(vn_armed) == 1 then
        if pending_prefill and not writer.active then
            if pending_prefill.delay == nil then
                if vn_hum.post_switch_wait_ok(passed) then
                    pending_prefill.delay = vn_hum.action_delay()
                end
            else
                pending_prefill.delay = pending_prefill.delay - passed
                if pending_prefill.delay <= 0 then
                    local work = pending_prefill
                    pending_prefill = nil
                    begin_prefill_after_switch(work.active_set, work.active_leg_index)
                    return
                end
            end
        end

        if pending_plan_refresh and not writer.active and not pending_prefill and not pending_fix and not VN.correction.busy() then
            local active_leg_index = get(vn_active_leg_index)
            if active_leg_index > 0 then
                refresh_tracking_from_plan(build_managed_plan_signature(active_leg_index))
            else
                attempt_sync_recovery()
            end
            return
        end

        local manual_reason_code, manual_reason_text = detect_manual_override(passed)
        if not manual_reason_code then
            manual_reason_code, manual_reason_text = VN.lur.update(passed)
        end
        if manual_reason_code then
            pause_runtime(manual_reason_code, manual_reason_text, true)
            return
        end

        local switch_flag = get(nvu_changing_ort)
        local active_set = normalized_active_set()
        if active_set ~= last_known_active_set or
            (switch_flag == 1 and last_switch_flag == 0 and active_set ~= get(vn_initialized_active_set)) then
            handle_set_switch()
        end
        last_known_active_set = active_set
        last_switch_flag = switch_flag

        if get(vn_prefilled_leg_index) == 0 and get(vn_state) == STATE_TRACKING then
            local current_s = active_set == 2 and get(current_S2) or get(current_S1)
            if current_s >= -0.3 then
                set_status(STATE_COMPLETE, STATUS.complete, REASON.none,
                    "Virtual Navigator completed final managed leg", "", "")
                log_info(t("vn.log.event.arrival"))
            end
        end
    else
        last_known_active_set = normalized_active_set()
        last_switch_flag = get(nvu_changing_ort)
        last_arm_mode = get(cfg_vn_arm_mode)
    end

    -- Diagnostics-tab visibility: published once per tick so the editor's
    -- Diagnostics subtab can show pacing/timer internals that would otherwise
    -- look like a stall. Not reached on every early-return path above, same
    -- as the state-snapshot debug log below.
    do
        set(vn_writer_pre_timer, math.max(writer.pre_timer or 0, 0))
        set(vn_writer_settle_timer, math.max(writer.settle_timer or 0, 0))
        set(vn_switch_interaction_timer, switch_interaction_timer)
        set(vn_power_recovery_timer, power_recovery_timer)
        set(vn_plan_refresh_timer, math.max(0, plan_refresh_timer))
        set(vn_landing_timer, math.max(0, landing_timer))

        local active_leg_index = get(vn_active_leg_index)
        local leg = active_leg_index > 0 and (VN.directto.leg or plan_leg(active_leg_index)) or nil
        local metrics = leg and leg_geometry_metrics(leg, get(latitude), get(longitude)) or nil
        set(vn_leg_cross_km, metrics and metrics.cross_km or 0)
        set(vn_leg_along_km, metrics and metrics.along_km or 0)
        set(vn_leg_distance_km, metrics and metrics.distance_km or 0)

        local pacing = (writer.active and (((writer.pre_timer or 0) > 0) or writer.settle_timer > 0))
            or switch_interaction_timer > 0
            or VN.wind.pause > 0
            or (VN.correction.busy() and VN.correction.timer < 2)
        set(vn_pacing_active, (get(vn_armed) == 1 and pacing) and 1 or 0)
    end

    log_debug(t("vn.log.debug.state_snapshot", {
        state = get(vn_state),
        armed = get(vn_armed),
        active_leg = get(vn_active_leg_index),
        prefilled = get(vn_prefilled_leg_index),
        active_set = normalized_active_set(),
        writer = writer.active and 1 or 0,
    }))
end

function onModuleDone()
    VN.correction.stop("module shutdown")
    VN.directto.stop("module shutdown")
    VN.wind.stop()
    stop_writer()
end
