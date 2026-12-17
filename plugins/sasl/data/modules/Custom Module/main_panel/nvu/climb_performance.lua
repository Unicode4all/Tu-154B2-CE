-- Tu-154B-2 climb performance: distance, time and fuel from takeoff to an
-- altitude, ISA, calm wind, 760 mm Hg, all engines at nominal power.
--
-- Values are the tabulation in docs/pttu154_94eng.pdf, section 8.4 "Climb,
-- cruise and descent performance tables", p.142. The S/T/Q table there (printed
-- under a "Cruise performance" heading) is the МКр climb: its distances are
-- those of РЛЭ Ту-154Б кн.1, рис. 5.5-4 "Дальность при наборе высоты. Режим МКр"
-- (docs/Tu-154B_RLYE_kn1.pdf, p.5.133/5.134), climb at IAS 575 km/h to 9750 m,
-- then M 0.85 (РЛЭ 5.5.1.1 a). The T/Q-only table is the МД climb, IAS 550 km/h
-- to 9450 m, then M 0.8 (РЛЭ 5.5.1.1 б); it gives no distance.
-- The nomogram also has a temperature correction, which the tables do not.
local ClimbPerformance = {}

ClimbPerformance.MODE_MKR = "mkr"
ClimbPerformance.MODE_MD = "md"

-- Takeoff weight (t) -> rows of altitude (m), distance (km), time (min), fuel (kg)
local CLIMB_MKR = {
    [80] = {
        { alt = 6000,  s = 52,  t = 4.5,  q = 1190 },
        { alt = 7200,  s = 70,  t = 6.0,  q = 1460 },
        { alt = 8100,  s = 88,  t = 7.3,  q = 1680 },
        { alt = 8600,  s = 100, t = 8.2,  q = 1830 },
        { alt = 9100,  s = 116, t = 9.3,  q = 1990 },
        { alt = 9600,  s = 136, t = 10.6, q = 2160 },
        { alt = 10100, s = 155, t = 12.0, q = 2330 },
        { alt = 10600, s = 181, t = 14.0, q = 2540 },
        { alt = 11100, s = 207, t = 15.5, q = 2730 },
        { alt = 11600, s = 238, t = 17.2, q = 2910 },
    },
    [90] = {
        { alt = 6000,  s = 59,  t = 5.0,  q = 1400 },
        { alt = 7200,  s = 81,  t = 7.2,  q = 1720 },
        { alt = 8100,  s = 100, t = 8.5,  q = 1960 },
        { alt = 8600,  s = 117, t = 9.6,  q = 2150 },
        { alt = 9100,  s = 134, t = 10.8, q = 2320 },
        { alt = 9600,  s = 156, t = 12.4, q = 2520 },
        { alt = 10100, s = 184, t = 14.2, q = 2750 },
        { alt = 10600, s = 209, t = 16.0, q = 2960 },
        { alt = 11100, s = 237, t = 18.0, q = 3190 },
    },
    [98] = {
        { alt = 6000,  s = 61,  t = 5.5,  q = 1430 },
        { alt = 7200,  s = 85,  t = 7.3,  q = 1750 },
        { alt = 8100,  s = 108, t = 9.0,  q = 2040 },
        { alt = 8600,  s = 124, t = 10.0, q = 2210 },
        { alt = 9100,  s = 145, t = 11.5, q = 2430 },
        { alt = 9600,  s = 168, t = 13.0, q = 2630 },
        { alt = 10100, s = 198, t = 15.0, q = 2880 },
        { alt = 10600, s = 233, t = 17.3, q = 3170 },
    },
}

local CLIMB_MD = {
    [80] = {
        { alt = 6000,  t = 4.7,  q = 1120 },
        { alt = 7200,  t = 6.3,  q = 1370 },
        { alt = 8100,  t = 7.7,  q = 1590 },
        { alt = 8600,  t = 8.6,  q = 1720 },
        { alt = 9100,  t = 9.6,  q = 1850 },
        { alt = 9600,  t = 10.6, q = 1980 },
        { alt = 10100, t = 11.7, q = 2120 },
        { alt = 10600, t = 13.0, q = 2280 },
        { alt = 11100, t = 15.0, q = 2470 },
        { alt = 11600, t = 16.8, q = 2660 },
    },
    [90] = {
        { alt = 6000,  t = 5.5,  q = 1310 },
        { alt = 7200,  t = 7.4,  q = 1630 },
        { alt = 8100,  t = 9.0,  q = 1880 },
        { alt = 8600,  t = 10.0, q = 2020 },
        { alt = 9100,  t = 11.0, q = 2170 },
        { alt = 9600,  t = 12.3, q = 2320 },
        { alt = 10100, t = 13.7, q = 2500 },
        { alt = 10600, t = 15.5, q = 2710 },
        { alt = 11100, t = 18.0, q = 2980 },
    },
    [98] = {
        { alt = 6000,  t = 5.9,  q = 1400 },
        { alt = 7200,  t = 8.0,  q = 1760 },
        { alt = 8100,  t = 9.5,  q = 2030 },
        { alt = 8600,  t = 13.6, q = 2210 },
        { alt = 9100,  t = 14.7, q = 2370 },
        { alt = 9600,  t = 16.0, q = 2550 },
        { alt = 10100, t = 17.6, q = 2740 },
        { alt = 10600, t = 20.0, q = 2990 },
    },
}

local WEIGHTS = { 80, 90, 98 }

-- Lower row, upper row, fraction between them; the flag is false when alt_m
-- is outside the table (the result is then the end row).
local function altitude_bracket(tbl, alt_m)
    if alt_m < tbl[1].alt then
        return tbl[1], tbl[1], 0, false
    end
    if alt_m > tbl[#tbl].alt then
        return tbl[#tbl], tbl[#tbl], 0, false
    end
    for i = 1, #tbl - 1 do
        if alt_m <= tbl[i + 1].alt then
            return tbl[i], tbl[i + 1], (alt_m - tbl[i].alt) / (tbl[i + 1].alt - tbl[i].alt), true
        end
    end
    return tbl[#tbl], tbl[#tbl], 0, true
end

local function weight_bracket(weight_t)
    if weight_t < WEIGHTS[1] then
        return WEIGHTS[1], WEIGHTS[1], 0, false
    end
    if weight_t > WEIGHTS[#WEIGHTS] then
        return WEIGHTS[#WEIGHTS], WEIGHTS[#WEIGHTS], 0, false
    end
    for i = 1, #WEIGHTS - 1 do
        if weight_t <= WEIGHTS[i + 1] then
            return WEIGHTS[i], WEIGHTS[i + 1], (weight_t - WEIGHTS[i]) / (WEIGHTS[i + 1] - WEIGHTS[i]), true
        end
    end
    return WEIGHTS[#WEIGHTS], WEIGHTS[#WEIGHTS], 0, true
end

-- Climb from takeoff to alt_m at takeoff weight weight_t (tons).
-- Returns { s = km or nil, t = min, q = kg, in_range = bool }; outside the
-- tabulated altitudes or weights the nearest row is used and in_range is false.
function ClimbPerformance.lookup(alt_m, weight_t, mode)
    alt_m = tonumber(alt_m) or 0
    weight_t = tonumber(weight_t) or 0
    local data = mode == ClimbPerformance.MODE_MD and CLIMB_MD or CLIMB_MKR
    local w1, w2, wf, weight_ok = weight_bracket(weight_t)
    local lo1, hi1, f1, alt_ok1 = altitude_bracket(data[w1], alt_m)
    local lo2, hi2, f2, alt_ok2 = altitude_bracket(data[w2], alt_m)
    -- Altitude first within each weight column, then between the two weights.
    -- A key missing from the table (МД distance) gives nil.
    local function value(key)
        if lo1[key] == nil then
            return nil
        end
        local v1 = lo1[key] + (hi1[key] - lo1[key]) * f1
        local v2 = lo2[key] + (hi2[key] - lo2[key]) * f2
        return v1 + (v2 - v1) * wf
    end
    return {
        s = value("s"),
        t = value("t"),
        q = value("q"),
        in_range = weight_ok and alt_ok1 and alt_ok2,
    }
end

-- Highest tabulated altitude reachable at both bracketing weights.
function ClimbPerformance.max_altitude(weight_t, mode)
    local data = mode == ClimbPerformance.MODE_MD and CLIMB_MD or CLIMB_MKR
    local w1, w2 = weight_bracket(tonumber(weight_t) or 0)
    return math.min(data[w1][#data[w1]].alt, data[w2][#data[w2]].alt)
end

return ClimbPerformance
