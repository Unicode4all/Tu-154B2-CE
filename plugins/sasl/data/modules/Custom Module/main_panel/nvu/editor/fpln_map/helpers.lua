--------------------------------------------------------------------------------
-- Flight Planner Map - small cross-file drawing/format helpers
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Grab-bag of leaf utilities with no subsystem state of their own. Public API:
--   Color    : withAlpha, mixColor, resolveVectorLayerColors
--   Geometry : rayIntersectPolygon, rayIntersectCircle
--   Drawing  : drawMapText (the single text entry point - applies the 1.5x font
--              scale used everywhere), drawMapBusyIndicator, drawBezierCurve
--   Format   : formatMapRangeKm, formatScaleDistance, getNiceScaleLengthKm
--   View diff: getMapRangeRefreshThresholdKm, getMapCenterRefreshThresholdDeg,
--              hasMapRangeChanged, hasMapCenterChanged (hysteresis for cache rebuilds)
--   Misc     : getSimBriefPayload, isVisible (true only while the map tab is active)
--------------------------------------------------------------------------------


function withAlpha(color, alpha)
    color = color or { 1, 1, 1, 1 }
    return { color[1], color[2], color[3], alpha ~= nil and alpha or color[4] or 1 }
end

function mixColor(a, b, amount)
    a = a or { 0, 0, 0, 1 }
    b = b or { 1, 1, 1, 1 }
    amount = math.max(0, math.min(1, amount or 0))
    return {
        (a[1] or 0) + ((b[1] or 0) - (a[1] or 0)) * amount,
        (a[2] or 0) + ((b[2] or 0) - (a[2] or 0)) * amount,
        (a[3] or 0) + ((b[3] or 0) - (a[3] or 0)) * amount,
        (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * amount,
    }
end

-- Vector layer colours come straight from the layer table (config.lua). They are chart
-- colours and must not follow the EFB accent: land tinted by an amber accent read as
-- olive mud and clashed with the amber procedure/aircraft symbols.
function resolveVectorLayerColors(layer)
    local line_color = layer.color or MAP_LAND_OUTLINE
    return line_color, layer.fillColor, layer.labelColor or line_color
end

function getSimBriefPayload()
    local service = simbrief_service
    local session = simbrief_session

    if type(service) ~= "table" or type(service.get_state) ~= "function" or session == nil then
        return nil
    end

    local simbrief_state = service.get_state(session)
    if type(simbrief_state) ~= "table" then
        return nil
    end

    return simbrief_state.last_payload
end

-- Extra map coverage on each side for panning.
function getMapRtMarginFrac()
    return 0.3
end

function drawMapText(font, x, y, text, size, isBold, isItalic, alignment, color)
    size = size * 1.5
    sasl.gl.drawText(font, x, y, text, size, isBold, isItalic,
        alignment, color)
end

-- On-map label (navaid idents, route and procedure text): drawMapText over a 1 px dark
-- halo, so labels stay legible where they cross lines, fills and other symbols.
-- Chrome text sits on its own panels and keeps using plain drawMapText.
local LABEL_HALO_OFFSETS = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }

function drawMapLabel(font, x, y, text, size, isBold, isItalic, alignment, color)
    local px = size * 1.5
    local halo = withAlpha(MAP_HALO_COLOR, MAP_HALO_COLOR[4] * (color[4] or 1))
    for _, o in ipairs(LABEL_HALO_OFFSETS) do
        sasl.gl.drawText(font, x + o[1], y + o[2], text, px, isBold, isItalic, alignment, halo)
    end
    sasl.gl.drawText(font, x, y, text, px, isBold, isItalic, alignment, color)
end

-- drawMapLabel rotated about (x, y) by angle degrees clockwise (labels laid along a line).
function drawRotatedMapLabel(font, x, y, angle, text, size, isBold, alignment, color)
    local px = size * 1.5
    local halo = withAlpha(MAP_HALO_COLOR, MAP_HALO_COLOR[4] * (color[4] or 1))
    for _, o in ipairs(LABEL_HALO_OFFSETS) do
        sasl.gl.drawRotatedText(font, x + o[1], y + o[2], x + o[1], y + o[2], angle, text, px, isBold, false,
            alignment, halo)
    end
    sasl.gl.drawRotatedText(font, x, y, x, y, angle, text, px, isBold, false, alignment, color)
end

-- Route strokes: a wide coloured line over a darker, wider casing. Segments are batched
-- between beginRouteStroke/endRouteStroke so every casing is drawn before any line, and
-- joints get round caps; otherwise a later segment's casing would notch the earlier line.
local route_stroke = { segments = {}, color = false, width = 1 }

function beginRouteStroke(color, width)
    route_stroke.segments = {}
    route_stroke.color = color
    route_stroke.width = width or 1
end

function addRouteStrokeSegment(x1, y1, x2, y2)
    local s = route_stroke.segments
    s[#s + 1] = { x1, y1, x2, y2 }
end

local function strokeSegments(segments, width, color)
    local r = width * 0.5
    for _, seg in ipairs(segments) do
        sasl.gl.drawWideLine(seg[1], seg[2], seg[3], seg[4], width, color)
    end
    if width > 1.5 then
        for _, seg in ipairs(segments) do
            sasl.gl.drawCircle(seg[1], seg[2], r, true, color)
            sasl.gl.drawCircle(seg[3], seg[4], r, true, color)
        end
    end
end

function endRouteStroke()
    local segments = route_stroke.segments
    if #segments > 0 and route_stroke.color then
        local color = route_stroke.color
        local casing = withAlpha(MAP_HALO_COLOR, MAP_HALO_COLOR[4] * (color[4] or 1))
        strokeSegments(segments, route_stroke.width + ROUTE_CASING_WIDTH * 2, casing)
        strokeSegments(segments, route_stroke.width, color)
    end
    route_stroke.segments = {}
    route_stroke.color = false
end

-- Cased curve through screen points (great-circle legs in Mercator/perspective).
function drawCasedCurve(points, color, width)
    local casing = withAlpha(MAP_HALO_COLOR, MAP_HALO_COLOR[4] * (color[4] or 1))
    drawBezierCurve(points, casing, false, width + ROUTE_CASING_WIDTH * 2)
    drawBezierCurve(points, color, false, width)
end

function drawMapBusyIndicator(x, y, w, h)
    if not isMapBackgroundWorkRunning() then
        return
    end

    local slot = getMapChromeLayout(x, y, w, h).busy
    local box_size = slot.w
    local center_x = slot.x + box_size * 0.5
    local center_y = slot.y + box_size * 0.5
    local radius = 6
    local dot_radius = 1.6
    local bg_color = { 0.05, 0.07, 0.09, 0.82 }
    local frame_color = withAlpha(theme.colors.border or theme.colors.text or { 1, 1, 1, 1 }, 0.85)
    local spinner_color = theme.colors.warning or theme.colors.value or theme.colors.text or { 1, 0.85, 0.25, 1 }
    local phase = math.floor(os.clock() * 10) % 8

    sasl.gl.drawRectangle(center_x - box_size * 0.5, center_y - box_size * 0.5, box_size, box_size, bg_color)
    sasl.gl.drawFrame(center_x - box_size * 0.5, center_y - box_size * 0.5, box_size, box_size, frame_color)

    for i = 0, 7 do
        local angle = math.rad(i * 45)
        local dot_x = center_x + math.cos(angle) * radius
        local dot_y = center_y + math.sin(angle) * radius
        local trail = (i - phase) % 8
        local alpha = 0.16
        if trail == 0 then
            alpha = 1.0
        elseif trail == 1 then
            alpha = 0.7
        elseif trail == 2 then
            alpha = 0.45
        elseif trail == 3 then
            alpha = 0.28
        end

        sasl.gl.drawCircle(dot_x, dot_y, dot_radius, true, withAlpha(spinner_color, alpha))
    end
end

function rayIntersectPolygon(cx, cy, tx, ty, poly)
    local dx = tx - cx
    local dy = ty - cy
    local best_t = nil
    local best_x, best_y = nil, nil

    for i = 1, #poly do
        local p1 = poly[i]
        local p2 = poly[(i % #poly) + 1]
        local sx = p2[1] - p1[1]
        local sy = p2[2] - p1[2]
        local denom = dx * sy - dy * sx
        if math.abs(denom) > 1e-6 then
            local qx = p1[1] - cx
            local qy = p1[2] - cy
            local t = (qx * sy - qy * sx) / denom
            local u = (qx * dy - qy * dx) / denom
            if t >= 0 and u >= 0 and u <= 1 then
                if not best_t or t < best_t then
                    best_t = t
                    best_x = cx + dx * t
                    best_y = cy + dy * t
                end
            end
        end
    end

    return best_x, best_y
end

function rayIntersectCircle(cx, cy, tx, ty, radius)
    local dx = tx - cx
    local dy = ty - cy
    local len = math.sqrt(dx * dx + dy * dy)
    if len <= math.max(1e-6, radius or 0) then
        return nil, nil
    end

    local scale = radius / len
    return cx + dx * scale, cy + dy * scale
end

-- Draw a smooth curve through an array of points using quadratic bezier segments
-- points: array of {x, y} tables, color: RGBA table, close: boolean to close the curve
function drawBezierCurve(points, color, close, line_width)
    if #points < 2 then return end
    line_width = line_width or 1

    local function drawLineWithWidth(x1, y1, x2, y2)
        if line_width > 1 then
            sasl.gl.saveInternalLineState()
            sasl.gl.setInternalLineWidth(line_width)
            sasl.gl.drawLine(x1, y1, x2, y2, color)
            sasl.gl.restoreInternalLineState()
        else
            sasl.gl.drawLine(x1, y1, x2, y2, color)
        end
    end

    local function drawPolyLineWithWidth(poly)
        if line_width > 1 then
            sasl.gl.saveInternalLineState()
            sasl.gl.setInternalLineWidth(line_width)
            sasl.gl.drawPolyLine(poly, color)
            sasl.gl.restoreInternalLineState()
        else
            sasl.gl.drawPolyLine(poly, color)
        end
    end

    -- Maximum distance between consecutive points before we fall back to polyline
    -- This prevents extreme bezier curves when projection creates very distant control points
    local MAX_BEZIER_SEGMENT_DIST = 2000

    -- Maximum distance for subdivision (smaller = more subdivisions)
    local MAX_SUBDIVISION_DIST = 1000

    -- Filter out any invalid points
    local valid_points = {}
    for _, pt in ipairs(points) do
        if isValidPoint(pt.x, pt.y) then
            table.insert(valid_points, pt)
        end
    end

    if #valid_points < 2 then return end

    -- Subdivide long segments to prevent extreme curves
    valid_points = subdividePoints(valid_points, MAX_SUBDIVISION_DIST)

    if #valid_points == 2 then
        -- Just two points, draw a line
        drawLineWithWidth(valid_points[1].x, valid_points[1].y, valid_points[2].x, valid_points[2].y)
        return
    end

    -- Check if any segment is too long - if so, fall back to simple polyline
    local max_dist = 0
    for i = 2, #valid_points do
        local dist = pointDistance(valid_points[i - 1].x, valid_points[i - 1].y, valid_points[i].x, valid_points[i].y)
        max_dist = math.max(max_dist, dist)
    end

    -- If segments are too long, use polyline instead of bezier to avoid extreme curves
    if max_dist > MAX_BEZIER_SEGMENT_DIST then
        local poly = {}
        for _, pt in ipairs(valid_points) do
            table.insert(poly, pt.x)
            table.insert(poly, pt.y)
        end
        if #poly >= 4 then
            drawPolyLineWithWidth(poly)
        end
        return
    end

    -- For smooth curves through points, we use quadratic bezier with:
    -- - Start at midpoint between p[i] and p[i+1]
    -- - Control point at p[i+1]
    -- - End at midpoint between p[i+1] and p[i+2]
    -- This creates a smooth C1-continuous curve

    local n = #valid_points

    -- Draw first segment: from p[1] to midpoint(p[1], p[2]) with control at p[1]
    local mid_x = (valid_points[1].x + valid_points[2].x) / 2
    local mid_y = (valid_points[1].y + valid_points[2].y) / 2
    drawLineWithWidth(valid_points[1].x, valid_points[1].y, mid_x, mid_y)

    -- Draw middle segments using bezier
    for i = 2, n - 1 do
        local p1 = valid_points[i - 1]
        local p2 = valid_points[i]
        local p3 = valid_points[i + 1]

        local start_x = (p1.x + p2.x) / 2
        local start_y = (p1.y + p2.y) / 2
        local end_x = (p2.x + p3.x) / 2
        local end_y = (p2.y + p3.y) / 2

        -- Use quadratic bezier: start -> control (p2) -> end
        sasl.gl.drawWideBezierLineQAdaptive(start_x, start_y, p2.x, p2.y, end_x, end_y, line_width, color)
    end

    -- Draw last segment: from midpoint(p[n-1], p[n]) to p[n]
    local last_mid_x = (valid_points[n - 1].x + valid_points[n].x) / 2
    local last_mid_y = (valid_points[n - 1].y + valid_points[n].y) / 2
    drawLineWithWidth(last_mid_x, last_mid_y, valid_points[n].x, valid_points[n].y)

    -- Close the curve if requested
    if close and n >= 3 then
        -- Connect last point back to first using bezier through midpoints
        local p1 = points[n - 1]
        local p2 = points[n]
        local p3 = points[1]
        local p4 = points[2]

        -- Segment from last point toward first
        local start_x = (p1.x + p2.x) / 2
        local start_y = (p1.y + p2.y) / 2
        local end_x = (p2.x + p3.x) / 2
        local end_y = (p2.y + p3.y) / 2
        sasl.gl.drawWideBezierLineQAdaptive(start_x, start_y, p2.x, p2.y, end_x, end_y, line_width, color)

        -- Segment completing the loop
        start_x = end_x
        start_y = end_y
        end_x = (p3.x + p4.x) / 2
        end_y = (p3.y + p4.y) / 2
        sasl.gl.drawWideBezierLineQAdaptive(start_x, start_y, p3.x, p3.y, end_x, end_y, line_width, color)
    end
end

-- Visibility check
function isVisible()
    return activeTab == "map"
end

function formatMapRangeKm(range_km)
    if not range_km then
        return "0"
    end
    if range_km >= 10 then
        return string.format("%d", math.floor(range_km + 0.5))
    end
    return string.format("%.1f", range_km)
end

function formatScaleDistance(scale_len_km)
    local km, m = t("map.unit.km"), t("map.unit.m")
    if not scale_len_km then
        return "0 " .. km
    end
    if scale_len_km < 1 then
        return string.format("%d %s", math.floor(scale_len_km * 1000 + 0.5), m)
    end
    if scale_len_km >= 10 then
        return string.format("%d %s", math.floor(scale_len_km + 0.5), km)
    end
    if math.abs(scale_len_km - math.floor(scale_len_km + 0.5)) < 0.05 then
        return string.format("%d %s", math.floor(scale_len_km + 0.5), km)
    end
    return string.format("%.1f %s", scale_len_km, km)
end

function getNiceScaleLengthKm(range_km)
    local target_km = math.max((range_km or 0) / 4, 0.05)
    local exponent = math.floor(math.log10(target_km))
    local base = 10 ^ exponent
    local candidates = { 1, 2, 5, 10 }
    local best = candidates[1] * base

    for _, candidate in ipairs(candidates) do
        local value = candidate * base
        if value <= target_km + 1e-9 then
            best = value
        else
            break
        end
    end

    return math.max(best, 0.05)
end

function getMapRangeRefreshThresholdKm(range_km)
    return math.max(0.1, math.min(10, (range_km or 0) * 0.1))
end

function getMapCenterRefreshThresholdDeg(range_km)
    return math.max(0.01, math.min(2.5, ((range_km or 0) / 111) * 0.35))
end

function hasMapRangeChanged(last_range_km, current_range_km)
    if last_range_km == nil or current_range_km == nil then
        return true
    end
    return math.abs(last_range_km - current_range_km) > getMapRangeRefreshThresholdKm(current_range_km)
end

function hasMapCenterChanged(last_lat, last_lon, current_lat, current_lon, range_km)
    local threshold_deg = getMapCenterRefreshThresholdDeg(range_km)
    return math.abs((last_lat or 0) - (current_lat or 0)) > threshold_deg or
        math.abs((last_lon or 0) - (current_lon or 0)) > threshold_deg
end
