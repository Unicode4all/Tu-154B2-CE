size = {440, 210}

local source = globalPropertyi("custom/KLN90/crt_texture_id")
local importedId, texture = 0, nil
local white = {1, 1, 1, 1}

function draw()
    local id = get(source)
    if id ~= importedId then
        if texture then sasl.gl.unloadImage(texture) end
        importedId, texture = 0, nil
        if id > 0 then
            local handle = sasl.gl.importTexture(id)
            if handle and handle > 0 then
                importedId, texture = id, handle
                sasl.logInfo("KLN-90B CRT connected to popup texture")
            end
        end
    end
    sasl.gl.drawRectangle(0, 0, 440, 210, {0, 0, 0, 1})
    if texture then sasl.gl.drawTexture(texture, 4, 4, 420, 202, white) end
end
