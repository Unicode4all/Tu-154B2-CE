-- Groza and Kontur share X-Plane's EFIS. Only the current controller writes it.

-- Bypass power and warmup requirements for development or debug.
groza_test_power = false

-- Simulated receiver passband. The pilot WXR exposes gain but no RF tuning.
local frequency = globalPropertyf("tu154b2/custom/switchers/console/rls_freq")
function grozaTuning()
    local offset = math.min(1, math.abs(2 * get(frequency) - 1))
    return (1 - offset * offset) ^ 2
end

local prefix = "tu154b2/custom/systems/radar/"
antenna_azimuth = createGlobalPropertyf(prefix .. "antenna_azimuth", 0)
antenna_elevation = createGlobalPropertyf(prefix .. "antenna_elevation", 0)
antenna_speed_dps = createGlobalPropertyf(prefix .. "antenna_speed_dps", 0)
antenna_velocity = createGlobalPropertyf(prefix .. "antenna_velocity", 0)
scan_active = createGlobalPropertyi(prefix .. "scan_active", 0)
drift_phase = createProperty(0)
drift_rate = createProperty(0)
-- Local GPU texture handle shared by the two avionics devices. Zero until
-- the screen has rendered a light map for the current scan.
glass_light_map = createProperty(0)
hood_left = createProperty(0)
hood_right = createProperty(0)
scope_brightness = globalPropertyf("tu154b2/custom/switchers/console/rls_brt")

-- Optical inputs are local to the viewer. Never synchronize them or bake
-- them into the sweep history. X-Plane handles physical glass parallax.
local head_x = globalPropertyf("sim/graphics/view/pilots_head_x")
local head_y = globalPropertyf("sim/graphics/view/pilots_head_y")
local head_z = globalPropertyf("sim/graphics/view/pilots_head_z")
local extension = globalPropertyf("sim/custom/b2/groza_ext")
local rotation = globalPropertyf("sim/custom/b2/groza_rot")
local visor_removed = globalPropertyf("sim/custom/b2/groza_visor_removed")
function grozaGlassPose(optics)
    -- Mirror the OBJ8 keyed rotation, including travel between detents.
    local key = get(rotation)
    local angle = math.rad(14 * (key <= 1 and key or 3 - 2 * key))
    -- Origin on the aircraft centreline at the stowed glass Y/Z. The
    -- attachment offset relative to the reference CG is (0,5.7,-5.12) ft.
    optics[1], optics[2], optics[3] = get(head_x), get(head_y) - 0.168585, get(head_z) + 23.147993
    optics[7], optics[8], optics[9] = math.sin(angle), math.cos(angle), get(extension)
    optics[10] = get(visor_removed)
end

-- Preserve existing phosphor decay profiles. The first point is full brightness.
local function decayLevels()
    local levels = { 0 }
    local f = io.open(sasl.getAircraftPath() .. "/groza_decay.txt", "r")
    if f then
        for i = 2, 7 do
            local value = f:read("*n")
            if not value or not (value >= -10 and value <= levels[i - 1]) then break end
            levels[i] = value
        end
        f:close()
        if #levels == 7 then return levels end
    end
    for i = 1, 6 do levels[i + 1] = -i * math.log(10) / math.log(2) / 3 end
    return levels
end
groza_decay_levels = decayLevels()

-- Dim the emitted light after texture sampling. Scaling the RGB texture
-- first collapses faint returns to a handful of codes at night.
-- The scope knob sets the peak independently of ambient light.
local function displayBrightness(rheostat, _ambient, bus)
    local level = get(scope_brightness)
    if not groza_test_power then
        level = level * rheostat * math.max(0, math.min(1, bus))
    end
    return math.max(0, math.min(1, level))
end

-- In daylight the device also carries passive reflections and hood shadow.
-- At night keep dimming after sampling to preserve faint phosphor levels.
local sun_pitch = globalPropertyf("sim/graphics/scenery/sun_pitch_degrees")
local sky_light = globalPropertyf("sim/graphics/misc/outside_light_level_g")
screen_drive = createProperty(1)
screen_overdrive = createProperty(0)
function grozaDaylight()
    return math.max(0, math.min(1, (get(sun_pitch) + 6) / 14))
         * math.max(0, math.min(1, get(sky_light)))
end

local function screenBrightness(rheostat, ambient, bus)
    local level = displayBrightness(rheostat, ambient, bus)
    local day = grozaDaylight() > 0
    -- Reserve the extra 2400 of the screen's 3200 nits for high drive.
    -- Keep the original 800-nit response through 60%.
    local t = math.max(0, (level - 0.6) / 0.4)
    local boost = t * t * (3 - 2 * t)
    set(screen_overdrive, boost)
    set(screen_drive, day and level or 1)
    return (day and 1 or level) * (0.25 + 0.75 * boost)
end

-- Keep reflected light independent of the tube power and dimmer.
reticle_drive = createProperty(0)
local function glassBrightness(rheostat, ambient, bus)
    set(reticle_drive, displayBrightness(rheostat, ambient, bus))
    return 1
end

components = {
	return_intensity {},
	radar_kontur {},
	radar_test {
		position = {1034, 1270, 666, 513},
	},
}

-- The animated screen in Groza_Screen.obj samples this device directly.
-- SASL updates the device components separately after the panel components.
local radar_device = avionicsDevice {
    name = "Groza Weather Radar",
    id = "WEATHER_RADAR",
    size = { 2048, 2048 },
    drawOnDemand = false,
    screenClear = true,
    brightnessCallback = screenBrightness,
    components = {
        radar_groza {},
        antenna_logic {},
        radar_screen { position = { 0, 0, 2048, 2048 } },
    },
}

if radar_device then
    logInfo("Groza WEATHER_RADAR avionics device registered")
    local reticle = avionicsDevice {
        name = "Groza Reticle",
        id = "GROZA_RETICLE",
        size = { 2048, 2048 },
        screenClear = true,
        drawOnDemand = false,
        brightnessCallback = glassBrightness,
        components = {
            radar_reticle { position = { 0, 0, 2048, 2048 } },
        },
    }
    if not reticle then logWarning("Groza reticle illumination unavailable") end
else
    logError("Failed to register Groza WEATHER_RADAR avionics device")
end
