-- Copy the lit panel once, after X-Plane and the other panel components.
-- The RGB device has its own output so it cannot feed back into the capture.
size = {4096, 4096}
local gl = sasl.gl
local view = "sim/graphics/view/"
local headX = globalPropertyf(view .. "pilots_head_x")
local headY = globalPropertyf(view .. "pilots_head_y")
local headZ = globalPropertyf(view .. "pilots_head_z")
local width = globalPropertyi(view .. "window_width")
local fov = globalPropertyf(view .. "field_of_view_deg")
local external = globalPropertyi(view .. "view_is_external")
local kontur = globalPropertyf("tu154b2/custom/b2/kontur_on")
local gns = globalPropertyi("tu154b2/custom/anim/show_gns")
local console = globalPropertyi("sim/custom/b2/kontur_pa_off")

-- Pixel bounds on the 4096x3096 panel, atlas origin in LCD_rgb.obj,
-- centre relative to nominal CG (windows shut), metres per panel pixel.
local function screen(x,y,w,h, u,v, cx,cy,cz, pitch, installed, powered)
    return {x=x, y=y, w=w, h=h, origin={u,v}, cx=cx, cy=cy, cz=cz,
            pitch=pitch, installed=installed, powered=powered, strength=0}
end

-- timer_start stays positive throughout EFB boot and desktop operation.
lcdScreens = {
    screen(2071,1660,487,379, 0,1464, -0.020,0.129,-23.176, 0.114/486,
           kontur, globalPropertyi("sim/custom/kontur/left_power")),
    screen(2570,1660,488,379, 1472,1464, 0.219,0.129,-23.176, 0.114/486,
           kontur, globalPropertyi("sim/custom/kontur/right_power")),
    screen(1512,29,494,406, 0,1848, 0.274,0.013,-23.147, 0.087/493, gns, console),
    screen(2051,0,1022,730, 0,0, -0.824,0.266,-22.884, 0.193/1021,
           globalPropertyi("sim/custom/t154_efb/enabled"), globalPropertyf("sim/custom/t154_efb/timer_start")),
    screen(3072,0,1022,730, 0,732, 0.810,0.266,-22.931, 0.193/1021,
           globalPropertyi("sim/custom/t154_efb2/enabled"), globalPropertyf("sim/custom/t154_efb2/timer_start"))
}

-- Gate both OBJ layers per screen. An idle device alone leaves the tiled
-- mask in the scene where its fine vertical lines can alias into wide bands.
for i, name in ipairs({"kontur_l", "kontur_r", "gns", "efb_l", "efb_r"}) do
    local s = lcdScreens[i]
    s.visible = createGlobalPropertyi("tu154b2/custom/lcd/close_" .. name, 0)
    s.pixels = 0
end

local device = avionicsDevice {
    name = "Tu154 LCD subpixels", id = "T154_LCD_RGB", size = {3072,2272},
    screenClear = true, drawOnDemand = true,
    brightnessCallback = function() return 1 end,
    components = {lcd_rgb_device {position = {0,0,3072,2272}}}
}
if not device then logWarning("LCD RGB device unavailable, retaining neutral grid") end

local function smooth(t)
    t = math.max(0, math.min(1, t))
    return t*t*(3-2*t)
end

function update()
    local x, y, z = get(headX), get(headY), get(headZ)
    local zoom = select(7, sasl.getCamera()) or 1
    local focal = get(width) * zoom / (2 * math.tan(math.rad(math.max(1,get(fov))) / 2))
    local inside = get(external) == 0
    for _, s in ipairs(lcdScreens) do
        local pixels = 0
        if inside and get(s.installed) ~= 0 and get(s.powered) ~= 0 then
            local distance = math.sqrt((x-s.cx)^2 + (y-s.cy)^2 + (z-s.cz)^2)
            pixels = focal * s.pitch / math.max(distance, 0.01)
        end
        -- The neutral grid fades in from a clear one-sample mip. Keep
        -- the RGB capture separate until individual stripes resolve.
        local threshold = s.pixels > 0 and 1.05 or 1.2
        local nextPitch = pixels > threshold and pixels or 0
        if (nextPitch > 0) ~= (s.pixels > 0) then
            set(s.visible, nextPitch > 0 and 1 or 0)
        end
        s.pixels = nextPitch
    end
end

local wasActive = false
function draw()
    if not device or not gl.isPanelAfterStage() or not gl.isLitStage() then return end
    local active = false
    for _, s in ipairs(lcdScreens) do
        s.strength = 0
        local pixels = s.pixels
        if pixels > 4 then
            s.texture = s.texture or gl.createTexture(s.w, s.h)
            if s.texture and s.texture > 0 then
                gl.getTargetTextureData(s.texture, s.x, s.y, s.w, s.h)
                s.strength = 0.26 * smooth((pixels - 4) / 4)
                           + 0.72 * smooth((pixels - 10) / 32)
                active = true
            end
        end
    end
    -- Clear the atlas once on zoom-out, then leave it idle.
    if active or wasActive then device:needRedraw() end
    wasActive = active
end
