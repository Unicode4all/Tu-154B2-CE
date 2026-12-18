-- Optional СВС wind-entry fallback while DISS is unavailable.

-- Real practice updates the manually set wind every 20-30 minutes.
local REFRESH_INTERVAL = 1500
-- A navigator dials wind from forecast/last known data, not truth: each entry
-- carries a fixed error sampled once per entry cycle.
local ENTRY_DIR_JITTER_DEG = 5
local ENTRY_SPD_JITTER_MS = 1.5

VN.wind.bad_time = 0
VN.wind.refresh_time = 0
VN.wind.last_dir = nil
VN.wind.last_spd = nil
VN.wind.phase = "idle"
VN.wind.pause = 0
VN.wind.probing = false
VN.wind.probe_wait = 0
VN.wind.probe_timer = 0
VN.wind.probe_good = 0
VN.wind.noise_dir = 0
VN.wind.noise_spd = 0

local function begin_entry(pause)
    VN.wind.phase = "course"
    VN.wind.pause = pause
    VN.wind.noise_dir = (math.random() * 2 - 1) * ENTRY_DIR_JITTER_DEG
    VN.wind.noise_spd = (math.random() * 2 - 1) * ENTRY_SPD_JITTER_MS
end

local function release_wind_buttons()
    set(wind_course_left, 0)
    set(wind_course_ctr, 0)
    set(wind_course_right, 0)
    set(wind_spd_left, 0)
    set(wind_spd_ctr, 0)
    set(wind_spd_right, 0)
end

local function target_wind()
    local target_dir = (get(ambient_wind_dir) + 180 + get(course_gpk) - get(true_heading)) % 360
    return target_dir, math.max(get(ambient_wind_spd), 0)
end

local function entry_due()
    local direction, speed = target_wind()
    return VN.wind.last_dir == nil or VN.wind.refresh_time >= REFRESH_INTERVAL or
        math.abs(VN.api.heading_delta(direction, VN.wind.last_dir)) > 20 or
        math.abs(speed - (VN.wind.last_spd or 0)) > 3
end

function VN.wind.update(passed)
    if get(cfg_vn_wind_fallback) ~= 1 or get(vn_armed) ~= 1 or get(on_ground) ~= 0 or
        get(vn_state) ~= 3 then
        release_wind_buttons()
        VN.wind.bad_time = 0
        set(vn_wind_bad_time, 0)
        return
    end

    if get(diss_mode_ind) ~= 1 then
        VN.wind.bad_time = VN.wind.bad_time + passed
    else
        VN.wind.bad_time = 0
    end
    set(vn_wind_bad_time, VN.wind.bad_time)

    -- Diagnostics-tab visibility: published once per tick from last frame's
    -- state. A one-frame lag on these is imperceptible for a debug readout.
    do
        local target_dir, target_spd = target_wind()
        set(vn_wind_target_course, target_dir)
        set(vn_wind_target_speed, target_spd)
    end
    set(vn_wind_phase, VN.wind.phase)
    set(vn_wind_probing, VN.wind.probing and 1 or 0)
    set(vn_wind_probe_timer, VN.wind.probe_timer)

    if get(vn_wind_fallback_active) == 0 then
        if VN.wind.bad_time < 60 then
            return
        end
        if VN.api.writer_active() or VN.correction.busy() then
            return
        end
        if VN.api.apply_switch_action(get(nvu_calc_set), nvu_calc_set, 0, t("vn.log.wind.fallback_on")) then
            return
        end
        set(vn_wind_fallback_active, 1)
        begin_entry(vn_hum.action_delay())
        VN.wind.probing = false
        VN.wind.probe_wait = 0
        VN.wind.refresh_time = REFRESH_INTERVAL
    end

    -- While НВУ runs on СВС the DISS indicator is stuck in ПАМЯТЬ (its work
    -- mode requires the calc-source switch on ДИСС), so recovery cannot be
    -- observed passively. Probe: periodically flip the source back to ДИСС
    -- and see whether the unit holds РАБОТА.
    if VN.wind.probing then
        release_wind_buttons()
        VN.wind.probe_timer = VN.wind.probe_timer + passed
        if get(diss_mode_ind) == 1 then
            VN.wind.probe_good = VN.wind.probe_good + passed
        else
            VN.wind.probe_good = 0
        end
        if VN.wind.probe_good >= 5 then
            set(vn_wind_fallback_active, 0)
            VN.wind.probing = false
            VN.wind.phase = "idle"
            VN.api.log_info(t("vn.log.wind.fallback_off"))
        elseif VN.wind.probe_timer >= 20 then
            if VN.api.apply_switch_action(get(nvu_calc_set), nvu_calc_set, 0, t("vn.log.wind.probe_failed")) then
                return
            end
            VN.wind.probing = false
            VN.wind.probe_wait = 0
        end
        return
    end

    VN.wind.probe_wait = VN.wind.probe_wait + passed
    if VN.wind.probe_wait >= 300 and VN.wind.phase == "idle" and VN.wind.pause <= 0 and
        not VN.api.writer_active() and not VN.correction.busy() then
        release_wind_buttons()
        if VN.api.apply_switch_action(get(nvu_calc_set), nvu_calc_set, 1, t("vn.log.wind.probe")) then
            return
        end
        VN.wind.probing = true
        VN.wind.probe_timer = 0
        VN.wind.probe_good = 0
        return
    end

    VN.wind.refresh_time = VN.wind.refresh_time + passed
    if VN.wind.phase == "idle" and entry_due() then
        begin_entry(vn_hum.sequence_pause())
    end

    if VN.api.writer_active() or VN.correction.busy() then
        release_wind_buttons()
        return
    end

    if VN.wind.pause > 0 then
        release_wind_buttons()
        VN.wind.pause = VN.wind.pause - passed
        return
    end

    local direction, speed = target_wind()
    local dialed_dir = direction + VN.wind.noise_dir
    local dialed_spd = math.max(speed + VN.wind.noise_spd, 0)
    if VN.wind.phase == "course" then
        local delta = VN.api.heading_delta(dialed_dir, get(diss_wind_course))
        if math.abs(delta) <= 1 then
            release_wind_buttons()
            VN.wind.phase = "speed"
            VN.wind.pause = vn_hum.action_delay()
            return
        end
        local fast = math.abs(delta) > math.max(10, 30 * passed * 2)
        set(wind_course_right, delta > 0 and 1 or 0)
        set(wind_course_left, delta < 0 and 1 or 0)
        set(wind_course_ctr, fast and 1 or 0)
        return
    end

    if VN.wind.phase == "speed" then
        local current = get(diss_wind_spd) / 3.6
        local delta = dialed_spd - current
        if math.abs(delta) <= 0.4 then
            release_wind_buttons()
            VN.wind.phase = "idle"
            -- Bookkeeping stays on the un-jittered wind so entry_due() reacts
            -- to real wind changes, not to this entry's sampled error.
            VN.wind.last_dir = direction
            VN.wind.last_spd = speed
            VN.wind.refresh_time = 0
            VN.api.log_info(t("vn.log.wind.entered", {
                dir = string.format("%.0f", dialed_dir % 360),
                spd = string.format("%.1f", dialed_spd),
            }))
            return
        end
        local fast = math.abs(delta) > math.max(3, 7 * passed * 2)
        set(wind_spd_right, delta > 0 and 1 or 0)
        set(wind_spd_left, delta < 0 and 1 or 0)
        set(wind_spd_ctr, fast and 1 or 0)
    end
end

function VN.wind.stop()
    release_wind_buttons()
    set(vn_wind_fallback_active, 0)
    VN.wind.phase = "idle"
    VN.wind.probing = false
    VN.wind.probe_wait = 0
    set(vn_wind_phase, "idle")
    set(vn_wind_probing, 0)
    set(vn_wind_bad_time, 0)
end
