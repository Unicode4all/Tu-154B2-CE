-- Block 8AK: 8Pr-3 and 8Pr-2 precede the two linked contacts of 8-V1.
local base = "tu154b2/custom/latun/"
local dc = globalPropertyf(base .. "block25/dc_volts")
local ac = globalPropertyf(base .. "block25/ac_volts")
local dcFuse = createGlobalPropertyi(base .. "failures/8pr3", 0)
local acFuse = createGlobalPropertyi(base .. "failures/8pr2", 0)
local dcOut = createGlobalPropertyf(base .. "block8ak/dc_volts", 0)
local acOut = createGlobalPropertyf(base .. "block8ak/ac_volts", 0)
local power = globalPropertyi(base .. "controls/power")
local socket = createGlobalPropertyf(base .. "block8ak/8g1_volts", 0)
local code = createGlobalPropertyi(base .. "controls/code", 1)
local distress = createGlobalPropertyi(base .. "controls/distress", 0)
local guard = createGlobalPropertyi(base .. "controls/guard", 0)
local guardTravel = createGlobalPropertyf(base .. "animation/guard", 0)
local leverTravel = createGlobalPropertyf(base .. "animation/distress", 0)
local frame = globalPropertyf("tu154b2/custom/time/frame_time")
local contact = createGlobalPropertyi(base .. "block8ak/code", 0)
local emergency = createGlobalPropertyi(base .. "block8ak/distress", 0)

local function bind(name, description, action)
    local command = sasl.createCommand(base .. name, "Latun SRO-2: " .. description)
    sasl.registerCommandHandler(command, 0, function(phase)
        if phase == 0 then action() end
        return 0
    end)
end
local function toggle(prop)
    set(prop, get(prop) == 1 and 0 or 1)
end
bind("toggle_power", "toggle power", function() toggle(power) end)
local function unlocked()
    return get(guard) == 1 and get(guardTravel) == 1
end
bind("toggle_guard", "lift or close distress guard", function()
    toggle(guard)
    if get(guard) == 0 then set(distress, 0) end
end)
bind("toggle_distress", "toggle distress", function()
    if unlocked() then toggle(distress) end
end)
bind("code_up", "next code", function() set(code, math.min(12, get(code) + 1)) end)
bind("code_down", "previous code", function() set(code, math.max(1, get(code) - 1)) end)

local remote = createGlobalPropertyi(base .. "sim/remote_8b", 0)
local remoteCode = createGlobalPropertyi(base .. "controls/remote_code", 1)
function update()
    -- Enforce the interlock for direct dataref writes as well as commands.
    if not unlocked() then set(distress, 0) end
    local dt = math.max(0, get(frame))
    local lever = get(leverTravel)
    if get(distress) == 1 then
        set(leverTravel, math.min(1, lever + dt * 10))
    else
        set(leverTravel, math.max(0, lever - dt * 10))
    end
    if get(guard) == 1 then
        set(guardTravel, math.min(1, get(guardTravel) + dt * 5))
    elseif get(leverTravel) == 0 then
        -- The cover cannot pass the raised lever.
        set(guardTravel, math.max(0, get(guardTravel) - dt * 5))
    end
    local closed = get(power) == 1
    -- 8-G1 is across the incoming AC pair before 8Pr-2 and 8-V1.
    set(socket, get(ac))
    local voltage = closed and get(dcFuse) == 0 and get(dc) or 0
    set(dcOut, voltage)
    set(acOut, closed and get(acFuse) == 0 and get(ac) or 0)

    local position = math.max(1, math.min(12, get(code)))
    if position ~= get(code) then set(code, position) end
    -- Fig. 78: when 8B is installed it takes over the code contacts.
    if get(remote) == 1 then position = math.max(1, math.min(12, get(remoteCode))) end
    set(contact, voltage >= 18 and position or 0)
    set(emergency, voltage >= 18 and get(distress) == 1 and 1 or 0)
end
