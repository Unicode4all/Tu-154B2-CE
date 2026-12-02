print("Tu154B-2 v1.1.15")

--mem = globalPropertyf("sim/private/stats/lua/total_bytes_alloc_maximum") -- memory count


--[[
frame_time = globalPropertyf("tu154b2/custom/time/frame_time") -- time of frame

local counter = 0

function update()

	counter = counter + get(frame_time)
	
	if counter > 1 then
		counter = 0
		print(get(mem))
	end


end

--]]




--- optimize

optimize = globalPropertyf("sim/custom/optimize") -- 
optimize_cab = globalPropertyf("tu154b2/custom/optimize_cab") -- 
view_ext = globalPropertyf("sim/graphics/view/view_is_external") -- 
cockpit_door = globalPropertyf("tu154b2/custom/anim/cockpit_door") -- 
head_z = globalPropertyf("sim/graphics/view/pilots_head_z") -- 
total_ft = globalPropertyf("sim/time/total_flight_time_sec") -- 
walk = globalPropertyf("sim/custom/t154_camera/walk") -- 
agl = globalPropertyf("sim/flightmodel/position/y_agl")
in_cpt = globalPropertyi("tu154b2/custom/in_cockpit")
vr_outside = globalPropertyi("sim/graphics/VR/teleport_on_ground")


local head_z_loc = 0

function update()
    local ttf = get(total_ft)
    local viewext = get(view_ext)
    local cockpitdoor = bool2int(get(cockpit_door) > 0.2)
    local walking = get(walk)
    if ttf > 10 then
        if get(head_z) < -20.8 then
            head_z_loc = 0
        else
            head_z_loc = 1
        end
        if (viewext + cockpitdoor + get(vr_outside) + head_z_loc) == 0 then
			set(optimize_cab,1)
			set(in_cpt,1)
			if  get(agl) > 1000 then
				--set(optimize,1)
			else
				--set(optimize,0)
			end           
        else
			set(in_cpt,0)
            set(optimize,0)
			set(optimize_cab,0)
        end
    end
end