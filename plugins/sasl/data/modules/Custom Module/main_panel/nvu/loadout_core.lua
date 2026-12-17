local ClimbPerformance = request("main_panel/nvu/climb_performance.lua")

local Loadout = {}

Loadout.PAX_WEIGHT = 75
Loadout.EQUIPMENT_WEIGHT = 1090

Loadout.LIMITS = {
    zfw = 74000,
    tow = 100000,
    landing = 80000,
    fuel_min = 12750,
    fuel_max = 39750,
}

Loadout.CAPACITY = {
    cargo_1 = 12900,
    cargo_2 = 10400,
    tank_1 = 3300,
    tank_4 = 6595,
    tank_2L = 9500,
    tank_2R = 9500,
    tank_3L = 5405,
    tank_3R = 5405,
}

local optimal_fl_tbl = {
    { 0, 200 },
    { 100, 200 },
    { 300, 270 },
    { 400, 300 },
    { 500, 320 },
    { 600, 350 },
    { 1000, 380 },
    { 10000, 380 },
}

local optimal_mach_tbl = {
    { 0, 0 },
    { 200, 0.61 },
    { 230, 0.66 },
    { 250, 0.69 },
    { 270, 0.72 },
    { 290, 0.74 },
    { 310, 0.77 },
    { 330, 0.79 },
    { 350, 0.80 },
    { 370, 0.81 },
    { 390, 0.81 },
    { 1000, 0.81 },
}

local function num(value, default)
    value = tonumber(value)
    if value == nil then
        return default or 0
    end
    return value
end

local function clamp(value, min_value, max_value)
    value = num(value)
    if value < min_value then return min_value end
    if value > max_value then return max_value end
    return value
end

local function round(value)
    return math.floor(num(value) + 0.5)
end

local function round2(value)
    return math.floor(num(value) * 100 + 0.5) / 100
end

local function round_down_10(value)
    return math.floor(num(value) / 10) * 10
end

local function ceil_to_25(value)
    return math.ceil(num(value) / 25) * 25
end

local function ceil_to_100(value)
    return math.ceil(num(value) * 0.01) * 100
end

local function copy_table(value)
    if type(value) ~= "table" then
        return value
    end

    local copy = {}
    for key, nested in pairs(value) do
        copy[key] = copy_table(nested)
    end
    return copy
end

local function interpolate(tbl, value)
    value = num(value)
    if value <= tbl[1][1] then
        return tbl[1][2]
    end
    for i = 2, #tbl do
        local prev = tbl[i - 1]
        local next = tbl[i]
        if value <= next[1] then
            local range = next[1] - prev[1]
            if range == 0 then
                return next[2]
            end
            local ratio = (value - prev[1]) / range
            return prev[2] + (next[2] - prev[2]) * ratio
        end
    end
    return tbl[#tbl][2]
end

local function stab_for_cg(cg)
    cg = num(cg)
    if cg > 35 then
        return "AFT"
    elseif cg >= 28 and cg <= 35 then
        return "CTR"
    end
    return "FWD"
end

-- Mean aerodynamic chord and the arm (m, + aft) of every load station in the
-- CG model; passenger arms are per cabin zone.
Loadout.MAC = { length = 5.285, leading_edge = -0.982 }
Loadout.ARMS = {
    empty = 1.528,
    equipment = -10.54,
    kitchens = -10.68,
    zone_1 = -16.06,
    zone_2 = -12.02,
    zone_4 = -3.295,
    zone_5 = 2.33,
    zone_6 = 6.15,
    cargo_1 = -8.89,
    cargo_2 = 4.18,
    tank_1 = -0.85,
    tank_4 = -2.75,
    tank_2 = -1,
    tank_3 = 3.3,
}

function Loadout.cg_of_arm(arm)
    return (arm - Loadout.MAC.leading_edge) / Loadout.MAC.length * 100
end

function Loadout.calc_cg(pax1, pax2, pax3, pax4, pax5, equip_weight, cargo3, cargo1, cargo2,
        tank1, tank4, tank2_l, tank2_r, tank3_l, tank3_r, empty_weight)
    local A = Loadout.ARMS
    local stations = {
        { num(pax1) * Loadout.PAX_WEIGHT, A.zone_1 },
        { num(pax2) * Loadout.PAX_WEIGHT, A.zone_2 },
        { num(pax3) * Loadout.PAX_WEIGHT, A.zone_4 },
        { num(pax4) * Loadout.PAX_WEIGHT, A.zone_5 },
        { num(pax5) * Loadout.PAX_WEIGHT, A.zone_6 },
        { num(equip_weight), A.equipment },
        { num(empty_weight), A.empty },
        { num(cargo3), A.kitchens },
        { num(cargo1), A.cargo_1 },
        { num(cargo2), A.cargo_2 },
        { num(tank1), A.tank_1 },
        { num(tank4), A.tank_4 },
        { num(tank2_l) + num(tank2_r), A.tank_2 },
        { num(tank3_l) + num(tank3_r), A.tank_3 },
    }
    local mass, moment = 0, 0
    for _, s in ipairs(stations) do
        mass = mass + s[1]
        moment = moment + s[1] * s[2]
    end
    if mass == 0 then
        return 0
    end
    return Loadout.cg_of_arm(moment / mass)
end

function Loadout.calc_optimal_fl(distance)
    return math.floor(interpolate(optimal_fl_tbl, distance) / 10) * 10
end

function Loadout.calc_optimal_mach(main_fl, alt_fl)
    local main = math.floor(interpolate(optimal_mach_tbl, main_fl) * 100 + 0.5) / 100
    local alt = math.floor(interpolate(optimal_mach_tbl, alt_fl) * 100 + 0.5) / 100
    return main, alt
end

function Loadout.distribute_fuel(total_fuel)
    total_fuel = num(total_fuel)
    local cap = Loadout.CAPACITY
    if total_fuel < Loadout.LIMITS.fuel_min then
        return {
            tank_1 = 3300,
            tank_4 = 0,
            tank_2L = 1500,
            tank_2R = 1500,
            tank_3L = 3225,
            tank_3R = 3225,
        }
    elseif total_fuel > Loadout.LIMITS.fuel_max then
        return {
            tank_1 = cap.tank_1,
            tank_4 = cap.tank_4,
            tank_2L = cap.tank_2L,
            tank_2R = cap.tank_2R,
            tank_3L = cap.tank_3L,
            tank_3R = cap.tank_3R,
        }
    elseif total_fuel < 21550 then
        local tank32 = total_fuel - 6750
        local shared = ceil_to_25(tank32 / 4)
        return {
            tank_1 = 3300,
            tank_4 = 0,
            tank_2L = shared,
            tank_2R = shared,
            tank_3L = shared + 1725,
            tank_3R = shared + 1725,
        }
    elseif total_fuel < 33150 then
        local tank2 = total_fuel - 14150
        local shared = ceil_to_25(tank2 / 2)
        return {
            tank_1 = 3300,
            tank_4 = 0,
            tank_2L = shared,
            tank_2R = shared,
            tank_3L = 5405,
            tank_3R = 5405,
        }
    end

    return {
        tank_1 = 3300,
        tank_4 = math.min(cap.tank_4, ceil_to_25(total_fuel - 33150)),
        tank_2L = cap.tank_2L,
        tank_2R = cap.tank_2R,
        tank_3L = cap.tank_3L,
        tank_3R = cap.tank_3R,
    }
end

function Loadout.sum_tanks(tanks)
    tanks = tanks or {}
    return round(
        num(tanks.tank_1) + num(tanks.tank_4) + num(tanks.tank_2L) + num(tanks.tank_2R) +
        num(tanks.tank_3L) + num(tanks.tank_3R)
    )
end

function Loadout.payload_summary(values)
    values = values or {}

    local zone_1 = num(values.zone_1)
    local zone_2 = num(values.zone_2)
    local zone_4 = num(values.zone_4)
    local zone_5 = num(values.zone_5)
    local zone_6 = num(values.zone_6)
    local cargo_1 = num(values.cargo_1)
    local cargo_2 = num(values.cargo_2)
    local kitchens = num(values.kitchens)
    local empty_weight = num(values.empty_weight)
    local tank_1 = num(values.tank_1)
    local tank_4 = num(values.tank_4)
    local tank_2L = num(values.tank_2L)
    local tank_2R = num(values.tank_2R)
    local tank_3L = num(values.tank_3L)
    local tank_3R = num(values.tank_3R)

    local pass_count = zone_1 + zone_2 + zone_4 + zone_5 + zone_6
    local pass_weight = pass_count * Loadout.PAX_WEIGHT
    local cargo_weight = cargo_1 + cargo_2
    local commerc_weight = pass_weight + cargo_weight
    local aircraft_empty_weight = empty_weight + kitchens + Loadout.EQUIPMENT_WEIGHT
    local nofuel_weight = aircraft_empty_weight + commerc_weight
    local fuel_weight = tank_1 + tank_4 + tank_2L + tank_2R + tank_3L + tank_3R
    local takeoff_weight = nofuel_weight + fuel_weight

    local cax_nf = 0
    if nofuel_weight > 0 then
        cax_nf = Loadout.calc_cg(
            zone_1, zone_2, zone_4, zone_5, zone_6,
            Loadout.EQUIPMENT_WEIGHT, kitchens, cargo_1, cargo_2,
            0, 0, 0, 0, 0, 0,
            empty_weight
        )
    end

    local cax_to = 0
    if takeoff_weight > 0 then
        cax_to = Loadout.calc_cg(
            zone_1, zone_2, zone_4, zone_5, zone_6,
            Loadout.EQUIPMENT_WEIGHT, kitchens, cargo_1, cargo_2,
            tank_1, tank_4, tank_2L, tank_2R, tank_3L, tank_3R,
            empty_weight
        )
    end

    return {
        pass_count = round(pass_count),
        pass_weight = round(pass_weight),
        cargo_weight = round(cargo_weight),
        commerc_weight = round(commerc_weight),
        aircraft_empty_weight = round(aircraft_empty_weight),
        nofuel_weight = round(nofuel_weight),
        fuel_weight = round(fuel_weight),
        takeoff_weight = round(takeoff_weight),
        cax_nf = cax_nf,
        cax_to = cax_to,
    }
end

local function calc_ground_speed(fl, wind_corr)
    if fl * 3.5 < 870 then
        return fl * 3.5 + wind_corr
    end
    return 870 + wind_corr
end

function Loadout.calculate_results(values)
    values = values or {}

    local summary = Loadout.payload_summary(values)
    local main_dist = num(values.main_dist)
    local alt_dist = num(values.alt_dist)
    local main_fl = math.max(1, num(values.main_fl))
    local alt_fl = math.max(1, num(values.alt_fl))
    local nav_fuel = num(values.nav_fuel)
    local taxi_fuel = num(values.taxi_fuel)
    local wind_corr = num(values.fc_wind_corr)
    local wind_corr_alt = num(values.fc_wind_corr_alt)

    local main_dist_nm = math.floor(main_dist * 0.539957 * 0.1) * 10
    local alt_dist_nm = math.floor(alt_dist * 0.539957 * 0.1) * 10
    local main_fl_meters = math.floor(main_fl * 100 * 0.3048 * 0.1) * 10
    local alt_fl_meters = math.floor(alt_fl * 100 * 0.3048 * 0.1) * 10
    local wind_corr_kts = math.floor(wind_corr * 0.539957 * 0.1) * 10
    local wind_corr_alt_kts = math.floor(wind_corr_alt * 0.539957 * 0.1) * 10

    local dist_des = main_fl / 1.7
    local crz_gnd_spd = math.max(1, calc_ground_speed(main_fl, wind_corr))
    local fuel_clb = main_fl * 7.5
    local fuel_des = main_fl * 2
    local fuel_clb_alt = alt_fl * 7.5
    local fuel_des_alt = alt_fl * 2
    local dist_des_alt = alt_fl / 1.7
    local crz_gnd_spd_alt
    if alt_fl * 3.5 < 870 then
        crz_gnd_spd_alt = math.max(1, (main_fl * 3.5) + wind_corr_alt)
    else
        crz_gnd_spd_alt = math.max(1, 870 + wind_corr_alt)
    end
    local takeoff_weight_loc = summary.nofuel_weight + Loadout.LIMITS.fuel_min
    local dist_clb = 0
    local dist_crz = 0
    local fc_main = 0
    local fc_alt = 0
    local fc_full = Loadout.LIMITS.fuel_min

    for _ = 1, 8 do
        local dist_clb_weight = (80000 - takeoff_weight_loc) / 400
        dist_clb = (main_fl * 0.45) - (390 / main_fl * 20) + dist_clb_weight
        dist_crz = main_dist - dist_clb - dist_des
        local fuel_crz = (dist_crz / crz_gnd_spd) * 6100
        fc_main = ceil_to_100(fuel_clb + fuel_crz + fuel_des)

        local dist_clb_weight_alt = (80000 - takeoff_weight_loc - fc_main) / 400
        local dist_clb_alt = (alt_fl * 0.45) - (390 / alt_fl * 20) + dist_clb_weight_alt
        local dist_crz_alt = alt_dist - dist_clb_alt - dist_des_alt
        local fuel_crz_alt = (dist_crz_alt / crz_gnd_spd_alt) * 6100
        fc_alt = ceil_to_100(fuel_clb_alt + fuel_crz_alt + fuel_des_alt) + 3000
        fc_alt = math.max(fc_alt, 6000)

        fc_full = fc_main + fc_alt + nav_fuel + taxi_fuel
        if fc_full < Loadout.LIMITS.fuel_min then
            fc_full = Loadout.LIMITS.fuel_min
        elseif fc_full > Loadout.LIMITS.fuel_max then
            fc_full = Loadout.LIMITS.fuel_max
        end

        takeoff_weight_loc = summary.nofuel_weight + fc_full
    end

    local ete_clb = main_fl / 36.3
    local ete_crz = (dist_crz / crz_gnd_spd) * 60
    local ete_des = main_fl / 25.3333333333
    local ete_mins = ete_clb + ete_crz + ete_des
    local fc_ete_h = math.floor(ete_mins / 60)
    local fc_ete_m = math.floor(ete_mins - fc_ete_h * 60)
    -- T/C from the flight manual МКр climb distance at the planned takeoff
    -- weight (see climb_performance.lua for the source). The trip fuel above
    -- keeps the legacy climb-distance estimate the fuel figures were tuned with.
    local climb = ClimbPerformance.lookup(main_fl * 100 * 0.3048, takeoff_weight_loc / 1000,
        ClimbPerformance.MODE_MKR)
    local top_of_climb_km = clamp(climb.s, 0, main_dist)
    local top_of_descent_km = clamp(main_dist - dist_des, 0, main_dist)
    local descent_dist_km = clamp(dist_des, 0, main_dist)

    local landing_weight = summary.nofuel_weight + fc_full - fc_main
    local actual_weight = num(values.weight_actual, summary.takeoff_weight)
    if actual_weight <= 0 then
        actual_weight = math.max(summary.takeoff_weight, 1)
    end

    local tyag_vor = 31500 / (actual_weight * 9.80665)
    local clean_speed = num(values.v2_15) * 1.32
    local length_razb_15 = math.ceil(((num(values.vr_15) * 0.277778) * (num(values.vr_15) * 0.277778))
        / (2 * 9.8 * ((tyag_vor / 6.673 * 0.00000000001) + 0.02)) * 0.01) * 10
    local length_razb_28 = math.ceil(((num(values.vr_28) * 0.277778) * (num(values.vr_28) * 0.277778))
        / (2 * 9.8 * ((tyag_vor / 6.673 * 0.00000000001) + 0.02)) * 0.01) * 10

    local weight_corr = (60000 - actual_weight) / 435
    local weight_corr_2 = (60000 - actual_weight) / 560
    local vapp_0 = math.floor((295 - weight_corr) * 0.2) * 5
    local vapp_15 = math.floor((250 - weight_corr) * 0.2) * 5
    local vapp_28 = math.floor((240 - weight_corr_2) * 0.2) * 5
    local vapp_36 = math.floor((235 - weight_corr_2) * 0.2) * 5
    local vapp_45 = math.floor((230 - weight_corr_2) * 0.2) * 5
    local probeg_0 = math.ceil(((vapp_0 * 0.277778) * (vapp_0 * 0.277778))
        / (2 * 11.8 * ((tyag_vor / 6.673 * 0.00000000001) + 0.02)) * 0.01) * 10
    local probeg_15 = math.ceil(((vapp_15 * 0.277778) * (vapp_15 * 0.277778))
        / (2 * 11.8 * ((tyag_vor / 6.673 * 0.00000000001) + 0.02)) * 0.01) * 10
    local probeg_28 = math.ceil(((vapp_28 * 0.277778) * (vapp_28 * 0.277778))
        / (2 * 11.8 * ((tyag_vor / 6.673 * 0.00000000001) + 0.02)) * 0.01) * 10
    local probeg_36 = math.ceil(((vapp_36 * 0.277778) * (vapp_36 * 0.277778))
        / (2 * 11.8 * ((tyag_vor / 6.673 * 0.00000000001) + 0.02)) * 0.01) * 10
    local probeg_45 = math.ceil(((vapp_45 * 0.277778) * (vapp_45 * 0.277778))
        / (2 * 11.8 * ((tyag_vor / 6.673 * 0.00000000001) + 0.02)) * 0.01) * 10

    return {
        pass_count = summary.pass_count,
        pass_weight = summary.pass_weight,
        cargo_weight = summary.cargo_weight,
        commerc_weight = summary.commerc_weight,
        empty_weight = summary.aircraft_empty_weight,
        nofuel_weight = summary.nofuel_weight,
        fuel_weight = summary.fuel_weight,
        takeoff_weight = summary.takeoff_weight,
        landing_weight = round(landing_weight),
        cax_to = summary.cax_to,
        cax_nf = summary.cax_nf,
        main_dist_nm = round(main_dist_nm),
        alt_dist_nm = round(alt_dist_nm),
        main_fl_meters = round(main_fl_meters),
        alt_fl_meters = round(alt_fl_meters),
        fc_wind_corr_kts = round(wind_corr_kts),
        fc_wind_corr_alt_kts = round(wind_corr_alt_kts),
        fc_main = round(fc_main),
        fc_alt = round(fc_alt),
        fc_full = round(fc_full),
        fc_ete_h = round(fc_ete_h),
        fc_ete_m = round(fc_ete_m),
        top_of_climb_km = round(top_of_climb_km),
        top_of_climb_in_table = climb.in_range,
        top_of_descent_km = round(top_of_descent_km),
        descent_dist_km = round(descent_dist_km),
        clean_speed = clean_speed,
        length_razb_15 = round(length_razb_15),
        length_razb_28 = round(length_razb_28),
        vapp_0 = round(vapp_0),
        vapp_15 = round(vapp_15),
        vapp_28 = round(vapp_28),
        vapp_36 = round(vapp_36),
        vapp_45 = round(vapp_45),
        probeg_0 = round(probeg_0),
        probeg_15 = round(probeg_15),
        probeg_28 = round(probeg_28),
        probeg_36 = round(probeg_36),
        probeg_45 = round(probeg_45),
    }
end

function Loadout.solve_nav_fuel(values, target_total_fuel, max_nav_fuel)
    values = values or {}
    target_total_fuel = round(target_total_fuel)
    max_nav_fuel = clamp(num(max_nav_fuel, 5000), 0, 5000)

    local low = 0
    local high = max_nav_fuel
    local best_nav = 0
    local best_total = round(Loadout.calculate_results(values).fc_full)
    local best_diff = math.abs(best_total - target_total_fuel)

    while low <= high do
        local candidate = math.floor((low + high) * 0.5)
        local probe = copy_table(values)
        probe.nav_fuel = candidate
        local computed_total = round(Loadout.calculate_results(probe).fc_full)
        local diff = math.abs(computed_total - target_total_fuel)

        if diff < best_diff or (diff == best_diff and candidate < best_nav) then
            best_nav = candidate
            best_total = computed_total
            best_diff = diff
        end

        if computed_total < target_total_fuel then
            low = candidate + 1
        elseif computed_total > target_total_fuel then
            high = candidate - 1
        else
            break
        end
    end

    local refine_min = math.max(0, best_nav - 64)
    local refine_max = math.min(max_nav_fuel, best_nav + 64)
    for candidate = refine_min, refine_max do
        local probe = copy_table(values)
        probe.nav_fuel = candidate
        local computed_total = round(Loadout.calculate_results(probe).fc_full)
        local diff = math.abs(computed_total - target_total_fuel)
        if diff < best_diff or (diff == best_diff and candidate < best_nav) then
            best_nav = candidate
            best_total = computed_total
            best_diff = diff
        end
    end

    return best_nav, best_total
end

function Loadout.snapshot(values)
    values = values or {}
    local cap = Loadout.CAPACITY
    local computed = Loadout.calculate_results(values)
    local empty_weight = num(values.empty_weight)
    local zone_1 = num(values.zone_1)
    local zone_2 = num(values.zone_2)
    local zone_4 = num(values.zone_4)
    local zone_5 = num(values.zone_5)
    local zone_6 = num(values.zone_6)
    local cargo_1 = num(values.cargo_1)
    local cargo_2 = num(values.cargo_2)
    local kitchens = num(values.kitchens)
    local fc_main = num(values.fc_main, computed.fc_main)
    local fc_alt = num(values.fc_alt, computed.fc_alt)
    local fc_full = num(values.fc_full, computed.fc_full)
    local takeoff_weight = num(values.takeoff_weight, computed.takeoff_weight)
    local landing_weight = num(values.landing_weight, computed.landing_weight)
    local zfw_cg = num(values.cax_nf, computed.cax_nf)
    local to_cg = num(values.cax_to, computed.cax_to)

    local pax_num = zone_1 + zone_2 + zone_4 + zone_5 + zone_6
    local pax_weight = pax_num * Loadout.PAX_WEIGHT
    local cargo_load = cargo_1 + cargo_2
    local traffic_load = pax_weight + cargo_load
    local dry_op_weight = empty_weight + Loadout.EQUIPMENT_WEIGHT + kitchens
    local zero_fuel_weight = dry_op_weight + traffic_load
    local tank_total = num(values.tank_1) + num(values.tank_4) + num(values.tank_2L) + num(values.tank_2R)
        + num(values.tank_3L) + num(values.tank_3R)
    local trip_fuel = fc_main + fc_alt

    local delta_anz = math.max(0, fc_alt - 6000)
    local tank3_ldg = 2700
    local tank2_ldg = 0
    if delta_anz < 750 then
        tank3_ldg = fc_alt - 3300
    else
        tank3_ldg = fc_alt / 2
        tank2_ldg = fc_alt / 2 - 3300
    end

    local land_cg = Loadout.calc_cg(
        zone_1, zone_2, zone_4, zone_5, zone_6,
        Loadout.EQUIPMENT_WEIGHT, kitchens, cargo_1, cargo_2,
        3300, 0, tank2_ldg / 2, tank2_ldg / 2, tank3_ldg / 2, tank3_ldg / 2,
        empty_weight
    )

    local main_mach, alt_mach = Loadout.calc_optimal_mach(values.main_fl, values.alt_fl)

    return {
        pax_num = pax_num,
        pax_weight = pax_weight,
        cargo_load = cargo_load,
        traffic_load = traffic_load,
        dry_op_weight = round_down_10(dry_op_weight),
        zero_fuel_weight = round_down_10(zero_fuel_weight),
        takeoff_fuel = tank_total,
        takeoff_weight = takeoff_weight,
        trip_fuel = trip_fuel,
        landing_weight = landing_weight,
        zfw_cg = round2(zfw_cg),
        to_cg = round2(to_cg),
        land_cg = round2(land_cg),
        stab_set = stab_for_cg(zfw_cg) .. "/" .. stab_for_cg(to_cg) .. "/" .. stab_for_cg(land_cg),
        zfw_overweight = zero_fuel_weight > Loadout.LIMITS.zfw,
        to_overweight = takeoff_weight > Loadout.LIMITS.tow,
        land_overweight = landing_weight > Loadout.LIMITS.landing,
        fuel_over_limits = fc_full < Loadout.LIMITS.fuel_min and -1 or (fc_full > Loadout.LIMITS.fuel_max and 1 or 0),
        zfw_cg_yellow = zfw_cg > 32 and takeoff_weight < 80000,
        to_cg_yellow = to_cg > 35 and takeoff_weight < 80000,
        land_cg_yellow = land_cg > 35 and takeoff_weight < 80000,
        zfw_cg_red = zfw_cg > 40 or (zfw_cg > 35 and takeoff_weight >= 80000) or zfw_cg < 18,
        to_cg_red = to_cg > 40 or (to_cg > 35 and takeoff_weight >= 80000) or to_cg < 21,
        land_cg_red = land_cg > 40 or (land_cg > 35 and takeoff_weight >= 80000) or land_cg < 18,
        cargo_1_fill = clamp(cargo_1 / cap.cargo_1, 0, 1),
        cargo_2_fill = clamp(cargo_2 / cap.cargo_2, 0, 1),
        tank_1_fill = clamp(num(values.tank_1) / cap.tank_1, 0, 1),
        tank_4_fill = clamp(num(values.tank_4) / cap.tank_4, 0, 1),
        tank_2L_fill = clamp(num(values.tank_2L) / cap.tank_2L, 0, 1),
        tank_2R_fill = clamp(num(values.tank_2R) / cap.tank_2R, 0, 1),
        tank_3L_fill = clamp(num(values.tank_3L) / cap.tank_3L, 0, 1),
        tank_3R_fill = clamp(num(values.tank_3R) / cap.tank_3R, 0, 1),
        top_of_climb_km = computed.top_of_climb_km,
        top_of_climb_in_table = computed.top_of_climb_in_table,
        top_of_descent_km = computed.top_of_descent_km,
        descent_dist_km = computed.descent_dist_km,
        optimal_mach = string.format("%.2f / %.2f", main_mach, alt_mach),
    }
end

-- Keep the requested cargo total while finding the compartment split that
-- gives the best combined ZFW, takeoff and landing CG. The discrete search
-- matches the 100 kg increments exposed by the EFB controls.
function Loadout.balance_cargo(values)
    values = values or {}
    local total = clamp(num(values.cargo_1) + num(values.cargo_2), 0,
        Loadout.CAPACITY.cargo_1 + Loadout.CAPACITY.cargo_2)
    local min_cargo_1 = math.max(0, total - Loadout.CAPACITY.cargo_2)
    local max_cargo_1 = math.min(Loadout.CAPACITY.cargo_1, total)
    local current_cargo_1 = clamp(num(values.cargo_1), min_cargo_1, max_cargo_1)
    local best

    local function consider(cargo_1)
        cargo_1 = clamp(cargo_1, min_cargo_1, max_cargo_1)
        local probe = copy_table(values)
        probe.cargo_1 = cargo_1
        probe.cargo_2 = total - cargo_1
        -- read_values() includes the currently displayed derived CG values.
        -- Remove them so snapshot() recalculates CG for this candidate split
        -- instead of reusing the values from before the balance operation.
        probe.cax_nf = nil
        probe.cax_to = nil
        local snapshot = Loadout.snapshot(probe)
        local red_count = (snapshot.zfw_cg_red and 1 or 0)
            + (snapshot.to_cg_red and 1 or 0) + (snapshot.land_cg_red and 1 or 0)
        local yellow_count = (snapshot.zfw_cg_yellow and 1 or 0)
            + (snapshot.to_cg_yellow and 1 or 0) + (snapshot.land_cg_yellow and 1 or 0)
        local target_deviation = math.max(math.abs(snapshot.zfw_cg - 28),
            math.abs(snapshot.to_cg - 28), math.abs(snapshot.land_cg - 28))
        local candidate = {
            cargo_1 = round(cargo_1),
            cargo_2 = round(total - cargo_1),
            red_count = red_count,
            yellow_count = yellow_count,
            target_deviation = target_deviation,
            movement = math.abs(cargo_1 - current_cargo_1),
        }
        if not best
            or candidate.red_count < best.red_count
            or (candidate.red_count == best.red_count and candidate.yellow_count < best.yellow_count)
            or (candidate.red_count == best.red_count and candidate.yellow_count == best.yellow_count
                and candidate.target_deviation < best.target_deviation)
            or (candidate.red_count == best.red_count and candidate.yellow_count == best.yellow_count
                and candidate.target_deviation == best.target_deviation and candidate.movement < best.movement) then
            best = candidate
        end
    end

    consider(min_cargo_1)
    for cargo_1 = math.ceil(min_cargo_1 / 100) * 100, max_cargo_1, 100 do
        consider(cargo_1)
    end
    consider(max_cargo_1)

    return { cargo_1 = best.cargo_1, cargo_2 = best.cargo_2 }
end

function Loadout.preset(percent, random_fn)
    local rand = random_fn or math.random
    if percent <= 0 then
        return { zone_1 = 0, zone_2 = 0, zone_4 = 0, zone_5 = 0, zone_6 = 0, cargo_1 = 0, cargo_2 = 0, kitchens = 0 }
    elseif percent >= 100 then
        return { zone_1 = 18, zone_2 = 44, zone_4 = 48, zone_5 = 42, zone_6 = 14 }
    elseif percent == 25 then
        return {
            zone_1 = rand(3, 6),
            zone_2 = rand(8, 14),
            zone_4 = rand(9, 15),
            zone_5 = rand(7, 13),
            zone_6 = rand(2, 6),
            cargo_1 = math.ceil(rand(1000, 3000) * 0.01) * 100,
            cargo_2 = math.ceil(rand(0, 600) * 0.01) * 100,
            kitchens = math.ceil(rand(0, 200) * 0.01) * 100,
        }
    elseif percent == 50 then
        return {
            zone_1 = rand(7, 11),
            zone_2 = rand(19, 25),
            zone_4 = rand(21, 27),
            zone_5 = rand(18, 24),
            zone_6 = rand(5, 9),
            cargo_1 = math.ceil(rand(2500, 4000) * 0.01) * 100,
            cargo_2 = math.ceil(rand(0, 900) * 0.01) * 100,
            kitchens = math.ceil(rand(0, 200) * 0.01) * 100,
        }
    end

    return {
        zone_1 = rand(12, 16),
        zone_2 = rand(30, 36),
        zone_4 = rand(33, 39),
        zone_5 = rand(29, 35),
        zone_6 = rand(8, 12),
        cargo_1 = math.ceil(rand(3500, 4500) * 0.01) * 100,
        cargo_2 = math.ceil(rand(0, 900) * 0.01) * 100,
        kitchens = math.ceil(rand(0, 200) * 0.01) * 100,
    }
end

return Loadout
