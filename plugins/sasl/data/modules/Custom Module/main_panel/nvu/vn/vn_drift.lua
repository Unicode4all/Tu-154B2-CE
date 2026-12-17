-- Conservative accumulated navigation uncertainty estimate.

VN.drift.warning_logged = false
VN.drift.calc_dropout = false
VN.drift.last_calc_on = get(nvu_calc_on) == 1

function VN.drift.reset(value)
    VN.drift.est_km = value or 0
    VN.drift.memory_time = 0
    VN.drift.warning_logged = false
    VN.drift.calc_dropout = false
    VN.drift.last_calc_on = get(nvu_calc_on) == 1
    set(vn_drift_estimate_km, VN.drift.est_km)
    set(vn_drift_memory_time, 0)
    set(vn_possible_drift_warning, 0)
end

function VN.drift.update(passed)
    if get(vn_armed) ~= 1 or get(on_ground) ~= 0 then
        set(vn_drift_estimate_km, VN.drift.est_km)
        return
    end

    local mode = get(diss_mode_ind)
    local calc_on = get(nvu_calc_on) == 1
    if get(vn_possible_drift_warning) == 1 then
        VN.drift.calc_dropout = true
    end
    if VN.drift.last_calc_on and not calc_on then
        VN.drift.calc_dropout = true
    end
    VN.drift.last_calc_on = calc_on
    local rate_kmh
    if not calc_on then
        rate_kmh = math.max(get(diss_groundspeed), 0)
    elseif get(nvu_calc_set) ~= 1 then
        rate_kmh = 10
    elseif mode == 2 then
        rate_kmh = 30
        VN.drift.memory_time = VN.drift.memory_time + passed
    elseif mode == 1 then
        rate_kmh = 2
        VN.drift.memory_time = 0
    else
        rate_kmh = 30
        VN.drift.memory_time = VN.drift.memory_time + passed
    end

    VN.drift.est_km = VN.drift.est_km + (rate_kmh / 3600) * passed
    set(vn_drift_estimate_km, VN.drift.est_km)
    set(vn_drift_memory_time, VN.drift.memory_time)

    local warning = VN.drift.calc_dropout or not calc_on or VN.drift.memory_time > 30 or VN.drift.est_km > 10
    set(vn_possible_drift_warning, warning and 1 or 0)
    if warning and not VN.drift.warning_logged then
        VN.drift.warning_logged = true
        VN.api.log_info(t("vn.log.drift.warning", { km = string.format("%.1f", VN.drift.est_km) }))
    end
end
