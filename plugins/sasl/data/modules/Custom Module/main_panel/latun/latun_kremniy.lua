-- Local, command-driven ground station. One event per frame, no radio transport.
local base = "tu154b2/custom/latun/"
local ground = base .. "kremniy/"
local frame = globalPropertyf("tu154b2/custom/time/frame_time")
local channel = createGlobalPropertyi(ground .. "control", 1)
local expected = createGlobalPropertyi(ground .. "expected_code", 1)
local query = createGlobalPropertyi(ground .. "query", 0)
local paired = createGlobalPropertyi(ground .. "phase", 0)
local reference = createGlobalPropertyi(ground .. "reference", 0)
local pending, countdown, savedControl = nil, nil, nil

local function bind(name, description)
    local command = sasl.createCommand(ground .. name, "Kremniy-2: " .. description)
    sasl.registerCommandHandler(command, 0, function(phase)
        if phase == 0 then pending = name end
        return 0
    end)
end
bind("general", "general interrogation")
bind("check", "control interrogation")
bind("pair", "general then control interrogation")

function update()
    local event, phase = 0, 0
    if pending then
        -- A new operator request supersedes a pending pair.
        countdown = nil
        savedControl = get(channel) == 2 and 2 or 1
        set(reference, math.max(1, math.min(12, get(expected))))
        event = pending == "check" and savedControl + 1 or 1
        if pending == "pair" then
            countdown, phase = 0.8, 1 -- display spacing, not a radio timing
        end
        pending = nil
    elseif countdown then
        countdown = countdown - math.max(0, get(frame))
        if countdown <= 0 then
            event, phase, countdown = savedControl + 1, 2, nil
        end
    end
    set(query, event) -- 1 general, 2 K1, 3 K2
    set(paired, phase)
end
