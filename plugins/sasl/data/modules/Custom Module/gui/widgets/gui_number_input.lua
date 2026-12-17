-- gui_number_input.lua: Numeric spinner with +/- buttons and keyboard entry
-- Layout: text display area on left, two stacked arrow buttons (20px wide) on right

defineProperty("data", nil)                -- Bound numeric property
defineProperty("min", 0)                   -- Minimum value
defineProperty("max", 100)                 -- Maximum value
defineProperty("step", 1)                  -- Increment/decrement step
defineProperty("precision", 0)             -- Decimal places for display
defineProperty("suffix", "")               -- Unit suffix (e.g. "km", "%")
defineProperty("hover", 0)                -- Hover state
defineProperty("focused", false)           -- Keyboard edit mode active
defineProperty("visible", true)            -- Boolean or function returning boolean

time = globalPropertyf("sim/time/local_time_sec")

local BUTTON_WIDTH = 20
local editText = ""
local hoverButton = 0  -- 0=none, 1=up, 2=down

local function readValue()
    local ok, v = pcall(get, data)
    if ok and type(v) == "number" then return v end
    return 0
end

local function writeValue(v)
    local lo = get(min)
    local hi = get(max)
    v = math.max(lo, math.min(hi, v))
    pcall(set, data, v)
end

local function resolveFontSize(theme, height)
    local font_sizes = theme and theme.fontSizes or {}
    local font_scale = theme and theme.fontScale or {}
    local scale = tonumber(font_scale.normal) or 0.48
    local min_size = tonumber(theme and theme.fontMin) or
        tonumber(font_sizes.small) or 8
    local max_size = tonumber(theme and theme.fontMax) or
        tonumber(font_sizes.title) or 24
    local size = (tonumber(height) or 24) * scale
    return math.max(min_size, math.min(max_size, size))
end

local function formatValue(v)
    local prec = get(precision)
    local suf = get(suffix)
    local fmt = string.format("%%.%df", prec)
    local str = string.format(fmt, v)
    if suf ~= "" then
        str = str .. " " .. suf
    end
    return str
end

local function increment(mult)
    local v = readValue()
    local s = get(step) * (mult or 1)
    writeValue(v + s)
end

local function commitEdit()
    local num = tonumber(editText)
    if num then
        writeValue(num)
    end
    set(focused, false)
    editText = ""
end

local function cancelEdit()
    set(focused, false)
    editText = ""
end

function draw()
    local vis = get(visible)
    if type(vis) == "function" then vis = vis() end
    if not vis then return end

    local t = getTheme()
    local pos = get(position)
    local w, h = pos[3], pos[4]
    local font = t.fonts.default
    local fontSize = resolveFontSize(t, h)
    local isFocused = get(focused)
    local isHover = get(hover) == 1

    -- Background
    local bgColor = t.colors.input.background
    if isFocused then
        bgColor = t.colors.input.backgroundFocused
    elseif isHover then
        bgColor = t.colors.input.backgroundHover
    end
    local borderColor = t.colors.input.border
    if isFocused then
        borderColor = t.colors.input.borderFocused or t.colors.input.cursor
    elseif isHover then
        borderColor = t.colors.input.borderHover or borderColor
    end

    local textAreaW = w - BUTTON_WIDTH
    sasl.gl.drawRectangle(0, 0, textAreaW, h, bgColor)

    -- Button area
    local halfH = h / 2
    local btnX = textAreaW

    -- Up button
    local upColor = t.colors.button.normal
    if hoverButton == 1 then upColor = t.colors.button.hover end
    sasl.gl.drawRectangle(btnX, halfH, BUTTON_WIDTH, halfH, upColor)

    -- Down button
    local downColor = t.colors.button.normal
    if hoverButton == 2 then downColor = t.colors.button.hover end
    sasl.gl.drawRectangle(btnX, 0, BUTTON_WIDTH, halfH, downColor)

    -- Up arrow triangle
    local arrowSize = 6
    local arrowCX = btnX + BUTTON_WIDTH / 2
    sasl.gl.drawTriangle(
        arrowCX - arrowSize / 2, halfH + halfH / 2 - arrowSize / 3,
        arrowCX + arrowSize / 2, halfH + halfH / 2 - arrowSize / 3,
        arrowCX, halfH + halfH / 2 + arrowSize / 2,
        t.colors.button.text
    )

    -- Down arrow triangle
    sasl.gl.drawTriangle(
        arrowCX - arrowSize / 2, halfH / 2 + arrowSize / 3,
        arrowCX + arrowSize / 2, halfH / 2 + arrowSize / 3,
        arrowCX, halfH / 2 - arrowSize / 2,
        t.colors.button.text
    )

    -- Button separator
    sasl.gl.drawRectangle(btnX, halfH, BUTTON_WIDTH, 1, t.colors.input.separator)

    -- Text
    local displayText
    if isFocused then
        displayText = editText
    else
        displayText = formatValue(readValue())
    end

    sasl.gl.setClipArea(4, 0, textAreaW - 8, h)
    sasl.gl.drawText(font, textAreaW - 6, (h / 2) - (fontSize / 3), displayText, fontSize, false, false, TEXT_ALIGN_RIGHT, t.colors.input.text)

    -- Cursor when editing
    if isFocused then
        local timeVal = get(time)
        if math.floor(timeVal * 1) % 2 == 0 then
            local textW = sasl.gl.measureText(font, displayText, fontSize, false, false)
            local cx = textAreaW - 6 + 2
            local cursorH = fontSize + 2
            local cy = (h / 2) - (cursorH / 2)
            sasl.gl.drawRectangle(cx, cy, 2, cursorH, t.colors.input.cursor)
        end
    end
    sasl.gl.resetClipArea()

    -- Border
    sasl.gl.drawFrame(0, 0, w, h, borderColor)
    -- Button border
    sasl.gl.drawRectangle(btnX, 0, 1, h, t.colors.input.separator)
    if isFocused then
        sasl.gl.drawRectangle(0, 0, w, 2, t.colors.input.cursor)
    end
end

function onMouseDown(component, x, y, button)
    if button ~= MB_LEFT then return false end

    local pos = get(position)
    local w, h = pos[3], pos[4]
    local textAreaW = w - BUTTON_WIDTH

    -- Click on button area
    if x >= textAreaW then
        if y >= h / 2 then
            increment(1)
        else
            increment(-1)
        end
        return true
    end

    -- Click on text area - enter edit mode
    if not get(focused) then
        set(focused, true)
        editText = formatValue(readValue()):gsub("%s.*$", "") -- strip suffix
    end
    return true
end

function onMouseMove(component, x, y, button)
    local pos = get(position)
    local w, h = pos[3], pos[4]
    local textAreaW = w - BUTTON_WIDTH

    if x >= textAreaW then
        if y >= h / 2 then
            hoverButton = 1
        else
            hoverButton = 2
        end
    else
        hoverButton = 0
    end
    return true
end

function onMouseEnter()
    set(hover, 1)
    return true
end

function onMouseLeave()
    set(hover, 0)
    hoverButton = 0
    return true
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if value > 0 then
        increment(1)
    elseif value < 0 then
        increment(-1)
    end
    return true
end

function onKeyDown(component, char, key, shDown, ctrlDown, altOptDown)
    if not get(focused) then
        -- Up/Down arrows work without focus
        if key == 38 then increment(1); return true end
        if key == 40 then increment(-1); return true end
        return false
    end

    -- Enter - commit edit
    if key == 13 then
        commitEdit()
        return true
    end

    -- Escape - cancel edit
    if key == 27 then
        cancelEdit()
        return true
    end

    -- Backspace
    if key == 8 then
        if #editText > 0 then
            editText = string.sub(editText, 1, #editText - 1)
        end
        return true
    end

    -- Delete
    if key == 46 then
        editText = ""
        return true
    end

    -- Up/Down arrows
    if key == 38 then increment(1); return true end
    if key == 40 then increment(-1); return true end

    -- Typed characters: digits, minus, decimal point
    if char >= 32 then
        local ch = string.char(char)
        if ch:match("[0-9]") then
            editText = editText .. ch
        elseif ch == "-" and #editText == 0 then
            editText = "-"
        elseif ch == "." and not editText:find("%.") then
            editText = editText .. "."
        end
    end
    return true
end

function onFocusLost()
    if get(focused) then
        commitEdit()
    end
end
