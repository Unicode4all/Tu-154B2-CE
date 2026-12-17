-- Local events only. RTE 113.00.00 lists forward and aft aerials in I and III.
local base = "tu154b2/custom/latun/"
local paths = {}
for i, name in ipairs({"i_front", "i_aft", "iii_front", "iii_aft", "ii_front", "ii_aft"}) do
    paths[i] = createGlobalPropertyi(base .. "failures/antenna_" .. name, 0)
end
local request = createGlobalPropertyi(base .. "sim/interrogation", 0)
local ground = globalPropertyi(base .. "kremniy/query")
local route = createGlobalPropertyi(base .. "kremniy/path", 3)
local coincidence = createGlobalPropertyi(base .. "antennas/coincidence", 0)
local event = createGlobalPropertyi(base .. "antennas/query", 0)
local received = createGlobalPropertyi(base .. "antennas/received", 0)
local previous, demo = 0, false
local cmd = sasl.createCommand(base .. "demo_reply", "Latun SRO-2: simulate a ground interrogation")
sasl.registerCommandHandler(cmd, 0, function(phase)
    if phase == 0 then demo = true end
    return 0
end)

function update()
    local input = get(request)
    local path = input ~= previous and input or 0
    previous = input
    local query = get(ground)
    if query > 0 then path = get(route) elseif demo then path = 3 end
    demo = false
    -- pp. 18-19. 1/2 denote I+III, 5/6 II+III. Both receivers must
    -- see the event in the same hemisphere. 3/4 are autonomous III.
    local paired = path == 1 or path == 2 or path == 5 or path == 6
    local third = path % 2 == 1 and 3 or 4
    local connected = paths[path] and get(paths[path]) == 0 and get(paths[third]) == 0
    set(coincidence, paired and connected and 1 or 0)
    set(received, connected and path or 0)
    set(event, connected and math.max(1, query) or 0)
end
