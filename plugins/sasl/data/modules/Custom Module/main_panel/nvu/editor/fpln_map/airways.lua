--------------------------------------------------------------------------------
-- Flight Planner Map - airway caches and rendering
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Upper and lower ATS route segments. To keep segment counts sane, only
-- segments whose endpoints are currently-visible navaids are drawn, and only within a
-- viewport query. Airways used by the active FPLN (getAffectedAirwaySet) are highlighted.
--
-- buildAirwayScreenCacheProgressive : query the airway DB by viewport, project visible
--   segments, and collect per-VOR bearing data. buildAirwayVorNodeRenderData turns VOR
--   intersections into compass roses (mag-north arrow + bearing ticks toward each airway).
-- renderAirwayScreenCache : draw cached segments, one-way arrows, labels and bearing roses,
--   trimming segment ends against the rose circles. Pan applied at draw time.
-- getAirwayViaForLeg : reverse lookup of the airway name joining two fixes (route editor).
-- toggle/getAirwayLayer : layer state (toggles go through invalidateMapCaches).
--------------------------------------------------------------------------------


function getAffectedAirwaySet()
    local set = {}
    if not normal_fpln or not normal_fpln.waypoints or #normal_fpln.waypoints < 2 then
        return set
    end
    for i = 2, #normal_fpln.waypoints do
        local via = normal_fpln.waypoints[i].via
        if via and via ~= "" then
            set[via] = true
        end
    end
    return set
end

function getAirwayViaForLeg(from_name, to_name)
    if not from_name or not to_name then return nil end
    if not gis or not gis.airway_database or not gis.airway_database.getHighSegments then return nil end

    if gis.isAirwayCacheLoaded and not gis.isAirwayCacheLoaded() then
        if gis.isAirwayCacheLoading and gis.isAirwayCacheLoading() then
            return nil
        end
        gis.loadAirwayDatabase()
        if gis.isAirwayCacheLoaded and not gis.isAirwayCacheLoaded() then
            return nil
        end
    end

    local function findVia(segments)
        for _, seg in ipairs(segments) do
            if (seg.startId == from_name and seg.endId == to_name) or
                (seg.startId == to_name and seg.endId == from_name) then
                return seg.airwayNames and seg.airwayNames:match("([^%-]+)") or nil
            end
        end
        return nil
    end

    return findVia(gis.airway_database.getHighSegments()) or
        findVia(gis.airway_database.getLowSegments())
end

-- Toggle an airway layer by ID
function toggleAirwayLayer(layer_id)
    for _, layer in ipairs(airway_layers) do
        if layer.id == layer_id then
            layer.enabled = not layer.enabled
            invalidateMapCaches({ "airway_screen" })
            return layer.enabled
        end
    end
    return nil
end

-- Get an airway layer by ID
function getAirwayLayer(layer_id)
    for _, layer in ipairs(airway_layers) do
        if layer.id == layer_id then
            return layer
        end
    end
    return nil
end

-- Map airway fix types to X-Plane nav types for visibility filtering
function airwayFixTypeToNavType(fixType)
    if fixType == 11 then
        return NAV_FIX
    elseif fixType == 2 then
        return NAV_NDB
    elseif fixType == 3 then
        return NAV_VOR
    end
    return nil
end

function buildAirwayVorNodeRenderData(vor_nodes, center_lat, center_lon, map_center_x, map_center_y, scale, range_km,
                                      proj_type)
    local proj_func = proj_type == "mercator" and geoToMapMercator or geoToMap
    local scale_factor = AIRWAY_BEARING_SCALE_REF_KM / math.max(60, range_km)
    scale_factor = math.max(AIRWAY_BEARING_SCALE_MIN, math.min(AIRWAY_BEARING_SCALE_MAX, scale_factor))
    local radius_px = AIRWAY_BEARING_CIRCLE_RADIUS_PX * scale_factor
    local radius_km = radius_px / math.max(0.001, scale)
    local label_km = (AIRWAY_BEARING_TICK_LEN_PX + 10) / math.max(0.001, scale)
    local mag_arrow_km = (AIRWAY_BEARING_TICK_LEN_PX + 6) / math.max(0.001, scale)

    for _, node in pairs(vor_nodes or {}) do
        local mag_decl = getMagVarEast(node.lat, node.lon)
        local render = {
            poly = {},
            tick_segments = {},
            tick_labels = {},
            bearing_segments = {},
            bearing_labels = {},
            mag_arrow = nil,
            mag_decl = mag_decl,
        }

        for deg = 0, 360, 10 do
            local true_brg = magToTrue(deg, mag_decl)
            local lat, lon = geodesic.destinationPoint(node.lat, node.lon, true_brg, radius_km)
            local px, py = proj_func(center_lat, center_lon, lat, lon, map_center_x, map_center_y, scale)
            if px and py then
                render.poly[#render.poly + 1] = { px, py }
            end
        end

        for deg_mag = 0, 350, 10 do
            local tick_len = (deg_mag % 30 == 0) and AIRWAY_BEARING_TICK_LEN_PX or (AIRWAY_BEARING_TICK_LEN_PX * 0.6)
            local tick_km = tick_len / math.max(0.001, scale)
            local true_brg = magToTrue(deg_mag, mag_decl)
            local lat1, lon1 = geodesic.destinationPoint(node.lat, node.lon, true_brg, radius_km)
            local lat2, lon2 = geodesic.destinationPoint(node.lat, node.lon, true_brg, radius_km + tick_km)
            local px1, py1 = proj_func(center_lat, center_lon, lat1, lon1, map_center_x, map_center_y, scale)
            local px2, py2 = proj_func(center_lat, center_lon, lat2, lon2, map_center_x, map_center_y, scale)
            if px1 and py1 and px2 and py2 then
                render.tick_segments[#render.tick_segments + 1] = { px1, py1, px2, py2 }
                if deg_mag % 30 == 0 then
                    local lat3, lon3 = geodesic.destinationPoint(node.lat, node.lon, true_brg, radius_km + label_km)
                    local px3, py3 = proj_func(center_lat, center_lon, lat3, lon3, map_center_x, map_center_y, scale)
                    if px3 and py3 then
                        render.tick_labels[#render.tick_labels + 1] = {
                            x = px3,
                            y = py3,
                            text = string.format("%02d", deg_mag)
                        }
                    end
                end
            end
        end

        local mag_tip_lat, mag_tip_lon = geodesic.destinationPoint(node.lat, node.lon, magToTrue(0, mag_decl),
            radius_km + mag_arrow_km)
        local mx, my = proj_func(center_lat, center_lon, mag_tip_lat, mag_tip_lon, map_center_x, map_center_y, scale)
        if mx and my then
            render.mag_arrow = { x = node.px, y = node.py, tip_x = mx, tip_y = my }
        end

        for _, bearing in ipairs(node.bearings or {}) do
            local bearing_mag = trueToMag(bearing, mag_decl)
            local true_brg = magToTrue(bearing_mag, mag_decl)
            local lat1, lon1 = geodesic.destinationPoint(node.lat, node.lon, true_brg, radius_km)
            local lat2, lon2 = geodesic.destinationPoint(node.lat, node.lon, true_brg,
                radius_km + AIRWAY_BEARING_TICK_LEN_PX / math.max(0.001, scale))
            local lat3, lon3 = geodesic.destinationPoint(node.lat, node.lon, true_brg, radius_km + label_km)
            local px1, py1 = proj_func(center_lat, center_lon, lat1, lon1, map_center_x, map_center_y, scale)
            local px2, py2 = proj_func(center_lat, center_lon, lat2, lon2, map_center_x, map_center_y, scale)
            local px3, py3 = proj_func(center_lat, center_lon, lat3, lon3, map_center_x, map_center_y, scale)
            if px1 and py1 and px2 and py2 then
                render.bearing_segments[#render.bearing_segments + 1] = { px1, py1, px2, py2 }
                if px3 and py3 then
                    render.bearing_labels[#render.bearing_labels + 1] = {
                        x = px3,
                        y = py3,
                        text = string.format("%03d°", math.floor(bearing_mag + 0.5))
                    }
                end
            end
        end

        node.render = render
    end
end

function segmentNavaidsVisibleForSet(seg, visible_navaid_set)
    local startType = airwayFixTypeToNavType(seg.startType)
    local endType = airwayFixTypeToNavType(seg.endType)
    if not startType or not endType then
        return false
    end
    local startKey = seg.startId .. "_" .. startType
    local endKey = seg.endId .. "_" .. endType
    return visible_navaid_set[startKey] or visible_navaid_set[endKey]
end

function buildAirwayLayerCacheProgressive(layer, segments, center_lat, center_lon, map_center_x, map_center_y, scale,
                                          proj_type, affected_airways, visible_navaid_set, add_bearing_nodes, vor_nodes)
    local seg_cache = {}
    local label_cache = {}
    local processed = 0

    local function addVorBearing(key, lat, lon, px, py, bearing)
        if not bearing then return end
        local node = vor_nodes[key]
        if not node then
            node = { lat = lat, lon = lon, px = px, py = py, bearings = {}, bearing_set = {} }
            vor_nodes[key] = node
        else
            node.px = px or node.px
            node.py = py or node.py
        end
        local b = (bearing % 360)
        local b_key = math.floor(b + 0.5)
        if not node.bearing_set[b_key] then
            node.bearing_set[b_key] = true
            node.bearings[#node.bearings + 1] = b
        end
    end

    for _, seg in ipairs(segments) do
        if segmentNavaidsVisibleForSet(seg, visible_navaid_set) and
            seg.startLat and seg.startLon and seg.endLat and seg.endLon then
            local px1, py1, px2, py2
            if proj_type == "mercator" then
                px1, py1 = geoToMapMercator(center_lat, center_lon, seg.startLat, seg.startLon,
                    map_center_x, map_center_y, scale)
                px2, py2 = geoToMapMercator(center_lat, center_lon, seg.endLat, seg.endLon,
                    map_center_x, map_center_y, scale)
            else
                px1, py1 = geoToMap(center_lat, center_lon, seg.startLat, seg.startLon,
                    map_center_x, map_center_y, scale)
                px2, py2 = geoToMap(center_lat, center_lon, seg.endLat, seg.endLon,
                    map_center_x, map_center_y, scale)
            end

            if px1 and py1 and px2 and py2 then
                local affected = false
                if seg.airwayNames and next(affected_airways) ~= nil then
                    for name in seg.airwayNames:gmatch("[^%-]+") do
                        if affected_airways[name] then
                            affected = true
                            break
                        end
                    end
                end

                local start_vor_key
                local end_vor_key
                if add_bearing_nodes then
                    local startType = airwayFixTypeToNavType(seg.startType)
                    local endType = airwayFixTypeToNavType(seg.endType)
                    if startType == NAV_VOR then
                        start_vor_key = seg.startId .. "_VOR"
                        addVorBearing(start_vor_key, seg.startLat, seg.startLon, px1, py1,
                            initialBearing(seg.startLat, seg.startLon, seg.endLat, seg.endLon))
                    end
                    if endType == NAV_VOR then
                        end_vor_key = seg.endId .. "_VOR"
                        addVorBearing(end_vor_key, seg.endLat, seg.endLon, px2, py2,
                            initialBearing(seg.endLat, seg.endLon, seg.startLat, seg.startLon))
                    end
                end

                seg_cache[#seg_cache + 1] = {
                    x1 = px1,
                    y1 = py1,
                    x2 = px2,
                    y2 = py2,
                    affected = affected,
                    start_vor_key = start_vor_key,
                    end_vor_key = end_vor_key,
                    direction = seg.direction,
                    airwayNames = seg.airwayNames,
                    level = seg.level,
                    startId = seg.startId,
                    endId = seg.endId,
                    startType = seg.startType,
                    endType = seg.endType,
                    startLat = seg.startLat,
                    startLon = seg.startLon,
                    endLat = seg.endLat,
                    endLon = seg.endLon,
                }

                local dx = px2 - px1
                local dy = py2 - py1
                local len_sq = dx * dx + dy * dy
                if len_sq >= (60 * 60) and seg.airwayNames then
                    local label = seg.airwayNames:match("([^%-]+)") or seg.airwayNames
                    if label and label ~= "" then
                        label_cache[#label_cache + 1] = {
                            x = (px1 + px2) * 0.5,
                            y = (py1 + py2) * 0.5,
                            text = label,
                            affected = affected_airways[label] == true
                        }
                    end
                end
            end
        end

        processed = processed + 1
        if processed % AIRWAY_BUILD_SLICE_SEGMENTS == 0 then
            coroutine.yield()
        end
    end

    return {
        segments = seg_cache,
        labels = label_cache
    }
end

function buildAirwayScreenCacheProgressive(center_lat, center_lon, map_center_x, map_center_y, scale, range_km, proj_type)
    local any_enabled = false
    for _, layer in ipairs(airway_layers) do
        if layer.enabled then
            any_enabled = true
            break
        end
    end
    if not any_enabled then
        airway_screen_cache.layers = {}
        airway_screen_cache.vor_nodes = {}
        airway_screen_cache.valid = true
        return
    end

    if not gis.isAirwayCacheLoaded() or gis.isAirwayCacheLoading() then
        return
    end

    local affected_airways = getAffectedAirwaySet()
    local visible_navaid_set = {}
    for _, entry in pairs(visibleNavaids) do
        local nav = entry.nav
        if nav and nav.id and nav.type then
            visible_navaid_set[nav.id .. "_" .. nav.type] = true
        end
    end
    for _, entry in pairs(visibleRSBN) do
        local nav = entry.nav
        if nav and nav.id and nav.type then
            visible_navaid_set[nav.id .. "_" .. nav.type] = true
        end
    end
    if next(visible_navaid_set) == nil then
        airway_screen_cache.layers = {}
        airway_screen_cache.vor_nodes = {}
        airway_screen_cache.valid = true
        return
    end

    local viewport = currentViewport
    if not viewport or not viewport.min_lat then
        viewport = map_funcs.computeViewport(center_lat, center_lon, range_km, 2.5)
    end

    local highSegments, lowSegments = {}, {}
    if viewport and viewport.min_lat then
        highSegments = gis.airway_database.queryViewport(
            viewport.min_lat, viewport.max_lat, viewport.min_lon, viewport.max_lon, 2)
        lowSegments = gis.airway_database.queryViewport(
            viewport.min_lat, viewport.max_lat, viewport.min_lon, viewport.max_lon, 1)
    end

    airway_screen_cache.layers = {}
    local vor_nodes = {}
    local add_bearing_nodes = range_km <= AIRWAY_BEARING_MAX_RANGE_KM
    airway_screen_cache.vor_nodes = {}
    airway_screen_cache.valid = true

    for _, layer in ipairs(airway_layers) do
        if layer.enabled then
            local in_range = true
            if layer.minRangeKm and range_km < layer.minRangeKm then
                in_range = false
            end
            if layer.maxRangeKm and range_km > layer.maxRangeKm then
                in_range = false
            end

            if in_range then
                local segments = layer.level == 2 and highSegments or lowSegments
                airway_screen_cache.layers[layer.id] = buildAirwayLayerCacheProgressive(layer, segments, center_lat,
                    center_lon,
                    map_center_x, map_center_y, scale, proj_type, affected_airways, visible_navaid_set,
                    add_bearing_nodes, vor_nodes)
            end
        end
    end

    local intersections = {}
    if add_bearing_nodes then
        for key, node in pairs(vor_nodes) do
            if #node.bearings >= 2 then
                table.sort(node.bearings, function(a, b) return a < b end)
                intersections[key] = node
            end
        end
    end

    buildAirwayVorNodeRenderData(intersections, center_lat, center_lon, map_center_x, map_center_y, scale, range_km,
        proj_type)
    airway_screen_cache.vor_nodes = intersections
end

renderAirwayScreenCache = function(pan_offset_px_x, pan_offset_px_y, map_x, map_y, map_w, map_h)
    if not airway_screen_cache.valid then
        return
    end

    local vor_nodes = airway_screen_cache.vor_nodes or {}
    local scale_factor = AIRWAY_BEARING_SCALE_REF_KM / math.max(60, map_view.range_km)
    scale_factor = math.max(AIRWAY_BEARING_SCALE_MIN, math.min(AIRWAY_BEARING_SCALE_MAX, scale_factor))
    local radius_px = AIRWAY_BEARING_CIRCLE_RADIUS_PX * scale_factor
    local arrow_len = math.max(8, AIRWAY_DIR_ARROW_LEN_PX * scale_factor)
    local arrow_w = math.max(4, AIRWAY_DIR_ARROW_W_PX * scale_factor)
    local vor_masks = {}

    for key, node in pairs(vor_nodes) do
        local render = node.render
        if render and render.poly and #render.poly >= 3 then
            local poly = {}
            for i = 1, #render.poly do
                poly[#poly + 1] = {
                    render.poly[i][1] + pan_offset_px_x,
                    render.poly[i][2] + pan_offset_px_y
                }
            end
            vor_masks[key] = {
                cx = node.px + pan_offset_px_x,
                cy = node.py + pan_offset_px_y,
                poly = poly,
                render = render
            }
        end
    end

    for _, layer in ipairs(airway_layers) do
        if layer.enabled then
            local layer_cache = airway_screen_cache.layers[layer.id]
            if layer_cache and layer_cache.segments then
                for _, seg in ipairs(layer_cache.segments) do
                    local seg_color = seg.affected and AIRWAY_HIGHLIGHT_COLOR or layer.color
                    if seg.direction == "F" or seg.direction == "B" then
                        seg_color = lightenColor(seg_color, AIRWAY_ONEWAY_LIGHTEN)
                    end
                    local x1 = seg.x1 + pan_offset_px_x
                    local y1 = seg.y1 + pan_offset_px_y
                    local x2 = seg.x2 + pan_offset_px_x
                    local y2 = seg.y2 + pan_offset_px_y
                    local skip_seg = false

                    local start_node = seg.start_vor_key and vor_masks[seg.start_vor_key]
                    if start_node then
                        local ix, iy = rayIntersectPolygon(start_node.cx, start_node.cy, x2, y2, start_node.poly)
                        if ix and iy then
                            x1, y1 = ix, iy
                        else
                            skip_seg = true
                        end
                    end

                    local end_node = seg.end_vor_key and vor_masks[seg.end_vor_key]
                    if not skip_seg and end_node then
                        local ix, iy = rayIntersectPolygon(end_node.cx, end_node.cy, x1, y1, end_node.poly)
                        if ix and iy then
                            x2, y2 = ix, iy
                        else
                            skip_seg = true
                        end
                    end

                    if not skip_seg then
                        sasl.gl.drawLine(x1, y1, x2, y2, seg_color)

                        if seg.direction == "F" or seg.direction == "B" then
                            local ax1, ay1, ax2, ay2 = x1, y1, x2, y2
                            if seg.direction == "B" then
                                ax1, ay1, ax2, ay2 = x2, y2, x1, y1
                            end
                            local dx = ax2 - ax1
                            local dy = ay2 - ay1
                            local len = math.sqrt(dx * dx + dy * dy)
                            if len > arrow_len * 1.2 then
                                local ux = dx / len
                                local uy = dy / len
                                local mx = (ax1 + ax2) * 0.5
                                local my = (ay1 + ay2) * 0.5
                                local tip_x = mx + ux * (arrow_len * 0.5)
                                local tip_y = my + uy * (arrow_len * 0.5)
                                local base_x = mx - ux * (arrow_len * 0.5)
                                local base_y = my - uy * (arrow_len * 0.5)
                                local nx = -uy
                                local ny = ux
                                local left_x = tip_x - ux * (arrow_len * 0.4) + nx * (arrow_w * 0.5)
                                local left_y = tip_y - uy * (arrow_len * 0.4) + ny * (arrow_w * 0.5)
                                local right_x = tip_x - ux * (arrow_len * 0.4) - nx * (arrow_w * 0.5)
                                local right_y = tip_y - uy * (arrow_len * 0.4) - ny * (arrow_w * 0.5)
                                sasl.gl.drawLine(base_x, base_y, tip_x, tip_y, seg_color)
                                sasl.gl.drawLine(tip_x, tip_y, left_x, left_y, seg_color)
                                sasl.gl.drawLine(tip_x, tip_y, right_x, right_y, seg_color)
                            end
                        end
                    end
                end
            end

            if layer_cache and layer_cache.labels then
                local font_size = math.max(10, (layer.labelSize or 9) + 2)
                local padding_x = 3
                local padding_y = 2
                local box_color = { 0.02, 0.02, 0.02, 0.7 }
                local margin = 10

                for _, label in ipairs(layer_cache.labels) do
                    local lx = label.x + pan_offset_px_x
                    local ly = label.y + pan_offset_px_y
                    if lx >= map_x - margin and lx <= map_x + map_w + margin and
                        ly >= map_y - margin and ly <= map_y + map_h + margin then
                        local text = label.text
                        local text_w = #text * font_size * 0.6
                        local text_h = font_size
                        local box_x = lx - text_w * 0.5 - padding_x
                        local box_y = ly - text_h * 0.5 - padding_y
                        local box_w = text_w + padding_x * 2
                        local box_h = text_h + padding_y * 2
                        local text_color = label.affected and AIRWAY_HIGHLIGHT_LABEL_COLOR or
                            (layer.labelColor or layer.color)
                        sasl.gl.drawRectangle(box_x, box_y, box_w, box_h, box_color)
                        drawMapText(font, lx, ly - text_h * 0.5, text, font_size, false, false,
                            TEXT_ALIGN_CENTER, text_color)
                    end
                end
            end
        end
    end

    -- Bearing circles at VOR intersections
    local circle_color = { 0.9, 0.9, 0.9, 0.6 }
    local bearing_color = { 0.95, 0.9, 0.2, 0.9 }
    local mag_color = { 0.2, 0.9, 0.9, 0.9 }
    local tick_color = { 0.8, 0.8, 0.9, 0.5 }
    for key, node in pairs(vor_nodes) do
        local mask = vor_masks[key]
        if not mask then
            goto continue_vor
        end
        local cx = mask.cx
        local cy = mask.cy
        if cx >= (map_x - 40) and cx <= (map_x + map_w + 40) and
            cy >= (map_y - 40) and cy <= (map_y + map_h + 40) then
            local render = mask.render

            local circle_pts = {}
            for i = 1, #mask.poly do
                circle_pts[#circle_pts + 1] = mask.poly[i][1]
                circle_pts[#circle_pts + 1] = mask.poly[i][2]
            end
            if #circle_pts >= 4 then
                sasl.gl.drawPolyLine(circle_pts, circle_color)
            end

            -- Compass tick marks every 10 degrees (major every 30)
            for _, seg in ipairs(render.tick_segments or {}) do
                sasl.gl.drawLine(seg[1] + pan_offset_px_x, seg[2] + pan_offset_px_y,
                    seg[3] + pan_offset_px_x, seg[4] + pan_offset_px_y, tick_color)
            end
            for _, label in ipairs(render.tick_labels or {}) do
                drawMapText(font, label.x + pan_offset_px_x, label.y + pan_offset_px_y - AIRWAY_BEARING_LABEL_SIZE * 0.5,
                    label.text,
                    AIRWAY_BEARING_LABEL_SIZE, false, false, TEXT_ALIGN_CENTER, tick_color)
            end

            -- Magnetic north reference arrow
            local mag_arrow = render.mag_arrow
            if mag_arrow then
                local mx = mag_arrow.tip_x + pan_offset_px_x
                local my = mag_arrow.tip_y + pan_offset_px_y
                sasl.gl.drawLine(cx, cy, mx, my, mag_color)
                local dx = mx - cx
                local dy = my - cy
                local len = math.sqrt(dx * dx + dy * dy)
                if len > 1 then
                    local ux = dx / len
                    local uy = dy / len
                    local ah = 5
                    local left_x = mx - ux * (ah * 0.8) - uy * (ah * 0.6)
                    local left_y = my - uy * (ah * 0.8) + ux * (ah * 0.6)
                    local right_x = mx - ux * (ah * 0.8) + uy * (ah * 0.6)
                    local right_y = my - uy * (ah * 0.8) - ux * (ah * 0.6)
                    sasl.gl.drawLine(mx, my, left_x, left_y, mag_color)
                    sasl.gl.drawLine(mx, my, right_x, right_y, mag_color)
                end
            end

            for idx, seg in ipairs(render.bearing_segments or {}) do
                sasl.gl.drawLine(seg[1] + pan_offset_px_x, seg[2] + pan_offset_px_y,
                    seg[3] + pan_offset_px_x, seg[4] + pan_offset_px_y, bearing_color)
                local label = render.bearing_labels and render.bearing_labels[idx]
                if label then
                    drawMapText(font, label.x + pan_offset_px_x,
                        label.y + pan_offset_px_y - AIRWAY_BEARING_LABEL_SIZE * 0.5,
                        label.text,
                        AIRWAY_BEARING_LABEL_SIZE, false, false, TEXT_ALIGN_CENTER, bearing_color)
                end
            end
        end
        ::continue_vor::
    end
end

-- Baked layer: airway segments, labels and VOR bearing roses (transparent overlay).
registerMapLayer({
    id = "airways",
    z = 10,
    bake_priority = 3,
    draw = function(ctx)
        renderAirwayScreenCache(ctx.pan_offset_px_x, ctx.pan_offset_px_y, ctx.x, ctx.y, ctx.w, ctx.h)
    end,
})
