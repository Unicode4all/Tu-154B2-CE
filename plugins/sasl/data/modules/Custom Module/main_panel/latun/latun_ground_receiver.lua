-- Ground sees only the returned event. Silence alone cannot prove inhibition.
local base = "tu154b2/custom/latun/"
local ground = base .. "kremniy/"
local query = globalPropertyi(ground .. "query")
local phase = globalPropertyi(ground .. "phase")
local reference = globalPropertyi(ground .. "reference")
local reply = globalPropertyi(base .. "iff/reply")
local code = globalPropertyi(base .. "iff/reply_code")
local general = createGlobalPropertyi(ground .. "general_code", -1)
local control = createGlobalPropertyi(ground .. "control_code", -1)
local result = createGlobalPropertyi(ground .. "result", 0)
local received = createGlobalPropertyi(ground .. "last_reply", 0)

function update()
    local event = get(query)
    if event == 0 then return end
    local value = get(code)
    set(received, get(reply))
    if event == 1 then
        set(general, value)
        set(control, -1)
    else
        if get(phase) ~= 2 then set(general, -1) end
        set(control, value)
    end
    local first, second = get(general), get(control)
    if first == 0 then set(result, -1) -- no general reply
    elseif first > 0 and first ~= get(reference) then set(result, -2)
    elseif second > 0 then set(result, -3) -- unexpected control response
    elseif first == -1 then set(result, 0) -- isolated silence
    elseif second == -1 then set(result, 1) -- general match only
    else set(result, 2) end -- matching general reply then silence
end
