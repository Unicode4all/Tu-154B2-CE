--[[
    PA-3 airport chart drawing: renders a pa3_chart_model chart with sasl.gl.

    The model decides content and positions (chart px, origin bottom-left); this module only
    draws. Symbols follow the Russian AIP chart legend (GEN 2.3-8..10): VOR/DME rose with a
    square, stippled NDB ring, LOM/LMM ring with marker lens, FAF Maltese cross, ILS feather,
    framed navaid data boxes with Morse, MSAAT ring, dashed missed approach.
]]

local M = {}

local INK = { 0.04, 0.035, 0.03, 1 }
local PAPER = { 0.96, 0.94, 0.86, 1 }
local BOX_BG = { 0.98, 0.97, 0.92, 1 }
local SOFT = { 0.04, 0.035, 0.03, 0.55 }
local ALTERNATIVE = { 0.42, 0.39, 0.35, 1 }
local RIVER = { 0.16, 0.42, 0.78, 0.85 }
local SHADE = { 0.58, 0.57, 0.54, 1 }
-- The NVU route line of the last leg, a reference rather than an AIP symbol
local ROUTE_LINE = { 0.42, 0.38, 0.32, 0.85 }

local font, morseFont
local ox, oy = 0, 0 -- chart origin in render-target coordinates

function M.init(opts)
    font = opts.font
    morseFont = opts.morseFont or opts.font
end

--------------------------------------------------------------------------------
-- Primitives (chart coordinates)
--------------------------------------------------------------------------------

local function width(w)
    sasl.gl.setInternalLineWidth(w)
end

local function line(x1, y1, x2, y2, color)
    sasl.gl.drawLine(ox + x1, oy + y1, ox + x2, oy + y2, color or INK)
end

local function rect(x, y, w, h, color)
    sasl.gl.drawRectangle(ox + x, oy + y, w, h, color)
end

local function frame(x, y, w, h, color)
    sasl.gl.drawFrame(ox + x, oy + y, w, h, color or INK)
end

local function circle(x, y, r, filled, color)
    sasl.gl.drawCircle(ox + x, oy + y, r, filled, color or INK)
end

local function triangle(x1, y1, x2, y2, x3, y3, color)
    sasl.gl.drawTriangle(ox + x1, oy + y1, ox + x2, oy + y2, ox + x3, oy + y3, color or INK)
end

local ALIGN = { left = TEXT_ALIGN_LEFT, center = TEXT_ALIGN_CENTER, right = TEXT_ALIGN_RIGHT }

-- y is the text baseline
local function text(x, y, str, size, align, color, useFont, bold, italic)
    sasl.gl.drawText(useFont or font, ox + x, oy + y, str, size, bold or false, italic or false,
        ALIGN[align or "left"] or TEXT_ALIGN_LEFT, color or INK)
end

-- Text turned about its baseline point by angleDeg (screen degrees, counter-clockwise;
-- SASL turns clockwise)
local function rotatedText(x, y, angleDeg, str, size, align, bold)
    sasl.gl.drawRotatedText(font, ox + x, oy + y, ox + x, oy + y, -angleDeg, str, size, bold or false, false,
        ALIGN[align or "center"] or TEXT_ALIGN_CENTER, INK)
end

local function dashed(x1, y1, x2, y2, color, dash, gap, phase)
    phase = phase or 0
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    if len == 0 then return phase end
    local ux, uy = dx / len, dy / len
    local pos = -phase
    while pos < len do
        local start, finish = math.max(0, pos), math.min(pos + dash, len)
        if finish > start then
            line(x1 + ux * start, y1 + uy * start, x1 + ux * finish, y1 + uy * finish, color)
        end
        pos = pos + dash + gap
    end
    return (phase + len) % (dash + gap)
end

local function polyline(points, color, dashLen, gapLen)
    local phase = 0
    for i = 1, #points - 1 do
        local a, b = points[i], points[i + 1]
        if dashLen then
            phase = dashed(a.x, a.y, b.x, b.y, color, dashLen, gapLen, phase)
        else
            line(a.x, a.y, b.x, b.y, color)
        end
    end
end

local function arrowHead(x, y, angleDeg, size, color, open)
    local a = math.rad(angleDeg)
    local ux, uy = math.cos(a), math.sin(a)
    local px, py = -uy, ux
    local bx, by = x - ux * size, y - uy * size
    if open then
        line(x, y, bx + px * size * 0.45, by + py * size * 0.45, color)
        line(x, y, bx - px * size * 0.45, by - py * size * 0.45, color)
    else
        triangle(x, y, bx + px * size * 0.4, by + py * size * 0.4, bx - px * size * 0.4, by - py * size * 0.4, color)
    end
end

--------------------------------------------------------------------------------
-- Text blocks from the model
--------------------------------------------------------------------------------

-- AIP fix label: text against a staff on the side facing the fix, a rule under the
-- description, and a leader from the staff's near end to the fix
local FLAG_STAFF = 12

local function drawFlag(label, clear)
    local block, r = label.block, label.rect
    local ax, ay = label.anchor.x, label.anchor.y
    local color = label.fix and not label.fix.selected and not label.fix.onStar and not label.fix.onMissed and ALTERNATIVE or INK
    local left = ax <= r.x + r.w / 2
    local sx = left and r.x + 4 or r.x + r.w - 4
    rect(r.x, r.y, r.w, r.h, { PAPER[1], PAPER[2], PAPER[3], 0.85 })
    width(3)
    line(sx, r.y + 4, sx, r.y + r.h - 4, color)
    local top = r.y + r.h - block.pad
    local tx = left and sx + FLAG_STAFF or sx - FLAG_STAFF
    for _, l in ipairs(block.lines) do
        local baseline = top - l.size * 0.88
        text(tx, baseline, l.text, l.size, left and "left" or "right", color, nil, l.bold, l.italic)
        top = top - l.h
        if l.rule then
            width(2.5)
            line(sx, top + 6, left and r.x + r.w or r.x, top + 6, color)
        end
    end
    local sy = ay < r.y + r.h / 2 and r.y + 4 or r.y + r.h - 4
    local dx, dy = ax - sx, ay - sy
    local len = math.sqrt(dx * dx + dy * dy)
    if len > clear + 6 then
        width(2.5)
        line(sx, sy, ax - dx / len * clear, ay - dy / len * clear, color)
    end
end

local function drawBlock(block, r)
    if block.style == "box" then
        -- AIP navaid data box: drop shadow along the bottom and right
        local sh = 9
        rect(r.x + sh, r.y - sh, r.w, sh, INK)
        rect(r.x + r.w, r.y - sh, sh, r.h, INK)
        rect(r.x, r.y, r.w, r.h, BOX_BG)
        width(3)
        frame(r.x, r.y, r.w, r.h, INK)
    else
        rect(r.x, r.y, r.w, r.h, { PAPER[1], PAPER[2], PAPER[3], 0.85 })
    end
    local top = r.y + r.h - block.pad
    if block.caption then
        -- Caption sits in a gap of the top border
        local cs = block.captionSize or 48
        top = top - cs * 0.4
        local cw = #block.caption * cs * 0.55 + 16
        rect(r.x + r.w / 2 - cw / 2, r.y + r.h - cs * 0.5, cw, cs, BOX_BG)
        text(r.x + r.w / 2, r.y + r.h - cs * 0.35, block.caption, cs, "center", INK, nil, false, true)
    end
    for _, l in ipairs(block.lines) do
        local baseline = top - l.size * 0.88
        local useFont = l.font == "morse" and morseFont or font
        if l.align == "right" then
            text(r.x + r.w - block.pad, baseline, l.text, l.size, "right", INK, useFont, l.bold, l.italic)
        elseif l.align == "center" then
            text(r.x + r.w / 2, baseline, l.text, l.size, "center", INK, useFont, l.bold, l.italic)
        else
            text(r.x + block.pad, baseline, l.text, l.size, "left", INK, useFont, l.bold, l.italic)
        end
        top = top - l.h
        if l.rule then
            width(2.5)
            line(r.x + block.pad, top + 6, r.x + r.w - block.pad, top + 6)
        end
    end
end

local function drawLeader(label, clear)
    local r = label.rect
    local ax, ay = label.anchor.x, label.anchor.y
    local cx, cy = r.x + r.w / 2, r.y + r.h / 2
    local dx, dy = ax - cx, ay - cy
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then return end
    local s = math.max(math.abs(dx) / (r.w / 2), math.abs(dy) / (r.h / 2), 1)
    local ex, ey = cx + dx / s, cy + dy / s
    local ux, uy = dx / len, dy / len
    local endX, endY = ax - ux * clear, ay - uy * clear
    if (endX - ex) * ux + (endY - ey) * uy < 10 then return end
    width(2.5)
    line(ex, ey, endX, endY, INK)
end

--------------------------------------------------------------------------------
-- Symbols (AIP GEN 2.3)
--------------------------------------------------------------------------------

-- Radio aids in black, as on the AIP approach sheets
local NAV_INK = INK
-- РСБН in red, so it is not mistaken for the VOR it often stands next to
local RSBN_INK = { 0.78, 0.10, 0.08, 1 }

local function stippleRing(x, y, r, step, dot)
    local n = math.max(8, math.floor(2 * math.pi * r / step))
    for i = 0, n - 1 do
        local a = 2 * math.pi * i / n
        circle(x + r * math.cos(a), y + r * math.sin(a), dot, true, NAV_INK)
    end
end

-- ОПРС / NDB (symbol 3): small open circle in three dotted rings
local function ndbSymbol(x, y, r)
    width(2.5)
    circle(x, y, r * 0.24, false, NAV_INK)
    circle(x, y, 2, true, NAV_INK)
    stippleRing(x, y, r * 0.52, 6.5, 2.0)
    stippleRing(x, y, r * 0.76, 7, 2.0)
    stippleRing(x, y, r, 7.5, 2.0)
end

-- Marker (symbol 1): pointed lens across the course, outlined and stippled.
-- angleDeg is the lens's long axis (screen degrees)
local function lens(x, y, angleDeg, half, halfWidth)
    local a = math.rad(angleDeg)
    local ux, uy = math.cos(a), math.sin(a)
    local px, py = -uy, ux
    -- Lens made of two circular arcs: width at t along the axis is halfWidth * (1 - t^2)
    local function edge(t, side)
        local w = halfWidth * (1 - t * t) * side
        return x + ux * t * half + px * w, y + uy * t * half + py * w
    end
    -- Paper fill so rings and lines under it do not show through
    local steps = 16
    for i = 0, steps - 1 do
        local t0, t1 = -1 + 2 * i / steps, -1 + 2 * (i + 1) / steps
        local ax, ay = edge(t0, 1)
        local bx, by = edge(t1, 1)
        local cx, cy = edge(t1, -1)
        local dx, dy = edge(t0, -1)
        triangle(ax, ay, bx, by, cx, cy, PAPER)
        triangle(ax, ay, cx, cy, dx, dy, PAPER)
    end
    -- Stipple: a dot grid clipped to the lens
    local step = 7
    for along = -half + step, half - step, step do
        local t = along / half
        local w = halfWidth * (1 - t * t) - 2
        local offset = (math.floor(along / step) % 2) * step / 2
        for across = -w + offset, w, step do
            circle(x + ux * along + px * across, y + uy * along + py * across, 1.3, true, NAV_INK)
        end
    end
    width(2)
    local prevL, prevR
    for i = 0, steps do
        local t = -1 + 2 * i / steps
        local lx, ly = edge(t, 1)
        local rx, ry = edge(t, -1)
        if prevL then
            line(prevL[1], prevL[2], lx, ly, NAV_INK)
            line(prevR[1], prevR[2], rx, ry, NAV_INK)
        end
        prevL, prevR = { lx, ly }, { rx, ry }
    end
end

local function vorSymbol(sym)
    local x, y, r = sym.x, sym.y, sym.r * 0.75
    circle(x, y, r, true, PAPER) -- opaque over runways and lines, as on the AIP sheet
    width(3)
    circle(x, y, r, false, NAV_INK)
    circle(x, y, 5, true, NAV_INK)
    for deg = 0, 330, 30 do
        local a = math.rad(sym.northAngle + deg)
        -- Graduation inside the rose, clear of the DME box
        local len = deg % 90 == 0 and 13 or 7
        line(x + r * math.cos(a), y + r * math.sin(a), x + (r - len) * math.cos(a), y + (r - len) * math.sin(a), NAV_INK)
    end
    if sym.kind == "VORDME" then
        -- DME box, turned with the rose: long sides across magnetic north
        local hw, hh = r * 0.5, r * 0.34
        local a = math.rad(sym.northAngle)
        local nx, ny = math.cos(a), math.sin(a)   -- towards magnetic north
        local ex, ey = ny, -nx                    -- across it
        local corners = {
            { x + ex * hw + nx * hh, y + ey * hw + ny * hh },
            { x - ex * hw + nx * hh, y - ey * hw + ny * hh },
            { x - ex * hw - nx * hh, y - ey * hw - ny * hh },
            { x + ex * hw - nx * hh, y + ey * hw - ny * hh },
        }
        width(3)
        for i = 1, 4 do
            local p, q = corners[i], corners[i % 4 + 1]
            line(p[1], p[2], q[1], q[2], NAV_INK)
        end
    end
end

local function fixTriangle(x, y, r)
    local pts = {}
    for i, deg in ipairs({ 90, 210, 330 }) do
        pts[i] = { x + r * math.cos(math.rad(deg)), y + r * math.sin(math.rad(deg)) }
    end
    triangle(pts[1][1], pts[1][2], pts[2][1], pts[2][2], pts[3][1], pts[3][2], PAPER)
    width(4)
    line(pts[1][1], pts[1][2], pts[2][1], pts[2][2])
    line(pts[2][1], pts[2][2], pts[3][1], pts[3][2])
    line(pts[3][1], pts[3][2], pts[1][1], pts[1][2])
end

-- FAF: Maltese cross, four arms narrowing to the centre
local function maltese(x, y, r)
    for _, deg in ipairs({ 0, 90, 180, 270 }) do
        local a = math.rad(deg)
        local ux, uy = math.cos(a), math.sin(a)
        local px, py = -uy, ux
        local ex, ey = x + ux * r, y + uy * r
        triangle(x, y, ex + px * r * 0.42, ey + py * r * 0.42, ex - px * r * 0.42, ey - py * r * 0.42, INK)
    end
end

local function navaidSymbol(sym)
    local kind = sym.kind
    if kind == "VOR" or kind == "VORDME" then
        vorSymbol(sym)
    elseif kind == "NDB" then
        ndbSymbol(sym.x, sym.y, sym.r)
    elseif kind == "LOM" or kind == "LMM" then
        -- ДПРМ / БПРМ (symbol 2): marker lens across the course with the locator rings on it
        lens(sym.x, sym.y, sym.rotation + 90, sym.r, sym.r * 0.36)
        ndbSymbol(sym.x, sym.y, sym.r * 0.66)
    elseif kind == "MKR" then
        lens(sym.x, sym.y, sym.rotation + 90, sym.r, sym.r * 0.36)
    elseif kind == "DME" then
        width(3)
        frame(sym.x - sym.r * 0.6, sym.y - sym.r * 0.6, sym.r * 1.2, sym.r * 1.2, NAV_INK)
        circle(sym.x, sym.y, 4, true, NAV_INK)
    elseif kind == "RSBN" then
        -- РСБН at chart scale: ring with centre dot, 0/9/18/27 ticks inside and a north
        -- half-arrow (azimuth from TRUE north); the scroll's numerals would be unreadable here
        local r = sym.r * 0.7
        local north = sym.trueNorthAngle
        circle(sym.x, sym.y, r, true, PAPER)
        width(3)
        circle(sym.x, sym.y, r, false, RSBN_INK)
        circle(sym.x, sym.y, 3.5, true, RSBN_INK)
        for i = 0, 3 do
            local a = math.rad(north - i * 90)
            line(sym.x + r * math.cos(a), sym.y + r * math.sin(a),
                sym.x + (r - 14) * math.cos(a), sym.y + (r - 14) * math.sin(a), RSBN_INK)
        end
        local a = math.rad(north)
        local tipX, tipY = sym.x + (r + 26) * math.cos(a), sym.y + (r + 26) * math.sin(a)
        line(sym.x + r * math.cos(a), sym.y + r * math.sin(a), tipX, tipY, RSBN_INK)
        local b = a + math.rad(155)
        triangle(tipX, tipY, tipX + 14 * math.cos(b), tipY + 14 * math.sin(b),
            tipX - 9 * math.cos(a), tipY - 9 * math.sin(a), RSBN_INK)
    end
end

--------------------------------------------------------------------------------
-- Sections
--------------------------------------------------------------------------------

-- Runway rectangle grown by `grow` px on every side
local function runwayShape(rw, grow, color)
    local c = rw.corners
    local dx, dy = rw.x2 - rw.x1, rw.y2 - rw.y1
    local len = math.sqrt(dx * dx + dy * dy)
    local ux, uy = dx / len * grow, dy / len * grow
    local nx, ny = -uy, ux
    local p = {
        { c[1].x - ux + nx, c[1].y - uy + ny }, { c[2].x + ux + nx, c[2].y + uy + ny },
        { c[3].x + ux - nx, c[3].y + uy - ny }, { c[4].x - ux - nx, c[4].y - uy - ny },
    }
    triangle(p[1][1], p[1][2], p[2][1], p[2][2], p[3][1], p[3][2], color)
    triangle(p[1][1], p[1][2], p[3][1], p[3][2], p[4][1], p[4][2], color)
end

local PATH_WIDTH = { final = 7, selected = 6, star = 6, transition = 2.5, missed = 5, hold = 3.5 }

local function drawPlan(model)
    local plan = model.plan
    local sec = model.layout.sections.plan
    local W = model.layout.chartWidth
    sasl.gl.setClipArea(ox, oy + sec.y0, W, sec.y1 - sec.y0)

    -- Rivers under everything
    if plan.rivers then
        width(3)
        for _, pl in ipairs(plan.rivers) do
            for i = 1, #pl - 3, 2 do
                line(pl[i], pl[i + 1], pl[i + 2], pl[i + 3], RIVER)
            end
        end
        for _, l in ipairs(plan.riverLabels or {}) do
            local ln = l.block.lines[1]
            text(l.rect.x + l.block.pad, l.rect.y + l.block.pad + ln.size * 0.2, ln.text, ln.size, "left", RIVER)
        end
    end

    -- The last route leg's line (the NVU route line the strip above the chart runs along), under
    -- the scheme: it shows where the en-route frame enters the aerodrome frame (РЛЭ 4.3.13.2 (5))
    if plan.routeLine then
        width(2.5)
        polyline(plan.routeLine, ROUTE_LINE, 40, 30)
    end

    -- Localizer feather: approach-side half shaded
    if plan.feather then
        local f = plan.feather
        -- Under the final course line, which stays visible over it (AIP); one half shaded
        triangle(f.tip.x, f.tip.y, f.left.x, f.left.y, f.right.x, f.right.y, PAPER)
        triangle(f.tip.x, f.tip.y, f.left.x, f.left.y, f.mid.x, f.mid.y, SHADE)
        width(2.5)
        line(f.tip.x, f.tip.y, f.left.x, f.left.y)
        line(f.tip.x, f.tip.y, f.right.x, f.right.y)
        line(f.left.x, f.left.y, f.right.x, f.right.y)
    end

    -- Procedure paths, lightest first
    for _, path in ipairs(plan.paths or {}) do
        local color = path.style == "transition" and ALTERNATIVE or INK
        width(PATH_WIDTH[path.style] or 4)
        if path.style == "missed" then
            polyline(path.points, INK, 40, 22)
        else
            polyline(path.points, color)
        end
        if path.arrow then
            local size = path.style == "final" and 40 or 34
            width(4)
            arrowHead(path.arrow.x, path.arrow.y, path.arrow.angle, size, color)
        end
    end

    for _, sym in ipairs(plan.navaids or {}) do
        navaidSymbol(sym)
    end
    -- Runways over the radio aids and lines, knocked out of them by a narrow paper halo
    for _, rw in ipairs(plan.runways or {}) do
        runwayShape(rw, 3, PAPER)
    end
    -- Open outline as on the AIP approach charts; unpaved strips dashed
    for _, rw in ipairs(plan.runways or {}) do
        local c = rw.corners
        width(rw.paved and 2.5 or 2)
        for i = 1, 4 do
            local a, b = c[i], c[i % 4 + 1]
            if rw.paved then
                line(a.x, a.y, b.x, b.y, INK)
            else
                dashed(a.x, a.y, b.x, b.y, INK, 10, 7)
            end
        end
        if rw.threshold then
            local t = rw.threshold
            width(14)
            line(t.x1, t.y1, t.x2, t.y2, PAPER)
            width(6)
            line(t.x1, t.y1, t.x2, t.y2, INK)
        end
    end
    for _, fix in ipairs(plan.fixes or {}) do
        if fix.border then
            width(4)
            arrowHead(fix.x, fix.y, fix.border.angle, 34, INK, true)
        elseif fix.symbol == "FAF" then
            maltese(fix.x, fix.y, fix.r)
        elseif fix.symbol == "FIX" then
            fixTriangle(fix.x, fix.y, fix.r)
        end
    end

    for _, label in ipairs(plan.labels or {}) do
        if label.leader and label.block.style ~= "flag" then
            local clear = (label.fix and label.fix.r) or (label.nav and label.nav.r) or 10
            drawLeader(label, clear + 4)
        end
    end
    for _, label in ipairs(plan.labels or {}) do
        if label.block.style == "flag" then
            drawFlag(label, (label.fix and label.fix.r or 10) + 6)
        else
            drawBlock(label.block, label.rect)
        end
    end
    -- Tracks, DME arcs and holding courses written along their lines
    for _, l in ipairs(plan.alongLabels or {}) do
        if l.glyphs then
            -- Bent text: one glyph at a time
            for _, g in ipairs(l.glyphs) do
                rotatedText(g.x, g.y, g.angle, g.ch, l.size, "center", l.bold)
            end
        else
            rotatedText(l.x, l.y, l.angle, l.text, l.size, "center", l.bold)
        end
    end

    -- Latitude/longitude ticks on the frame
    for _, tk in ipairs(plan.graticule or {}) do
        width(3)
        line(tk.x, tk.y, tk.x2, tk.y2)
        if tk.label then
            text(tk.label.x, tk.label.y, tk.text, 52, "left")
        end
    end

    -- Insets
    local sb = plan.scaleBar
    if sb then
        -- AIP style: a ruled line, 0..15 km to the right, the first 5 km left of 0 in km
        local tick = sb.kmPerTick * sb.pxPerKm
        local x0, y0 = sb.x + 50 + tick, sb.y + 80
        width(4)
        line(x0 - tick, y0, x0 + 3 * tick, y0)
        width(3)
        for i = 0, 3 do
            local x = x0 + i * tick
            line(x, y0, x, y0 + 26)
            text(x, y0 + 36, tostring(i * sb.kmPerTick), 52, "center")
        end
        for k = 1, sb.kmPerTick do
            local x = x0 - k * sb.pxPerKm
            line(x, y0, x, y0 + (k == sb.kmPerTick and 26 or 14))
        end
        text(x0 - tick, y0 + 36, sb.unit, 52, "center")
        text(x0 + 1.5 * tick, sb.y + 10, sb.label, 52, "center")
    end

    -- Labelled true/magnetic north arrows; variation behind their common foot.
    local north = plan.north
    if north then
        local t, m = math.rad(north.trueAngle), math.rad(north.magneticAngle)
        local dx, dy = math.cos(t) + math.cos(m), math.sin(t) + math.sin(m)
        local dl = math.sqrt(dx * dx + dy * dy)
        dx, dy = dx / dl, dy / dl
        local cx, cy = north.x + north.w / 2, north.y + north.h / 2
        local len = 160
        local fx, fy = cx - dx * 70, cy - dy * 70
        local function arrow(angle, label, side)
            local a = math.rad(angle)
            local tx, ty = fx + math.cos(a) * len, fy + math.sin(a) * len
            width(4)
            line(fx, fy, tx, ty)
            local px, py = -math.sin(a), math.cos(a)
            local hx, hy = tx - math.cos(a) * 44, ty - math.sin(a) * 44
            triangle(tx, ty, hx + px * 10, hy + py * 10, hx - px * 10, hy - py * 10, INK)
            text(tx - math.cos(a) * 20 + px * side * 60,
                ty - math.sin(a) * 20 + py * side * 60 - 18, label, 52, "center")
        end
        arrow(north.trueAngle, north.trueLabel, -1)
        arrow(north.magneticAngle, north.magneticLabel, 1)
        local lx, ly = cx - dx * 125, cy - dy * 125
        text(lx, ly - 22, north.varText, 60, "center", INK)
    end

    if plan.msa then
        local m = plan.msa
        local r = m.rect
        local cx, cy = r.x + r.w / 2, r.y + r.h - m.diameter / 2
        width(3)
        circle(cx, cy, m.diameter / 2, false, INK)
        text(cx, cy - 20, m.ringText, 60, "center")
        local cap = m.caption
        drawBlock(cap, { x = cx - cap.w / 2, y = r.y, w = cap.w, h = cap.h })
    end
    if plan.msaUnavailable then drawBlock(plan.msaUnavailable.block, plan.msaUnavailable.rect) end

    sasl.gl.resetClipArea()
    width(5)
    frame(0, sec.y0, W, sec.y1 - sec.y0, INK)
end

local function drawHeader(model)
    local h = model.header
    local sec = model.layout.sections.header
    local W = model.layout.chartWidth
    local pad = 30
    local rowY = sec.y1 - h.titleHeight
    rect(0, sec.y0, W, sec.y1 - sec.y0, PAPER)
    width(5)
    frame(0, sec.y0, W, sec.y1 - sec.y0, INK)
    width(3)
    line(0, rowY, W, rowY)
    for _, l in ipairs(h.titleLines) do
        text(l.x, sec.y1 + l.y, l.text, l.size, l.align, INK, nil, l.bold)
    end

    local y = rowY - 74
    for _, s in ipairs(h.left) do
        text(pad, y, s, 60, "left")
        y = y - 72
    end
    y = rowY - 74
    for _, s in ipairs(h.right) do
        text(W / 2 + pad, y, s, 60, "left")
        y = y - 72
    end
    local notesTop = sec.y0 + h.notesHeight
    line(W / 2, notesTop, W / 2, rowY)
    line(0, notesTop, W, notesTop)
    for i, note in ipairs(h.notes) do text(pad, notesTop - i * 72, note, 60, "left") end
end

local function drawReferences(model)
    local sec = model.layout.sections.references
    if not sec then return end
    local W = model.layout.chartWidth
    rect(0, sec.y0, W, sec.y1 - sec.y0, PAPER)
    width(3)
    frame(0, sec.y0, W, sec.y1 - sec.y0)
    for i, row in ipairs(model.references) do
        local y = sec.y1 - i * 84 + 12
        text(30, y, row.label, 60, "left", INK, nil, true)
        text(W - 30, y, row.coordinates, 60, "right")
    end
end

-- Radio aids: two columns of "type | course freq ident | Morse"
local function drawRadioAids(model)
    local sec = model.layout.sections.aids
    local rows = model.radioAids
    if not sec or not rows then return end
    local W = model.layout.chartWidth
    local colW = W / 2
    local rowH = model.layout.aidRowHeight or 84
    rect(0, sec.y0, W, sec.y1 - sec.y0, PAPER)
    width(4)
    frame(0, sec.y0, W, sec.y1 - sec.y0, INK)
    width(2.5)
    line(colW, sec.y0, colW, sec.y1)
    local perCol = math.ceil(#rows / 2)
    for i, row in ipairs(rows) do
        local col = i <= perCol and 0 or 1
        local index = col == 0 and i or i - perCol
        local x = col * colW
        local baseline = sec.y1 - 12 - index * rowH + rowH * 0.28
        text(x + 24, baseline, row.caption, 56, "left")
        local main = (row.extra and (row.extra .. "  ") or "") .. (row.freq ~= "" and (row.freq .. " ") or "") .. row.ident
        text(x + 280, baseline, main, 64, "left")
        if row.morse then
            text(x + colW - 24, baseline, row.morse, 60, "right", INK, morseFont)
        end
    end
end

local function drawDmeTable(model)
    local t = model.dmeTable
    local sec = model.layout.sections.dme
    local W = model.layout.chartWidth
    rect(0, sec.y0, W, sec.y1 - sec.y0, PAPER)
    width(4)
    frame(0, sec.y0, W, sec.y1 - sec.y0, INK)
    if not t then return end
    local labelW = 560
    local rowH = (sec.y1 - sec.y0) / 2
    width(2.5)
    line(0, sec.y0 + rowH, W, sec.y0 + rowH)
    line(labelW, sec.y0, labelW, sec.y1)
    text(24, sec.y0 + rowH + rowH * 0.28, t.label, 60, "left")
    text(24, sec.y0 + rowH * 0.28, t.altLabel, 60, "left")
    local n = #t.cells
    if n == 0 then return end
    local cw = (W - labelW) / n
    for i, cell in ipairs(t.cells) do
        local x = labelW + (i - 1) * cw
        if i > 1 then line(x, sec.y0, x, sec.y1) end
        text(x + cw / 2, sec.y0 + rowH + rowH * 0.28, string.format("%.1f", cell.distKm), 60, "center")
        text(x + cw / 2, sec.y0 + rowH * 0.28, cell.text, 60, "center")
    end
end

local function drawProfile(model)
    local p = model.profile
    local sec = model.layout.sections.profile
    local W = model.layout.chartWidth
    rect(0, sec.y0, W, sec.y1 - sec.y0, PAPER)
    width(4)
    frame(0, sec.y0, W, sec.y1 - sec.y0, INK)
    local P = p and p.layout
    if not P then return end
    local base, top = P.base, P.top

    -- Missed approach description across the top, ruled off from the profile
    if P.missed then
        local r = P.missed.rect
        drawBlock(P.missed.block, r)
        width(3)
        line(0, r.y, W, r.y)
    end

    -- Distance scale
    width(3)
    line(P.x0, base, P.x1, base)
    for _, t in ipairs(P.ticks) do
        line(t.x, base, t.x, base - (t.major and 22 or 12))
        if t.label then text(t.x, base - 84, t.label, 60, "center") end
    end
    text(P.x0, base - 84, p.unit, 60, "left")

    -- Runway
    width(16)
    line(P.runway.xa, base, P.runway.xb, base, INK)

    -- Navaids on the centreline (GEN 2.3-10): locator/marker fan over the plot height, other
    -- aids a staff with a foot triangle
    for _, nv in ipairs(P.navaids) do
        if nv.fan then
            triangle(nv.x, base, nv.x - 16, top, nv.x + 16, top, SHADE)
        else
            triangle(nv.x, base + 4, nv.x - 12, base + 26, nv.x + 12, base + 26, INK)
        end
        width(2.5)
        line(nv.x, base, nv.x, top)
        if nv.rect then
            drawBlock(nv.block, nv.rect)
            drawLeader({ rect = nv.rect, anchor = { x = nv.x, y = top } }, 0)
        end
    end

    -- ILS glide slope (GEN 2.3-10 profile symbol): wedge, upper half shaded
    local wg = P.wedge
    if wg then
        triangle(wg.origin.x, wg.origin.y, wg.far.x, wg.far.y, wg.upper.x, wg.upper.y, SHADE)
        width(2)
        line(wg.origin.x, wg.origin.y, wg.upper.x, wg.upper.y)
        line(wg.origin.x, wg.origin.y, wg.lower.x, wg.lower.y)
        line(wg.upper.x, wg.upper.y, wg.lower.x, wg.lower.y)
        line(wg.origin.x, wg.origin.y, wg.far.x, wg.far.y)
    end

    -- Fix columns: drop line from the label to the scale, symbol on the path
    for _, fx in ipairs(P.fixes) do
        width(2.5)
        dashed(fx.x, base, fx.x, fx.y, SOFT, 14, 10)
        line(fx.x, fx.y, fx.x, fx.rect.y)
        drawBlock(fx.block, fx.rect)
    end

    -- Flown path: level stretches before the fixes, the final descent to the threshold
    width(6)
    polyline(P.path, INK)
    if P.arrow then arrowHead(P.arrow.x, P.arrow.y, P.arrow.angle, 36, INK) end
    for _, fx in ipairs(P.fixes) do
        if fx.role == "FAF" then
            maltese(fx.x, fx.y, 22)
        else
            fixTriangle(fx.x, fx.y, 20)
        end
    end

    -- Missed approach: heavy dashed climb, solid arrowhead
    if P.missedPath then
        local a, b = P.missedPath.from, P.missedPath.to
        width(5)
        dashed(a.x, a.y, b.x, b.y, INK, 30, 18)
        arrowHead(b.x, b.y, math.deg(math.atan2(b.y - a.y, b.x - a.x)), 40, INK)
    end

    for _, l in ipairs(P.labels) do
        rotatedText(l.x, l.y, l.angle, l.text, l.size, "center", l.bold)
    end
    if P.gpLabel then
        drawBlock(P.gpLabel.block, P.gpLabel.rect)
        drawLeader({ rect = P.gpLabel.rect, anchor = P.gpLabel.anchor }, 6)
    end
    if P.rdh then
        drawBlock(P.rdh.block, P.rdh.rect)
        width(2.5)
        frame(P.rdh.rect.x, P.rdh.rect.y, P.rdh.rect.w, P.rdh.rect.h, INK)
    end
end

local function drawGsTable(model)
    local t = model.gsTable
    local sec = model.layout.sections.gs
    local W = model.layout.chartWidth
    rect(0, sec.y0, W, sec.y1 - sec.y0, PAPER)
    width(4)
    frame(0, sec.y0, W, sec.y1 - sec.y0, INK)
    if not t then return end
    local labelW = 500
    local n = #t.rows
    local rowH = (sec.y1 - sec.y0) / n
    local cw = (W - labelW) / #t.cols
    width(2.5)
    line(labelW, sec.y0, labelW, sec.y1)
    for i, row in ipairs(t.rows) do
        local y = sec.y1 - i * rowH
        if i < n then line(0, y, W, y) end
        text(24, y + rowH * 0.24, row.label, 56, "left")
        for j, col in ipairs(t.cols) do
            text(labelW + (j - 0.5) * cw, y + rowH * 0.24, col[row.key], 56, "center")
        end
    end
    for j = 2, #t.cols do
        line(labelW + (j - 1) * cw, sec.y0, labelW + (j - 1) * cw, sec.y1)
    end
end

-- Draws the chart with its bottom-left corner at (x, y); returns the chart height
function M.draw(model, x, y)
    ox, oy = x or 0, y or 0
    local L = model.layout
    sasl.gl.saveInternalLineState()
    rect(0, 0, L.chartWidth, L.chartHeight, PAPER)
    drawPlan(model)
    if L.sections.profile then
        drawDmeTable(model)
        drawProfile(model)
        drawGsTable(model)
    end
    drawRadioAids(model)
    drawReferences(model)
    drawHeader(model)
    if L.sections.fixNotes then
        local sec = L.sections.fixNotes
        width(3)
        frame(0, sec.y0, L.chartWidth, sec.y1 - sec.y0)
        text(24, sec.y0 + 28, sec.title, 48, "left", INK, nil, true)
        for _, note in ipairs(model.plan.fixNotes) do drawBlock(note.block, note.rect) end
    end
    width(8)
    line(0, L.chartHeight, L.chartWidth, L.chartHeight)
    sasl.gl.restoreInternalLineState()
    return L.chartHeight
end

return M
