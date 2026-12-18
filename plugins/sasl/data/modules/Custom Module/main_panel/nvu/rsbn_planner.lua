-- rsbn_planner.lua: choose the RSBN correction beacon for every NVU leg.
--
-- Follows the setup-data practice of "Методика расчета элементов полета самолета
-- Ту-154" (МГА, 1982), §2.3-2.4 and Table 1: one correction beacon per leg, given
-- as channel, ИЗПУ (map angle at the beacon's true meridian), Zрм, Sрм and the
-- beacon->ППМ azimuth/range ("На ППМ"); the same beacon is kept over consecutive
-- legs while it serves, and the next one is taken up as the route leaves its zone.
-- Limits are the РЛЭ ones also used by vn/vn_correction.lua: 10-350 km reception
-- (practical floor 30 km, overhead cone and slant range), and Sм/Zм must fit the
-- B-52 counters (S at most 950 km).
--
-- Pure Lua (no SASL) so it runs under the standalone LuaJIT tests. Geometry is the
-- XNVU calc_rsbn_corr convention (VN.api.rsbn_correction): Sм from the leg END,
-- negative short of it; Zм negative when the beacon is left of course.

local M = {}

M.MIN_KM = 30           -- practical reception floor (overhead cone, slant range)
M.MAX_KM = 350          -- RSBN-2 reception envelope
M.S_LIMIT_KM = 950      -- B-52 "S" counter
M.Z_LIMIT_KM = 500      -- B-52 "Z" counter
M.SAMPLE_KM = 10        -- spacing of reception checks along the leg
M.DEFAULT_ALT_M = 10100 -- planning altitude when the leg carries none

-- Fix error model (km, 1 sigma): azimuth 0.25°, range 0.2 km + 0.03 % D, and the
-- slant range the NVU takes as planar range. Its minimum sits near 100 km at
-- cruise altitude, matching the stand-off the crews use.
M.AZIMUTH_SIGMA_RAD = math.rad(0.25)
M.RANGE_SIGMA_KM = 0.2
M.RANGE_SIGMA_REL = 0.0003

-- Selection costs, in km of fix error: a leg with little reception is worth less,
-- every channel change costs the crew a retune, and a leg without any beacon is
-- far worse than a mediocre one.
M.COVERAGE_COST_KM = 1.5
M.SWITCH_COST_KM = 0.6
M.NONE_COST_KM = 25

local R_KM = 6371.0
local atan2 = math.atan2 or math.atan

local function nvec(lat, lon)
    local la, lo = math.rad(lat), math.rad(lon)
    local cl = math.cos(la)
    return cl * math.cos(lo), cl * math.sin(lo), math.sin(la)
end

local function to_latlon(x, y, z)
    return math.deg(atan2(z, math.sqrt(x * x + y * y))), math.deg(atan2(y, x))
end

function M.distance_km(lat1, lon1, lat2, lon2)
    local p1, p2 = math.rad(lat1), math.rad(lat2)
    local dp, dl = p2 - p1, math.rad(lon2 - lon1)
    local a = math.sin(dp / 2) ^ 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ^ 2
    return 2 * R_KM * atan2(math.sqrt(a), math.sqrt(1 - a))
end

function M.bearing_deg(lat1, lon1, lat2, lon2)
    local p1, p2 = math.rad(lat1), math.rad(lat2)
    local dl = math.rad(lon2 - lon1)
    local y = math.sin(dl) * math.cos(p2)
    local x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl)
    return (math.deg(atan2(y, x)) + 360) % 360
end

local function lerp_gc(lat1, lon1, lat2, lon2, f)
    local ax, ay, az = nvec(lat1, lon1)
    local bx, by, bz = nvec(lat2, lon2)
    local d = math.acos(math.max(-1, math.min(1, ax * bx + ay * by + az * bz)))
    if d < 1e-9 then
        return lat1, lon1
    end
    local s = math.sin(d)
    local wa, wb = math.sin((1 - f) * d) / s, math.sin(f * d) / s
    return to_latlon(wa * ax + wb * bx, wa * ay + wb * by, wa * az + wb * bz)
end
M.interpolate_gc = lerp_gc

function M.has_geometry(leg)
    return type(leg) == "table" and tonumber(leg.startLat) ~= nil and tonumber(leg.startLon) ~= nil and
        tonumber(leg.endLat) ~= nil and tonumber(leg.endLon) ~= nil
end

function M.key(beacon)
    return string.format("%s|%s", tostring(beacon.channel or ""), tostring(beacon.id or beacon.name or ""))
end

-- Beacon relative to the leg: the Table 1 columns.
--   sm, zm  - Sрм / Zрм (km), XNVU signs
--   uk      - ИЗПУ: leg direction at the beacon's true meridian (deg)
--   a_ppm   - azimuth from the beacon to the leg-start ППМ (true, deg)
--   s_rp    - beacon -> leg-start ППМ range (km); "На ППМ" in Table 1 is the
--             row's own ППМ, where the leg begins (§2.3 items 20-21)
--   d       - foot of the perpendicular as a fraction of the leg chord
function M.correction(leg, beacon)
    if not M.has_geometry(leg) then
        return nil
    end
    local p1x, p1y, p1z = nvec(leg.startLat, leg.startLon)
    local p2x, p2y, p2z = nvec(leg.endLat, leg.endLon)
    local prx, pry, prz = nvec(beacon.lat, beacon.lon)

    local vx, vy, vz = p2x - p1x, p2y - p1y, p2z - p1z
    local vrx, vry, vrz = prx - p1x, pry - p1y, prz - p1z
    local vdot = vx * vx + vy * vy + vz * vz
    if vdot <= 0 then
        return nil
    end

    local d = (vrx * vx + vry * vy + vrz * vz) / vdot
    local foot_lat, foot_lon = to_latlon(p1x + vx * d, p1y + vy * d, p1z + vz * d)

    local sm = M.distance_km(leg.endLat, leg.endLon, foot_lat, foot_lon)
    if d < 1.0 then
        sm = -sm
    end
    local zm = M.distance_km(beacon.lat, beacon.lon, foot_lat, foot_lon)
    -- Left of the leg: same side as the great-circle normal p1 x p2 (any hemisphere)
    local nx, ny, nz = p1y * p2z - p1z * p2y, p1z * p2x - p1x * p2z, p1x * p2y - p1y * p2x
    if nx * prx + ny * pry + nz * prz > 0 then
        zm = -zm
    end

    local m_lat, m_lon = to_latlon(vx + prx, vy + pry, vz + prz)
    return {
        sm = sm,
        zm = zm,
        uk = M.bearing_deg(beacon.lat, beacon.lon, m_lat, m_lon),
        a_ppm = M.bearing_deg(beacon.lat, beacon.lon, leg.startLat, leg.startLon),
        s_rp = M.distance_km(beacon.lat, beacon.lon, leg.startLat, leg.startLon),
        d = d,
        leg_km = M.distance_km(leg.startLat, leg.startLon, leg.endLat, leg.endLon),
    }
end

-- Line-of-sight reception range (4/3 earth radius), capped by the RSBN envelope.
function M.reception_km(alt_m, beacon_elev_m)
    local h = math.max(0, alt_m or 0)
    local hb = math.max(0, beacon_elev_m or 0) + 10 -- antenna mast
    return math.min(M.MAX_KM, 4.12 * (math.sqrt(h) + math.sqrt(hb)))
end

function M.fix_error_km(dist_km, height_km)
    local az = dist_km * M.AZIMUTH_SIGMA_RAD
    local rg = M.RANGE_SIGMA_KM + M.RANGE_SIGMA_REL * dist_km
    local slant = math.sqrt(dist_km * dist_km + height_km * height_km) - dist_km
    return math.sqrt(az * az + rg * rg + slant * slant)
end

local function leg_alt_m(leg, opts)
    local ft = tonumber(leg.avgAltFt)
    if ft and ft > 0 then
        return ft * 0.3048
    end
    return (opts and opts.alt_m) or M.DEFAULT_ALT_M
end

-- Reception along the leg. Returns nil when the beacon cannot serve the leg at all,
-- otherwise coverage (0..1), the best fix error and where it occurs (S to go).
function M.evaluate(leg, beacon, opts)
    local corr = M.correction(leg, beacon)
    if not corr or math.abs(corr.sm) > M.S_LIMIT_KM or math.abs(corr.zm) > M.Z_LIMIT_KM then
        return nil
    end

    local alt_m = leg_alt_m(leg, opts)
    local max_km = M.reception_km(alt_m, beacon.alt)
    local height_km = math.max(0, alt_m - (beacon.alt or 0)) / 1000
    local n = math.max(2, math.ceil(corr.leg_km / M.SAMPLE_KM) + 1)
    local usable, best_err, best_f = 0, nil, nil
    for i = 0, n - 1 do
        local f = i / (n - 1)
        local lat, lon = lerp_gc(leg.startLat, leg.startLon, leg.endLat, leg.endLon, f)
        local dist = M.distance_km(lat, lon, beacon.lat, beacon.lon)
        if dist >= M.MIN_KM and dist <= max_km then
            usable = usable + 1
            local err = M.fix_error_km(dist, height_km)
            -- Ties go to the later point: a fix closer to the ППМ serves the turn.
            if best_err == nil or err <= best_err then
                best_err, best_f = err, f
            end
        end
    end
    if usable == 0 then
        return nil
    end

    return {
        corr = corr,
        coverage = usable / n,
        best_err = best_err,
        fix_s = best_f >= 1 and 0 or -(1 - best_f) * corr.leg_km,
        reception_km = max_km,
        cost = best_err + M.COVERAGE_COST_KM * (1 - usable / n),
    }
end

-- Usable beacons for one leg, best first.
function M.candidates(leg, beacons, opts)
    local out = {}
    if not M.has_geometry(leg) then
        return out
    end
    local mid_lat, mid_lon = lerp_gc(leg.startLat, leg.startLon, leg.endLat, leg.endLon, 0.5)
    local reach = M.MAX_KM + M.distance_km(leg.startLat, leg.startLon, leg.endLat, leg.endLon) / 2
    for _, beacon in ipairs(beacons or {}) do
        if tonumber(beacon.lat) and tonumber(beacon.lon) and
            M.distance_km(mid_lat, mid_lon, beacon.lat, beacon.lon) <= reach then
            local ev = M.evaluate(leg, beacon, opts)
            if ev then
                ev.beacon = beacon
                ev.key = M.key(beacon)
                out[#out + 1] = ev
            end
        end
    end
    table.sort(out, function(a, b)
        if a.cost ~= b.cost then return a.cost < b.cost end
        return a.key < b.key
    end)
    return out
end

-- Whole-route choice: minimum total fix cost plus a retune cost per channel change
-- (Viterbi over legs). opts.pinned[i] = key forces the crew's choice on leg i.
-- Returns per-leg { candidates = {...}, choice = candidate or nil }.
function M.plan(legs, beacons, opts)
    opts = opts or {}
    local pinned = opts.pinned or {}
    local result = {}
    local states = {}

    for i, leg in ipairs(legs or {}) do
        local cands = M.candidates(leg, beacons, opts)
        result[i] = { candidates = cands }
        local list = {}
        local pin = pinned[i]
        for _, c in ipairs(cands) do
            if pin == nil or pin == c.key then
                list[#list + 1] = { key = c.key, cost = c.cost, cand = c }
            end
        end
        if #list == 0 then
            list[1] = { key = false, cost = M.NONE_COST_KM }
        end
        states[i] = list
    end

    local n = #states
    if n == 0 then
        return result
    end

    local total, back = {}, {}
    total[1] = {}
    for s, st in ipairs(states[1]) do
        total[1][s] = st.cost
    end
    for i = 2, n do
        total[i], back[i] = {}, {}
        for s, st in ipairs(states[i]) do
            local best, best_p
            for p, prev in ipairs(states[i - 1]) do
                local c = total[i - 1][p]
                if st.key and prev.key and st.key ~= prev.key then
                    c = c + M.SWITCH_COST_KM
                end
                if best == nil or c < best then
                    best, best_p = c, p
                end
            end
            total[i][s] = best + st.cost
            back[i][s] = best_p
        end
    end

    local s_best
    for s, c in ipairs(total[n]) do
        if s_best == nil or c < total[n][s_best] then
            s_best = s
        end
    end
    for i = n, 1, -1 do
        result[i].choice = states[i][s_best].cand
        if i > 1 then
            s_best = back[i][s_best]
        end
    end
    return result
end

-- Plain record stored on the NVU leg (saved with the plan JSON).
function M.to_record(cand, manual)
    local b, c = cand.beacon, cand.corr
    return {
        key = cand.key,
        channel = b.channel,
        id = b.id,
        name = b.name,
        lat = b.lat,
        lon = b.lon,
        elev = b.alt,
        sm = c.sm,
        zm = c.zm,
        uk = c.uk,
        a_ppm = c.a_ppm,
        s_rp = c.s_rp,
        fix_s = cand.fix_s,
        coverage = cand.coverage,
        manual = manual or nil,
    }
end

return M
