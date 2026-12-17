-- gui_background.lua: Window background widget for the Tu-154 GUI framework
-- Draws a dark semi-transparent background with optional frame

defineProperty("color", nil)            -- Override background color or nil to use theme
defineProperty("alpha", 0.9)            -- Background opacity (0-1)
defineProperty("showFrame", true)       -- Whether to draw inner frame
defineProperty("frameMargin", 5)        -- Margin for inner frame
defineProperty("headerHeight", 30)      -- Reserved space at top for window decoration
defineProperty("footerHeight", 35)      -- Reserved space at bottom for status bar
defineProperty("visible", true)         -- Boolean or function returning boolean

function draw()
    -- Check visibility
    local vis = get(visible)
    if type(vis) == "function" then vis = vis() end
    if not vis then return end

    local t = getTheme()
    local pos = get(position)
    local alpha = get(alpha)
    local baseBg = getColor("base.bg") or t.colors.background
    local panelBg = getColor("base.panel") or t.colors.panel
    local linePrimary = getColor("line.primary") or t.colors.border
    local lineSubtle = getColor("line.subtle") or linePrimary

    -- Get background color
    local bgColor = get(color) or baseBg
    bgColor = { bgColor[1], bgColor[2], bgColor[3], alpha }

    -- Draw background
    sasl.gl.drawRectangle(pos[1], pos[2], pos[3], pos[4], bgColor)

    -- Draw inner frame if enabled
    if get(showFrame) then
        local margin = get(frameMargin)
        local header = get(headerHeight)
        local footer = get(footerHeight)

        local frameX = pos[1] + margin
        local frameY = pos[2] + footer
        local frameW = pos[3] - margin * 2
        local frameH = pos[4] - header - footer

        sasl.gl.drawRectangle(frameX, frameY, frameW, frameH, { panelBg[1], panelBg[2], panelBg[3], math.min(1, alpha * 0.38) })
        sasl.gl.drawFrame(frameX, frameY, frameW, frameH, linePrimary)
        sasl.gl.drawRectangle(frameX, frameY + frameH - 1, frameW, 1, lineSubtle)
    end
end
