-- Tests for fpln_auto_procedures.lua. Run from the aircraft folder with:
--   luajit "plugins/sasl/data/modules/Custom Module/main_panel/nvu/test_fpln_auto_procedures.lua"

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local root = source:gsub("main_panel[/\\]nvu[/\\][^/\\]+$", "")
if not request then
    local cache = {}
    function request(path)
        if cache[path] == nil then
            cache[path] = dofile(root .. path)
        end
        return cache[path]
    end
end

local cifp = request("gis/cifp_database.lua")
local auto = dofile(root .. "main_panel/nvu/fpln_auto_procedures.lua")

local function leg(kind, seq, route_type, ident, transition, fix)
    return string.format("%s:%03d,%s,%s,%s,%s,XX,E,A,E   , ,   ,TF, , , , , ,      ,    ,    ,    ,    , ,     ,     ,     , ,   ,    ,   , , , , , , , , ;",
        kind, seq, route_type, ident, transition, fix)
end

-- Runway 09/27 runs east-west, so the threshold bearing is ~090/270.
local AAAA = {
    "RWY:RW09 ,     ,      ,00180, ,     ,1,   ;N50000000,E030000000,0500;",
    "RWY:RW27 ,     ,      ,00180, ,     ,1,   ;N50000000,E030050000,0500;",
    -- RW09 SIDs to EXITA (conventional) and OTHRB; RW27 SID to EXITA.
    leg("SID", 10, "1", "EXIT1A", "RW09", "D09A"),
    leg("SID", 20, "2", "EXIT1A", " ", "EXITA"),
    leg("SID", 10, "1", "EXIT2A", "RW09", "D09B"),
    leg("SID", 20, "2", "EXIT2A", " ", "EXITA"),
    leg("SID", 10, "1", "OTHR1A", "RW09", "D09C"),
    leg("SID", 20, "2", "OTHR1A", " ", "OTHRB"),
    leg("SID", 10, "1", "EXIT1B", "RW27", "D27A"),
    leg("SID", 20, "2", "EXIT1B", " ", "EXITA"),
    -- RNAV-only SID to a fix that only it reaches.
    leg("SID", 10, "4", "RNAV1A", "RW09", "R09A"),
    leg("SID", 20, "5", "RNAV1A", " ", "RNAVX"),
    -- STAR from ENTRA for all runways, ending at the IAF.
    leg("STAR", 10, "1", "ENTR1A", "ENTRA", "ENTRA"),
    leg("STAR", 20, "2", "ENTR1A", " ", "S1"),
    leg("STAR", 30, "2", "ENTR1A", " ", "IAFX"),
    -- Approaches: ILS 09 from IAFX or IAFY, NDB 09 from IAFX, ILS 27 from IAFZ.
    leg("APPCH", 10, "A", "I09", "IAFX", "IAFX"),
    leg("APPCH", 20, "A", "I09", "IAFX", "FF09"),
    leg("APPCH", 10, "A", "I09", "IAFY", "IAFY"),
    leg("APPCH", 20, "A", "I09", "IAFY", "FF09"),
    leg("APPCH", 30, "I", "I09", " ", "FF09"),
    leg("APPCH", 40, "I", "I09", " ", "RW09"),
    leg("APPCH", 10, "A", "N09", "IAFX", "IAFX"),
    leg("APPCH", 20, "N", "N09", " ", "FN09"),
    leg("APPCH", 30, "N", "N09", " ", "RW09"),
    leg("APPCH", 10, "A", "I27", "IAFZ", "IAFZ"),
    leg("APPCH", 20, "I", "I27", " ", "FF27"),
    leg("APPCH", 30, "I", "I27", " ", "RW27"),
}

local airport = cifp.parseAirportLines(AAAA, "AAAA", "fixture")

local failures = 0
local function check(cond, message)
    if not cond then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

local function ident(option)
    return option and (option.procedure.ident .. (option.transition and ("." .. option.transition) or "")) or "-"
end

local route = {
    { name = "AAAA" }, { name = "EXITA" }, { name = "MIDDL" }, { name = "ENTRA" }, { name = "AAAA" },
}

local function plan(overrides)
    local opts = {
        waypoints = route,
        dep = airport,
        arr = airport,
        dep_runway = "",
        arr_runway = "",
        dep_wind = { dir = 90, speed_ms = 6 },
        arr_wind = { dir = 90, speed_ms = 6 },
    }
    for key, value in pairs(overrides or {}) do
        opts[key] = value
    end
    return auto.plan(opts)
end

-- Heading comes from the thresholds.
local heading = auto.runway_heading(airport, "RW09")
check(heading > 89 and heading < 91, "RW09 heading from thresholds, got " .. tostring(heading))

-- Easterly wind: RW09, SID to the route's first fix, STAR from its entry,
-- ILS (beats NDB) via the transition the STAR ends at.
local r = plan()
check(r.departure.runway == "RW09", "easterly wind should pick RW09, got " .. tostring(r.departure.runway))
check(r.departure.sid and r.departure.sid.connected, "RW09 SID should connect")
check(ident(r.departure.sid) == "EXIT1A", "SID should exit at EXITA, got " .. ident(r.departure.sid))
check(r.arrival.runway == "RW09", "easterly wind should pick RW09 for arrival")
check(ident(r.arrival.star) == "ENTR1A.ENTRA", "STAR should enter at ENTRA, got " .. ident(r.arrival.star))
check(ident(r.arrival.approach) == "I09.IAFX", "approach should be ILS from the STAR end, got " .. ident(r.arrival.approach))
check(r.arrival.approach.connected, "approach transition should join the STAR")

-- Westerly wind flips both runways.
r = plan({ dep_wind = { dir = 270, speed_ms = 6 }, arr_wind = { dir = 270, speed_ms = 6 } })
check(r.departure.runway == "RW27", "westerly wind should pick RW27")
check(ident(r.departure.sid) == "EXIT1B", "RW27 SID should be EXIT1B, got " .. ident(r.departure.sid))
check(ident(r.arrival.approach) == "I27.IAFZ", "RW27 approach should be I27, got " .. ident(r.arrival.approach))

-- A crew-selected runway is kept even against the wind.
r = plan({ dep_runway = "RW27", arr_runway = "RW27" })
check(r.departure.runway == "RW27", "fixed departure runway should be kept")
check(r.arrival.runway == "RW27", "fixed arrival runway should be kept")

-- ATIS runways restrict the candidates, even against the wind estimate.
r = plan({ dep_atis_runways = { "RW27" }, arr_atis_runways = { "RW27" } })
check(r.departure.runway == "RW27", "ATIS departure runway should win over wind")
check(r.departure.runway_source == "atis", "ATIS runway should report atis source")
check(ident(r.departure.sid) == "EXIT1B", "SID should follow the ATIS runway")
check(ident(r.arrival.approach) == "I27.IAFZ", "approach should follow the ATIS runway")
r = plan()
check(r.departure.runway_source == "wind", "without ATIS the runway is wind-estimated")
r = plan({ dep_runway = "RW27", dep_atis_runways = { "RW09" } })
check(r.departure.runway == "RW27" and r.departure.runway_source == "crew", "crew runway beats ATIS")

-- SimBrief `via` names the SID: it wins between two that exit at the same fix.
local via_route = {
    { name = "AAAA" }, { name = "D09B", via = "EXIT2A" }, { name = "EXITA", via = "EXIT2A" },
    { name = "ENTRA" }, { name = "AAAA" },
}
r = plan({ waypoints = via_route })
check(ident(r.departure.sid) == "EXIT2A", "via hint should pick EXIT2A, got " .. ident(r.departure.sid))

-- Only an RNAV SID reaches the route: taken even with RNAV off.
r = plan({ waypoints = { { name = "AAAA" }, { name = "RNAVX" }, { name = "ENTRA" }, { name = "AAAA" } } })
check(ident(r.departure.sid) == "RNAV1A", "connecting RNAV SID should be the fallback, got " .. ident(r.departure.sid))

-- Nothing connects and no positions are known: no guess.
r = plan({ waypoints = { { name = "AAAA" }, { name = "NOWHR" }, { name = "AAAA" } } })
check(r.departure.sid == nil, "unconnected SID without positions should be left empty")
check(r.arrival.star == nil, "unconnected STAR without positions should be left empty")

-- With positions, the nearest exit fix is used.
local positions = { EXITA = { 51, 31 }, OTHRB = { 50, 28 }, NOWHR = { 50, 27.9 } }
r = plan({
    waypoints = { { name = "AAAA" }, { name = "NOWHR", lat = 50, lon = 27.9 }, { name = "AAAA" } },
    fix_position = function(id)
        local p = positions[id]
        if p then return p[1], p[2] end
    end,
})
check(ident(r.departure.sid) == "OTHR1A", "nearest exit fix should win, got " .. ident(r.departure.sid))

if failures > 0 then
    error(failures .. " test(s) failed")
end
print("test_fpln_auto_procedures.lua: OK")
