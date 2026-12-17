-- editor_navaid_picker.lua: Modal dialog for selecting from duplicate navaids
-- Uses gui_modal helper functions for consistent modal dialog behavior
-- Accesses globals: navaid_picker_state (from fpln_editor.lua)

-- Dialog dimensions
local DIALOG_WIDTH = 520
local DIALOG_HEIGHT = 280
local ROW_HEIGHT = 26
local MAX_VISIBLE_ROWS = 6
local LIST_TOP_MARGIN = 30  -- Space for column headers
local SCROLLBAR_WIDTH = 8

local scrollbarState = gui_scrollbar_state()

-- Cached layout info (calculated in draw, used in event handlers)
local layoutInfo = nil

-- Type display colors
local TYPE_COLORS = {
    [NAV_AIRPORT] = {0.4, 0.7, 1.0, 1},   -- Blue
    [NAV_VOR] = {0.2, 0.9, 0.2, 1},       -- Green
    [NAV_NDB] = {1.0, 0.7, 0.2, 1},       -- Orange
    [NAV_FIX] = {0.7, 0.7, 0.7, 1}        -- Gray
}

-- Type name abbreviations
local TYPE_NAMES = {
    [NAV_AIRPORT] = "APT",
    [NAV_VOR] = "VOR",
    [NAV_NDB] = "NDB",
    [NAV_FIX] = "FIX"
}

-- Format frequency based on navaid type
local function formatFreq(navType, freq)
    if not freq or freq == 0 then return "" end
    if navType == NAV_VOR then
        return string.format("%.2f", freq / 100)
    elseif navType == NAV_NDB then
        return string.format("%.0f", freq)
    end
    return ""
end

-- Format coordinates
local function formatCoords(lat, lon)
    local latDir = lat >= 0 and "N" or "S"
    local lonDir = lon >= 0 and "E" or "W"
    return string.format("%.3f%s %.3f%s", math.abs(lat), latDir, math.abs(lon), lonDir)
end

-- Check if dialog should be visible
local function isVisible()
    return navaid_picker_state and navaid_picker_state.active
end

-- Get title text
local function getTitle()
    if navaid_picker_state and navaid_picker_state.originalName then
        return t("picker.title", {name = navaid_picker_state.originalName})
    end
    return ""
end

-- Confirm selection and close dialog
local function confirmSelection()
    if not navaid_picker_state then return end
    local selected = navaid_picker_state.matches[navaid_picker_state.selectedIndex]
    if navaid_picker_state.callback then
        navaid_picker_state.callback(selected)
    end
    navaid_picker_state.active = false
end

-- Cancel selection and close dialog
local function cancelSelection()
    if not navaid_picker_state then return end
    if navaid_picker_state.callback then
        navaid_picker_state.callback(nil)
    end
    navaid_picker_state.active = false
end

-- Draw the navaid list content
local function drawContent(x, y, w, h)
    local state = navaid_picker_state
    if not state then return end

    local matches = state.matches or {}
    local scrollOffset = state.scrollOffset or 0

    -- Column headers
    local headerY = y + h - 20
    sasl.gl.drawText(avia_font, x + 10, headerY, t("picker.col.type"), 10, false, false, TEXT_ALIGN_LEFT, {0.6, 0.6, 0.6, 1})
    sasl.gl.drawText(avia_font, x + 55, headerY, t("picker.col.id"), 10, false, false, TEXT_ALIGN_LEFT, {0.6, 0.6, 0.6, 1})
    sasl.gl.drawText(avia_font, x + 120, headerY, t("picker.col.name"), 10, false, false, TEXT_ALIGN_LEFT, {0.6, 0.6, 0.6, 1})
    sasl.gl.drawText(avia_font, x + 290, headerY, t("picker.col.coords"), 10, false, false, TEXT_ALIGN_LEFT, {0.6, 0.6, 0.6, 1})
    sasl.gl.drawText(avia_font, x + 440, headerY, t("picker.col.freq"), 10, false, false, TEXT_ALIGN_LEFT, {0.6, 0.6, 0.6, 1})

    -- List area
    local listY = y + h - LIST_TOP_MARGIN - (MAX_VISIBLE_ROWS * ROW_HEIGHT)
    local listH = MAX_VISIBLE_ROWS * ROW_HEIGHT
    sasl.gl.drawRectangle(x + 5, listY, w - 10, listH, {0.08, 0.08, 0.12, 1})

    -- Draw rows
    for i = 1, math.min(MAX_VISIBLE_ROWS, #matches - scrollOffset) do
        local idx = i + scrollOffset
        local nav = matches[idx]
        if nav then
            local rowY = y + h - LIST_TOP_MARGIN - (i * ROW_HEIGHT)
            local isSelected = (idx == state.selectedIndex)

            -- Row background
            if isSelected then
                sasl.gl.drawRectangle(x + 5, rowY, w - 10, ROW_HEIGHT - 2, {0.25, 0.35, 0.55, 1})
            elseif i % 2 == 0 then
                sasl.gl.drawRectangle(x + 5, rowY, w - 10, ROW_HEIGHT - 2, {0.1, 0.1, 0.15, 1})
            end

            local textColor = isSelected and {1, 1, 1, 1} or {0.85, 0.85, 0.85, 1}
            local typeColor = TYPE_COLORS[nav.type] or {0.7, 0.7, 0.7, 1}

            -- Type badge
            local typeName = TYPE_NAMES[nav.type] or "???"
            sasl.gl.drawText(avia_font, x + 10, rowY + 6, typeName, 11, false, false, TEXT_ALIGN_LEFT, typeColor)

            -- ID
            sasl.gl.drawText(avia_font, x + 55, rowY + 6, nav.id or "", 11, false, false, TEXT_ALIGN_LEFT, textColor)

            -- Name (truncate if too long)
            local displayName = nav.name or ""
            if #displayName > 20 then
                displayName = string.sub(displayName, 1, 18) .. ".."
            end
            sasl.gl.drawText(avia_font, x + 120, rowY + 6, displayName, 10, false, false, TEXT_ALIGN_LEFT, textColor)

            -- Coordinates
            local coords = formatCoords(nav.lat or 0, nav.lon or 0)
            sasl.gl.drawText(avia_font, x + 290, rowY + 6, coords, 10, false, false, TEXT_ALIGN_LEFT, textColor)

            -- Frequency
            local freqStr = formatFreq(nav.type, nav.frequency)
            if freqStr ~= "" then
                sasl.gl.drawText(avia_font, x + 440, rowY + 6, freqStr, 11, false, false, TEXT_ALIGN_LEFT, textColor)
            end
        end
    end

    -- Scrollbar (if needed)
    if #matches > MAX_VISIBLE_ROWS then
        local scrollBarX = x + w - 15
        local scrollBarY = listY
        local scrollBarH = listH
        sasl.gl.drawRectangle(scrollBarX, scrollBarY, SCROLLBAR_WIDTH, scrollBarH, {0.2, 0.2, 0.25, 1})

        local thumbY, thumbHeight = gui_scrollbar_thumbPos(scrollOffset, scrollBarH, #matches, MAX_VISIBLE_ROWS, 20, "vertical")
        sasl.gl.drawRectangle(scrollBarX + 1, scrollBarY + thumbY, SCROLLBAR_WIDTH - 2, thumbHeight, {0.4, 0.4, 0.5, 1})
    end
end

function draw()
    if not isVisible() then return end

    local pos = get(position)
    local parentW, parentH = pos[3], pos[4]

    -- Use gui_modal helpers for consistent dialog rendering
    layoutInfo = gui_modal_draw(
        parentW, parentH,
        DIALOG_WIDTH, DIALOG_HEIGHT,
        getTitle(),
        t("picker.btn.ok"),
        t("picker.btn.cancel")
    )

    -- Draw our custom content
    if layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        drawContent(c.x, c.y, c.w, c.h)
    end
end

function onMouseDown(component, mouseX, mouseY, button)
    if not isVisible() then return false end
    if button ~= MB_LEFT then return true end

    local state = navaid_picker_state
    local matches = state.matches or {}

    -- Check if click is within dialog bounds
    if layoutInfo and layoutInfo.dialog then
        local d = layoutInfo.dialog
        if not gui_modal_hitTest(mouseX, mouseY, d.x, d.y, d.w, d.h) then
            return true  -- Consume click but do nothing (block underlying UI)
        end
    end

    -- Check for button clicks using modal helper
    if layoutInfo and layoutInfo.dialog then
        local btn = gui_modal_hitTestButtons(mouseX, mouseY, layoutInfo.dialog.x, layoutInfo.dialog.y, layoutInfo.dialog.w)
        if btn == "ok" then
            confirmSelection()
            return true
        elseif btn == "cancel" then
            cancelSelection()
            return true
        end
    end

    -- Handle content area clicks
    if layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        local relX = mouseX - c.x
        local relY = mouseY - c.y

        if relX >= 0 and relX <= c.w and relY >= 0 and relY <= c.h then
            -- List area bounds (relative to content)
            local listTop = c.h - LIST_TOP_MARGIN
            local listBottom = listTop - (MAX_VISIBLE_ROWS * ROW_HEIGHT)
            local listH = MAX_VISIBLE_ROWS * ROW_HEIGHT

            -- Check for scrollbar drag/click
            if #matches > MAX_VISIBLE_ROWS then
                local scrollBarX = c.w - 15
                local scrollBarY = listBottom

                if relX >= scrollBarX - 5 and relX <= scrollBarX + SCROLLBAR_WIDTH + 5 and
                   relY >= scrollBarY and relY <= scrollBarY + listH then
                    local localY = relY - scrollBarY
                    local thumbY, thumbHeight = gui_scrollbar_thumbPos(state.scrollOffset or 0, listH, #matches, MAX_VISIBLE_ROWS, 20, "vertical")

                    if localY >= thumbY and localY <= thumbY + thumbHeight then
                        gui_scrollbar_startDrag(scrollbarState, localY, state.scrollOffset or 0)
                    else
                        local newOffset = gui_scrollbar_offsetForClick(localY, listH, #matches, MAX_VISIBLE_ROWS, "vertical")
                        state.scrollOffset = math.floor(newOffset + 0.5)
                    end
                    return true
                end
            end

            -- Check for row clicks in list area
            if relX >= 5 and relX <= c.w - 5 and relY >= listBottom and relY < listTop then
                local rowIndex = math.floor((listTop - relY) / ROW_HEIGHT) + 1
                local actualIndex = rowIndex + (state.scrollOffset or 0)
                if actualIndex >= 1 and actualIndex <= #matches then
                    state.selectedIndex = actualIndex
                end
                return true
            end
        end
    end

    return true  -- Always consume clicks when dialog is active
end

function onMouseMove(component, mouseX, mouseY, button)
    if not isVisible() then return false end
    if not scrollbarState.dragging then return false end

    local state = navaid_picker_state
    local matches = state.matches or {}
    if #matches <= MAX_VISIBLE_ROWS then
        gui_scrollbar_stopDrag(scrollbarState)
        return false
    end

    if layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        local relY = mouseY - c.y

        local listTop = c.h - LIST_TOP_MARGIN
        local listBottom = listTop - (MAX_VISIBLE_ROWS * ROW_HEIGHT)
        local listH = MAX_VISIBLE_ROWS * ROW_HEIGHT

        local localY = relY - listBottom
        local newOffset = gui_scrollbar_dragOffset(scrollbarState, localY, listH, #matches, MAX_VISIBLE_ROWS, 20, "vertical")
        if newOffset ~= nil then
            state.scrollOffset = math.floor(newOffset + 0.5)
        end
    end
    return true
end

function onMouseUp(component, mouseX, mouseY, button)
    if button == MB_LEFT and scrollbarState.dragging then
        gui_scrollbar_stopDrag(scrollbarState)
        return true
    end
    return false
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if not isVisible() then return false end

    local state = navaid_picker_state
    local matches = state.matches or {}
    local maxScroll = math.max(0, #matches - MAX_VISIBLE_ROWS)

    state.scrollOffset = math.max(0, math.min(maxScroll, (state.scrollOffset or 0) - value))
    return true
end

function onKeyDown(component, char, key, shDown, ctrlDown, altOptDown)
    if not isVisible() then return false end

    local state = navaid_picker_state
    local matches = state.matches or {}

    -- Arrow key navigation
    if key == SASL_KEY_UP or key == SASL_VK_UP then
        state.selectedIndex = math.max(1, state.selectedIndex - 1)
        -- Scroll to keep selection visible
        if state.selectedIndex <= state.scrollOffset then
            state.scrollOffset = state.selectedIndex - 1
        end
        return true
    elseif key == SASL_KEY_DOWN or key == SASL_VK_DOWN then
        state.selectedIndex = math.min(#matches, state.selectedIndex + 1)
        -- Scroll to keep selection visible
        if state.selectedIndex > state.scrollOffset + MAX_VISIBLE_ROWS then
            state.scrollOffset = state.selectedIndex - MAX_VISIBLE_ROWS
        end
        return true
    end

    -- Use modal helper for Enter/Escape handling
    local action = gui_modal_handleKey(key)
    if action == "confirm" then
        confirmSelection()
        return true
    elseif action == "cancel" then
        cancelSelection()
        return true
    end

    return true  -- Consume all keys when dialog is active
end

components = {}
