--------------------------------------------------------------------------------
-- Flight Planner Map - toolbar, projection widget and layers panel
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- The on-map chrome, driven by config.toolbar_items / proj_widget / *_layers. These
-- draw functions also populate the hit-target rects in state.lua (toolbar_state.btn_rects,
-- proj_widget.state.rects, layers_panel_state.item_rects) that input.lua reads on click.
--
-- drawToolbar / hitTestToolbar / handleToolbarClick : the tool/toggle/momentary buttons
--   (buttons are icon textures from config.toolbar_icon_files, vector fallback if missing).
-- drawProjectionWidget / hitTestProjectionWidget : the projection selector.
-- drawLayersPanel : the expandable layer on/off list (shown when the "layers" toggle is on).
--------------------------------------------------------------------------------


--- Check whether a toolbar button should render as "active"
function isToolbarButtonActive(item)
    if item.mode == "tool" then
        return toolbar_state.active_tool == item.id
    elseif item.mode == "toggle" then
        return toolbar_state.toggles[item.id] == true
    end
    return false
end

--- Hit-test toolbar buttons. Returns item or nil.
function hitTestToolbar(mx, my)
    for _, item in ipairs(toolbar_items) do
        local r = toolbar_state.btn_rects[item.id]
        if r and mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h then
            return item
        end
    end
end

--- Handle a toolbar button click
function handleToolbarClick(item)
    if item.mode == "tool" then
        toolbar_state.active_tool = item.id
    elseif item.mode == "toggle" then
        toolbar_state.toggles[item.id] = not toolbar_state.toggles[item.id]
        if item.id == "layers" and not toolbar_state.toggles.layers then
            closeHyperbolicChartDropdown()
        end
        if item.id == "grid_toggle" then
            invalidateMapCaches({ "grid" })
        elseif item.id == "ref_meridian" then
            invalidateMapCaches({ "layer:base" })
        end
    elseif item.mode == "momentary" then
        -- Momentary actions
        if item.id == "zoom_in" then
            setMapRange(map_view.range_km / 1.5)
        elseif item.id == "zoom_out" then
            setMapRange(map_view.range_km * 1.5)
        elseif item.id == "center_route" then
            centerMapOnRoute()
        elseif item.id == "center_aircraft" then
            centerMapOnAircraft()
        end
    end
end

function closeHyperbolicChartDropdown()
    local dropdown = layers_panel_state.dropdown
    dropdown.key = false
    dropdown.rect = false
    dropdown.item_rects = {}
    dropdown.scroll = 1
    dropdown.hovered_row = false
end

function toggleHyperbolicChartDropdown(key)
    local dropdown = layers_panel_state.dropdown
    if dropdown.key == key then
        closeHyperbolicChartDropdown()
    else
        dropdown.key = key
        dropdown.rect = false
        dropdown.item_rects = {}
        dropdown.scroll = 1
        dropdown.hovered_row = false
    end
end

function drawToolbarIconTexture(icon_id, cx, cy, box_w, box_h, color)
    local icon_tex = toolbar_icon_textures[icon_id]
    if not icon_tex then
        return false
    end

    local icon_size = math.max(16, math.min(box_w, box_h) - TOOLBAR_ICON_DRAW_PADDING * 2)
    local icon_x = cx - icon_size / 2
    local icon_y = cy - icon_size / 2

    -- Icons are black outlines; tint to white and keep alpha from current UI state.
    sasl.gl.drawTexture(icon_tex, icon_x, icon_y, icon_size, icon_size, { 1.0, 1.0, 1.0, 1.0 })
    return true
end

-- Pan: four-arrow cross
toolbar_icon_funcs["pan"]           = function(cx, cy, r, color)
    local s = r * 0.8
    local ah = r * 0.3 -- arrowhead size
    -- Horizontal arrow
    sasl.gl.drawLine(cx - s, cy, cx + s, cy, color)
    -- Right arrowhead
    sasl.gl.drawLine(cx + s, cy, cx + s - ah, cy + ah * 0.7, color)
    sasl.gl.drawLine(cx + s, cy, cx + s - ah, cy - ah * 0.7, color)
    -- Left arrowhead
    sasl.gl.drawLine(cx - s, cy, cx - s + ah, cy + ah * 0.7, color)
    sasl.gl.drawLine(cx - s, cy, cx - s + ah, cy - ah * 0.7, color)
    -- Vertical arrow
    sasl.gl.drawLine(cx, cy - s, cx, cy + s, color)
    -- Up arrowhead
    sasl.gl.drawLine(cx, cy + s, cx + ah * 0.7, cy + s - ah, color)
    sasl.gl.drawLine(cx, cy + s, cx - ah * 0.7, cy + s - ah, color)
    -- Down arrowhead
    sasl.gl.drawLine(cx, cy - s, cx + ah * 0.7, cy - s + ah, color)
    sasl.gl.drawLine(cx, cy - s, cx - ah * 0.7, cy - s + ah, color)
end

-- Zoom in: magnifier with +
toolbar_icon_funcs["zoom_in"]       = function(cx, cy, r, color)
    local lr = r * 0.5 -- lens radius
    sasl.gl.drawCircle(cx - r * 0.15, cy + r * 0.15, lr, false, color)
    -- Handle
    local hx = cx - r * 0.15 + lr * 0.707
    local hy = cy + r * 0.15 - lr * 0.707
    sasl.gl.drawLine(hx, hy, hx + r * 0.4, hy - r * 0.4, color)
    -- Plus sign inside lens
    local ps = lr * 0.5
    sasl.gl.drawLine(cx - r * 0.15 - ps, cy + r * 0.15, cx - r * 0.15 + ps, cy + r * 0.15, color)
    sasl.gl.drawLine(cx - r * 0.15, cy + r * 0.15 - ps, cx - r * 0.15, cy + r * 0.15 + ps, color)
end

-- Zoom out: magnifier with -
toolbar_icon_funcs["zoom_out"]      = function(cx, cy, r, color)
    local lr = r * 0.5
    sasl.gl.drawCircle(cx - r * 0.15, cy + r * 0.15, lr, false, color)
    local hx = cx - r * 0.15 + lr * 0.707
    local hy = cy + r * 0.15 - lr * 0.707
    sasl.gl.drawLine(hx, hy, hx + r * 0.4, hy - r * 0.4, color)
    -- Minus sign inside lens
    local ps = lr * 0.5
    sasl.gl.drawLine(cx - r * 0.15 - ps, cy + r * 0.15, cx - r * 0.15 + ps, cy + r * 0.15, color)
end

-- Add waypoint: circle with +
toolbar_icon_funcs["add_waypoint"]  = function(cx, cy, r, color)
    local cr = r * 0.55
    sasl.gl.drawCircle(cx, cy, cr, false, color)
    local ps = cr * 0.55
    sasl.gl.drawLine(cx - ps, cy, cx + ps, cy, color)
    sasl.gl.drawLine(cx, cy - ps, cx, cy + ps, color)
end

-- Snap waypoint: magnet icon
toolbar_icon_funcs["snap_waypoint"] = function(cx, cy, r, color)
    local w = r * 0.95
    local h = r * 1.15
    local leg_w = w * 0.28
    local gap = w * 0.22
    local inner_w = gap
    local outer_w = gap + leg_w * 2
    local top_y = cy + h * 0.35
    local bottom_y = cy - h * 0.45
    local left_outer_x = cx - outer_w * 0.5
    local right_outer_x = cx + outer_w * 0.5
    local left_inner_x = cx - inner_w * 0.5
    local right_inner_x = cx + inner_w * 0.5

    -- Outer U shape
    sasl.gl.drawLine(left_outer_x, bottom_y, left_outer_x, top_y, color)
    sasl.gl.drawLine(right_outer_x, bottom_y, right_outer_x, top_y, color)
    sasl.gl.drawLine(left_outer_x, top_y, right_outer_x, top_y, color)

    -- Inner cutout
    local inner_top_y = top_y - h * 0.32
    sasl.gl.drawLine(left_inner_x, bottom_y, left_inner_x, inner_top_y, color)
    sasl.gl.drawLine(right_inner_x, bottom_y, right_inner_x, inner_top_y, color)
    sasl.gl.drawLine(left_inner_x, inner_top_y, right_inner_x, inner_top_y, color)

    -- Pole tips
    local pole_h = h * 0.12
    sasl.gl.drawLine(left_outer_x, bottom_y, left_outer_x + leg_w, bottom_y, color)
    sasl.gl.drawLine(left_outer_x, bottom_y - pole_h, left_outer_x + leg_w, bottom_y - pole_h, color)
    sasl.gl.drawLine(right_outer_x - leg_w, bottom_y, right_outer_x, bottom_y, color)
    sasl.gl.drawLine(right_outer_x - leg_w, bottom_y - pole_h, right_outer_x, bottom_y - pole_h, color)
end

-- Measure: ruler line with ticks
toolbar_icon_funcs["measure"]       = function(cx, cy, r, color)
    local s = r * 0.8
    -- Diagonal line
    sasl.gl.drawLine(cx - s, cy - s * 0.6, cx + s, cy + s * 0.6, color)
    -- Ticks along the line
    local dx = s * 2 / 4
    local dy = s * 1.2 / 4
    for i = 0, 4 do
        local tx = cx - s + dx * i
        local ty = cy - s * 0.6 + dy * i
        -- Perpendicular tick
        local tick = r * 0.2
        sasl.gl.drawLine(tx - tick * 0.5, ty + tick, tx + tick * 0.5, ty - tick, color)
    end
end

-- Protractor: arc with angle lines
toolbar_icon_funcs["angles"]        = function(cx, cy, r, color)
    local rr = r * 0.75
    local steps = 12
    local arc = {}
    for i = 0, steps do
        local a = math.rad(180 - (180 * i / steps)) -- upper semicircle
        table.insert(arc, cx + math.cos(a) * rr)
        table.insert(arc, cy + math.sin(a) * rr)
    end
    sasl.gl.drawPolyLine(arc, color)

    -- Baseline
    sasl.gl.drawLine(cx - rr, cy, cx + rr, cy, color)

    -- Center tick
    sasl.gl.drawLine(cx, cy, cx, cy + rr * 0.35, color)

    -- Side ticks
    local tick_ang = math.rad(60)
    local tx1 = cx + math.cos(tick_ang) * rr
    local ty1 = cy + math.sin(tick_ang) * rr
    sasl.gl.drawLine(tx1, ty1, tx1, ty1 - rr * 0.2, color)
    local tx2 = cx + math.cos(-tick_ang) * rr
    local ty2 = cy + math.sin(-tick_ang) * rr
    sasl.gl.drawLine(tx2, ty2, tx2, ty2 - rr * 0.2, color)
end

-- Free angles: two rays with a small arc
toolbar_icon_funcs["angles_free"]   = function(cx, cy, r, color)
    local arm = r * 0.75
    sasl.gl.drawLine(cx, cy, cx - arm * 0.8, cy + arm * 0.2, color)
    sasl.gl.drawLine(cx, cy, cx + arm * 0.4, cy + arm, color)
    sasl.gl.drawArc(cx, cy, r * 0.55, math.rad(20), math.rad(70), 10, color)
end

-- Protractor (bearing rose): circle with ticks
toolbar_icon_funcs["protractor"]    = function(cx, cy, r, color)
    local rr = r * 0.7
    sasl.gl.drawCircle(cx, cy, rr, false, color)
    -- Cardinal ticks
    sasl.gl.drawLine(cx, cy + rr, cx, cy + rr - r * 0.3, color)
    sasl.gl.drawLine(cx + rr, cy, cx + rr - r * 0.3, cy, color)
    sasl.gl.drawLine(cx, cy - rr, cx, cy - rr + r * 0.3, color)
    sasl.gl.drawLine(cx - rr, cy, cx - rr + r * 0.3, cy, color)
end

-- White alpha masks in projections.png, indexed independently of button order.
local projectionIconCell = { mercator = 0, equatorial = 1, polar = 2, perspective = 3, start = 4, grid = 5 }

function drawProjectionIcon(icon_id, cx, cy, r, color)
    local strip = toolbar_icon_textures.projections
    local cell = projectionIconCell[icon_id]
    if strip and cell then
        local size = 16
        sasl.gl.drawTexturePart(strip, cx - size / 2, cy - size / 2, size, size,
            cell * size, 0, size, size, color)
        return
    end

    -- Vector fallback if the texture is unavailable.
    if icon_id == "mercator" then
        local w = r * 1.0
        local h = r * 0.75
        sasl.gl.drawFrame(cx - w, cy - h, w * 2, h * 2, color)
        sasl.gl.drawLine(cx - w * 0.5, cy - h, cx - w * 0.5, cy + h, color)
        sasl.gl.drawLine(cx + w * 0.5, cy - h, cx + w * 0.5, cy + h, color)
        sasl.gl.drawLine(cx - w, cy, cx + w, cy, color)
    elseif icon_id == "equatorial" then
        local rr = r * 0.9
        sasl.gl.drawCircle(cx, cy, rr, false, color)
        sasl.gl.drawLine(cx - rr, cy, cx + rr, cy, color)
    elseif icon_id == "polar" then
        local rr = r * 0.9
        sasl.gl.drawCircle(cx, cy, rr, false, color)
        sasl.gl.drawLine(cx, cy, cx, cy + rr, color)
        sasl.gl.drawLine(cx - rr * 0.4, cy + rr * 0.6, cx + rr * 0.4, cy + rr * 0.6, color)
    elseif icon_id == "start" then
        local s = r * 0.9
        sasl.gl.drawTriangle(cx, cy + s, cx - s * 0.6, cy - s * 0.2, cx + s * 0.6, cy - s * 0.2, color)
        sasl.gl.drawCircle(cx, cy - s * 0.35, s * 0.2, true, color)
    elseif icon_id == "grid" then
        local w = r * 1.0
        local h = r * 0.9
        sasl.gl.drawFrame(cx - w, cy - h, w * 2, h * 2, color)
        sasl.gl.drawLine(cx - w * 0.5, cy - h, cx - w * 0.5, cy + h, color)
        sasl.gl.drawLine(cx, cy - h, cx, cy + h, color)
        sasl.gl.drawLine(cx + w * 0.5, cy - h, cx + w * 0.5, cy + h, color)
    elseif icon_id == "perspective" then
        -- Globe with satellite/eye view indicator
        local rr = r * 0.75
        sasl.gl.drawCircle(cx, cy - r * 0.1, rr, false, color)
        -- Horizon line (slightly curved appearance)
        sasl.gl.drawLine(cx - rr * 0.7, cy - r * 0.1, cx + rr * 0.7, cy - r * 0.1, color)
        -- Satellite/viewpoint above
        local sat_y = cy + r * 0.7
        sasl.gl.drawCircle(cx, sat_y, r * 0.2, true, color)
        -- View lines from satellite to globe edges
        sasl.gl.drawLine(cx, sat_y - r * 0.2, cx - rr * 0.5, cy - r * 0.1 + rr * 0.6, color)
        sasl.gl.drawLine(cx, sat_y - r * 0.2, cx + rr * 0.5, cy - r * 0.1 + rr * 0.6, color)
    end
end

-- Center route: frame with crosshair
toolbar_icon_funcs["center_route"]    = function(cx, cy, r, color)
    local s = r * 0.65
    sasl.gl.drawFrame(cx - s, cy - s, s * 2, s * 2, color)
    -- Crosshair
    local ch = r * 0.35
    sasl.gl.drawLine(cx - ch, cy, cx + ch, cy, color)
    sasl.gl.drawLine(cx, cy - ch, cx, cy + ch, color)
end

-- Center aircraft: triangle in circle
toolbar_icon_funcs["center_aircraft"] = function(cx, cy, r, color)
    local cr = r * 0.7
    sasl.gl.drawCircle(cx, cy, cr, false, color)
    -- Triangle pointing up (aircraft symbol)
    local ts = r * 0.45
    sasl.gl.drawTriangle(cx, cy + ts, cx - ts * 0.7, cy - ts * 0.5, cx + ts * 0.7, cy - ts * 0.5, color)
end

-- Layers: stacked rectangles
toolbar_icon_funcs["layers"]          = function(cx, cy, r, color)
    local rw = r * 1.0
    local rh = r * 0.3
    local gap = r * 0.35
    -- Bottom rectangle
    sasl.gl.drawFrame(cx - rw * 0.5, cy - gap - rh * 0.5, rw, rh, color)
    -- Middle rectangle
    sasl.gl.drawFrame(cx - rw * 0.5, cy - rh * 0.5, rw, rh, color)
    -- Top rectangle
    sasl.gl.drawFrame(cx - rw * 0.5, cy + gap - rh * 0.5, rw, rh, color)
end

-- Grid toggle: hash grid (#)
toolbar_icon_funcs["grid_toggle"]     = function(cx, cy, r, color)
    local s = r * 0.65
    local g = s * 0.35
    -- Two vertical lines
    sasl.gl.drawLine(cx - g, cy - s, cx - g, cy + s, color)
    sasl.gl.drawLine(cx + g, cy - s, cx + g, cy + s, color)
    -- Two horizontal lines
    sasl.gl.drawLine(cx - s, cy - g, cx + s, cy - g, color)
    sasl.gl.drawLine(cx - s, cy + g, cx + s, cy + g, color)
end

-- Reference meridian: vertical line with center mark
toolbar_icon_funcs["ref_meridian"]    = function(cx, cy, r, color)
    local h = r * 1.1
    sasl.gl.drawLine(cx, cy - h, cx, cy + h, color)
    sasl.gl.drawCircle(cx, cy, r * 0.18, false, color)
end



-- MARK: TOOLBAR
--------------------------------------------------------------------------------
-- Toolbar Drawing
--------------------------------------------------------------------------------
function toolbarBlend(a, b, amount, alpha)
    if type(blendColors) == "function" then
        local mixed = blendColors(a, b, amount)
        if alpha ~= nil then
            mixed[4] = alpha
        end
        return mixed
    end
    a = a or { 0, 0, 0, 1 }
    b = b or { 1, 1, 1, 1 }
    amount = math.max(0, math.min(1, amount or 0))
    return {
        a[1] + (b[1] - a[1]) * amount,
        a[2] + (b[2] - a[2]) * amount,
        a[3] + (b[3] - a[3]) * amount,
        alpha ~= nil and alpha or ((a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * amount),
    }
end

function toolbarWithAlpha(color, alpha)
    color = color or { 1, 1, 1, 1 }
    return { color[1], color[2], color[3], alpha ~= nil and alpha or color[4] or 1 }
end

function toolbarPalette()
    local active_theme = type(getTheme) == "function" and getTheme() or theme
    local colors = active_theme and active_theme.colors or {}
    local accent = colors.value or ((W8 and W8.ACCENT) or { 0.153, 0.565, 0.820, 1 })
    local background = colors.background or { 0.12, 0.14, 0.16, 1 }
    local panel = colors.panel or { 0.10, 0.12, 0.14, 1 }
    local border = colors.border or { 0.35, 0.40, 0.45, 1 }
    local button = colors.button or {}
    local text = colors.text or { 0.9, 0.95, 1.0, 1 }
    local label = colors.label or { 0.75, 0.80, 0.85, 1 }

    return {
        bg = toolbarWithAlpha(background, 0.85),
        btn = toolbarWithAlpha(button.normal or { 0.18, 0.22, 0.26, 1 }, 0.90),
        hover = toolbarWithAlpha(button.hover or toolbarBlend(button.normal or panel, accent, 0.10, 1), 0.95),
        pressed = toolbarWithAlpha(button.pressed or toolbarBlend(button.normal or panel, accent, 0.20, 1), 0.95),
        active = toolbarWithAlpha(toolbarBlend(button.normal or panel, accent, 0.34, 1), 0.95),
        active_bar = toolbarWithAlpha(accent, 1.0),
        icon = toolbarWithAlpha(label, 1.0),
        icon_act = toolbarWithAlpha(text, 1.0),
        border = toolbarWithAlpha(toolbarBlend(border, accent, 0.18, 1), 0.70),
        tooltip_bg = toolbarWithAlpha(panel, 0.92),
        layers_bg = toolbarWithAlpha(panel, 0.90),
        subheader = toolbarWithAlpha(toolbarBlend(label, text, 0.22, 1), 0.80),
    }
end

--- Draw the vertical toolbar on the right edge of the map
function drawToolbar(x, y, w, h)
    local palette = toolbarPalette()
    local btn_total = TOOLBAR_BTN_SIZE + TOOLBAR_BTN_MARGIN

    -- Position: right edge, vertically centered (chrome_layout.lua)
    local tb = getMapChromeLayout(x, y, w, h).toolbar
    local tb_x, tb_y, toolbar_w, toolbar_h = tb.x, tb.y, tb.w, tb.h

    -- Background panel
    sasl.gl.drawRectangle(tb_x, tb_y, toolbar_w, toolbar_h, palette.bg)
    sasl.gl.drawFrame(tb_x, tb_y, toolbar_w, toolbar_h, palette.border)

    -- Clear button rects for this frame
    toolbar_state.btn_rects = {}

    -- Draw buttons top-to-bottom
    local hovered_btn_rect = nil
    local hovered_btn_item = nil

    for i, item in ipairs(toolbar_items) do
        local btn_x = tb_x + TOOLBAR_PADDING
        local btn_y = tb_y + toolbar_h - TOOLBAR_PADDING - i * btn_total + TOOLBAR_BTN_MARGIN
        local btn_w = TOOLBAR_BTN_SIZE
        local btn_h = TOOLBAR_BTN_SIZE

        -- Store rect for hit testing
        toolbar_state.btn_rects[item.id] = { x = btn_x, y = btn_y, w = btn_w, h = btn_h }

        -- Determine button visual state
        local is_active = isToolbarButtonActive(item)
        local is_hovered = (toolbar_state.hovered_id == item.id)
        local is_pressed = (toolbar_state.pressed_id == item.id)

        -- Background color
        local bg_color = palette.btn
        if is_pressed then
            bg_color = palette.pressed
        elseif is_active then
            bg_color = palette.active
        elseif is_hovered then
            bg_color = palette.hover
        end

        sasl.gl.drawRectangle(btn_x, btn_y, btn_w, btn_h, bg_color)

        -- Hover border
        if is_hovered then
            sasl.gl.drawFrame(btn_x, btn_y, btn_w, btn_h, palette.active_bar)
            hovered_btn_rect = toolbar_state.btn_rects[item.id]
            hovered_btn_item = item
        end

        -- Draw icon
        local icon_cx = btn_x + btn_w / 2
        local icon_cy = btn_y + btn_h / 2
        local icon_r = btn_w * 0.40
        local icon_color = is_active and palette.icon_act or palette.icon

        if not drawToolbarIconTexture(item.icon, icon_cx, icon_cy, btn_w, btn_h, icon_color) then
            local draw_fn = toolbar_icon_funcs[item.icon]
            if draw_fn then
                draw_fn(icon_cx, icon_cy, icon_r, icon_color)
            end
        end
    end

    -- Draw tooltip for hovered button (positioned to the left)
    if hovered_btn_item and toolbar_state.tooltip_text then
        local tip = layoutMapTooltip(nil, toolbar_state.tooltip_text, math.min(CHROME_TOOLTIP_MAX_W, w - 16))
        local tip_x = math.max(x + 2, hovered_btn_rect.x - tip.w - 4)
        local tip_y = hovered_btn_rect.y + (TOOLBAR_BTN_SIZE - tip.h) / 2
        drawMapTooltip(tip, tip_x, tip_y, {
            bg = palette.tooltip_bg,
            border = palette.border,
            title = palette.icon_act,
            text = palette.icon,
        })
    end
end

function hitTestProjectionWidget(mx, my, x, y, w, h)
    local dx, dy = mx - x, my - y
    for i, r in ipairs(proj_widget.state.rects) do
        if dx >= r.x and dx <= r.x + r.w and dy >= r.y and dy <= r.y + r.h then
            return i
        end
    end
    return nil
end

function drawProjectionWidget(x, y, w, h)
    local wx, wy, ww, wh = getProjectionWidgetRect(x, y, w, h)
    sasl.gl.drawRectangle(wx, wy, ww, wh, proj_widget.colors.bg)
    sasl.gl.drawFrame(wx, wy, ww, wh, proj_widget.colors.border)

    for i, choice in ipairs(proj_widget.choices) do
        local r = proj_widget.state.rects[i]
        local bx, by = wx + r.x, wy + r.y
        local is_active = isProjectionChoiceActive(choice)
        local is_hover = (proj_widget.state.hovered_index == i)
        if is_active then
            sasl.gl.drawRectangle(bx, by, r.w, r.h, proj_widget.colors.active)
        elseif is_hover then
            sasl.gl.drawRectangle(bx, by, r.w, r.h, proj_widget.colors.hover)
        end
        local icon_color = is_active and proj_widget.colors.active_icon or proj_widget.colors.icon
        local cx = bx + proj_widget.seg_w / 2
        local cy = by + r.h / 2
        drawProjectionIcon(choice.icon, cx, cy, r.h * 0.35, icon_color)
        if choice.grid_ref then
            drawMapText(font, bx + (proj_widget.seg_w + r.w) / 2 - 1, cy - 4,
                choice.grid_ref:upper(), 7, false, false, TEXT_ALIGN_CENTER, icon_color)
        end
    end

    -- Tooltip: title + wrapped description, stacked above the hint line so it never
    -- covers the widget it describes. Layout is cached until the hovered text changes.
    local state = proj_widget.state
    if state.hovered_index and state.tooltip_text then
        local slot = getMapChromeLayout(x, y, w, h).proj_tip
        local cache_key = tostring(state.tooltip_title) .. "|" .. state.tooltip_text .. "|" .. slot.max_w
        if state.tip_key ~= cache_key then
            state.tip_key = cache_key
            state.tip_layout = layoutMapTooltip(state.tooltip_title, state.tooltip_text, slot.max_w)
        end
        local tip = state.tip_layout
        drawMapTooltip(tip, slot.right - tip.w, slot.bottom, {
            bg = proj_widget.colors.tooltip_bg,
            border = proj_widget.colors.border,
            title = proj_widget.colors.active_icon,
            text = proj_widget.colors.icon,
        })
    end
end

-- Draw layers panel (Vector layers + navaids)
function drawLayersPanel(x, y, w, h)
    local palette = toolbarPalette()
    if not toolbar_state.toggles.layers then
        layers_panel_state.item_rects = {}
        closeHyperbolicChartDropdown()
        return
    end

    local panel_w = 180
    local row_h = 16
    local header_h = 18
    local pad = 8

    local items = {}
    local function layerLabel(layer, enabled)
        if enabled then
            if layer.i18n_on then
                return t(layer.i18n_on)
            end
            return layer.label_on or layer.id
        end
        if layer.i18n_off then
            return t(layer.i18n_off)
        end
        return layer.label_off or layer.id
    end
    table.insert(items, { kind = "header", text = t("map.toolbar.layers") })
    table.insert(items, { kind = "subheader", text = t("map.layers.routes") })
    for _, layer in ipairs(route_layers) do
        table.insert(items, {
            kind = "toggle",
            key = "route:" .. layer.id,
            enabled = layer.enabled,
            label_on = layerLabel(layer, true),
            label_off = layerLabel(layer, false),
        })
    end
    table.insert(items, { kind = "subheader", text = "Airport" })
    for _, layer in ipairs(airport_surface_layers) do
        table.insert(items, {
            kind = "toggle",
            key = "apt:" .. layer.id,
            enabled = layer.enabled,
            label_on = layerLabel(layer, true),
            label_off = layerLabel(layer, false),
        })
    end
    table.insert(items, { kind = "subheader", text = "NOTAMs" })
    for _, layer in ipairs(notam_layers) do
        table.insert(items, {
            kind = "toggle",
            key = "notam:" .. layer.id,
            enabled = layer.enabled,
            label_on = layerLabel(layer, true),
            label_off = layerLabel(layer, false),
        })
    end
    table.insert(items, { kind = "subheader", text = t("map.layers.vector") })
    for _, layer in ipairs(vector_layers) do
        table.insert(items, {
            kind = "toggle",
            key = "geo:" .. layer.id,
            enabled = layer.enabled,
            label_on = layerLabel(layer, true),
            label_off = layerLabel(layer, false),
        })
    end
    table.insert(items, { kind = "subheader", text = t("map.layers.navaids") })
    for _, layer in ipairs(navaid_layers) do
        table.insert(items, {
            kind = "toggle",
            key = "nav:" .. layer.id,
            enabled = layer.enabled,
            label_on = layerLabel(layer, true),
            label_off = layerLabel(layer, false),
        })
    end
    table.insert(items, { kind = "subheader", text = t("map.layers.hyperbolic") })
    local chart_selector_keys = {
        omega_grid = "omega",
        alpha_grid = "alpha",
        loran_grid = "loran",
        chayka_grid = "chayka",
    }
    for _, layer in ipairs(hyperbolic_layers) do
        table.insert(items, {
            kind = "toggle",
            key = "hyp:" .. layer.id,
            enabled = layer.enabled,
            label_on = layerLabel(layer, true),
            label_off = layerLabel(layer, false),
        })
        local selector_key = chart_selector_keys[layer.id]
        if selector_key and layer.enabled then
            table.insert(items, {
                kind = "selector",
                key = "hypsel:" .. selector_key,
                text = hyperbolicChartSelectorLabel(selector_key),
            })
        end
    end
    table.insert(items, { kind = "subheader", text = t("map.layers.airways") })
    for _, layer in ipairs(airway_layers) do
        table.insert(items, {
            kind = "toggle",
            key = "awy:" .. layer.id,
            enabled = layer.enabled,
            label_on = layerLabel(layer, true),
            label_off = layerLabel(layer, false),
        })
    end
    for _, layer in ipairs(fra_layers) do
        table.insert(items, {
            kind = "toggle",
            key = "fra:" .. layer.id,
            enabled = layer.enabled,
            label_on = layerLabel(layer, true),
            label_off = layerLabel(layer, false),
        })
    end

    local panel_h = pad * 2 + header_h + (#items - 1) * row_h
    -- Takes the legend's top-left slot (the legend hides while this panel is open).
    local chrome = getMapChromeLayout(x, y, w, h)
    local panel_x = chrome.legend.x
    local panel_y = chrome.top_left_y - panel_h

    sasl.gl.drawRectangle(panel_x, panel_y, panel_w, panel_h, palette.layers_bg)
    sasl.gl.drawFrame(panel_x, panel_y, panel_w, panel_h, palette.border)

    layers_panel_state.item_rects = {}

    local cursor_y = panel_y + panel_h - pad - header_h
    for _, item in ipairs(items) do
        if item.kind == "header" then
            drawMapText(font, panel_x + 8, panel_y + panel_h - pad - 12, item.text, 10, false, false,
                TEXT_ALIGN_LEFT, palette.icon_act)
        elseif item.kind == "subheader" then
            drawMapText(font, panel_x + 8, cursor_y, item.text, 9, false, false, TEXT_ALIGN_LEFT,
                palette.subheader)
            cursor_y = cursor_y - row_h
        elseif item.kind == "toggle" then
            local label = item.enabled and item.label_on or item.label_off
            local box_x = panel_x + 8
            local box_y = cursor_y - 2
            local box_s = 10
            sasl.gl.drawFrame(box_x, box_y, box_s, box_s, palette.border)
            if item.enabled then
                sasl.gl.drawLine(box_x + 2, box_y + 5, box_x + 4, box_y + 2, palette.icon_act)
                sasl.gl.drawLine(box_x + 4, box_y + 2, box_x + 8, box_y + 8, palette.icon_act)
            end
            drawMapText(font, box_x + 14, cursor_y, label, 9, false, false, TEXT_ALIGN_LEFT,
                palette.icon)

            layers_panel_state.item_rects[item.key] = { x = panel_x, y = cursor_y - 2, w = panel_w, h = row_h }
            cursor_y = cursor_y - row_h
        elseif item.kind == "selector" then
            drawMapText(font, panel_x + 20, cursor_y, item.text .. "  v", 9, false, false,
                TEXT_ALIGN_LEFT, palette.subheader)
            layers_panel_state.item_rects[item.key] = { x = panel_x, y = cursor_y - 2, w = panel_w, h = row_h }
            cursor_y = cursor_y - row_h
        end
    end

    local dropdown = layers_panel_state.dropdown
    if dropdown.key then
        local anchor = layers_panel_state.item_rects["hypsel:" .. dropdown.key]
        if not anchor then
            closeHyperbolicChartDropdown()
            return
        end

        local model = getHyperbolicChartDropdownModel(dropdown.key)
        local dropdown_w = 220
        local dropdown_row_h = 17
        local visible_rows = math.min(12, #model.rows)
        local dropdown_h = visible_rows * dropdown_row_h + 4
        local max_scroll = math.max(1, #model.rows - visible_rows + 1)
        dropdown.scroll = math.max(1, math.min(max_scroll, dropdown.scroll or 1))

        local dropdown_x = panel_x + panel_w + 4
        if dropdown_x + dropdown_w > x + w - 8 then
            dropdown_x = math.max(x + 8, x + w - dropdown_w - 8)
        end
        local dropdown_y = anchor.y + anchor.h - dropdown_h
        dropdown_y = math.max(y + 8, math.min(y + h - dropdown_h - 8, dropdown_y))
        dropdown.rect = { x = dropdown_x, y = dropdown_y, w = dropdown_w, h = dropdown_h }
        dropdown.item_rects = {}

        sasl.gl.drawRectangle(dropdown_x, dropdown_y, dropdown_w, dropdown_h, palette.layers_bg)
        sasl.gl.drawFrame(dropdown_x, dropdown_y, dropdown_w, dropdown_h, palette.border)
        local content_w = #model.rows > visible_rows and dropdown_w - 10 or dropdown_w
        for slot = 1, visible_rows do
            local row_index = dropdown.scroll + slot - 1
            local row = model.rows[row_index]
            if row then
                local row_y = dropdown_y + dropdown_h - 2 - slot * dropdown_row_h
                if dropdown.hovered_row == row_index and not row.disabled then
                    sasl.gl.drawRectangle(dropdown_x + 2, row_y, content_w - 4, dropdown_row_h,
                        palette.hover)
                end
                local fg = row.disabled and toolbarWithAlpha(palette.icon, 0.32) or palette.icon
                local box_x = dropdown_x + 8
                local box_y = row_y + 3
                sasl.gl.drawFrame(box_x, box_y, 10, 10, row.disabled and toolbarWithAlpha(palette.border, 0.35) or
                    palette.border)
                if row.checked then
                    sasl.gl.drawLine(box_x + 2, box_y + 5, box_x + 4, box_y + 2, palette.icon_act)
                    sasl.gl.drawLine(box_x + 4, box_y + 2, box_x + 8, box_y + 8, palette.icon_act)
                end
                local row_label = row.label
                if #row_label > 31 then row_label = row_label:sub(1, 28) .. "..." end
                drawMapText(font, box_x + 16, row_y + 5, row_label, 9, false, false,
                    TEXT_ALIGN_LEFT, fg)
                dropdown.item_rects[row_index] = {
                    x = dropdown_x + 2,
                    y = row_y,
                    w = content_w - 4,
                    h = dropdown_row_h,
                    row = row,
                    model = model,
                }
            end
        end

        if #model.rows > visible_rows then
            local track_x = dropdown_x + dropdown_w - 7
            local track_y = dropdown_y + 3
            local track_h = dropdown_h - 6
            sasl.gl.drawRectangle(track_x, track_y, 4, track_h, toolbarWithAlpha(palette.border, 0.35))
            local thumb_h = math.max(12, track_h * visible_rows / #model.rows)
            local progress = max_scroll > 1 and (dropdown.scroll - 1) / (max_scroll - 1) or 0
            local thumb_y = track_y + (track_h - thumb_h) * (1 - progress)
            sasl.gl.drawRectangle(track_x, thumb_y, 4, thumb_h, palette.icon)
        end
    end
end
