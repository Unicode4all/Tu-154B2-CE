-- ЛУР turn-selector management and forced changeover fallback.

VN.lur.expected_sel = nil
VN.lur.forced = false
VN.lur.crossing_time = nil
VN.lur.override_time = 0
VN.lur.last_recompute_leg = 0
VN.lur.recomputed_near = false

function VN.lur.reset()
    VN.lur.expected_sel = nil
    VN.lur.forced = false
    VN.lur.crossing_time = nil
    VN.lur.override_time = 0
    VN.lur.last_recompute_leg = 0
    VN.lur.recomputed_near = false
    set(vn_lur_forced, 0)
    set(vn_lur_crossing_time, 0)
    set(vn_lur_override_time, 0)
end

function VN.lur.compute_detent(active_index)
    local active_leg = VN.api.plan_leg(active_index)
    local next_leg = VN.api.plan_leg(active_index + 1)
    if not active_leg or not next_leg then
        return 0, 0
    end

    local delta = math.abs(VN.api.heading_delta(VN.api.leg_course(next_leg) or 0, VN.api.leg_course(active_leg) or 0))
    local speed_ms = math.max(get(diss_groundspeed), 300) / 3.6
    local radius_km = (speed_ms * speed_ms) / (9.80665 * math.tan(math.rad(25))) / 1000
    local lur_km = radius_km * math.tan(math.rad(delta * 0.5))
    local detent = math.max(1, math.min(5, math.floor((lur_km / 5) + 0.5)))
    return detent, lur_km
end

function VN.lur.apply(active_index, restore)
    local detent, lur_km = VN.lur.compute_detent(active_index)
    set(vn_lur_km_raw, lur_km)
    if VN.api.apply_switch_action(get(nvu_turn_sel), nvu_turn_sel, detent,
            t(restore and "vn.log.lur.restored" or "vn.log.lur.set", {
                detent = detent,
                km = detent * 5,
            })) then
        if get(nvu_turn_sel) ~= detent then
            VN.lur.expected_sel = nil
            return false
        end
    end
    VN.lur.expected_sel = detent
    set(vn_turn_selector, detent)
    if lur_km > 27.5 then
        VN.api.log_info(t("vn.log.lur.limited"))
    end
    VN.lur.last_recompute_leg = active_index
    return true
end

function VN.lur.on_set_switch(active_index)
    VN.lur.crossing_time = nil
    set(vn_lur_crossing_time, 0)
    if VN.lur.forced then
        VN.lur.forced = false
        set(vn_lur_forced, 0)
        VN.lur.apply(active_index, true)
    end
end

function VN.lur.update(passed)
    if get(vn_armed) ~= 1 then
        VN.lur.override_time = 0
        return nil
    end

    -- Only act while syncing (2), tracking (3) or awaiting takeoff (7); when
    -- paused, faulted or waiting the panel belongs to the user.
    local state = get(vn_state)
    if state ~= 2 and state ~= 3 and state ~= 7 then
        VN.lur.override_time = 0
        VN.lur.crossing_time = nil
        return nil
    end

    local active_index = get(vn_active_leg_index)
    if active_index <= 0 then
        return nil
    end

    local active_set = VN.api.normalized_active_set()
    local current_s = active_set == 2 and get(current_S2) or get(current_S1)
    if VN.lur.last_recompute_leg ~= active_index then
        if VN.lur.apply(active_index, false) then
            VN.lur.last_recompute_leg = active_index
            VN.lur.recomputed_near = false
        end
    elseif current_s >= -60 and not VN.lur.recomputed_near then
        if VN.lur.apply(active_index, false) then
            VN.lur.recomputed_near = true
        end
    end

    if not VN.lur.forced and state == 3 and get(vn_prefilled_leg_index) > 0 and
        VN.lur.expected_sel and VN.lur.expected_sel > 0 then
        local crossing = -(VN.lur.expected_sel * 5) + 2
        if current_s >= crossing then
            VN.lur.crossing_time = VN.lur.crossing_time or 0
            VN.lur.crossing_time = VN.lur.crossing_time + passed
            if VN.lur.crossing_time >= 8 then
                VN.lur.forced = true
                set(vn_lur_forced, 1)
                set(nvu_turn_sel, -1)
                set(vn_turn_selector, -1)
                VN.api.log_info(t("vn.log.lur.forced"))
            end
        end
    end
    set(vn_lur_crossing_time, VN.lur.crossing_time or 0)

    if not VN.lur.forced and get(nvu_changing_ort) == 0 and VN.lur.expected_sel ~= nil then
        if get(nvu_turn_sel) ~= VN.lur.expected_sel then
            VN.lur.override_time = VN.lur.override_time + passed
            set(vn_lur_override_time, VN.lur.override_time)
            if VN.lur.override_time >= 2 then
                return "vn.reason.manual_turn_sel", "NVU turn selector changed outside Virtual Navigator"
            end
        else
            VN.lur.override_time = 0
            set(vn_lur_override_time, 0)
            set(vn_turn_selector, VN.lur.expected_sel)
        end
    else
        VN.lur.override_time = 0
        set(vn_lur_override_time, 0)
    end
    return nil
end
