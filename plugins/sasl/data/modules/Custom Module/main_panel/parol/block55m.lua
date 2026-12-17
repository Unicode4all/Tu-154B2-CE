-- Block 55M mechanical clock. Keep elapsed time in Lua doubles so that
-- short frames still advance the clock late in the second day.
local base = "tu154b2/custom/parol/"
local prefix = base .. "block55m/"
local clockHour = createGlobalPropertyf(base .. "clock/hour", 0)
local clockMinute = createGlobalPropertyf(base .. "clock/minute", 0)
local clockOffset = createGlobalPropertyf(base .. "clock/offset", 0)
local daySeconds = 86400
local cycle = 2 * daySeconds
local shortCycle = 4 * 3600
-- Mechanical drum angles in degrees. Zero is the start of day one.
local bpbAngle = createGlobalPropertyf(prefix .. "bpb_angle", 0)
local bpmAngle = createGlobalPropertyf(prefix .. "bpm_angle", 0)
-- Drum contact pairs only. 1 = closed, 0 = open. These are mechanical
-- positions, independent of supply voltage and external circuit wiring.
local function contact(pair, period, onHour, onMinute, offHour, offMinute)
    local output = createGlobalPropertyi(prefix .. "contact_" .. pair, 0)
    local start = onHour * 3600 + onMinute * 60
    local duration = (offHour * 3600 + offMinute * 60 - start) % period
    return function(seconds, before)
        -- Include the closing instant and exclude the opening instant.
        local closed = (seconds - start) % period < duration
        set(output, closed and 1 or 0)
        -- Count closing edges even when an entire closed interval fits in a frame.
        if seconds <= before then return 0 end
        return math.floor((seconds - start) / period)
             - math.floor((before - start) / period)
    end
end

local contactClosures = createGlobalPropertyi(prefix .. "contact_closures", 0)
local contacts = {
    -- BPB hours count from the start of day one. Pair 2-7 repeats daily.
    contact("2_6", cycle,      24,  3, 0, 13),
    contact("2_7", daySeconds, 22, 30, 1, 30),
    contact("2_8", cycle,      46, 35, 1, 25),
    -- BPM repeats twelve times per full clock cycle.
    contact("7_4", shortCycle,  0,  0, 0, 26),
    contact("7_5", shortCycle,  3, 45, 0, 15),
}

local utc = globalPropertyf("sim/time/zulu_time_sec")
local frameTime = globalPropertyf("tu154b2/custom/time/frame_time")
local clockTime = createGlobalPropertyf(prefix .. "time_seconds", 0)
local reserve = createGlobalPropertyf(prefix .. "reserve_seconds", cycle)
local drift = createGlobalPropertyf(prefix .. "drift", 0)
local running = createGlobalPropertyi(prefix .. "running", 1)
local pull = createGlobalPropertyi(prefix .. "left_knob_pull", 0)
local markerPull = createGlobalPropertyi(prefix .. "right_knob_pull", 0)
-- Separate wheel counters from the visible shaft angles. Continuous holds
-- produce fractional steps, and the left shaft has a one-way ratchet.
local function knob(side)
    local name = prefix .. side .. "_knob_"
    local input = createGlobalPropertyf(name .. "turn", 0)
    return {
        input = input, last = get(input),
        angle = createGlobalPropertyf(name .. "angle", 0),
        travel = createGlobalPropertyf(name .. "travel", 0)
    }
end
local left, right = knob("left"), knob("right")

local function moveKnob(k, pulled, dt)
    local value = get(k.input)
    local delta = value - k.last
    k.last = value
    local position = get(k.travel)
    local step = dt / 0.10
    set(k.travel, pulled and math.min(1, position + step) or math.max(0, position - step))
    return delta
end
local day = createGlobalPropertyi(prefix .. "day", 1)
local hour = createGlobalPropertyf(prefix .. "hour_hand", 0)
local minute = createGlobalPropertyf(prefix .. "minute_hand", 0)
-- Keep the existing translation dataref for the shutter only.
local shutter = createGlobalPropertyf(prefix .. "running_indicator", 1)
local stripeAngle = createGlobalPropertyf(prefix .. "stripe_angle", 0)
local stripePhase = 0
-- Shutter travel in simulated seconds. Phase 0 covers the stripe, 1 clears it.
local shutterTravel = 0.18
local shutterPhase

local hours = globalPropertyf("tu154b2/custom/gauges/clock_24_hours")
local minutes = globalPropertyf("tu154b2/custom/gauges/clock_24_mins")
local marker = globalPropertyf("tu154b2/custom/gauges/clock_24_red")
-- Count forward passages in the mechanical time domain. The panel consumes
-- changes to this counter, so it need not sample a particular clock tick.
local markerPasses = createGlobalPropertyi(prefix .. "marker_passes", 0)
-- Independent marker, initially at the position in the reference photo.
set(marker, 156)

local t, spring
local lastTime, lastReserve

function update()
    local dt = math.max(0, get(frameTime))
    if not t then
        -- Initial crew setting for the 6201 installation, day one MSK.
        -- The mechanical clock subsequently runs independently of sim UTC.
        t = (get(utc) + 3 * 3600) % daySeconds
        dt = 0
    elseif get(clockTime) ~= lastTime then
        t = get(clockTime)
    end
    if get(reserve) ~= lastReserve then
        spring = math.max(0, get(reserve))
    end

    local released = get(pull) == 0
    local settingMarker = get(markerPull) ~= 0
    local turns = math.max(0, -moveKnob(left, not released, dt))
    local markerTurns = moveKnob(right, settingMarker, dt)
    if released then
        -- One winding step restores one hour of the two-day reserve.
        turns = math.min(turns, math.max(0, cycle - spring) / 3600)
        spring = spring + turns * 3600
    else
        t = t + turns * 60
    end
    set(left.angle, (get(left.angle) - turns * 12) % 360)
    set(right.angle, (get(right.angle) + markerTurns * 12) % 360)
    if settingMarker and markerTurns ~= 0 then
        set(marker, (get(marker) + markerTurns * 0.25) % 360)
    end
    -- Only spring-driven travel generates events. Setting the hands updates
    -- the instantaneous contact states without sweeping through missed edges.
    local before = t
    if released then
        local elapsed = math.min(dt, spring)
        local travel = elapsed * (1 + get(drift) / daySeconds)
        t = t + travel
        -- One turn per 40 seconds of train motion, even behind the shutter.
        stripePhase = (stripePhase + travel) % 40
        if not settingMarker and t > before then
            -- Compare before wrapping the two-day dial, including midnight.
            -- A manual change to either hand never traverses this interval.
            local target = (get(marker) % 360) * 240
            local passes = math.floor((t - target) / daySeconds)
                - math.floor((before - target) / daySeconds)
            if passes > 0 then
                set(markerPasses, get(markerPasses) + passes)
            end
        end
        spring = spring - elapsed
    end
    -- Both drums follow the gear train, including hand setting and drift.
    -- Derive angles from the same double precision time as the hands.
    -- Keep both endpoints unwrapped while counting across day two.
    local closures = 0
    for _, updateContact in ipairs(contacts) do
        closures = closures + updateContact(t, before)
    end
    if closures > 0 then
        set(contactClosures, get(contactClosures) + closures)
    end
    t = t % cycle
    set(bpbAngle, t * 360 / cycle)
    set(bpmAngle, (t % shortCycle) * 360 / shortCycle)
    local active = released and spring > 0 and 1 or 0
    local h = (t % daySeconds) / 240
    local m = (t % 3600) / 10
    set(clockTime, t)
    set(reserve, spring)
    -- Compare with the rounded float values on the next frame to detect edits.
    lastTime, lastReserve = get(clockTime), get(reserve)
    local seconds = lastTime % daySeconds
    set(clockHour, math.floor(seconds / 3600))
    set(clockMinute, math.floor(seconds / 60) % 60)
    -- Signed difference from UTC in seconds, using the nearest midnight.
    set(clockOffset, (seconds - get(utc) + 43200) % daySeconds - 43200)
    set(day, math.floor(t / daySeconds) + 1)
    set(running, active)
    -- Pulling the marker knob blanks the window without stopping the clock.
    set(stripeAngle, stripePhase * 9)
    local visible = not settingMarker
    if not shutterPhase then
        shutterPhase = visible and 1 or 0
    else
        local step = dt / shutterTravel
        if visible then
            shutterPhase = math.min(1, shutterPhase + step)
        else
            shutterPhase = math.max(0, shutterPhase - step)
        end
    end
    set(shutter, shutterPhase * shutterPhase * (3 - 2 * shutterPhase))
    set(hour, h)
    set(minute, m)
    set(hours, h)
    set(minutes, m)
end
