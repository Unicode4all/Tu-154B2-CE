local tilt = globalPropertyf("sim/cockpit2/EFIS/EFIS_weather_tilt")
local stabilization_sw = globalPropertyi("sim/custom/switchers/ovhd/groza_2")
local tilt_commanded = globalPropertyf("tu154b2/custom/switchers/console/rls_tilt")

function update()
    set(antenna_elevation, get(scan_active) == 1 and get(tilt) or 0)
    set(antenna_speed_dps, math.abs(get(antenna_velocity)))
end

-- Drive the installed switches so the existing controller remains authoritative.
local function command(name, description, action)
    sasl.registerCommandHandler(sasl.createCommand("tu154b2/radar/" .. name, description), 0,
        function(phase)
            if phase == 0 then action() end
            return 1
        end)
end

command("stabilization_toggle", "Toggle radar stabilization", function()
    set(stabilization_sw, 1 - get(stabilization_sw))
end)
command("tilt_up", "Radar tilt up", function()
    set(tilt_commanded, math.max(-10, get(tilt_commanded) - 1))
end)
command("tilt_down", "Radar tilt down", function()
    set(tilt_commanded, math.min(10, get(tilt_commanded) + 1))
end)
