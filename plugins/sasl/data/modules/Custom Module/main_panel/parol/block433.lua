-- Block 433 cockpit visuals. Positions follow the printed dial markings.
local base = "tu154b2/custom/parol/"
local controls = base .. "controls/"
local function animation(name, value)
    return createGlobalPropertyf(base .. "animation/" .. name, value)
end

local frame = globalPropertyf("tu154b2/custom/time/frame_time")
local cover = createGlobalPropertyi(controls .. "guard", 0)
local lever = createGlobalPropertyi(controls .. "individual", 0)
local lamp = createGlobalPropertyf(base .. "indication/test_lamp", 0)
local button = createGlobalPropertyi(controls .. "test", 0)
local guarded = createGlobalPropertyi(controls .. "guarded_switch", 0)
local lidTravel = animation("guard", 0)
local switchTravel = animation("guarded_switch", 0)
local leverTravel = animation("individual", 0)
local buttonTravel = animation("test", 0)

-- Store detent numbers separately from the animated pointer angles.
local function dial(name, first, initial, angles)
    return {
        input = createGlobalPropertyf(controls .. name, initial),
        output = animation(name, angles[initial - first + 1]),
        first = first, angles = angles
    }
end
local arc = {-77, -46.2, -15.4, 15.4, 46.2, 77}
local dials = {
    dial("upper_a", 1, 2, arc),
    dial("upper_b", 0, 0, {-90, -77, -46.2, -15.4, 15.4, 46.2, 77}),
    dial("upper_v", 2, 6, arc),
    -- Clockwise from vertical. Keep the final П2 stops past 180 for continuous travel.
    dial("lower_a", 1, 6, {-90, -64, -38, -12, 14, 40, 108, 132, 158, 198}),
    dial("lower_b", 0, 0, {69, 47, 24, -24, -47, -69}),
    dial("lower_v", 2, 3, {-70, -44, -18, 8, 34, 60, 116, 145, 187}),
    dial("g", 1, 4, {-90, -60, -30, 0, 30, 60, 90}),
    dial("d", 1, 4, {-90, -60, -30, 0, 30, 60, 90, 120, 150, 180, 210, 240})
}

local powered = globalPropertyi(base .. "indication/powered")
local reserve = globalPropertyi(controls .. "reserve")
local ground = globalPropertyi("sim/flightmodel/failures/onground_any")
local function output(name)
    return createGlobalPropertyi(base .. "iff/" .. name, 0)
end
local activeA, activeB, activeV = output("active_a"), output("active_b"), output("active_v")
local channel, groupG, groupD = output("individual"), output("assignment_g"), output("assignment_d")
local antenna = output("antenna")
local diagnostic = output("diagnostic")
local fault = createGlobalPropertyi(base .. "failures/test_point", 0)
local warning = createGlobalPropertyi(base .. "indication/failure", 0)
local progress = createGlobalPropertyf(base .. "indication/check_seconds", 0)
local testResult = createGlobalPropertyi(base .. "indication/self_test", 0)
local lastCheck, elapsed = 0, 0
local positions = {}

-- Simulation test point IDs. The lower centre knob runs from zero on
-- the right through the four printed positions to I on the left.
local pointsA = {[7]=1, [8]=2, [9]=3, [10]=4} -- C1, Sh, R1, P2-1
local pointsB = {[1]=5, [2]=6, [3]=7, [4]=8, [5]=9} -- P7-2, P7-1, P3-2, P3-1, I
local pointsV = {[8]=10, [9]=11, [10]=12} -- C2, R2, P2-2

local function approach(property, target, step)
    local current = get(property)
    set(property, current + math.max(-step, math.min(step, target - current)))
end

local function updateIndicators(dt, valid)
    local on = get(powered) == 1
    local a, b, v = pointsA[positions[4]], pointsB[positions[5]], pointsV[positions[6]]
    local point = a or b or v or 0
    if not valid or (a and b) or (a and v) or (b and v) then point = -1 end
    if not on then point = 0 end
    set(diagnostic, point)

    -- Mode 1 assignments per 433 training notes. A is VII, B and V
    -- are the two III selections. These never index the demo slots.
    local selected = get(reserve) == 1 and 4 or 1
    local ready = on and point == 0
    set(activeA, ready and positions[selected] or 0)
    set(activeB, ready and positions[selected + 1] or 0)
    set(activeV, ready and positions[selected + 2] or 0)
    local mode = ready and get(lever) or 0
    set(channel, mode == -1 and 2 or mode)
    -- The G/D assignments are independent of the legacy individual toggle.
    set(groupG, ready and positions[7] or 0)
    set(groupD, ready and positions[8] or 0)
    set(antenna, (ready and (get(ground) == 0 or get(guarded) == 1)) and 1 or 0)

    -- A held control check and a selected test point have separate dwells.
    -- -2 is the button test, -1 indicates conflicting selectors.
    local check = on and get(button) == 1 and -2 or point
    if check ~= lastCheck then elapsed = 0 end
    lastCheck = check
    if check == -2 or check > 0 then elapsed = math.min(10, elapsed + dt) end
    set(progress, elapsed)
    local failed = point < 0 or (point > 0 and point == get(fault))
    local complete = elapsed >= 10 - 1e-6
    local lit = on and (point < 0 or (complete and (check == -2 or failed)))
    set(testResult, (lit and failed) and -1 or (complete and 1 or 0))
    set(warning, (lit or (on and point == 0 and get(fault) > 0)) and 1 or 0)
    if on then approach(lamp, lit and 1 or 0, dt * 12) else set(lamp, 0) end
end

function update()
    local dt = math.max(0, get(frame))
    local selectorsValid = true
    for i, knob in ipairs(dials) do
        local index = math.floor(get(knob.input) + 0.5) - knob.first + 1
        if index < 1 or index > #knob.angles then selectorsValid = false end
        index = math.max(1, math.min(index, #knob.angles))
        positions[i] = index + knob.first - 1
        approach(knob.output, knob.angles[index], dt * 500)
    end
    approach(leverTravel, get(lever), dt * 12)
    approach(buttonTravel, get(button), dt * 18)

    -- Return the lever through the notch before the cover descends.
    if get(cover) == 0 or get(lidTravel) < 0.99 then
        set(guarded, 0)
    end
    approach(switchTravel, get(guarded), dt * 8)
    if get(cover) == 1 or get(switchTravel) <= 0.001 then
        approach(lidTravel, get(cover), dt * 4)
    end
    updateIndicators(dt, selectorsValid)
end
