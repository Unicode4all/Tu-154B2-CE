-- Emit light on the engraved glass itself, in its original texture space.
local gl = sasl.gl
local glass = sasl.getAircraftPath() .. "/objects/textures_rus/GrozaGlass_"
local scale = gl.loadImage(glass .. "Scale.png")
local relief = gl.loadImage(glass .. "NML.png")
local cabin = gl.loadImage(glass .. "Cabin.png")
local shader = gl.createShaderProgram()
gl.loadShader(shader, "groza_radar.vert", SHADER_TYPE_VERTEX)
gl.loadShader(shader, "groza_reticle.frag", SHADER_TYPE_FRAGMENT)
gl.linkShaderProgram(shader)
local white = { 1, 1, 1, 1 }

local red = globalPropertyf("sim/graphics/misc/cockpit_light_level_r")
local green = globalPropertyf("sim/graphics/misc/cockpit_light_level_g")
local blue = globalPropertyf("sim/graphics/misc/cockpit_light_level_b")
local optics = {}

function draw()
    local light = get(glass_light_map)
    if not scale or not relief then return end
    local drive = light ~= 0 and get(scan_active) ~= 0 and get(reticle_drive) or 0
    grozaGlassPose(optics)
    -- The glass uses the three sun slots for diffuse cockpit RGB.
    -- Supplement native specular only on the fine grooves and grains.
    local scatter = 0.22
    optics[4], optics[5], optics[6] = scatter * get(red), scatter * get(green), scatter * get(blue)
    local daylight = cabin and grozaDaylight() or 0
    if drive == 0 and daylight == 0 and math.max(optics[4], optics[5], optics[6]) < 0.002 then return end
    gl.useShaderProgram(shader)
    gl.setShaderUniform(shader, "u_optics", TYPE_FLOAT_ARRAY, optics)
    gl.setShaderUniform(shader, "u_daylight", TYPE_FLOAT, daylight)
    gl.setShaderUniform(shader, "u_drive", TYPE_FLOAT, drive)
    gl.setShaderUniform(shader, "u_scale", TYPE_SAMPLER, scale, 0)
    gl.setShaderUniform(shader, "u_relief", TYPE_SAMPLER, relief, 1)
    gl.setShaderUniform(shader, "u_light", TYPE_SAMPLER, light ~= 0 and light or scale, 2)
    gl.setShaderUniform(shader, "u_cabin", TYPE_SAMPLER, cabin or scale, 3)
    gl.setBlendFunction(1, 0)
    -- groza_radar.vert maps this logical quad to the full device viewport.
    gl.drawRectangle(0, 0, 1024, 752, white)
    gl.resetBlending()
    gl.stopShaderProgram(shader)
end
