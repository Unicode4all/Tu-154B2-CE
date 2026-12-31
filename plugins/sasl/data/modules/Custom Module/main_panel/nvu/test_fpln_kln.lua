-- Run with LuaJIT from the aircraft root. No X-Plane files are read or written.
local root = "plugins/sasl/data/modules/Custom Module/"
local modules = {}
function request(path)
    modules[path] = modules[path] or dofile(root .. path)
    return modules[path]
end
local sender = request("main_panel/nvu/fpln_kln.lua")
local receiver = dofile("plugins/KLN90B/data/modules/Custom Module/KLN90_crossfill.lua")
local cifp = request("gis/cifp_database.lua")

local function leg(kind, seq, typ, name, transition, fix, description, term)
    return string.format("%s:%03d,%s,%s,%s,%s,XX,E,A,%s, ,   ,%s, ;",
        kind, seq, typ, name, transition, fix, description or "E", term or "TF")
end
local dep = cifp.parseAirportLines({
    "RWY:RW09 ,     ,      ,00180, ,     ,1,   ;N50000000,E030000000,0500;",
    leg("SID", 10, "1", "TEST1A", "RW09", "START", "EE"),
    leg("SID", 20, "2", "TEST1A", " ", "START"),
    leg("SID", 30, "3", "TEST1A", "EXIT", "EXIT"),
}, "AAAA")
local arr = cifp.parseAirportLines({
    "RWY:RW27L,     ,      ,00180, ,     ,1,   ;N50000000,E035000000,0500;",
    leg("STAR", 10, "1", "TEST2B", "ENTRY", "ENTRY"),
    leg("STAR", 20, "2", "TEST2B", " ", "END"),
    leg("APPCH", 10, "A", "I27L", "END", "END"),
    leg("APPCH", 20, "A", "I27L", "OTHER", "OTHER"),
    leg("APPCH", 30, "I", "I27L", " ", "FAF", "E  F"),
    leg("APPCH", 40, "I", "I27L", " ", "RW27L", "G  M"),
    leg("APPCH", 50, "I", "I27L", " ", " ", "  M ", "CA"),
    leg("APPCH", 60, "I", "I27L", " ", "GO"),
    leg("APPCH", 70, "I", "I27L", " ", "END"),
}, "BBBB")
local ctx = { depAirport = "AAAA", depRunway = "RW09", arrAirport = "BBBB", arrRunway = "RW27L" }
local opts = { disableSaslLookup = true, fixIndex = {} }
local function point(id, lon, kind)
    local p = { name = id, lat = 50, lon = lon, wpType = kind }
    opts.fixIndex[id] = p
    return p
end
point("START", 30.1)
point("END", 35.4)
point("FAF", 35.2)
point("GO", 34.8)
local plan = {
    waypoints = { point("AAAA", 29.99, 1), point("EXIT", 31), point("ABC", 32, 3),
        point("ENTRY", 33), point("BBBB", 35.01, 1) },
    procedureContext = ctx,
    procedures = {
        sid = assert(cifp.resolveSelection(dep, "SID", "TEST1A.EXIT", { runway = "RW09" })),
        star = assert(cifp.resolveSelection(arr, "STAR", "TEST2B.ENTRY", { runway = "RW27L" })),
        approach = assert(cifp.resolveSelection(arr, "APPCH", "I27L.END", { runway = "RW27L" })),
    },
}
local vor = { types = 1, lat = 50, lon = 32.001, magvar = 12 }
local function lookup(id, kind)
    if id == "ABC  " and kind == 1 then return { length = 1, vor } end
    return { length = 0 }
end
local function decode(snapshot)
    return assert(receiver.decode(snapshot.payload, lookup, function() return 0.1 end))
end
local snapshot = assert(sender.build(plan, opts))
local fpl = decode(snapshot)
local ids = {}
for i = 1, fpl.length do ids[i] = fpl[i].ident:match("%S+") end
assert(table.concat(ids, " ") == "AAAA RW09 START EXIT ABC ENTRY END FAF RW27L GO END BBBB")
assert(fpl.SIDstart == 2 and fpl.SIDend == 4 and fpl.SIDAPT == fpl[1])
assert(fpl.STARstart == 6 and fpl.STARend == 6 and fpl.STARAPT == fpl[12])
assert(fpl.APPstart == 7 and fpl.APPend == 11 and fpl.APPMAP == 10 and fpl.APPAPT == fpl[12])
assert(fpl.SIDident == "TEST1A" and fpl.STARident == "TEST2B" and fpl.APPident == "I27L")
assert(fpl[2].lon == 30 and fpl[9].lon == 35 and fpl[9].types == 5)
assert(fpl[3].flyo == 1 and fpl[4].keepEnroute and fpl[6].keepEnroute)
assert(fpl[5].magvar == 12 and fpl[5].lon == 32 and vor.lon == 32.001 and vor.ident == nil)
assert(fpl[13].ident == "     " and #plan.waypoints == 5)
assert(not receiver.decode(snapshot.payload:sub(1, -2), lookup, function() return 0 end))

-- Exercise the two SASL instances' command and acknowledgement contract.
-- Use SASL's property wrappers. Native string access needs both optional
-- argument slots even when reading or writing the whole value.
private, TYPE_STRING = {}, 32
dofile("plugins/sasl/data/init/initProperties.lua")
local ref, handler, loaded
sasl = {
    createDataRef = function(name, kind) assert(kind == TYPE_STRING) ref = name return ref end,
    findDataRef = function(name) if name == ref then return ref, TYPE_STRING end end,
    createCommand = function(name) return name end,
    findCommand = function(name) return name end,
    registerCommandHandler = function(name, _, fn) assert(name == "custom/KLN90/crossfill") handler = fn end,
    commandOnce = function() handler(0) handler(2) end,
    setDataRef = function(name, value, ...)
        assert(name == ref and select("#", ...) == 2, "string write requires offset and count")
        loaded = value
    end,
    getDataRef = function(name, ...)
        assert(name == ref and select("#", ...) == 2, "string read requires offset and count")
        return loaded
    end,
}
assert(sender.send(snapshot) == "kln_unavailable")
local active
receiver.register(lookup, function() return 0 end, function(route) active = route return "OK" end)
assert(sender.send(snapshot) == "kln_loaded" and active.length == 12)
local previous = active
assert(sender.send({payload = snapshot.payload:sub(1, -6)}) == "kln_failed" and active == previous)
local commandOnce = sasl.commandOnce
sasl.commandOnce = function() loaded = 0 end -- SASL error result
assert(sender.send(snapshot) == "kln_failed" and active == previous)
sasl.commandOnce = commandOnce

local oldLoad = cifp.loadAirport
cifp.loadAirport = function(id) return id == "AAAA" and dep or arr end
local runways = decode(assert(sender.build({ waypoints = plan.waypoints, procedureContext = ctx })))
assert(runways.length == 7 and runways[2].ident == "RW09 " and runways[6].ident == "RW27L")
assert(runways.SIDstart == 99 and runways.APPMAP == 99)
cifp.loadAirport = oldLoad
ctx.arrAirport = "CCCC"
assert(select(2, sender.build(plan, opts)) == "kln_airport")
ctx.arrAirport = "BBBB"
opts.fixIndex.FAF = nil
assert(select(2, sender.build(plan, opts)) == "missing_coords")
local plain = { waypoints = {} }
assert(select(2, sender.build(plain)) == "need_2_waypoints")
for i = 1, 30 do plain.waypoints[i] = point("P" .. i, -i) end
assert(decode(assert(sender.build(plain))).length == 30)
plain.waypoints[31] = point("P31", -31)
assert(select(2, sender.build(plain)) == "kln_full")
plain.waypoints[2].lat = 0/0
assert(select(2, sender.build(plain)) == "missing_coords")
print("test_fpln_kln: PASS")
