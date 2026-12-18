-- editor_file_row.lua: File list row widget for file browser

defineProperty("filename", "")           -- File name to display
defineProperty("selected", false)        -- Whether this row is selected
defineProperty("onSelect", nil)          -- Callback when row is clicked
defineProperty("hover", 0)
defineProperty("color", { 0.15, 0.15, 0.2, 1 })         -- Normal background
defineProperty("selectedColor", { 0.2, 0.4, 0.6, 1 })   -- Selected background
defineProperty("hoverColor", { 0.25, 0.25, 0.35, 1 })   -- Hover background

local ICON_WIDTH = 24
local TEXT_MARGIN = 8

function draw()
    local pos = get(position)
    local fname = get(filename)
    local isSelected = get(selected)
    local isHover = get(hover) == 1

    -- Background color based on state
    local bgColor
    if isSelected then
        bgColor = get(selectedColor)
    elseif isHover then
        bgColor = get(hoverColor)
    else
        bgColor = get(color)
    end

    -- Draw background
    sasl.gl.drawRectangle(0, 0, pos[3], pos[4], bgColor)

    -- Draw file icon (simple document shape)
    local iconX = 4
    local iconY = (pos[4] - 16) / 2
    local iconColor = { 0.7, 0.7, 0.5, 1 }

    -- Document body
    sasl.gl.drawRectangle(iconX, iconY, 12, 16, iconColor)
    -- Folded corner
    sasl.gl.drawTriangle(iconX + 8, iconY + 16, iconX + 12, iconY + 16, iconX + 12, iconY + 12, { 0.5, 0.5, 0.4, 1 })

    -- Draw filename
    local textX = iconX + ICON_WIDTH
    local textColor = isSelected and { 1, 1, 1, 1 } or { 0.9, 0.9, 0.9, 1 }
    sasl.gl.drawText(avia_font, textX, (pos[4] / 2) - 5, fname, 14, false, false, TEXT_ALIGN_LEFT, textColor)

    -- Draw bottom border
    sasl.gl.drawLine(0, 0, pos[3], 0, { 0.3, 0.3, 0.4, 0.5 })
end

function onMouseMove(component, x, y, button)
    return true
end

function onMouseEnter()
    set(hover, 1)
    return true
end

function onMouseLeave()
    set(hover, 0)
    return true
end

function onMouseDown(component, x, y, button)
    if button == MB_LEFT then
        local callback = get(onSelect)
        if callback then
            callback(get(filename))
        end
        return true
    end
    return false
end

function onMouseUp(component, x, y, button)
    return true
end
