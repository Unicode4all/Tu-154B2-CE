-- PA-3 airport chart model tests. Run with:
--   luajit main_panel/nvu/test_pa3_chart_model.lua            (from Custom Module)
--   local test = request("main_panel/nvu/test_pa3_chart_model.lua"); test.runAllTests()

local function ensure_request()
    if request then
        return
    end

    local source = debug.getinfo(1, "S").source:gsub("^@", "")
    local root = source:gsub("main_panel[/\\]nvu[/\\][^/\\]+$", "")
    local cache = {}
    function request(path)
        local full = root .. path
        if cache[full] == nil then
            cache[full] = dofile(full)
        end
        return cache[full]
    end
end

ensure_request()

local chart_model = request("main_panel/nvu/pa3_chart_model.lua")
local airport_meta = request("main_panel/nvu/airport_meta.lua")
local pa3_msa = request("main_panel/nvu/pa3_msa.lua")

local M = {}

local function assert_true(value, message)
    if not value then
        error(message or "assertion failed", 2)
    end
end

local function assert_eq(actual, expected, message)
    if actual ~= expected then
        error(string.format("%s expected=%s actual=%s", message or "assert_eq", tostring(expected), tostring(actual)), 2)
    end
end

local function assert_near(actual, expected, tolerance, message)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s expected=%s actual=%s", message or "assert_near", tostring(expected), tostring(actual)), 2)
    end
end

local T = { AIRPORT = 1, NDB = 2, VOR = 4, ILS = 8, LOC = 16, GS = 32, OM = 64, MM = 128, IM = 256, FIX = 512,
    DME = 1024, RSBN = 100 }

--------------------------------------------------------------------------------
-- Synthetic DME-arc ILS approach, modelled on UWUU ILS Y RWY 14R
--------------------------------------------------------------------------------

local KM_PER_DEG = 111.32

-- Point at a true bearing / distance (km) from a lat/lon, flat earth (good enough at 50 km)
local function offset(lat, lon, bearing, km)
    local b = math.rad(bearing)
    return lat + km * math.cos(b) / KM_PER_DEG,
        lon + km * math.sin(b) / (KM_PER_DEG * math.cos(math.rad(lat)))
end

local VOR_LAT, VOR_LON = 54.5600, 55.8800
local MAGVAR = -13 -- X-Plane convention, west positive: 13 deg east
local ARC_KM = 12.4 * 1.852

local function radialPoint(radialMag, km)
    return offset(VOR_LAT, VOR_LON, radialMag + 13, km)
end

local function arcPoints(fromRadial, toRadial)
    local points = {}
    local step = toRadial > fromRadial and 2 or -2
    for r = fromRadial, toRadial, step do
        local lat, lon = radialPoint(r, ARC_KM)
        points[#points + 1] = { lat = lat, lon = lon }
    end
    return points
end

local function makeScenario()
    -- Runway 14R: threshold NW of the VOR, landing course 138 mag
    local thrLat, thrLon = radialPoint(300, 3)
    local endLat, endLon = offset(thrLat, thrLon, 138 + 13, 3.2)
    local fafLat, fafLon = offset(thrLat, thrLon, 318 + 13, 9.1)
    local ifLat, ifLon = radialPoint(317, ARC_KM)
    local iafLat, iafLon = radialPoint(291, ARC_KM)

    local airport = {
        icao = "TEST", name = "Testgrad", lat = VOR_LAT, lon = VOR_LON, elevationFt = 450, magvar = MAGVAR,
        runways = { { id1 = "14R", lat1 = thrLat, lon1 = thrLon, id2 = "32L", lat2 = endLat, lon2 = endLon,
            width_m = 60 } },
        navaids = {
            { type = T.VOR, id = "RG", lat = VOR_LAT, lon = VOR_LON, freq = 11230 },
            { type = T.NDB, id = "P", lat = offset(thrLat, thrLon, 318 + 13, 1.2), lon = select(2, offset(thrLat, thrLon, 318 + 13, 1.2)), freq = 1215 },
            -- Locator of the parallel runway, 1.1 km off this final: not part of this approach
            { type = T.NDB, id = "R", lat = offset(thrLat, thrLon, 228 + 13, 1.1), lon = select(2, offset(thrLat, thrLon, 228 + 13, 1.1)), freq = 435 },
        },
        meta = { transitionAltitudeFt = 5000, transitionLevel = "FL070" },
    }

    local function leg(t)
        t.constraints = t.constraints or {}
        t.raw = t.raw or {}
        t.flags = t.flags or { routeType = t.raw.routeType }
        return t
    end
    local arcFlags = { arcCenter = { lat = VOR_LAT, lon = VOR_LON }, arcNavaid = "RG", arcRadiusNm = 12.4,
        arcStartIdent = "D291L" }
    local activeLegs = {
        leg { kind = "initial_fix", pathTerminator = "IF", fix = "D291L", role = "IAF",
            constraints = { altitudeDescriptor = "+", altitude1 = 5000, altitude1Raw = "05000" },
            raw = { routeType = "A", transitionIdent = "D291L" },
            geometry = { points = { { lat = iafLat, lon = iafLon } } } },
        leg { kind = "arc", pathTerminator = "AF", fix = "CF14R", navaid = "RG",
            constraints = { altitudeDescriptor = "+", altitude1 = 3000, altitude1Raw = "03000" },
            raw = { routeType = "A", transitionIdent = "D291L", rho = 12.4 },
            geometry = { points = arcPoints(291, 317), flags = arcFlags } },
        leg { kind = "initial_fix", pathTerminator = "IF", fix = "CF14R", role = "IF", navaid = "IPT",
            constraints = { altitudeDescriptor = "J", altitude1 = 3000, altitude1Raw = "03000" },
            raw = { routeType = "I" },
            geometry = { points = { { lat = ifLat, lon = ifLon } } } },
        leg { kind = "leg", pathTerminator = "CF", fix = "FF14R", role = "FAF", navaid = "IPT", course = 138,
            constraints = { altitudeDescriptor = "G", altitude1 = 2000, altitude1Raw = "02000", verticalAngle = -30 },
            raw = { routeType = "I" },
            geometry = { points = { { lat = ifLat, lon = ifLon }, { lat = fafLat, lon = fafLon } } } },
        leg { kind = "leg", pathTerminator = "CF", fix = "RW14R", role = "MAPt", navaid = "IPT", course = 138,
            constraints = { verticalAngle = -30 },
            raw = { routeType = "I" },
            geometry = { points = { { lat = fafLat, lon = fafLon }, { lat = thrLat, lon = thrLon } } } },
    }
    local d020Lat, d020Lon = radialPoint(20, ARC_KM)
    local transitions = {
        { ident = "D020L", legs = {
            leg { kind = "initial_fix", pathTerminator = "IF", fix = "D020L", role = "IAF",
                constraints = { altitudeDescriptor = "+", altitude1 = 7000, altitude1Raw = "FL070" },
                raw = { routeType = "A", transitionIdent = "D020L" },
                geometry = { points = { { lat = d020Lat, lon = d020Lon } } } },
            leg { kind = "arc", pathTerminator = "AF", fix = "CF14R", navaid = "RG",
                raw = { routeType = "A", transitionIdent = "D020L", rho = 12.4 },
                geometry = { points = arcPoints(20, -43), flags = { arcCenter = { lat = VOR_LAT, lon = VOR_LON },
                    arcNavaid = "RG", arcRadiusNm = 12.4, arcStartIdent = "D020L" } } },
        } },
    }
    local selection = {
        kind = "APPCH", ident = "I14RY", transition = "D291L", runway = "RW14R",
        procedure = { ident = "I14RY", kind = "APPCH" },
    }
    return {
        kind = "arrival", airport = airport, selection = selection, activeLegs = activeLegs,
        transitions = transitions, missedLegs = {}, thrElevFt = 372,
        threshold = { lat = thrLat, lon = thrLon }, msa = pa3_msa.lookup("UWUU", 450), navTypes = T,
    }
end

local function rectsOverlap(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

--------------------------------------------------------------------------------
-- Tests
--------------------------------------------------------------------------------

function M.testProcedureNames()
    local sel = { kind = "APPCH", ident = "I14RY", procedure = { ident = "I14RY" } }
    assert_eq(chart_model.procedureRunway(sel), "RW14R", "runway from ident")
    assert_eq(chart_model.procedureDisplayName(sel, "en"), "ILS Y RWY 14R", "en name")
    assert_eq(chart_model.procedureDisplayName(sel, "ru"), "ILS Y ВПП 14П", "ru name")
    assert_eq(chart_model.procedureDisplayName({ kind = "APPCH", ident = "D32L", procedure = {} }, "en"),
        "VOR/DME RWY 32L", "VOR/DME name")
    assert_eq(chart_model.procedureDisplayName({ kind = "SID", ident = "KARP1E", runway = "RW07", procedure = {} }, "en"),
        "KARP1E RWY 07", "SID name")
    assert_eq(chart_model.procedureDisplayName(nil, "en"), "PROCEDURE NOT SELECTED", "no procedure")
    local fpln = { procedures = { approach = sel, sid = { ident = "X" }, star = { ident = "Y" } } }
    assert_eq(chart_model.selectedProcedureForChart(fpln, "arrival"), sel, "arrival slot")
    assert_eq(chart_model.selectedProcedureForChart(fpln, "departure").ident, "X", "departure slot")
    assert_eq(chart_model.selectedProcedureForChart(fpln, "star").ident, "Y", "star slot")
end

function M.testMetricFirstAltitudes()
    local lines = chart_model.altitudeLines({ altitudeDescriptor = "+", altitude1 = 5000, altitude1Raw = "05000" }, 372, "en")
    assert_eq(lines[1], "1524 m (5000')", "metres first")
    assert_eq(lines[2], "or above", "qualifier")
    lines = chart_model.altitudeLines({ altitudeDescriptor = "+", altitude1 = 7000, altitude1Raw = "FL070" }, 372, "ru")
    assert_eq(lines[1], "2134 м (FL070)", "flight level in metres")
    assert_eq(lines[2], "и выше", "ru qualifier")
    assert_eq(#chart_model.altitudeLines({}, 372, "en"), 0, "no altitude")
end

function M.testFrequencies()
    assert_eq(chart_model.formatFrequency({ type = T.NDB, freq = 1215 }, T), "1215", "NDB kHz")
    assert_eq(chart_model.formatFrequency({ type = T.VOR, freq = 11230 }, T), "112.3", "VOR MHz")
    assert_eq(chart_model.formatFrequency({ type = T.VOR, freq = 11025 }, T), "110.25", "VOR 50 kHz step")
    assert_eq(chart_model.formatFrequency({ type = T.RSBN, freq = 35 }, T), "35", "RSBN channel")
end

function M.testFrameLandingCourseUp()
    local frame = chart_model.newFrame(54.5, 55.9, MAGVAR, 138)
    local lat, lon = offset(54.5, 55.9, 138 + 13, 10)
    local x, y = frame.toKm(lat, lon)
    assert_near(x, 0, 0.05, "landing course has no lateral offset")
    assert_near(y, 10, 0.05, "landing course points up")
    assert_near(frame.screenAngle(138), 90, 1e-9, "up course is screen up")
end

-- Departure chart in the first leg's NVU frame: the visir, counting Z/S along that leg, lands on the
-- aerodrome; the scroll mark is where S reaches 0 (the first ППМ)
function M.testDepartureLegFrame()
    local airdrome_planner = request("main_panel/nvu/airdrome_planner.lua")
    local opts = makeScenario()
    opts.kind = "departure"
    opts.activeLegs, opts.transitions = {}, {}
    local rw = opts.airport.runways[1]
    local cLat, cLon = (rw.lat1 + rw.lat2) / 2, (rw.lon1 + rw.lon2) / 2
    -- First leg 4 km north of the runway centre, running east (true 90) for 60 km from 5 km west of it
    local sLat, sLon = offset(cLat, cLon, 0, 4)
    sLat, sLon = offset(sLat, sLon, 270, 5)
    local eLat, eLon = offset(sLat, sLon, 90, 60)
    local leg1 = { startLat = sLat, startLon = sLon, endLat = eLat, endLon = eLon }
    opts.departureFrame = function(lat, lon) return airdrome_planner.leg_frame(leg1, lat, lon) end
    local model = chart_model.buildChart(opts)
    local L = model.layout
    local f = airdrome_planner.leg_frame(leg1, cLat, cLon)

    assert_near(L.upCourse, f.true_course + MAGVAR, 1e-9, "first leg's magnetic course up")
    local x, y = model.frame.toKm(cLat, cLon)
    assert_near(x, f.z, 0.05, "aerodrome off the tape axis by its Z")
    assert_near(y, 0, 0.05, "aerodrome level with the frame origin")
    assert_near(f.z, 4, 0.05, "aerodrome right of the eastbound leg")
    local sec = L.sections
    -- Same page order as an arrival: the tape meets the title and data first, then the radio
    -- aids, and the plan follows them
    assert_true(sec.header.y0 == 0 and sec.plan.y0 == (sec.aids and sec.aids.y1 or sec.header.y1),
        "header and available radio aids at the tape's start")
    assert_near(L.chartHeight, sec.plan.y1, 1e-6, "height ends at the top of the plan")
    opts.planExtend = 600
    local extended = chart_model.buildChart(opts).layout
    assert_near(extended.sections.plan.y1 - extended.sections.plan.y0,
        sec.plan.y1 - sec.plan.y0 + 600, 1e-6, "plan extended")
    assert_near(extended.originY, L.originY, 1e-6, "extension goes ahead; the aerodrome stays")
    opts.planExtend = nil
    assert_near(L.markY, L.originY - f.s * L.pxPerKm, 1e-9, "mark at S = 0")
    assert_near(L.markY - L.originY, 55 * L.pxPerKm, 0.1 * L.pxPerKm, "first ППМ 55 km ahead")
    local ex, ey = model.frame.toKm(eLat, eLon)
    assert_near(ex, 0, 0.05, "first ППМ on the tape axis")
    assert_near(ey, -f.s, 0.05, "first ППМ at the mark")

    -- SID helpers: a TF leg gets its magnetic track from the fixes, each fix before the first ППМ
    -- its NVU Z/S on the first leg
    local function sidLeg(t)
        t.constraints, t.raw = t.constraints or {}, t.raw or {}
        t.flags = { routeType = "5" }
        return t
    end
    local aLat, aLon = offset(cLat, cLon, 80, 20)
    local bLat, bLon = offset(aLat, aLon, 100, 30)
    opts.activeLegs = {
        sidLeg { kind = "initial_fix", pathTerminator = "IF", fix = "ALFA",
            geometry = { points = { { lat = aLat, lon = aLon } } } },
        sidLeg { kind = "leg", pathTerminator = "TF", fix = "BRAVO",
            geometry = { points = { { lat = aLat, lon = aLon }, { lat = bLat, lon = bLon } } } },
    }
    opts.selection = { kind = "SID", ident = "TEST1", runway = "RW14R", procedure = { ident = "TEST1", kind = "SID" } }
    model = chart_model.buildChart(opts)
    local texts = {}
    for _, label in ipairs(model.plan.labels) do
        for _, line in ipairs(label.block.lines) do texts[#texts + 1] = line.text end
    end
    for _, l in ipairs(model.plan.alongLabels or {}) do texts[#texts + 1] = l.text end
    local all = table.concat(texts, "\n")
    local fb = airdrome_planner.leg_frame(leg1, bLat, bLon)
    local zs = string.format("Z %+.1f  S %.1f", fb.z, fb.s)
    assert_true(all:find(zs, 1, true), "BRAVO NVU Z/S " .. zs .. ":\n" .. all)
    assert_true(all:find(string.format("%03d°", math.floor(100 + MAGVAR + 0.5) % 360), 1, true),
        "TF track, magnetic:\n" .. all)

    -- Arrival charts keep the mark at the runway centre
    local arrival = chart_model.buildChart(makeScenario()).layout
    assert_eq(arrival.markY, arrival.originY, "arrival mark at the frame origin")
end

-- A departure is a line off the aerodrome, so its plan is as long as the SID: cropping it to the
-- arrival page cut the end of the scheme off (UUEE KOGO3K RW24R: 144 km = 3 700 px at 1:500 000)
function M.testDeparturePlanHoldsTheWholeSid()
    local airdrome_planner = request("main_panel/nvu/airdrome_planner.lua")
    local opts = makeScenario()
    opts.kind = "departure"
    opts.transitions = {}
    local rw = opts.airport.runways[1]
    local cLat, cLon = (rw.lat1 + rw.lat2) / 2, (rw.lon1 + rw.lon2) / 2
    local endLat, endLon = offset(cLat, cLon, 90, 140)
    local leg1 = { startLat = cLat, startLon = cLon, endLat = endLat, endLon = endLon }
    opts.departureFrame = function(lat, lon) return airdrome_planner.leg_frame(leg1, lat, lon) end
    local function sidLeg(t)
        t.constraints, t.raw = t.constraints or {}, t.raw or {}
        t.flags = { routeType = "5" }
        return t
    end
    local function alongLeg(km)
        local lat, lon = offset(cLat, cLon, 90, km)
        return { lat = lat, lon = lon }
    end
    opts.activeLegs = {
        sidLeg { kind = "initial_fix", pathTerminator = "IF", fix = "ALFA", geometry = { points = { alongLeg(40) } } },
        sidLeg { kind = "leg", pathTerminator = "TF", fix = "BRAVO",
            geometry = { points = { alongLeg(40), alongLeg(90) } } },
        sidLeg { kind = "leg", pathTerminator = "TF", fix = "CHARLIE",
            geometry = { points = { alongLeg(90), alongLeg(140) } } },
    }
    opts.selection = { kind = "SID", ident = "LONG1", runway = "RW14R", procedure = { ident = "LONG1", kind = "SID" } }
    local model = chart_model.buildChart(opts)
    local plan = model.layout.sections.plan
    local L = model.layout

    assert_true(plan.y1 - plan.y0 > chart_model.LAYOUT.planMax, "plan takes the SID's height")
    assert_true(L.markY > plan.y0 and L.markY < plan.y1, "first ППМ on the page")
    assert_near(L.markY - L.originY, 140 * L.pxPerKm, 0.2 * L.pxPerKm, "first ППМ 140 km ahead of the aerodrome")
    assert_true(L.originY > plan.y0 and L.originY - plan.y0 < 40 * L.pxPerKm, "aerodrome near the bottom")
    for _, path in ipairs(model.plan.paths) do
        for _, point in ipairs(path.points) do
            assert_true(point.y > plan.y0 and point.y < plan.y1, "whole SID inside the plan")
        end
    end

    -- Longer than the departure page: cropped at the far end, the aerodrome stays
    local farLat, farLon = offset(cLat, cLon, 90, 300)
    leg1 = { startLat = cLat, startLon = cLon, endLat = farLat, endLon = farLon }
    opts.activeLegs[3].geometry.points = { alongLeg(90), { lat = farLat, lon = farLon } }
    model = chart_model.buildChart(opts)
    plan = model.layout.sections.plan
    assert_near(plan.y1 - plan.y0, chart_model.LAYOUT.planMaxExtended, 1, "plan capped at the extended page")
    assert_true(model.layout.originY > plan.y0 and model.layout.originY - plan.y0 < 40 * model.layout.pxPerKm,
        "crop keeps the aerodrome on the page")
    assert_true(model.layout.markY > plan.y1, "far end of the SID cropped, not the aerodrome")
end

-- An arrival with a STAR carries it: the STAR is drawn before the approach, the page takes the
-- scheme's length, and the profile stays the approach's own
function M.testArrivalCarriesTheStar()
    local opts = makeScenario()
    local rw = opts.airport.runways[1]
    local planner = request("main_panel/nvu/airdrome_planner.lua")
    local runwayFrame = planner.runway_frame { thrLat = rw.lat1, thrLon = rw.lon1,
        farLat = rw.lat2, farLon = rw.lon2, magvar = MAGVAR }
    -- A STAR down the extended centreline from 120 km out, joining the approach at its IF
    local function back(km)
        local lat, lon = planner.destination(runwayFrame.lat, runwayFrame.lon,
            runwayFrame.true_course + 180, km + runwayFrame.length_km / 2)
        return { lat = lat, lon = lon }
    end
    local entry, mid = back(120), back(70)
    local iafLat, iafLon = radialPoint(291, ARC_KM)
    local function starLeg(t)
        t.constraints, t.raw = t.constraints or {}, t.raw or {}
        t.flags = t.flags or { routeType = "5" }
        return t
    end
    opts.starIdent = "TEST1A"
    opts.starLegs = {
        starLeg { kind = "initial_fix", pathTerminator = "IF", fix = "ENTRY",
            constraints = { altitudeDescriptor = "+", altitude1 = 9000, altitude1Raw = "09000" },
            geometry = { points = { entry } } },
        starLeg { kind = "leg", pathTerminator = "TF", fix = "MIDLE",
            geometry = { points = { entry, mid } } },
        starLeg { kind = "leg", pathTerminator = "TF", fix = "D291L",
            geometry = { points = { mid, { lat = iafLat, lon = iafLon } } } },
    }
    local base = chart_model.buildChart(makeScenario())
    local model = chart_model.buildChart(opts)
    local L, plan = model.layout, model.layout.sections.plan

    assert_true(model.hasStar, "STAR on the arrival")
    assert_eq(model.header.procedure, "TEST1A / ILS Y RWY 14R", "STAR named before the approach")
    local starPaths = 0
    for _, path in ipairs(model.plan.paths) do
        if path.style == "star" then starPaths = starPaths + 1 end
    end
    assert_eq(starPaths, 2, "STAR legs drawn")
    local idents = {}
    for _, fix in ipairs(model.plan.fixes) do idents[fix.ident] = fix end
    assert_true(idents.ENTRY and idents.MIDLE, "STAR fixes on the plan")
    assert_true(idents.ENTRY.onStar, "STAR fix flagged")
    assert_true(plan.y1 - plan.y0 > chart_model.LAYOUT.planMax, "page takes the scheme's length")
    -- The STAR is flown into the approach, so it lies below the runway on the landing-course-up page
    assert_true(plan.y0 < L.originY - 100 * L.pxPerKm, string.format(
        "the STAR's entry is on the page: y0 %.0f, originY %.0f, planH %.0f", plan.y0, L.originY, plan.y1 - plan.y0))

    -- The profile is the approach's, not the STAR's
    assert_eq(#model.profile.points, #base.profile.points, "profile unchanged by the STAR")
    assert_eq(model.profile.points[1].ident, base.profile.points[1].ident, "profile starts at the same fix")

    -- The STAR's first fix is the route ППМ the crew enters the aerodrome frame over: the chart
    -- carries its Z/S in that frame (РЛЭ 4.3.13.2 (5)) and the last leg's line as a reference
    local entryText
    for _, label in ipairs(model.plan.labels) do
        for _, line in ipairs(label.block.lines) do
            if line.text:find("Aerodrome Z", 1, true) then entryText = line.text end
        end
    end
    assert_true(entryText and entryText:find("S -1", 1, true), "entry ППМ Z/S on the chart: " .. tostring(entryText))
    assert_true(model.plan.routeLine and #model.plan.routeLine == 2, "last leg's line drawn")
    assert_near(model.plan.routeLine[1].x, model.layout.axisX + 0.0, 1, "entry on the axis (STAR down the centreline)")
    assert_near(model.plan.routeLine[2].x, model.layout.axisX, 0.01, "line ends on the runway centre")
    assert_near(model.plan.routeLine[2].y, model.layout.originY, 0.01, "line ends on the runway centre")

    -- A departure never takes a STAR
    opts.kind = "departure"
    opts.departureFrame = nil
    assert_true(not chart_model.buildChart(opts).hasStar, "no STAR on departure pages")
end

function M.testArrivalFrameMatchesPlanner()
    local planner = request("main_panel/nvu/airdrome_planner.lua")
    local rsbn = request("main_panel/nvu/rsbn_planner.lua")
    local rwy = { thrLat = 54.573186111111, thrLon = 55.849344444444,
        farLat = 54.543705555556, farLon = 55.877741666667, magvar = -13.240260034277 }
    local f = planner.runway_frame(rwy)
    local opts = makeScenario()
    opts.airport.magvar = rwy.magvar
    opts.airport.runways = { { id1 = "14R", lat1 = rwy.thrLat, lon1 = rwy.thrLon,
        id2 = "32L", lat2 = rwy.farLat, lon2 = rwy.farLon } }
    local function check(model)
        local ogmel = { lat = 55.182222222, lon = 54.541666667 }
        local z, s = model.frame.toKm(ogmel.lat, ogmel.lon)
        assert_near(z, 39.0558, 0.001, "OGMEL spherical Z, not the old planar +40.6")
        assert_near(s, -102.1706, 0.001, "OGMEL S from runway centre")
        assert_near(model.layout.upCourse, f.mk_pos, 1e-8, "planner landing course")
        for _, point in ipairs { ogmel, { lat = f.lat, lon = f.lon },
                { lat = 55.1, lon = 56.5 }, { lat = 54.2, lon = 56.0 } } do
            local expected = rsbn.correction(f.leg, point)
            z, s = model.frame.toKm(point.lat, point.lon)
            assert_near(z, expected.zm, 1e-7, "chart Z uses planner projection")
            assert_near(s, expected.sm, 1e-7, "chart S uses planner projection")
            local lat, lon = model.frame.fromKm(z, s)
            local errorKm = rsbn.distance_km(lat, lon, point.lat, point.lon)
            assert_true(errorKm < 0.025, string.format("chord projection round trip within 25 m: %.6f km at %.4f %.4f",
                errorKm, point.lat, point.lon))
        end
    end
    check(chart_model.buildChart(opts))
    -- CIFP is the planner's source, even when scenery has different runway endpoints.
    opts.selection.airport = { runways = {
        RW14R = { latitude = rwy.thrLat, longitude = rwy.thrLon },
        RW32L = { latitude = rwy.farLat, longitude = rwy.farLon },
    } }
    opts.airport.runways[1].lat1 = rwy.thrLat + 0.001
    check(chart_model.buildChart(opts))
end

-- МКпос printed on the chart is the published landing course (the approach's final course), not
-- the apt.dat runway bearing, which can be half a degree off it
function M.testLandingCourseIsPublished()
    local opts = makeScenario()
    local rw = opts.airport.runways[1]
    local farLat, farLon = offset(rw.lat1, rw.lon1, 137.4 + 13, 3.2)
    rw.lat2, rw.lon2 = farLat, farLon
    local lat, lon = offset(rw.lat1, rw.lon1, 137.4 + 13 + 180, 80)
    opts.starLegs = { { fix = "ENTRY", geometry = { points = { { lat = lat, lon = lon } } } } }
    local model = chart_model.buildChart(opts)
    assert_near(model.layout.landingCourse, 138, 0.01, "МКпос from the approach, not from apt.dat")
    assert_near(model.layout.upCourse, 137.4, 0.2, "the page is still laid out along the runway")
    local setting
    for _, label in ipairs(model.plan.labels) do
        for _, line in ipairs(label.block.lines) do
            if line.text:find("Aerodrome: DTK", 1, true) then setting = line.text end
        end
    end
    assert_eq(setting, "Aerodrome: DTK 137°24'", "NVU setting uses degrees/minutes, not decimal degrees or rounded ILS course")
end

function M.testUpperText()
    assert_eq(chart_model.upperText("Уфа ёлка Ufa"), "УФА ЁЛКА UFA", "Cyrillic upper case")
end

function M.testApproachChart()
    local opts = makeScenario()
    local model = chart_model.buildChart(opts)
    local L = model.layout

    -- Runway centre on the Z = 0 axis, landing course up
    assert_near(L.upCourse, 138, 1.0, "landing course up")
    assert_eq(L.axisX, 1024, "runway centre on the tape axis")
    local sec = L.sections
    assert_true(sec.gs and sec.profile and sec.dme and sec.plan and sec.aids and sec.header, "all sections")
    -- The tape is fed top-down, so the page is read from its bottom edge: title and data first,
    -- then the radio aids, the plan, and the approach profile last, above the aerodrome
    assert_true(sec.header.y0 == 0 and sec.aids.y0 == sec.header.y1 and sec.references.y0 == sec.aids.y1
        and sec.plan.y0 == sec.references.y1,
        "header and radio aids at the tape's start")
    assert_true(sec.dme.y0 == sec.plan.y1 and sec.profile.y0 == sec.dme.y1 and sec.gs.y0 == sec.profile.y1,
        "profile and tables after the aerodrome")
    assert_near(L.chartHeight, sec.gs.y1, 1e-6, "height covers the profile")
    assert_true(L.originY > sec.plan.y0 and L.originY < sec.plan.y1, "runway centre inside the plan")

    -- Fix descriptions and roles
    local labels = {}
    for _, label in ipairs(model.plan.labels) do
        local text = {}
        for _, line in ipairs(label.block.lines) do text[#text + 1] = line.text end
        labels[#labels + 1] = table.concat(text, "|")
    end
    local all = table.concat(labels, "\n")
    assert_true(all:find("IAF|R291° D23.0 RG|1524 m (5000')|or above", 1, true), "selected IAF label:\n" .. all)
    assert_true(all:find("IF|R317° D23.0 RG", 1, true), "IF on the arc described from the DME:\n" .. all)
    -- AIP: FAP/FAF on an ILS, ranges from the ILS DME and the VOR/DME, then coordinates
    assert_true(all:find("FAP/FAF|9.1 km to THR|D12.0 RG|610 m (2000')", 1, true),
        "FAF by ILS DME from the threshold, VOR/DME range and coordinates:\n" .. all)
    assert_eq(model.references[1].coordinates, "54 39 00N  055 46 39E", "coordinates in the reference strip")
    assert_true(not all:find("54 39 00N", 1, true), "coordinates do not crowd the plan")
    assert_true(all:find("IAF|R020° D23.0 RG|2134 m (FL070)|or above", 1, true), "other transition IAF:\n" .. all)

    -- Labels never overlap each other or leave the plan
    for i = 1, #model.plan.labels do
        local a = model.plan.labels[i].rect
        assert_true(a.y >= sec.plan.y0 and a.y + a.h <= sec.plan.y1, "label inside the plan")
        for j = i + 1, #model.plan.labels do
            assert_true(not rectsOverlap(a, model.plan.labels[j].rect), "labels overlap: " .. labels[i] .. " / " .. labels[j])
        end
    end

    -- Profile and tables: CIFP angle in tenths, metres first
    assert_near(model.profile.gpAngle, 3.0, 1e-9, "glide path angle from tenths")
    assert_eq(model.dmeTable.cells[1].distKm, 8, "first DME column below the FAF")
    assert_true(model.dmeTable.cells[1].text:match("^%d+ %(%d+%)$"), "DME table alt (hgt) in metres")
    assert_eq(model.gsTable.cols[1].ms, "2.2", "rate of descent at 150 km/h on 3 deg")

    -- Header: metres first, TH from the threshold
    assert_eq(model.header.left[1], "TRL FL070", "transition level")
    assert_eq(model.header.left[2], "TA 1524 m (5000')", "transition altitude")
    assert_eq(model.header.left[3], "TH 1410 m", "transition height above the threshold")
    assert_eq(model.header.right[1], "AD ELEV 137 m (450')", "aerodrome elevation")

    -- Radio aids: ILS first, VOR is VOR/DME because arcs use its DME
    assert_eq(model.radioAids[1].kind, "ILS", "ILS row first")
    local vor
    for _, row in ipairs(model.radioAids) do if row.ident == "RG" then vor = row end end
    assert_eq(vor and vor.kind, "VORDME", "arc VOR has DME")
    assert_eq(vor.freq, "112.3", "VOR frequency")
end

-- UWUU I14RY missed approach as CIFP codes it: CD 138 to 5.4 NM RG, DF RG left, CF R291 to D291L
local function uwuuMissedLegs()
    local function leg(t)
        t.constraints = t.constraints or {}
        t.raw = t.raw or {}
        t.flags = t.flags or {}
        return t
    end
    return {
        leg { kind = "leg", pathTerminator = "CD", navaid = "RG", course = 138, distance = 5.4 },
        leg { kind = "leg", pathTerminator = "DF", fix = "RG", turn = "L" },
        leg { kind = "leg", pathTerminator = "CF", fix = "D291L", navaid = "RG", course = 291, role = "HOLD",
            raw = { theta = 291.3, rho = 12.4 },
            constraints = { altitudeDescriptor = "+", altitude1 = 3000, altitude1Raw = "03000" } },
    }
end

local function blockText(block)
    local text = {}
    for _, line in ipairs(block.lines) do text[#text + 1] = line.text end
    return table.concat(text, "|")
end

function M.testProfile()
    local opts = makeScenario()
    opts.missedLegs = uwuuMissedLegs()
    local model = chart_model.buildChart(opts)
    local p = model.profile
    local sec = model.layout.sections.profile

    -- Missed approach worded from the CIFP legs, metres first
    assert_eq(p.missedText, "Climb on track 138° to D10.0 RG, turn LEFT to VOR/DME RG, then proceed on R291° RG "
        .. "to D23.0 RG climbing to at least 914 m (3000').", "missed approach text")
    opts.lang = "ru"
    assert_eq(chart_model.buildChart(opts).profile.missedText, "Набирать высоту с МПУ 138° до D10.0 RG, "
        .. "выполнить левый разворот на VOR/ДМЕ RG, далее следовать по радиалу R291° RG на D23.0 RG с набором до высоты не менее 914 м (3000').",
        "ru missed approach text")

    -- IF 3000 ft, FAF 2000 ft: descent, then level at the FAF altitude before the FAF
    local faf
    for _, fp in ipairs(p.points) do if fp.role == "FAF" then faf = fp end end
    assert_eq(p.path[2].altFt, 2000, "levels off at the FAF altitude")
    assert_true(p.path[2].distKm > faf.distKm + 0.5, "level stretch before the FAF")
    local gradient = (p.path[1].altFt - 2000) * 0.3048 / ((p.path[1].distKm - p.path[2].distKm) * 1000)
    assert_true(gradient <= 0.0521, "intermediate descent within 5.2 %: " .. gradient)

    -- AIP fix label: ranges from the ILS DME and the VOR/DME, altitude with height
    assert_eq(blockText(faf.block), "FAP/FAF|9.1 km to THR|D12.0 RG|610 m (2000')|HGT 500 m", "FAF column")
    assert_true(blockText(p.points[1].block):find("914 m (3000')|or above|HGT 805 m", 1, true), "IF height")

    assert_eq(p.missedStartKm, 0, "no invented decision height on the ILS profile")
    assert_true(blockText(p.missedBlock):find("SCHEMATIC PROFILE", 1, true), "profile identified as schematic")
    assert_true(blockText(p.missedBlock):gsub("|", " "):find("Assumed threshold crossing height: 15 m (50 ft)", 1, true), "assumed TCH identified")
    assert_eq(p.missedCourse, 138, "missed course from the first missed leg")

    -- Locator P on the profile with its range and the glide path height over it
    local lmm
    for _, nv in ipairs(p.layout.navaids) do if blockText(nv.block):find("^LMM P") then lmm = nv end end
    assert_true(lmm, "LMM P on the profile")
    assert_true(blockText(lmm.block):match("^LMM P|1%.2 km to THR|7%d m$"), "LMM label: " .. blockText(lmm.block))

    -- Labels stay in the section, clear of each other
    local rects = {}
    for _, fx in ipairs(p.layout.fixes) do rects[#rects + 1] = fx.rect end
    for _, nv in ipairs(p.layout.navaids) do rects[#rects + 1] = nv.rect end
    rects[#rects + 1] = p.layout.gpLabel and p.layout.gpLabel.rect
    rects[#rects + 1] = p.layout.rdh and p.layout.rdh.rect
    assert_true(#rects >= 5, "all profile labels placed")
    for i, a in ipairs(rects) do
        assert_true(a.y >= sec.y0 and a.y + a.h <= sec.y1 and a.x >= 0 and a.x + a.w <= 2048, "label inside the profile")
        for j = i + 1, #rects do
            assert_true(not rectsOverlap(a, rects[j]), "profile labels overlap")
        end
    end
    assert_true(p.layout.missed.rect.y > p.layout.top, "missed approach band above the plot")
end

function M.testProfileVorDmeFinal()
    -- The same final flown on the VOR/DME: ranges are DME readings, not distances to the threshold
    local opts = makeScenario()
    opts.selection.ident = "D14R"
    opts.selection.procedure.ident = "D14R"
    for _, leg in ipairs(opts.activeLegs) do
        if leg.navaid == "IPT" then leg.navaid = "RG" end
    end
    local model = chart_model.buildChart(opts)
    local faf
    for _, fp in ipairs(model.profile.points) do if fp.role == "FAF" then faf = fp end end
    assert_eq(faf.descLines[1], "D12.0 RG", "FAF ranged from the VOR/DME")
    assert_true(not model.profile.precision, "no glide slope wedge")
    assert_eq(model.dmeTable.label, "DME RG, km", "DME table gives its units")
    for _, l in ipairs(model.plan.labels) do
        if l.fix and l.fix.roles.FAF then
            assert_eq(l.block.lines[2].text, faf.descLines[1], "plan and profile share the same station range")
        end
    end
    assert_eq(model.dmeTable.cells[1].distKm, 10, "table columns at even DME readings below the FAF")
end

function M.testLocatorsOfThisApproachOnly()
    local model = chart_model.buildChart(makeScenario())
    local kinds = {}
    for _, sym in ipairs(model.plan.navaids) do kinds[sym.ident] = sym.kind end
    assert_eq(kinds.P, "LMM", "locator on the final is a БПРМ (NDB with marker)")
    assert_eq(kinds.R, nil, "parallel runway's locator is left out")

    local opts = makeScenario()
    opts.selection, opts.activeLegs, opts.transitions = nil, {}, {}
    kinds = {}
    for _, sym in ipairs(chart_model.buildChart(opts).plan.navaids) do kinds[sym.ident] = sym.kind end
    assert_eq(kinds.R, "NDB", "without a procedure every locator is shown")
end

function M.testNorthUpWithoutProcedure()
    local opts = makeScenario()
    opts.selection = nil
    opts.activeLegs, opts.transitions = {}, {}
    local model = chart_model.buildChart(opts)
    assert_eq(model.layout.upCourse, 0, "north up without a runway")
    assert_true(model.layout.sections.profile == nil, "no profile without a final approach")
    assert_eq(model.header.procedure, "PROCEDURE NOT SELECTED", "header says so")
end

function M.testHeaderTitlesFit()
    local opts = makeScenario()
    assert_eq(chart_model.buildChart(opts).header.titleHeight, 140, "short titles keep one row")
    opts.cityName = "Sheremetyevo Intl"
    opts.selection, opts.activeLegs, opts.transitions = nil, {}, {}
    local model = chart_model.buildChart(opts)
    assert_true(model.header.titleHeight > 140, "overlapping titles use separate rows")
    assert_eq(model.layout.sections.header.y1,
        chart_model.LAYOUT.headerHeight + model.header.titleHeight - 140 + model.header.notesHeight,
        "header grows with its title and legend")

    for _, city in ipairs({ opts.cityName, string.rep("Long Airport Name ", 8) }) do
        opts.cityName = city
        model = chart_model.buildChart(opts)
        local boxes = {}
        for _, l in ipairs(model.header.titleLines) do
            local w = #l.text * l.size * 0.52 * (l.bold and 1.04 or 1)
            local x = l.align == "right" and l.x - w or l.align == "center" and l.x - w / 2 or l.x
            local r = { x = x, y = model.header.titleHeight + l.y, w = w, h = l.size }
            assert_true(r.x >= 0 and r.x + r.w <= 2048 and r.y >= 0
                and r.y + r.h <= model.header.titleHeight, "title stays inside the header")
            for _, other in ipairs(boxes) do
                assert_true(not rectsOverlap(r, other), "title lines do not overlap")
            end
            boxes[#boxes + 1] = r
        end
    end
end

function M.testFlightTimeMinuteCarry()
    local opts = makeScenario()
    local thr = opts.threshold
    local faf = { lat = thr.lat + 11.99 / KM_PER_DEG, lon = thr.lon }
    opts.activeLegs[4].geometry.points[2] = faf
    opts.activeLegs[5].geometry.points[1] = faf
    local model = chart_model.buildChart(opts)
    assert_near(model.profile.fafKm, 11.99, 1e-6, "FAF distance")
    assert_eq(model.gsTable.cols[4].time, "3:00", "179.85 seconds carries into the next minute")
    assert_eq(model.gsTable.cols[1].time, "4:48", "ordinary seconds round normally")
end

function M.testPlacerAvoidsSegments()
    local placer = chart_model.newPlacer({ x = 0, y = 0, w = 1000, h = 1000 }, 10)
    placer:addSegment(0, 500, 1000, 500, 8)
    local r = placer:place(500, 500, 200, 60, 10, 90, 200)
    assert_true(r, "placed")
    assert_true(r.y > 500 + 8, "box clears the line it labels")
    local r2 = placer:place(500, 500, 200, 60, 10, 90, 200)
    assert_true(r2 and not rectsOverlap(r, r2), "second box does not overlap the first")
end

function M.testAirportMetaAndMsa()
    local rec = airport_meta.parseLine("UWUU UW  54.557777778   55.873888889   450 C 12300 I  5000 FL070")
    assert_eq(rec.icao, "UWUU", "icao")
    assert_eq(rec.elevationFt, 450, "elevation")
    assert_eq(rec.transitionAltitudeFt, 5000, "TA")
    assert_eq(rec.transitionLevel, "FL070", "TL")
    rec = airport_meta.parseLine("USRR US  61.343888889   73.402222222   200 C  9100 I  2600    -1")
    assert_eq(rec.transitionLevel, nil, "no TL")
    local msa = pa3_msa.lookup("UWUU", 450)
    assert_eq(msa.altFt, 3000, "published MSAAT")
    assert_true(not msa.estimated, "published, not estimated")
    assert_eq(pa3_msa.lookup("XXXX", 200), nil, "unknown airport has no invented MSA")
end

function M.testRepeatedFixKeepsMaptConstraints()
    local opts = makeScenario()
    local p = opts.airport.navaids[2]
    local faf = opts.activeLegs[4].geometry.points[2]
    opts.selection.ident = "N14RY"
    opts.transitions = {}
    opts.activeLegs = {
        { kind = "initial_fix", fix = "P", role = "IAF", raw = { routeType = "A" },
            constraints = { altitudeDescriptor = "B", altitude1 = 5000, altitude2 = 3000 },
            geometry = { points = { p } } },
        { kind = "initial_fix", fix = "FN14R", role = "FAF", navaid = "P",
            constraints = { altitudeDescriptor = "+", altitude1 = 2600 }, geometry = { points = { faf } } },
        { kind = "leg", fix = "P", role = "MAPt", navaid = "P", course = 138,
            constraints = { altitude1 = 632, verticalAngle = -30 }, geometry = { points = { faf, p } } },
    }
    local model = chart_model.buildChart(opts)
    local iaf, mapt
    for _, fix in ipairs(model.plan.fixes) do
        if fix.ident == "P" and fix.roles.IAF then iaf = fix end
        if fix.ident == "P" and fix.roles.MAPt then mapt = fix end
    end
    assert_true(iaf and mapt and iaf ~= mapt, "two visits to the locator")
    assert_eq(iaf.constraints.altitude1, 5000, "initial altitude range retained")
    assert_eq(mapt.constraints.altitude1, 632, "MAPt altitude retained")
    assert_true(not mapt.roles.IAF and not iaf.roles.MAPt, "roles are not combined")
end

function M.testRestrictionsAndChartLegend()
    local opts = makeScenario()
    opts.activeLegs[4].constraints.speedLimit = 230
    opts.transitions[#opts.transitions + 1] = { ident = "OTHER", legs = {
        { kind = "initial_fix", fix = "FF14R", role = "FAF", constraints = { altitude1 = 3000, speedLimit = 180 },
            geometry = { points = { opts.activeLegs[4].geometry.points[2] } } },
    } }
    opts.missedLegs = uwuuMissedLegs()
    opts.missedLegs[2].constraints = { speedLimit = 225, speedLimitDescriptor = "-" }
    opts.missedLegs[2].geometry = { points = { opts.threshold,
        { lat = VOR_LAT + 0.04, lon = VOR_LON + 0.03 }, { lat = VOR_LAT, lon = VOR_LON } } }
    opts.selection.procedure.isRNAV = true
    local model = chart_model.buildChart(opts)
    assert_eq(model.header.procedure, "ILS Y RWY 14R", "RNAV flag does not rename an ILS approach")
    local notes = table.concat(model.header.notes, "|")
    assert_true(notes:find("TRANSITION D291L", 1, true), "selected transition identified")
    assert_true(notes:find("DIST KM", 1, true), "units printed in the header")
    assert_true(model.profile.missedText:find("MAX IAS 417 km/h (225 kt)", 1, true), "missed speed restriction")
    local speedFlag, fafFlag
    for _, label in ipairs(model.plan.labels) do
        if label.kind == "speed" then speedFlag = blockText(label.block) end
        if label.fix and label.fix.roles.FAF then fafFlag = blockText(label.block) end
    end
    assert_true(speedFlag and speedFlag:find("225 kt", 1, true), "speed beside the missed turn")
    assert_true(fafFlag and fafFlag:find("230 kt", 1, true), "speed beside the fix")
    assert_true(fafFlag:find("2000'", 1, true) and not fafFlag:find("180 kt", 1, true),
        "alternative transition cannot replace active constraints")
    assert_eq(model.plan.north.trueLabel, "TN", "true north label")
    assert_eq(model.plan.north.magneticLabel, "MN", "magnetic north label")
end

function M.testUnavailableAndAssumedValues()
    local opts = makeScenario()
    opts.msa = nil
    for _, leg in ipairs(opts.activeLegs) do leg.constraints.verticalAngle = nil end
    local model = chart_model.buildChart(opts)
    assert_true(model.plan.msa == nil and model.plan.msaUnavailable, "no estimated safety-altitude ring")
    assert_true(blockText(model.plan.msaUnavailable.block):find("UNAVAILABLE", 1, true), "missing MSA labelled")
    assert_true(model.profile.gpAssumed, "uncoded glide angle is identified")
    assert_true(model.profile.gpLabel:find("assumed", 1, true), "assumption visible beside the slope")
    opts.kind = "departure"
    model = chart_model.buildChart(opts)
    for _, nav in ipairs(model.plan.navaids) do
        assert_true(nav.ident ~= "P" and nav.ident ~= "R", "unrelated runway locators omitted on departure")
    end
    opts = makeScenario()
    opts.threshold, opts.airport.runways = nil, {}
    model = chart_model.buildChart(opts)
    assert_true(model.profile == nil, "no profile without a threshold datum")
    for _, l in ipairs(model.plan.labels) do
        if l.fix and l.fix.roles.FAF then
            assert_true(blockText(l.block):find("FF14R", 1, true), "fix ident remains when no range datum exists")
        end
    end
end

function M.testMissedHeadingAndAltitudeWording()
    for _, pt in ipairs({ "VA", "VD", "VI", "VR", "VM", "CA", "CD", "CI", "CR", "FM" }) do
        local opts = makeScenario()
        opts.missedLegs = { { kind = "leg", pathTerminator = pt, course = 97, navaid = "RG", distance = 5.4,
            constraints = { altitude1 = 3000, altitudeDescriptor = "+" }, raw = {} } }
        local heading = pt:sub(1, 1) == "V"
        local en = chart_model.buildChart(opts).profile.missedText
        assert_true(en:find(heading and "on heading 097°" or "on track 097°", 1, true), pt .. " en direction")
        assert_true(en:find("at least 914 m (3000')", 1, true), pt .. " minimum altitude")
        opts.lang = "ru"
        local ru = chart_model.buildChart(opts).profile.missedText
        assert_true(ru:find(heading and "с курсом 097°" or "с МПУ 097°", 1, true), pt .. " ru direction")
        assert_true(ru:find("до высоты не менее 914 м (3000')", 1, true), pt .. " ru minimum altitude")
        opts.missedLegs[1].constraints.altitudeDescriptor = "-"
        assert_true(chart_model.buildChart(opts).profile.missedText:find("до высоты не более 914 м (3000')", 1, true),
            pt .. " maximum altitude retained")
        opts.lang = "en"
        assert_true(chart_model.buildChart(opts).profile.missedText:find("at most 914 m (3000')", 1, true),
            pt .. " en maximum altitude retained")
        opts.lang = "ru"
        opts.missedLegs[1].constraints.altitudeDescriptor = ""
        local exact = chart_model.buildChart(opts).profile.missedText
        assert_true(exact:find("до высоты 914 м (3000')", 1, true) and not exact:find("не менее", 1, true),
            pt .. " exact altitude retained")
    end
end

function M.testRNAVTitles()
    for _, lang in ipairs({ "en", "ru" }) do
        local opts = makeScenario()
        opts.lang = lang
        opts.selection.procedure.isRNAV = true
        for _, ident in ipairs({ "R14R", "H14R" }) do
            opts.selection.ident = ident
            local expected = chart_model.procedureDisplayName(opts.selection, lang)
            assert_eq(chart_model.buildChart(opts).header.procedure, expected, "approach designation once")
            opts.starIdent, opts.starLegs = "TEST1A", opts.activeLegs
            assert_eq(chart_model.buildChart(opts).header.procedure, "TEST1A / " .. expected, "combined arrival title")
            opts.starIdent, opts.starLegs = nil, nil
        end
        opts.kind, opts.selection.kind, opts.selection.ident = "departure", "SID", "TEST1E"
        assert_true(chart_model.buildChart(opts).header.procedure:match("^RNAV TEST1E"), "RNAV SID identified")
    end
end

function M.testChartTerminology()
    for _, lang in ipairs({ "en", "ru" }) do
        local opts = makeScenario()
        opts.lang = lang
        opts.selection.ident = "N14RY"
        local model = chart_model.buildChart(opts)
        local note = blockText(model.profile.missedBlock):gsub("|", " ")
        local S = chart_model.STRINGS[lang]
        assert_true(not note:find("RDH", 1, true) and not note:find("Нот", 1, true), "no ILS datum on assumed profile")
        assert_true(note:find(lang == "ru" and "высота пересечения порога" or "threshold crossing height", 1, true),
            "assumed threshold height explained")
        assert_true(model.profile.layout.rdh, "threshold height label placed")
        assert_eq(model.header.notes[1], S.approach, "instrument approach title is visible")
        opts.kind = "departure"
        local header = chart_model.buildChart(opts).header
        assert_true(table.concat(header.notes, " "):find(S.departure, 1, true), "instrument SID title is visible")
    end
end

function M.testStarBorderContinuation()
    for _, side in ipairs({ -1, 1 }) do
        local opts = makeScenario()
        opts.orientation, opts.activeLegs, opts.transitions = "north", {}, {}
        local lat, lon = offset(VOR_LAT, VOR_LON, side * 90, 150)
        local entry = { lat = lat, lon = lon }
        opts.aerodromeEntry = entry
        opts.starIdent = "ENTRY1"
        opts.starLegs = {
            { kind = "initial_fix", fix = "ENTRY", geometry = { points = { entry } },
                constraints = { altitude1Raw = "FL070", altitudeDescriptor = "+" } },
            { kind = "leg", fix = "JOIN", geometry = { points = { entry, { lat = VOR_LAT, lon = VOR_LON } } } },
        }
        local model = chart_model.buildChart(opts)
        local found
        for _, label in ipairs(model.plan.labels) do
            if label.fix and label.fix.ident == "ENTRY" then found = label end
        end
        assert_true(found and found.fix.border, "off-sheet STAR entry has a border label")
        assert_true(math.abs(found.anchor.x - (side < 0 and 0 or model.layout.chartWidth)) < 0.01,
            "continuation is anchored on the crossed edge")
        local text = blockText(found.block)
        assert_true(text:find("OFF CHART", 1, true) and text:find("FL070", 1, true)
            and text:find("Aerodrome Z", 1, true), "continuation retains restriction and entry counters")
        assert_eq(model.layout.pxPerKm, chart_model.PX_PER_KM, "continuation preserves calibrated scale")
    end
end

function M.testNamedMissedFixes()
    local opts = makeScenario()
    local a = { lat = VOR_LAT + 0.1, lon = VOR_LON + 0.1 }
    local b = { lat = VOR_LAT + 0.2, lon = VOR_LON + 0.2 }
    opts.missedLegs = {
        { kind = "leg", pathTerminator = "TF", fix = "TURN1", geometry = { points = { opts.threshold, a } } },
        { kind = "leg", pathTerminator = "DF", fix = "TURN2", geometry = { points = { a, b } } },
    }
    local model = chart_model.buildChart(opts)
    local named = {}
    for _, label in ipairs(model.plan.labels) do
        if label.fix and label.fix.onMissed then named[label.fix.ident] = blockText(label.block) end
    end
    assert_true(named.TURN1 and named.TURN1:find("TURN1", 1, true), "first missed turn is named")
    assert_true(named.TURN2 and named.TURN2:find("TURN2", 1, true), "second missed turn is named")
end

function M.testCrowdedFixRestrictionsSurvive()
    local opts = makeScenario()
    opts.layout = {}
    for key, value in pairs(chart_model.LAYOUT) do opts.layout[key] = value end
    opts.layout.planMin, opts.layout.planMax = 260, 260
    opts.transitions = {}
    opts.activeLegs = { { kind = "initial_fix", fix = "CROWDED", role = "IAF",
        raw = { routeType = "A", transitionIdent = "CROWDED" },
        geometry = { points = { opts.threshold } },
        constraints = { altitude1 = 3000, altitudeDescriptor = "+", speedLimit = 235, speedLimitDescriptor = "-" } } }
    local model = chart_model.buildChart(opts)
    local note = model.plan.fixNotes[1]
    assert_true(note and note.fix.ident == "CROWDED", "unplaceable flown fix gets a restriction row")
    local text = blockText(note.block)
    assert_true(text:find("3000'", 1, true) and text:find("235 kt", 1, true), "altitude and speed survive")
    assert_true(note.rect.y + note.rect.h <= model.layout.chartHeight, "overflow included in scroll height")
end

function M.runAllTests()
    local names = {}
    for name in pairs(M) do
        if name:match("^test") then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do
        M[name]()
    end
    print("test_pa3_chart_model: PASS (" .. #names .. " tests)")
end

if not ... or (arg and arg[0] and arg[0]:match("test_pa3_chart_model%.lua$")) then
    M.runAllTests()
end

return M
