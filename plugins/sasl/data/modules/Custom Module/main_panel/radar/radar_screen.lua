-- Render only inside the WEATHER_RADAR avionics device.
local gl = sasl.gl
local frame_time = globalPropertyf("tu154b2/custom/time/frame_time")
local radar_range = globalPropertyi("tu154b2/custom/switchers/console/rls_distance")
local radar_mode = globalPropertyi("tu154b2/custom/switchers/console/rls_mode")
local radar_symbol_brightness = globalPropertyf("tu154b2/custom/switchers/console/rls_signs")
local radar_contrast = globalPropertyf("tu154b2/custom/switchers/console/rls_contr")
local instrument_brightness = globalPropertyfa(
    "sim/cockpit2/electrical/instrument_brightness_ratio"
)

local panel_brightness_manual = globalPropertyfa(
    "sim/cockpit2/electrical/panel_brightness_ratio_manual"
)

local overhead_flood = globalPropertyf(
    "tu154b2/custom/lights/ovhd_back_panel_flood_set"
)
local function program(fragment)
    local id = gl.createShaderProgram()
    gl.loadShader(id, "groza_radar.vert", SHADER_TYPE_VERTEX)
    gl.loadShader(id, fragment, SHADER_TYPE_FRAGMENT)
    gl.linkShaderProgram(id)
    return id
end

local radar_shader = program("groza_radar.frag")
local sweep_shader = program("groza_sweep.frag")
local bloom_shader = program("groza_bloom.frag")
local persistence_shader = program("groza_persistence.frag")
local emission_shader = program("groza_emission.frag")
local hood_shader = program("groza_hood.frag")
local visor_removed = globalPropertyf("sim/custom/b2/groza_visor_removed")
local hood_map = gl.createRenderTarget(1024, 256)
local light_shader = program("groza_glass_light.frag")

-- The output is scaled 2:1 on the avionics device.
local width, height = 1024, 752
local function target()
    return gl.createRenderTarget(width, height)
end

local returns, beam, blur = target(), target(), target()
-- Resolve at device resolution for a 1:1 copy onto the screen.
local composite = gl.createRenderTarget(width * 2, height * 2)
local previous, current, emission = target(), target(), target()
local light_rows = gl.createRenderTarget(width / 4, height / 2)
local light_map = gl.createRenderTarget(width / 4, height / 4)
local wxr_returns
local elapsed = 0
local last_angle, last_mode
local last_draw = 0
local reset_history = true
local white = { 1, 1, 1, 1 }

-- Indices match the panel's rls_distance detents and the EFIS range steps.
local range_arcs = {
    [2] = { 1/3, 2/3, 1, 0, 0 },
    [3] = { 0.2, 0.4, 0.6, 0.8, 1 },
    [4] = { 0.2, 0.4, 0.6, 0.8, 1 },
    [5] = { 0.2, 0.4, 0.6, 0.8, 1 },
    [6] = { 142/270, 179/270, 215/270, 251/270, 0 }
}

function onModuleInit()
    if gl.importXPTexture and AIRCRAFT_WXR_PILOT_TEX then
        local ok, texture = pcall(gl.importXPTexture, AIRCRAFT_WXR_PILOT_TEX)
        if ok and type(texture) == "number" and texture > 0 then
            wxr_returns = texture
        end
    end
    if not wxr_returns then
        logWarning("Groza WXR texture unavailable, no echoes, only sweep noise, range marks and manual drift")
    end
end

function update()
    if get(scan_active) == 0 then
        reset_history = true
        set(glass_light_map, 0)
        return
    end
    elapsed = elapsed + math.max(0, get(frame_time))
end

local function quad()
    gl.drawRectangle(0, 0, width, height, white)
end

local function renderRadarReturns(range, mode)
    gl.setRenderTarget(returns, true)
    if wxr_returns then
        gl.useShaderProgram(radar_shader)
        gl.setShaderUniform(radar_shader, "u_returns", TYPE_SAMPLER, wxr_returns, 0)
        gl.setShaderUniform(radar_shader, "u_beam", TYPE_SAMPLER, beam, 1)
        gl.setShaderUniform(radar_shader, "u_ground", TYPE_INT, mode == 1 and 1 or 0)
        if mode == 1 then
            gl.setShaderUniform(radar_shader, "u_tuning", TYPE_FLOAT, grozaTuning())
            gl.setShaderUniform(radar_shader, "u_groundContrast", TYPE_FLOAT, get(radar_contrast))
        end
        gl.setShaderUniform(radar_shader, "u_drift", TYPE_INT, mode == 4 and 1 or 0)
        gl.setShaderUniform(radar_shader, "u_weather", TYPE_INT, (mode == 2 or mode == 3) and 1 or 0)
        gl.setShaderUniform(radar_shader, "u_contourMode", TYPE_INT, mode == 3 and 1 or 0)
        gl.setShaderUniform(radar_shader, "u_innerRadius", TYPE_FLOAT, range == 6 and 140/270 or 0)
        quad()
        gl.stopShaderProgram(radar_shader)
    end
    gl.restoreRenderTarget()
end

-- Beam and history pack data in alpha. Write all four channels verbatim,
-- including the range marks and old phosphor where the live echo is zero.
local function dataQuad()
    gl.setBlendFunction(1, 0)
    quad()
    gl.resetBlending()
end

-- RGBA: dots and noise or drift line, deposits, swept exposure, live echo footprint.
local function renderSweepBeam(angle, from_angle, range, drift)
    gl.setRenderTarget(beam, true)
    gl.useShaderProgram(sweep_shader)
    gl.setShaderUniform(sweep_shader, "time", TYPE_FLOAT, elapsed)
    gl.setShaderUniform(sweep_shader, "u_drift", TYPE_INT, drift and 1 or 0)
    if drift then
        gl.setShaderUniform(sweep_shader, "u_driftPhase", TYPE_FLOAT, get(drift_phase))
        gl.setShaderUniform(sweep_shader, "u_driftRate", TYPE_FLOAT, get(drift_rate))
        gl.setShaderUniform(sweep_shader, "u_driftBrightness", TYPE_FLOAT, get(scope_brightness))
    end
    gl.setShaderUniform(sweep_shader, "sym_brt", TYPE_FLOAT, drift and 0 or get(radar_symbol_brightness))
    gl.setShaderUniform(sweep_shader, "arcs", TYPE_FLOAT_ARRAY, range_arcs[range])
    gl.setShaderUniform(sweep_shader, "u_sweepAngleDeg", TYPE_FLOAT, angle)
    gl.setShaderUniform(sweep_shader, "u_velocityDegPerSec", TYPE_FLOAT, get(antenna_velocity))
    gl.setShaderUniform(sweep_shader, "u_previousAngleDeg", TYPE_FLOAT, from_angle)
    dataQuad()
    gl.stopShaderProgram(sweep_shader)
    gl.restoreRenderTarget()
end

local heading = globalPropertyf("sim/flightmodel/position/psi")
local pitch = globalPropertyf("sim/flightmodel/position/theta")
local roll = globalPropertyf("sim/flightmodel/position/phi")
local sun_heading = globalPropertyf("sim/graphics/scenery/sun_heading_degrees")
local sun_pitch = globalPropertyf("sim/graphics/scenery/sun_pitch_degrees")
local cloud_cover = globalPropertyfa("sim/weather/aircraft/cloud_coverage_percent")
local cloud_tops = globalPropertyfa("sim/weather/aircraft/cloud_tops_msl_m")
local altitude = globalPropertyd("sim/flightmodel/position/elevation")
local optics = {}
local function saturate(x)
    return math.max(0, math.min(1, x))
end

-- cockpit lighting also counts for hood's shadowing effect
local function cockpitLightLevel()
    local inst31 = get(instrument_brightness, 32)
    local inst20 = get(instrument_brightness, 21)
    local inst24 = get(instrument_brightness, 25)
    local panel = get(panel_brightness_manual, 3)
    local flood = get(overhead_flood)

    return 1.0 -
        (1.0 - inst31) *
        (1.0 - inst20) *
        (1.0 - inst24) *
        (1.0 - panel) *
        (1.0 - flood)
end

local function setOptics()
    local rad, sin, cos = math.rad, math.sin, math.cos
    local elevation = get(sun_pitch)
    local daylight = grozaDaylight()

    gl.setShaderUniform(
        bloom_shader, "u_daylight", TYPE_FLOAT, daylight
    )

    gl.setShaderUniform(
        bloom_shader, "u_cockpit_light",
        TYPE_FLOAT, cockpitLightLevel()
    )


    -- World sun to aircraft coordinates (+X right, +Y up, +Z aft).
    local az, el = rad(get(sun_heading) - get(heading)), rad(elevation)
    local x, y, z = sin(az) * cos(el), sin(el), -cos(az) * cos(el)
    local p, r = rad(get(pitch)), rad(get(roll))
    y, z = y * cos(p) + z * sin(p), z * cos(p) - y * sin(p)
    x, y = x * cos(r) - y * sin(r), x * sin(r) + y * cos(r)
    local sun = saturate(elevation / 5)
    local msl = get(altitude)
    for i = 1, 3 do
        sun = sun * (1 - saturate(get(cloud_cover, i)) * saturate((get(cloud_tops, i) - msl) / 200))
    end

    grozaGlassPose(optics)
    optics[4], optics[5], optics[6], optics[11] = x, y, z, sun
    gl.setShaderUniform(bloom_shader, "u_optics", TYPE_FLOAT_ARRAY, optics)
end

-- Blur the beam and the stored returns together, retaining the sharp source
-- for the final pass. This keeps small returns readable inside the halo.
local function bloomPass(src, dst, vertical, opacity, mode)
    gl.setRenderTarget(dst, true)
    gl.useShaderProgram(bloom_shader)
    gl.setShaderUniform(bloom_shader, "render_target", TYPE_SAMPLER, src, 0)
    gl.setShaderUniform(bloom_shader, "u_core", TYPE_SAMPLER, emission, 1)
    gl.setShaderUniform(bloom_shader, "u_vertical", TYPE_INT, vertical and 1 or 0)
    local scanTrail = mode ~= 4
    gl.setShaderUniform(bloom_shader, "u_scanTrail", TYPE_INT, scanTrail and 1 or 0)
    if vertical then
        gl.setShaderUniform(bloom_shader, "u_liveAngle", TYPE_FLOAT, get(antenna_azimuth))
        setOptics()
        gl.setShaderUniform(bloom_shader, "u_drive", TYPE_FLOAT, get(screen_drive))
        gl.setShaderUniform(bloom_shader, "u_overdrive", TYPE_FLOAT, get(screen_overdrive))
        gl.setShaderUniform(bloom_shader, "u_opacity", TYPE_FLOAT, opacity)
    end
    -- The vertex shader maps this logical quad to the full target.
    -- Copy premultiplied RGBA without multiplying the glow by alpha again.
    if vertical then gl.setBlendFunction(1, 0) end
    quad()
    if vertical then gl.resetBlending() end
    gl.stopShaderProgram(bloom_shader)
    gl.restoreRenderTarget()
end

-- Spread CRT emission across the glass before daylight and backing shading.
-- The reticle can sample the last completed map in either device draw order.
local function lightPass(src, dst, vertical)
    gl.setRenderTarget(dst, true)
    gl.useShaderProgram(light_shader)
    gl.setShaderUniform(light_shader, "u_source", TYPE_SAMPLER, src, 0)
    gl.setShaderUniform(light_shader, "u_vertical", TYPE_INT, vertical and 1 or 0)
    quad()
    gl.stopShaderProgram(light_shader)
    gl.restoreRenderTarget()
end

local function applyPersistence(angle, from_angle)
    gl.setRenderTarget(current, true)
    gl.useShaderProgram(persistence_shader)
    gl.setShaderUniform(persistence_shader, "render_target", TYPE_SAMPLER, returns, 0)
    gl.setShaderUniform(persistence_shader, "u_prev", TYPE_SAMPLER, previous, 1)
    gl.setShaderUniform(persistence_shader, "u_beam", TYPE_SAMPLER, beam, 2)
    -- Quantize once so a hit at a half-tick cannot wrap on the next draw.
    local now = math.floor(elapsed * 256 + 0.5)
    local ticks = now - math.floor(last_draw * 256 + 0.5)
    gl.setShaderUniform(persistence_shader, "u_clock", TYPE_FLOAT, (now % 4096) / 256)
    gl.setShaderUniform(persistence_shader, "u_dt", TYPE_FLOAT, reset_history and -1 or ticks / 256)
    gl.setShaderUniform(persistence_shader, "u_angle", TYPE_FLOAT, angle)
    gl.setShaderUniform(persistence_shader, "u_from", TYPE_FLOAT, from_angle)
    gl.setShaderUniform(persistence_shader, "u_logLevel", TYPE_FLOAT_ARRAY, groza_decay_levels)
    last_draw = elapsed
    dataQuad()
    gl.stopShaderProgram(persistence_shader)
    gl.restoreRenderTarget()
    previous, current = current, previous
    reset_history = false
end

local function scan()
    local angle = get(antenna_azimuth)
    local range = math.max(2, math.min(6, get(radar_range)))
    local mode = get(radar_mode)
    -- Range and mode changes affect new excitation only. Switching to or
    -- from manual steering can jump the beam without sweeping the gap.
    local steering_changed = (mode == 4) ~= (last_mode == 4)
    local from_angle = (reset_history or steering_changed) and angle or last_angle
    renderSweepBeam(angle, from_angle, range, mode == 4)
    renderRadarReturns(range, mode)
    last_angle, last_mode = angle, mode
    applyPersistence(angle, from_angle)
    return mode
end

local function renderEmission(mode)
    gl.setRenderTarget(emission, true)
    gl.useShaderProgram(emission_shader)
    gl.setShaderUniform(emission_shader, "render_target", TYPE_SAMPLER, returns, 0)
    gl.setShaderUniform(emission_shader, "u_isolate", TYPE_INT, 0)
    gl.setShaderUniform(emission_shader, "u_history", TYPE_SAMPLER, previous, 1)
    gl.setShaderUniform(emission_shader, "u_beam", TYPE_SAMPLER, beam, 2)
    dataQuad()
    gl.stopShaderProgram(emission_shader)
    gl.restoreRenderTarget()
    lightPass(emission, light_rows, false)
    lightPass(light_rows, light_map, true)
    set(glass_light_map, light_map)
    bloomPass(emission, blur, false, nil, mode)
end

-- Reserve device rows 1552..2015 for the inner lining in Groza_Screen.
-- Use the same logical quad as the other offscreen shader passes.
local function renderHood(mode, opacity)
    gl.setRenderTarget(hood_map, true)
    gl.setBlendFunction(1, 0)
    gl.useShaderProgram(hood_shader)
    gl.setShaderUniform(hood_shader, "u_emission", TYPE_SAMPLER, emission, 0)
    gl.setShaderUniform(hood_shader, "u_angle", TYPE_FLOAT, last_angle)
    gl.setShaderUniform(hood_shader, "u_spot", TYPE_FLOAT, opacity * (mode == 4 and 0.2 or 1))
    gl.setShaderUniform(hood_shader, "u_left", TYPE_FLOAT, get(hood_left))
    gl.setShaderUniform(hood_shader, "u_right", TYPE_FLOAT, get(hood_right))
    quad()
    gl.stopShaderProgram(hood_shader)
    gl.resetBlending()
    gl.restoreRenderTarget()
end

function draw()
    local mode = 0
    local opacity = 0
    if get(scan_active) ~= 0 then
        mode = scan()
        opacity = saturate(get(scope_brightness))
    end
    if opacity > 0 then
        renderEmission(mode)
    else
        set(glass_light_map, 0)
        if grozaDaylight() == 0 and cockpitLightLevel() == 0 then
            return
        end
        -- The passive shader path never samples the previous scan.
    end
    bloomPass(blur, composite, true, opacity, mode)

    local fitted = opacity > 0 and get(visor_removed) == 0
    if fitted then renderHood(mode, opacity) end

    -- Groza_Screen UVs include 16 pixels below the sweep for the curved lower edge.
    -- Keep both axes at the same scale so the range rings stay circular.
    -- The device is cleared each frame. Preserve the composite's alpha.
    gl.setBlendFunction(1, 0)
    if fitted then gl.drawTexture(hood_map, 0, 1552, 2048, 464, white) end
    gl.drawTexture(composite, 0, 16, 2048, 1504, white)
    gl.resetBlending()
end
