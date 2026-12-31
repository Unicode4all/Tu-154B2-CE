-- gui_textfield.lua: Text input field widget for the Tu-154 GUI framework
-- Supports templated input, scrolling, and theme-aware colors

defineProperty("data", nil)
defineProperty("displayText", nil) -- Optional text shown at rest; editing uses data.
defineProperty("hover", 0)
defineProperty("focused", false)
defineProperty("label", "")
defineProperty("onSetData", nil)
defineProperty("onCancel", nil) -- Optional Escape callback; restores the bound value.
defineProperty("onMouseClick", nil) -- Optional notification before the field consumes a left click.

defineProperty("inputType", "string") -- "string" or "number"
defineProperty("max_length", 16)
defineProperty("color", nil)          -- Override background color or nil for theme
-- Table-cell mode: no fill or frame at rest, a subtle fill on hover, the normal focused
-- input while editing. For editable cells inside data tables (design system 11).
defineProperty("inline", false)
defineProperty("autoFit", false) -- Fit the resting value only. Editing uses normal cursor metrics.
-- Parent-painted fields still use the normal selection, scrolling and caret.
defineProperty("frameless", false)
defineProperty("leftInset", 3)
-- Alignment of the value while not being edited (editing is always left-aligned so the
-- cursor/selection math holds). TEXT_ALIGN_LEFT / TEXT_ALIGN_RIGHT / TEXT_ALIGN_CENTER.
defineProperty("align", TEXT_ALIGN_LEFT)
defineProperty("textColor", nil)      -- Override value colour (table or function)
defineProperty("readOnly", false)     -- Display-only: never focuses, no hover (computed cells)

-- Template properties
-- Template format: use 'D' for digit placeholders, 'A' for letter placeholders, other chars are separators
-- Example: "DD°MM'SS\"A" for DMS coordinates with direction
defineProperty("template", nil)         -- nil = no template, string = template pattern
defineProperty("placeholder_char", "_") -- Character to show for empty positions
defineProperty("visible", true)         -- Boolean or function returning boolean

-- Internal cursor property (field_cursor to avoid conflict with SASL's cursor)
defineProperty("field_cursor", 0)
time = globalPropertyf("sim/time/local_time_sec")

text = ""        -- For non-template mode: raw text. For template mode: only the digits
scrollOffset = 0 -- horizontal scroll offset in pixels

-- Selection state (non-template mode only).
-- selAnchor is the fixed end of the selection, in the same units as field_cursor
-- (a raw character index, 0 = before first char). The other end is field_cursor.
-- nil means there is no active selection. The dragging flag tracks a mouse drag-select.
local selAnchor = nil
local dragging = false

-- Track last active state to detect focus changes
local lastFocused = false

-- Selection helpers (only meaningful in non-template mode).
local function hasSelection()
    return selAnchor ~= nil and selAnchor ~= get(field_cursor)
end

-- Return the ordered [lo, hi] selection bounds as character indices.
local function selectionRange()
    local a = selAnchor or get(field_cursor)
    local c = get(field_cursor)
    if a > c then a, c = c, a end
    return a, c
end

local function clearSelection()
    selAnchor = nil
end

-- Delete the selected characters, collapse the cursor to the start of the
-- selection, and clear it. Returns true if any text was removed.
local function deleteSelection()
    if not hasSelection() then return false end
    local lo, hi = selectionRange()
    text = string.sub(text, 1, lo) .. string.sub(text, hi + 1)
    set(field_cursor, lo)
    selAnchor = nil
    return true
end

-- Helper to get value from data (handles both functions and direct values)
local function getData()
    if isProperty(data) then
        return get(data)
    else
        sasl.logError("gui_textfield.lua: getData(): textfield data must be a property")
        return nil
    end
end

-- Template helper functions
local templateInfo = nil -- Cached template parsing info

-- Parse template and return info about input positions
local function parseTemplate(tmpl)
    if not tmpl or tmpl == "" then return nil end

    local info = {
        pattern = tmpl,
        length = #tmpl,
        inputPositions = {}, -- positions where 'D' or 'A' appears (1-indexed)
        inputTypes = {},     -- type at each position: 'D' for digit, 'A' for alpha
        inputCount = 0
    }

    for i = 1, #tmpl do
        local ch = string.sub(tmpl, i, i)
        if ch == 'D' or ch == 'A' then
            info.inputCount = info.inputCount + 1
            table.insert(info.inputPositions, i)
            table.insert(info.inputTypes, ch)
        end
    end

    return info
end

-- Build display string from template and user input chars
local function buildTemplateDisplay(tmpl, chars, placeholder)
    if not tmpl then return chars end

    local info = templateInfo or parseTemplate(tmpl)
    local result = {}
    local charIdx = 1

    for i = 1, #tmpl do
        local ch = string.sub(tmpl, i, i)
        if ch == 'D' or ch == 'A' then
            if charIdx <= #chars then
                table.insert(result, string.sub(chars, charIdx, charIdx))
            else
                table.insert(result, placeholder)
            end
            charIdx = charIdx + 1
        else
            table.insert(result, ch)
        end
    end

    return table.concat(result)
end

-- Extract only input characters from a mixed string (for parsing existing data)
local function extractInputChars(str)
    if not str or str == "" then return "" end
    local result = string.gsub(str, "[^0-9A-Z]", "")
    return string.upper(result)
end

-- Find next input position from cursor (for right arrow)
local function nextInputPos(tmpl, currentPos)
    if not tmpl then return currentPos + 1 end

    local info = templateInfo or parseTemplate(tmpl)
    for _, pos in ipairs(info.inputPositions) do
        if pos > currentPos then
            return pos
        end
    end
    return currentPos
end

-- Find previous input position from cursor (for left arrow)
local function prevInputPos(tmpl, currentPos)
    if not tmpl then return currentPos - 1 end

    local info = templateInfo or parseTemplate(tmpl)
    for i = #info.inputPositions, 1, -1 do
        local pos = info.inputPositions[i]
        if pos < currentPos then
            return pos
        end
    end
    return currentPos
end

-- Convert cursor position in display string to input char index
local function displayPosToInputIndex(tmpl, displayPos)
    if not tmpl then return displayPos end

    local info = templateInfo or parseTemplate(tmpl)
    local inputIdx = 0

    for i = 1, displayPos do
        if i <= #tmpl then
            local ch = string.sub(tmpl, i, i)
            if ch == 'D' or ch == 'A' then
                inputIdx = inputIdx + 1
            end
        end
    end

    return inputIdx
end

-- Convert input char index to cursor position in display string
local function inputIndexToDisplayPos(tmpl, inputIdx)
    if not tmpl then return inputIdx end

    local info = templateInfo or parseTemplate(tmpl)
    if inputIdx <= #info.inputPositions then
        return info.inputPositions[inputIdx]
    end
    return #tmpl
end

-- Adjust scroll offset to keep cursor visible
local function adjustScrollOffset(textX, availableWidth, cursorPos, t, fontSize)
    if #t == 0 then
        scrollOffset = 0
        return
    end

    local theme = getTheme()
    local font = theme.fonts.default
    if type(fontSize) ~= "number" then
        fontSize = getFontSize("large")
    end

    local textBeforeCursor = string.sub(t, 1, cursorPos)
    local cursorX = sasl.gl.measureText(font, textBeforeCursor, fontSize, false, false)
    local totalTextWidth = sasl.gl.measureText(font, t, fontSize, false, false)

    local rightMargin = 10
    local leftMargin = 10

    if cursorX - scrollOffset > availableWidth - rightMargin then
        scrollOffset = cursorX - availableWidth + rightMargin
    end

    if cursorX - scrollOffset < leftMargin then
        scrollOffset = math.max(0, cursorX - leftMargin)
    end

    scrollOffset = math.max(0, scrollOffset)

    if totalTextWidth <= availableWidth then
        scrollOffset = 0
    end
end



function update()
    local focusedNow = get(focused)
    local tmpl = get(template)

    if focusedNow == true and lastFocused ~= true then
        templateInfo = parseTemplate(tmpl)

        local d = getData()
        if tmpl then
            text = extractInputChars(d)
            local info = templateInfo
            if #text < info.inputCount then
                set(field_cursor, info.inputPositions[#text + 1])
            else
                set(field_cursor, info.inputPositions[info.inputCount])
            end
        else
            if d ~= nil then
                text = tostring(d)
            else
                text = ""
            end
            set(field_cursor, #text)
        end
        scrollOffset = 0
        selAnchor = nil
    end

    if get(focused) == false and lastFocused == true then
        local outputData
        if tmpl then
            outputData = buildTemplateDisplay(tmpl, text, get(placeholder_char))
        else
            if get(inputType) == "number" then
                outputData = tonumber(text)
            else
                outputData = text
            end
        end

        if getData() ~= outputData then
            set(data, outputData)
            if get(onSetData) ~= nil and type(get(onSetData)) == "function" then
                onSetData()
            end
        end

        set(field_cursor, 0)
        set(hover, 0)
        scrollOffset = 0
        selAnchor = nil
        dragging = false
        templateInfo = nil
    end
    lastFocused = focusedNow
end

function draw()
    update()

    local theme = getTheme()
    local pos = get(position)
    local tmpl = get(template)
    local t_display
    local cur = get(field_cursor)
    local font = theme.fonts.default
    local fontSize = getScaledFontSize(pos[4], "large")

    if get(focused) == true then
        if tmpl then
            t_display = buildTemplateDisplay(tmpl, text, get(placeholder_char))
        else
            t_display = text
        end
    else
        local d = get(displayText)
        if d == nil then d = getData() end
        if d ~= nil and tostring(d) ~= "" then
            t_display = tostring(d)
        elseif tmpl then
            -- Show template with placeholders when field is empty and not focused
            t_display = buildTemplateDisplay(tmpl, "", get(placeholder_char))
        else
            t_display = ""
        end
    end

    -- Get colors from theme or overrides
    local bgColor = get(color) or theme.colors.input.background
    local textColor = get(textColor) or theme.colors.input.text
    if type(textColor) == "function" then textColor = textColor() end
    local isInline = get(inline) == true
    local borderColor = theme.colors.input.border
    local separatorColor = theme.colors.input.separator
    local focusColor = theme.colors.input.cursor or theme.colors.value or borderColor
    local labelColor = getColor("textPalette.secondary") or theme.colors.label

    -- Background with state-based colors
    if get(focused) == true then
        bgColor = theme.colors.input.backgroundFocused
        borderColor = theme.colors.input.borderFocused or focusColor
    elseif get(hover) == 1 then
        bgColor = theme.colors.input.backgroundHover
        borderColor = theme.colors.input.borderHover or borderColor
    end

    local isEditing = get(focused) == true
    local parentPaints = get(frameless)
    if parentPaints then
        -- The parent draws the entire field.
    elseif isInline and not isEditing then
        -- Cell at rest: just the value; hover hints that it is editable.
        if get(hover) == 1 then
            sasl.gl.drawRectangle(0, 0, pos[3], pos[4], theme.colors.input.backgroundHover)
        end
    elseif type(gui_drawRoundedRect) == "function" then
        gui_drawRoundedRect(0, 0, pos[3], pos[4], 3, bgColor)
    else
        sasl.gl.drawRectangle(0, 0, pos[3], pos[4], bgColor)
    end

    -- Label and separator
    local labelText = get(label)
    local labelW = 0
    local textX = get(leftInset)
    if labelText ~= "" then
        sasl.gl.drawText(font, 5, (pos[4] / 2) - (fontSize / 3), labelText, fontSize, false, false, TEXT_ALIGN_LEFT,
            labelColor)
        labelW = sasl.gl.measureText(font, labelText, fontSize, false, false)
        local sepX = 5 + labelW + 8
        sasl.gl.drawRectangle(sepX, 3, 1, math.max(0, pos[4] - 6), separatorColor)
        textX = sepX + 6
    end

    -- Border
    if parentPaints then
        -- The parent draws the entire field.
    elseif isInline and not isEditing then
        -- no frame at rest
    elseif type(gui_drawRoundedFrame) == "function" then
        gui_drawRoundedFrame(0, 0, pos[3], pos[4], 3, borderColor)
    else
        sasl.gl.drawFrame(0, 0, pos[3], pos[4], borderColor)
    end
    if not parentPaints and isEditing then
        sasl.gl.drawRectangle(0, 0, pos[3], 2, focusColor)
    end

    -- Calculate available width for text
    local availableWidth = pos[3] - textX - 3

    if not isEditing and get(autoFit) then
        fontSize = gui_fitTextSize(font, t_display, fontSize, availableWidth - 1)
        -- Let SASL anchor the glyphs. A clip at the measured advance can shave
        -- the final digit off a right-aligned value even in a wide cell.
        local anchor = get(align)
        local x = textX
        if anchor == TEXT_ALIGN_RIGHT then
            x = x + availableWidth
        elseif anchor == TEXT_ALIGN_CENTER then
            x = x + availableWidth / 2
        end
        sasl.gl.drawText(font, x, pos[4] / 2 - fontSize / 3, t_display, fontSize, false, false, anchor, textColor)
        return
    end

    -- Adjust scroll offset when focused to keep cursor visible
    if get(focused) == true then
        adjustScrollOffset(textX, availableWidth, cur, t_display, fontSize)
    end

    -- Set clipping area for text to prevent overflow
    sasl.gl.setClipArea(textX, 0, availableWidth, pos[4])

    -- Text (shifted by label+separator and scroll offset)
    local textDrawX = textX - scrollOffset
    local valueAlign = get(align)
    if not isEditing and valueAlign ~= TEXT_ALIGN_LEFT then
        local valueW = sasl.gl.measureText(font, t_display, fontSize, false, false)
        if valueAlign == TEXT_ALIGN_RIGHT then
            textDrawX = math.max(textX, textX + availableWidth - valueW)
        elseif valueAlign == TEXT_ALIGN_CENTER then
            textDrawX = math.max(textX, textX + (availableWidth - valueW) / 2)
        end
    end

    -- Selection highlight (non-template mode), drawn behind the text.
    if get(focused) == true and not tmpl and hasSelection() then
        local lo, hi = selectionRange()
        local loX = sasl.gl.measureText(font, string.sub(t_display, 1, lo), fontSize, false, false)
        local hiX = sasl.gl.measureText(font, string.sub(t_display, 1, hi), fontSize, false, false)
        local selColor = theme.colors.input.selection or theme.colors.input.cursor
        local selHeight = fontSize + 2
        local selY = (pos[4] / 2) - (selHeight / 2)
        sasl.gl.drawRectangle(textDrawX + loX, selY, math.max(0, hiX - loX), selHeight, selColor)
    end

    sasl.gl.drawText(font, textDrawX, (pos[4] / 2) - (fontSize / 3), t_display, fontSize, false, false, TEXT_ALIGN_LEFT,
        textColor)

    -- Cursor (blinking, only if active)
    if get(focused) == true then
        local timeVal = get(time)
        if math.floor(timeVal * 1) % 2 == 0 then
            local left = string.sub(t_display, 1, cur)
            local textW = sasl.gl.measureText(font, left, fontSize, false, false)
            local cx = textDrawX + textW + 1
            local cursorHeight = fontSize + 2
            local cy = (pos[4] / 2) - (cursorHeight / 2)
            sasl.gl.drawRectangle(cx, cy, 2, cursorHeight, theme.colors.input.cursor)
        end
    end

    sasl.gl.resetClipArea()
end

-- Map a mouse X coordinate to a cursor position in the display string.
-- In template mode the result is snapped to the nearest input position.
local function posFromX(x)
    local pos = get(position)
    local theme = getTheme()
    local font = theme.fonts.default
    local fontSize = getScaledFontSize(pos[4], "large")
    local labelText = get(label)
    local textX = get(leftInset)

    if labelText ~= "" then
        local labelW = sasl.gl.measureText(font, labelText, fontSize, false, false)
        textX = 3 + labelW + 6 + 3
    end

    local clickX = x - textX + scrollOffset

    local tmpl = get(template)
    local displayText
    if tmpl then
        displayText = buildTemplateDisplay(tmpl, text, get(placeholder_char))
    else
        displayText = text
    end

    local bestPos = 0
    local bestDist = math.abs(clickX)

    for i = 1, #displayText do
        local substr = string.sub(displayText, 1, i)
        local width = sasl.gl.measureText(font, substr, fontSize, false, false)
        local dist = math.abs(clickX - width)

        if dist < bestDist then
            bestDist = dist
            bestPos = i
        else
            break
        end
    end

    if tmpl and templateInfo then
        local info = templateInfo
        local closestInputPos = info.inputPositions[1] or 1
        local minDist = math.abs(bestPos - closestInputPos)

        for _, inputPos in ipairs(info.inputPositions) do
            local dist = math.abs(bestPos - inputPos)
            if dist < minDist then
                minDist = dist
                closestInputPos = inputPos
            end
        end
        bestPos = closestInputPos
    end

    return bestPos
end

function onMouseMove(component, x, y, button)
    -- Extend the selection while the left button is held (non-template mode).
    if dragging and not get(template) then
        set(field_cursor, posFromX(x))
        return true
    end
    return true
end

function onMouseEnter()
    if get(readOnly) then return false end
    set(hover, 1)
    return true
end

function onMouseLeave()
    set(hover, 0)
    dragging = false
    return true
end

function onMouseDown(component, x, y, button)
    if get(readOnly) then return false end -- display-only cell: let the row handle clicks
    if button == MB_LEFT then
        local clickCallback = get(onMouseClick)
        if type(clickCallback) == "function" then clickCallback(button, x, y) end
        set(focused, true)
        set(hover, 1)

        local bestPos = posFromX(x)
        set(field_cursor, bestPos)

        -- Begin a potential drag-selection anchored at the click position.
        if not get(template) then
            selAnchor = bestPos
            dragging = true
        else
            selAnchor = nil
        end
        return true
    end
    return false
end

function onMouseUp(component, x, y, button)
    if button == MB_LEFT then
        dragging = false
        -- A click without a drag leaves anchor == cursor: drop the empty selection.
        if selAnchor == get(field_cursor) then
            selAnchor = nil
        end
    end
    return true
end

function onKeyDown(component, char, key, shDown, ctrlDown, altOptDown)
    if get(focused) ~= true then return false end
    local t = text
    local cur = get(field_cursor)
    local tmpl = get(template)
    -- SASL supplies modifier states as numeric 0/1 values. In Lua, 0 is
    -- truthy, so using these callback arguments directly makes every key look
    -- Ctrl/Shift-modified.
    local shiftIsDown = shDown == true or shDown == 1
    local ctrlIsDown = ctrlDown == true or ctrlDown == 1

    if key == 27 or key == SASL_KEY_ESCAPE or key == SASL_VK_ESCAPE then
        local current = getData()
        text = current ~= nil and tostring(current) or ""
        set(focused, false)
        local callback = get(onCancel)
        if type(callback) == "function" then callback() end
        return true
    end

    -- Selection shortcuts (non-template mode). Ctrl gives either the lowercase
    -- ASCII code or the matching control code depending on platform, so accept both.
    if not tmpl and ctrlIsDown then
        -- Ctrl+A: select all
        if char == 97 or char == 65 or char == 1 then
            selAnchor = 0
            set(field_cursor, #t)
            return true
        end
        -- Ctrl+C: copy selection
        if char == 99 or char == 67 or char == 3 then
            if hasSelection() then
                local lo, hi = selectionRange()
                sasl.setClipboardText(string.sub(t, lo + 1, hi))
            end
            return true
        end
        -- Ctrl+X: cut selection
        if char == 120 or char == 88 or char == 24 then
            if hasSelection() then
                local lo, hi = selectionRange()
                sasl.setClipboardText(string.sub(t, lo + 1, hi))
                deleteSelection()
            end
            return true
        end
    end

    -- Paste support (Ctrl+V or Cmd+V)
    if ctrlIsDown and (char == 118 or char == 22 or key == 22) then
        local clipboard = sasl.getClipboardText()
        if clipboard and clipboard ~= "" then
            if tmpl and templateInfo then
                local validChars = extractInputChars(clipboard)
                local info = templateInfo

                local spaceLeft = info.inputCount - #t
                if spaceLeft > 0 then
                    local toInsert = string.sub(validChars, 1, spaceLeft)
                    text = t .. toInsert

                    local newInputIdx = #text
                    if newInputIdx < info.inputCount then
                        set(field_cursor, info.inputPositions[newInputIdx + 1])
                    else
                        set(field_cursor, info.inputPositions[info.inputCount])
                    end
                end
            else
                -- Replace the current selection, if any, before inserting.
                if deleteSelection() then
                    cur = get(field_cursor)
                    t = text
                end

                local maxLen = get(max_length) or 16
                local typ = get(inputType) or "string"

                local pasteText = clipboard
                if typ == "number" then
                    pasteText = string.gsub(clipboard, "[^0-9%.%-]", "")
                end

                local newText = string.sub(t, 1, cur) .. pasteText .. string.sub(t, cur + 1)

                local function utf8len(s)
                    local _, count = string.gsub(s, '[^\128-\193]', '')
                    return count
                end

                if typ == "number" or utf8len(newText) <= maxLen then
                    text = newText
                    set(field_cursor, cur + #pasteText)
                end
            end
        end
        return true
    end

    -- Template mode has different behavior
    if tmpl and templateInfo then
        local info = templateInfo

        if key == 37 then
            local newPos = prevInputPos(tmpl, cur)
            if newPos < cur then
                set(field_cursor, newPos)
            end
            return true
        end

        if key == 39 then
            local newPos = nextInputPos(tmpl, cur)
            if newPos > cur then
                set(field_cursor, newPos)
            end
            return true
        end

        if key == 46 then
            local inputIdx = displayPosToInputIndex(tmpl, cur)
            if inputIdx > 0 and inputIdx <= #t then
                text = string.sub(t, 1, inputIdx - 1) .. string.sub(t, inputIdx + 1)
            end
            return true
        end

        if key == 8 then
            local inputIdx = displayPosToInputIndex(tmpl, cur)
            if inputIdx > 0 then
                text = string.sub(t, 1, inputIdx - 1) .. string.sub(t, inputIdx + 1)
                local newPos = prevInputPos(tmpl, cur)
                if newPos < cur then
                    set(field_cursor, newPos)
                end
            end
            return true
        end

        if key == 13 then
            set(focused, false)
            return true
        end

        if char >= 32 or char < 0 then
            local ch = string.char(char)
            local inputIdx = displayPosToInputIndex(tmpl, cur)

            local expectedType = nil
            if inputIdx <= #info.inputTypes then
                expectedType = info.inputTypes[inputIdx]
            end

            local validInput = false
            local inputChar = nil

            if expectedType == 'D' and ch:match("[0-9]") then
                validInput = true
                inputChar = ch
            elseif expectedType == 'A' and ch:match("[A-Za-z]") then
                validInput = true
                inputChar = string.upper(ch)
            end

            if validInput and #t < info.inputCount then
                if inputIdx == 0 then
                    text = inputChar .. t
                elseif inputIdx <= #t then
                    text = string.sub(t, 1, inputIdx) .. inputChar .. string.sub(t, inputIdx + 1)
                else
                    text = t .. inputChar
                end

                local newPos = nextInputPos(tmpl, cur)
                set(field_cursor, newPos)
            end
        end
        return true
    end

    -- Non-template mode
    local maxLen = get(max_length) or 16

    if key == 37 then -- Left
        if shiftIsDown then
            if selAnchor == nil then selAnchor = cur end
            if cur > 0 then set(field_cursor, cur - 1) end
        else
            if hasSelection() then
                local lo = selectionRange()
                set(field_cursor, lo)
            elseif cur > 0 then
                set(field_cursor, cur - 1)
            end
            clearSelection()
        end
        return true
    end

    if key == 39 then -- Right
        if shiftIsDown then
            if selAnchor == nil then selAnchor = cur end
            if cur < #t then set(field_cursor, cur + 1) end
        else
            if hasSelection() then
                local _, hi = selectionRange()
                set(field_cursor, hi)
            elseif cur < #t then
                set(field_cursor, cur + 1)
            end
            clearSelection()
        end
        return true
    end

    if key == 36 then -- Home
        if shiftIsDown then
            if selAnchor == nil then selAnchor = cur end
        else
            clearSelection()
        end
        set(field_cursor, 0)
        return true
    end

    if key == 35 then -- End
        if shiftIsDown then
            if selAnchor == nil then selAnchor = cur end
        else
            clearSelection()
        end
        set(field_cursor, #t)
        return true
    end

    if key == 46 then -- Delete
        if deleteSelection() then return true end
        if cur < #t then
            text = string.sub(t, 1, cur) .. string.sub(t, cur + 2)
        end
        return true
    end

    if key == 8 then -- Backspace
        if deleteSelection() then return true end
        if cur > 0 then
            text = string.sub(t, 1, cur - 1) .. string.sub(t, cur + 1)
            set(field_cursor, cur - 1)
        end
        return true
    end

    if key == 13 then
        set(focused, false)
        return true
    end

    local typ = get(inputType) or "string"
    local ch = string.char(char)

    local function utf8len(s)
        local _, count = string.gsub(s, '[^\128-\193]', '')
        return count
    end

    if (char >= 32 or char < 0) then
        -- Typing over a selection replaces it.
        if deleteSelection() then
            cur = get(field_cursor)
            t = text
        end
        if typ == "number" then
            if #t < maxLen then
                if ch:match("[0-9]") then
                    text = string.sub(t, 1, cur) .. ch .. string.sub(t, cur + 1)
                    set(field_cursor, cur + 1)
                elseif ch == "-" and cur == 0 and not t:find("-") then
                    text = "-" .. t
                    set(field_cursor, cur + 1)
                elseif ch == "." and not t:find("%.") and cur > 0 and not (cur == 1 and string.sub(t, 1, 1) == "-") then
                    text = string.sub(t, 1, cur) .. "." .. string.sub(t, cur + 1)
                    set(field_cursor, cur + 1)
                end
            end
        else
            local newText = string.sub(t, 1, cur) .. ch .. string.sub(t, cur + 1)
            if utf8len(newText) <= maxLen then
                text = newText
                set(field_cursor, cur + 1)
            end
        end
    end
    return true
end

function onModuleInit()
end
