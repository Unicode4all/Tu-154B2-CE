-- Groza controls, EFIS settings and cockpit lighting. The device draws in radar_screen.lua.

-- define property table
frame_time = globalPropertyf("tu154b2/custom/time/frame_time") -- time of frame

local heading = globalPropertyf("sim/flightmodel/position/psi")
local height_agl = globalPropertyf("sim/flightmodel/position/y_agl")
local velocity_x = globalPropertyf("sim/flightmodel/position/local_vx")
local velocity_z = globalPropertyf("sim/flightmodel/position/local_vz")

-- controls
rls_on = globalPropertyi("tu154b2/custom/switchers/console/rls_on") -- power switch
rls_mode = globalPropertyi("tu154b2/custom/switchers/console/rls_mode") -- mode switch
rls_distance = globalPropertyi("tu154b2/custom/switchers/console/rls_distance") -- distance switch

rls_brt = globalPropertyf("tu154b2/custom/switchers/console/rls_brt") -- brightness
rls_contr = globalPropertyf("tu154b2/custom/switchers/console/rls_contr") -- contrast
rls_signs = globalPropertyf("tu154b2/custom/switchers/console/rls_signs") -- signs
rls_tilt = globalPropertyf("tu154b2/custom/switchers/console/rls_tilt")

-- lamps
rls_ready = globalPropertyf("tu154b2/custom/lights/small/rls_ready") -- ready lamp
rls_weather = globalPropertyf("tu154b2/custom/lights/small/rls_weather") -- weather lamp
rls_retracted = globalPropertyi("tu154b2/custom/b2/groza_ret")
rls_extended = globalPropertyi("sim/custom/b2/groza_ext")
--[[

tu154b2/custom/switchers/console/rls_on
tu154b2/custom/switchers/console/rls_mode
tu154b2/custom/switchers/console/rls_distance


rls_power_sw = globalPropertyi("tu154b2/custom/xap/An24_rls/rls_power_sw") -- power switch
rls_power_cc = globalPropertyf("tu154b2/custom/xap/An24_rls/rls_power_cc") -- power switch
rls_scan_spd = globalPropertyi("tu154b2/custom/xap/An24_rls/rls_scan_spd") -- power switch
rls_mode = globalPropertyi("tu154b2/custom/xap/An24_rls/rls_mode") -- power switch
rls_mode_lamp = globalPropertyi("tu154b2/custom/xap/An24_rls/rls_mode_lamp") -- power switch
rls_bright = globalPropertyf("tu154b2/custom/xap/An24_rls/rls_bright") -- power switch
rls_contr = globalPropertyf("tu154b2/custom/xap/An24_rls/rls_contr") -- power switch
rls_signs = globalPropertyf("tu154b2/custom/xap/An24_rls/rls_signs") -- power switch
--]]


-- power
bus27_volt_right = globalPropertyf("tu154b2/custom/elec/bus27_volt_right")
bus36_volt_pts250_1 = globalPropertyf("tu154b2/custom/elec/bus36_volt_pts250_1")
bus115_3_volt = globalPropertyf("tu154b2/custom/elec/bus115_3_volt")

radar_cc = globalPropertyf("tu154b2/custom/radio/radar_cc") -- РїРѕС‚СЂРµР±Р»РµРЅРёРµ С‚РѕРєР° РѕС‚ Р Р›РЎ Р“СЂРѕР·Р°



-- EFIS controls
map_mode = globalProperty("sim/cockpit2/EFIS/map_mode")
map_mode_is_HSI = globalProperty("sim/cockpit2/EFIS/map_mode_is_HSI")
map_range = globalProperty("sim/cockpit/switches/EFIS_map_range_selector")
wxr_mode = globalProperty("sim/cockpit2/EFIS/EFIS_weather_mode")

EFIS_weather_on = globalProperty("sim/cockpit2/EFIS/EFIS_weather_on")
EFIS_tcas_on = globalProperty("sim/cockpit2/EFIS/EFIS_tcas_on")
EFIS_airport_on = globalProperty("sim/cockpit2/EFIS/EFIS_airport_on")
EFIS_vor_on = globalProperty("sim/cockpit2/EFIS/EFIS_vor_on")
EFIS_ndb_on = globalProperty("sim/cockpit2/EFIS/EFIS_ndb_on")

EFIS_weather_alpha = globalProperty("sim/cockpit/switches/EFIS_weather_alpha")


EFIS_fix_on = globalProperty("sim/cockpit2/EFIS/EFIS_fix_on")
EFIS_page = globalProperty("sim/cockpit2/EFIS/EFIS_page[0]")
EFIS_fail = globalProperty("sim/operation/failures/rel_efis_2")

sweep_spd = globalProperty("sim/cockpit2/EFIS/EFIS_weather_sweeps_per_sec")

-- engines
eng1_N1 = globalProperty("sim/flightmodel/engine/ENGN_N1_[0]") -- engine 1 rpm
eng2_N1 = globalProperty("sim/flightmodel/engine/ENGN_N1_[1]") -- engine 2 rpm
eng3_N1 = globalProperty("sim/flightmodel/engine/ENGN_N1_[2]") -- engine 3 rpm

ext = globalPropertyi("sim/custom/b2/groza_ext")

kontur_on = globalPropertyi("tu154b2/custom/b2/kontur_on") --
pilot_Z = globalPropertyf("sim/aircraft/view/acf_peZ")
pilot_X = globalPropertyf("sim/aircraft/view/acf_peX")
pilot_head = globalPropertyi("sim/graphics/view/pilots_head_psi")

rls_left = globalPropertyi("tu154b2/custom/switchers/console/rls_left")
rls_right = globalPropertyi("tu154b2/custom/switchers/console/rls_right")
--beam_angle = globalPropertyf("tu154b2/custom/rls/rls_drift_angle")
sec_az = globalProperty("sim/cockpit2/EFIS/EFIS_weather_sector_brg")
sec_width = globalProperty("sim/cockpit2/EFIS/EFIS_weather_sector_width")
radar_fail = globalPropertyi("tu154b2/custom/failures/radar_fail") 
backup_xmt = globalPropertyf("sim/custom/switchers/ovhd/groza_1")
--auto_tilt = globalProperty("sim/cockpit2/EFIS/EFIS_weather_auto_tilt")
elev = globalProperty("sim/cockpit2/EFIS/EFIS_weather_tilt")
gain = globalProperty("sim/cockpit2/EFIS/EFIS_weather_gain")
grz_left = globalPropertyi("tu154b2/custom/switchers/console/rls_left")
grz_right = globalPropertyi("tu154b2/custom/switchers/console/rls_right")
rls_nakl = globalProperty("tu154b2/custom/switchers/console/rls_tilt")
oat = globalPropertyf("sim/weather/aircraft/temperature_ambient_deg_c")
groz_brg = globalPropertyf("tu154b2/custom/rls/rls_az")
ismaster = globalPropertyf("tu154b2/crew/ismaster") -- Master. 0 = plugin not found, 1 = slave 2 = master
local spill_angle = globalPropertyf("tu154b2/custom/lights/rls_beam_angle")
local visor_removed = globalPropertyf("sim/custom/b2/groza_visor_removed")
stab = globalProperty("sim/cockpit2/EFIS/EFIS_weather_stab")
stab_sw = globalProperty("sim/custom/switchers/ovhd/groza_2")
pkp = globalProperty("tu154b2/custom/switchers/ovhd/pkp_left_on")
pkp_fail = globalPropertyi("sim/operation/failures/rel_ss_ahz")
-- db1 = globalPropertyf("tu154b2/custom/controlls/debug1")
-- db2 = globalPropertyf("tu154b2/custom/controlls/debug2")
-- db3 = globalPropertyf("tu154b2/custom/controlls/debug3")
-- db4 = globalPropertyf("tu154b2/custom/controlls/debug4")
-- db5 = globalPropertyf("tu154b2/custom/controlls/debug5")
-- db6 = globalPropertyf("tu154b2/custom/controlls/debug6")
-- arc_array = globalPropertyfa("tu154b2/custom/rls/arc")

local rotary_sound_L = loadSample(moduleDirectory .. '/Custom Sounds/plastic_switch_L.wav')
local switcher_sound_L = loadSample(moduleDirectory .. '/Custom Sounds/metal_switch_L.wav')
local button_sound_L = loadSample(moduleDirectory .. '/Custom Sounds/plastic_btn_L.wav')

local rotary_sound_R = loadSample(moduleDirectory .. '/Custom Sounds/plastic_switch_R.wav')
local switcher_sound_R = loadSample(moduleDirectory .. '/Custom Sounds/metal_switch_R.wav')
local button_sound_R = loadSample(moduleDirectory .. '/Custom Sounds/plastic_btn_R.wav')

local panel_x=-0.02691454
local panel_z=-22.983395
local dist_gain=5
-- Fit to the automatic passes before СНОС. The shape factor flattens
-- the speed through the centre without changing the ±100° endpoints.
local sweep_limit, sweep_rate, sweep_shape = 100, math.pi / 3.382, 0.32
local sweep, sweep_velocity, sweep_phase = 0, 0, 0
local function advanceSweep(dt, leaving_drift)
    if leaving_drift then
        -- Invert the scan curve at the hand-steered bearing and retain
        -- the direction of travel from before manual steering.
        local u = math.max(-1, math.min(1, sweep / sweep_limit))
        local phase = math.atan2(u * math.sqrt(1 + sweep_shape), math.sqrt(1 - u*u))
        sweep_phase = math.cos(sweep_phase) < 0 and math.pi - phase or phase
    end
    if dt <= 0 then return end
    sweep_phase = (sweep_phase + sweep_rate * dt) % (2 * math.pi)
    local c = math.cos(sweep_phase)
    local scale = math.sqrt(1 + sweep_shape * c*c)
    sweep = sweep_limit * math.sin(sweep_phase) / scale
    -- Analytic derivative keeps the speed dataref in step with the beam.
    sweep_velocity = sweep_limit * sweep_rate * (1 + sweep_shape) * c / (scale^3)
end

-- Aim the broad MAP beam at terrain about two thirds of the way out.
-- Keep a small depression near the runway and respect the EFIS tilt limit.
local ground_range_m = { [2] = 30000, [3] = 50000, [4] = 125000, [5] = 250000, [6] = 375000 }
local function groundTilt()
    local distance = ground_range_m[get(rls_distance)] or 125000
    local depression = math.deg(math.atan(get(height_agl) / (distance * 0.65)))
    return -math.max(2, math.min(15, depression))
end

local function driftRate(azimuth)
    -- X-Plane local axes are +X east, -Z north.
    local bearing = math.rad(get(heading) + azimuth)
    local across = get(velocity_x) * math.cos(bearing) + get(velocity_z) * math.sin(bearing)
    -- Match the previous small-angle slope (~0.00413 Hz per km/h per degree).
    return 0.85 * math.abs(across)
end

-- X-Plane reads RGBA, radius, cone cosine, then the unit direction from
-- the dataref. The literal LIGHT_SPILL_CUSTOM arguments use a different order.
-- Linear RGB ratios sampled from the rendered CRT at night. Use the
-- bright sweep for moving reflections and the fading returns for diffuse
-- spill. Exclude the clipped white centres of the live range dots.
local sweep_rgb = {0.62, 1, 0.13}
local glow_rgb = {0.56, 1, 0.14}

local function spill(name, rgb, radius, cone, x, y, z)
    local ref = globalPropertyfa("tu154b2/custom/lights/rls_" .. name)
    local length = math.sqrt(x*x + y*y + z*z)
    local values = {rgb[1], rgb[2], rgb[3], 0, radius, cone, x/length, y/length, z/length}
    for i, value in ipairs(values) do set(ref, value, i) end
    return ref
end

-- Graze the lip from inside the opening. The local -X axis turns with
-- the sweep, parallel to the glass and pointing away from the cap.
local bezel = spill("bezel_spill", sweep_rgb, 0.045, 0.32, -1, 0, 0)
-- Virtual sources in front of the glass, aimed outward and down across
-- the bezel. Keep the centre of the white CRT backing outside the cones.
local panel_l = spill("panel_spill_L", glow_rgb, 0.36, 0.23, -0.68, -0.71, 0.16)
local panel_r = spill("panel_spill_R", glow_rgb, 0.36, 0.23,  0.68, -0.71, 0.16)
local trail_l, trail_r = 0, 0

local function updateSpill(active, drift, angle, dt)
    local level = active and math.max(0, math.min(1, get(rls_brt))) or 0
    local side = math.sin(math.rad(angle))
    -- Estimate both halves of the phosphor without reading back the GPU.
    -- Even in clear weather the sweep and range marks emit light.
    local marks = drift and 0 or get(rls_signs)
    local decay = 10 ^ (-math.max(0, dt) / 3)
    if active and not drift then
        local base = 0.07 + 0.10 * marks
        local left = base + 0.38 * sys_data_tbl.groza_reflect_intensity_L
        local right = base + 0.38 * sys_data_tbl.groza_reflect_intensity_R
        trail_l = trail_l * decay + left * (1 - side) * (1 - decay)
        trail_r = trail_r * decay + right * (1 + side) * (1 - decay)
    else
        trail_l, trail_r = 0, 0
    end
    -- The cockpit lights see the average of many independently moving flecks.
    local live = drift and 0.06 or 0.06 + 0.03 * marks
    local left = level * math.min(1, trail_l + live * (1 - 0.8 * side))
    local right = level * math.min(1, trail_r + live * (1 + 0.8 * side))
    -- The hood blocks the wide panel reflections. Native spill cones
    -- can otherwise reach the adjacent gauges through the housing.
    local bare = get(visor_removed) == 1
    local bounce = bare and 0.80 or 0
    set(panel_l, left * bounce, 4)
    set(panel_r, right * bounce, 4)
    set(hood_left, bare and 0 or left)
    set(hood_right, bare and 0 or right)
    local spot = level * (drift and 0.2 or 1)
    set(bezel, bare and 0.25 * spot or 0, 4)
    set(spill_angle, -90 - angle)
end

local function inn_balance (src_x, src_z, x, z , cam_hdg)

	local hdg_rad = math.rad(cam_hdg)
	-- local x_s = acf_x + src_x * math.cos(hdg_rad) - src_z * math.sin(hdg_rad)
	-- local z_s = acf_z + src_x * math.sin(hdg_rad) + src_z * math.cos(hdg_rad)
	local dist = math.sqrt(math.pow(src_x - x, 2) + math.pow(src_z - z, 2))
	
	if dist < 1 then dist = 1 end
	
	local angle2source = cam_hdg + math.deg(math.atan2(x - src_x, z - src_z)) -- angle from camera to the source
	while angle2source > 180 do angle2source = angle2source - 360 end
	while angle2source < -180 do angle2source = angle2source + 360 end
	local ch_L = (0.2/math.pow(dist,2) + (1 + math.sin(math.rad(angle2source))) ) 
	local ch_R = (0.2/math.pow(dist,2) + (1 + math.sin(math.rad(-angle2source))) )
	if ch_L > 1 then ch_L = 1 end
	if ch_R > 1 then ch_R = 1 end

	
	-- local ch_L = 0.4 + (1 + math.sin(math.rad(cam_hdg))) * 0.7 * 0.6 + (1 - dist / 20)	
	
	-- local ch_R = 0.4 + (1 + math.sin(math.rad(-cam_hdg))) * 0.7 * 0.6 + (1 - dist / 20)
	
	return ch_L, ch_R
end


local notLoaded = true
local start_timer = 0

local function sw_reset()

	if get(eng1_N1) < 5 and get(eng2_N1) < 5 and get(eng3_N1) < 5 then
		set(rls_on, 0)
		set(rls_distance, 4)
	end
	
	notLoaded = false

end


local mode = 0

local power_counter = 0
local power = false


local range = get(map_range)

local power_sw_last = 0
local mode_sw_last = 0
local range_last = 2
local az_sw_last=0
local drift_fade_tmr=0
local power_el = false

local brg_set=0
local brg=0
local wx_gain=1
local wx_tilt=0
local wx_mode=0
--local wx_autotilt=0
local wx_az=0
local wx_speed=0
local wx_sect=101

function update()
	local MASTER = get(ismaster) ~= 1	
	if get(kontur_on) == 0 then
        local passed = get(frame_time)

        start_timer = start_timer + passed

        if notLoaded and start_timer > 0.3 then
            sw_reset()
        end
		
		if get(ext)==1 then
			panel_z=-22.75
		else
			panel_z=-23
		end
        ----- panel sounds------
        local power_switch = get(rls_on)
        if power_switch ~= power_sw_last then 
			local z_pos=get(pilot_Z)
			local x_pos=get(pilot_X)
			local plt_hdg=get(pilot_head)
			local gain_L, gain_R = inn_balance (panel_x, panel_z, x_pos, z_pos , plt_hdg)
			gain_L=gain_L*1000
			gain_R=gain_R*1000
			local dist=1
			if z_pos-panel_z~=0 then
				dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_z,2)+math.pow(x_pos-panel_x,2))/dist_gain)
			end
			setSampleGain(button_sound_L,gain_L*dist)
			setSampleGain(button_sound_R,gain_R*dist)
			playSample(button_sound_L, false)
			playSample(button_sound_R, false)
		end
        power_sw_last = power_switch

        mode = get(rls_mode)
        if mode ~= mode_sw_last then 
			local z_pos=get(pilot_Z)
			local x_pos=get(pilot_X)
			local plt_hdg=get(pilot_head)
			local gain_L, gain_R = inn_balance (panel_x, panel_z, x_pos, z_pos , plt_hdg)
			gain_L=gain_L*1000
			gain_R=gain_R*1000
			local dist=1
			if z_pos-panel_z~=0 then
				dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_z,2)+math.pow(x_pos-panel_x,2))/dist_gain)
			end
			setSampleGain(rotary_sound_L,gain_L*dist)
			setSampleGain(rotary_sound_R,gain_R*dist)
			playSample(rotary_sound_L, false)
			playSample(rotary_sound_R, false)
		end

        range = get(map_range)
        if range ~= range_last then 
			local z_pos=get(pilot_Z)
			local x_pos=get(pilot_X)
			local plt_hdg=get(pilot_head)
			local gain_L, gain_R = inn_balance (panel_x, panel_z, x_pos, z_pos , plt_hdg)
			gain_L=gain_L*1000
			gain_R=gain_R*1000
			local dist=1
			if z_pos-panel_z~=0 then
				dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_z,2)+math.pow(x_pos-panel_x,2))/dist_gain)
			end
			setSampleGain(rotary_sound_L,gain_L*dist)
			setSampleGain(rotary_sound_R,gain_R*dist)
			playSample(rotary_sound_L, false)
			playSample(rotary_sound_R, false)
		end
		range_last = range
		local az_switch = get(rls_left)+get(rls_right)
        if az_switch ~= az_sw_last then 
			local z_pos=get(pilot_Z)
			local x_pos=get(pilot_X)
			local plt_hdg=get(pilot_head)
			local gain_L, gain_R = inn_balance (panel_x, panel_z, x_pos, z_pos , plt_hdg)
			gain_L=gain_L*1000
			gain_R=gain_R*1000
			local dist=1
			if z_pos-panel_z~=0 then
				dist=math.min(1,1/math.sqrt(math.pow(z_pos-panel_z,2)+math.pow(x_pos-panel_x,2))/dist_gain)
			end
			setSampleGain(button_sound_L,gain_L*dist)
			setSampleGain(button_sound_R,gain_R*dist)
			playSample(button_sound_L, false)
			playSample(button_sound_R, false)
		end
		az_sw_last=az_switch

        -- lock some variables
        set(map_mode, 2)
        set(map_mode_is_HSI, 0)
        set(EFIS_page, 0)
        set(EFIS_weather_on, 1)
        set(EFIS_tcas_on, 0)
        set(EFIS_airport_on, 0)
        set(EFIS_vor_on, 0)
        set(EFIS_ndb_on, 0)
        set(EFIS_fix_on, 0)
        set(map_range, get(rls_distance))


		------ Power Logic---------
        power_el = get(bus27_volt_right) > 13 and (get(bus36_volt_pts250_1) > 30 or get(bus115_3_volt) > 100) 

        -- power couner
        if power_switch == 1 and mode == 0 and power_el and power_counter <190 then -- turn ON phase
            power_counter = power_counter + passed * (0.005*get(oat)+1.3)
        elseif (power_switch == 0 or not power_el) and power_counter > 180  then -- turn OFF phase
            power_counter = 180 
        elseif (power_switch == 0 or not power_el) and power_counter > 0 then -- cool down timer
            power_counter = power_counter - passed


        end

        power = groza_test_power or power_counter > 180
		------------ Radar Modes Logic---------------
		local xmt_work=bool2int(get(radar_fail) == 0 or get(backup_xmt)>0) 
		-- The shader follows the same warmup, failure and backup transmitter as the EFIS.
        local active = power and mode >= 1 and mode <= 4 and xmt_work == 1
        set(scan_active, bool2int(active))
        if not active then
            sweep, sweep_velocity, sweep_phase = 0, 0, 0
        elseif mode < 4 then
            advanceSweep(passed, mode_sw_last == 4)
        end
		wx_tilt = 0
		if mode == 1 then
			wx_tilt = -40 --groundTilt()
		elseif mode == 2 or mode == 3 then
			wx_tilt = get(rls_nakl)
		elseif mode == 4 then
			wx_tilt = -40
		end
		if mode==0 or not power then -- stby
			--set(wxr_mode,0)
			wx_mode=0
			wx_gain=0
			wx_speed=0.01
		elseif mode==1 then -- ground
			wx_az=0
			wx_speed=2/3
			wx_mode=4*xmt_work
			wx_sect=104
			brg=sweep
			-- Keep manual gain outside X-Plane's 0.95-1.05 auto detent.
			local manual = 0.30 + 1.15 * grozaTuning()
			wx_gain = manual < 0.90 and manual or manual + 0.16
		elseif mode == 2 or mode == 3 then
			-- Compare the same WX echoes. The shader blanks cores in contour mode.
			wx_az=0
			wx_mode=2*xmt_work
			wx_gain=0.9
			wx_speed=2/3
			brg=sweep
			wx_sect=104
		elseif mode==4 then  --drift
			if MASTER then
				if get(grz_left)>0 and brg>-110 and brg_set==0 then
					brg=brg-passed*(get(rls_contr)*65+5)
					wx_sect=5
					brg_set=1
				elseif get(grz_right)>0 and brg<110 and brg_set==0 then
					brg=brg+passed*(get(rls_contr)*65+5)
					wx_sect=5
					brg_set=1
				else
					brg_set=0
				end
			else
				brg = get(groz_brg)
			end
			--set(beam_angle,brg)
			wx_mode=4*xmt_work
			wx_gain=0.75			
			local beam_az=brg
			if drift_fade_tmr<1 then
				drift_fade_tmr=drift_fade_tmr+passed/4
				wx_speed=0.01
			else
				drift_fade_tmr=2
				wx_az=beam_az
				wx_sect=1
				wx_speed=30
			end
		end
		if mode ~= 4 then drift_fade_tmr = 0 end
		mode_sw_last = mode

        -- lamp
        if power then 
            set(rls_ready, bool2int(mode == 0)) 
            set(rls_weather, bool2int(mode > 0))
        else 
            set(rls_ready, 0) 
            set(rls_weather, 0)
        end
			-------- Set Datarefs----------
		if MASTER then	
			set(sec_width,wx_sect)
			set(sec_az,wx_az)
			set(elev,wx_tilt)
			set(gain,wx_gain)
			set(wxr_mode,wx_mode)
			set(sweep_spd,wx_speed)
			set(groz_brg,brg)
		end
		-- Antenna stab
		if get(stab_sw) > 0 and get(pkp)>0 and get(pkp_fail)==0 then
			set(stab,1)
		else
			set(stab,0)
		end

        if active and mode == 4 then
            sweep, sweep_velocity = brg, 0
            -- Keep the uncapped rate for the visibility of the beat. The
            -- phase still follows the original 12 Hz limit.
            local raw_hz = driftRate(brg)
            set(drift_rate, raw_hz)
            local hz = math.min(12, raw_hz)
            set(drift_phase, (get(drift_phase) + hz * passed) % 1)
        else
            set(drift_phase, 0)
            set(drift_rate, 0)
        end
        set(antenna_azimuth, sweep)
        set(antenna_velocity, sweep_velocity)
        set(EFIS_weather_alpha, 1)


        set(radar_cc, bool2int(power_el)*power_switch )
        updateSpill(active, mode == 4, sweep, passed)
	else
        updateSpill(false, false, 0, 0)
		sweep, sweep_velocity, sweep_phase = 0, 0, 0
		set(drift_phase, 0)
		set(drift_rate, 0)
		set(scan_active, 0)
		set(antenna_azimuth, 0)
		set(antenna_velocity, 0)
	end
	local groza_ret = 1 - get(rls_extended)
	set(rls_retracted,groza_ret)

end
