-- editor_simbrief_summary.lua: Modal dialog for SimBrief OFP import summary
-- Uses gui_modal helper functions for consistent dialog behavior
-- Accesses globals: simbrief_summary_state

local DIALOG_WIDTH = 620
local DIALOG_HEIGHT = 430
local layoutInfo = nil

local function isVisible()
    return simbrief_summary_state and simbrief_summary_state.active == true
end

local function closeDialog()
    if simbrief_summary_state then
        simbrief_summary_state.active = false
    end
end

local function drawContent(x, y, w, h)
    local state = simbrief_summary_state
    if not state then
        return
    end

    local lines = state.lines or {}
    local lineHeight = 14
    local maxLines = math.max(1, math.floor((h - 14) / lineHeight))
    local startY = y + h - 16

    for i = 1, math.min(#lines, maxLines) do
        local line = tostring(lines[i] or "")
        local color = { 0.88, 0.90, 0.94, 1 }
        if string.match(line, "^%- ") then
            color = { 0.96, 0.80, 0.40, 1 }
        elseif string.match(line, "IMPORTED$") or string.match(line, "ИМПОРТИРОВАН") then
            color = { 0.42, 0.80, 0.52, 1 }
        elseif string.match(line, "NOT IMPORTED$") or string.match(line, "НЕ ИМПОРТИРОВАН") then
            color = { 0.88, 0.48, 0.30, 1 }
        elseif line == "" then
            color = { 0, 0, 0, 0 }
        end

        sasl.gl.drawText(avia_font, x + 14, startY - (i - 1) * lineHeight,
            line, 11, false, false, TEXT_ALIGN_LEFT, color)
    end
end

function draw()
    if not isVisible() then
        return
    end

    local pos = get(position)
    local parentW, parentH = pos[3], pos[4]

    layoutInfo = gui_modal_draw(
        parentW, parentH,
        DIALOG_WIDTH, DIALOG_HEIGHT,
        simbrief_summary_state.title or "",
        "OK",
        nil
    )

    if layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        drawContent(c.x, c.y, c.w, c.h)
    end
end

function onMouseDown(component, mouseX, mouseY, button)
    if not isVisible() then return false end
    if button ~= MB_LEFT then return true end

    if layoutInfo and layoutInfo.dialog then
        local d = layoutInfo.dialog
        if not gui_modal_hitTest(mouseX, mouseY, d.x, d.y, d.w, d.h) then
            return true
        end
    end

    if layoutInfo and layoutInfo.dialog then
        local btn = gui_modal_hitTestButtons(mouseX, mouseY, layoutInfo.dialog.x, layoutInfo.dialog.y,
            layoutInfo.dialog.w, layoutInfo.buttons)
        if btn == "ok" then
            closeDialog()
            return true
        end
    end

    return true
end

function onKeyDown(component, char, key, shDown, ctrlDown, altOptDown)
    if not isVisible() then return false end

    local action = gui_modal_handleKey(key)
    if action == "confirm" or action == "cancel" then
        closeDialog()
        return true
    end

    return true
end

components = {}
