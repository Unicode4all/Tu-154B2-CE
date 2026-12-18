-- gui_scrollport.lua: Vertical scroll viewport for interactive SASL child components
--
-- Unlike gui_hscroll (which offsets children with a GL translate and therefore
-- breaks SASL mouse routing for interactive children), this widget keeps a STATIC
-- position rect. It clips drawing to that rect and owns a scroll offset + vertical
-- scrollbar. The consumer is responsible for positioning children in port-local,
-- bottom-left coordinates based on get(scrollOffset). Because the port rect is
-- static and children carry their real positions, SASL draws and hit-tests them
-- consistently, and input outside the port rect is not delivered to children.
--
-- Contract:
--   scrollOffset : shared property, content pixels scrolled DOWN from the top
--                  (0 = content top aligned with the port top). The port mutates
--                  it on wheel/scrollbar drag and clamps it; the consumer reads it.
--   contentHeight: total laid-out content height in pixels.

defineProperty("visible", true)          -- Boolean or function returning boolean
defineProperty("components", {})         -- Child components (positioned by consumer)
defineProperty("scrollOffset", 0)        -- Content px scrolled down from top
defineProperty("contentHeight", 0)       -- Total content height in px
defineProperty("scrollStep", 48)         -- Px per wheel tick
defineProperty("scrollbarWidth", 6)      -- Scrollbar track width in px
defineProperty("minThumb", 28)           -- Minimum thumb height

local dragging = false
local dragStartY = 0
local dragStartOffset = 0

local function resolveVisible()
    local vis = get(visible)
    if type(vis) == "function" then vis = vis() end
    return vis and true or false
end

local function maxOffset()
    local pos = get(position)
    return math.max(0, get(contentHeight) - pos[4])
end

local function clampOffset()
    local offset = get(scrollOffset)
    local mx = maxOffset()
    if offset < 0 then
        set(scrollOffset, 0)
    elseif offset > mx then
        set(scrollOffset, mx)
    end
end

local function hasScrollbar()
    return maxOffset() > 0
end

-- Thumb geometry in bottom-left coordinates.
-- Returns thumb bottom-y and thumb height.
local function thumbGeometry()
    local pos = get(position)
    local h = pos[4]
    local contentH = get(contentHeight)
    local thumbH = math.max(get(minThumb), h * h / contentH)
    thumbH = math.min(thumbH, h)
    local mx = maxOffset()
    local frac = mx > 0 and (get(scrollOffset) / mx) or 0
    local thumbY = (1 - frac) * (h - thumbH)
    return thumbY, thumbH
end

function draw()
    if not resolveVisible() then return end

    local pos = get(position)
    local w, h = pos[3], pos[4]

    -- Clip children to the viewport rect (mirrors gui_card's own clipping).
    sasl.gl.setClipArea(0, 0, w, h)
    drawAll(components)
    sasl.gl.resetClipArea()

    if not hasScrollbar() then return end

    local t = getTheme()
    local scrollColors = t.colors.scrollbar or {}
    local trackColor = scrollColors.track or t.colors.background or { 0, 0, 0, 0.25 }
    local thumbColor = dragging and (scrollColors.thumbHover or t.colors.border)
        or (scrollColors.thumb or t.colors.border or { 0.4, 0.5, 0.6, 1 })

    local sbw = get(scrollbarWidth)
    local x0 = w - sbw
    local thumbY, thumbH = thumbGeometry()

    sasl.gl.drawRectangle(x0, 0, sbw, h, trackColor)
    gui_drawRoundedRect(x0 + 1, thumbY + 1, sbw - 2, thumbH - 2, 2, thumbColor)
end

function update()
    clampOffset()
    updateAll(components)
end

local function onScrollbar(x)
    local pos = get(position)
    return hasScrollbar() and x >= pos[3] - get(scrollbarWidth)
end

function onMouseDown(component, x, y, button)
    if button ~= MB_LEFT or not onScrollbar(x) then return false end

    local pos = get(position)
    local h = pos[4]
    local thumbY, thumbH = thumbGeometry()

    if y >= thumbY and y <= thumbY + thumbH then
        dragging = true
        dragStartY = y
        dragStartOffset = get(scrollOffset)
    else
        -- Jump so the thumb centers on the click.
        local mx = maxOffset()
        local frac = 1 - gui_clamp((y - thumbH / 2) / math.max(1, h - thumbH), 0, 1)
        set(scrollOffset, frac * mx)
        clampOffset()
    end
    return true
end

function onMouseMove(component, x, y, button)
    if not dragging then return false end
    local pos = get(position)
    local h = pos[4]
    local _, thumbH = thumbGeometry()
    local mx = maxOffset()
    local range = math.max(1, h - thumbH)
    local dy = y - dragStartY
    set(scrollOffset, dragStartOffset - (dy / range) * mx)
    clampOffset()
    return true
end

function onMouseUp(component, x, y, button)
    if button == MB_LEFT and dragging then
        dragging = false
        return true
    end
    return false
end

function onMouseLeave()
    dragging = false
    return false
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if not hasScrollbar() then return false end
    set(scrollOffset, get(scrollOffset) - value * get(scrollStep))
    clampOffset()
    return true
end

components = get(components)
