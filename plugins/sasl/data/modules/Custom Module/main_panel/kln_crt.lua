size = {440, 210}
defineProperty("crtLevel", 0)

local source = globalPropertyi("custom/KLN90/crt_texture_id")
local importedId, texture = 0, nil
local white = {1, 1, 1, 1}

-- LIGHT_SPILL_CUSTOM array order is RGBA, radius, cone cosine, direction.
-- Aim back at the bezel from 32 mm in front of the curved glass.
local spill = createGlobalPropertyfa("tu154b2/custom/lights/kln_spill",
    {0.055, 1, 0.035, 0, 0.19, 0.18, 0, -0.145, -0.98943})

local ffi = require("ffi")
local clock = globalPropertyf("sim/time/total_running_time_sec")
-- Non-integer reduction avoids repeatedly sampling the same part of a glyph.
local w, h = 101, 49
local meter = sasl.gl.createRenderTarget(w, h)
local storage = sasl.gl.createTextureDataStorage(w, h)
local lastSample, mean = nil, 0
local linear = {}
for i = 0, 255 do
    local g = i / 255
    linear[i] = g <= 0.04045 and g / 12.92 or ((g + 0.055) / 1.055) ^ 2.4
end

local function updateSpill()
    local level = texture and get(crtLevel) or 0
    if level <= 0 or not storage or not meter then
        lastSample = nil
        set(spill, 0, 4)
        return
    end
    -- Read only the normalized phosphor output at 5 Hz. Power, warm-up
    -- and the rheostat still affect the light on every device draw.
    local now = get(clock)
    if not lastSample or now < lastSample or now - lastSample >= 0.2 then
        lastSample = now
        sasl.gl.setRenderTarget(meter, true)
        sasl.gl.drawTexture(texture, 0, 0, w, h, white)
        sasl.gl.restoreRenderTarget()
        local raw = sasl.gl.getRawTextureData(meter, storage)
        local sum = 0
        if raw then
            local pixels = ffi.cast("const uint8_t*", raw)
            for i = 1, w * h * 4 - 1, 4 do
                sum = sum + linear[pixels[i]]
            end
        end
        mean = sum / (w * h)
    end
    set(spill, level * math.min(0.45, 2 * mean), 4)
end

function onModuleDone()
    set(spill, 0, 4)
    if storage then sasl.gl.deleteTextureDataStorage(storage) end
    if meter then sasl.gl.destroyRenderTarget(meter) end
end

function draw()
    local id = get(source)
    if id ~= importedId then
        lastSample = nil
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
    updateSpill()
    sasl.gl.drawRectangle(0, 0, 440, 210, {0, 0, 0, 1})
    if texture then sasl.gl.drawTexture(texture, 4, 4, 420, 202, white) end
end
