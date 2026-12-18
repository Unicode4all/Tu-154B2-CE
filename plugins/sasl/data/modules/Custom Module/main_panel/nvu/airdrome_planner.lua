-- airdrome_planner.lua: NVU settings for the PA-3 "Аэродр." mode (РЛЭ Ту-154Б кн.1 §4.3.13.2).
--
-- In the aerodrome area the NVU counts Z/S from the centre of the landing runway along the
-- landing direction, and the PA-3 airport chart is drawn in that frame. Two crew methods:
--   (4) short legs: the runway centre is the end point of the short legs; set МКпос and
--       Z = S = 0 on the free indicators and force the changeover (ЛУР "Принуд.") 35-40 km out.
--   (5) entry over a route ППМ: the ППМ's Z and S are precomputed from the runway centre and
--       the landing direction; set them with МКпос on the free indicators and force the
--       changeover when the distance to that ППМ equals the ЛУР. Switch the PA-3 to "Аэродр."
--       30-40 km from the aerodrome.
-- This module does the precomputation for (5) on every route ППМ near the arrival runway.
--
-- Pure Lua (no SASL) so it runs under the standalone LuaJIT tests. Geometry is the XNVU leg
-- convention through rsbn_planner.correction: S from the runway centre, negative short of it;
-- Z positive right of the landing course.

local rsbn_planner
if rawget(_G, "request") then
    rsbn_planner = request("main_panel/nvu/rsbn_planner.lua")
else
    local source = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")
    rsbn_planner = dofile((source:gsub("airdrome_planner.lua$", "rsbn_planner.lua")))
end

local M = {}

M.MAX_KM = 120        -- ППМ farther than this from the runway centre are not offered
M.MIN_KM = 8          -- closer ППМ are on the final, too late to enter the aerodrome frame
M.ENTRY_MAX_KM = 60   -- preferred entry: the first ППМ within this range ...
M.ENTRY_MIN_KM = 15   -- ... and not closer than this
M.SPEED_KMH = 400     -- planning speed in the aerodrome area
M.BANK_DEG = 25       -- same bank as the in-flight ЛУР (vn/vn_lur.lua)
M.SWITCH_KM = { 35, 40 } -- method (4) changeover distance (РЛЭ)
M.PA3_KM = { 30, 40 }    -- PA-3 "Маршр.-Аэродр." to "Аэродр."

local function norm360(a)
    return (a % 360 + 360) % 360
end

-- Display degrees/minutes; use DDD.mm while typing (the fractional digits are arcminutes).
function M.format_course(degrees, for_input)
    local minutes = math.floor(norm360(degrees) * 60 + 0.5)
    return string.format(for_input and "%03d.%02d" or "%03d°%02d'", math.floor(minutes / 60) % 360, minutes % 60)
end

function M.parse_course(value)
    local text = tostring(value or ""):match("^%s*(.-)%s*$")
    local degrees, minutes = text:match("^(%d%d?%d?)%.(%d%d?)$")
    if not degrees then degrees, minutes = text:match("^(%d%d?%d?)$"), "00" end
    if not degrees then return nil end
    degrees, minutes = tonumber(degrees), tonumber(#minutes == 1 and (minutes .. "0") or minutes)
    if minutes >= 60 or degrees > 360 or (degrees == 360 and minutes ~= 0) then return nil end
    return (degrees + minutes / 60) % 360
end

local function delta(a, b)
    return (a - b + 540) % 360 - 180
end

-- Point at distance/bearing on the sphere.
function M.destination(lat, lon, brg, km)
    local d, b = km / 6371.0, math.rad(brg)
    local p1, l1 = math.rad(lat), math.rad(lon)
    local p2 = math.asin(math.sin(p1) * math.cos(d) + math.cos(p1) * math.sin(d) * math.cos(b))
    local l2 = l1 + (math.atan2 or math.atan)(math.sin(b) * math.sin(d) * math.cos(p1),
        math.cos(d) - math.sin(p1) * math.sin(p2))
    return math.deg(p2), (math.deg(l2) + 540) % 360 - 180
end

-- Reciprocal runway designator: RW14R -> RW32L, 09 -> 27.
function M.reciprocal(id)
    local prefix, num, side = tostring(id or ""):upper():match("^(%a*)(%d%d?)([LRC]?)$")
    if not num then
        return nil
    end
    local n = (tonumber(num) + 17) % 36 + 1
    local opposite = { L = "R", R = "L", C = "C" }
    return string.format("%s%02d%s", prefix, n, opposite[side] or "")
end

-- Landing runway frame.
--   rwy = { thrLat, thrLon, farLat, farLon, magvar }, magvar west positive (X-Plane):
--   magnetic = true + magvar.
function M.runway_frame(rwy)
    if not (rwy and tonumber(rwy.thrLat) and tonumber(rwy.thrLon) and tonumber(rwy.farLat) and
            tonumber(rwy.farLon)) then
        return nil
    end
    local length = rsbn_planner.distance_km(rwy.thrLat, rwy.thrLon, rwy.farLat, rwy.farLon)
    if length < 0.3 then
        return nil
    end
    local course = rsbn_planner.bearing_deg(rwy.thrLat, rwy.thrLon, rwy.farLat, rwy.farLon)
    local cLat, cLon = M.destination(rwy.thrLat, rwy.thrLon, course, length / 2)
    -- Landing direction at the centre (the great circle turns along the runway)
    local trueCourse = norm360(rsbn_planner.bearing_deg(cLat, cLon, rwy.farLat, rwy.farLon))
    local sLat, sLon = M.destination(cLat, cLon, trueCourse + 180, 200)
    return {
        lat = cLat,
        lon = cLon,
        length_km = length,
        true_course = trueCourse,
        mk_pos = norm360(trueCourse + (tonumber(rwy.magvar) or 0)),
        -- Virtual leg ending at the runway centre along the landing course
        leg = { startLat = sLat, startLon = sLon, endLat = cLat, endLon = cLon },
    }
end

-- Course flown at the end (end = true) or start of a leg, true degrees.
local function leg_course(leg, at_end)
    if at_end then
        return norm360(rsbn_planner.bearing_deg(leg.endLat, leg.endLon, leg.startLat, leg.startLon) + 180)
    end
    return rsbn_planner.bearing_deg(leg.startLat, leg.startLon, leg.endLat, leg.endLon)
end

function M.lur_km(turn_deg, speed_kmh, bank_deg)
    local v = (speed_kmh or M.SPEED_KMH) / 3.6
    local radius = v * v / (9.80665 * math.tan(math.rad(bank_deg or M.BANK_DEG))) / 1000
    return radius * math.tan(math.rad(math.min(math.abs(turn_deg), 179) / 2))
end

-- Settings for entering the aerodrome frame over each route ППМ (leg end) near the runway.
-- Returns { frame, points = { { leg, dist_km, s, z, turn, lur_km } }, entry = index into points }
-- or nil when the runway is unknown.
function M.plan(legs, rwy, opts)
    opts = opts or {}
    local frame = M.runway_frame(rwy)
    if not frame then
        return nil
    end
    local points = {}
    for i, leg in ipairs(legs or {}) do
        if rsbn_planner.has_geometry(leg) then
            local dist = rsbn_planner.distance_km(frame.lat, frame.lon, leg.endLat, leg.endLon)
            if dist >= M.MIN_KM and dist <= M.MAX_KM then
                local c = rsbn_planner.correction(frame.leg, { lat = leg.endLat, lon = leg.endLon })
                -- ЛУР of the turn at this ППМ: onto the next route leg, or the landing course
                local inbound = leg_course(leg, true)
                local nextLeg = legs[i + 1]
                local outbound = rsbn_planner.has_geometry(nextLeg) and leg_course(nextLeg, false) or
                    frame.true_course
                local turn = delta(outbound, inbound)
                points[#points + 1] = {
                    leg = i,
                    dist_km = dist,
                    s = c.sm,
                    z = c.zm,
                    turn = turn,
                    lur_km = M.lur_km(turn, opts.speed_kmh, opts.bank_deg),
                }
            end
        end
    end

    -- Entry ППМ: the first one inside the preferred band, else the nearest usable one
    local entry
    for k, p in ipairs(points) do
        if p.dist_km >= M.ENTRY_MIN_KM and p.dist_km <= M.ENTRY_MAX_KM then
            entry = k
            break
        end
    end
    if not entry then
        for k, p in ipairs(points) do
            if p.dist_km >= M.ENTRY_MIN_KM and (not entry or p.dist_km < points[entry].dist_km) then
                entry = k
            end
        end
    end
    return { frame = frame, points = points, entry = entry }
end

-- Point on the leg's great circle at S (km from the leg end, negative short of it) and the
-- leg's true course there
local function along_leg(leg, s)
    local course = leg_course(leg, true)
    local lat, lon = M.destination(leg.endLat, leg.endLon, course + 180, -s)
    if s < -0.1 then
        course = rsbn_planner.bearing_deg(lat, lon, leg.endLat, leg.endLon)
    elseif s > 0.1 then
        course = norm360(rsbn_planner.bearing_deg(lat, lon, leg.endLat, leg.endLon) + 180)
    end
    return lat, lon, norm360(course)
end

-- NVU frame of a leg at a point: the foot of the perpendicular from the point on the leg,
-- the leg's true course there, and the point's Z/S (S from the leg end, negative short of it).
-- toKm / fromKm map the частно-ортодромические Z/S of the leg, relative to the foot, to chart
-- x (Z, right) / y (along the leg): the departure chart is drawn in them for the first leg, so
-- the visir counting Z/S along that leg stays on the chart.
function M.leg_frame(leg, lat, lon)
    if not rsbn_planner.has_geometry(leg) then
        return nil
    end
    local c = rsbn_planner.correction(leg, { lat = lat, lon = lon })
    local s0 = c.sm
    local fLat, fLon, course = along_leg(leg, s0)
    return {
        lat = fLat,
        lon = fLon,
        true_course = course,
        z = c.zm,
        s = s0,
        toKm = function(pLat, pLon)
            local p = rsbn_planner.correction(leg, { lat = pLat, lon = pLon })
            return p.zm, p.sm - s0
        end,
        fromKm = function(x, y)
            local aLat, aLon, crs = along_leg(leg, s0 + y)
            return M.destination(aLat, aLon, crs + 90, x)
        end,
    }
end

return M
