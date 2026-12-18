-- Read the panel contacts and transceiver feedback after both have updated.
local base = "tu154b2/custom/latun/"
local code = globalPropertyi(base .. "block5om/locked_code")
local testing = globalPropertyi(base .. "block5om/test_active")
local darkCode = createGlobalPropertyi(base .. "failures/8l3", 0)
local darkPower = createGlobalPropertyi(base .. "failures/8l1", 0)
local darkNeon = createGlobalPropertyi(base .. "failures/8l2", 0)
local distress = globalPropertyi(base .. "block8ak/distress")
local supply = globalPropertyi(base .. "block5om/rectifier_ready")
local legacy = globalPropertyi(base .. "sim/legacy_020")
local active = globalPropertyi(base .. "iff/active_code")
local reply = globalPropertyi(base .. "iff/reply")
local frame = globalPropertyf("tu154b2/custom/time/frame_time")
local function lamp(name)
    return createGlobalPropertyf(base .. "indication/" .. name, 0)
end
local selected, power = lamp("code"), lamp("power")
local emergency, emission = lamp("distress"), lamp("emission")
local answer = lamp("answer")
local flash = 0

function update()
    local enabled = get(legacy) == 1 or get(supply) == 1
    set(selected, enabled and get(code) > 0 and get(darkCode) == 0 and 1 or 0)
    set(power, get(darkPower) == 0 and get(supply) or 0)
    set(emergency, get(distress))
    if get(active) == 0 then
        flash = 0
    elseif get(reply) > 0 then
        flash = 0.15
    end
    -- Tu-154B RLE 4.3.14.16 describes OTVET. Keep the existing emission output.
    set(answer, flash > 0 and 1 or 0)
    set(emission, get(darkNeon) == 0 and (flash > 0 or get(testing) == 1) and 1 or 0)
    flash = math.max(0, flash - math.max(0, get(frame)))
end
