-- Block 5-OM. DC relay/fan supply, rectifier start and discrete reply events.
local base = "tu154b2/custom/latun/"
local dc = globalPropertyf(base .. "block8ak/dc_volts")
local ac = globalPropertyf(base .. "block8ak/ac_volts")
local code = globalPropertyi(base .. "block5om/locked_code")
local query = globalPropertyi(base .. "antennas/query")
local frame = globalPropertyf("tu154b2/custom/time/frame_time")
local rectifierFault = createGlobalPropertyi(base .. "failures/rectifier", 0)
local receiverFault = createGlobalPropertyi(base .. "failures/receiver", 0)
local transmitterFault = createGlobalPropertyi(base .. "failures/transmitter", 0)
local fan = createGlobalPropertyi(base .. "block5om/fan", 0)
local elapsed = createGlobalPropertyf(base .. "block5om/warmup_seconds", 0)
local rectified = createGlobalPropertyi(base .. "block5om/rectifier_ready", 0)
local active = createGlobalPropertyi(base .. "iff/active_code", 0)
local decoded = createGlobalPropertyi(base .. "block5om/decoded", 0)
local previousCode = 0
local warmup = 0
local legacy = createGlobalPropertyi(base .. "sim/legacy_020", 0)
local delaySetting = createGlobalPropertyf(base .. "sim/thermal_seconds", 90)
local heaterFault = createGlobalPropertyi(base .. "failures/5pr2", 0)
local hvFault = createGlobalPropertyi(base .. "failures/5pr1", 0)
local thermalFault = createGlobalPropertyi(base .. "failures/5r2", 0)
local fanFault = createGlobalPropertyi(base .. "failures/fan", 0)
local heaters = createGlobalPropertyi(base .. "block5om/heaters", 0)
local thermal = createGlobalPropertyi(base .. "block5om/thermal_ready", 0)
local hv = createGlobalPropertyi(base .. "block5om/high_voltage", 0)
local test = createGlobalPropertyi(base .. "controls/test_1khz", 0)
local checkReceiver = createGlobalPropertyi(base .. "controls/check_12v1", 0)
local oscillator = createGlobalPropertyi(base .. "block5om/oscillator", 0)
local testing = createGlobalPropertyi(base .. "block5om/test_active", 0)
local toggle = sasl.createCommand(base .. "toggle_1khz", "Latun 5-OM / 24: PR / 1 kHz")
sasl.registerCommandHandler(toggle, 0, function(phase)
    if phase == 0 then set(test, get(test) == 1 and 0 or 1) end
    return 0
end)
local lastLegacy = get(legacy)

function update()
    -- Original thermal relay range (pp. 54, 78) versus later 020M crew indications.
    local delay = get(legacy) == 1 and math.max(60, math.min(210, get(delaySetting))) or 1.5
    if get(legacy) ~= lastLegacy then warmup = 0 end
    lastLegacy = get(legacy)
    local relays = get(dc) >= 18
    set(fan, relays and get(fanFault) == 0 and 1 or 0)
    local heating = get(ac) > 100 and get(heaterFault) == 0
    set(heaters, heating and 1 or 0)
    if relays and heating and get(rectifierFault) == 0 then
        warmup = math.min(delay, warmup + math.max(0, get(frame)))
    else
        warmup = 0
    end
    set(elapsed, warmup)
    local hot = warmup >= delay and get(thermalFault) == 0
    local energized = hot and get(code) > 0 and get(hvFault) == 0
    set(thermal, hot and 1 or 0)
    set(rectified, hot and 1 or 0)
    set(hv, energized and 1 or 0)

    -- Block 24 self-start exercises the reply channel without a ground query.
    -- Present its indication locally, never as a received ground reply.
    local service = get(test) == 1
    set(testing, service and energized and get(transmitterFault) == 0 and 1 or 0)
    -- 12-4M receiver check disconnects the local oscillator (p. 74).
    local receiving = hot and get(receiverFault) == 0 and get(checkReceiver) == 0
    set(oscillator, receiving and 1 or 0)
    local available = energized and receiving and not service
    local selected = available and get(code) or 0
    -- Requests arrive at frame start. Crossing the warmup threshold during
    -- this frame cannot retroactively answer one received while cold.
    local stable = selected > 0 and previousCode == selected
    set(decoded, stable and get(query) or 0)
    previousCode = selected
    set(active, get(transmitterFault) == 0 and selected or 0)
end
