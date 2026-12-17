--[[
    Standalone PA-3 scroll renderer. Runs the real moving_map.lua drawing code against a
    saved NVU flight plan and writes the whole scroll as SVG, without X-Plane.

    Usage (LuaJIT, from anywhere):
        luajit render.lua <plan.json> [out.svg] [--airdrome] [--log]
                          [--app=ICAO:PROC.TRANS] [--sid=ICAO:PROC.TRANS] [--star=ICAO:PROC.TRANS]
                          [--lang=ru|en] [--chart=arrival|departure] [--rnav] [--arrival-leg-strip]

    --app / --sid / --star select a CIFP procedure for the arrival / departure chart, as the FPL
    editor would (e.g. --app=UWUU:I14RY.RG27B, --star=UWUU:OGME3T, --sid=USRR:KARP1E); a --star is
    drawn on the arrival chart before the approach. Without them the charts have no procedure.

    --arrival-leg-strip keeps the last route leg's own strip and puts the arrival chart before it,
    as the EFB option ПА-3 → Схемы → Полоса последнего участка does.

    Nav data comes from the GIS disk caches in plugins/sasl/data/output (written by the sim
    on first use) and the X-Plane install two levels above the aircraft folder.
]]

local function cwd()
    local p = io.popen(package.config:sub(1, 1) == "\\" and "cd" or "pwd")
    local dir = p and p:read("*l") or "."
    if p then p:close() end
    return (dir:gsub("\\", "/"))
end

local function isAbsolute(p)
    return p:match("^%a:/") or p:sub(1, 1) == "/"
end

local scriptDir = (debug.getinfo(1, "S").source:gsub("^@", ""):gsub("\\", "/"):match("^(.*)/") or ".")
if not isAbsolute(scriptDir) then scriptDir = cwd() .. "/" .. scriptDir end
local moduleRoot = scriptDir .. "/../../../"                 -- .../Custom Module/
local aircraftPath = scriptDir .. "/../../../../../../../.." -- aircraft root

local args = { positional = {} }
for _, a in ipairs(arg) do
    local key, value = a:match("^%-%-([%w_]+)=(.*)$")
    if key then args[key] = value
    elseif a:sub(1, 2) == "--" then args[a:sub(3)] = true else args.positional[#args.positional + 1] = a end
end
local planPath = args.positional[1]
local outPath = args.positional[2]
if not planPath then
    io.stderr:write("usage: luajit render.lua <plan.json> [out.svg] [--log]\n")
    os.exit(1)
end

-- Normalise paths so log output and font URLs are readable
local function normalise(p)
    local parts = {}
    local drive = p:match("^(%a:)")
    for part in p:gmatch("[^/]+") do
        if part == ".." then table.remove(parts)
        elseif part ~= "." then parts[#parts + 1] = part end
    end
    local s = table.concat(parts, "/")
    if not drive and p:sub(1, 1) == "/" then s = "/" .. s end
    return s
end
moduleRoot = normalise(moduleRoot) .. "/"
aircraftPath = normalise(aircraftPath)
local xplanePath = normalise(aircraftPath .. "/../..")

-- Default output: <aircraft>/pa3/renders/<plan name>.svg
if not outPath then
    local name = planPath:gsub("\\", "/"):match("([^/]+)$"):gsub("%.json$", "")
    local dir = aircraftPath .. "/pa3/renders"
    os.execute((package.config:sub(1, 1) == "\\" and 'mkdir "%s" 2>NUL' or 'mkdir -p "%s"'):format(
        package.config:sub(1, 1) == "\\" and dir:gsub("/", "\\") or dir))
    outPath = dir .. "/" .. name .. ".svg"
end

local headless = dofile(scriptDir .. "/headless_sasl.lua")
headless.setTextWidths(dofile(scriptDir .. "/isocpeur_widths.lua"))
local rec = headless.install({
    moduleRoot = moduleRoot,
    aircraftPath = aircraftPath,
    xplanePath = xplanePath,
    log = args.log,
})

if type(args.lang) == "string" then
    set(globalPropertys("tu154b2/custom/i18n/ui_language"), args.lang)
end

-- For helper scripts that dofile this one with RENDER_NO_EXIT (symbol sheets, inspections)
PA3_RENDER = { recorder = rec, headless = headless }

-- Shared NVU state normally set up by nvu.lua
local json = require("json")
local f = assert(io.open(planPath, "r"), "cannot open " .. planPath)
local plan = json.decode(f:read("*a"))
f:close()

CHART_MODE = true
ISO_font = sasl.gl.loadFont("ISOCPEUR.ttf")
avia_font = ISO_font
pa3_path = aircraftPath .. "/pa3"
pa3_menu = 0
PA3 = {}
_G.NVU_SHARED = {
    navplan = plan,
    navplan_changed = createProperty(1),
    PA3 = PA3,
}
nvu_navplan = plan
nvu_navplan_changed = _G.NVU_SHARED.navplan_changed

-- Procedure selections, as the FPL editor stores them in normal_fpln.procedures
local function selectProcedure(spec, kind)
    if type(spec) ~= "string" then return nil end
    local icao, token = spec:match("^(%w+):(.+)$")
    assert(icao, "expected ICAO:PROC[.TRANS], got " .. spec)
    local cifp = request("gis/cifp_database.lua")
    local airport = assert(cifp.loadAirport(icao, { xplanePath = xplanePath }))
    return assert(cifp.resolveSelection(airport, kind, token, { includeRNAV = args.rnav == true }))
end
_G.NVU_SHARED.normal_fpln = {
    procedures = {
        approach = selectProcedure(args.app, "APPCH"),
        sid = selectProcedure(args.sid, "SID"),
        star = selectProcedure(args.star, "STAR"),
        includeRNAV = args.rnav == true,
    },
}

-- moving_map.lua is a SASL component: its globals land in _G here
dofile(moduleRoot .. "main_panel/nvu/moving_map.lua")

-- Arrival chart placement: keep the last route leg's own strip (EFB: ПА-3 → Схемы)
if args["arrival-leg-strip"] then
    setPA3Option("KeepArrivalLegStrip", true)
end

local t0 = os.clock()
if onModuleInit then onModuleInit() end
updateMarks()

-- Finish airport geometry (runways) synchronously, the sim pumps it over frames
local airport_geometry = request("main_panel/nvu/airport_geometry.lua")
set(globalPropertyf("tu154b2/custom/time/frame_time"), 0.05)
for _ = 1, 2000 do
    airport_geometry.beginPrewarm()
    if not airport_geometry.pumpAirportGeometryJobs(1.0) then break end
end
update() -- applies runway refresh and invalidates the map if geometry arrived

-- The first draw queues runway geometry for en-route aerodromes; load it before capturing
for _ = 1, 2000 do
    if not airport_geometry.pumpAirportGeometryJobs(1.0) then break end
end
update() -- allocate extra tiles if the first draw discovered a longer scroll

headless.captureEnabled = true
invalidateMap()
drawMap()
headless.captureEnabled = false

local span = { minY = 0, maxY = (MAP_END or 0) > 0 and MAP_END or rec.maxY }
-- --chart=arrival|departure: only that airport chart
local chart = type(args.chart) == "string" and airportChartCache[args.chart]
if chart and chart.scrollSpan then
    span = { minY = chart.scrollSpan.y0, maxY = chart.scrollSpan.y1 }
    outPath = outPath:gsub("%.svg$", "") .. "." .. args.chart .. ".svg"
end
local w, h = rec:writeSVG(outPath, span)
io.stderr:write(string.format("PA-3 scroll: %d legs, %dx%d px, %d lines, %d texts, %d rects, %d circles -> %s (%.1fs)\n",
    #(plan.Legs or {}), w, math.ceil(h), rec.stats.line, rec.stats.text, rec.stats.rect, rec.stats.circle, outPath,
    os.clock() - t0))

-- Skip process teardown: a native helper's exit handler fails outside the sim (exit code 127)
if not RENDER_NO_EXIT then
    io.stdout:flush()
    io.stderr:flush()
    local ok, ffi = pcall(require, "ffi")
    if ok and ffi.os == "Windows" then
        pcall(ffi.cdef, [[
            void* __stdcall GetCurrentProcess(void);
            int __stdcall TerminateProcess(void* hProcess, unsigned int uExitCode);
        ]])
        pcall(function() ffi.C.TerminateProcess(ffi.C.GetCurrentProcess(), 0) end)
    end
    os.exit(0)
end
