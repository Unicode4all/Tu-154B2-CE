-- gui_panel.lua: Titled panel container widget for the Tu-154 GUI framework
-- Draws a panel with title bar in RSDN debug panel style

defineProperty("title", "")        -- Panel title text
defineProperty("color", nil)       -- Override panel color or nil to use theme
defineProperty("borderColor", nil) -- Override border color or nil to use theme
defineProperty("titleColor", nil)  -- Override title text color or nil to use theme
defineProperty("visible", true)    -- Boolean or function returning boolean
defineProperty("components", {})   -- Table of child components

function draw()
    local vis = get(visible)
    if type(vis) == "function" then vis = vis() end
    if not vis then return end

    local t = getTheme()
    local pos = get(position)
    local titleText = get(title)
    local titleHeight = t.titleBarHeight

    -- Get colors
    local panelColor = get(color) or (getColor("base.panel") or t.colors.panel)
    local brdColor = get(borderColor) or (getColor("line.primary") or t.colors.border)
    local txtColor = get(titleColor) or (getColor("textPalette.secondary") or t.colors.label)
    local headerColor = getColor("base.panelElevated") or panelColor
    local subtleColor = getColor("line.subtle") or brdColor

    -- Draw panel background
    sasl.gl.drawRectangle(0, 0, pos[3], pos[4], panelColor)

    -- Draw border
    sasl.gl.drawFrame(0, 0, pos[3], pos[4], brdColor)

    -- Draw title bar if title is provided
    if titleText and titleText ~= "" then
        -- Title bar background
        sasl.gl.drawRectangle(0, pos[4] - titleHeight, pos[3], titleHeight, headerColor)
        sasl.gl.drawRectangle(0, pos[4] - titleHeight, pos[3], 1, subtleColor)

        -- Title text
        local font = t.fonts.default
        local fontSize = getScaledFontSize(titleHeight, "title")
        local textY = pos[4] - titleHeight + (titleHeight - fontSize) / 2
        sasl.gl.drawText(font, t.padding or 8, textY, titleText, fontSize, false, false, TEXT_ALIGN_LEFT, txtColor)
    end

    sasl.gl.setClipArea(0, 0, pos[3], pos[4])
    -- Draw nested components
    drawAll(components)
    sasl.gl.resetClipArea()
end

components = get(components)
