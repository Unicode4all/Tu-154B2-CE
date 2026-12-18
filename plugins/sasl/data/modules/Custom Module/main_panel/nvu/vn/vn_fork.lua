-- Arrival-reference ("Fork" / Вилка) transition manager.

VN.fork.phase = "idle"
VN.fork.timer = 0
VN.fork.targets = nil
VN.fork.saved_nav = nil
VN.fork.saved_source = nil
VN.fork.route_key = ""
VN.fork.suspended = false

local function publish()
    set(vn_fork_descent_timer, VN.fork.timer or 0)
    set(vn_fork_phase, VN.fork.phase or "idle")
end

local function release_tks()
    set(tks_course_set, 0)
end

local function route_key()
    local legs = nvu_navplan and nvu_navplan.Legs or {}
    local parts = {
        tostring(nvu_navplan and nvu_navplan.Name or ""),
        tostring(nvu_navplan and nvu_navplan.vilka or ""),
        tostring(#legs),
    }
    for index, leg in ipairs(legs) do
        parts[#parts + 1] = table.concat({
            tostring(index), tostring(leg.NAME or ""), tostring(leg.DTK or ""),
            tostring(leg.OZMPU_p or ""), tostring(leg.S or ""),
        }, ":")
    end
    return table.concat(parts, "|")
end

local function restore_switches_immediate()
    release_tks()
    if VN.fork.saved_source ~= nil then set(tks_source, VN.fork.saved_source) end
    if VN.fork.saved_nav ~= nil then set(absu_nav_on, VN.fork.saved_nav) end
end

local function set_phase(phase)
    VN.fork.phase = phase
    publish()
end

local function set_reference_mode(mode)
    set(vn_reference_mode, mode)
end

local function fork_value()
    return vn_fork_model.validFork(nvu_navplan and nvu_navplan.vilka)
end

local function current_s()
    return VN.api.normalized_active_set() == 2 and get(current_S2) or get(current_S1)
end

local function capture_zpu_target(set_id, leg, fork)
    local planned = vn_fork_model.arrivalCourse(leg, fork)
    if planned then return planned end
    local current = set_id == 2 and get(zpu2) or get(zpu1)
    return vn_fork_model.normalize(current + fork)
end

local function begin_transition(fork)
    local active_set = VN.api.normalized_active_set()
    local inactive_set = VN.api.opposite_set(active_set)
    local active_index = get(vn_active_leg_index)
    local next_index = get(vn_prefilled_leg_index)
    local active_leg = VN.api.plan_leg(active_index)
    local next_leg = next_index > 0 and VN.api.plan_leg(next_index) or nil

    VN.fork.targets = {
        fork = fork,
        gyro1 = vn_fork_model.normalize(get(course_ga_1) + fork),
        gyro2 = vn_fork_model.normalize(get(course_ga_2) + fork),
        zpu = {
            [active_set] = capture_zpu_target(active_set, active_leg, fork),
            [inactive_set] = capture_zpu_target(inactive_set, next_leg, fork),
        },
        active_set = active_set,
        active_index = active_index,
        next_index = next_index,
    }
    VN.fork.saved_nav = get(absu_nav_on)
    VN.fork.saved_source = get(tks_source)
    VN.fork.route_key = route_key()
    VN.fork.suspended = false
    set(vn_fork_target, fork)
    set_reference_mode(1)
    set_phase("nav_off")
    VN.api.set_status(VN.api.STATE_SYNCING, VN.api.STATUS.fork_transition, VN.api.REASON.none,
        "Virtual Navigator changing to arrival reference", "", "")
    VN.api.log_info(t("vn.log.fork.detected", { value = string.format("%+.2f", fork) }))
end

local function gyro_step(target, current, passed)
    local delta = vn_fork_model.delta(target, current)
    local tolerance = math.max(0.15, math.max(passed or 0, 0) * 1.8)
    if math.abs(delta) <= tolerance then
        release_tks()
        return true
    end
    set(tks_course_set, delta > 0 and 1 or -1)
    return false
end

local function start_zpu_writer()
    local steps = {}
    for set_id = 1, 2 do
        local target = VN.fork.targets.zpu[set_id]
        if target ~= nil then
            steps[#steps + 1] = {
                kind = "zpu", set_id = set_id, field = "zpu", target = target,
                tolerance = VN.api.ZPU_EXACT_EPSILON, fast_threshold = VN.api.ZPU_FAST_THRESHOLD,
            }
        end
    end
    VN.api.log_info(t("vn.log.fork.zpu"))
    set_phase("zpu")
    VN.api.start_writer(steps, function() set_phase("restore_source") end)
end

local function finish_transition()
    release_tks()
    set_reference_mode(2)
    set_phase("complete")
    VN.fork.timer = 0
    set(vn_fork_descent_timer, 0)
    local active_index = get(vn_active_leg_index)
    local active_set = VN.api.normalized_active_set()
    if active_index <= 0 and VN.fork.targets then
        active_index = VN.fork.targets.active_index or 0
        active_set = VN.fork.targets.active_set or active_set
        set(vn_active_leg_index, active_index)
        set(vn_selected_leg_index, active_index)
        set(vn_prefilled_leg_index, VN.fork.targets.next_index or 0)
        set(vn_initialized_active_set, active_set)
    end
    VN.api.set_active_expectation(active_set, VN.api.plan_leg(active_index))
    VN.api.set_prefill_expectation(VN.api.opposite_set(active_set), VN.api.plan_leg(active_index + 1))
    VN.api.set_tracking_status()
    VN.api.log_info(t("vn.log.fork.applied", {
        value = string.format("%+.2f", VN.fork.targets and VN.fork.targets.fork or 0),
    }))
    VN.fork.targets = nil
    VN.fork.saved_nav = nil
    VN.fork.saved_source = nil
end

function VN.fork.busy()
    return get(vn_reference_mode) == 1
end

function VN.fork.reset_for_route()
    restore_switches_immediate()
    VN.fork.phase = "idle"
    VN.fork.timer = 0
    VN.fork.targets = nil
    VN.fork.saved_nav = nil
    VN.fork.saved_source = nil
    VN.fork.suspended = false
    VN.fork.route_key = route_key()
    set_reference_mode(0)
    set(vn_fork_target, fork_value() or 0)
    publish()
end

function VN.fork.suspend()
    if not VN.fork.busy() then return end
    restore_switches_immediate()
    VN.fork.suspended = true
    set_phase("suspended")
end

function VN.fork.resume()
    if not VN.fork.busy() or not VN.fork.targets then return false end
    VN.fork.suspended = false
    set_phase("nav_off")
    VN.api.set_status(VN.api.STATE_SYNCING, VN.api.STATUS.fork_transition, VN.api.REASON.none,
        "Virtual Navigator changing to arrival reference", "", "")
    return true
end

function VN.fork.reconcile(active_index, active_set)
    if get(vn_reference_mode) ~= 0 or get(on_ground) > 0 then return end
    local fork = fork_value()
    local leg = VN.api.plan_leg(active_index)
    local arrival = vn_fork_model.arrivalCourse(leg, fork)
    local departure = vn_fork_model.courseForMode(leg, fork, 0)
    if not fork or math.abs(fork) < 1 or not arrival or not departure then return end
    local panel = active_set == 2 and get(zpu2) or get(zpu1)
    if math.abs(vn_fork_model.delta(arrival, panel)) <= 1 and
        math.abs(vn_fork_model.delta(arrival, panel)) + 0.5 < math.abs(vn_fork_model.delta(departure, panel)) then
        set_reference_mode(2)
        set(vn_fork_target, fork)
        set_phase("complete")
        VN.api.log_info(t("vn.log.fork.recovered"))
    end
end

function VN.fork.observe_route()
    if not VN.fork.busy() and VN.fork.route_key ~= "" and route_key() ~= VN.fork.route_key then
        VN.fork.reset_for_route()
    end
end

function VN.fork.update(passed)
    publish()
    local key = route_key()
    if VN.fork.route_key == "" then VN.fork.route_key = key end
    if key ~= VN.fork.route_key and not VN.fork.busy() then
        VN.fork.reset_for_route()
    end

    if VN.fork.busy() then
        if VN.fork.suspended then return true end
        if route_key() ~= VN.fork.route_key then
            release_tks()
            VN.api.log_info(t("vn.log.fork.interrupted"))
            VN.api.pause_runtime(VN.api.REASON.fork_manual_override,
                "NVU plan changed during the Fork transition", true)
            return true
        end
        if get(tks_mode) ~= 1 or get(tks_fail_left) == 1 or get(tks_fail_right) == 1 then
            release_tks()
            set_phase("waiting_tks")
            VN.api.set_status(VN.api.STATE_SYNCING, VN.api.STATUS.fork_transition, VN.api.REASON.waiting_tks,
                "Virtual Navigator waiting for TKS in GPK", t(VN.api.REASON.waiting_tks), "")
            return true
        elseif VN.fork.phase == "waiting_tks" then
            set_phase("nav_off")
        end

        if VN.fork.phase == "nav_off" then
            if VN.api.apply_switch_action(get(absu_nav_on), absu_nav_on, 0, t("vn.log.fork.nav_off")) then return true end
            set_phase("source_1")
        elseif VN.fork.phase == "source_1" then
            if VN.api.apply_switch_action(get(tks_source), tks_source, 1, nil) then return true end
            VN.api.log_info(t("vn.log.fork.gyro", { gyro = 1 }))
            set_phase("gyro_1")
        elseif VN.fork.phase == "gyro_1" then
            if get(tks_source) ~= 1 or get(absu_nav_on) ~= 0 then
                release_tks()
                VN.api.pause_runtime(VN.api.REASON.fork_manual_override,
                    "TKS/ABSU controls changed during the Fork transition", true)
                return true
            end
            if gyro_step(VN.fork.targets.gyro1, get(course_ga_1), passed) then set_phase("source_2") end
        elseif VN.fork.phase == "source_2" then
            if VN.api.apply_switch_action(get(tks_source), tks_source, 0, nil) then return true end
            VN.api.log_info(t("vn.log.fork.gyro", { gyro = 2 }))
            set_phase("gyro_2")
        elseif VN.fork.phase == "gyro_2" then
            if get(tks_source) ~= 0 or get(absu_nav_on) ~= 0 then
                release_tks()
                VN.api.pause_runtime(VN.api.REASON.fork_manual_override,
                    "TKS/ABSU controls changed during the Fork transition", true)
                return true
            end
            if gyro_step(VN.fork.targets.gyro2, get(course_ga_2), passed) then start_zpu_writer() end
        elseif VN.fork.phase == "zpu" then
            if get(absu_nav_on) ~= 0 then
                VN.api.pause_runtime(VN.api.REASON.fork_manual_override,
                    "ABSU navigation preparation changed during the Fork transition", true)
                return true
            end
        elseif VN.fork.phase == "restore_source" then
            if VN.api.apply_switch_action(get(tks_source), tks_source, VN.fork.saved_source, nil) then return true end
            set_phase("restore_nav")
        elseif VN.fork.phase == "restore_nav" then
            if VN.api.apply_switch_action(get(absu_nav_on), absu_nav_on, VN.fork.saved_nav, nil) then return true end
            finish_transition()
        end
        return VN.fork.busy()
    end

    set(vn_fork_target, fork_value() or 0)
    if get(vn_reference_mode) == 2 or get(vn_armed) ~= 1 or get(on_ground) > 0 or
        get(vn_state) ~= 3 or VN.api.writer_active() or
        VN.correction.busy() or VN.directto.busy() then
        return false
    end

    local fork = fork_value()
    if not fork then
        VN.fork.timer = 0
        publish()
        return false
    end
    local legs = nvu_navplan and nvu_navplan.Legs or {}
    local active_index = get(vn_active_leg_index)
    local eligible = vn_fork_model.descentEligible(legs, active_index, current_s())
    local triggered
    VN.fork.timer, triggered = vn_fork_model.updateDescentTimer(
        VN.fork.timer, get(vertical_speed_fpm), eligible, passed)
    publish()
    if triggered then begin_transition(fork) end
    return VN.fork.busy()
end

VN.fork.reset_for_route()
