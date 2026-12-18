
local base = "tu154b2/custom/parol/"
local leftBus = globalPropertyf("tu154b2/custom/elec/bus27_volt_left")
local rightBus = globalPropertyf("tu154b2/custom/elec/bus27_volt_right")
local running = globalPropertyi(base .. "block55m/running")
local settingMarker = globalPropertyi(base .. "block55m/right_knob_pull")
local dial = globalPropertyf(base .. "block55m/time_seconds")
local longWindow = globalPropertyi(base .. "block55m/contact_2_7")
local shortWindow = globalPropertyi(base .. "block55m/contact_7_5")
local passes = globalPropertyi(base .. "block55m/marker_passes")
local powered = createGlobalPropertyi(base .. "indication/powered", 0)
local alert = createGlobalPropertyi(base .. "indication/marker_alert", 0)
local clockReady = createGlobalPropertyi(base .. "iff/clock_ready", 0)
local slot = createGlobalPropertyi(base .. "iff/demo_slot", 1)
-- Block 485U. The clock continues to run during manual selection.
local selector = createGlobalPropertyi(base .. "controls/key_mode", 0)
local selected = createGlobalPropertyi(base .. "iff/selected_demo_slot", 1)
local kd = createGlobalPropertyi(base .. "indication/kd", 0)
local kp = createGlobalPropertyi(base .. "indication/kp", 0)
local function bindMode(name, position)
    local cmd = sasl.createCommand(base .. "key_" .. name, "Parol 485U: " .. name)
    sasl.registerCommandHandler(cmd, 0, function(phase)
        if phase == 0 then set(selector, position) end
        return 0
    end)
end
bindMode("auto", 0)
bindMode("kd", 1)
bindMode("transition", 2)
bindMode("kp", 3)

local function updateSelection(power)
    local mode = get(selector)
    if mode < 0 or mode > 3 then mode = 0 end
    -- Simulate the Mi-171 lamp check near 23:50 on day one. The contact
    -- gating and mirrored return on day two are preview assumptions.
    -- Read levels so power restoration and large frames land on the dial.
    local t = get(dial)
    local early = get(longWindow) == 1 and get(shortWindow) == 1
        and t % 86400 >= 23 * 3600 + 50 * 60
    local autoKP = (t >= 86400) ~= early
    set(slot, autoKP and 2 or 1)
    local showKP = mode >= 2 or (mode == 0 and autoKP)
    set(selected, showKP and 2 or 1)
    set(kd, power and not showKP and 1 or 0)
    set(kp, power and showKP and 1 or 0)
end
local lastPasses = get(passes)
-- Separate operating panel selector, available as a bindable command.
local reserve = createGlobalPropertyi(base .. "controls/reserve", 0)
local reminder = false
local toggle = sasl.createCommand(base .. "toggle_reserve", "Parol: working / reserve")
sasl.registerCommandHandler(toggle, 0, function(phase)
    if phase == 0 then set(reserve, get(reserve) == 0 and 1 or 0) end
    return 0
end)

function update()
    local count = get(passes)
    local crossings = math.max(0, count - lastPasses)
    lastPasses = count

    local hasPower = math.max(get(leftBus), get(rightBus)) >= 18
    local setting = get(settingMarker) ~= 0
    set(powered, hasPower and 1 or 0)
    set(clockReady, (get(running) == 1 and not setting) and 1 or 0)

    updateSelection(hasPower)

    -- Separate reserve reminder, independent of the 433 test lamp.
    if not hasPower or get(reserve) == 1 then
        reminder = false
    elseif not setting and crossings > 0 then
        reminder = true
    end
    set(alert, reminder and 1 or 0)
end
