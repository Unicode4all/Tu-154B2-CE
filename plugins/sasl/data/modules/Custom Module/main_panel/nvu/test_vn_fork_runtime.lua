-- Mocked runtime test for the complete Fork transition state machine.

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local root = source:gsub("test_vn_fork_runtime.lua$", "")
vn_fork_model = dofile(root .. "vn/vn_fork_model.lua")

local values = {}
function get(property) return values[property] or 0 end
function set(property, value) values[property] = value end
function t(key, args)
    local result = key
    for name, value in pairs(args or {}) do result = result:gsub("{" .. name .. "}", tostring(value)) end
    return result
end

local names = {
    "vn_reference_mode", "vn_fork_target", "vn_fork_descent_timer", "vn_fork_phase",
    "tks_course_set", "tks_source", "tks_mode", "tks_fail_left", "tks_fail_right",
    "absu_nav_on", "course_ga_1", "course_ga_2", "vn_active_leg_index",
    "vn_prefilled_leg_index", "vn_selected_leg_index", "vn_initialized_active_set",
    "zpu1", "zpu2", "current_S1", "current_S2", "vn_armed", "vn_state",
    "on_ground", "vertical_speed_fpm",
}
for _, name in ipairs(names) do _G[name] = name end

values.tks_mode = 1
values.absu_nav_on = 1
values.tks_source = 1
values.course_ga_1 = 350
values.course_ga_2 = 5
values.zpu1 = 100
values.zpu2 = 200
values.vn_active_leg_index = 2
values.vn_prefilled_leg_index = 3
values.vn_initialized_active_set = 1
values.vn_armed = 1
values.vn_state = 3
values.on_ground = 0
values.vertical_speed_fpm = -400
values.current_S1 = -80

nvu_navplan = {
    Name = "TEST",
    vilka = 20,
    Legs = {
        { NAME = "A-B", S = 100, DTK = 80, OZMPU_p = 100, fpa = 0 },
        { NAME = "B-C", S = 100, DTK = 100, OZMPU_p = 120, fpa = -1 },
        { NAME = "C-D", S = 100, DTK = 200, OZMPU_p = 220, fpa = -2 },
    },
}

VN = {
    api = {
        normalized_active_set = function() return 1 end,
        opposite_set = function(set_id) return set_id == 1 and 2 or 1 end,
        plan_leg = function(index) return nvu_navplan.Legs[index] end,
        set_status = function() end,
        set_tracking_status = function() end,
        log_info = function() end,
        writer_active = function() return false end,
        apply_switch_action = function(current, property, target)
            if current == target then return false end
            set(property, target)
            return true
        end,
        start_writer = function(steps, complete)
            for _, step in ipairs(steps) do set(step.set_id == 1 and zpu1 or zpu2, step.target) end
            complete()
        end,
        set_active_expectation = function() end,
        set_prefill_expectation = function() end,
        pause_runtime = function() error("unexpected pause") end,
        STATE_SYNCING = 2,
        STATUS = { fork_transition = "fork" },
        REASON = { none = "", waiting_tks = "wait", fork_manual_override = "manual" },
        ZPU_EXACT_EPSILON = 0.08,
        ZPU_FAST_THRESHOLD = 1,
    },
    correction = { busy = function() return false end },
    directto = { busy = function() return false end },
    fork = {},
}

dofile(root .. "vn/vn_fork.lua")

VN.fork.update(10)
assert(get(vn_reference_mode) == 1, "descent should start transition")
VN.fork.suspend()
assert(get(vn_fork_phase) == "suspended", "transition should suspend safely")
assert(get(absu_nav_on) == 1, "suspend should restore ABSU navigation preparation")
assert(VN.fork.resume(), "suspended transition should resume")
values.tks_fail_left = 1
VN.fork.update(1)
assert(get(vn_fork_phase) == "waiting_tks", "failed TKS should hold the transition")
values.tks_fail_left = 0

for _ = 1, 400 do
    VN.fork.update(0.1)
    local turn = get(tks_course_set)
    if turn ~= 0 then
        local gyro = get(tks_source) == 1 and course_ga_1 or course_ga_2
        set(gyro, vn_fork_model.normalize(get(gyro) + turn * 0.3))
    end
    if get(vn_reference_mode) == 2 then break end
end

assert(get(vn_reference_mode) == 2, "transition should complete")
assert(math.abs(vn_fork_model.delta(10, get(course_ga_1))) < 0.25, "gyro 1 should gain Fork")
assert(math.abs(vn_fork_model.delta(25, get(course_ga_2))) < 0.25, "gyro 2 should gain Fork")
assert(math.abs(vn_fork_model.delta(120, get(zpu1))) < 0.01, "active ZPU should use OZMPU_p")
assert(math.abs(vn_fork_model.delta(220, get(zpu2))) < 0.01, "prefilled ZPU should use OZMPU_p")
assert(get(absu_nav_on) == 1, "ABSU navigation preparation should be restored")
assert(get(tks_source) == 1, "TKS correction source should be restored")

local gyro1_after = get(course_ga_1)
VN.fork.update(20)
assert(get(course_ga_1) == gyro1_after, "completed transition must not apply twice")

print("test_vn_fork_runtime: PASS")
