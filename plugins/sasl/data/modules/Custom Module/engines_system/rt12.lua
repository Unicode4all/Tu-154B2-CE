rt1_stop = globalPropertyi("tu154b2/custom/SC/engine/rt_stop1")
rt1_red = globalPropertyf("tu154b2/custom/SC/engine/rt_red1")
rt2_stop = globalPropertyi("tu154b2/custom/SC/engine/rt_stop2")
rt2_red = globalPropertyf("tu154b2/custom/SC/engine/rt_red2")
rt3_stop = globalPropertyi("tu154b2/custom/SC/engine/rt_stop3")
rt3_red = globalPropertyf("tu154b2/custom/SC/engine/rt_red3")

rt1_off = globalPropertyi("sim/custom/b2/rt12_1_dis")
rt2_off = globalPropertyi("sim/custom/b2/rt12_2_dis")
rt3_off = globalPropertyi("sim/custom/b2/rt12_3_dis")

rpm1 = globalProperty("sim/flightmodel/engine/ENGN_N2_[0]") 
rpm2 = globalProperty("sim/flightmodel/engine/ENGN_N2_[1]")
rpm3 = globalProperty("sim/flightmodel/engine/ENGN_N2_[2]")

egt1 = globalPropertyf("tu154b2/custom/engines/egt_nk8_1")
egt2 = globalPropertyf("tu154b2/custom/engines/egt_nk8_2")
egt3 = globalPropertyf("tu154b2/custom/engines/egt_nk8_3")

stop1 = globalPropertyf("tu154b2/custom/controlls/fuel_cutoff_1")
stop2 = globalPropertyf("tu154b2/custom/controlls/fuel_cutoff_2")
stop3 = globalPropertyf("tu154b2/custom/controlls/fuel_cutoff_3")

bus27_volt_left = globalPropertyf("tu154b2/custom/elec/bus27_volt_left")

revers_flap_L = globalProperty("sim/flightmodel2/engines/thrust_reverser_deploy_ratio[0]") -- reverse on left engine
revers_flap_R = globalProperty("sim/flightmodel2/engines/thrust_reverser_deploy_ratio[2]") -- reverse on right engine

test1 = globalProperty("sim/custom/b2/stp_test_1")
test2 = globalProperty("sim/custom/b2/stp_test_2")
test3 = globalProperty("sim/custom/b2/stp_test_3")

gear_defl = globalProperty("sim/flightmodel2/gear/tire_vertical_deflection_mtr[1]")

alt = globalPropertyf("sim/flightmodel2/position/pressure_altitude")

-- time
frame_time = globalPropertyf("tu154b2/custom/time/frame_time") -- flight time
starter_1 = findCommand("sim/starters/engage_starter_1")  -- simulator command for starter 1
starter_2 = findCommand("sim/starters/engage_starter_2")  -- simulator command for starter 2
starter_3 = findCommand("sim/starters/engage_starter_3")  -- simulator command for starter 3

Flow_1 = globalPropertyf("tu154b2/custom/engines/FuelFlow_1") 
Flow_2 = globalPropertyf("tu154b2/custom/engines/FuelFlow_2") 
Flow_3 = globalPropertyf("tu154b2/custom/engines/FuelFlow_3") 

kpp1 = globalPropertyf("tu154b2/custom/engine/kpp1")
kpp2 = globalPropertyf("tu154b2/custom/engine/kpp2")
kpp3 = globalPropertyf("tu154b2/custom/engine/kpp3")
-- db1 = globalPropertyf("tu154b2/custom/controlls/debug1")
-- db2 = globalPropertyf("tu154b2/custom/controlls/debug2")

-- Smart Copilot
pilot = globalPropertyf("tu154b2/crew/hascontrol_1") -- Master. 0 = plugin not found, 1 = slave 2 = master





local stop_eng1=0
local stop_eng2=0
local stop_eng3=0

local red_eng1=0
local red_eng2=0
local red_eng3=0

local temp_stop = 680
local temp_red = temp_stop - 60

-- local egt_prev1=0
-- local egt_prev2=0
-- local egt_prev3=0

-- local test1_prev=0
-- local test2_prev=0
-- local test3_prev=0

function update()
	local power=get(bus27_volt_left)>20
	local ground=get(gear_defl)>0.05

	local start1=get(kpp1)>0 and ground
	local start2=get(kpp2)>0 and ground
	local start3=get(kpp3)>0 and ground

	local temp1=get(egt1)
	local temp2=get(egt2)
	local temp3=get(egt3)

	local revL=get(revers_flap_L)>0.1
	local revR=get(revers_flap_R)>0.1
	
	local FF1=get(Flow_1)
	local FF2=get(Flow_2)
	local FF3=get(Flow_3)
	
	local passed=get(frame_time)
	if power then
		if get(rt1_off)==0 then	
			if revL or start1 or get(alt)>16500 then
				--channel 1
				if (temp1>(temp_red-bool2int(start1)*110) and temp1 <(temp_stop-bool2int(start1)*110)) or get(test1)==1 then
						red_eng1=red_eng1+passed*0.015*(1-bool2int(FF1<820 or (revL and get(rpm1)<63.5)))
				elseif temp1<(temp_red - 10 - bool2int(start1)*110) and get(test1)~=1 and red_eng1>0 then
					red_eng1=red_eng1-passed*0.015*(5-4*bool2int(get(rpm1)>55))
					if red_eng1<0 then
						red_eng1=0
					end
				-- channel 2
				elseif temp1 >(temp_stop-bool2int(start1)*110) or get(test1)==-1 then
					red_eng1=0
					stop_eng1=1
					if start1 then
						commandEnd(starter_1)
					end
				end
				stop_eng1 = math.min(stop_eng1,1) -- cut fuel if warning lamp was triggered with the stop system disarmed (i.e. no reverse below 5000m)
			else	
				if temp1 >(temp_stop-bool2int(start1)*110) or get(test1)==-1 then -- warning lamp comes on, but fuel is not cut (stop system disarmed with no reverse below 5000m)
					stop_eng1=2
				end
			end
			if get(stop1)<0.1 then
				red_eng1=0
				stop_eng1=0
			end
		elseif get(rt1_off)==1 then
			red_eng1=0
			stop_eng1=0
		end

	if get(rt2_off)==0 then	
			if start2 or get(alt)>16500 then
				--channel 1
				if (temp2>(temp_red-bool2int(start2)*110) and temp2 <(temp_stop-bool2int(start2)*110)) or get(test2)==1 then
						red_eng2=red_eng2+passed*0.015*bool2int(FF2>820)
				elseif temp2<(temp_red - 10 -bool2int(start2)*110) and get(test2)~=1 and red_eng2>0 then
					red_eng2=red_eng2-passed*0.015*(5-4*bool2int(get(rpm2)>55))
					if red_eng2<0 then
						red_eng2=0
					end
				-- channel 2
				elseif temp2 >(temp_stop-bool2int(start2)*110) or get(test2)==-1 then
					red_eng2=0
					stop_eng2=1
					if start2 then
						commandEnd(starter_2)
					end
				end
				stop_eng2 = math.min(stop_eng2,1) -- cut fuel if warning lamp was triggered with the stop system disarmed (i.e. no reverse below 5000m)
			else	
				if temp2 >(temp_stop-bool2int(start2)*110) or get(test2)==-1 then -- warning lamp comes on, but fuel is not cut (stop system disarmed with no reverse below 5000m)
					stop_eng2=2
				end
			end
			if get(stop2)<0.1 then
				red_eng2=0
				stop_eng2=0
			end
		elseif get(rt2_off)==1 then
			red_eng2=0
			stop_eng2=0
		end		
		
		if get(rt3_off)==0 then	
			if revR or start3 or get(alt)>16500 then
				--channel 1
				if (temp3>(temp_red-bool2int(start3)*110) and temp3 <(temp_stop-bool2int(start3)*110)) or get(test3)==1 then
						red_eng3=red_eng3+passed*0.015*(1-bool2int(FF3<820 or (revR and get(rpm3)<63.5)))
				elseif temp3<(temp_red - 10 -bool2int(start3)*110) and get(test3)~=1 and red_eng3>0 then
					red_eng3=red_eng3-passed*0.015*(5-4*bool2int(get(rpm3)>55))
					if red_eng3<0 then
						red_eng3=0
					end
				-- channel 2
				elseif temp3 >(temp_stop-bool2int(start3)*110) or get(test3)==-1 then
					red_eng3=0
					stop_eng3=1
					if start3 then
						commandEnd(starter_3)
					end
				end
				stop_eng3 = math.min(stop_eng3,1) -- cut fuel if warning lamp was triggered with the stop system disarmed (i.e. no reverse below 5000m)
			else	
				if temp3 >(temp_stop-bool2int(start3)*110) or get(test3)==-1 then -- warning lamp comes on, but fuel is not cut (stop system disarmed with no reverse below 5000m)
					stop_eng3=2
				end
			end
			if get(stop3)<0.1 then
				red_eng3=0
				stop_eng3=0
			end
		elseif get(rt3_off)==1 then
			red_eng3=0
			stop_eng3=0
		end
		
		
	end
		
		
		
		
	-- egt_prev1=temp1
	-- egt_prev2=temp2
	-- egt_prev3=temp3
	
	-- test1_prev=get(test1)
	-- test2_prev=get(test2)
	-- test3_prev=get(test3)
		

	if get(pilot) ~= 1	 then	
		set(rt1_stop,stop_eng1)
		set(rt1_red,red_eng1)
		set(rt2_stop,stop_eng2)
		set(rt2_red,red_eng2)
		
		set(rt3_stop,stop_eng3)
		set(rt3_red,red_eng3)
	end
	

end









