-- Only the T154_LCD_RGB device draws this component.
size = {3072, 2272}
local gl = sasl.gl
local shader = gl.createShaderProgram()
gl.loadShader(shader, "lcd_subpixels.vert", SHADER_TYPE_VERTEX)
gl.loadShader(shader, "lcd_subpixels.frag", SHADER_TYPE_FRAGMENT)
gl.linkShaderProgram(shader)
local white = {1, 1, 1, 1}

function draw()
    gl.useShaderProgram(shader)
    gl.setBlendFunction(1, 0)
    for _, s in ipairs(lcdScreens) do
        if s.strength > 0 then
            gl.setShaderUniform(shader, "panel", TYPE_SAMPLER, s.texture, 0)
            gl.setShaderUniform(shader, "origin", TYPE_FLOAT_ARRAY, s.origin)
            gl.setShaderUniform(shader, "strength", TYPE_FLOAT, s.strength)
            gl.drawRectangle(s.origin[1], s.origin[2], 3*s.w, s.h, white)
        end
    end
    gl.resetBlending()
    gl.stopShaderProgram(shader)
end
