-- ВШ0.206.029 ТО, pp. 21-22 and figs. 71-72. The MA-250 is an
-- alternative installation. Its regulator cannot change the aircraft bus.
local base = "tu154b2/custom/latun/"
local bus = globalPropertyf("tu154b2/custom/elec/bus115_1_volt")
local dc = globalPropertyf("tu154b2/custom/elec/bus27_volt_left")
local converter = createGlobalPropertyi(base .. "sim/ma250", 0)
local power = createGlobalPropertyi(base .. "controls/power", 0)
local trim = createGlobalPropertyf(base .. "controls/voltage_trim", 0)
local resistance = createGlobalPropertyf(base .. "block8ak/8r1_ohms", 195)
local startFuse = createGlobalPropertyi(base .. "failures/8pr1", 0)
local output = createGlobalPropertyf(base .. "ma250/ac_volts", 0)
local source = createGlobalPropertyf(base .. "supply/ac_volts", 0)

local function adjust(value)
    set(trim, math.max(-1, math.min(1, value)))
end
local function bind(name, delta)
    local command = sasl.createCommand(base .. name, "Latun MA-250: " .. name)
    sasl.registerCommandHandler(command, 0, function(phase)
        if phase == 0 then adjust(get(trim) + delta) end
        return 0
    end)
end
bind("voltage_up", 0.02)
bind("voltage_down", -0.02)

function update()
    if math.abs(get(trim)) > 1 then adjust(get(trim)) end
    -- Table on p. 151: 390 ohms end to end. Assume a linear wiper.
    set(resistance, (1 - get(trim)) * 195)
    local installed = get(converter) == 1
    local running = installed and get(power) == 1 and get(dc) >= 18 and get(startFuse) == 0
    -- Assumed linear travel, +/-5 V. 8-R1 acts on the excitation circuit.
    local volts = running and (115 + 5 * get(trim)) or 0
    set(output, volts)
    set(source, installed and volts or get(bus))
end
