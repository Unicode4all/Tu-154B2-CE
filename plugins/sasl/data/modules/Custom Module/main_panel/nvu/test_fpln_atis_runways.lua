-- Tests for fpln_atis_runways.lua. Run from the aircraft folder with:
--   luajit "plugins/sasl/data/modules/Custom Module/main_panel/nvu/test_fpln_atis_runways.lua"

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local root = source:gsub("main_panel[/\\]nvu[/\\][^/\\]+$", "")
local atis = dofile(root .. "main_panel/nvu/fpln_atis_runways.lua")

local failures = 0
local function check(cond, message)
    if not cond then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

-- METAR decoding.
local m = atis.parse_metar("METAR UUEE 241030Z 24006G12MPS 9999 BKN030 OVC045 05/02 Q1013 TEMPO BKN005")
check(m.station == "UUEE", "station")
check(m.time_hhmm == 1030, "observation time")
check(m.wind_dir == 240, "wind direction")
check(math.abs(m.wind_kt - 6 * 1.943844) < 0.01, "MPS wind converted to knots")
check(math.abs(m.gust_kt - 12 * 1.943844) < 0.01, "gust converted to knots")
check(m.ceiling_ft == 3000, "ceiling is the lowest BKN/OVC, TEMPO ignored, got " .. tostring(m.ceiling_ft))
check(m.visibility_sm > 6 and m.visibility_sm < 6.3, "9999 m visibility in SM")
m = atis.parse_metar("KJFK 241051Z VRB03KT 1 1/2SM BR OVC004 12/11 A2992")
check(m.variable and m.calm, "VRB wind is calm for flow rules")
check(math.abs(m.visibility_sm - 1.5) < 0.001, "fractional SM visibility")
check(m.ceiling_ft == 400, "low overcast ceiling")
m = atis.parse_metar("UUDD 241030Z 00000MPS CAVOK 05/02 Q1013")
check(m.calm and m.ceiling_ft == math.huge, "CAVOK calm: no ceiling")
check(atis.parse_metar("") == nil, "empty METAR")

-- Flows modeled on X-Plane's ULLI (day/night) plus a low-visibility flow.
local block = table.concat({
    "1     79 0 0 TEST Test Intl",
    "1000 Low Vis West",
    "1001 TEST 185 004 99",
    "1002 TEST 0",
    "1003 TEST 0.0",
    "1004 0000 2400",
    "1110 28L 120300 arrivals|departures heavy|jets 000359 275275",
    "1000 East Flow Day",
    "1001 TEST 005 184 25",
    "1002 TEST 1000",
    "1003 TEST 3.0",
    "1004 0600 2200",
    "1110 10R 120300 arrivals heavy|jets|turboprops 000000 000000",
    "1110 10L 120300 departures heavy|jets|turboprops 180359 095095",
    "1110 10R 120300 departures heavy|jets|turboprops 000179 095095",
    "1000 East Flow Night",
    "1001 TEST 005 184 25",
    "1004 2200 0600",
    "1110 10R 120300 arrivals|departures heavy|jets|turboprops 000359 000000",
    "1000 West Flow",
    "1001 TEST 185 004 99",
    "1110 28L 120300 arrivals heavy|jets 000000 000000",
    "1110 28R 120300 departures heavy|jets 000359 275275",
    "1110 28R 120300 departures props 000359 275275",
}, "\n")

-- The low-vis flow comes first but has no ceiling/visibility minimum, so it
-- matches any westerly wind; reorder-sensitive cases use easterly winds.
local function run(metar_text, utc, course)
    local metar = atis.parse_metar(metar_text)
    return atis.runways_in_use(block, function(station)
        return station == "TEST" and metar or nil
    end, utc, { dep_course = course })
end

local r = run("TEST 241030Z 09008MPS 9999 SCT030 05/02 Q1013", 1030, 300)
check(r.flow == "East Flow Day", "easterly day wind should pick the day flow, got " .. tostring(r and r.flow))
check(r.arrivals[1] == "RW10R" and #r.arrivals == 1, "day arrivals on 10R")
check(r.departures[1] == "RW10L" and #r.departures == 1, "westbound course should depart 10L, got " .. tostring(r.departures[1]))

r = run("TEST 241030Z 09008MPS 9999 SCT030 05/02 Q1013", 1030, 90)
check(r.departures[1] == "RW10R", "eastbound course should depart 10R")

r = run("TEST 241030Z 09008MPS 9999 SCT030 05/02 Q1013", 2330, 90)
check(r.flow == "East Flow Night", "late UTC should pick the night flow")

r = run("TEST 241030Z 09008MPS 1500 BR OVC004 05/02 Q1013", 1030, 90)
check(r == nil, "below day minima by day: the night flow is time-limited, so no flow matches")
r = run("TEST 241030Z 09008MPS 1500 BR OVC004 05/02 Q1013", 2330, 90)
check(r and r.flow == "East Flow Night", "night flow has no minima")

r = run("TEST 241030Z 09015MPS 9999 SCT030 05/02 Q1013", 1030, 90)
check(r == nil, "wind above the easterly flows' limit (29 kt > 25) matches no flow")

r = run("TEST 241030Z 27006MPS 9999 SCT030 05/02 Q1013", 1030, 90)
check(r.flow == "Low Vis West", "first matching flow in file order wins")

check(atis.runways_in_use("1     79 0 0 NOFL No Flows", function() return nil end, 1030) == nil,
    "airport without flows returns nil")

if failures > 0 then
    error(failures .. " test(s) failed")
end
print("test_fpln_atis_runways.lua: OK")
