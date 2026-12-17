-- gui_label.lua: Text label widget for the Tu-154 GUI framework
-- Displays static text with theme-aware colors and font sizes

defineProperty("text", "")
defineProperty("size", "normal")        -- "small", "normal", "medium", "large", "title" or number
defineProperty("color", nil)            -- Override color (table) or nil to use theme
defineProperty("colorKey", nil)         -- Theme color key: "text", "label", "value", "success", etc.
defineProperty("align", TEXT_ALIGN_LEFT) -- TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER, TEXT_ALIGN_RIGHT
defineProperty("visible", true)         -- Boolean or function returning boolean
defineProperty("autoFit", true)         -- Shrink localized text to available width
defineProperty("minSize", 8)            -- Smallest auto-fit font size
defineProperty("padding", 0)            -- Horizontal inset used for fitting/clipping

function draw()
    -- Check visibility
    local vis = get(visible)
    if type(vis) == "function" then vis = vis() end
    if not vis then return end

    local t = getTheme()
    local pos = get(position)
    local textValue = get(text)

    -- Resolve font size
    local fontSize = get(size)
    if type(fontSize) == "string" then
        fontSize = getScaledFontSize(pos[4], fontSize)
    elseif type(fontSize) ~= "number" then
        fontSize = getScaledFontSize(pos[4], "normal")
    end
    local themeMinSize = tonumber(t.fontMin) or (t.fontSizes and t.fontSizes.caption) or 13
    fontSize = math.max(themeMinSize, fontSize)

    -- Resolve color
    local textColor = get(color)
    if not textColor then
        local colorKey = get(colorKey)
        if colorKey then
            textColor = getColor(colorKey) or t.colors.text
        else
            textColor = t.colors.text
        end
    end

    -- Get font
    local font = t.fonts.default
    local pad = math.max(0, tonumber(get(padding)) or 0)
    if get(autoFit) ~= false and type(gui_fitTextSize) == "function" then
        local requestedMin = tonumber(get(minSize)) or themeMinSize
        fontSize = gui_fitTextSize(font, textValue, fontSize, pos[3] - pad * 2,
            math.max(themeMinSize, requestedMin))
    end

    -- Calculate vertical position (center text vertically in the widget)
    local textY = (pos[4] / 2) - (fontSize / 2)

    -- Calculate horizontal position based on alignment
    local textX = 0
    local alignment = get(align)
    if alignment == TEXT_ALIGN_CENTER then
        textX = pos[3] / 2
    elseif alignment == TEXT_ALIGN_RIGHT then
        textX = pos[3] - pad
    else
        textX = pad
    end

    sasl.gl.setClipArea(0, 0, pos[3], pos[4])
    sasl.gl.drawText(font, textX, textY, textValue, fontSize, false, false, alignment, textColor)
    sasl.gl.resetClipArea()
end
