-- editor_tab_virtual_navigator.lua: rich Virtual Navigator dashboard client

defineProperty("contentHeight", 320)
defineProperty("headerHeight", 60)
defineProperty("frame_time", globalPropertyf("tu154b2/custom/time/frame_time"))
defineProperty("cfg_vn_arm_mode", globalPropertyi("tu154b2/custom/config/vn_arm_mode"))
defineProperty("vn_action_log_text", globalPropertys("tu154b2/custom/nvu/vn/action_log"))

defineProperty("vn_armed", globalPropertyi("tu154b2/custom/nvu/vn/armed"))
defineProperty("vn_state", globalPropertyi("tu154b2/custom/nvu/vn/state"))
defineProperty("vn_active_leg_index", globalPropertyi("tu154b2/custom/nvu/vn/active_leg_index"))
defineProperty("vn_prefilled_leg_index", globalPropertyi("tu154b2/custom/nvu/vn/prefilled_leg_index"))
defineProperty("vn_selected_leg_index", globalPropertyi("tu154b2/custom/nvu/vn/selected_leg_index"))
defineProperty("vn_target_set", globalPropertyi("tu154b2/custom/nvu/vn/target_set"))
defineProperty("vn_status_code", globalPropertys("tu154b2/custom/nvu/vn/status_code"))
defineProperty("vn_reason_code", globalPropertys("tu154b2/custom/nvu/vn/reason_code"))
defineProperty("vn_status_text", globalPropertys("tu154b2/custom/nvu/vn/status_text"))
defineProperty("vn_pause_reason", globalPropertys("tu154b2/custom/nvu/vn/pause_reason"))
defineProperty("vn_last_error", globalPropertys("tu154b2/custom/nvu/vn/last_error"))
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
defineProperty("vn_reference_mode", globalPropertyi("tu154b2/custom/nvu/vn/reference_mode"))
defineProperty("vn_fork_target", globalPropertyf("tu154b2/custom/nvu/vn/fork_target"))
defineProperty("vn_fork_descent_timer", globalPropertyf("tu154b2/custom/nvu/vn/fork_descent_timer"))
defineProperty("vn_fork_phase", globalPropertys("tu154b2/custom/nvu/vn/fork_phase"))
defineProperty("diss_mode_ind", globalPropertyi("tu154b2/custom/nvu/diss_mode"))
defineProperty("nvu_active", globalPropertyi("tu154b2/custom/nvu/nvu_active"))

-- Diagnostics tab + Detail panel additions: already published by virtual_navigator.lua,
-- just need to be read here too.
defineProperty("diss_groundspeed", globalPropertyf("tu154b2/custom/nvu/diss_groundspeed"))
defineProperty("true_heading", globalPropertyf("sim/flightmodel/position/psi"))
defineProperty("roll_deg", globalPropertyf("sim/flightmodel/position/phi"))
defineProperty("rsbn_distance", globalPropertyf("tu154b2/custom/rsbn/distance"))
defineProperty("rsbn_azimuth", globalPropertyf("tu154b2/custom/rsbn/azimuth"))
defineProperty("rsbn_rec", globalPropertyi("tu154b2/custom/failures/rsbn_rec"))
defineProperty("map_angle", globalPropertyf("tu154b2/custom/gauges/console/map_angle"))
defineProperty("course_gpk", globalPropertyf("tu154b2/custom/tks/course_gpk"))
defineProperty("diss_wind_course", globalPropertyf("tu154b2/custom/nvu/diss_wind_course"))
defineProperty("diss_wind_spd", globalPropertyf("tu154b2/custom/nvu/diss_wind_spd"))
defineProperty("ambient_wind_dir", globalPropertyf("sim/weather/aircraft/wind_now_direction_degt"))
defineProperty("ambient_wind_spd", globalPropertyf("sim/weather/aircraft/wind_now_speed_msc"))
defineProperty("current_S1", globalPropertyf("tu154b2/custom/nvu/current_S1"))
defineProperty("current_Z1", globalPropertyf("tu154b2/custom/nvu/current_Z1"))
defineProperty("current_S2", globalPropertyf("tu154b2/custom/nvu/current_S2"))
defineProperty("current_Z2", globalPropertyf("tu154b2/custom/nvu/current_Z2"))
defineProperty("next_S1", globalPropertyf("tu154b2/custom/nvu/next_S1"))
defineProperty("next_Z1", globalPropertyf("tu154b2/custom/nvu/next_Z1"))
defineProperty("next_S2", globalPropertyf("tu154b2/custom/nvu/next_S2"))
defineProperty("next_Z2", globalPropertyf("tu154b2/custom/nvu/next_Z2"))
defineProperty("zpu1", globalPropertyf("tu154b2/custom/nvu/zpu1"))
defineProperty("zpu2", globalPropertyf("tu154b2/custom/nvu/zpu2"))
defineProperty("on_ground", globalPropertyi("sim/flightmodel/failures/onground_all"))
defineProperty("nvu_calc_set", globalPropertyi("tu154b2/custom/switchers/ovhd/nvu_calc_set"))
defineProperty("nvu_calc_on", globalPropertyi("tu154b2/custom/switchers/console/nvu_calc_on"))
defineProperty("nvu_corr_on", globalPropertyi("tu154b2/custom/switchers/console/nvu_corr_on"))

-- Diagnostics tab: backend internals published for troubleshooting visibility
-- (see main_panel/nvu/vn/*.lua for the source state these mirror).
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

-- Verdana is the most legible Cyrillic-capable UI face bundled with the
-- aircraft. Keep it local so the rest of the editor can retain its own font.
local avia_font = sasl.gl.loadFont("Verdana.ttf")

local MARGIN = 16
local GUTTER = 16
local PANEL_GAP = 12
local TITLE_Y = 37
local SUBTAB_BAR_HEIGHT = 30
local SUBTAB_GAP = 10
local SUBTAB_BUTTON_W = 150
local SUBTAB_BUTTON_GAP = 8
local LEFT_COLUMN_MIN = 360
local LEFT_COLUMN_MAX = 480
local LEFT_COLUMN_RATIO = 0.30
local CONTROL_HEIGHT = 148
local OVERVIEW_HEIGHT = 310
local DETAIL_HEIGHT = 210
local PANEL_TITLE_HEIGHT = 34
local ROUTE_ROW_HEIGHT = 54
local ROUTE_ROW_GAP = 6
local ROUTE_STEP = ROUTE_ROW_HEIGHT + ROUTE_ROW_GAP
local ROUTE_SCROLLBAR_WIDTH = 10
local LOG_ROW_HEIGHT = 14
local LOG_TEXT_SIZE = 11
local LOG_SCROLLBAR_WIDTH = 8
local AUTOFOCUS_HOLD_TIME = 5.0

local vn_active_subtab = "overview"
local route_scroll_offset = 0
local route_scroll_hold = 0
local log_scroll_offset = 0
local hovered_button = nil
local hovered_leg = nil
local scrollbar_drag = false
local scrollbar_drag_start_y = 0
local scrollbar_drag_start_offset = 0
local log_scrollbar_drag = false
local log_scrollbar_drag_start_y = 0
local log_scrollbar_drag_start_offset = 0

local function theme_color(path, fallback)
    if type(getColor) == "function" then
        local color = getColor(path)
        if color then
            return color
        end
    end
    return fallback
end

local function with_alpha(color, alpha)
    color = color or { 1, 1, 1, 1 }
    return { color[1], color[2], color[3], alpha ~= nil and alpha or color[4] or 1 }
end

local function mix_color(a, b, amount)
    amount = math.max(0, math.min(1, amount or 0))
    a = a or { 0, 0, 0, 1 }
    b = b or { 1, 1, 1, 1 }
    return {
        (a[1] or 0) + ((b[1] or 0) - (a[1] or 0)) * amount,
        (a[2] or 0) + ((b[2] or 0) - (a[2] or 0)) * amount,
        (a[3] or 0) + ((b[3] or 0) - (a[3] or 0)) * amount,
        (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * amount,
    }
end

local function palette()
    local accent = theme_color("state.accent", { 0.173, 0.490, 0.710, 1 })
    local success = theme_color("state.success", { 0.184, 0.639, 0.420, 1 })
    local warning = theme_color("state.warning", { 0.831, 0.627, 0.090, 1 })
    local critical = theme_color("state.critical", { 0.753, 0.224, 0.169, 1 })
    local panel = theme_color("base.panel", { 0.071, 0.102, 0.133, 1 })
    local inner = theme_color("base.panelInner", { 0.059, 0.082, 0.110, 1 })
    local elevated = theme_color("base.panelElevated", { 0.102, 0.137, 0.188, 1 })
    local line = theme_color("line.primary", { 0.184, 0.227, 0.275, 1 })
    local subtle = theme_color("line.subtle", { 0.122, 0.153, 0.200, 1 })
    local text = theme_color("textPalette.primary", { 0.902, 0.922, 0.945, 1 })
    local label = theme_color("textPalette.secondary", { 0.655, 0.690, 0.741, 1 })
    local muted = theme_color("textPalette.muted", { 0.435, 0.478, 0.529, 1 })
    local amber = theme_color("state.amber", { 0.882, 0.545, 0.102, 1 })

    return {
        bg = theme_color("base.bg", { 0.039, 0.059, 0.078, 1 }),
        panel = panel,
        panel_alt = inner,
        panel_elevated = elevated,
        panel_border = line,
        panel_header = mix_color(elevated, inner, 0.42),
        panel_text = text,
        label_text = label,
        muted_text = muted,
        warning_text = warning,
        error_text = critical,
        route_connector = subtle,
        route_queue = elevated,
        route_queue_border = line,
        route_completed = mix_color(inner, success, 0.18),
        route_completed_border = success,
        route_active = mix_color(inner, accent, 0.24),
        route_active_border = accent,
        route_prefilled = mix_color(inner, amber, 0.22),
        route_prefilled_border = amber,
        route_selected = mix_color(text, accent, 0.18),
        route_waiting = mix_color(inner, amber, 0.20),
        route_waiting_border = amber,
        route_fault = mix_color(inner, critical, 0.24),
        route_fault_border = critical,
        button_border = line,
        button_text = text,
        badge_text = text,
        badge_dark_text = theme_color("base.bg", { 0.039, 0.059, 0.078, 1 }),
        focus = accent,
        success = success,
        accent = accent,
        warning = warning,
        critical = critical,
        amber = amber,
    }
end

local function isVisible()
    return activeTab == "vn"
end

local function runCommand(name)
    local cmd = sasl.findCommand("tu154b2/custom/nvu/vn/" .. name)
    if cmd then
        sasl.commandOnce(cmd)
    end
end

local function rectContains(rect, x, y)
    return x >= rect.x and x <= rect.x + rect.w and y >= rect.y and y <= rect.y + rect.h
end

local function clamp(value, min_value, max_value)
    if value < min_value then
        return min_value
    end
    if value > max_value then
        return max_value
    end
    return value
end

local function planCount()
    if not nvu_navplan or type(nvu_navplan.Legs) ~= "table" then
        return 0
    end
    return #nvu_navplan.Legs
end

local function planLeg(index)
    if not nvu_navplan or type(nvu_navplan.Legs) ~= "table" then
        return nil
    end
    return nvu_navplan.Legs[index]
end

local function actionLog()
    local blob = tostring(get(vn_action_log_text) or "")
    local filtered = {}
    for entry in string.gmatch(blob, "[^\n]+") do
        if entry ~= "" then
            filtered[#filtered + 1] = entry
        end
    end
    return filtered
end

local function activeSet()
    if get(nvu_active) == 2 then
        return 2
    end
    return 1
end

local function inactiveSet()
    return activeSet() == 2 and 1 or 2
end

local function armModeKey()
    local arm_mode = get(cfg_vn_arm_mode)
    if arm_mode == 1 then
        return "vn.arm_mode.first_leg"
    elseif arm_mode == 2 then
        return "vn.arm_mode.active_set"
    elseif arm_mode == 3 then
        return "vn.arm_mode.nearest_leg"
    end
    return "vn.arm_mode.selected_leg"
end

local function panelRecoveryAvailable()
    if get(vn_write_in_progress) == 1 or planCount() <= 0 then
        return false
    end

    local state = get(vn_state)
    if state ~= 4 and state ~= 6 then
        return false
    end

    if get(vn_manual_override_detected) == 1 or get(vn_possible_drift_warning) == 1 then
        return true
    end

    local reason_code = tostring(get(vn_reason_code) or "")
    return reason_code == "vn.reason.active_set_changed_sync" or
        reason_code == "vn.reason.active_set_changed_before_takeoff" or
        reason_code == "vn.reason.plan_panel_mismatch"
end

local function stateKey()
    local state = get(vn_state)
    if state == 1 then
        return "vn.state.waiting"
    elseif state == 2 then
        return "vn.state.syncing"
    elseif state == 3 then
        return "vn.state.tracking"
    elseif state == 4 then
        return "vn.state.paused"
    elseif state == 5 then
        return "vn.state.complete"
    elseif state == 6 then
        return "vn.state.fault"
    elseif state == 7 then
        return "vn.state.awaiting_takeoff"
    end
    return "vn.state.idle"
end

local function statePalette()
    local p = palette()
    local state = get(vn_state)
    if state == 2 then
        return { bg = mix_color(p.panel_alt, p.accent, 0.30), border = p.accent, text = p.badge_text }
    elseif state == 3 then
        return { bg = mix_color(p.panel_alt, p.success, 0.30), border = p.success, text = p.badge_text }
    elseif state == 4 then
        return { bg = mix_color(p.panel_alt, p.warning, 0.28), border = p.warning, text = p.badge_text }
    elseif state == 5 then
        return { bg = mix_color(p.panel_alt, p.panel_text, 0.12), border = p.panel_text, text = p.badge_text }
    elseif state == 6 then
        return { bg = mix_color(p.panel_alt, p.critical, 0.28), border = p.critical, text = p.badge_text }
    elseif state == 7 then
        return { bg = mix_color(p.panel_alt, p.amber, 0.28), border = p.amber, text = p.badge_text }
    elseif state == 1 then
        return { bg = mix_color(p.panel_alt, p.amber, 0.24), border = p.amber, text = p.badge_text }
    end
    return { bg = p.panel_elevated, border = p.panel_border, text = p.badge_text }
end

local function writeBadgePalette(active)
    local p = palette()
    if active then
        return { bg = mix_color(p.panel_alt, p.accent, 0.30), border = p.accent, text = p.badge_text }
    end
    return { bg = p.panel_alt, border = p.panel_border, text = p.muted_text }
end

local function manualBadgePalette(active)
    local p = palette()
    if active then
        return { bg = mix_color(p.panel_alt, p.amber, 0.28), border = p.amber, text = p.badge_text }
    end
    return { bg = p.panel_alt, border = p.panel_border, text = p.muted_text }
end

local function deadReckoningBadgePalette(active)
    local p = palette()
    if active then
        return { bg = mix_color(p.panel_alt, p.success, 0.30), border = p.success, text = p.badge_text }
    end
    return { bg = mix_color(p.panel_alt, p.warning, 0.22), border = p.warning, text = p.badge_text }
end

local function driftBadgePalette(active)
    local p = palette()
    if active then
        return { bg = mix_color(p.panel_alt, p.critical, 0.28), border = p.critical, text = p.badge_text }
    end
    return {
        bg = mix_color(p.panel_alt, p.success, 0.12),
        border = mix_color(p.panel_border, p.success, 0.50),
        text = p.muted_text
    }
end

local function badgePaletteForRole(role)
    local p = palette()
    if role == "active" then
        return { bg = p.accent, border = mix_color(p.accent, p.panel_text, 0.24), text = p.badge_dark_text }
    elseif role == "prefilled" then
        return { bg = p.warning, border = mix_color(p.warning, p.panel_text, 0.24), text = p.badge_dark_text }
    elseif role == "completed" then
        return { bg = p.success, border = mix_color(p.success, p.panel_text, 0.24), text = p.badge_dark_text }
    elseif role == "selected" then
        return { bg = mix_color(p.panel_text, p.accent, 0.20), border = p.panel_text, text = p.badge_dark_text }
    end
    return { bg = p.panel_elevated, border = p.panel_border, text = p.badge_text }
end

local function roleLabel(role)
    if role == "completed" then
        return t("vn.route.completed")
    elseif role == "active" then
        return t("vn.route.active")
    elseif role == "prefilled" then
        return t("vn.route.prefilled")
    elseif role == "selected" then
        return t("vn.route.selected")
    end
    return t("vn.route.queued")
end

local function legRole(index)
    local active_leg = get(vn_active_leg_index)
    local prefilled_leg = get(vn_prefilled_leg_index)
    local selected_leg = get(vn_selected_leg_index)
    if active_leg > 0 and index < active_leg then
        return "completed"
    end
    if index == active_leg and active_leg > 0 then
        return "active"
    end
    if index == prefilled_leg and prefilled_leg > 0 then
        return "prefilled"
    end
    if index == selected_leg and selected_leg > 0 then
        return "selected"
    end
    return "queued"
end

local function legSet(index)
    local active_leg = get(vn_active_leg_index)
    local prefilled_leg = get(vn_prefilled_leg_index)
    if index == active_leg and active_leg > 0 then
        return activeSet()
    end
    if index == prefilled_leg and prefilled_leg > 0 then
        return inactiveSet()
    end
    return nil
end

local function rowPalette(index)
    local p = palette()
    local state = get(vn_state)
    local role = legRole(index)
    local selected = index == get(vn_selected_leg_index)

    local bg = p.route_queue
    local border = p.route_queue_border
    if role == "completed" then
        bg = p.route_completed
        border = p.route_completed_border
    elseif role == "active" then
        bg = p.route_active
        border = p.route_active_border
    elseif role == "prefilled" then
        bg = p.route_prefilled
        border = p.route_prefilled_border
    end

    if state == 1 then
        bg = p.route_waiting
        border = p.route_waiting_border
    elseif state == 4 or state == 6 then
        bg = p.route_fault
        border = p.route_fault_border
    end

    if selected then
        border = p.route_selected
    end

    return bg, border
end

local function focusIndex()
    local prefilled_leg = get(vn_prefilled_leg_index)
    local active_leg = get(vn_active_leg_index)
    local selected_leg = get(vn_selected_leg_index)
    if prefilled_leg > 0 then
        return prefilled_leg
    end
    if active_leg > 0 then
        return active_leg
    end
    if selected_leg > 0 then
        return selected_leg
    end
    return 1
end

local function formatLegSummary(index)
    local leg = planLeg(index)
    if not leg then
        return t("vn.summary.none")
    end
    return string.format(
        "%d. %s | S %.1f | DTK %.1f",
        index,
        tostring(leg.NAME or ("LEG " .. tostring(index))),
        tonumber(leg.S) or 0,
        tonumber(leg.DTK) or 0
    )
end

local function detailLegIndex()
    local selected = get(vn_selected_leg_index)
    if selected > 0 and planLeg(selected) then
        return selected
    end
    local active_leg = get(vn_active_leg_index)
    if active_leg > 0 and planLeg(active_leg) then
        return active_leg
    end
    return 0
end

local function getLayout()
    local pos = get(position)
    local width = pos[3]
    local height = pos[4]
    local subtab_y = height - 64 - SUBTAB_BAR_HEIGHT
    local body_top = subtab_y - SUBTAB_GAP
    local body_bottom = MARGIN
    local left_w = clamp(math.floor(width * LEFT_COLUMN_RATIO), LEFT_COLUMN_MIN, LEFT_COLUMN_MAX)
    local right_x = MARGIN + left_w + GUTTER
    local right_w = width - right_x - MARGIN

    local controls_y = body_top - CONTROL_HEIGHT
    local overview_y = controls_y - PANEL_GAP - OVERVIEW_HEIGHT
    local alerts_y = body_bottom
    local alerts_h = math.max(132, overview_y - PANEL_GAP - alerts_y)

    local bottom_y = body_bottom
    local bottom_h = DETAIL_HEIGHT
    local route_y = bottom_y + bottom_h + PANEL_GAP
    local route_h = math.max(168, body_top - route_y)
    local bottom_available = right_w - PANEL_GAP
    local detail_w = clamp(math.floor(bottom_available * 0.48), 280, math.max(280, bottom_available - 260))
    local log_x = right_x + detail_w + PANEL_GAP
    local log_w = right_w - detail_w - PANEL_GAP

    return {
        width = width,
        height = height,
        title_y = height - TITLE_Y,
        subtab_bar = { x = MARGIN, y = subtab_y, w = width - MARGIN * 2, h = SUBTAB_BAR_HEIGHT },
        left = {
            x = MARGIN,
            w = left_w,
            controls = { x = MARGIN, y = controls_y, w = left_w, h = CONTROL_HEIGHT },
            overview = { x = MARGIN, y = overview_y, w = left_w, h = OVERVIEW_HEIGHT },
            alerts = { x = MARGIN, y = alerts_y, w = left_w, h = alerts_h },
        },
        right = {
            x = right_x,
            w = right_w,
            route = { x = right_x, y = route_y, w = right_w, h = route_h },
            detail = { x = right_x, y = bottom_y, w = detail_w, h = bottom_h },
            log = { x = log_x, y = bottom_y, w = log_w, h = bottom_h },
        },
    }
end

local function routeMetrics(layout)
    local route = layout.right.route
    local clip_x = route.x + 16
    local clip_w = route.w - 42
    local legend_y = route.y + route.h - PANEL_TITLE_HEIGHT - 30
    local clip_y = route.y + 16
    local clip_top = legend_y - 14
    local clip_h = math.max(60, clip_top - clip_y)
    return {
        clip = {
            x = clip_x,
            y = clip_y,
            w = clip_w,
            h = clip_h,
        },
        legend_y = legend_y,
        scrollbar = {
            x = route.x + route.w - 18,
            y = clip_y,
            w = ROUTE_SCROLLBAR_WIDTH,
            h = clip_h,
        },
    }
end

local function visibleRouteCount(layout)
    local metrics = routeMetrics(layout)
    return math.max(1, math.floor((metrics.clip.h + ROUTE_ROW_GAP) / ROUTE_STEP))
end

local function maxRouteOffset(layout)
    return math.max(0, planCount() - visibleRouteCount(layout))
end

local function syncRouteOffset(layout)
    route_scroll_offset = clamp(route_scroll_offset, 0, maxRouteOffset(layout))
end

local function setRouteOffset(offset, layout)
    route_scroll_offset = clamp(offset, 0, maxRouteOffset(layout))
end

local function routeThumb(layout)
    local metrics = routeMetrics(layout)
    local max_offset = maxRouteOffset(layout)
    local visible = visibleRouteCount(layout)
    local total = math.max(visible, planCount())
    if total <= visible then
        return nil
    end

    local thumb_h = math.max(32, math.floor(metrics.scrollbar.h * (visible / total)))
    local travel = math.max(0, metrics.scrollbar.h - thumb_h)
    local thumb_y = metrics.scrollbar.y + travel
    if max_offset > 0 then
        thumb_y = thumb_y - math.floor((route_scroll_offset / max_offset) * travel)
    end
    return {
        x = metrics.scrollbar.x,
        y = thumb_y,
        w = metrics.scrollbar.w,
        h = thumb_h,
        travel = travel,
        track_y = metrics.scrollbar.y,
        track_h = metrics.scrollbar.h,
    }
end

local function logMetrics(layout)
    local panel = layout.right.log
    local clip_x = panel.x + 12
    local clip_y = panel.y + 12
    local clip_w = panel.w - 32
    local clip_h = math.max(40, panel.h - PANEL_TITLE_HEIGHT - 24)
    return {
        clip = {
            x = clip_x,
            y = clip_y,
            w = clip_w,
            h = clip_h,
        },
        scrollbar = {
            x = panel.x + panel.w - 14,
            y = clip_y,
            w = LOG_SCROLLBAR_WIDTH,
            h = clip_h,
        },
    }
end

local function visibleLogCount(layout)
    local metrics = logMetrics(layout)
    return math.max(1, math.floor(metrics.clip.h / LOG_ROW_HEIGHT))
end

local function maxLogOffset(layout)
    return math.max(0, #actionLog() - visibleLogCount(layout))
end

local function syncLogOffset(layout)
    log_scroll_offset = clamp(log_scroll_offset, 0, maxLogOffset(layout))
end

local function setLogOffset(offset, layout)
    log_scroll_offset = clamp(offset, 0, maxLogOffset(layout))
end

local function logThumb(layout)
    local metrics = logMetrics(layout)
    local max_offset = maxLogOffset(layout)
    local visible = visibleLogCount(layout)
    local total = math.max(visible, #actionLog())
    if total <= visible then
        return nil
    end

    local thumb_h = math.max(28, math.floor(metrics.scrollbar.h * (visible / total)))
    local travel = math.max(0, metrics.scrollbar.h - thumb_h)
    local thumb_y = metrics.scrollbar.y + travel
    if max_offset > 0 then
        thumb_y = thumb_y - math.floor((log_scroll_offset / max_offset) * travel)
    end
    return {
        x = metrics.scrollbar.x,
        y = thumb_y,
        w = metrics.scrollbar.w,
        h = thumb_h,
        travel = travel,
        track_y = metrics.scrollbar.y,
        track_h = metrics.scrollbar.h,
    }
end

local function wrapText(text, max_width, font_size, max_lines)
    local wrapped = {}
    local content = tostring(text or "")
    if content == "" then
        return wrapped
    end

    for raw_line in string.gmatch(content, "[^\n]+") do
        local current = ""
        for word in string.gmatch(raw_line, "%S+") do
            local candidate = current == "" and word or (current .. " " .. word)
            local candidate_w = sasl.gl.measureText(avia_font, candidate, font_size, false, false)
            if current ~= "" and candidate_w > max_width then
                wrapped[#wrapped + 1] = current
                current = word
            else
                current = candidate
            end
        end
        if current ~= "" then
            wrapped[#wrapped + 1] = current
        end
        if raw_line == "" then
            wrapped[#wrapped + 1] = ""
        end
        if max_lines and #wrapped >= max_lines then
            break
        end
    end

    if max_lines and #wrapped > max_lines then
        while #wrapped > max_lines do
            wrapped[#wrapped] = nil
        end
    end

    return wrapped
end

local function fitText(text, max_width, font_size)
    local content = tostring(text or "")
    if content == "" or max_width <= 0 then
        return ""
    end

    if sasl.gl.measureText(avia_font, content, font_size, false, false) <= max_width then
        return content
    end

    local ellipsis = "..."
    local ellipsis_w = sasl.gl.measureText(avia_font, ellipsis, font_size, false, false)
    if ellipsis_w >= max_width then
        return ""
    end

    for i = #content, 1, -1 do
        local candidate = string.sub(content, 1, i) .. ellipsis
        if sasl.gl.measureText(avia_font, candidate, font_size, false, false) <= max_width then
            return candidate
        end
    end

    return ""
end

-- Open section: CAPS title row with a hairline (shared EFB page style). The
-- surface argument is accepted for call-site compatibility but not filled.
local PANEL_INSET = 16

local function drawPanel(rect, title, surface)
    gui_efbSectionHeader(rect.x + PANEL_INSET, rect.y, rect.w - PANEL_INSET * 2, rect.h, title, nil,
        PANEL_TITLE_HEIGHT)
end

-- State annunciator: outline and label in the state colour, no tinted fill.
local function drawBadge(x, y, text, palette, padding_x)
    local text_width = sasl.gl.measureText(avia_font, text, 11, false, false)
    local badge_w = text_width + (padding_x or 22)
    sasl.gl.drawFrame(x, y, badge_w, 22, palette.border)
    sasl.gl.drawText(avia_font, x + badge_w / 2, y + 6, text, 11, true, false, TEXT_ALIGN_CENTER,
        mix_color(palette.border, { 1, 1, 1, 1 }, 0.25))
    return badge_w
end

local function badgeWidth(text, padding_x)
    return sasl.gl.measureText(avia_font, text, 11, false, false) + (padding_x or 22)
end

local function drawBadgeFlow(x, y, max_w, items, gap)
    local spacing = gap or 8
    local cursor_x = x
    local cursor_y = y

    for _, item in ipairs(items) do
        local width = badgeWidth(item.text, item.padding_x)
        if cursor_x > x and cursor_x + width > x + max_w then
            cursor_x = x
            cursor_y = cursor_y - (22 + spacing)
        end

        cursor_x = cursor_x + drawBadge(cursor_x, cursor_y, item.text, item.palette, item.padding_x) + spacing
    end

    return cursor_y
end

local function drawButton(rect, label, bg, id, enabled)
    local p = palette()
    local hovered = enabled and hovered_button == id
    local fill = enabled and (hovered and mix_color(bg, p.panel_text, 0.10) or bg) or mix_color(bg, p.panel_alt, 0.45)
    sasl.gl.drawRectangle(rect.x, rect.y, rect.w, rect.h, fill)
    sasl.gl.drawFrame(rect.x, rect.y, rect.w, rect.h, mix_color(p.button_border, bg, 0.26))
    if hovered then
        sasl.gl.drawFrame(rect.x + 1, rect.y + 1, rect.w - 2, rect.h - 2, with_alpha(p.focus, 0.46))
    end
    sasl.gl.drawText(avia_font, rect.x + rect.w / 2, rect.y + (rect.h / 2) - 6, label, 12, true, false,
        TEXT_ALIGN_CENTER, enabled and p.button_text or p.muted_text)
end

local function subtabRects(layout)
    local bar = layout.subtab_bar
    return {
        {
            id = "subtab_overview",
            subtab = "overview",
            label = string.upper(t("vn.subtab.overview")),
            rect = { x = bar.x, y = bar.y, w = SUBTAB_BUTTON_W, h = bar.h },
        },
        {
            id = "subtab_diagnostics",
            subtab = "diagnostics",
            label = string.upper(t("vn.subtab.diagnostics")),
            rect = { x = bar.x + SUBTAB_BUTTON_W + SUBTAB_BUTTON_GAP, y = bar.y, w = SUBTAB_BUTTON_W, h = bar.h },
        },
    }
end

local function drawSubtabBar(layout)
    local p = palette()
    for _, item in ipairs(subtabRects(layout)) do
        local active = vn_active_subtab == item.subtab
        local hovered = not active and hovered_button == item.id
        if hovered then
            sasl.gl.drawRectangle(item.rect.x, item.rect.y, item.rect.w, item.rect.h, with_alpha(p.panel_elevated, 0.70))
        end
        if active then
            sasl.gl.drawRectangle(item.rect.x, item.rect.y, item.rect.w, 2, p.amber)
        end
        sasl.gl.drawText(avia_font, item.rect.x + item.rect.w / 2, item.rect.y + (item.rect.h / 2) - 6, item.label, 12,
            true, false, TEXT_ALIGN_CENTER, active and p.panel_text or p.label_text)
    end
end

local function statusLines()
    local p = palette()
    local lines = {}
    local status_code = tostring(get(vn_status_code) or "")
    local reason_code = tostring(get(vn_reason_code) or "")
    local status_text = status_code ~= "" and t(status_code) or ""
    local reason_text = reason_code ~= "" and t(reason_code) or ""
    local pause_reason = tostring(get(vn_pause_reason) or "")
    local last_error = tostring(get(vn_last_error) or "")

    if get(vn_dead_reckoning_on) ~= 1 then
        lines[#lines + 1] = { title = t("vn.label.dead_reckoning"), value = t("vn.warning.dead_reckoning_off"), color = p
        .warning_text }
    end
    if get(vn_possible_drift_warning) == 1 then
        lines[#lines + 1] = {
            title = t("vn.label.possible_drift"),
            value = string.format("%s (%.1f km)", t("vn.warning.possible_drift"), get(vn_drift_estimate_km)),
            color = p.error_text
        }
    end
    if status_text ~= "" then
        lines[#lines + 1] = { title = t("vn.label.status"), value = status_text, color = p.panel_text }
    end
    if reason_text == "" then
        if pause_reason ~= "" then
            reason_text = pause_reason
        elseif last_error ~= "" then
            reason_text = last_error
        end
    end
    if reason_text ~= "" then
        lines[#lines + 1] = {
            title = t("vn.label.reason"),
            value = reason_text,
            color = get(vn_state) == 6 and p.error_text or p.warning_text
        }
    end
    return lines
end

local function buttonRects(layout)
    local p = palette()
    local controls = layout.left.controls
    local inset = 14
    local x = controls.x + inset
    local secondary_row_y = controls.y + 28
    local secondary_h = 36
    local primary_row_y = secondary_row_y + secondary_h + 6
    local primary_h = 44
    local secondary_gap = 8
    local secondary_w = math.floor((controls.w - (inset * 2) - (secondary_gap * 3)) / 4)
    local primary_w = controls.w - (inset * 2)
    local armed = get(vn_armed) == 1
    local paused = get(vn_state) == 4
    local writing = get(vn_write_in_progress) == 1
    local recovery_available = panelRecoveryAvailable()

    local secondary_action = "resync"
    local secondary_label = t("vn.btn.resync")
    local secondary_color = mix_color(p.panel_alt, p.accent, 0.32)
    local secondary_enabled = armed and not writing

    local tertiary_action = paused and "resume" or "pause"
    local tertiary_label = paused and t("vn.btn.resume") or t("vn.btn.pause")
    local tertiary_color = mix_color(p.panel_alt, p.warning, 0.28)
    local tertiary_enabled = armed and not writing

    if recovery_available then
        secondary_action = "recover_from_panel"
        secondary_label = t("vn.btn.recover")
        secondary_color = mix_color(p.panel_alt, p.success, 0.30)
        secondary_enabled = not writing

        tertiary_action = "resync"
        tertiary_label = t("vn.btn.resync")
        tertiary_color = mix_color(p.panel_alt, p.accent, 0.32)
        tertiary_enabled = not writing
    elseif not armed then
        secondary_enabled = false
        tertiary_enabled = false
    end

    return {
        {
            id = "arm",
            action = armed and "disarm" or "arm",
            label = armed and t("vn.btn.disarm") or t("vn.btn.arm"),
            rect = { x = x, y = primary_row_y, w = primary_w, h = primary_h },
            color = armed and mix_color(p.panel_alt, p.critical, 0.28) or mix_color(p.panel_alt, p.success, 0.30),
            enabled = true,
        },
        {
            id = "secondary",
            action = secondary_action,
            label = secondary_label,
            rect = { x = x, y = secondary_row_y, w = secondary_w, h = secondary_h },
            color = secondary_color,
            enabled = secondary_enabled,
        },
        {
            id = "tertiary",
            action = tertiary_action,
            label = tertiary_label,
            rect = { x = x + secondary_w + secondary_gap, y = secondary_row_y, w = secondary_w, h = secondary_h },
            color = tertiary_color,
            enabled = tertiary_enabled,
        },
        {
            id = "correct",
            action = "correct_now",
            label = t("vn.button.correct_now"),
            rect = { x = x + (secondary_w + secondary_gap) * 2, y = secondary_row_y, w = secondary_w, h = secondary_h },
            color = mix_color(p.panel_alt, p.amber, 0.30),
            enabled = armed and not writing and get(vn_correction_state) == 0,
        },
        {
            id = "direct_to",
            action = "direct_to",
            label = t("vn.button.direct_to"),
            rect = { x = x + (secondary_w + secondary_gap) * 3, y = secondary_row_y, w = secondary_w, h = secondary_h },
            color = mix_color(p.panel_alt, p.success, 0.30),
            enabled = armed and not writing and get(vn_state) == 3 and get(vn_directto_state) == 0
                and get(vn_selected_leg_index) > 0 and get(vn_selected_leg_index) >= get(vn_active_leg_index),
        },
    }
end

local function routeStripButtonRects(layout)
    local p = palette()
    local route = layout.right.route
    local inset = 14
    local small_w = 34
    local small_gap = 6
    local y = route.y + route.h - PANEL_TITLE_HEIGHT + 6
    local prev_x = route.x + route.w - inset - small_w * 2 - small_gap
    local next_x = route.x + route.w - inset - small_w
    local plan_available = planCount() > 0
    local writing = get(vn_write_in_progress) == 1

    return {
        {
            id = "prev",
            action = "select_prev_leg",
            label = "‹",
            rect = { x = prev_x, y = y, w = small_w, h = 22 },
            color = p.panel_elevated,
            enabled = plan_available and not writing,
        },
        {
            id = "next",
            action = "select_next_leg",
            label = "›",
            rect = { x = next_x, y = y, w = small_w, h = 22 },
            color = p.panel_elevated,
            enabled = plan_available and not writing,
        },
    }
end

local function routeRowRect(layout, visible_index)
    local metrics = routeMetrics(layout)
    return {
        x = metrics.clip.x + 6,
        y = metrics.clip.y + metrics.clip.h - ROUTE_ROW_HEIGHT - ((visible_index - 1) * ROUTE_STEP),
        w = metrics.clip.w - ROUTE_SCROLLBAR_WIDTH - 18,
        h = ROUTE_ROW_HEIGHT,
    }
end

local CORR_STATE_KEYS = {
    [0] = "vn.corr.state.idle", [1] = "vn.corr.state.select", [2] = "vn.corr.state.tune",
    [3] = "vn.corr.state.await_lock", [4] = "vn.corr.state.dial", [5] = "vn.corr.state.map_angle",
    [6] = "vn.corr.state.engage", [7] = "vn.corr.state.monitor", [8] = "vn.corr.state.disengage",
    [9] = "vn.corr.state.done", [10] = "vn.corr.state.aborted",
}

local DIRECTTO_STATE_KEYS = {
    [0] = "vn.directto.state.idle", [1] = "vn.directto.state.validate", [2] = "vn.directto.state.write",
    [3] = "vn.directto.state.done", [4] = "vn.directto.state.aborted",
}

local function drawOverview(layout)
    local p = palette()
    local overview = layout.left.overview
    drawPanel(overview, string.upper(t("vn.panel.overview")), p.panel)

    local state_palette = statePalette()
    local badge_x = overview.x + 18
    local badge_w = overview.w - 36
    -- Fixed badge band (2 rows) regardless of actual wrap count, so the
    -- pipeline line and field grid below never shift/overlap frame to frame.
    local badge_row1_y = overview.y + overview.h - PANEL_TITLE_HEIGHT - 30
    local badge_row2_y = badge_row1_y - 30
    local content_y = badge_row2_y - 30

    drawBadgeFlow(badge_x, badge_row1_y, badge_w, {
        { text = t(stateKey()),                                                                             palette = state_palette,                                             padding_x = 24 },
        { text = get(vn_write_in_progress) == 1 and t("vn.badge.write") or t("vn.badge.ready"),             palette = writeBadgePalette(get(vn_write_in_progress) == 1),         padding_x = 20 },
        { text = get(vn_manual_override_detected) == 1 and t("vn.badge.override") or t("vn.badge.nominal"), palette = manualBadgePalette(get(vn_manual_override_detected) == 1), padding_x = 20 },
    }, 8)

    local corr_text = t("vn.badge.corr", { state = t(CORR_STATE_KEYS[get(vn_correction_state)] or CORR_STATE_KEYS[0]) })
    local system_badges = {
        { text = get(vn_dead_reckoning_on) == 1 and t("vn.badge.dr_on") or t("vn.badge.dr_off"),      palette = deadReckoningBadgePalette(get(vn_dead_reckoning_on) == 1), padding_x = 20 },
        { text = get(vn_possible_drift_warning) == 1 and t("vn.badge.drift") or t("vn.badge.stable"), palette = driftBadgePalette(get(vn_possible_drift_warning) == 1),    padding_x = 20 },
        { text = corr_text, palette = state_palette, padding_x = 20 },
    }
    if get(vn_directto_state) ~= 0 then
        local directto_text = t("vn.badge.directto", {
            state = t(DIRECTTO_STATE_KEYS[get(vn_directto_state)] or DIRECTTO_STATE_KEYS[0]),
        })
        system_badges[#system_badges + 1] = { text = directto_text, palette = state_palette, padding_x = 20 }
    end
    if get(vn_pacing_active) == 1 then
        system_badges[#system_badges + 1] = { text = t("vn.badge.pacing"), palette = state_palette, padding_x = 20 }
    end
    drawBadgeFlow(badge_x, badge_row2_y, badge_w, system_badges, 8)

    if get(vn_wind_fallback_active) == 1 then
        drawBadgeFlow(badge_x, content_y, badge_w, {
            { text = t("vn.badge.wind"), palette = state_palette, padding_x = 20 },
        }, 8)
        content_y = content_y - 30
    end

    local completed = math.max(0, get(vn_active_leg_index) - 1)
    local pipeline_text = string.format("%s %d   |   %s %s   |   %s %s",
            t("vn.pipeline.completed"),
            completed,
            t("vn.pipeline.flying"),
            get(vn_active_leg_index) > 0 and tostring(get(vn_active_leg_index)) or "-",
            t("vn.pipeline.prefilled"),
            get(vn_prefilled_leg_index) > 0 and tostring(get(vn_prefilled_leg_index)) or "-"
        )
    sasl.gl.drawText(avia_font, overview.x + 18, content_y,
        fitText(pipeline_text, overview.w - 36, 11), 11, false, false, TEXT_ALIGN_LEFT, p.label_text)
    content_y = content_y - 22

    local lines = {
        { t("vn.label.arm_mode"),      t(armModeKey()) },
        { t("vn.label.recovery"),      panelRecoveryAvailable() and t("vn.value.available") or t("vn.value.unavailable") },
        { t("vn.label.active_set"),    tostring(activeSet()) },
        { t("vn.label.selected_leg"),  get(vn_selected_leg_index) > 0 and tostring(get(vn_selected_leg_index)) or "-" },
        { t("vn.label.active_leg"),    get(vn_active_leg_index) > 0 and tostring(get(vn_active_leg_index)) or "-" },
        { t("vn.label.prefilled_leg"), get(vn_prefilled_leg_index) > 0 and tostring(get(vn_prefilled_leg_index)) or "-" },
    }

    local grid_rows = math.ceil(#lines / 2)
    local divider_x = overview.x + math.floor(overview.w / 2)
    sasl.gl.drawRectangle(divider_x, content_y - (grid_rows * 34) + 8, 1, (grid_rows * 34), p.route_connector)

    local row_y = content_y - 12
    for i, item in ipairs(lines) do
        local column = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local x = overview.x + 18 + (column * math.floor((overview.w - 52) / 2))
        local y = row_y - (row * 34)
        sasl.gl.drawText(avia_font, x, y, item[1], 10, false, false, TEXT_ALIGN_LEFT, p.label_text)
        sasl.gl.drawText(avia_font, x, y - 16, fitText(item[2], math.floor((overview.w - 72) / 2), 13), 13, true, false,
            TEXT_ALIGN_LEFT, p.panel_text)
    end
end

local function drawActionLog(layout)
    local p = palette()
    local panel = layout.right.log
    drawPanel(panel, string.upper(t("vn.panel.log")), p.panel_alt)
    syncLogOffset(layout)

    local entries = actionLog()
    if #entries == 0 then
        sasl.gl.drawText(avia_font, panel.x + 16, panel.y + panel.h - PANEL_TITLE_HEIGHT - 26, t("vn.log.empty"), 12,
            false, false, TEXT_ALIGN_LEFT, p.muted_text)
        return
    end

    local metrics = logMetrics(layout)
    local visible = visibleLogCount(layout)
    local start_index = log_scroll_offset + 1
    local end_index = math.min(#entries, start_index + visible - 1)
    local top_y = metrics.clip.y + metrics.clip.h - LOG_TEXT_SIZE - 2

    sasl.gl.setClipArea(metrics.clip.x, metrics.clip.y, metrics.clip.w, metrics.clip.h)
    for visible_index = 1, (end_index - start_index + 1) do
        local index = start_index + visible_index - 1
        local entry = entries[index]
        local text_color = p.panel_text
        if string.sub(entry, 1, 5) == "[DBG]" then
            text_color = p.label_text
        end

        local row_y = top_y - ((visible_index - 1) * LOG_ROW_HEIGHT)
        sasl.gl.drawText(avia_font, metrics.clip.x, row_y, string.format("%02d", index), 10,
            false, false, TEXT_ALIGN_LEFT, p.muted_text)
        sasl.gl.drawText(avia_font, metrics.clip.x + 24, row_y, fitText(entry, metrics.clip.w - 30, LOG_TEXT_SIZE),
            LOG_TEXT_SIZE, false, false, TEXT_ALIGN_LEFT, text_color)
        sasl.gl.drawRectangle(metrics.clip.x, row_y - 3, metrics.clip.w, 1, p.route_connector)
    end
    sasl.gl.resetClipArea()

    local thumb = logThumb(layout)
    if thumb then
        sasl.gl.drawRectangle(thumb.x, thumb.track_y, thumb.w, thumb.track_h, p.panel_elevated)
        sasl.gl.drawRectangle(thumb.x + 1, thumb.y + 1, thumb.w - 2, thumb.h - 2,
            log_scrollbar_drag and mix_color(p.accent, p.panel_text, 0.22) or mix_color(p.panel_border, p.accent, 0.24))
    end
end

local function drawAlerts(layout)
    local p = palette()
    local panel = layout.left.alerts
    drawPanel(panel, string.upper(t("vn.panel.alerts")), p.panel_alt)

    local items = statusLines()
    if #items == 0 then
        local lines = wrapText(t("vn.route.hint"), panel.w - 24, 12, 4)
        for i, line in ipairs(lines) do
            sasl.gl.drawText(avia_font, panel.x + 12, panel.y + panel.h - PANEL_TITLE_HEIGHT - 26 - ((i - 1) * 16),
                line, 12, false, false, TEXT_ALIGN_LEFT, p.muted_text)
        end
        return
    end

    local cursor_y = panel.y + panel.h - PANEL_TITLE_HEIGHT - 22
    for _, item in ipairs(items) do
        sasl.gl.drawText(avia_font, panel.x + 12, cursor_y, string.upper(item.title), 11, false, false, TEXT_ALIGN_LEFT,
            p.label_text)
        cursor_y = cursor_y - 16
        local wrapped = wrapText(item.value, panel.w - 24, 12, 4)
        for _, line in ipairs(wrapped) do
            sasl.gl.drawText(avia_font, panel.x + 12, cursor_y, line, 12, false, false, TEXT_ALIGN_LEFT, item.color)
            cursor_y = cursor_y - 15
        end
        cursor_y = cursor_y - 10
        if cursor_y < panel.y + 12 then
            break
        end
    end
end

local function drawControls(layout)
    local p = palette()
    local controls = layout.left.controls
    drawPanel(controls, string.upper(t("vn.panel.controls")), p.panel)

    local subtitle = get(vn_armed) == 1 and t("vn.value.yes") or t("vn.value.no")
    sasl.gl.drawText(avia_font, controls.x + 16, controls.y + 10,
        fitText(t("vn.label.armed") .. ": " .. subtitle, controls.w - 32, 11),
        11, true, false, TEXT_ALIGN_LEFT, get(vn_armed) == 1 and p.success or p.label_text)

    for _, item in ipairs(buttonRects(layout)) do
        drawButton(item.rect, item.label, item.color, item.id, item.enabled)
    end
end

local function drawRouteStrip(layout)
    local p = palette()
    local route = layout.right.route
    drawPanel(route, string.upper(t("vn.panel.route")), p.panel)

    for _, item in ipairs(routeStripButtonRects(layout)) do
        drawButton(item.rect, item.label, item.color, item.id, item.enabled)
    end

    local count = planCount()
    local metrics = routeMetrics(layout)

    if count <= 0 then
        local lines = wrapText(t("vn.route.empty"), route.w - 60, 14, 3)
        local center_y = route.y + (route.h / 2) + 18
        for i, line in ipairs(lines) do
            sasl.gl.drawText(avia_font, route.x + route.w / 2, center_y - ((i - 1) * 18), line, 14, false, false,
                TEXT_ALIGN_CENTER, p.panel_text)
        end
        return
    end

    sasl.gl.setClipArea(metrics.clip.x, metrics.clip.y, metrics.clip.w, metrics.clip.h)
    local visible = visibleRouteCount(layout)
    local start_index = route_scroll_offset + 1
    local end_index = math.min(count, start_index + visible - 1)

    for visible_index = 1, (end_index - start_index + 1) do
        local leg_index = start_index + visible_index - 1
        local rect = routeRowRect(layout, visible_index)
        local leg = planLeg(leg_index)
        local bg, border = rowPalette(leg_index)
        local role = legRole(leg_index)
        local set_id = legSet(leg_index)

        -- Open list row: flat fill only when selected/hovered, hairline below,
        -- state shown by a lamp on the route timeline.
        if leg_index == get(vn_selected_leg_index) then
            sasl.gl.drawRectangle(rect.x, rect.y, rect.w, rect.h, p.panel_elevated)
        elseif hovered_leg == leg_index then
            sasl.gl.drawRectangle(rect.x, rect.y, rect.w, rect.h, with_alpha(p.panel_elevated, 0.55))
        end
        sasl.gl.drawRectangle(rect.x, rect.y - math.floor(ROUTE_ROW_GAP / 2), rect.w, 1, p.route_connector)

        local marker_x = rect.x + 12
        if leg_index < count then
            sasl.gl.drawLine(marker_x + 4, rect.y + rect.h / 2, marker_x + 4, rect.y - ROUTE_STEP + rect.h / 2,
                p.route_connector)
        end
        sasl.gl.drawCircle(marker_x + 4, rect.y + rect.h / 2, 5, true, border)

        local badge_y = rect.y + rect.h - 30
        local badge_right = rect.x + rect.w - 14
        local badge_gap = 8
        if set_id ~= nil then
            local set_label = "SET " .. tostring(set_id)
            local set_width = badgeWidth(set_label, 18)
            badge_right = badge_right - set_width
            local set_palette = set_id == 1
                and { bg = mix_color(p.panel_alt, p.accent, 0.30), border = p.accent, text = p.badge_text }
                or { bg = mix_color(p.panel_alt, p.amber, 0.28), border = p.amber, text = p.badge_text }
            drawBadge(badge_right, badge_y, set_label, set_palette, 18)
            badge_right = badge_right - badge_gap
        end

        local role_label = roleLabel(role)
        local role_width = badgeWidth(role_label, 18)
        badge_right = badge_right - role_width
        drawBadge(badge_right, badge_y, role_label, badgePaletteForRole(role), 18)

        local text_left = rect.x + 68
        local text_right = badge_right - 14
        local text_max_w = math.max(60, text_right - text_left)
        local name_text = fitText(tostring(leg and leg.NAME or ("LEG " .. tostring(leg_index))), text_max_w, 16)
        local metrics_text = fitText(
            string.format("S %.1f   |   DTK %.1f", tonumber(leg and leg.S) or 0, tonumber(leg and leg.DTK) or 0),
            text_max_w, 13)

        sasl.gl.drawText(avia_font, rect.x + 34, rect.y + rect.h - 20, tostring(leg_index), 12, true, false,
            TEXT_ALIGN_LEFT, p.label_text)
        sasl.gl.drawText(avia_font, text_left, rect.y + rect.h - 21, name_text, 16, true, false, TEXT_ALIGN_LEFT,
            p.panel_text)
        sasl.gl.drawText(avia_font, text_left, rect.y + 11, metrics_text, 12, false, false, TEXT_ALIGN_LEFT,
            p.label_text)

        if set_id ~= nil then
            badge_right = badge_right - badge_gap
        end
    end
    sasl.gl.resetClipArea()

    local thumb = routeThumb(layout)
    if thumb then
        sasl.gl.drawRectangle(thumb.x, thumb.track_y, thumb.w, thumb.track_h, p.panel_alt)
        sasl.gl.drawRectangle(thumb.x + 1, thumb.y + 1, thumb.w - 2, thumb.h - 2,
            scrollbar_drag and mix_color(p.accent, p.panel_text, 0.22) or mix_color(p.panel_border, p.accent, 0.24))
    end

    local legend_y = metrics.legend_y
    local legend_x = route.x + 16
    local legend_items = {
        { t("vn.route.completed"), badgePaletteForRole("completed") },
        { t("vn.route.active"),    badgePaletteForRole("active") },
        { t("vn.route.prefilled"), badgePaletteForRole("prefilled") },
        { t("vn.route.queued"),    badgePaletteForRole("queued") },
    }
    for _, item in ipairs(legend_items) do
        legend_x = legend_x + drawBadge(legend_x, legend_y, item[1], item[2], 16) + 8
    end
end

local function drawDetail(layout)
    local p = palette()
    local panel = layout.right.detail
    drawPanel(panel, string.upper(t("vn.panel.details")), p.panel_alt)

    local index = detailLegIndex()
    if index <= 0 then
        sasl.gl.drawText(avia_font, panel.x + 16, panel.y + panel.h - PANEL_TITLE_HEIGHT - 30, t("vn.summary.none"), 13,
            false, false, TEXT_ALIGN_LEFT, p.muted_text)
        return
    end

    local leg = planLeg(index)
    local role = legRole(index)
    local set_id = legSet(index)

    -- Header block is anchored from the panel top so it keeps its proportions
    -- as DETAIL_HEIGHT changes; the field grid below scales into whatever
    -- space is left, rather than the two areas using unrelated origins.
    local header_top = panel.y + panel.h - PANEL_TITLE_HEIGHT
    local detail_name = tostring(leg.NAME or ("LEG " .. tostring(index)))
    local role_label = roleLabel(role)
    sasl.gl.drawText(avia_font, panel.x + 16, header_top - 32,
        fitText(detail_name, panel.w - 32, 17), 17, true, false, TEXT_ALIGN_LEFT, p.panel_text)
    sasl.gl.drawText(avia_font, panel.x + 16, header_top - 55,
        string.format("#%d   S %.1f   DTK %.1f", index, tonumber(leg.S) or 0, tonumber(leg.DTK) or 0),
        11, false, false, TEXT_ALIGN_LEFT, p.label_text)
    drawBadge(panel.x + 16, header_top - 78, role_label, badgePaletteForRole(role), 18)
    sasl.gl.drawRectangle(panel.x + 16, header_top - 82, panel.w - 32, 1, p.route_connector)

    local row1_fields = {
        { t("vn.label.route_set"), set_id and ("SET " .. tostring(set_id)) or "-" },
        { "S",                     string.format("%.1f", tonumber(leg.S) or 0) },
        { "DTK",                   string.format("%.1f", tonumber(leg.DTK) or 0) },
    }

    local eta_text = "-"
    if get(vn_state) == 3 or get(vn_state) == 7 then
        local active_set = set_id or activeSet()
        local current_s = tonumber(active_set == 2 and get(current_S2) or get(current_S1)) or 0
        local groundspeed = tonumber(get(diss_groundspeed)) or 0
        if groundspeed > 5 then
            eta_text = string.format("%.0f min", (math.max(0, -current_s) / groundspeed) * 60)
        end
    end
    local heading_delta_deg = ((tonumber(leg.DTK) or 0) - (tonumber(get(true_heading)) or 0) + 540) % 360 - 180
    local cross_km = tonumber(get(vn_leg_cross_km))
    local cross_track_text = (cross_km and cross_km ~= 0) and string.format("%.1f km", cross_km) or "\226\128\148"

    local row2_fields = {
        { t("vn.label.eta"),           eta_text },
        { t("vn.label.heading_delta"), string.format("%+.0f\194\176", heading_delta_deg) },
        { t("vn.label.cross_track"),   cross_track_text },
    }

    local cell_w = math.floor((panel.w - 32) / 3)
    for i = 1, 3 do
        local x = panel.x + 16 + ((i - 1) * cell_w)
        if i > 1 then
            sasl.gl.drawRectangle(x, panel.y + 10, 1, 70, p.route_connector)
        end
        sasl.gl.drawText(avia_font, x + 12, panel.y + 34, row1_fields[i][1], 9, false, false, TEXT_ALIGN_LEFT, p.label_text)
        sasl.gl.drawText(avia_font, x + 12, panel.y + 12, row1_fields[i][2], 15, true, false, TEXT_ALIGN_LEFT, p.panel_text)
        sasl.gl.drawText(avia_font, x + 12, panel.y + 64, row2_fields[i][1], 9, false, false, TEXT_ALIGN_LEFT, p.label_text)
        sasl.gl.drawText(avia_font, x + 12, panel.y + 42, row2_fields[i][2], 15, true, false, TEXT_ALIGN_LEFT, p.panel_text)
    end
end

local function getDiagnosticsLayout(layout)
    local top = layout.left.controls.y + layout.left.controls.h
    local bottom = MARGIN
    local total_h = top - bottom
    local gap = PANEL_GAP
    local row1_h = math.floor((total_h - gap * 2) * 0.32)
    local row2_h = math.floor((total_h - gap * 2) * 0.32)
    local row3_h = total_h - gap * 2 - row1_h - row2_h
    local row3_y = bottom
    local row2_y = row3_y + row3_h + gap
    local row1_y = row2_y + row2_h + gap
    local col1_x, col1_w = layout.left.x, layout.left.w
    local col2_x, col2_w = layout.right.x, layout.right.w
    local full_w = (layout.right.x + layout.right.w) - layout.left.x

    return {
        lur        = { x = col1_x, y = row1_y, w = col1_w, h = row1_h },
        correction = { x = col2_x, y = row1_y, w = col2_w, h = row1_h },
        drift_wind = { x = col1_x, y = row2_y, w = col1_w, h = row2_h },
        switches   = { x = col2_x, y = row2_y, w = col2_w, h = row2_h },
        panel_sync = { x = col1_x, y = row3_y, w = full_w, h = row3_h },
    }
end

local function drawFieldGrid(panel, items, columns)
    local p = palette()
    local cols = columns or 2
    local col_w = math.floor((panel.w - 32) / cols)
    local row_pitch = 34
    local top_y = panel.y + panel.h - PANEL_TITLE_HEIGHT - 28
    for i, item in ipairs(items) do
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local x = panel.x + 16 + col * col_w
        local y = top_y - row * row_pitch
        if y < panel.y + 8 then
            break
        end
        sasl.gl.drawText(avia_font, x, y, item[1], 10, false, false, TEXT_ALIGN_LEFT, p.label_text)
        sasl.gl.drawText(avia_font, x, y - 16, fitText(item[2], col_w - 16, 13), 13, true, false, TEXT_ALIGN_LEFT,
            p.panel_text)
    end
end

-- Freshly-created custom datarefs can read back as nil for the first frame or
-- two after a reload, before the backend module has ticked even once; guard
-- every numeric readout used with string.format against that.
local function n(value)
    return tonumber(value) or 0
end

local function lurFields()
    return {
        { t("vn.diag.label.lur_selector"),       tostring(get(vn_turn_selector) or 0) },
        { t("vn.diag.label.lur_km_raw"),         string.format("%.1f km", n(get(vn_lur_km_raw))) },
        { t("vn.diag.label.lur_forced"),         get(vn_lur_forced) == 1 and t("vn.value.yes") or t("vn.value.no") },
        { t("vn.diag.label.lur_crossing_time"),  string.format("%.1f s", n(get(vn_lur_crossing_time))) },
        { t("vn.diag.label.lur_override_time"),  string.format("%.1f s", n(get(vn_lur_override_time))) },
    }
end

local function correctionFields()
    local beacon = tostring(get(vn_correction_beacon) or "")
    local bad_channels = tostring(get(vn_corr_bad_channels) or "")
    return {
        { t("vn.label.state"),                   t(CORR_STATE_KEYS[get(vn_correction_state)] or CORR_STATE_KEYS[0]) },
        { t("vn.diag.label.corr_beacon"),         beacon ~= "" and beacon or "-" },
        { t("vn.diag.label.corr_residual"),      string.format("%.2f", n(get(vn_corr_residual))) },
        { t("vn.diag.label.corr_backoff"),       string.format("%.0f s", n(get(vn_corr_backoff))) },
        { t("vn.diag.label.corr_bad_channels"),  bad_channels ~= "" and bad_channels or "-" },
        { t("vn.diag.label.corr_stable_time"),   string.format("%.1f s", n(get(vn_corr_stable_time))) },
        { t("vn.diag.label.corr_loss_time"),     string.format("%.1f s", n(get(vn_corr_loss_time))) },
        { t("vn.diag.label.corr_growth_time"),   string.format("%.1f s", n(get(vn_corr_growth_time))) },
    }
end

local function driftWindFields()
    local phase = tostring(get(vn_wind_phase) or "")
    return {
        { t("vn.label.possible_drift"),           string.format("%.1f km", n(get(vn_drift_estimate_km))) },
        { t("vn.diag.label.drift_memory_time"),   string.format("%.0f s", n(get(vn_drift_memory_time))) },
        { t("vn.diag.label.wind_phase"),          phase ~= "" and phase or "idle" },
        { t("vn.diag.label.wind_bad_time"),       string.format("%.0f s", n(get(vn_wind_bad_time))) },
        { t("vn.diag.label.wind_probing"),        get(vn_wind_probing) == 1 and t("vn.value.yes") or t("vn.value.no") },
        { t("vn.diag.label.wind_target_course"),  string.format("%.0f\194\176", n(get(vn_wind_target_course))) },
        { t("vn.diag.label.wind_target_speed"),   string.format("%.0f", n(get(vn_wind_target_speed))) },
        { t("vn.diag.label.wind_dialed_course"),  string.format("%.0f\194\176", n(get(diss_wind_course))) },
        { t("vn.diag.label.wind_dialed_speed"),   string.format("%.0f", n(get(diss_wind_spd))) },
    }
end

local function switchesFields()
    local reference_keys = {
        [0] = "vn.reference.departure",
        [1] = "vn.reference.transition",
        [2] = "vn.reference.arrival",
    }
    return {
        { t("vn.diag.label.reference_mode"),           t(reference_keys[get(vn_reference_mode)] or reference_keys[0]) },
        { t("vn.diag.label.fork_target"),              string.format("%+.2f\194\176", n(get(vn_fork_target))) },
        { t("vn.diag.label.fork_descent_timer"),       string.format("%.1f s", n(get(vn_fork_descent_timer))) },
        { t("vn.diag.label.fork_phase"),               tostring(get(vn_fork_phase) or "idle") },
        { t("vn.diag.label.switch_interaction_timer"), string.format("%.1f s", n(get(vn_switch_interaction_timer))) },
        { t("vn.diag.label.power_recovery_timer"),     string.format("%.1f s", n(get(vn_power_recovery_timer))) },
        { t("vn.diag.label.plan_refresh_timer"),       string.format("%.1f s", n(get(vn_plan_refresh_timer))) },
        { t("vn.diag.label.landing_timer"),            string.format("%.1f s", n(get(vn_landing_timer))) },
        { t("vn.diag.label.hum_switch_wait"),          string.format("%.1f s", n(get(vn_hum_switch_wait))) },
        { t("vn.diag.label.writer_pre_timer"),         string.format("%.1f s", n(get(vn_writer_pre_timer))) },
        { t("vn.diag.label.writer_settle_timer"),      string.format("%.1f s", n(get(vn_writer_settle_timer))) },
    }
end

local function panelSyncFields()
    return {
        { "S1",                                    string.format("%.1f", n(get(current_S1))) },
        { "Z1",                                     string.format("%.1f", n(get(current_Z1))) },
        { "S2",                                     string.format("%.1f", n(get(current_S2))) },
        { "Z2",                                     string.format("%.1f", n(get(current_Z2))) },
        { t("vn.diag.label.next_s1"),               string.format("%.1f", n(get(next_S1))) },
        { t("vn.diag.label.next_z1"),               string.format("%.1f", n(get(next_Z1))) },
        { t("vn.diag.label.next_s2"),               string.format("%.1f", n(get(next_S2))) },
        { t("vn.diag.label.next_z2"),               string.format("%.1f", n(get(next_Z2))) },
        { t("vn.diag.label.zpu1"),                  string.format("%.1f", n(get(zpu1))) },
        { t("vn.diag.label.zpu2"),                  string.format("%.1f", n(get(zpu2))) },
        { t("vn.diag.label.rsbn_distance"),         string.format("%.1f km", n(get(rsbn_distance))) },
        { t("vn.diag.label.rsbn_azimuth"),          string.format("%.0f\194\176", n(get(rsbn_azimuth))) },
        { t("vn.diag.label.rsbn_rec"),              (get(rsbn_rec) or 0) > 0 and t("vn.value.yes") or t("vn.value.no") },
        { t("vn.diag.label.map_angle"),             string.format("%.0f\194\176", n(get(map_angle))) },
        { t("vn.diag.label.course_gpk"),            string.format("%.0f\194\176", n(get(course_gpk))) },
        { t("vn.diag.label.true_heading"),          string.format("%.0f\194\176", n(get(true_heading))) },
        { t("vn.diag.label.roll"),                  string.format("%.1f\194\176", n(get(roll_deg))) },
        { t("vn.diag.label.leg_cross_track"),       string.format("%.1f km", n(get(vn_leg_cross_km))) },
        { t("vn.diag.label.leg_along_track"),       string.format("%.1f km", n(get(vn_leg_along_km))) },
        { t("vn.diag.label.directto_state"),        t(DIRECTTO_STATE_KEYS[get(vn_directto_state)] or DIRECTTO_STATE_KEYS[0]) },
        { t("vn.diag.label.directto_target"),       get(vn_directto_target_leg) > 0 and tostring(get(vn_directto_target_leg)) or "-" },
        { t("vn.diag.label.directto_bearing"),      string.format("%.0f\194\176", n(get(vn_directto_dtk))) },
        { t("vn.diag.label.directto_distance"),     string.format("%.1f km", n(get(vn_directto_distance_km))) },
    }
end

local function drawDiagnosticsTab(layout)
    local p = palette()
    local diag = getDiagnosticsLayout(layout)

    drawPanel(diag.lur, string.upper(t("vn.panel.diagnostics.lur")), p.panel)
    drawFieldGrid(diag.lur, lurFields(), 2)

    drawPanel(diag.correction, string.upper(t("vn.panel.diagnostics.correction")), p.panel)
    drawFieldGrid(diag.correction, correctionFields(), 2)

    drawPanel(diag.drift_wind, string.upper(t("vn.panel.diagnostics.drift_wind")), p.panel_alt)
    drawFieldGrid(diag.drift_wind, driftWindFields(), 2)

    drawPanel(diag.switches, string.upper(t("vn.panel.diagnostics.switches")), p.panel_alt)
    drawFieldGrid(diag.switches, switchesFields(), 2)

    drawPanel(diag.panel_sync, string.upper(t("vn.panel.diagnostics.panel_sync")), p.panel)
    drawFieldGrid(diag.panel_sync, panelSyncFields(), 4)
end

local function drawTitle(layout)
    local p = palette()
    local state_palette = statePalette()
    local state_text = string.upper(t(stateKey()))
    local state_width = sasl.gl.measureText(avia_font, state_text, 12, true, false)
    local state_x = layout.width - MARGIN - state_width

    sasl.gl.drawText(avia_font, MARGIN, layout.title_y,
        string.upper(t("vn.title")), 26, true, false, TEXT_ALIGN_LEFT, p.panel_text)
    sasl.gl.drawRectangle(state_x - 18, layout.title_y + 3, 8, 8, state_palette.border)
    sasl.gl.drawText(avia_font, state_x, layout.title_y,
        state_text, 12, true, false, TEXT_ALIGN_LEFT, state_palette.border)
    sasl.gl.drawText(avia_font, state_x - 28, layout.title_y,
        string.upper(t("vn.label.pipeline")), 10, false, false, TEXT_ALIGN_RIGHT, p.label_text)
    sasl.gl.drawRectangle(0, layout.height - 64, layout.width, 1, p.panel_border)
end

function draw()
    if not isVisible() then
        return
    end

    local layout = getLayout()
    local p = palette()

    sasl.gl.drawRectangle(0, 0, layout.width, layout.height, p.bg)
    drawTitle(layout)
    drawSubtabBar(layout)

    if vn_active_subtab == "diagnostics" then
        drawDiagnosticsTab(layout)
        return
    end

    syncRouteOffset(layout)
    syncLogOffset(layout)
    drawControls(layout)
    drawOverview(layout)
    drawAlerts(layout)
    drawRouteStrip(layout)
    drawDetail(layout)
    drawActionLog(layout)
end

function update()
    if not isVisible() then
        hovered_button = nil
        hovered_leg = nil
        scrollbar_drag = false
        log_scrollbar_drag = false
        return
    end

    if vn_active_subtab ~= "overview" then
        return
    end

    local passed = math.max(get(frame_time) or 0, 0)
    local layout = getLayout()
    syncRouteOffset(layout)
    syncLogOffset(layout)

    if route_scroll_hold > 0 then
        route_scroll_hold = math.max(0, route_scroll_hold - passed)
    end

    if not scrollbar_drag and route_scroll_hold <= 0 then
        local visible = visibleRouteCount(layout)
        local desired = clamp(focusIndex() - math.floor(visible * 0.45), 0, maxRouteOffset(layout))
        route_scroll_offset = desired
    end
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if not isVisible() or vn_active_subtab ~= "overview" then
        return false
    end

    local layout = getLayout()
    local log = layout.right.log
    if rectContains(log, x, y) then
        local max_offset = maxLogOffset(layout)
        if value > 0 then
            log_scroll_offset = math.max(0, log_scroll_offset - 1)
        elseif value < 0 then
            log_scroll_offset = math.min(max_offset, log_scroll_offset + 1)
        end
        return true
    end

    local route = layout.right.route
    if not rectContains(route, x, y) then
        return false
    end

    local max_offset = maxRouteOffset(layout)
    if value > 0 then
        route_scroll_offset = math.max(0, route_scroll_offset - 1)
    elseif value < 0 then
        route_scroll_offset = math.min(max_offset, route_scroll_offset + 1)
    end
    route_scroll_hold = AUTOFOCUS_HOLD_TIME
    return true
end

function onMouseDown(component, x, y, button, parentX, parentY)
    if not isVisible() then
        return false
    end

    local layout = getLayout()

    for _, item in ipairs(subtabRects(layout)) do
        if rectContains(item.rect, x, y) then
            vn_active_subtab = item.subtab
            return true
        end
    end

    if vn_active_subtab ~= "overview" then
        return false
    end

    for _, item in ipairs(buttonRects(layout)) do
        if item.enabled and rectContains(item.rect, x, y) then
            runCommand(item.action)
            return true
        end
    end

    for _, item in ipairs(routeStripButtonRects(layout)) do
        if item.enabled and rectContains(item.rect, x, y) then
            runCommand(item.action)
            return true
        end
    end

    local thumb = routeThumb(layout)
    if thumb and rectContains(thumb, x, y) then
        scrollbar_drag = true
        scrollbar_drag_start_y = y
        scrollbar_drag_start_offset = route_scroll_offset
        route_scroll_hold = AUTOFOCUS_HOLD_TIME
        return true
    end

    local log_thumb = logThumb(layout)
    if log_thumb and rectContains(log_thumb, x, y) then
        log_scrollbar_drag = true
        log_scrollbar_drag_start_y = y
        log_scrollbar_drag_start_offset = log_scroll_offset
        return true
    end

    local metrics = routeMetrics(layout)
    if rectContains(metrics.clip, x, y) then
        local visible = visibleRouteCount(layout)
        local count = planCount()
        local visible_count = math.min(visible, count - route_scroll_offset)
        for visible_index = 1, visible_count do
            local row = routeRowRect(layout, visible_index)
            if rectContains(row, x, y) then
                set(vn_selected_leg_index, route_scroll_offset + visible_index)
                route_scroll_hold = AUTOFOCUS_HOLD_TIME
                return true
            end
        end
    end

    return false
end

function onMouseMove(component, x, y, button, parentX, parentY)
    if not isVisible() then
        hovered_button = nil
        hovered_leg = nil
        return false
    end

    local layout = getLayout()
    hovered_button = nil
    for _, item in ipairs(subtabRects(layout)) do
        if rectContains(item.rect, x, y) then
            hovered_button = item.id
            break
        end
    end

    if vn_active_subtab ~= "overview" then
        hovered_leg = nil
        return hovered_button ~= nil
    end

    if not hovered_button then
        for _, item in ipairs(buttonRects(layout)) do
            if item.enabled and rectContains(item.rect, x, y) then
                hovered_button = item.id
                break
            end
        end
    end

    if not hovered_button then
        for _, item in ipairs(routeStripButtonRects(layout)) do
            if item.enabled and rectContains(item.rect, x, y) then
                hovered_button = item.id
                break
            end
        end
    end

    hovered_leg = nil
    local metrics = routeMetrics(layout)
    if rectContains(metrics.clip, x, y) then
        local visible = visibleRouteCount(layout)
        local count = planCount()
        local visible_count = math.min(visible, count - route_scroll_offset)
        for visible_index = 1, visible_count do
            local row = routeRowRect(layout, visible_index)
            if rectContains(row, x, y) then
                hovered_leg = route_scroll_offset + visible_index
                break
            end
        end
    end

    if scrollbar_drag then
        local thumb = routeThumb(layout)
        if thumb and thumb.travel > 0 then
            local delta = y - scrollbar_drag_start_y
            local max_offset = maxRouteOffset(layout)
            local offset_delta = math.floor((delta / thumb.travel) * max_offset + 0.5)
            setRouteOffset(scrollbar_drag_start_offset - offset_delta, layout)
            route_scroll_hold = AUTOFOCUS_HOLD_TIME
            return true
        end
    end

    if log_scrollbar_drag then
        local thumb = logThumb(layout)
        if thumb and thumb.travel > 0 then
            local delta = y - log_scrollbar_drag_start_y
            local max_offset = maxLogOffset(layout)
            local offset_delta = math.floor((delta / thumb.travel) * max_offset + 0.5)
            setLogOffset(log_scrollbar_drag_start_offset - offset_delta, layout)
            return true
        end
    end

    return hovered_button ~= nil or hovered_leg ~= nil
end

function onMouseUp(component, x, y, button, parentX, parentY)
    if scrollbar_drag then
        scrollbar_drag = false
        return true
    end
    if log_scrollbar_drag then
        log_scrollbar_drag = false
        return true
    end
    return false
end
