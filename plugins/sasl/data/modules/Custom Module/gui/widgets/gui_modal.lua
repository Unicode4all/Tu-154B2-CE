-- gui_modal.lua: Modal dialog helper functions and base component for the Tu-154 GUI framework
-- Provides reusable modal dialog functionality that other components can extend
--
-- Pattern 1: Use as a standalone component (for simple dialogs)
--   gui_modal {
--       position = {0, 0, parentWidth, parentHeight},
--       state = myState,  -- { active = bool, ... }
--       width = 400,
--       height = 300,
--       title = "My Dialog",
--       renderContent = function(state, x, y, w, h) end,
--       onConfirm = function(state) end,
--       onCancel = function(state) end,
--   }
--
-- Pattern 2: Use helper functions in custom component (for complex dialogs)
--   local modal = require_modal_helpers()  -- or just use the global functions
--   function draw()
--       if not myState.active then return end
--       gui_modal_drawOverlay(parentW, parentH)
--       local x, y = gui_modal_centerDialog(parentW, parentH, dialogW, dialogH)
--       gui_modal_drawDialog(x, y, dialogW, dialogH, "Title")
--       gui_modal_drawButtons(x, y, dialogW, "OK", "Cancel")
--       -- Custom content drawing
--   end

-- Layout constants (exported globally)
GUI_MODAL_HEADER_HEIGHT = 32
GUI_MODAL_FOOTER_HEIGHT = 44
GUI_MODAL_BUTTON_WIDTH = 96
GUI_MODAL_BUTTON_HEIGHT = 26
GUI_MODAL_BUTTON_GAP = 12

-- Colors (local)
local OVERLAY_COLOR = {0, 0, 0, 0.6}
local DIALOG_BG = {0.12, 0.12, 0.18, 1}
local DIALOG_BORDER = {0.5, 0.5, 0.7, 1}
local HEADER_BG = {0.18, 0.22, 0.32, 1}
local TITLE_COLOR = {1, 1, 0.8, 1}
local BTN_OK_BG = {0.2, 0.5, 0.3, 1}
local BTN_OK_BORDER = {0.4, 0.7, 0.5, 1}
local BTN_CANCEL_BG = {0.5, 0.3, 0.2, 1}
local BTN_CANCEL_BORDER = {0.7, 0.5, 0.4, 1}
local BTN_TEXT = {1, 1, 1, 1}

local function modalTheme()
    if type(getTheme) ~= "function" then
        return nil, nil
    end
    local theme = getTheme()
    return theme, theme and theme.colors and theme.colors.modal or nil
end

-- ============================================
-- HELPER FUNCTIONS (for use in custom components)
-- ============================================

-- Draw dimmed overlay over entire parent area
function gui_modal_drawOverlay(parentW, parentH, color)
    local _, modal = modalTheme()
    sasl.gl.drawRectangle(0, 0, parentW, parentH, color or (modal and modal.overlay) or OVERLAY_COLOR)
end

-- Calculate centered dialog position
function gui_modal_centerDialog(parentW, parentH, dialogW, dialogH)
    local x = (parentW - dialogW) / 2
    local y = (parentH - dialogH) / 2
    return x, y
end

-- Draw dialog background with border
function gui_modal_drawDialogBg(x, y, w, h, bgColor, borderColor)
    local theme, modal = modalTheme()
    local bg = bgColor or (modal and modal.background) or DIALOG_BG
    local border = borderColor or (modal and modal.border) or DIALOG_BORDER
    if type(gui_drawRoundedRect) == "function" then
        gui_drawRoundedRect(x, y, w, h, 5, bg)
        gui_drawRoundedFrame(x, y, w, h, 5, border)
    else
        sasl.gl.drawRectangle(x, y, w, h, bg)
        sasl.gl.drawFrame(x, y, w, h, border)
    end
    sasl.gl.drawRectangle(x, y + h - 1, w, 1, (theme and theme.colors and theme.colors.line and theme.colors.line.subtle) or border)
end

-- Draw dialog title bar
function gui_modal_drawTitleBar(x, y, w, h, title, bgColor, textColor)
    if not title or title == "" then return end
    local theme, modal = modalTheme()
    local headerH = GUI_MODAL_HEADER_HEIGHT
    sasl.gl.drawRectangle(x, y + h - headerH, w, headerH, bgColor or (modal and modal.header) or HEADER_BG)
    sasl.gl.drawRectangle(x, y + h - headerH, w, 1, (theme and theme.colors and theme.colors.line and theme.colors.line.primary) or DIALOG_BORDER)
    sasl.gl.drawRectangle(x, y + h - headerH, w, 2, (theme and theme.colors and theme.colors.value) or DIALOG_BORDER)
    sasl.gl.drawText((theme and theme.fonts and theme.fonts.default) or avia_font, x + 12, y + h - 22, title, 13, false, false, TEXT_ALIGN_LEFT,
        textColor or (modal and modal.title) or TITLE_COLOR)
end

-- Draw OK/Cancel buttons, returns {ok=rect, cancel=rect} for hit testing
-- Either okText or cancelText can be nil to show only one button
function gui_modal_drawButtons(x, y, w, okText, cancelText)
    local theme, modal = modalTheme()
    local font = (theme and theme.fonts and theme.fonts.default) or avia_font
    local btnY = y + 10
    local btnW = GUI_MODAL_BUTTON_WIDTH
    local btnH = GUI_MODAL_BUTTON_HEIGHT
    local btnGap = GUI_MODAL_BUTTON_GAP

    local numButtons = (okText and 1 or 0) + (cancelText and 1 or 0)
    if numButtons == 0 then return {} end
    local totalW = numButtons * btnW + (numButtons > 1 and btnGap or 0)
    local btnStartX = x + (w - totalW) / 2

    local result = {}
    local nextX = btnStartX

    if okText then
        local okBg = (modal and modal.okBackground) or BTN_OK_BG
        local okBorder = (modal and modal.okBorder) or BTN_OK_BORDER
        if type(gui_drawRoundedRect) == "function" then
            gui_drawRoundedRect(nextX, btnY, btnW, btnH, 3, okBg)
            gui_drawRoundedFrame(nextX, btnY, btnW, btnH, 3, okBorder)
        else
            sasl.gl.drawRectangle(nextX, btnY, btnW, btnH, okBg)
            sasl.gl.drawFrame(nextX, btnY, btnW, btnH, okBorder)
        end
        sasl.gl.drawText(font, nextX + btnW/2, btnY + 7, okText, 12, false, false, TEXT_ALIGN_CENTER,
            (modal and modal.buttonText) or BTN_TEXT)
        result.ok = {x = nextX, y = btnY, w = btnW, h = btnH}
        nextX = nextX + btnW + btnGap
    end

    if cancelText then
        local cancelBg = (modal and modal.cancelBackground) or BTN_CANCEL_BG
        local cancelBorder = (modal and modal.cancelBorder) or BTN_CANCEL_BORDER
        if type(gui_drawRoundedRect) == "function" then
            gui_drawRoundedRect(nextX, btnY, btnW, btnH, 3, cancelBg)
            gui_drawRoundedFrame(nextX, btnY, btnW, btnH, 3, cancelBorder)
        else
            sasl.gl.drawRectangle(nextX, btnY, btnW, btnH, cancelBg)
            sasl.gl.drawFrame(nextX, btnY, btnW, btnH, cancelBorder)
        end
        sasl.gl.drawText(font, nextX + btnW/2, btnY + 7, cancelText, 12, false, false, TEXT_ALIGN_CENTER,
            (modal and modal.buttonText) or BTN_TEXT)
        result.cancel = {x = nextX, y = btnY, w = btnW, h = btnH}
    end

    return result
end

-- Check if a point is inside a rectangle
function gui_modal_hitTest(px, py, rx, ry, rw, rh)
    return px >= rx and px <= rx + rw and py >= ry and py <= ry + rh
end

-- Check if click is on OK or Cancel button, returns "ok", "cancel", or nil
-- Pass buttonRects from gui_modal_drawButtons or gui_modal_draw().buttons
-- Falls back to 2-button layout calculation if buttonRects is nil
function gui_modal_hitTestButtons(mouseX, mouseY, dialogX, dialogY, dialogW, buttonRects)
    local btnY = dialogY + 10
    local btnH = GUI_MODAL_BUTTON_HEIGHT

    if mouseY < btnY or mouseY > btnY + btnH then
        return nil
    end

    -- Use pre-computed button rects if available
    if buttonRects then
        if buttonRects.ok then
            local r = buttonRects.ok
            if mouseX >= r.x and mouseX <= r.x + r.w then return "ok" end
        end
        if buttonRects.cancel then
            local r = buttonRects.cancel
            if mouseX >= r.x and mouseX <= r.x + r.w then return "cancel" end
        end
        return nil
    end

    -- Fallback: assume 2-button layout
    local btnW = GUI_MODAL_BUTTON_WIDTH
    local btnGap = GUI_MODAL_BUTTON_GAP
    local btnStartX = dialogX + (dialogW - (2 * btnW + btnGap)) / 2
    local cancelX = btnStartX + btnW + btnGap

    if mouseX >= btnStartX and mouseX <= btnStartX + btnW then
        return "ok"
    elseif mouseX >= cancelX and mouseX <= cancelX + btnW then
        return "cancel"
    end
    return nil
end

-- Get content area dimensions (inside dialog, excluding header/footer)
function gui_modal_getContentArea(dialogX, dialogY, dialogW, dialogH, hasTitle, hasButtons)
    local contentX = dialogX
    local contentY = dialogY
    local contentW = dialogW
    local contentH = dialogH

    if hasButtons then
        contentY = contentY + GUI_MODAL_FOOTER_HEIGHT
        contentH = contentH - GUI_MODAL_FOOTER_HEIGHT
    end

    if hasTitle then
        contentH = contentH - GUI_MODAL_HEADER_HEIGHT
    end

    return contentX, contentY, contentW, contentH
end

-- Draw a complete modal dialog (convenience function combining all helpers)
-- Returns content area coordinates and button rects
function gui_modal_draw(parentW, parentH, dialogW, dialogH, title, okText, cancelText)
    -- Overlay
    gui_modal_drawOverlay(parentW, parentH)

    -- Center dialog
    local x, y = gui_modal_centerDialog(parentW, parentH, dialogW, dialogH)

    -- Dialog background
    gui_modal_drawDialogBg(x, y, dialogW, dialogH)

    -- Title bar
    gui_modal_drawTitleBar(x, y, dialogW, dialogH, title)

    -- Buttons
    local buttons = nil
    if okText or cancelText then
        buttons = gui_modal_drawButtons(x, y, dialogW, okText, cancelText)
    end

    -- Calculate content area
    local hasTitle = title and title ~= ""
    local hasButtons = okText or cancelText
    local cx, cy, cw, ch = gui_modal_getContentArea(x, y, dialogW, dialogH, hasTitle, hasButtons)

    return {
        dialog = {x = x, y = y, w = dialogW, h = dialogH},
        content = {x = cx, y = cy, w = cw, h = ch},
        buttons = buttons
    }
end

-- Handle keyboard for standard modal (Enter = confirm, Escape = cancel)
-- Returns "confirm", "cancel", or nil
function gui_modal_handleKey(key)
    if key == SASL_KEY_RETURN or key == SASL_VK_RETURN then
        return "confirm"
    elseif key == SASL_KEY_ESCAPE or key == SASL_VK_ESCAPE then
        return "cancel"
    end
    return nil
end

-- Export all helper functions globally
_G.gui_modal_drawOverlay = gui_modal_drawOverlay
_G.gui_modal_centerDialog = gui_modal_centerDialog
_G.gui_modal_drawDialogBg = gui_modal_drawDialogBg
_G.gui_modal_drawTitleBar = gui_modal_drawTitleBar
_G.gui_modal_drawButtons = gui_modal_drawButtons
_G.gui_modal_hitTest = gui_modal_hitTest
_G.gui_modal_hitTestButtons = gui_modal_hitTestButtons
_G.gui_modal_getContentArea = gui_modal_getContentArea
_G.gui_modal_draw = gui_modal_draw
_G.gui_modal_handleKey = gui_modal_handleKey

-- ============================================
-- SASL COMPONENT (for simple modal dialogs)
-- ============================================

defineProperty("state", nil)                  -- Modal state table { active = bool, ... }
defineProperty("width", 400)                  -- Dialog width
defineProperty("height", 300)                 -- Dialog height
defineProperty("title", "")                   -- Dialog title (string or function)
defineProperty("showButtons", true)           -- Show footer buttons
defineProperty("okText", "OK")                -- OK button text (string or function)
defineProperty("cancelText", "Cancel")        -- Cancel button text (string or function)
defineProperty("onConfirm", nil)              -- Confirm callback function(state)
defineProperty("onCancel", nil)               -- Cancel callback function(state)
defineProperty("renderContent", nil)          -- Custom content render function(state, x, y, w, h)
defineProperty("onContentKeyDown", nil)       -- Custom key handler (before modal handles Enter/Escape)
defineProperty("onContentMouseDown", nil)     -- Custom mouse handler for content area
defineProperty("onContentMouseMove", nil)     -- Custom mouse move handler
defineProperty("onContentMouseUp", nil)       -- Custom mouse up handler
defineProperty("onContentMouseWheel", nil)    -- Custom wheel handler

-- Check if modal is visible
local function isVisible()
    local st = get(state)
    return st and st.active == true
end

-- Get dynamic text value (handles both string and function)
local function getText(prop)
    local val = get(prop)
    if type(val) == "function" then
        return val()
    end
    return val or ""
end

-- SASL get() evaluates function arguments without parameters. Callbacks
-- need the modal state and (for rendering/input) the dialog coordinates.
local function modalCallback(prop)
    if type(prop) == "function" then return prop end
    return get(prop)
end

-- Confirm action
local function confirm()
    local st = get(state)
    local callback = modalCallback(onConfirm)
    if callback then
        callback(st)
    end
    if st then
        st.active = false
    end
end

-- Cancel action
local function cancel()
    local st = get(state)
    local callback = modalCallback(onCancel)
    if callback then
        callback(st)
    end
    if st then
        st.active = false
    end
end

-- Store layout info for event handlers
local layoutInfo = nil

function draw()
    if not isVisible() then return end

    local pos = get(position)
    local parentW, parentH = pos[3], pos[4]
    local dialogW = get(width)
    local dialogH = get(height)
    local titleText = getText(title)
    local hasButtons = get(showButtons)

    -- Draw modal using helper
    local okTxt = hasButtons and getText(okText) or nil
    local cancelTxt = hasButtons and getText(cancelText) or nil
    layoutInfo = gui_modal_draw(parentW, parentH, dialogW, dialogH, titleText, okTxt, cancelTxt)

    -- Custom content renderer
    local renderer = modalCallback(renderContent)
    if renderer and layoutInfo.content then
        local c = layoutInfo.content
        sasl.gl.setClipArea(c.x, c.y, c.w, c.h)
        renderer(get(state), c.x, c.y, c.w, c.h)
        sasl.gl.resetClipArea()
    end
end

function onMouseDown(component, mouseX, mouseY, button)
    if not isVisible() then return false end
    if button ~= MB_LEFT then return true end

    local st = get(state)

    -- Check if click is within dialog bounds
    if layoutInfo and layoutInfo.dialog then
        local d = layoutInfo.dialog
        if not gui_modal_hitTest(mouseX, mouseY, d.x, d.y, d.w, d.h) then
            return true  -- Consume click but do nothing (block underlying UI)
        end
    end

    -- Check button clicks
    if get(showButtons) and layoutInfo and layoutInfo.dialog then
        local btn = gui_modal_hitTestButtons(mouseX, mouseY, layoutInfo.dialog.x, layoutInfo.dialog.y, layoutInfo.dialog.w, layoutInfo.buttons)
        if btn == "ok" then
            confirm()
            return true
        elseif btn == "cancel" then
            cancel()
            return true
        end
    end

    -- Pass to custom handler for content area clicks
    local customHandler = modalCallback(onContentMouseDown)
    if customHandler and layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        local relX = mouseX - c.x
        local relY = mouseY - c.y
        if relX >= 0 and relX <= c.w and relY >= 0 and relY <= c.h then
            if customHandler(st, relX, relY, button, c.w, c.h) then
                return true
            end
        end
    end

    return true
end

function onMouseMove(component, mouseX, mouseY, button)
    if not isVisible() then return false end

    local customHandler = modalCallback(onContentMouseMove)
    if customHandler and layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        local relX = mouseX - c.x
        local relY = mouseY - c.y
        return customHandler(get(state), relX, relY, button, c.w, c.h)
    end

    return false
end

function onMouseUp(component, mouseX, mouseY, button)
    if not isVisible() then return false end

    local customHandler = modalCallback(onContentMouseUp)
    if customHandler and layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        local relX = mouseX - c.x
        local relY = mouseY - c.y
        return customHandler(get(state), relX, relY, button, c.w, c.h)
    end

    return false
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if not isVisible() then return false end

    local customHandler = modalCallback(onContentMouseWheel)
    if customHandler and layoutInfo and layoutInfo.content then
        local c = layoutInfo.content
        local relX = x - c.x
        local relY = y - c.y
        return customHandler(get(state), relX, relY, value, c.w, c.h)
    end

    return true
end

function onKeyDown(component, char, key, shDown, ctrlDown, altOptDown)
    if not isVisible() then return false end

    -- Custom key handler gets first chance (before modal handles Enter/Escape)
    local customHandler = modalCallback(onContentKeyDown)
    if customHandler then
        if customHandler(get(state), char, key, shDown, ctrlDown, altOptDown) then
            return true
        end
    end

    -- Handle standard modal keys
    local action = gui_modal_handleKey(key)
    if action == "confirm" then
        confirm()
        return true
    elseif action == "cancel" then
        cancel()
        return true
    end

    return true  -- Consume all keys when dialog is active
end

components = {}
