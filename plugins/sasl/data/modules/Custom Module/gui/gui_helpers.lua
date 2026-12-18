-- gui_helpers.lua: Drawing utility functions for the Tu-154 GUI framework
-- Provides common drawing primitives used by widgets

local CIRCLE_SEGMENTS = 16

-- Draw a filled circle using triangle fan
function gui_drawFilledCircle(cx, cy, radius, color, segments)
    segments = segments or CIRCLE_SEGMENTS
    for i = 0, segments - 1 do
        local angle1 = (i / segments) * 2 * math.pi
        local angle2 = ((i + 1) / segments) * 2 * math.pi
        local x1 = cx + radius * math.cos(angle1)
        local y1 = cy + radius * math.sin(angle1)
        local x2 = cx + radius * math.cos(angle2)
        local y2 = cy + radius * math.sin(angle2)
        sasl.gl.drawTriangle(cx, cy, x1, y1, x2, y2, color)
    end
end

-- Draw a circle outline
function gui_drawCircleOutline(cx, cy, radius, color, segments)
    segments = segments or CIRCLE_SEGMENTS
    for i = 0, segments - 1 do
        local angle1 = (i / segments) * 2 * math.pi
        local angle2 = ((i + 1) / segments) * 2 * math.pi
        local x1 = cx + radius * math.cos(angle1)
        local y1 = cy + radius * math.sin(angle1)
        local x2 = cx + radius * math.cos(angle2)
        local y2 = cy + radius * math.sin(angle2)
        sasl.gl.drawLine(x1, y1, x2, y2, color)
    end
end

-- Compatibility wrapper: framework elements now use square corners.
function gui_drawPillShape(x, y, width, height, color)
    sasl.gl.drawRectangle(x, y, width, height, color)
end

-- Draw a compact framed module with a restrained header strip.
-- x, y: bottom-left corner
-- w, h: total dimensions including title bar
-- title: optional title text
function gui_drawPanel(x, y, w, h, title)
    local t = getTheme()
    local titleHeight = t.titleBarHeight
    local panelBg = getColor("base.panel") or t.colors.panel
    local headerBg = getColor("base.panelElevated") or t.colors.panel
    local linePrimary = getColor("line.primary") or t.colors.border
    local lineSubtle = getColor("line.subtle") or linePrimary
    local titleColor = getColor("textPalette.secondary") or t.colors.label

    -- Panel background
    sasl.gl.drawRectangle(x, y, w, h, panelBg)

    -- Border
    sasl.gl.drawFrame(x, y, w, h, linePrimary)

    -- Title bar
    if title and title ~= "" then
        sasl.gl.drawRectangle(x, y + h - titleHeight, w, titleHeight, headerBg)
        sasl.gl.drawRectangle(x, y + h - titleHeight, w, 1, linePrimary)
        sasl.gl.drawRectangle(x, y + h - titleHeight - 1, w, 1, lineSubtle)
        local font = t.fonts.default or sasl.gl.loadFont("avia_font")
        local fontSize = getScaledFontSize(titleHeight, "small")
        local textY = y + h - titleHeight + (titleHeight - fontSize) / 2
        sasl.gl.drawText(font, x + (t.padding or 8), textY, title, fontSize, false, false, TEXT_ALIGN_LEFT, titleColor)
    end
end

-- Draw a labeled value (two-column layout)
-- x, y: position
-- label: label text
-- value: value text or number
-- valueColor: optional override color for value
-- labelWidth: optional label column width (default 100)
function gui_drawValue(x, y, label, value, valueColor, labelWidth)
    local t = getTheme()
    labelWidth = labelWidth or 112
    valueColor = valueColor or t.colors.value
    local font = t.fonts.default

    -- Label
    sasl.gl.drawText(font, x, y, label .. ":", t.fontSizes.small, false, false, TEXT_ALIGN_LEFT,
        getColor("textPalette.muted") or t.colors.label)

    -- Value
    sasl.gl.drawText(font, x + labelWidth, y, tostring(value), t.fontSizes.data or t.fontSizes.medium, false, false, TEXT_ALIGN_LEFT,
        valueColor)
end

-- Get a status color based on value and thresholds
-- thresholds: { { max, color }, { max, color }, ... } or { low, high } for standard green/yellow/red
function gui_getStatusColor(value, thresholds)
    local t = getTheme()

    -- Simple two-threshold mode: { lowThreshold, highThreshold }
    if #thresholds == 2 and type(thresholds[1]) == "number" then
        local low = thresholds[1]
        local high = thresholds[2]
        if value < low then
            return t.colors.error
        elseif value < high then
            return t.colors.warning
        else
            return t.colors.success
        end
    end

    -- Complex threshold mode: { { max, color }, ... }
    for _, threshold in ipairs(thresholds) do
        if value < threshold[1] then
            return threshold[2]
        end
    end

    -- Default to last color or success
    if #thresholds > 0 and thresholds[#thresholds][2] then
        return thresholds[#thresholds][2]
    end
    return t.colors.success
end

-- Draw a signal strength bar
function gui_drawSignalBar(x, y, w, h, value, maxValue, label, showValue)
    local t = getTheme()
    maxValue = maxValue or 100
    local fill = math.min(1, math.max(0, value / maxValue))

    -- Determine color based on fill level
    local color
    if fill < 0.33 then
        color = t.colors.error
    elseif fill < 0.66 then
        color = t.colors.warning
    else
        color = t.colors.success
    end

    local background = getColor("base.panelInner") or t.colors.progress.background
    local border = getColor("line.primary") or t.colors.border

    -- Background
    sasl.gl.drawRectangle(x, y, w, h, background)

    -- Fill
    sasl.gl.drawRectangle(x + 1, y + 1, math.max(0, (w - 2) * fill), math.max(0, h - 2), color)

    -- Border
    sasl.gl.drawFrame(x, y, w, h, border)

    -- Label (to the left)
    if label and label ~= "" then
        local font = t.fonts.default
        local fontSize = getScaledFontSize(h, "small")
        sasl.gl.drawText(font, x - 5, y + h / 2 - (fontSize / 3), label, fontSize, false, false, TEXT_ALIGN_RIGHT,
            t.colors.label)
    end

    -- Value (to the right)
    if showValue then
        local font = t.fonts.default
        local fontSize = getScaledFontSize(h, "small")
        local valueText = string.format("%.0f", value)
        sasl.gl.drawText(font, x + w + 5, y + h / 2 - (fontSize / 3), valueText, fontSize, false, false, TEXT_ALIGN_LEFT,
            color)
    end
end

-- Compatibility wrapper: radius is ignored to keep framework elements square.
function gui_drawRoundedRect(x, y, w, h, radius, color)
    sasl.gl.drawRectangle(x, y, w, h, color)
end

-- Compatibility wrapper: radius is ignored to keep framework elements square.
function gui_drawRoundedFrame(x, y, w, h, radius, color)
    sasl.gl.drawFrame(x, y, w, h, color)
end

-- Clamp a value between min and max
function gui_clamp(value, minVal, maxVal)
    return math.max(minVal, math.min(maxVal, value))
end

-- Linear interpolation
function gui_lerp(a, b, t)
    return a + (b - a) * t
end

-- Map a value from one range to another
function gui_map(value, inMin, inMax, outMin, outMax)
    return outMin + (value - inMin) * (outMax - outMin) / (inMax - inMin)
end

-- ============================================
-- SCROLLBAR HELPERS (SHARED)
-- ============================================

-- Create a reusable scrollbar state table
function gui_scrollbar_state()
    return {
        dragging = false,
        dragStartPos = 0,
        dragStartOffset = 0,
    }
end

-- Get maximum scroll offset for content/view sizes (in same units)
function gui_scrollbar_getMaxOffset(contentSize, viewSize)
    return math.max(0, (contentSize or 0) - (viewSize or 0))
end

-- Calculate thumb size and track range
function gui_scrollbar_calc(trackLength, contentSize, viewSize, minThumb)
    local maxOffset = gui_scrollbar_getMaxOffset(contentSize, viewSize)
    if trackLength <= 0 then
        return maxOffset, 0, 0
    end
    local thumbSize = trackLength
    if contentSize and viewSize and contentSize > 0 and viewSize > 0 then
        thumbSize = math.max(minThumb or 20, trackLength * (viewSize / contentSize))
        thumbSize = math.min(trackLength, thumbSize)
    end
    local trackRange = math.max(0, trackLength - thumbSize)
    return maxOffset, thumbSize, trackRange
end

-- Calculate thumb position (relative to track start) for current offset
function gui_scrollbar_thumbPos(offset, trackLength, contentSize, viewSize, minThumb, orientation)
    local maxOffset, thumbSize, trackRange = gui_scrollbar_calc(trackLength, contentSize, viewSize, minThumb)
    if maxOffset <= 0 or trackRange <= 0 then
        if orientation == "vertical" then
            return trackRange, thumbSize, maxOffset
        end
        return 0, thumbSize, maxOffset
    end
    local ratio = gui_clamp((offset or 0) / maxOffset, 0, 1)
    local pos = ratio * trackRange
    if orientation == "vertical" then
        pos = trackRange - pos
    end
    return pos, thumbSize, maxOffset
end

-- Convert a click position on the track to a scroll offset
function gui_scrollbar_offsetForClick(clickPos, trackLength, contentSize, viewSize, orientation)
    local maxOffset = gui_scrollbar_getMaxOffset(contentSize, viewSize)
    if maxOffset <= 0 or trackLength <= 0 then
        return 0
    end
    local ratio
    if orientation == "vertical" then
        ratio = 1 - (clickPos / trackLength)
    else
        ratio = clickPos / trackLength
    end
    ratio = gui_clamp(ratio, 0, 1)
    return ratio * maxOffset
end

-- Start dragging the scrollbar thumb
function gui_scrollbar_startDrag(state, axisPos, offset)
    if not state then return end
    state.dragging = true
    state.dragStartPos = axisPos or 0
    state.dragStartOffset = offset or 0
end

-- Stop dragging the scrollbar thumb
function gui_scrollbar_stopDrag(state)
    if not state then return end
    state.dragging = false
end

-- Update drag and return new offset (or nil if not dragging)
function gui_scrollbar_dragOffset(state, axisPos, trackLength, contentSize, viewSize, minThumb, orientation)
    if not state or not state.dragging then
        return nil
    end
    local maxOffset, thumbSize, trackRange = gui_scrollbar_calc(trackLength, contentSize, viewSize, minThumb)
    if maxOffset <= 0 or trackRange <= 0 then
        return 0
    end
    local delta
    if orientation == "vertical" then
        delta = (state.dragStartPos or 0) - (axisPos or 0)
    else
        delta = (axisPos or 0) - (state.dragStartPos or 0)
    end
    local newOffset = (state.dragStartOffset or 0) + (delta / trackRange) * maxOffset
    return gui_clamp(newOffset, 0, maxOffset)
end

-- ============================================
-- ARC DRAWING HELPER
-- ============================================

-- Draw a filled arc (donut segment) using triangle strips
-- cx, cy: center; innerR, outerR: radii; startAngle, endAngle: degrees (0=right, CCW)
function gui_drawFilledArc(cx, cy, innerR, outerR, startAngle, endAngle, color, segments)
    segments = segments or 32
    local startRad = math.rad(startAngle)
    local endRad = math.rad(endAngle)
    local sweep = endRad - startRad
    for i = 0, segments - 1 do
        local a1 = startRad + (i / segments) * sweep
        local a2 = startRad + ((i + 1) / segments) * sweep
        local cos1, sin1 = math.cos(a1), math.sin(a1)
        local cos2, sin2 = math.cos(a2), math.sin(a2)
        local ix1 = cx + innerR * cos1
        local iy1 = cy + innerR * sin1
        local ox1 = cx + outerR * cos1
        local oy1 = cy + outerR * sin1
        local ix2 = cx + innerR * cos2
        local iy2 = cy + innerR * sin2
        local ox2 = cx + outerR * cos2
        local oy2 = cy + outerR * sin2
        sasl.gl.drawTriangle(ix1, iy1, ox1, oy1, ox2, oy2, color)
        sasl.gl.drawTriangle(ix1, iy1, ox2, oy2, ix2, iy2, color)
    end
end

-- ============================================
-- TOOLTIP HELPERS
-- ============================================

-- Create a new tooltip state table
function gui_tooltip_state()
    return {
        active = false,
        text = "",
        mouseX = 0,
        mouseY = 0,
    }
end

-- Show tooltip with given text
function gui_tooltip_show(state, text)
    if not state then return end
    state.active = true
    state.text = text or ""
end

-- Hide tooltip
function gui_tooltip_hide(state)
    if not state then return end
    state.active = false
end

-- Draw a tooltip popup near cursor position
-- x, y: cursor position in parent coords
-- text: tooltip text string
-- maxWidth: max popup width (default 200)
function gui_drawTooltip(x, y, text, maxWidth)
    if not text or text == "" then return end
    local t = getTheme()
    local font = t.fonts.default
    maxWidth = maxWidth or 200
    local fontSize = t.fontSizes.small
    local pad = 6
    local lineH = fontSize + 2

    -- Simple word-wrap: split text into lines
    local lines = {}
    local currentLine = ""
    for word in text:gmatch("%S+") do
        local testLine = currentLine == "" and word or (currentLine .. " " .. word)
        local testW = sasl.gl.measureText(font, testLine, fontSize, false, false)
        if testW > maxWidth - 2 * pad and currentLine ~= "" then
            lines[#lines + 1] = currentLine
            currentLine = word
        else
            currentLine = testLine
        end
    end
    if currentLine ~= "" then
        lines[#lines + 1] = currentLine
    end
    if #lines == 0 then return end

    -- Measure actual width
    local popW = 0
    for _, line in ipairs(lines) do
        local lw = sasl.gl.measureText(font, line, fontSize, false, false)
        if lw > popW then popW = lw end
    end
    popW = popW + 2 * pad
    local popH = #lines * lineH + 2 * pad

    -- Position: offset from cursor, try to stay on screen
    local popX = x + 12
    local popY = y + 8

    -- Draw background
    gui_drawRoundedRect(popX, popY, popW, popH, 4, t.colors.tooltip.background)
    gui_drawRoundedFrame(popX, popY, popW, popH, 4, t.colors.tooltip.border)

    -- Draw text lines
    for i, line in ipairs(lines) do
        local ly = popY + popH - pad - (i * lineH) + 2
        sasl.gl.drawText(font, popX + pad, ly, line, fontSize, false, false, TEXT_ALIGN_LEFT, t.colors.tooltip.text)
    end
end

-- Return the largest font size that keeps text inside maxWidth.  Widgets use
-- this before clipping so localized strings remain legible without escaping
-- their layout cell.
function gui_fitTextSize(font, text, preferredSize, maxWidth, minSize)
    text = tostring(text or "")
    preferredSize = tonumber(preferredSize) or 12
    minSize = math.min(preferredSize, tonumber(minSize) or 8)
    maxWidth = math.max(1, tonumber(maxWidth) or 1)
    if text == "" then return preferredSize end

    local measured = sasl.gl.measureText(font, text, preferredSize, false, false)
    if measured <= maxWidth or measured <= 0 then return preferredSize end
    return math.max(minSize, math.floor(preferredSize * maxWidth / measured * 10) / 10)
end

-- ============================================
-- EFB PAGE STYLE
-- ============================================
-- One open-page language for every EFB surface: content sits directly on the
-- page background and is grouped by whitespace, CAPS section titles and 1 px
-- hairlines. No boxed cards, no tinted fills, no coloured tick/rail markers.

GUI_EFB_HEADER_H = 28

-- Uppercase ASCII plus the Cyrillic UTF-8 range; string.upper() cannot handle
-- multi-byte characters and section titles/chips are CAPS.
function gui_utf8Upper(text)
    text = tostring(text or "")
    local out = {}
    local i = 1
    local n = #text
    while i <= n do
        local b = text:byte(i)
        if b >= 97 and b <= 122 then
            out[#out + 1] = string.char(b - 32)
            i = i + 1
        elseif b == 0xD0 and i < n then
            local b2 = text:byte(i + 1)
            if b2 >= 0xB0 and b2 <= 0xBF then
                out[#out + 1] = string.char(0xD0, b2 - 0x20)
            else
                out[#out + 1] = text:sub(i, i + 1)
            end
            i = i + 2
        elseif b == 0xD1 and i < n then
            local b2 = text:byte(i + 1)
            if b2 >= 0x80 and b2 <= 0x8F then
                out[#out + 1] = string.char(0xD0, b2 + 0x20)
            elseif b2 == 0x91 then
                out[#out + 1] = string.char(0xD0, 0x81)
            else
                out[#out + 1] = text:sub(i, i + 1)
            end
            i = i + 2
        elseif b >= 0xC0 then
            local len = (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or 2
            out[#out + 1] = text:sub(i, i + len - 1)
            i = i + len
        else
            out[#out + 1] = string.char(b)
            i = i + 1
        end
    end
    return table.concat(out)
end

-- Section title row across the top `h` px of a rect whose bottom-left is
-- (x, y): CAPS secondary-text title, optional muted right detail, and a
-- hairline under the row. Draws no fill or frame.
function gui_efbSectionHeader(x, y, w, h, title, right_text, header_h)
    local t = getTheme()
    local font = t.fonts.default
    header_h = header_h or GUI_EFB_HEADER_H
    local rule_y = y + h - header_h
    local title_color = getColor("textPalette.secondary") or t.colors.label
    local detail_color = getColor("textPalette.muted") or t.colors.label
    local rule_color = getColor("line.primary") or t.colors.border

    local title_size = getFontSize("small")
    local detail_size = getFontSize("caption")
    sasl.gl.drawText(font, x, rule_y + 9, gui_utf8Upper(title), title_size, false, false, TEXT_ALIGN_LEFT,
        title_color)
    if right_text and right_text ~= "" then
        sasl.gl.drawText(font, x + w, rule_y + 9, tostring(right_text), detail_size, false, false, TEXT_ALIGN_RIGHT,
            detail_color)
    end
    sasl.gl.drawRectangle(x, rule_y, w, 1, rule_color)
    return rule_y
end

-- Status annunciator: 1 px outline in the semantic color around a CAPS label
-- in the same color. No tinted fill.
function gui_efbChip(x, y, w, h, label, color, font_size)
    local t = getTheme()
    local font = t.fonts.default
    color = color or getColor("state.accent") or t.colors.value
    font_size = font_size or 10
    local text_color = blendColors(color, { 1, 1, 1, 1 }, 0.25)
    sasl.gl.drawFrame(x, y, w, h, { color[1], color[2], color[3], 0.85 })
    sasl.gl.drawText(font, x + w / 2, y + h / 2 - font_size / 3, gui_utf8Upper(label), font_size, false, false,
        TEXT_ALIGN_CENTER, text_color)
end

-- Semantic tint for a gui_button `color` (design system 8.1). "ghost" (or nil) keeps the
-- neutral theme button; "primary" is the one main action of a group (amber),
-- "secondary" a selected/info action (blue), "destructive" delete/remove (red).
function gui_efbButtonColor(kind)
    if kind == "primary" then
        return getColor("state.amber")
    elseif kind == "secondary" then
        return getColor("state.accent")
    elseif kind == "destructive" then
        return getColor("state.critical")
    end
    return nil
end

-- Secondary-tab label colour: bright when active, secondary otherwise (design 7.2).
-- Tabs are gui_button { flat = true, selected = ... } so the active one gets the flat
-- panelElevated fill and no frame or amber border.
function gui_efbTabTextColor(active)
    if active then
        return getColor("textPalette.primary")
    end
    return getColor("textPalette.secondary")
end

-- Data table chrome (design 11): inset body, header row on the same inset with a
-- line.primary rule under it, line.subtle outline. bottom..top spans header + body.
function gui_efbTableFrame(x, bottom, w, top, header_h)
    local inner = getColor("base.panelInner")
    sasl.gl.drawRectangle(x, bottom, w, top - bottom, inner)
    sasl.gl.drawFrame(x, bottom, w, top - bottom, getColor("line.subtle"))
    sasl.gl.drawRectangle(x, top - header_h, w, 1, getColor("line.primary"))
end

-- Row divider under a table row (design 11.2: default rows sit on the body with a
-- line.subtle hairline below, no alternating tint).
function gui_efbTableRowDivider(x, y, w)
    sasl.gl.drawRectangle(x, y, w, 1, getColor("line.subtle"))
end

-- ============================================
-- PROPERTY HELPERS FOR DYNAMIC DATA BINDING
-- ============================================

-- Create properties for an NVU leg row
-- getRow: function that returns the current leg data table (or nil)
-- Returns a table with properties and sync/apply methods
function createLegProperties(getRow)
    local props = {
        NAME = createProperty(""),
        S = createProperty(0),
        Z = createProperty(0),
        DTK = createProperty(0),
        _getRow = getRow,
        _lastRow = nil,
    }

    -- Sync properties FROM the data row
    props.sync = function(self)
        local row = self._getRow()
        if row then
            if row ~= self._lastRow then
                -- Row changed, update all properties
                set(self.NAME, row.NAME or "")
                set(self.S, row.S or 0)
                set(self.Z, row.Z or 0)
                set(self.DTK, row.DTK or 0)
                self._lastRow = row
            end
        end
    end

    -- Apply property changes TO the data row
    props.applyNAME = function(self)
        local row = self._getRow()
        if row then row.NAME = get(self.NAME) end
    end

    props.applyS = function(self)
        local row = self._getRow()
        if row then row.S = get(self.S) end
    end

    props.applyZ = function(self)
        local row = self._getRow()
        if row then row.Z = get(self.Z) end
    end

    props.applyDTK = function(self)
        local row = self._getRow()
        if row then row.DTK = get(self.DTK) end
    end

    return props
end

-- Create properties for an FPLN waypoint row
-- getRow: function that returns the current waypoint data table (or nil)
-- Returns a table with properties and sync/apply methods
function createFplnLegProperties(getRow)
    local props = {
        name = createProperty(""),
        lat = createProperty(""),
        lon = createProperty(""),
        altitude = createProperty(""),
        _getRow = getRow,
        _lastRow = nil,
    }

    -- Sync properties FROM the data row
    props.sync = function(self)
        local row = self._getRow()
        if row then
            if row ~= self._lastRow then
                -- Row changed, update all properties
                set(self.name, row.name or "")
                set(self.lat, row.lat or "")
                set(self.lon, row.lon or "")
                set(self.altitude, row.altitude or "")
                self._lastRow = row
            end
        end
    end

    -- Apply property changes TO the data row
    props.applyName = function(self)
        local row = self._getRow()
        if row then row.name = get(self.name) end
    end

    props.applyLat = function(self, value)
        local row = self._getRow()
        if row then row.lat = value end
    end

    props.applyLon = function(self, value)
        local row = self._getRow()
        if row then row.lon = value end
    end

    props.applyAltitude = function(self, value)
        local row = self._getRow()
        if row then row.altitude = value end
    end

    return props
end

-- Create a simple property bound to a table field
-- obj: the table containing the field
-- fieldName: the name of the field in the table
-- Returns a property and an apply function
function createBoundProperty(getObj, fieldName, defaultValue)
    local prop = createProperty(defaultValue or "")

    local sync = function()
        local obj = getObj()
        if obj and obj[fieldName] ~= nil then
            set(prop, obj[fieldName])
        end
    end

    local apply = function()
        local obj = getObj()
        if obj then
            obj[fieldName] = get(prop)
        end
    end

    return prop, sync, apply
end
