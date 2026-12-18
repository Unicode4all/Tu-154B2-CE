-- Functional reconstruction of control identification. See README for evidence
-- and limits of the block assignments. Only symbolic K1/K2 events enter here.
local base = "tu154b2/custom/latun/"
local dc = globalPropertyf(base .. "block8ak/dc_volts")
local decoded = globalPropertyi(base .. "block5om/decoded")
local selector = createGlobalPropertyi(base .. "controls/unit81", 1)
local supply = createGlobalPropertyi(base .. "protection/azs_81", 1)
local selectorOpen = createGlobalPropertyi(base .. "failures/block34", 0)
local decoderOpen = createGlobalPropertyi(base .. "failures/block30", 0)
local monitorOpen = createGlobalPropertyi(base .. "failures/block36", 0)
local assignment = createGlobalPropertyi(base .. "unit81/assignment", 0)
local ready = createGlobalPropertyi(base .. "unit81/ready", 0)
local control = createGlobalPropertyi(base .. "unit81/received", 0)
local inhibit = createGlobalPropertyi(base .. "unit81/inhibit", 0)
local monitor = createGlobalPropertyi(base .. "unit81/monitor", 0)
-- Ka-32 RTO 4.4.39 names three checks, without tolerances. Represent
-- measurements as pass/fail only. These are local simulation fault inputs.
local insensitive = createGlobalPropertyi(base .. "failures/30_sensitivity", 0)
local weak = createGlobalPropertyi(base .. "failures/30_amplitude", 0)
local short = createGlobalPropertyi(base .. "failures/30_duration", 0)
local cable = createGlobalPropertyi(base .. "failures/81_link", 0)
local match = createGlobalPropertyi(base .. "unit81/match", 0)
local amplitude = createGlobalPropertyi(base .. "unit81/amplitude_ok", 0)
local duration = createGlobalPropertyi(base .. "unit81/duration_ok", 0)
local pulse = createGlobalPropertyi(base .. "unit81/output", 0)
local check = createGlobalPropertyi(base .. "unit81/bench_result", 0)
local pending = false
local bench = sasl.createCommand(base .. "check_81", "Latun 81: isolated block 30 check")
sasl.registerCommandHandler(bench, 0, function(phase)
    if phase == 0 then pending = true end
    return 0
end)

-- A separate fixture can test block 30 without 34, 36 or a live 020M reply.
local function evaluate(input, assignment, working)
    local received = working and get(insensitive) == 0 and input or 0
    local matched = received > 0 and received == assignment
    local level = matched and get(weak) == 0
    local width = matched and get(short) == 0
    return received, matched, level, width
end

local cmd = sasl.createCommand(base .. "toggle_unit81", "Latun 81: K1 / K2")
sasl.registerCommandHandler(cmd, 0, function(phase)
    if phase == 0 then set(selector, get(selector) == 1 and 2 or 1) end
    return 0
end)

function update()
    -- 34. Preserve the old assignment readback for unsupported selector IDs.
    local powered = get(dc) >= 18 and get(supply) == 1
    local selected = powered and get(selectorOpen) == 0 and math.max(0, get(selector)) or 0
    set(assignment, selected)

    -- 30. A matching control query interrupts this reply alone. The common
    -- code selector and transmitter readiness do not change.
    local working = powered and get(decoderOpen) == 0
    local valid = working and (selected == 1 or selected == 2)
    local input = math.max(0, get(decoded) - 1)
    local received, matched, level, width = evaluate(input, selected, working)
    local output = valid and level and width
    local blocked = output and get(cable) == 0
    set(match, matched and 1 or 0)
    set(amplitude, level and 1 or 0)
    set(duration, width and 1 or 0)
    set(pulse, output and 1 or 0)
    set(ready, valid and 1 or 0)
    set(control, received)
    set(inhibit, blocked and 1 or 0)

    -- Fixture stimulus never enters the aircraft query or inhibit lines.
    if pending then
        pending = false
        local seen, _, amp, span = evaluate(1, 1, get(decoderOpen) == 0)
        local result = 1
        if get(decoderOpen) ~= 0 then result = -1
        elseif seen == 0 then result = -2
        elseif not amp then result = -3
        elseif not span then result = -4 end
        set(check, result)
    end

    -- 36. Passive simulator monitor, isolated from the inhibit circuit.
    -- Hold the last control observation until the next query or loss of supply.
    if not powered or get(monitorOpen) ~= 0 or get(decoded) == 1 then
        set(monitor, 0)
    elseif get(decoded) > 1 then
        -- Observe local output. An open downstream cable is invisible here.
        if not valid or received == 0 then set(monitor, -1)
        elseif matched and not output then set(monitor, -2)
        else set(monitor, output and 1 or 2) end
    end
end
