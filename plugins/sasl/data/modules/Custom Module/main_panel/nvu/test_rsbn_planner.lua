-- Plain-Lua tests for the NVU RSBN correction beacon planner.
-- luajit "plugins/sasl/data/modules/Custom Module/main_panel/nvu/test_rsbn_planner.lua"

local source = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/")
local P = dofile((source:gsub("test_rsbn_planner.lua$", "rsbn_planner.lua")))
local aircraft_root = source:gsub("plugins/sasl/.*$", "")

local function near(actual, expected, epsilon, message)
    if math.abs(actual - expected) > (epsilon or 0.0001) then
        error(string.format("%s expected=%s actual=%s", message or "near", expected, actual), 2)
    end
end

local function equal(actual, expected, message)
    if actual ~= expected then error((message or "equal") .. " expected=" .. tostring(expected) .. " actual=" .. tostring(actual), 2) end
end

local function truthy(value, message)
    if not value then error(message or "expected truthy", 2) end
end

-- Point at distance/bearing, for synthetic beacons.
local function dest(lat, lon, brg, km)
    local d, b = km / 6371.0, math.rad(brg)
    local p1, l1 = math.rad(lat), math.rad(lon)
    local p2 = math.asin(math.sin(p1) * math.cos(d) + math.cos(p1) * math.sin(d) * math.cos(b))
    local l2 = l1 + math.atan2(math.sin(b) * math.sin(d) * math.cos(p1), math.cos(d) - math.sin(p1) * math.sin(p2))
    return math.deg(p2), math.deg(l2)
end

local function leg(lat1, lon1, lat2, lon2, alt_ft)
    return { startLat = lat1, startLon = lon1, endLat = lat2, endLon = lon2, avgAltFt = alt_ft or 33000 }
end

-- Beacon on the track 46.2 km short of the leg-end ППМ.
do
    local l = leg(55.0, 37.0, 54.0, 37.0)
    local blat, blon = dest(54.0, 37.0, 0, 46.2)
    local c = P.correction(l, { lat = blat, lon = blon })
    near(c.zm, 0, 0.05, "on-track Zрм")
    near(c.sm, -46.2, 0.05, "Sрм short of the ППМ is negative")
    near(c.s_rp, c.leg_km - 46.2, 0.05, "Sрп to the leg-start ППМ")
    near(c.a_ppm, 0, 0.01, "azimuth beacon -> leg-start ППМ")
    near(c.uk, 180, 0.01, "ИЗПУ of a meridian leg")
end

-- Table 1, row 4 (Каменка, маяк Внуково): beacon on the track extension 46.2 km
-- behind the leg-start ППМ, "На ППМ" A = 203°, Sрп = 46.2 = the row's own ППМ.
do
    local l = leg(55.0, 37.0, 54.0, 37.0)
    local blat, blon = dest(55.0, 37.0, 0, 46.2)
    local c = P.correction(l, { lat = blat, lon = blon })
    near(c.zm, 0, 0.05, "on-track Zрм")
    near(c.s_rp, 46.2, 0.05, "Sрп to the leg-start ППМ")
    near(c.a_ppm, 180, 0.01, "azimuth beacon -> leg-start ППМ")
    near(c.sm, -(c.leg_km + 46.2), 0.05, "Sм from the leg end")
end

-- Методика §2.3 worked example (pp. 13-15): ППМ1 45°01' 33°59', ППМ2 47°00' 37°00',
-- beacon 46°50' 35°25'. Book: ИЗПУ 46°32', Zрм 70, Sрм1 221, Аппм 209°00', Sппм 230
-- (slide-rule precision; its Арм step rounds ctg to 1.883).
do
    local l = leg(45 + 1 / 60, 33 + 59 / 60, 47.0, 37.0)
    local c = P.correction(l, { lat = 46 + 50 / 60, lon = 35 + 25 / 60 })
    near(c.uk, 46 + 32 / 60, 0.05, "ИЗПУ")
    near(c.zm, -70, 2.0, "Zрм (beacon left)")
    near(c.leg_km + c.sm, 221, 1.5, "Sрм1")
    near(c.a_ppm, 209, 0.5, "Аппм to ППМ1")
    near(c.s_rp, 230, 1.0, "Sппм to ППМ1")
end

-- Zрм sign: right of course positive, left negative (РЛЭ / XNVU).
do
    local l = leg(55.0, 37.0, 55.0, 40.0) -- eastbound
    local rlat, rlon = dest(55.0, 38.5, 180, 40)
    local llat, llon = dest(55.0, 38.5, 0, 40)
    truthy(P.correction(l, { lat = rlat, lon = rlon }).zm > 0, "beacon right of course")
    truthy(P.correction(l, { lat = llat, lon = llon }).zm < 0, "beacon left of course")
    truthy(P.correction(l, { lat = rlat, lon = rlon }).sm < 0, "abeam mid-leg is short of the ППМ")
end

-- Zрм sign holds in both hemispheres and on the equator, for any leg direction.
do
    for _, lat in ipairs({ 55, 10, 0.5, 0, -0.5, -10, -34, -55 }) do
        for _, crs in ipairs({ 0, 45, 90, 180, 270, 315 }) do
            local slat, slon = dest(lat, 20, crs + 180, 100)
            local elat, elon = dest(lat, 20, crs, 100)
            local l = leg(slat, slon, elat, elon)
            local tag = string.format(" (lat %g, course %g)", lat, crs)
            local rlat, rlon = dest(lat, 20, crs + 90, 40)
            local llat, llon = dest(lat, 20, crs - 90, 40)
            local r = P.correction(l, { lat = rlat, lon = rlon })
            near(r.zm, 40, 0.05, "Zрм right of course" .. tag)
            near(r.sm, -100, 0.05, "Sрм abeam mid-leg" .. tag)
            near(P.correction(l, { lat = llat, lon = llon }).zm, -40, 0.05, "Zрм left of course" .. tag)
        end
    end
end

-- ИЗПУ follows the beacon's meridian, not the ППМ's: east-west leg at 55N.
do
    local l = leg(55.0, 30.0, 55.0, 40.0)
    local c_w = P.correction(l, { lat = 54.5, lon = 30.0 })
    local c_e = P.correction(l, { lat = 54.5, lon = 40.0 })
    truthy(c_w.uk < c_e.uk, "map angle grows eastward along a great circle heading east")
    truthy(math.abs((c_e.uk - c_w.uk) - 10 * math.sin(math.rad(55))) < 0.6, "convergence ~ dλ·sinφ")
end

-- Reception: low legs do not reach a 300 km beacon, cruise legs do.
do
    near(P.reception_km(10100, 150), 350, 0.001, "envelope cap at cruise")
    truthy(P.reception_km(600, 150) < 160, "horizon at 600 m")
    local blat, blon = dest(55.0, 37.0, 90, 300)
    local high = leg(55.0, 37.0, 55.0, 36.0, 33000)
    local low = leg(55.0, 37.0, 55.0, 36.0, 2000)
    truthy(P.evaluate(high, { lat = blat, lon = blon, alt = 150 }) ~= nil, "cruise leg in reception")
    equal(P.evaluate(low, { lat = blat, lon = blon, alt = 150 }), nil, "low leg out of reception")
end

-- Fix error is smallest at a moderate stand-off, not overhead.
do
    local h = 10
    truthy(P.fix_error_km(100, h) < P.fix_error_km(35, h), "100 km beats 35 km at FL330")
    truthy(P.fix_error_km(100, h) < P.fix_error_km(300, h), "100 km beats 300 km")
end

-- No geometry (legs typed by hand or loaded without coordinates): no choice.
do
    local r = P.plan({ { NAME = "X", S = 100, DTK = 90 } }, { { lat = 55, lon = 37, channel = 1, id = "A" } })
    equal(#r[1].candidates, 0, "no candidates without geometry")
    equal(r[1].choice, nil, "no choice without geometry")
end

-- Continuity: two equal beacons -> the plan does not ping-pong between them.
do
    local legs = {}
    for i = 0, 3 do
        legs[#legs + 1] = leg(55.0, 37.0 + i, 55.0, 38.0 + i)
    end
    local a_lat, a_lon = dest(55.0, 38.0, 180, 100)
    local b_lat, b_lon = dest(55.0, 40.0, 0, 100)
    local r = P.plan(legs, {
        { lat = a_lat, lon = a_lon, channel = 1, id = "A", alt = 100 },
        { lat = b_lat, lon = b_lon, channel = 2, id = "B", alt = 100 },
    })
    local switches = 0
    for i = 2, #r do
        if r[i].choice.key ~= r[i - 1].choice.key then switches = switches + 1 end
    end
    truthy(switches <= 1, "at most one channel change, got " .. switches)
end

-- Pinned leg keeps the crew's choice.
do
    local l = leg(55.0, 37.0, 55.0, 39.0)
    local a_lat, a_lon = dest(55.0, 38.0, 180, 100)
    local b_lat, b_lon = dest(55.0, 38.0, 0, 250)
    local beacons = {
        { lat = a_lat, lon = a_lon, channel = 1, id = "A", alt = 100 },
        { lat = b_lat, lon = b_lon, channel = 2, id = "B", alt = 100 },
    }
    equal(P.plan({ l }, beacons)[1].choice.key, "1|A", "best beacon by default")
    equal(P.plan({ l }, beacons, { pinned = { "2|B" } })[1].choice.key, "2|B", "pinned beacon")
end

-- Real database: Moscow - Mineralnye Vody, the Методика's Table 1 route. The book
-- corrects on Vnukovo out of Moscow and on Voronezh in the middle of the route.
do
    local f = assert(io.open(aircraft_root .. "rsbn.dat", "r"), "rsbn.dat")
    local beacons = {}
    for line in f:lines() do
        local ch, name, code, _, lat, lon, elev = line:match("^(%d+)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)")
        if ch then
            beacons[#beacons + 1] = { channel = tonumber(ch), name = name, id = code,
                lat = tonumber(lat), lon = tonumber(lon), alt = tonumber(elev) }
        end
    end
    f:close()
    truthy(#beacons > 100, "rsbn.dat loaded")

    local route = {
        { 55.972, 37.415 }, -- Шереметьево
        { 55.30, 37.60 },
        { 54.60, 38.10 },
        { 53.80, 38.60 },
        { 52.90, 39.00 }, -- Задонск area
        { 51.80, 39.40 }, -- Воронеж
        { 50.40, 40.10 },
        { 48.40, 41.30 }, -- Морозовск area
        { 46.50, 42.30 },
        { 44.225, 43.082 }, -- Минеральные Воды
    }
    local legs = {}
    for i = 1, #route - 1 do
        legs[i] = leg(route[i][1], route[i][2], route[i + 1][1], route[i + 1][2], i == 1 and 15000 or 33000)
    end
    local r = P.plan(legs, beacons)
    local names, switches = {}, 0
    for i, row in ipairs(r) do
        truthy(row.choice, "leg " .. i .. " has a beacon")
        local rec = P.to_record(row.choice)
        truthy(math.abs(rec.sm) <= P.S_LIMIT_KM and math.abs(rec.zm) <= P.Z_LIMIT_KM, "counter limits leg " .. i)
        names[i] = rec.name
        if i > 1 and row.choice.key ~= r[i - 1].choice.key then switches = switches + 1 end
        print(string.format("%d  %-22s ch%02d  ИЗПУ %6.1f  Z %7.1f  S %7.1f  A %5.1f  Sрп %6.1f  fix S %7.1f  cov %3.0f%%",
            i, rec.name, rec.channel, rec.uk, rec.zm, rec.sm, rec.a_ppm, rec.s_rp, rec.fix_s, rec.coverage * 100))
    end
    local first = r[1].choice.beacon
    truthy(P.distance_km(route[1][1], route[1][2], first.lat, first.lon) < 200,
        "a Moscow-area beacon out of Sheremetyevo, got " .. names[1])
    truthy(switches <= 3, "beacons are kept over consecutive legs, got " .. switches .. " changes")
end

print("test_rsbn_planner: OK")
