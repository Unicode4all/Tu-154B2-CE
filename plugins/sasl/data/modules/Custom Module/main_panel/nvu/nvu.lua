-- this is NVU main script
---@diagnostic disable: missing-fields
---@diagnostic disable: lowercase-global

CHART_MODE = true
-- Navplan for NVU. Used for PA-3 tablet for now
-- PA-3's enroute map is constructed from it

--avia_font = sasl.gl.loadFont("AVIA.ttf")

ISO_font = sasl.gl.loadFont("ISOCPEUR.ttf")
avia_font = ISO_font
pa3_path = sasl.getAircraftPath() .. "/pa3"

pa3_item = sasl.appendMenuItem(AIRCRAFT_MENU_ID, "NVU")
-- create menu
pa3_menu = sasl.createMenu("NVU", AIRCRAFT_MENU_ID, pa3_item)

_G.NVU_SHARED = _G.NVU_SHARED or {}
_G.NVU_SHARED.navplan_changed = _G.NVU_SHARED.navplan_changed or createProperty(1)
defineProperty("nvu_navplan_changed", _G.NVU_SHARED.navplan_changed)
nvu_navplan_changed = _G.NVU_SHARED.navplan_changed
nvu_navplan = _G.NVU_SHARED.navplan or {
    Name = "",
    ShortDesc = "",
    LongDesc = "",
    init_pos = nil, -- Initial position {lat, lon} for NVU calculations
    Legs = {
    }
}
_G.NVU_SHARED.navplan = nvu_navplan

PA3 = _G.NVU_SHARED.PA3 or {}
_G.NVU_SHARED.PA3 = PA3

addSearchPath(sasl.getXPlanePath() .. "/Resources/bitmaps/interface")
addSearchPath(sasl.getXPlanePath() .. "/Resources/bitmaps/interface11")

components = {

    nvu_panel {},
    nvu_logic {},
    virtual_navigator {},
    moving_map {
        --position = { 2242, 1144, 793, 900 }
        fbo = true,
        position = { 2050, 834, 2048, 2048 },
        PA3 = PA3
    },
}

-- The custom decoration draws inside the window. Reserve a strip above the
-- editor so its drag region and buttons never intercept planner tab clicks.
local width, height, title_height = 1800, 900, 28
local window_height = height + title_height
local title = "NVU Flight Plan Editor"
local close_img = sasl.gl.loadImage("floating_window@1.5x.png", 0, 28, 26, 26)
local popout_img = sasl.gl.loadImage("floating_window@1.5x.png", 27, 0, 28, 28)
local editor_window
local function title_button(x, y, w, h)
    if x < 0 or x > w or y < h - title_height or y > h then return end
    if x <= title_height then return "close" end
    if x >= w - title_height then return "popout" end
end

fpln_editor_size = createProperty({ width, height })
editor_window = contextWindow {
    name = title,
    position = { 40, 60, width, window_height },
    minimumSize = { width / 2, window_height / 2 },
    maximumSize = { width * 2, window_height * 2 },
    visible = false,
    noBackground = true,
    noDecore = false,
    customDecore = true,
    resizeProportional = true,
    savePosition = true,
    decoration = {
        headerHeight = 0,
        main = {
            draw = function(w, h)
                local bottom = h - title_height
                sasl.gl.drawRectangle(0, bottom, w, title_height, { 0.055, 0.078, 0.102, 1 })
                sasl.gl.drawRectangle(0, bottom, w, 1, { 0.184, 0.227, 0.275, 1 })
                sasl.gl.drawText(ISO_font, w / 2, bottom + 8, title, 16, false, false,
                    TEXT_ALIGN_CENTER, { 1, 1, 1, 1 })
                if not editor_window:isPoppedOut() then
                    sasl.gl.drawTexture(close_img, 4, bottom + 4, 20, 20, { 1, 1, 1, 1 })
                    sasl.gl.drawTexture(popout_img, w - 24, bottom + 4, 20, 20, { 1, 1, 1, 1 })
                end
            end,
            onMouseDown = function(x, y, w, h, button)
                if button ~= MB_LEFT or editor_window:isPoppedOut() then return false end
                local action = title_button(x, y, w, h)
                if action == "close" then
                    editor_window:setIsVisible(false)
                elseif action == "popout" then
                    editor_window:setMode(SASL_CW_MODE_POPOUT)
                else
                    return false
                end
                return true
            end,
        },
    },
    components = {
        fpln_editor {
            position = { 0, 0, width, height },
            isEditorWindowVisible = function() return editor_window:isVisible() end,
        },
    },
}
local open_editor = sasl.createCommand("tu154b2/custom/nvu/pa3/open_editor", "Open Flight Plan editor")
sasl.appendMenuItemWithCommand(pa3_menu, "Toggle Flight Plan Editor", open_editor)
sasl.registerCommandHandler(open_editor, 0, function(phase)
    if phase == SASL_COMMAND_END then
        editor_window:setIsVisible(not editor_window:isVisible())
    end
end)
