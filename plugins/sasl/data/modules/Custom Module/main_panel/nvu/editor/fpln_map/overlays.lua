--------------------------------------------------------------------------------
-- Flight Planner Map - protractor / angles / measure overlay tools
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- The interactive measuring tools. Each tool keeps a list of geo-anchored instances
-- (angles_instances, angles_free_instances, measure_instances, protractor_roses in
-- state.lua) that input.lua creates/drags; this file renders them and provides the
-- handle hit-tests used for dragging, hover and deletion.
--
--   angles      - vertex + one leg, reads the leg's true and magnetic course.
--   angles_free - two independent rays, reads the angle between them.
--   measure     - great-circle distance + course ruler (rhumb shown when it diverges).
--   protractor  - a draggable true/magnetic bearing rose.
--
-- Visual language shared by every tool (palette in config.lua, TOOL_*): the measured
-- line is white and cased like a route, true references are yellow, magnetic cyan.
-- Numbers sit on a dark readout plate instead of floating on the chart, metric first.
-- Draggable points are drawn as ring handles; the one under the cursor is filled.
--
-- getToolHandleAt : the instance + handle under the cursor (drag / hover / delete).
-- drawToolOverlays : draw every tool instance (live overlay, every frame).
-- drawToolHint : one-line usage hint for the active tool (bottom centre).
--------------------------------------------------------------------------------

-- Map viewport of the current overlay pass; readout plates are kept inside it.
local tool_view = { x = 0, y = 0, w = 0, h = 0, right = 0 }

-- Projection parameters, fetched once per draw/hit-test pass.
local function toolFrame()
    local center_lat, center_lon, scale, eff_center_x, eff_center_y, _, _, _, _, proj_func = getProjectionParams()
    return {
        clat = center_lat,
        clon = center_lon,
        scale = math.max(0.001, scale),
        cx = eff_center_x,
        cy = eff_center_y,
        proj = proj_func,
    }
end

local function project(F, lat, lon)
    return F.proj(F.clat, F.clon, lat, lon, F.cx, F.cy, F.scale)
end

local function projectRadial(F, lat, lon, brg_true, dist_km)
    local plat, plon = geodesic.destinationPoint(lat, lon, brg_true, dist_km)
    return project(F, plat, plon)
end

local function projectGreatCircle(F, lat1, lon1, lat2, lon2)
    local pts = {}
    for _, pt in ipairs(subdivideGreatCircle(lat1, lon1, lat2, lon2, getArcSegments(lat1, lon1, lat2, lon2))) do
        local px, py = project(F, pt.lat, pt.lon)
        if px and py then
            pts[#pts + 1] = px
            pts[#pts + 1] = py
        end
    end
    return pts
end

-- Arc of constant geodesic radius around (lat, lon), from true bearing b0 sweeping
-- `sweep` degrees (negative = anticlockwise).
local function projectArc(F, lat, lon, b0, sweep, radius_km)
    local steps = math.max(6, math.ceil(math.abs(sweep) / 5))
    local pts = {}
    for i = 0, steps do
        local px, py = projectRadial(F, lat, lon, b0 + sweep * i / steps, radius_km)
        if px and py then
            pts[#pts + 1] = px
            pts[#pts + 1] = py
        end
    end
    return pts
end

local function normDeg(a)
    return a % 360
end

local function signedDelta(a)
    a = a % 360
    if a > 180 then a = a - 360 end
    return a
end

local function formatCourse(deg)
    return string.format("%03d°", math.floor(normDeg(deg) + 0.5) % 360)
end

-- Metric first, nautical miles in parentheses (cockpit text convention).
local function formatToolDistance(km)
    local fmt
    if km < 10 then
        fmt = "%.2f"
    elseif km < 1000 then
        fmt = "%.1f"
    else
        fmt = "%.0f"
    end
    return string.format(fmt .. " %s (" .. fmt .. " %s)", km, t("map.unit.km"), km / 1.852, t("map.unit.nm"))
end

--------------------------------------------------------------------------------
-- Drawing primitives
--------------------------------------------------------------------------------

local function haloFor(color)
    return withAlpha(MAP_HALO_COLOR, MAP_HALO_COLOR[4] * (color[4] or 1))
end

local function strokePolyline(pts, width, color)
    for i = 1, #pts - 3, 2 do
        sasl.gl.drawWideLine(pts[i], pts[i + 1], pts[i + 2], pts[i + 3], width, color)
    end
end

-- Cased polyline: dark casing under the coloured line, like route strokes.
local function drawCasedPolyline(pts, color, width)
    if #pts < 4 then return end
    strokePolyline(pts, width + TOOL_CASING_WIDTH * 2, haloFor(color))
    strokePolyline(pts, width, color)
end

local function drawCasedLine(x1, y1, x2, y2, color, width)
    drawCasedPolyline({ x1, y1, x2, y2 }, color, width)
end

-- Dashed polyline (dash/gap in px, measured along the line).
local function drawDashedPolyline(pts, color, width, dash, gap)
    if #pts < 4 then return end
    local halo = haloFor(color)
    local on, left = true, dash
    local segs = {}
    for i = 1, #pts - 3, 2 do
        local x1, y1, x2, y2 = pts[i], pts[i + 1], pts[i + 2], pts[i + 3]
        local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
        local pos = 0
        while len > 0 and pos < len do
            local step = math.min(left, len - pos)
            if on then
                local a, b = pos / len, (pos + step) / len
                segs[#segs + 1] = { x1 + (x2 - x1) * a, y1 + (y2 - y1) * a, x1 + (x2 - x1) * b, y1 + (y2 - y1) * b }
            end
            pos = pos + step
            left = left - step
            if left <= 0 then
                on = not on
                left = on and dash or gap
            end
        end
    end
    for _, s in ipairs(segs) do
        sasl.gl.drawWideLine(s[1], s[2], s[3], s[4], width + TOOL_CASING_WIDTH * 2, halo)
    end
    for _, s in ipairs(segs) do
        sasl.gl.drawWideLine(s[1], s[2], s[3], s[4], width, color)
    end
end

-- Draggable point: dark disc with a coloured ring, filled when hot (hovered/dragged).
local function drawToolHandle(x, y, color, hot)
    local r = TOOL_HANDLE_RADIUS
    sasl.gl.drawCircle(x, y, r + TOOL_CASING_WIDTH + 1, true, haloFor(color))
    if hot then
        sasl.gl.drawCircle(x, y, r + 1, true, color)
    else
        sasl.gl.drawCircle(x, y, r, true, MAP_HALO_COLOR)
        sasl.gl.drawCircle(x, y, 1.5, true, color)
        sasl.gl.drawCircle(x, y, r, false, color)
        sasl.gl.drawCircle(x, y, r - 0.5, false, color)
    end
end

local function plateTextWidth(text)
    return sasl.gl.measureText(font, text, TOOL_LABEL_SIZE * 1.5, false, false)
end

-- Readout plate. rows = { { { text, color }, ... }, ... } (segments laid left to right).
-- The plate is pushed `gap` px from (ax, ay) along (dir_x, dir_y), then kept inside the
-- map viewport and clear of the toolbar.
local function drawToolPlate(ax, ay, dir_x, dir_y, rows, accent)
    local pad = 4
    local line_h = TOOL_LABEL_SIZE * 1.5 + 1
    local seg_gap = 8
    local w = 0
    for _, row in ipairs(rows) do
        local rw = 0
        for i, seg in ipairs(row) do
            seg.w = plateTextWidth(seg[1])
            rw = rw + seg.w + (i > 1 and seg_gap or 0)
        end
        w = math.max(w, rw)
    end
    w = math.ceil(w + pad * 2)
    local h = math.ceil(#rows * line_h + pad * 2 - 2)

    local dlen = math.sqrt(dir_x * dir_x + dir_y * dir_y)
    if dlen < 1e-6 then
        dir_x, dir_y, dlen = 1, 1, math.sqrt(2)
    end
    dir_x, dir_y = dir_x / dlen, dir_y / dlen
    local reach = TOOL_PLATE_GAP + math.abs(dir_x) * w * 0.5 + math.abs(dir_y) * h * 0.5
    local x = ax + dir_x * reach - w * 0.5
    local y = ay + dir_y * reach - h * 0.5

    local m = 4
    x = math.max(tool_view.x + m, math.min(x, tool_view.right - m - w))
    y = math.max(tool_view.y + m, math.min(y, tool_view.y + tool_view.h - m - h))

    sasl.gl.drawRectangle(x, y, w, h, TOOL_PLATE_BG)
    sasl.gl.drawFrame(x, y, w, h, withAlpha(accent or TOOL_LINE_COLOR, 0.55))

    local ty = y + h - pad - TOOL_LABEL_SIZE * 1.5 + 3
    for _, row in ipairs(rows) do
        local tx = x + pad
        for _, seg in ipairs(row) do
            drawMapText(font, tx, ty, seg[1], TOOL_LABEL_SIZE, false, false, TEXT_ALIGN_LEFT, seg[2])
            tx = tx + seg.w + seg_gap
        end
        ty = ty - line_h
    end
end

local function isHot(tool, index, handle)
    local hv = tool_hover
    return hv.tool == tool and hv.index == index and (handle == nil or hv.handle == handle)
end

--------------------------------------------------------------------------------
-- Hit-testing
--------------------------------------------------------------------------------

local function segmentDistance(px, py, x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    local len2 = dx * dx + dy * dy
    local u = len2 > 0 and math.max(0, math.min(1, ((px - x1) * dx + (py - y1) * dy) / len2)) or 0
    return pointDistance(px, py, x1 + dx * u, y1 + dy * u)
end

local function polylineDistance(px, py, pts)
    local best = math.huge
    for i = 1, #pts - 3, 2 do
        best = math.min(best, segmentDistance(px, py, pts[i], pts[i + 1], pts[i + 2], pts[i + 3]))
    end
    return best
end

-- Screen-space handles of one instance: { { name, x, y }, ... } plus its body polyline(s)
-- for line hits. Handle names are the instance's lat/lon field prefixes.
local function instanceHandles(F, tool, inst)
    local handles, bodies = {}, {}
    local function add(name, lat, lon)
        local x, y = project(F, lat, lon)
        if x and y then
            handles[#handles + 1] = { name, x, y }
        end
    end
    if tool == "measure" or tool == "angles" then
        add("anchor", inst.anchor_lat, inst.anchor_lon)
        add("current", inst.current_lat, inst.current_lon)
        bodies[1] = projectGreatCircle(F, inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon)
    elseif tool == "angles_free" then
        add("anchor", inst.anchor_lat, inst.anchor_lon)
        add("arm1", inst.arm1_lat, inst.arm1_lon)
        bodies[1] = projectGreatCircle(F, inst.anchor_lat, inst.anchor_lon, inst.arm1_lat, inst.arm1_lon)
        if inst.stage ~= "arm1" then
            add("arm2", inst.arm2_lat, inst.arm2_lon)
            bodies[2] = projectGreatCircle(F, inst.anchor_lat, inst.anchor_lon, inst.arm2_lat, inst.arm2_lon)
        end
    elseif tool == "protractor" then
        add("center", inst.center_lat, inst.center_lon)
        local rx, ry = projectRadial(F, inst.center_lat, inst.center_lon, PROTRACTOR_SIZE_HANDLE_BRG, inst.radius_km)
        if rx and ry then
            handles[#handles + 1] = { "radius", rx, ry }
        end
        bodies[1] = projectArc(F, inst.center_lat, inst.center_lon, 0, 360, inst.radius_km)
    end
    return handles, bodies
end

local tool_instance_lists = {
    measure = function() return measure_instances end,
    angles = function() return angles_instances end,
    angles_free = function() return angles_free_instances end,
    protractor = function() return protractor_roses end,
}

function getToolInstances(tool)
    local get_list = tool_instance_lists[tool]
    return get_list and get_list() or nil
end

-- Instance of `tool` under (mx, my). Returns index, handle (handle name, or "body" for a
-- hit on the line itself), or nil. Handles win over lines; the topmost (latest) wins ties.
function getToolHandleAt(tool, mx, my, include_body)
    local list = getToolInstances(tool)
    if not list or #list == 0 then return nil end
    local F = toolFrame()
    local best_i, best_h, best_d = nil, nil, TOOL_HANDLE_HIT_PX
    local body_i, body_d = nil, TOOL_LINE_HIT_PX
    for i = #list, 1, -1 do
        local handles, bodies = instanceHandles(F, tool, list[i])
        for _, h in ipairs(handles) do
            local d = pointDistance(h[2], h[3], mx, my)
            if d < best_d then
                best_i, best_h, best_d = i, h[1], d
            end
        end
        if include_body then
            for _, pts in ipairs(bodies) do
                local d = polylineDistance(mx, my, pts)
                if d < body_d then
                    body_i, body_d = i, d
                end
            end
        end
    end
    if best_i then return best_i, best_h end
    if body_i then return body_i, "body" end
    return nil
end

--------------------------------------------------------------------------------
-- Measure
--------------------------------------------------------------------------------

function drawMeasureInstance(F, inst, index)
    local ax, ay = project(F, inst.anchor_lat, inst.anchor_lon)
    local bx, by = project(F, inst.current_lat, inst.current_lon)
    if not ax or not ay or not bx or not by then return end

    local hot_line = isHot("measure", index, "body")
    local line_w = TOOL_LINE_WIDTH + (hot_line and 1 or 0)

    local gc_pts = projectGreatCircle(F, inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon)
    if #gc_pts < 4 then
        gc_pts = { ax, ay, bx, by }
    end

    -- Rhumb line only when it visibly leaves the great circle (> 3 px at mid-length).
    local rh_km = rhumbDistance(inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon)
    local rh_brg = rhumbBearing(inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon)
    local gc_km = geodesic.haversineDistance(inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon)
    local show_rhumb = false
    local rh_pts = {}
    if rh_km and rh_brg and rh_km > 0 then
        local steps = math.max(8, math.min(64, math.ceil(rh_km / 100)))
        for i = 0, steps do
            local lat, lon = rhumbDestination(inst.anchor_lat, inst.anchor_lon, rh_brg, rh_km * i / steps)
            local px, py = project(F, lat, lon)
            if px and py then
                rh_pts[#rh_pts + 1] = px
                rh_pts[#rh_pts + 1] = py
            end
        end
        local mlat, mlon = rhumbDestination(inst.anchor_lat, inst.anchor_lon, rh_brg, rh_km * 0.5)
        local rmx, rmy = project(F, mlat, mlon)
        show_rhumb = rmx ~= nil and polylineDistance(rmx, rmy, gc_pts) > 3
    end
    if show_rhumb then
        drawDashedPolyline(rh_pts, withAlpha(TOOL_LINE_COLOR, 0.55), 1, 6, 4)
    end

    drawCasedPolyline(gc_pts, TOOL_LINE_COLOR, line_w)
    drawToolHandle(ax, ay, TOOL_LINE_COLOR, isHot("measure", index, "anchor"))
    drawToolHandle(bx, by, TOOL_LINE_COLOR, isHot("measure", index, "current"))

    if gc_km < 0.05 then return end

    local magvar = getMagVarEast(inst.anchor_lat, inst.anchor_lon)
    local true_crs = initialBearing(inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon) or 0
    local rows = {
        { { formatToolDistance(gc_km), TOOL_LINE_COLOR } },
        {
            { t("map.tool.true_course", { deg = formatCourse(true_crs) }), TOOL_TRUE_COLOR },
            { t("map.tool.mag_course", { deg = formatCourse(trueToMag(true_crs, magvar)) }), TOOL_MAG_COLOR },
        },
    }
    if show_rhumb then
        rows[#rows + 1] = { { t("map.tool.rhumb", {
            dist = string.format("%.1f %s", rh_km, t("map.unit.km")),
            deg = formatCourse(rh_brg),
        }), withAlpha(TOOL_LINE_COLOR, 0.75) } }
    end

    -- Plate beside the middle of the great circle, on its upper side.
    local mid = math.floor(#gc_pts / 4) * 2 + 1
    local mx, my = gc_pts[mid], gc_pts[mid + 1]
    local nx, ny = -(by - ay), bx - ax
    if ny < 0 then nx, ny = -nx, -ny end
    drawToolPlate(mx, my, nx, ny, rows, TOOL_LINE_COLOR)
end

--------------------------------------------------------------------------------
-- Angles (course of one leg from true and magnetic north)
--------------------------------------------------------------------------------

function drawAnglesInstance(F, inst, index)
    local ax, ay = project(F, inst.anchor_lat, inst.anchor_lon)
    local bx, by = project(F, inst.current_lat, inst.current_lon)
    if not ax or not ay or not bx or not by then return end

    local len = pointDistance(ax, ay, bx, by)
    if len < 5 then
        drawToolHandle(ax, ay, TOOL_LINE_COLOR, true)
        return
    end

    local magvar = getMagVarEast(inst.anchor_lat, inst.anchor_lon)
    local true_crs = normDeg(initialBearing(inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon) or 0)
    local mag_crs = normDeg(trueToMag(true_crs, magvar))

    local ref_len_km = math.max(40, math.min(140, len)) / F.scale
    local arc_px = math.max(28, math.min(80, len * 0.55))
    local arc_km = arc_px / F.scale

    -- North references: true (yellow) and magnetic (cyan), dashed, tagged at the tip.
    local function northRef(brg, color, label)
        local nx, ny = projectRadial(F, inst.anchor_lat, inst.anchor_lon, brg, ref_len_km)
        if not nx then return end
        drawDashedPolyline({ ax, ay, nx, ny }, color, TOOL_REF_LINE_WIDTH, 5, 3)
        local dx, dy = nx - ax, ny - ay
        local dl = math.max(1, math.sqrt(dx * dx + dy * dy))
        drawMapLabel(font, nx + dx / dl * 9, ny + dy / dl * 9 - 4, label, TOOL_SCALE_LABEL_SIZE, false, false,
            TEXT_ALIGN_CENTER, color)
    end
    northRef(0, TOOL_TRUE_COLOR, t("map.tool.true_north"))
    northRef(magvar, TOOL_MAG_COLOR, t("map.tool.mag_north"))

    -- Course arcs, clockwise from each north.
    drawCasedPolyline(projectArc(F, inst.anchor_lat, inst.anchor_lon, 0, true_crs, arc_km),
        TOOL_TRUE_COLOR, TOOL_REF_LINE_WIDTH)
    drawCasedPolyline(projectArc(F, inst.anchor_lat, inst.anchor_lon, magvar, mag_crs, arc_km * 0.72),
        TOOL_MAG_COLOR, TOOL_REF_LINE_WIDTH)

    local gc_pts = projectGreatCircle(F, inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon)
    if #gc_pts < 4 then
        gc_pts = { ax, ay, bx, by }
    end
    drawCasedPolyline(gc_pts, TOOL_LINE_COLOR, TOOL_LINE_WIDTH + (isHot("angles", index, "body") and 1 or 0))
    drawToolHandle(ax, ay, TOOL_LINE_COLOR, isHot("angles", index, "anchor"))
    drawToolHandle(bx, by, TOOL_LINE_COLOR, isHot("angles", index, "current"))

    local dist_km = geodesic.haversineDistance(inst.anchor_lat, inst.anchor_lon, inst.current_lat, inst.current_lon)
    drawToolPlate(bx, by, bx - ax, by - ay, {
        { { t("map.tool.true_course", { deg = formatCourse(true_crs) }), TOOL_TRUE_COLOR } },
        { { t("map.tool.mag_course", { deg = formatCourse(mag_crs) }), TOOL_MAG_COLOR } },
        { { formatToolDistance(dist_km), TOOL_LINE_COLOR } },
    }, TOOL_TRUE_COLOR)
end

--------------------------------------------------------------------------------
-- Free angles (angle between two rays)
--------------------------------------------------------------------------------

function drawAnglesFreeInstance(F, inst, index)
    local ax, ay = project(F, inst.anchor_lat, inst.anchor_lon)
    local bx, by = project(F, inst.arm1_lat, inst.arm1_lon)
    if not ax or not ay or not bx or not by then return end
    local cx, cy = project(F, inst.arm2_lat, inst.arm2_lon)
    local has_arm2 = cx ~= nil and cy ~= nil and inst.stage ~= "arm1"
    local hot_body = isHot("angles_free", index, "body")

    local function ray(tlat, tlon, tx, ty)
        local pts = projectGreatCircle(F, inst.anchor_lat, inst.anchor_lon, tlat, tlon)
        if #pts < 4 then
            pts = { ax, ay, tx, ty }
        end
        drawCasedPolyline(pts, TOOL_LINE_COLOR, TOOL_LINE_WIDTH + (hot_body and 1 or 0))
    end

    ray(inst.arm1_lat, inst.arm1_lon, bx, by)
    if has_arm2 then
        ray(inst.arm2_lat, inst.arm2_lon, cx, cy)

        local brg1 = initialBearing(inst.anchor_lat, inst.anchor_lon, inst.arm1_lat, inst.arm1_lon) or 0
        local brg2 = initialBearing(inst.anchor_lat, inst.anchor_lon, inst.arm2_lat, inst.arm2_lon) or 0
        local delta = signedDelta(brg2 - brg1)

        local base_len = math.max(10, math.min(pointDistance(ax, ay, bx, by), pointDistance(ax, ay, cx, cy)))
        local arc_km = math.max(25, math.min(80, base_len * 0.6)) / F.scale
        drawCasedPolyline(projectArc(F, inst.anchor_lat, inst.anchor_lon, brg1, delta, arc_km),
            TOOL_TRUE_COLOR, TOOL_REF_LINE_WIDTH)

        local lx, ly = projectRadial(F, inst.anchor_lat, inst.anchor_lon, brg1 + delta * 0.5, arc_km)
        if lx and ly then
            drawToolPlate(lx, ly, lx - ax, ly - ay, {
                { { string.format("%.1f°", math.abs(delta)), TOOL_TRUE_COLOR } },
                {
                    { "1: " .. formatCourse(brg1), TOOL_LINE_COLOR },
                    { "2: " .. formatCourse(brg2), TOOL_LINE_COLOR },
                },
            }, TOOL_TRUE_COLOR)
        end
        drawToolHandle(cx, cy, TOOL_LINE_COLOR, isHot("angles_free", index, "arm2"))
    end

    drawToolHandle(ax, ay, TOOL_TRUE_COLOR, isHot("angles_free", index, "anchor"))
    drawToolHandle(bx, by, TOOL_LINE_COLOR, isHot("angles_free", index, "arm1"))
end

--------------------------------------------------------------------------------
-- Protractor (true / magnetic bearing rose)
--------------------------------------------------------------------------------

function drawProtractorRoseInstance(F, inst, index)
    local cx, cy = project(F, inst.center_lat, inst.center_lon)
    if not cx or not cy then return end

    local lat0, lon0 = inst.center_lat, inst.center_lon
    local magvar = getMagVarEast(lat0, lon0)
    local r_km = math.max(1, inst.radius_km)
    local mag_r_km = r_km * 0.80
    local r_px = r_km * F.scale
    local hot = isHot("protractor", index)

    -- Faint disc so the scales read over busy chart areas.
    local ring = projectArc(F, lat0, lon0, 0, 360, r_km)
    if #ring >= 6 then
        sasl.gl.drawConvexPolygon(ring, true, 1, PROTRACTOR_DISC_COLOR)
    end
    drawCasedPolyline(ring, TOOL_TRUE_COLOR, TOOL_REF_LINE_WIDTH + (hot and 0.5 or 0))
    drawCasedPolyline(projectArc(F, lat0, lon0, magvar, 360, mag_r_km), TOOL_MAG_COLOR, TOOL_REF_LINE_WIDTH)

    -- Ticks point inward from each ring: 30° major, 10° medium, 5° minor when big enough.
    local step = r_px >= 140 and 5 or 10
    local label_every = r_px >= 70 and 30 or 90
    local tick_major, tick_mid, tick_minor = 0.11, 0.07, 0.04
    local function tickLen(deg)
        if deg % 30 == 0 then return tick_major end
        if deg % 10 == 0 then return tick_mid end
        return tick_minor
    end
    for deg = 0, 360 - step, step do
        local k = tickLen(deg)
        local ox, oy = projectRadial(F, lat0, lon0, deg, r_km)
        local ix, iy = projectRadial(F, lat0, lon0, deg, r_km * (1 - k))
        if ox and ix then
            sasl.gl.drawWideLine(ix, iy, ox, oy, deg % 30 == 0 and 1.5 or 1, TOOL_TRUE_COLOR)
        end
        local mb = magToTrue(deg, magvar)
        local omx, omy = projectRadial(F, lat0, lon0, mb, mag_r_km)
        local imx, imy = projectRadial(F, lat0, lon0, mb, mag_r_km * (1 - k))
        if omx and imx then
            sasl.gl.drawWideLine(imx, imy, omx, omy, deg % 30 == 0 and 1.5 or 1, TOOL_MAG_COLOR)
        end
    end

    -- Scale labels: true outside its ring, magnetic inside its ring.
    local lbl = TOOL_SCALE_LABEL_SIZE
    local half_h = lbl * 1.5 * 0.35
    local out_km = r_km + 9 / F.scale
    local in_km = mag_r_km * (1 - tick_major) - 9 / F.scale
    for deg = 0, 360 - label_every, label_every do
        local text = string.format("%03d", deg)
        local tx, ty = projectRadial(F, lat0, lon0, deg, out_km)
        if tx then
            drawMapLabel(font, tx, ty - half_h, text, lbl, deg == 0, false, TEXT_ALIGN_CENTER, TOOL_TRUE_COLOR)
        end
        if in_km > 0 and r_px >= 70 then
            local mx, my = projectRadial(F, lat0, lon0, magToTrue(deg, magvar), in_km)
            if mx then
                drawMapLabel(font, mx, my - half_h, text, lbl, deg == 0, false, TEXT_ALIGN_CENTER, TOOL_MAG_COLOR)
            end
        end
    end

    -- Aircraft heading (true) and active NVU leg course (magnetic), tagged past the ring.
    local function pointer(brg_true, len_km, color, text)
        local px, py = projectRadial(F, lat0, lon0, brg_true, len_km)
        if not px then return end
        drawCasedLine(cx, cy, px, py, color, TOOL_REF_LINE_WIDTH)
        local dx, dy = px - cx, py - cy
        local dl = math.max(1, math.sqrt(dx * dx + dy * dy))
        sasl.gl.drawCircle(px - dx / dl, py - dy / dl, 2.5, true, color)
        -- Tag past the true scale labels, running away from the rose.
        local rx, ry = projectRadial(F, lat0, lon0, brg_true, r_km)
        if rx then
            local ux, uy = (rx - cx) / math.max(1, pointDistance(cx, cy, rx, ry)), (ry - cy) / math.max(1, pointDistance(cx, cy, rx, ry))
            local tx, ty = rx + ux * 26, ry + uy * 20
            local align = ux >= 0.25 and TEXT_ALIGN_LEFT or (ux <= -0.25 and TEXT_ALIGN_RIGHT or TEXT_ALIGN_CENTER)
            drawMapLabel(font, tx, ty - half_h, text, lbl, false, false, align, color)
        end
    end

    local hdg = normDeg(get(heading) or 0)
    pointer(hdg, r_km, TOOL_HDG_COLOR, t("map.tool.hdg", { deg = formatCourse(hdg) }))

    if nvu_navplan and nvu_navplan.Legs and #nvu_navplan.Legs > 0 then
        local idx = math.max(1, math.min(#nvu_navplan.Legs, tonumber(get(pa3_current_leg)) or 1))
        local leg = nvu_navplan.Legs[idx]
        local dtk = leg and tonumber(leg.DTK) or nil
        if dtk then
            pointer(magToTrue(dtk, magvar), mag_r_km, TOOL_MAG_COLOR, t("map.tool.dtk", { deg = formatCourse(dtk) }))
        end
    end

    -- Centre (move) and rim (resize) handles.
    local cross = math.min(10, r_px * 0.08)
    sasl.gl.drawWideLine(cx - cross, cy, cx + cross, cy, 1, TOOL_TRUE_COLOR)
    sasl.gl.drawWideLine(cx, cy - cross, cx, cy + cross, 1, TOOL_TRUE_COLOR)
    drawToolHandle(cx, cy, TOOL_TRUE_COLOR, isHot("protractor", index, "center"))
    local rx, ry = projectRadial(F, lat0, lon0, PROTRACTOR_SIZE_HANDLE_BRG, r_km)
    if rx then
        drawToolHandle(rx, ry, TOOL_TRUE_COLOR, isHot("protractor", index, "radius"))
    end
end

--------------------------------------------------------------------------------
-- Overlay pass
--------------------------------------------------------------------------------

-- Hint line for the active tool (bottom centre of the map), or nil.
function getActiveToolHint()
    local tool = toolbar_state.active_tool
    if tool == "pan" then return t("map.tool.hint.pan") end
    if not tool_instance_lists[tool] then return nil end
    return t("map.tool.hint." .. tool)
end

function drawToolHint(x, y, w, h)
    local hint = getActiveToolHint()
    if not hint then return end
    local a = getMapChromeLayout(x, y, w, h).tool_hint
    drawMapLabel(font, a.x, a.y, hint, CHROME_HINT_SIZE, false, false, TEXT_ALIGN_CENTER, TOOL_HINT_COLOR)
end

function drawToolOverlays(x, y, w, h)
    tool_view.x, tool_view.y, tool_view.w, tool_view.h = x, y, w, h
    tool_view.right = math.min(x + w, getMapChromeLayout(x, y, w, h).toolbar.x - 4)

    local F = toolFrame()
    for i, inst in ipairs(protractor_roses) do
        drawProtractorRoseInstance(F, inst, i)
    end
    for i, inst in ipairs(angles_instances) do
        drawAnglesInstance(F, inst, i)
    end
    for i, inst in ipairs(angles_free_instances) do
        drawAnglesFreeInstance(F, inst, i)
    end
    for i, inst in ipairs(measure_instances) do
        drawMeasureInstance(F, inst, i)
    end
end
