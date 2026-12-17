-- gui_button.lua: Button widget for the Tu-154 GUI framework
-- Clickable button with hover/press states using theme colors

defineProperty("text", "Button")
defineProperty("hover", 0)
defineProperty("pressed", 0)
defineProperty("color", nil)        -- Override normal color or nil to use theme
defineProperty("textColor", nil)    -- Override text color or nil to use theme
defineProperty("fontSize", nil)     -- Override font size or nil to use theme normal
defineProperty("onMouseClick", nil) -- Click callback function
defineProperty("enabled", true)     -- Boolean or function returning boolean
defineProperty("visible", true)     -- Boolean or function returning boolean
defineProperty("autoFit", true)
defineProperty("minFontSize", 8)
defineProperty("textPadding", 16)
defineProperty("flat", false)       -- List-style: no frame, fill only when selected/hovered/pressed
defineProperty("selected", false)   -- Flat buttons: draw the selected fill (boolean or function)
defineProperty("textAlign", TEXT_ALIGN_CENTER)

function update()
    -- Nothing needed for now
end

local function buttonBlend(a, b, amount)
    if type(blendColors) == "function" then
        return blendColors(a, b, amount)
    end
    a = a or { 0, 0, 0, 1 }
    b = b or { 1, 1, 1, 1 }
    amount = math.max(0, math.min(1, amount or 0))
    return {
        a[1] + (b[1] - a[1]) * amount,
        a[2] + (b[2] - a[2]) * amount,
        a[3] + (b[3] - a[3]) * amount,
        (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * amount,
    }
end

local function withAlpha(color, alpha)
    color = color or { 1, 1, 1, 1 }
    return { color[1], color[2], color[3], alpha ~= nil and alpha or color[4] or 1 }
end

local function resolve(prop)
    local value = get(prop)
    if type(value) == "function" then
        return value()
    end
    return value
end

function draw()
    -- Check visibility
    local vis = resolve(visible)
    if not vis then return end

    local t = getTheme()
    local pos = get(position)
    local enabledValue = resolve(enabled) ~= false

    -- Get colors from theme or overrides
    local overrideColor = get(color)
    local accentColor = overrideColor or t.colors.value
    local normalColor = overrideColor and buttonBlend(t.colors.button.normal, overrideColor, 0.08) or
    t.colors.button.normal
    local hoverColor = overrideColor and buttonBlend(t.colors.button.hover, overrideColor, 0.12) or t.colors.button
    .hover
    local pressedColor = overrideColor and buttonBlend(t.colors.button.pressed, overrideColor, 0.16) or
    t.colors.button.pressed
    local borderColor = overrideColor and buttonBlend(t.colors.button.border, overrideColor, 0.28) or
    t.colors.button.border
    local txtColor = resolve(textColor) or t.colors.button.text
    if not enabledValue then
        accentColor = buttonBlend(t.colors.button.normal, accentColor, 0.12)
        normalColor = withAlpha(t.colors.button.disabled or buttonBlend(t.colors.button.normal, normalColor, 0.12), 0.82)
        hoverColor = normalColor
        pressedColor = normalColor
        borderColor = withAlpha(t.colors.button.disabledBorder or buttonBlend(t.colors.button.border, normalColor, 0.30),
            0.60)
        txtColor = withAlpha(t.colors.button.disabledText or buttonBlend(t.colors.label, txtColor, 0.22), 0.72)
    end

    -- Determine current background color based on state
    local bgColor = normalColor
    if enabledValue and get(pressed) == 1 then
        bgColor = pressedColor
    elseif enabledValue and get(hover) == 1 then
        bgColor = hoverColor
    end

    if resolve(flat) then
        local fill = nil
        if enabledValue and get(pressed) == 1 then
            fill = t.colors.button.pressed
        elseif resolve(selected) then
            fill = getColor("base.panelElevated") or t.colors.button.hover
        elseif enabledValue and get(hover) == 1 then
            fill = withAlpha(t.colors.button.hover, 0.70)
        end
        if fill then
            sasl.gl.drawRectangle(0, 0, pos[3], pos[4], fill)
        end
    -- Draw background
    elseif type(gui_drawRoundedRect) == "function" then
        gui_drawRoundedRect(0, 0, pos[3], pos[4], 3, bgColor)
    else
        sasl.gl.drawRectangle(0, 0, pos[3], pos[4], bgColor)
    end

    -- Draw border
    if resolve(flat) then
        -- no frame
    elseif type(gui_drawRoundedFrame) == "function" then
        gui_drawRoundedFrame(0, 0, pos[3], pos[4], 3, borderColor)
    else
        sasl.gl.drawFrame(0, 0, pos[3], pos[4], borderColor)
    end
    if enabledValue and not resolve(flat) and (get(hover) == 1 or get(pressed) == 1) then
        local focusColor = withAlpha(accentColor, get(pressed) == 1 and 0.88 or 0.62)
        if type(gui_drawRoundedFrame) == "function" then
            gui_drawRoundedFrame(1, 1, pos[3] - 2, pos[4] - 2, 2, focusColor)
        else
            sasl.gl.drawFrame(1, 1, pos[3] - 2, pos[4] - 2, focusColor)
        end
    end

    -- Get font and size
    local font = t.fonts.default
    local themeMinSize = tonumber(t.fontMin) or (t.fontSizes and t.fontSizes.caption) or 13
    local size = get(fontSize)
    if type(size) ~= "number" then
        size = getScaledFontSize(pos[4], "normal")
    end
    size = math.max(themeMinSize, size)
    local label = tostring(resolve(text) or "")
    if get(autoFit) ~= false and type(gui_fitTextSize) == "function" then
        local requestedMin = tonumber(get(minFontSize)) or themeMinSize
        size = gui_fitTextSize(font, label, size, pos[3] - math.max(0, tonumber(get(textPadding)) or 16),
            math.max(themeMinSize, requestedMin))
    end

    -- Draw text (centered unless textAlign says otherwise)
    local align = get(textAlign) or TEXT_ALIGN_CENTER
    local textX = pos[3] / 2
    if align == TEXT_ALIGN_LEFT then
        textX = math.max(0, tonumber(get(textPadding)) or 16) / 2
    elseif align == TEXT_ALIGN_RIGHT then
        textX = pos[3] - math.max(0, tonumber(get(textPadding)) or 16) / 2
    end
    sasl.gl.setClipArea(1, 1, math.max(1, pos[3] - 2), math.max(1, pos[4] - 2))
    sasl.gl.drawText(font, textX, (pos[4] / 2) - (size / 3), label, size, false, false, align, txtColor)
    sasl.gl.resetClipArea()
end

function onMouseMove(component, x, y, button)
    return true
end

function onMouseEnter()
    if resolve(enabled) == false then
        return false
    end
    if get(hover) == 0 then set(hover, 1) end
    return true
end

function onMouseLeave()
    if get(hover) == 1 then set(hover, 0) end
    if get(pressed) == 1 then set(pressed, 0) end
    return true
end

function onMouseDown(component, x, y, button)
    if button == MB_LEFT and resolve(enabled) ~= false then
        set(pressed, 1)
        return true
    end
    return false
end

function onMouseUp(component, x, y, button)
    if button == MB_LEFT then
        local wasPressed = get(pressed) == 1
        set(pressed, 0)
        if wasPressed and resolve(enabled) ~= false then
            local callback = get(onMouseClick)
            if callback ~= nil then
                callback()
            end
        end
        return true
    end
    return false
end
