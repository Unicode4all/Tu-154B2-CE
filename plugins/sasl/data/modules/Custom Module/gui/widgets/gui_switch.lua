-- gui_switch.lua: Toggle switch widget for the Tu-154 GUI framework
-- A horizontal sliding switch with ON/OFF states using theme colors

defineProperty("data", nil)      -- Function returning current boolean state
defineProperty("setData", nil)   -- Function to update the state
defineProperty("onSetData", nil) -- Optional callback(newValue); when set, the widget
                                 -- does NOT mutate `data` itself. Use when the real
                                 -- state lives elsewhere (e.g. a dataref updated via a
                                 -- command) and `data` only mirrors it for display.
defineProperty("label", "")      -- Optional label text (shown to the right)
defineProperty("labelLeft", "")  -- Optional label on the left side
defineProperty("hover", 0)
defineProperty("offColor", nil)  -- Override track color when OFF or nil for theme
defineProperty("onColor", nil)   -- Override track color when ON or nil for theme
defineProperty("knobColor", nil) -- Override knob color or nil for theme
defineProperty("visible", true)  -- Boolean or function returning boolean

local TRACK_WIDTH = 36
local TRACK_HEIGHT = 18
local TRACK_RADIUS = 9 -- Half of track height for rounded ends
local KNOB_RADIUS = 7
local LABEL_SPACING = 6

local function drawRoundedTrack(x, y, width, height, radius, color)
    radius = math.min(radius, width / 2, height / 2)
    sasl.gl.drawRectangle(x + radius, y, width - 2 * radius, height, color)
    gui_drawFilledCircle(x + radius, y + radius, radius, color, 16)
    gui_drawFilledCircle(x + width - radius, y + radius, radius, color, 16)
end

local function drawRoundedTrackFrame(x, y, width, height, radius, color)
    radius = math.min(radius, width / 2, height / 2)
    sasl.gl.drawLine(x + radius, y, x + width - radius, y, color)
    sasl.gl.drawLine(x + radius, y + height, x + width - radius, y + height, color)
    sasl.gl.drawLine(x, y + radius, x, y + height - radius, color)
    sasl.gl.drawLine(x + width, y + radius, x + width, y + height - radius, color)

    local corners = {
        { x + radius, y + radius, math.pi },
        { x + width - radius, y + radius, 1.5 * math.pi },
        { x + width - radius, y + height - radius, 0 },
        { x + radius, y + height - radius, 0.5 * math.pi },
    }

    for _, corner in ipairs(corners) do
        local cx, cy, startAngle = corner[1], corner[2], corner[3]
        for i = 0, 7 do
            local a1 = startAngle + (i / 8) * (math.pi / 2)
            local a2 = startAngle + ((i + 1) / 8) * (math.pi / 2)
            sasl.gl.drawLine(
                cx + radius * math.cos(a1),
                cy + radius * math.sin(a1),
                cx + radius * math.cos(a2),
                cy + radius * math.sin(a2),
                color
            )
        end
    end
end

-- Helper to get value from data (handles both functions and direct values)
local function getData()
    if isProperty(data) then
        return get(data)
    else
        sasl.logError("gui_switch.lua: getData(): switch data must be a property")
        return nil
    end
end

function draw()
    local t = getTheme()
    local pos = get(position)
    local isOn = getData() or false
    local labelText = get(label)
    local labelLeftText = get(labelLeft)
    local font = t.fonts.default
    local fontSize = getScaledFontSize(pos[4], "normal")

    local trackX = 3
    local trackY = (pos[4] - TRACK_HEIGHT) / 2

    -- Left label if present
    if labelLeftText ~= "" then
        local textW = sasl.gl.measureText(font, labelLeftText, fontSize, false, false)
        sasl.gl.drawText(font, 3, (pos[4] / 2) - (fontSize / 3), labelLeftText, fontSize, false,
            false, TEXT_ALIGN_LEFT, t.colors.text)
        trackX = 3 + textW + LABEL_SPACING
    end

    -- Get track color from theme or overrides
    local trackCol
    if isOn then
        trackCol = get(onColor) or t.colors.switch.on
    else
        trackCol = get(offColor) or t.colors.switch.off
    end

    -- Hover effect
    if get(hover) == 1 then
        trackCol = multiplyColor(trackCol, 1.2)
    end

    -- Draw track with local rounded geometry, independent from framework defaults.
    drawRoundedTrack(trackX, trackY, TRACK_WIDTH, TRACK_HEIGHT, TRACK_RADIUS, trackCol)
    drawRoundedTrackFrame(trackX, trackY, TRACK_WIDTH, TRACK_HEIGHT, TRACK_RADIUS,
        isOn and (t.colors.switch.borderOn or t.colors.value or trackCol) or (t.colors.switch.border or t.colors.border or trackCol))

    -- Calculate knob position
    local knobCy = trackY + TRACK_HEIGHT / 2
    local knobCx
    if isOn then
        knobCx = trackX + TRACK_WIDTH - TRACK_RADIUS
    else
        knobCx = trackX + TRACK_RADIUS
    end

    -- Draw knob
    local knobCol = get(knobColor) or t.colors.switch.knob
    if get(hover) == 1 then
        knobCol = multiplyColor(knobCol, 1.1)
    end
    gui_drawFilledCircle(knobCx, knobCy, KNOB_RADIUS, knobCol, 16)
    gui_drawCircleOutline(knobCx, knobCy, KNOB_RADIUS, { 0, 0, 0, 0.20 }, 16)

    -- Right label if present
    if labelText ~= "" then
        local textX = trackX + TRACK_WIDTH + LABEL_SPACING
        sasl.gl.drawText(font, textX, (pos[4] / 2) - (fontSize / 3), labelText, fontSize, false,
            false, TEXT_ALIGN_LEFT, getColor("textPalette.secondary") or t.colors.text)
    end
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
        local newValue = not (getData() or false)
        local callback = get(onSetData)
        if type(callback) == "function" then
            callback(newValue)
        else
            set(data, newValue)
        end
        return true
    end
    return false
end

function onMouseUp(component, x, y, button)
    return true
end
