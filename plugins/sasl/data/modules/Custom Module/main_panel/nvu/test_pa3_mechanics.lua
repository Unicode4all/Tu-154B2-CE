-- Run from the aircraft root: luajit "plugins/sasl/data/modules/Custom Module/main_panel/nvu/test_pa3_mechanics.lua"
-- Exercise the real movement callbacks without loading charts or native GIS services.
local root = "plugins/sasl/data/modules/Custom Module/main_panel/nvu/"
local f = assert(io.open(root .. "moving_map.lua", "rb"))
local source = f:read("*a")
f:close()
local function section(first, last)
    return source:sub(assert(source:find(first, 1, true)), assert(source:find(last, 1, true)) - 1)
end
local mechanics = section("-- Utility: truncate", 'defineProperty("diss_groundspeed"')
    .. section("-- PA-3 properties and interface elements", "-- Global accessor functions")
    .. section("-- Power consumption constants", "local map_exceeds_height")
    .. section("-- offset of the mark", "-- Create the render target texture")
    .. "\nlocal map_needs_extending = false\n"
    .. section("-- Utility: clamp", "function updateSwitches()")
local function noop() end
local function setup(powered)
    local values = { dt = 0.02, master = 0, active = 1, bus27 = 27, bus36 = 36 }
    local e = setmetatable({
        PA3 = {}, GLOBAL_SCALE = 2, MAP_END = 50000,
        PA3_MAP_SCALE_KM = 6.4, PA3_SCALE_ALT = 25.6,
        Modes = { Airdrome = 1, Enroute = 0 },
        frame_time = "dt", ismaster = "master", nvu_active = "active",
        current_S1 = "s1", current_Z1 = "z1", current_S2 = "s2", current_Z2 = "z2",
        bus27_volt_left = "bus27", bus36_volt_left = "bus36",
        cockpit_80s = "variant", nav_sel = "nav", pa3_cc = "amps", pa3_draw_interval = "draw_interval",
        airport_geometry = { beginPrewarm = noop, pumpAirportGeometryJobs = noop },
        refreshAirportChartLanguage = noop, updateSwitches = noop, drawMap = noop,
        sasl = { logDebug = noop },
    }, { __index = _G })
    e.get = function(p) return values[p] or 0 end
    e.set = function(p, v) values[p] = v end
    e.createGlobalPropertyf = function(p, v) values[p] = v; return p end
    e.createGlobalPropertyi = e.createGlobalPropertyf
    setfenv(assert(loadstring(mechanics)), e)()
    local p = e.PA3
    e.set(p.PowerSw, powered and 1 or 0)
    e.set(e.pa3_draw_interval, 0.5)
    p.ScrollPos = 2000
    e.set(p.Scroll, 2000)
    local function wheel(delta)
        e.set(p.ScrollWheel, e.get(p.ScrollWheel) + delta)
        e.update()
    end
    return e, p, wheel
end
local function near(actual, expected, message)
    assert(math.abs(actual - expected) < 0.02, message .. ": " .. actual .. " ~= " .. expected)
end

for _, powered in ipairs({ false, true }) do
    local e, p, wheel = setup(powered)
    e.update()
    wheel(12)
    near(p.ScrollPos, 2012, "uncoupled wheel moves tape")
    near(e.get(p.Scroll), 2012, "mechanical movement is immediate")
    wheel(-25)
    near(e.get(p.Scroll), 1987, "wheel moves backwards")
    e.update()
    near(p.ScrollPos, 1987, "unchanged wheel is not reapplied")
    assert(p.Coupled == 0, "fine movement must not start coupling")
    near(e.get(e.pa3_cc), powered and 0.05 or 0, "fine wheel does not draw motor current")
end

do
    local e, p, wheel = setup(true)
    p.Coupled = 1
    e.set(p.ScrollOffset, 3022)
    e.set(e.current_S1, -100)
    e.update()
    local start = p.ScrollPos
    wheel(20)
    near(p.ScrollPos, start + 20, "coupled wheel trims tape")
    assert(e.get(p.ScrollOffset) == 3022 and p.Coupled == 1, "trim preserves mark and coupling")
    e.set(e.current_S1, -99)
    e.update()
    near(p.ScrollPos, start + 20 + 6.4, "NVU movement retains fine adjustment")
end

do
    local e, p, wheel = setup(true)
    p.Coupled = 1
    p.Configuration.DepartureMark = { chart = 3000, route = 10000 }
    p.Configuration.Marks = { 10000, 20000 }
    e.set(p.ScrollOffset, 10022)
    e.set(p.ModeSw, e.Modes.Airdrome)
    e.set(e.current_S1, -10)
    e.update()
    wheel(40)
    near(p.ScrollPos, 3022 - 256 + 40, "departure chart retains trim")
    e.set(p.ModeSw, e.Modes.Enroute)
    e.update()
    near(p.ScrollPos, 10022 - 64 + 40, "scale change preserves mark identity and trim")
    e.set(p.Scroll, p.ScrollPos)
    e.set(p.ScrollWheel, e.get(p.ScrollWheel) + 200)
    e.update()
    e.handleLegChange()
    e.findMark(20)
    assert(e.get(p.ScrollOffset) == 20022, "fine adjustment beyond a mark must not skip the next leg")
    e.set(e.current_S1, 0)
    e.update()
    near(p.ScrollPos, 20022, "finding a mark clears the previous section's trim")
end

do
    local e, p, wheel = setup(true)
    p.Configuration.Marks = { 4000, 8000 }
    p.FindMark = 1
    wheel(-10)
    assert(p.FindMark == 0, "wheel cancels mark search")
    near(p.ScrollPos, 1990, "search must not move tape before manual adjustment")
    p.FindMark = 1
    e.set(p.ScrollDownBtn, 1)
    e.update()
    assert(p.FindMark == 0 and p.Coupled == 0, "manual winding cancels search")
    near(p.ScrollPos, 1990 + 4000 * e.get(e.frame_time), "winding must not also advance mark search")
    e.set(p.ScrollDownBtn, 0)
    local stopped = p.ScrollPos
    e.update()
    near(p.ScrollPos, stopped + 1600 * e.get(e.frame_time), "winding release starts alignment")
    for i = 1, 100 do e.update() end
    assert(p.Coupled == 1 and p.FindMark == 0, "winding release must restore NVU tracking")
end

-- Both winding directions select the section under the visor, even after interrupting a jump.
for _, direction in ipairs({ "ScrollDownBtn", "ScrollUpBtn" }) do
    local e, p = setup(true)
    p.Configuration.Marks = { 4000, 8000, 12000 }
    p.Coupled = 1
    e.set(p.ScrollOffset, 8022)
    e.set(e.current_S1, -100)
    e.set(e.current_Z1, 12)
    e.update()
    e.handleLegChange() -- establishes a search floor beyond the section we will select
    p.ScrollPos = direction == "ScrollDownBtn" and 3782 or 4102
    e.set(p.Scroll, p.ScrollPos)
    local start = p.ScrollPos
    e.set(p[direction], 1)
    e.update()
    local sign = direction == "ScrollDownBtn" and 1 or -1
    near(p.ScrollPos, start + sign * 80, "button follows physical paper direction")
    assert((e.get(p.Scroll) - start) * sign > 0, "visible paper must move in the commanded direction")
    assert(p.Coupled == 0 and p.FindMark == 0, "winding overrides automatic jump")
    e.set(p[direction], 0)
    for i = 1, 100 do e.update() end
    assert(p.Coupled == 1 and p.FindMark == 0, "release must finish alignment")
    near(e.get(p.ScrollOffset), 4022, "manual selection clears the previous jump's search floor")
    near(p.ScrollPos, 4022 - 640, "selected section aligns with NVU S")
    near(p.CursorPos, 12, "alignment restores NVU Z")
    e.set(e.current_S1, -90)
    e.update()
    near(p.ScrollPos, 4022 - 576, "NVU tracking continues after winding release")
end

do
    local e, p = setup(true)
    p.Configuration.Marks = { 4000, 8000 }
    e.set(e.current_S1, -100)
    e.set(p.ReleaseBtn, 1)
    for i = 1, 100 do e.update() end
    assert(p.Coupled == 1 and p.FindMark == 0, "held center button must finish alignment")
    for i = 1, 150 do
        e.update()
        near(p.ScrollPos, 4022 - 640, "held center button must not restart alignment")
        assert(p.Coupled == 1 and p.FindMark == 0, "held center button preserves coupling")
    end
    e.set(p.ReleaseBtn, 0)
    e.update()
    p.ScrollPos = 6000
    e.set(p.ReleaseBtn, 1)
    for i = 1, 100 do e.update() end
    near(e.get(p.ScrollOffset), 8022, "a fresh center press can align another section")
end

do
    local e, p = setup(false)
    e.set(p.ScrollDownBtn, 1)
    e.set(p.ReleaseBtn, 1)
    e.update()
    near(p.ScrollPos, 2000, "electrical buttons cannot move unpowered tape")
    e.set(p.ScrollDownBtn, 0)
    e.set(p.ReleaseBtn, 0)
    e.update()
    e.set(p.PowerSw, 1)
    e.update()
    assert(p.FindMark == 0 and p.Coupled == 0, "unpowered inputs must not queue alignment")
end

do
    local e, p, wheel = setup(true)
    e.MAP_END = 0
    wheel(1)
    near(p.ScrollPos, 2001, "powered tape without a plan uses allocated height")
    e.MAP_END = 100000
    p.ScrollPos = 65000
    p.Configuration.Marks = { 70000 }
    e.findMark(10)
    assert(e.get(p.ScrollOffset) == 70022, "extended tape search must pass the original allocation height")
end

do
    local e, p, wheel = setup(false)
    p.ScrollPos = 600
    e.set(p.Scroll, 600)
    wheel(-100)
    near(p.ScrollPos, 600, "lower tape limit")
    wheel(1)
    near(p.ScrollPos, 601, "no accumulated trim beyond tape limit")
    p.ScrollPos = e.MAP_END
    e.set(p.Scroll, e.MAP_END)
    wheel(100)
    near(p.ScrollPos, e.MAP_END, "upper tape limit")
    wheel(-1)
    near(p.ScrollPos, e.MAP_END - 1, "immediate reversal at upper limit")
    e.MAP_END = 0
    wheel(1)
    assert(p.ScrollPos > 600, "empty plan must use allocated tape limit")
end

do
    local e, p, wheel = setup(false)
    e.set(e.ismaster, 1)
    wheel(100)
    near(e.get(p.Scroll), 2000, "slave must not publish local wheel movement")
end

local f = assert(io.open("tu154_cockpit.obj", "rb"))
local cockpit = f:read("*a")
f:close()
assert(cockpit:find("-6000.000000 6000.000000 tu154b2/custom/switchers/nvu/pa3/scroll_wheel", 1, true),
    "cockpit wheel must use the separate, bidirectional input")
print("PA-3 mechanics: fine wheel, NVU tracking, chart scale, mark search, tape limits and authority passed")
