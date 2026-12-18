-- gui_init.lua: Initialization for the Tu-154 GUI framework
-- Include this file to load the entire GUI framework and make widgets available
--
-- Usage:
--   In your module, add at the top:
--     include("gui/gui_init.lua")
--
--   This will:
--   - Load the theme system (getTheme, setTheme, getColor, etc.)
--   - Load drawing helpers (gui_drawPanel, gui_drawValue, etc.)
--   - Add the widgets directory to the search path
--   - Initialize the default font
--
--   Then you can use widgets like:
--     gui_button { position = {10, 10, 100, 30}, text = "Click me" }
--     gui_label { position = {10, 50, 200, 20}, text = "Hello", size = "large" }

-- Load theme system
include("gui/gui_theme.lua")

-- Load drawing helpers
include("gui/gui_helpers.lua")

-- Load modal dialog helpers (provides gui_modal_* functions)
include("gui/widgets/gui_modal.lua")

-- Add widgets directory to search path so widgets can be used by name
addSearchPath(moduleDirectory .. "/Custom Module/gui/widgets")
-- DIN is the primary EFB face: narrower, calmer and more appropriate for a
-- dense technical interface than the legacy Verdana default.
avia_font = sasl.gl.loadFont("DIN2014.otf")
-- Initialize default font
-- The avia_font global is typically set elsewhere in the codebase
-- This ensures the theme has a font reference
local function initGuiFont()
    if avia_font then
        setFont(avia_font)
    else
        -- Try to load AVIA.ttf if avia_font is not yet defined
        local font = sasl.gl.loadFont("DIN2014.otf")
        if font then
            setFont(font)
        end
    end
end

-- Call initialization
initGuiFont()

applyEfbDesignTheme()

-- Export globals for theme access
-- These are already defined in gui_theme.lua but we ensure they're available
_G.getTheme = getTheme
_G.setTheme = setTheme
_G.buildEfbDesignTheme = buildEfbDesignTheme
_G.applyEfbDesignTheme = applyEfbDesignTheme
_G.applyEfbDesignThemeFromW8 = applyEfbDesignThemeFromW8
_G.buildEfbMetroTheme = buildEfbMetroTheme
_G.applyEfbMetroTheme = applyEfbMetroTheme
_G.applyEfbMetroThemeFromW8 = applyEfbMetroThemeFromW8
_G.getColor = getColor
_G.getFontSize = getFontSize
_G.getFont = getFont
_G.setFont = setFont
_G.multiplyColor = multiplyColor
_G.blendColors = blendColors
_G.DefaultTheme = DefaultTheme

-- Export helper functions
_G.gui_drawFilledCircle = gui_drawFilledCircle
_G.gui_drawCircleOutline = gui_drawCircleOutline
_G.gui_drawPillShape = gui_drawPillShape
_G.gui_drawPanel = gui_drawPanel
_G.gui_drawValue = gui_drawValue
_G.gui_getStatusColor = gui_getStatusColor
_G.gui_drawSignalBar = gui_drawSignalBar
_G.gui_drawRoundedRect = gui_drawRoundedRect
_G.gui_drawRoundedFrame = gui_drawRoundedFrame
_G.gui_clamp = gui_clamp
_G.gui_lerp = gui_lerp
_G.gui_map = gui_map
_G.gui_scrollbar_state = gui_scrollbar_state
_G.gui_scrollbar_getMaxOffset = gui_scrollbar_getMaxOffset
_G.gui_scrollbar_calc = gui_scrollbar_calc
_G.gui_scrollbar_thumbPos = gui_scrollbar_thumbPos
_G.gui_scrollbar_offsetForClick = gui_scrollbar_offsetForClick
_G.gui_scrollbar_startDrag = gui_scrollbar_startDrag
_G.gui_scrollbar_stopDrag = gui_scrollbar_stopDrag
_G.gui_scrollbar_dragOffset = gui_scrollbar_dragOffset

-- Export arc drawing and tooltip helper functions
_G.gui_drawFilledArc = gui_drawFilledArc
_G.gui_tooltip_state = gui_tooltip_state
_G.gui_tooltip_show = gui_tooltip_show
_G.gui_tooltip_hide = gui_tooltip_hide
_G.gui_drawTooltip = gui_drawTooltip
_G.gui_fitTextSize = gui_fitTextSize

-- Export EFB page-style primitives
_G.GUI_EFB_HEADER_H = GUI_EFB_HEADER_H
_G.gui_utf8Upper = gui_utf8Upper
_G.gui_efbSectionHeader = gui_efbSectionHeader
_G.gui_efbChip = gui_efbChip
_G.gui_efbButtonColor = gui_efbButtonColor
_G.gui_efbTabTextColor = gui_efbTabTextColor
_G.gui_efbTableFrame = gui_efbTableFrame
_G.gui_efbTableRowDivider = gui_efbTableRowDivider

-- Export property helper functions for dynamic data binding
_G.createLegProperties = createLegProperties
_G.createFplnLegProperties = createFplnLegProperties
_G.createBoundProperty = createBoundProperty

-- Export modal dialog helper functions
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

-- Export modal layout constants
_G.GUI_MODAL_HEADER_HEIGHT = GUI_MODAL_HEADER_HEIGHT
_G.GUI_MODAL_FOOTER_HEIGHT = GUI_MODAL_FOOTER_HEIGHT
_G.GUI_MODAL_BUTTON_WIDTH = GUI_MODAL_BUTTON_WIDTH
_G.GUI_MODAL_BUTTON_HEIGHT = GUI_MODAL_BUTTON_HEIGHT
_G.GUI_MODAL_BUTTON_GAP = GUI_MODAL_BUTTON_GAP

-- Log initialization
logInfo("GUI Framework initialized")
