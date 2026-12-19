size = {477, 250}
local crtHeight = size[1] * 202 / 420

function draw()
    sasl.gl.drawRectangle(0, 0, size[1], size[2], {0, 0, 0, 1})
    drawKlnPopupCRT(0, (size[2] - crtHeight) / 2, size[1], crtHeight)
end
