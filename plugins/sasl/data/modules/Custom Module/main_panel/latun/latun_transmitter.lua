-- Transmit side of 5-OM, downstream of the control-identification contact.
local base = "tu154b2/custom/latun/"
local decoded = globalPropertyi(base .. "block5om/decoded")
local active = globalPropertyi(base .. "iff/active_code")
local inhibit = globalPropertyi(base .. "unit81/inhibit")
local distress = globalPropertyi(base .. "block8ak/distress")
local reply = createGlobalPropertyi(base .. "iff/reply", 0)
local code = createGlobalPropertyi(base .. "iff/reply_code", 0)
local pulses = createGlobalPropertyi(base .. "iff/pulse_count", 0)

function update()
    local send = get(decoded) > 0 and get(active) > 0 and get(inhibit) == 0
    set(reply, send and (get(distress) == 1 and 2 or 1) or 0)
    set(code, send and get(active) or 0)
    set(pulses, send and (get(distress) == 1 and 2 or 1) or 0)
end
