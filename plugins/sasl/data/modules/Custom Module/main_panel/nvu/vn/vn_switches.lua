-- Switch-session policy. The core performs the paced writes because switch
-- timing is also part of its power-readiness state machine.

function VN.switches.publish_diss_ready()
    set(vn_diss_ready, get(diss_mode_ind) == 1 and 1 or 0)
end

VN.switches.surface = { timer = 0, over_water = false, wet_dwell = 0, dry_dwell = 0 }

-- СУША/МОРЕ selection for the DISS surface switch (0 = МОРЕ, 1 = СУША).
-- Real procedure selects МОРЕ over water; a wrong position degrades the
-- Doppler groundspeed. Probes the terrain under the aircraft and reports the
-- desired position only after the surface has been consistent for 30 s so
-- coastlines and rivers do not flap the switch; nil = leave it alone.
function VN.switches.desired_diss_surface(passed)
    passed = passed or 0
    local surface = VN.switches.surface
    surface.timer = surface.timer - passed
    if surface.timer <= 0 then
        surface.timer = 2
        local _, ground_x, _, _, _, _, _, _, _, _, wet =
            sasl.probeTerrain(get(local_x), get(local_y), get(local_z))
        if ground_x ~= nil then
            surface.over_water = wet == 1
        end
    end

    if surface.over_water then
        surface.wet_dwell = surface.wet_dwell + passed
        surface.dry_dwell = 0
    else
        surface.dry_dwell = surface.dry_dwell + passed
        surface.wet_dwell = 0
    end

    if surface.wet_dwell >= 30 then
        return 0
    end
    if surface.dry_dwell >= 30 then
        return 1
    end
    return nil
end

function VN.switches.should_set_calc_source(already_set)
    return not already_set and get(vn_wind_fallback_active) == 0
end

function VN.switches.reset()
    set(vn_diss_ready, 0)
    VN.switches.surface.timer = 0
    VN.switches.surface.over_water = false
    VN.switches.surface.wet_dwell = 0
    VN.switches.surface.dry_dwell = 0
end
