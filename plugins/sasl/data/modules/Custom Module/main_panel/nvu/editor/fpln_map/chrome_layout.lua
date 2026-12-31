--------------------------------------------------------------------------------
-- Flight Planner Map - on-map chrome layout and legend
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- The single source of truth for where screen-space chrome sits on the map, so the
-- draw code (render.lua chrome RT + live overlays), hit tests (input.lua) and panels
-- (ui.lua) can never drift apart again. Four corner zones, each stacked from its corner
-- inwards; nothing is placed by magic offsets elsewhere:
--
--   top-left     : busy indicator, then the legend (or the layers panel, which replaces it)
--   top-right    : true / magnetic compass rose, then the feature info card
--   right edge   : toolbar (ui.lua, vertically centred)
--   bottom-left  : scale bar, reset-view button
--   bottom-centre: active measuring tool's usage hint
--   bottom-right : projection widget, rotation / view hint above it
--
-- The legend is data-driven: one row per enabled route/navaid layer, drawn with the same
-- symbol functions and colours the map uses. Rows for layers hidden at the current range
-- are dimmed rather than removed, so the legend doesn't jump while zooming.
--------------------------------------------------------------------------------

CHROME_MARGIN          = 8
CHROME_TEXT_SIZE       = 10 -- chrome labels (drawMapText size)
CHROME_HINT_SIZE       = 9
CHROME_BUSY_SIZE       = 24
CHROME_RESET_W         = 110
CHROME_RESET_H         = 18
LEGEND_MIN_W           = 110
LEGEND_HEADER_H        = 18
LEGEND_ROW_H           = 14
LEGEND_PAD             = 6
LEGEND_ICON_X          = 12 -- symbol centre from the legend's left edge
LEGEND_TEXT_X          = 26
LEGEND_TEXT_SIZE       = 9
LEGEND_DIM_ALPHA       = 0.35

-- Legend rows for navaid layers, by navaid type (i18n key for the row label).
local NAVAID_LEGEND_KEYS = {
    [NAV_AIRPORT] = "map.legend.airport",
    [NAV_VOR] = "map.legend.vor",
    [NAV_NDB] = "map.legend.ndb",
    [NAV_FIX] = "map.legend.fix",
    [NAV_RSBN] = "map.legend.rsbn",
    [NAV_VLF_ALPHA] = "map.legend.alpha",
    [NAV_VLF_OMEGA] = "map.legend.omega",
}

local legend_cache = { key = false, rows = {}, w = LEGEND_MIN_W }

local function routeLayerOn(id)
    local layer = getRouteLayer(id)
    return layer ~= nil and layer.enabled == true
end

-- Signature of everything the legend depends on (language, enabled layers, which layers
-- the current range hides). Cheap; part of the chrome RT key.
function buildLegendKey()
    local parts = { t("map.legend") }
    for _, id in ipairs({ "fpln_route", "nvu_route" }) do
        parts[#parts + 1] = routeLayerOn(id) and "1" or "0"
    end
    for _, layer in ipairs(navaid_layers) do
        local hidden = layer.maxRangeKm and map_view.range_km > layer.maxRangeKm
        parts[#parts + 1] = (layer.enabled and (hidden and "d" or "1") or "0")
    end
    return table.concat(parts, "|")
end

--- Legend rows: { kind, label, color, nav_type?, radius?, dim }.
function getLegendRows()
    local key = buildLegendKey()
    if legend_cache.key == key then
        return legend_cache.rows, legend_cache.w
    end

    local rows = {}
    if routeLayerOn("fpln_route") then
        rows[#rows + 1] = { kind = "first_wpt", label = t("map.legend.origin"), color = ROUTE_COLOR_FIRST_WPT }
        rows[#rows + 1] = { kind = "waypoint", label = t("map.legend.waypoint"), color = ROUTE_COLOR_WAYPOINT }
        rows[#rows + 1] = { kind = "line", label = t("map.legend.route"), color = ROUTE_COLOR_LINE }
    end
    if routeLayerOn("nvu_route") then
        rows[#rows + 1] = { kind = "line", label = t("map.legend.nvu_route"), color = NVU_ROUTE_COLOR }
    end
    rows[#rows + 1] = { kind = "aircraft", label = t("map.legend.aircraft"), color = theme.colors.warning }
    for _, layer in ipairs(navaid_layers) do
        local legend_key = NAVAID_LEGEND_KEYS[layer.type]
        if layer.enabled and legend_key then
            rows[#rows + 1] = {
                kind = "navaid",
                nav_type = layer.type,
                label = t(legend_key),
                color = layer.color,
                radius = math.min(5, (layer.pointRadius or 3) * 1.25),
                dim = layer.maxRangeKm ~= nil and map_view.range_km > layer.maxRangeKm,
            }
        end
    end

    local text_w = sasl.gl.measureText(font, t("map.legend"), CHROME_TEXT_SIZE * 1.5, false, false)
    for _, row in ipairs(rows) do
        text_w = math.max(text_w, sasl.gl.measureText(font, row.label, LEGEND_TEXT_SIZE * 1.5, false, false))
    end
    legend_cache.key = key
    legend_cache.rows = rows
    legend_cache.w = math.max(LEGEND_MIN_W, math.ceil(LEGEND_TEXT_X + text_w + LEGEND_PAD))
    return rows, legend_cache.w
end

function getProjectionWidgetSize()
    -- Keep icon-only and labelled buttons on the same layout for drawing and hit tests.
    local state = proj_widget.state
    if not state.width then
        local x = proj_widget.pad
        for i, choice in ipairs(proj_widget.choices) do
            local w = choice.width or proj_widget.seg_w
            state.rects[i] = { x = x, y = proj_widget.pad, w = w, h = proj_widget.seg_h }
            x = x + w + proj_widget.gap
        end
        state.width = x - proj_widget.gap + proj_widget.pad
    end
    return state.width, proj_widget.pad * 2 + proj_widget.seg_h
end

--- Chrome rects for a map viewport. Rects are { x, y, w, h }; text anchors are
-- { x, y } baselines (align noted per field).
function getMapChromeLayout(x, y, w, h)
    local m = CHROME_MARGIN
    local top = y + h
    local L = {}

    -- Top-left
    L.busy = { x = x + m, y = top - m - CHROME_BUSY_SIZE, w = CHROME_BUSY_SIZE, h = CHROME_BUSY_SIZE }
    L.top_left_y = L.busy.y - 6 -- legend / layers panel hang from here
    local rows, legend_w = getLegendRows()
    local legend_h = LEGEND_HEADER_H + #rows * LEGEND_ROW_H + LEGEND_PAD
    L.legend = { x = x + m, y = L.top_left_y - legend_h, w = legend_w, h = legend_h, rows = rows }

    -- Bottom-left, stacked upwards
    L.scale = { x = x + m, y = y + m + 2 }                  -- bar line, label above it
    L.reset = { x = x + m, y = y + m + 28, w = CHROME_RESET_W, h = CHROME_RESET_H }

    -- Bottom-right, stacked upwards
    local pw, ph = getProjectionWidgetSize()
    L.proj = { x = x + w - pw - m, y = y + m, w = pw, h = ph }
    L.hint = { x = x + w - m, y = L.proj.y + ph + 6 }       -- right-aligned

    -- Bottom-centre: measuring-tool hint (text centred on x), between scale and widget.
    L.tool_hint = { x = x + w / 2, y = y + m + 4 }
    -- Right edge: toolbar column (same geometry as ui.lua drawToolbar).
    local btn_total = TOOLBAR_BTN_SIZE + TOOLBAR_BTN_MARGIN
    local tb_h = TOOLBAR_PADDING * 2 + #toolbar_items * btn_total - TOOLBAR_BTN_MARGIN
    local tb_w = TOOLBAR_BTN_SIZE + TOOLBAR_PADDING * 2
    L.toolbar = { x = x + w - tb_w - TOOLBAR_RIGHT_MARGIN, y = y + (h - tb_h) / 2, w = tb_w, h = tb_h }

    -- Short maps lack headroom above the toolbar. Move the rose just to its left.
    local diameter = 88
    local right = x + w - m
    if top - m - diameter < L.toolbar.y + tb_h + m then right = L.toolbar.x - m end
    L.rose = { x = right - diameter, y = top - m - diameter, w = diameter, h = diameter }

    -- Projection tooltip: bottom just above the hint line, right-aligned to the map edge,
    -- or to the toolbar's left side so the toolbar (drawn later) never covers it.
    local tip_right = math.min(x + w - m, L.toolbar.x - 6)
    L.proj_tip = { right = tip_right, bottom = L.hint.y + 16,
        max_w = math.min(CHROME_TOOLTIP_MAX_W, tip_right - x - m) }
    return L
end

-- The rose is live because panning changes both meridian convergence and variation.
local rose_bg = { 0.05, 0.07, 0.09, 0.90 }
local rose_tick = { 0.39, 0.48, 0.55, 1 }

function drawNorthRose(rect, true_deg, mag_deg)
    local radius = rect.w / 2
    local cx, cy = rect.x + radius, rect.y + radius
    sasl.gl.drawCircle(cx, cy, radius, true, rose_bg)
    sasl.gl.drawCircle(cx, cy, radius, false, theme.colors.border)
    for i = 0, 23 do
        local angle = math.rad(true_deg + i * 15)
        local dx, dy = math.sin(angle), math.cos(angle)
        local major = i % 6 == 0
        local inner = radius - (major and 5 or 3)
        sasl.gl.drawLine(cx + dx * inner, cy + dy * inner, cx + dx * (radius - 1), cy + dy * (radius - 1),
            major and theme.colors.label or rose_tick)
        if major and i ~= 0 then
            sasl.gl.drawTriangle(cx + dx * 22, cy + dy * 22, cx - dy * 3, cy + dx * 3,
                cx + dy * 3, cy - dx * 3, rose_tick)
        end
    end

    local function needle(deg, length, color, label, label_deg)
        local a, b = math.rad(deg), math.rad(label_deg)
        local dx, dy = math.sin(a), math.cos(a)
        local tx, ty = cx + length * dx, cy + length * dy
        local bx, by = tx - 8 * dx, ty - 8 * dy
        sasl.gl.drawWideLine(cx, cy, bx, by, 2, color)
        sasl.gl.drawTriangle(tx, ty, bx - 4 * dy, by + 4 * dx, bx + 4 * dy, by - 4 * dx, color)
        local lx, ly = math.sin(b), math.cos(b)
        if deg ~= label_deg then
            sasl.gl.drawLine(tx, ty, cx + 27 * lx, cy + 27 * ly, color)
        end
        drawMapText(font, cx + 33 * lx, cy + 33 * ly - 5, label, 10, false, false, TEXT_ALIGN_CENTER, color)
    end

    -- Keep both tips visible at zero variation. Only the label moves when they converge.
    local delta = (mag_deg - true_deg + 180) % 360 - 180
    local mag_label = mag_deg
    if math.abs(delta) < 27 then mag_label = true_deg + (delta < 0 and -27 or 27) end
    needle(true_deg, 26, TOOL_TRUE_COLOR, t("map.info.true"), true_deg)
    needle(mag_deg, 18, TOOL_MAG_COLOR, t("map.info.mag"), mag_label)
    sasl.gl.drawCircle(cx, cy, 3, true, theme.colors.text)
    sasl.gl.drawCircle(cx, cy, 1.5, true, rose_bg)
end

--------------------------------------------------------------------------------
-- Tooltips
--------------------------------------------------------------------------------

CHROME_TOOLTIP_SIZE    = 9
CHROME_TOOLTIP_PAD     = 6
CHROME_TOOLTIP_MAX_W   = 380

local function textWidth(text, size)
    return sasl.gl.measureText(font, text, size * 1.5, false, false)
end

--- Word-wrap text (honouring explicit \n) to max_w px at drawMapText size `size`.
-- Splits on spaces only, so UTF-8 words are never cut.
function wrapMapText(text, size, max_w)
    local out = {}
    for para in (text .. "\n"):gmatch("([^\n]*)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            local candidate = line == "" and word or (line .. " " .. word)
            if line ~= "" and textWidth(candidate, size) > max_w then
                out[#out + 1] = line
                line = word
            else
                line = candidate
            end
        end
        if line ~= "" then
            out[#out + 1] = line
        end
    end
    return out
end

--- Lay out a tooltip box: optional title line + wrapped body. Returns
-- { w, h, lines = { { text, title } } } sized for drawMapTooltip.
function layoutMapTooltip(title, body, max_w)
    local size = CHROME_TOOLTIP_SIZE
    local pad = CHROME_TOOLTIP_PAD
    local inner = max_w - pad * 2
    local lines = {}
    if title and title ~= "" then
        for _, l in ipairs(wrapMapText(title, size, inner)) do
            lines[#lines + 1] = { text = l, title = true }
        end
    end
    if body and body ~= "" then
        for _, l in ipairs(wrapMapText(body, size, inner)) do
            lines[#lines + 1] = { text = l }
        end
    end
    local w = 0
    for _, l in ipairs(lines) do
        w = math.max(w, textWidth(l.text, size))
    end
    local line_h = math.ceil(size * 1.5) + 2
    return { w = math.ceil(w) + pad * 2, h = #lines * line_h + pad * 2 - 2, line_h = line_h, lines = lines }
end

--- Draw a laid-out tooltip with its bottom-left corner at (bx, by).
function drawMapTooltip(tip, bx, by, colors)
    local pad = CHROME_TOOLTIP_PAD
    sasl.gl.drawRectangle(bx, by, tip.w, tip.h, colors.bg)
    sasl.gl.drawFrame(bx, by, tip.w, tip.h, colors.border)
    local baseline = by + tip.h - pad - tip.line_h + 4
    for _, l in ipairs(tip.lines) do
        drawMapText(font, bx + pad, baseline, l.text, CHROME_TOOLTIP_SIZE, false, false, TEXT_ALIGN_LEFT,
            l.title and colors.title or colors.text)
        baseline = baseline - tip.line_h
    end
end

local function drawLegendSymbol(row, cx, cy)
    local color = row.color
    if row.dim then
        color = { color[1], color[2], color[3], (color[4] or 1) * LEGEND_DIM_ALPHA }
    end
    if row.kind == "first_wpt" then
        sasl.gl.drawCircle(cx, cy, 5, false, color)
        sasl.gl.drawCircle(cx, cy, 2, true, color)
    elseif row.kind == "waypoint" then
        sasl.gl.drawCircle(cx, cy, 4, false, color)
        sasl.gl.drawCircle(cx, cy, 2, true, color)
    elseif row.kind == "line" then
        sasl.gl.drawWideLine(cx - 7, cy, cx + 7, cy, 2, color)
    elseif row.kind == "aircraft" then
        sasl.gl.drawTriangle(cx, cy + 5, cx - 4, cy - 4, cx + 4, cy - 4, color)
    elseif row.kind == "navaid" then
        drawNavaidSymbol(row.nav_type, cx, cy, row.radius, color)
    end
end

--- Draw the legend into rect L.legend (from getMapChromeLayout).
function drawMapLegend(rect)
    sasl.gl.drawRectangle(rect.x, rect.y, rect.w, rect.h, { 0.05, 0.07, 0.09, 0.85 })
    sasl.gl.drawFrame(rect.x, rect.y, rect.w, rect.h, theme.colors.border)
    drawMapText(font, rect.x + rect.w / 2, rect.y + rect.h - LEGEND_HEADER_H + 5, t("map.legend"),
        CHROME_TEXT_SIZE, false, false, TEXT_ALIGN_CENTER, theme.colors.label)

    local row_top = rect.y + rect.h - LEGEND_HEADER_H
    for i, row in ipairs(rect.rows) do
        local cy = row_top - (i - 0.5) * LEGEND_ROW_H
        drawLegendSymbol(row, rect.x + LEGEND_ICON_X, cy)
        local text_color = theme.colors.text
        if row.dim then
            text_color = { text_color[1], text_color[2], text_color[3], (text_color[4] or 1) * LEGEND_DIM_ALPHA }
        end
        drawMapText(font, rect.x + LEGEND_TEXT_X, cy - 4, row.label, LEGEND_TEXT_SIZE, false, false,
            TEXT_ALIGN_LEFT, text_color)
    end
end
