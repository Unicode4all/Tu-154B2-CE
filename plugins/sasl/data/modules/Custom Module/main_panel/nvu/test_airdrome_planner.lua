-- Plain-Lua tests for the PA-3 Airdrome-mode NVU settings planner.
-- luajit "plugins/sasl/data/modules/Custom Module/main_panel/nvu/test_airdrome_planner.lua"

local source = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")
local P = dofile((source:gsub("test_airdrome_planner.lua$", "airdrome_planner.lua")))

local function near(actual, expected, epsilon, message)
    if math.abs(actual - expected) > (epsilon or 0.0001) then
        error(string.format("%s expected=%s actual=%s", message or "near", expected, actual), 2)
    end
end

local function equal(actual, expected, message)
    if actual ~= expected then error((message or "equal") .. " expected=" .. tostring(expected) .. " actual=" .. tostring(actual), 2) end
end

local function leg(a, b)
    return { startLat = a[1], startLon = a[2], endLat = b[1], endLon = b[2] }
end

equal(P.format_course(137.6), "137°36'", "tenths of a degree are not minutes")
equal(P.format_course(137.57361675208), "137°34'", "runway ZPU in degrees and minutes")
equal(P.format_course(8 + 5 / 60), "008°05'", "pad degrees and minutes")
equal(P.format_course(182.9999), "183°00'", "minute carry")
equal(P.format_course(359.9999), "000°00'", "carry across north")
equal(P.format_course(-90), "270°00'", "normalize negative course")
equal(P.format_course(137.57361675208, true), "137.34", "keyboard input keeps DDD.mm")
near(P.parse_course("137.34"), 137 + 34 / 60, 1e-10, "DDD.mm input becomes decimal degrees")
near(P.parse_course("076.32"), 76 + 32 / 60, 1e-10, "leading-zero course input")
near(P.parse_course("137.3"), 137.5, 1e-10, "single digit is tens of minutes")
near(P.parse_course("137"), 137, 1e-10, "whole degree input")
near(P.parse_course("360.00"), 0, 1e-10, "north input")
for _, value in ipairs { "137.60", "137.99", "360.01", "361", "137.345", "bad", "-1", "" } do
    equal(P.parse_course(value), nil, "invalid course " .. value)
end

-- Designators
equal(P.reciprocal("RW14R"), "RW32L", "14R")
equal(P.reciprocal("RW09"), "RW27", "09")
equal(P.reciprocal("RW36C"), "RW18C", "36C")
equal(P.reciprocal("18"), "36", "18")
equal(P.reciprocal("RWXX"), nil, "bad id")

-- Northbound runway 3 km long at 55N, 10° west variation (magnetic = true + 10)
local C = { 55.0, 37.0 }
local thrLat, thrLon = P.destination(C[1], C[2], 180, 1.5)
local farLat, farLon = P.destination(C[1], C[2], 0, 1.5)
local rwy = { thrLat = thrLat, thrLon = thrLon, farLat = farLat, farLon = farLon, magvar = 10 }

do
    local f = P.runway_frame(rwy)
    near(f.lat, C[1], 1e-6, "centre lat")
    near(f.lon, C[2], 1e-6, "centre lon")
    near(f.true_course, 0, 1e-6, "true landing course")
    near(f.mk_pos, 10, 1e-6, "МКпос = true + west variation")
    near(f.length_km, 3, 1e-3, "length")
end

-- ППМ 40 km short of the centre and 5 km right of the landing course (east, flying north)
do
    local aLat, aLon = P.destination(C[1], C[2], 180, 40)
    local pLat, pLon = P.destination(aLat, aLon, 90, 5)
    local start = { P.destination(pLat, pLon, 270, 50) } -- inbound eastbound
    local legs = { leg(start, { pLat, pLon }), leg({ pLat, pLon }, { P.destination(C[1], C[2], 180, 12) }) }
    local r = P.plan(legs, rwy)
    equal(#r.points, 2, "both ППМ near the runway")
    local p = r.points[1]
    equal(p.leg, 1, "leg index")
    near(p.s, -40, 0.05, "S negative short of the runway centre")
    near(p.z, 5, 0.05, "Z positive right of the landing course")
    equal(r.entry, 1, "first ППМ in the 15-60 km band is the entry")
    -- Turn east -> onto the next leg (towards 12 km on the axis, i.e. left/north-west-ish)
    if not (p.turn < 0) then error("left turn onto the next leg expected") end
    near(r.points[2].s, -12, 0.05, "second ППМ S")
    near(r.points[2].z, 0, 0.05, "second ППМ on the axis")
    -- Last ППМ: inbound from 5 km right over 28 km, then onto the landing course
    near(r.points[2].turn, math.deg(math.atan(5 / 28)), 0.2, "last ППМ turns onto the landing course")
end

-- Left of course, beyond the runway (downwind abeam the far end)
do
    local pLat, pLon = P.destination(C[1], C[2], 270, 9)
    pLat, pLon = P.destination(pLat, pLon, 0, 4)
    local r = P.plan({ leg({ P.destination(pLat, pLon, 180, 30) }, { pLat, pLon }) }, rwy)
    near(r.points[1].z, -9, 0.05, "Z negative left of course")
    near(r.points[1].s, 4, 0.05, "S positive past the centre")
    equal(r.entry, nil, "nothing in the entry band (9.8 km)")
end

-- Z/S signs hold south of the equator and on it, for any landing course
do
    for _, lat in ipairs({ 0.5, 0, -0.5, -10, -34 }) do
        for _, crs in ipairs({ 0, 90, 200, 315 }) do
            local tag = string.format(" (lat %g, course %g)", lat, crs)
            local c = { lat, 20 }
            local t = { P.destination(c[1], c[2], crs + 180, 1.5) }
            local e = { P.destination(c[1], c[2], crs, 1.5) }
            local r_ = { thrLat = t[1], thrLon = t[2], farLat = e[1], farLon = e[2], magvar = 0 }
            -- 40 km short of the centre on the axis, then 5 km off it square to the course
            local aLat, aLon = P.destination(c[1], c[2], crs + 180, 40)
            local axis = P.runway_frame(r_).true_course
            local rLat, rLon = P.destination(aLat, aLon, axis + 90, 5)
            local lLat, lLon = P.destination(aLat, aLon, axis - 90, 5)
            local r = P.plan({ leg({ P.destination(rLat, rLon, axis + 90, 30) }, { rLat, rLon }),
                leg({ P.destination(lLat, lLon, axis - 90, 30) }, { lLat, lLon }) }, r_)
            near(r.points[1].z, 5, 0.05, "Z right of the landing course" .. tag)
            near(r.points[1].s, -40, 0.05, "S short of the centre" .. tag)
            near(r.points[2].z, -5, 0.05, "Z left of the landing course" .. tag)
            near(r.points[2].s, -40, 0.05, "S short of the centre, left" .. tag)
        end
    end
end

-- ЛУР: R = V^2 / (g tan 25°), 90° turn at 400 km/h -> R tan 45° = R
do
    local v = 400 / 3.6
    near(P.lur_km(90), v * v / (9.80665 * math.tan(math.rad(25))) / 1000, 1e-9, "ЛУР 90°")
    near(P.lur_km(0), 0, 1e-12, "no turn")
end

-- Far points are not offered; entry falls back to the nearest beyond the band
do
    local far = { P.destination(C[1], C[2], 200, 150) }
    local mid = { P.destination(C[1], C[2], 200, 80) }
    local r = P.plan({ leg(far, mid), leg(mid, { P.destination(C[1], C[2], 200, 70) }) }, rwy)
    equal(#r.points, 2, "150 km point dropped")
    equal(r.entry, 2, "nearest point beyond 60 km")
end

equal(P.plan({}, { thrLat = 1 }), nil, "unknown runway")

-- Leg frame: point 20 km south of an eastbound leg, 103 km short of its end
do
    local aLat, aLon = P.destination(C[1], C[2], 0, 20)
    local ipm = { P.destination(aLat, aLon, 90, 3) }
    local first = leg(ipm, { P.destination(ipm[1], ipm[2], 90, 100) })
    local f = P.leg_frame(first, C[1], C[2])
    near(f.z, 20, 0.1, "Z right of the leg")
    near(f.s, -103, 0.1, "S to the leg end")
    local R = dofile((source:gsub("test_airdrome_planner.lua$", "rsbn_planner.lua")))
    near(R.distance_km(f.lat, f.lon, aLat, aLon), 0, 0.2, "foot of the perpendicular")
    near(R.distance_km(f.lat, f.lon, first.endLat, first.endLon), 103, 0.1, "foot to the leg end")
    near(f.true_course, R.bearing_deg(f.lat, f.lon, first.endLat, first.endLon), 1e-9, "course at the foot")
    local x, y = f.toKm(C[1], C[2])
    near(x, 20, 0.1, "chart x = Z")
    near(y, 0, 1e-6, "chart y = 0 at the foot")
    x, y = f.toKm(first.endLat, first.endLon)
    near(x, 0, 1e-6, "leg end on the axis")
    near(y, 103, 0.1, "leg end 103 km up")
    local lat, lon = f.fromKm(-7, 140)
    x, y = f.toKm(lat, lon)
    near(x, -7, 0.01, "fromKm/toKm round trip Z, past the leg end")
    near(y, 140, 0.01, "fromKm/toKm round trip S, past the leg end")
    lat, lon = f.fromKm(12, -30)
    x, y = f.toKm(lat, lon)
    near(x, 12, 0.01, "round trip Z behind the foot")
    near(y, -30, 0.01, "round trip S behind the foot")
    equal(P.leg_frame({}, 0, 0), nil, "no geometry")
end

print("test_airdrome_planner: OK")
