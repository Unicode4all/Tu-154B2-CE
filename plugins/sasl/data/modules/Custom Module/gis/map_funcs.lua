-- gis/map_funcs.lua: Map rendering utilities
-- Viewport calculations, visibility testing, and edge clipping for map rendering

local M = {}

-- Approximate degrees per kilometer at equator
M.DEG_PER_KM = 1 / 111.32

-- Maximum valid screen coordinate (for validation)
local MAX_SCREEN_COORD = 1000000

--------------------------------------------------------------------------------
-- Math Utilities
--------------------------------------------------------------------------------

--- Normalize angle to 0-360 range
--- @param a number
function M.angleTo360(a)
    a = a % 360
    if a < 0 then a = a + 360 end
    return a
end

--- Calculate remainder (modulo with rounding)
--- @param x number
--- @param y number
function M.remainder(x, y)
    return x - y * math.floor((x / y) + 0.5)
end

--- Calculate bearing between two points, normalized to 0-360
--- @param lat1 number
--- @param lon1 number
--- @param lat2 number
--- @param lon2 number
function M.calcBearing360(lat1, lon1, lat2, lon2)
    -- Requires calcBearing from nav_funcs.lua
    return M.angleTo360(calcBearing(lat1, lon1, lat2, lon2))
end

--- Get magnetic variation (returns easterly variation)
--- @param lat number
--- @param lon number
function M.getMagVarEast(lat, lon)
    return -sasl.getMagneticVariation(lat, lon) or 0
end

--- Convert magnetic bearing to true bearing
--- @param mag_brg number
--- @param magvar_east number
function M.magToTrue(mag_brg, magvar_east)
    return (mag_brg + magvar_east) % 360
end

--- Convert true bearing to magnetic bearing
--- @param true_brg number
--- @param magvar_east number
function M.trueToMag(true_brg, magvar_east)
    return (true_brg - magvar_east) % 360
end

--- Lighten a color by blending with white
--- @param color table
--- @param amt number
function M.lightenColor(color, amt)
    return {
        math.min(1.0, color[1] + (1.0 - color[1]) * amt),
        math.min(1.0, color[2] + (1.0 - color[2]) * amt),
        math.min(1.0, color[3] + (1.0 - color[3]) * amt),
        color[4] or 1.0
    }
end

--------------------------------------------------------------------------------
-- Coordinate Validation
--------------------------------------------------------------------------------

--- Check if a coordinate value is valid (not NaN, Inf, or extreme)
--- @param val any
function M.isValidCoord(val)
    if not val then return false end
    if val ~= val then return false end                            -- NaN check
    if val == math.huge or val == -math.huge then return false end -- Inf check
    if math.abs(val) > MAX_SCREEN_COORD then return false end      -- Extreme value check
    return true
end

--- Check if a point (x, y) has valid coordinates
--- @param px number
--- @param py number
function M.isValidPoint(px, py)
    return M.isValidCoord(px) and M.isValidCoord(py)
end

--------------------------------------------------------------------------------
-- Distance Calculations
--------------------------------------------------------------------------------

--- Calculate Euclidean distance between two points
--- @param x1 number
--- @param y1 number
--- @param x2 number
--- @param y2 number
function M.pointDistance(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

--- Calculate distance from point to line segment
--- @param px number
--- @param py number
--- @param x1 number
--- @param y1 number
--- @param x2 number
--- @param y2 number
function M.pointToSegmentDistance(px, py, x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    local len_sq = dx * dx + dy * dy
    if len_sq <= 0.0001 then
        return M.pointDistance(px, py, x1, y1)
    end
    local t = ((px - x1) * dx + (py - y1) * dy) / len_sq
    if t < 0 then
        return M.pointDistance(px, py, x1, y1)
    elseif t > 1 then
        return M.pointDistance(px, py, x2, y2)
    end
    local proj_x = x1 + t * dx
    local proj_y = y1 + t * dy
    return M.pointDistance(px, py, proj_x, proj_y)
end

--- Subdivide a sequence of points if segments are too long
-- This helps prevent extreme bezier curves when points are far apart
--- @param points table
--- @param max_segment_length number
function M.subdividePoints(points, max_segment_length)
    if #points < 2 then return points end

    local result = {}
    table.insert(result, points[1])

    for i = 2, #points do
        local p1 = points[i - 1]
        local p2 = points[i]
        local dist = M.pointDistance(p1.x, p1.y, p2.x, p2.y)

        if dist > max_segment_length then
            local num_subdivisions = math.ceil(dist / max_segment_length)
            for j = 1, num_subdivisions - 1 do
                local t = j / num_subdivisions
                table.insert(result, {
                    x = p1.x + (p2.x - p1.x) * t,
                    y = p1.y + (p2.y - p1.y) * t
                })
            end
        end

        table.insert(result, p2)
    end

    return result
end

--------------------------------------------------------------------------------
-- Viewport Calculations
--------------------------------------------------------------------------------

--- Compute viewport bounds in geographic coordinates
--- @param center_lat number
--- @param center_lon number
--- @param range_km number
--- @param margin_mult number
function M.computeViewport(center_lat, center_lon, range_km, margin_mult)
    margin_mult = margin_mult or 1.5
    local lat_range = range_km * M.DEG_PER_KM * margin_mult
    local cos_lat = math.max(math.cos(math.rad(center_lat)), 0.01)
    local lon_range = range_km * M.DEG_PER_KM * margin_mult / cos_lat

    return {
        min_lat = center_lat - lat_range,
        max_lat = center_lat + lat_range,
        min_lon = center_lon - lon_range,
        max_lon = center_lon + lon_range,
        range_km = range_km
    }
end

--- Check if a point is within a viewport
--- @param lat number
--- @param lon number
--- @param viewport table
function M.isInViewport(lat, lon, viewport)
    local POLAR_THRESHOLD = 70 -- degrees from equator
    local center_lat = (viewport.min_lat + viewport.max_lat) / 2

    -- For polar projections, only check latitude
    if center_lat > POLAR_THRESHOLD then
        return lat >= viewport.min_lat
    elseif center_lat < -POLAR_THRESHOLD then
        return lat <= viewport.max_lat
    end

    return lat >= viewport.min_lat and lat <= viewport.max_lat and
        lon >= viewport.min_lon and lon <= viewport.max_lon
end

--------------------------------------------------------------------------------
-- Visibility Testing
--------------------------------------------------------------------------------

--- Check if a segment's bounding box overlaps with visible viewport
-- Uses pre-computed bbox for O(1) visibility check
--- @param bbox table
--- @param center_lat number
--- @param center_lon number
--- @param lat_range number
--- @param lon_range number
function M.isSegmentPotentiallyVisible(bbox, center_lat, center_lon, lat_range, lon_range)
    if not bbox then return false end

    local view_min_lat = center_lat - lat_range
    local view_max_lat = center_lat + lat_range

    -- For polar projections (center near ±90°), all longitudes converge at the pole.
    -- Special handling for projections centered EXACTLY at the poles (90° or -90°)
    local POLAR_THRESHOLD = 70 -- degrees from equator
    local AT_POLE_THRESHOLD = 89 -- degrees - consider "at pole" if within 1° of actual pole

    if center_lat >= AT_POLE_THRESHOLD then
        -- Projection centered at North Pole (90°N)
        -- Viewport is a circular cap of angular radius = lat_range
        -- For gnomonic projection, we need much wider culling because features
        -- project onto the plane even when far from the pole
        -- Use a generous margin: keep everything within 2x lat_range, or at least down to 20°N
        local min_visible_lat = math.max(view_min_lat - lat_range, 20)
        return bbox.max_lat >= min_visible_lat
    elseif center_lat <= -AT_POLE_THRESHOLD then
        -- Projection centered at South Pole (-90°S)
        local max_visible_lat = math.min(view_max_lat + lat_range, -20)
        return bbox.min_lat <= max_visible_lat
    elseif center_lat > POLAR_THRESHOLD then
        -- North polar projection (not at exact pole): segment visible if any part is north of view's south edge
        return bbox.max_lat >= view_min_lat
    elseif center_lat < -POLAR_THRESHOLD then
        -- South polar projection (not at exact pole): segment visible if any part is south of view's north edge
        return bbox.min_lat <= view_max_lat
    end

    -- Standard rectangle overlap for equatorial/mid-latitude projections
    local view_min_lon = center_lon - lon_range
    local view_max_lon = center_lon + lon_range

    return not (bbox.max_lat < view_min_lat or bbox.min_lat > view_max_lat or
        bbox.max_lon < view_min_lon or bbox.min_lon > view_max_lon)
end

--- Check if a single point is within the visible viewport
--- @param lat number
--- @param lon number
--- @param view_center_lat number
--- @param view_center_lon number
--- @param lat_range number
--- @param lon_range number
function M.isPointVisible(lat, lon, view_center_lat, view_center_lon, lat_range, lon_range)
    local POLAR_THRESHOLD = 70 -- degrees from equator
    local AT_POLE_THRESHOLD = 89 -- degrees - consider "at pole" if within 1° of actual pole

    -- Special handling for projections centered exactly at the poles
    if view_center_lat >= AT_POLE_THRESHOLD then
        -- Projection centered at North Pole (90°N)
        -- Use generous margin for gnomonic projection (2x range or down to 20°N minimum)
        local min_visible_lat = math.max(view_center_lat - lat_range * 2, 20)
        return lat >= min_visible_lat
    elseif view_center_lat <= -AT_POLE_THRESHOLD then
        -- Projection centered at South Pole (-90°S)
        local max_visible_lat = math.min(view_center_lat + lat_range * 2, -20)
        return lat <= max_visible_lat
    elseif view_center_lat > POLAR_THRESHOLD then
        -- North polar: point visible if it's north of the view's south edge
        return lat >= (view_center_lat - lat_range)
    elseif view_center_lat < -POLAR_THRESHOLD then
        -- South polar: point visible if it's south of the view's north edge
        return lat <= (view_center_lat + lat_range)
    end

    -- Standard rectangle check for non-polar projections
    return lat >= (view_center_lat - lat_range) and lat <= (view_center_lat + lat_range) and
        lon >= (view_center_lon - lon_range) and lon <= (view_center_lon + lon_range)
end

--------------------------------------------------------------------------------
-- Edge Clipping
--------------------------------------------------------------------------------

--- Find interpolated crossing point between a valid and invalid vertex
-- Uses binary search in lat/lon space to find where projection becomes valid
function M.findEdgeCrossing(coord1, coord2, center_lat, center_lon, map_center_x, map_center_y, scale, proj_func,
                            valid_is_first)
    local valid_coord = valid_is_first and coord1 or coord2
    local invalid_coord = valid_is_first and coord2 or coord1

    -- Binary search for the edge crossing point
    local iterations = 8 -- Precision: 1/256 of the edge
    local t_valid = 0
    local t_invalid = 1

    for _ = 1, iterations do
        local t_mid = (t_valid + t_invalid) / 2
        local mid_lon = valid_coord[1] + t_mid * (invalid_coord[1] - valid_coord[1])
        local mid_lat = valid_coord[2] + t_mid * (invalid_coord[2] - valid_coord[2])

        local px, py = proj_func(center_lat, center_lon, mid_lat, mid_lon, map_center_x, map_center_y, scale)

        if px and py then
            t_valid = t_mid
        else
            t_invalid = t_mid
        end
    end

    -- Return the last valid point found
    local edge_lon = valid_coord[1] + t_valid * (invalid_coord[1] - valid_coord[1])
    local edge_lat = valid_coord[2] + t_valid * (invalid_coord[2] - valid_coord[2])
    local edge_px, edge_py = proj_func(center_lat, center_lon, edge_lat, edge_lon, map_center_x, map_center_y, scale)

    return edge_px, edge_py
end

--------------------------------------------------------------------------------
-- View State Management
--------------------------------------------------------------------------------

--- Build current view state table for caching comparison
function M.buildViewState(projection_type, map_center_mode, map_range_km, center_lat, center_lon,
                          pan_offset_x, pan_offset_y, map_center_x, map_center_y, scale, map_w, map_h, grid_rotation_deg)
    return {
        projection_type = projection_type,
        map_center_mode = map_center_mode,
        map_range_km = map_range_km,
        center_lat = center_lat,
        center_lon = center_lon,
        pan_offset_x = pan_offset_x,
        pan_offset_y = pan_offset_y,
        map_center_x = map_center_x,
        map_center_y = map_center_y,
        scale = scale,
        map_width = map_w,
        map_height = map_h,
        grid_rotation_deg = grid_rotation_deg,
    }
end

--- Check if view state has changed from cached state
--- @param new_state table
--- @param cached_state table
function M.viewStateChanged(new_state, cached_state)
    if not cached_state then return true end
    for k, v in pairs(new_state) do
        if cached_state[k] ~= v then
            return true
        end
    end
    return false
end

--- Check if view state has changed with detailed breakdown
-- Differentiates between projection changes (requiring re-projection) and pan-only changes
--- @param new_state table
--- @param cached_state table
function M.viewStateChangedDetailed(new_state, cached_state)
    if not cached_state then return true, true end

    -- Keys that affect projection calculations (require full re-projection)
    local projection_keys = {
        "projection_type", "map_center_mode", "map_range_km",
        "center_lat", "center_lon", "scale", "map_width", "map_height",
        "map_center_x", "map_center_y", "grid_rotation_deg"
    }

    local projection_changed = false
    for _, k in ipairs(projection_keys) do
        if new_state[k] ~= cached_state[k] then
            projection_changed = true
            break
        end
    end

    -- Pan offset changes (only require translation, not re-projection)
    local pan_changed = new_state.pan_offset_x ~= cached_state.pan_offset_x or
        new_state.pan_offset_y ~= cached_state.pan_offset_y

    return projection_changed, pan_changed
end

--------------------------------------------------------------------------------
-- Grid Spacing Calculation
--------------------------------------------------------------------------------

--- Calculate appropriate grid spacing based on map range
--- @param range_km number
function M.calculateGridSpacing(range_km)
    local approx_deg_range = range_km / 111

    if approx_deg_range < 2 then
        return 0.5
    elseif approx_deg_range < 5 then
        return 1
    elseif approx_deg_range < 10 then
        return 2
    elseif approx_deg_range < 20 then
        return 5
    else
        return 10
    end
end

--------------------------------------------------------------------------------
-- Coordinate Formatting
--------------------------------------------------------------------------------

--- Format coordinate as waypoint-style string (e.g., "N55W037")
--- @param lat number
--- @param lon number
function M.formatCoordAsWaypoint(lat, lon)
    local lat_dir = lat >= 0 and "N" or "S"
    local lon_dir = lon >= 0 and "E" or "W"
    return string.format("%s%02d%s%03d",
        lat_dir, math.floor(math.abs(lat) + 0.5),
        lon_dir, math.floor(math.abs(lon) + 0.5))
end

--- Format latitude as DMS string
--- @param lat number
function M.formatLatitude(lat)
    local dir = lat >= 0 and "N" or "S"
    lat = math.abs(lat)
    local deg = math.floor(lat)
    local min = math.floor((lat - deg) * 60)
    local sec = ((lat - deg) * 60 - min) * 60
    return string.format("%d°%02d'%05.2f\"%s", deg, min, sec, dir)
end

--- Format longitude as DMS string
--- @param lon number
function M.formatLongitude(lon)
    local dir = lon >= 0 and "E" or "W"
    lon = math.abs(lon)
    local deg = math.floor(lon)
    local min = math.floor((lon - deg) * 60)
    local sec = ((lon - deg) * 60 - min) * 60
    return string.format("%03d°%02d'%05.2f\"%s", deg, min, sec, dir)
end

--------------------------------------------------------------------------------
-- NVU Route Calculations
--------------------------------------------------------------------------------

--- Calculate NVU convergence angle (Fork angle)
--- @param routeStartLat number
--- @param routeStartLon number
--- @param endLat number
--- @param endLon number
function M.calcNVUConvergenceE(routeStartLat, routeStartLon, endLat, endLon)
    return M.calcBearing360(routeStartLat, routeStartLon, endLat, endLon) -
        (M.calcBearing360(endLat, endLon, routeStartLat, routeStartLon) - 180)
end

--- Compute NVU leg endpoint from S/Z/DTK values (standard method)
--- @param leg table
--- @param startLat number
--- @param startLon number
--- @param initLat number
--- @param initLon number
--- @param initMagVar number
function M.computeNVULegEndpoint(leg, startLat, startLon, initLat, initLon, initMagVar)
    local s_km = tonumber(leg.S) or 0
    local z_km = tonumber(leg.Z) or 0
    local dtk = tonumber(leg.DTK) or 0
    local grid_bearing = dtk - (initMagVar or 0)
    local s_nm = s_km / 1.852
    local z_nm = z_km / 1.852

    local sLat, sLon = calcDestOrtho(startLat, startLon, grid_bearing, s_nm, initLat, initLon)
    local endLat, endLon = sLat, sLon
    if math.abs(z_nm) > 0.001 then
        local cross_grid = grid_bearing + 90
        endLat, endLon = calcDestOrtho(endLat, endLon, cross_grid, z_nm, initLat, initLon)
    end

    local convergence = grid_convergence(initLat, initLon, startLat, startLon)
    local true_track = grid_bearing + convergence

    return endLat, endLon, true_track, sLat, sLon, grid_bearing, convergence
end

--- Compute NVU leg endpoint using X-NVU calculation method
--- @param leg table
--- @param startLat number
--- @param startLon number
--- @param routeStartLat number
--- @param routeStartLon number
--- @param initMagVar number
--- @param e_prev number
function M.computeNVULegEndpoint_XNVU(leg, startLat, startLon, routeStartLat, routeStartLon, initMagVar, e_prev)
    local s_km = tonumber(leg.S) or 0
    local z_km = tonumber(leg.Z) or 0
    local dtk = tonumber(leg.DTK) or 0 -- OZMPUv
    local s_nm = s_km / 1.852
    local z_nm = z_km / 1.852

    local ipu = dtk + (initMagVar or 0) - (e_prev or 0)

    local sLat, sLon = calcDest(startLat, startLon, ipu, s_nm)
    local endLat, endLon = sLat, sLon
    if math.abs(z_nm) > 0.001 then
        endLat, endLon = calcDest(endLat, endLon, ipu + 90, z_nm)
    end

    local e_next = M.calcNVUConvergenceE(routeStartLat, routeStartLon, endLat, endLon)
    return endLat, endLon, M.angleTo360(ipu), e_next, sLat, sLon, ipu
end

--- Build cache key for NVU route
--- @param legs table
--- @param init_pos table
function M.buildNVURouteKey(legs, init_pos)
    if not legs or #legs == 0 then return "empty" end
    local key_parts = {}
    for i = 1, math.min(#legs, 10) do -- Limit to first 10 legs for key
        local leg = legs[i]
        table.insert(key_parts, string.format("%s_%.1f_%.1f_%.1f",
            leg.NAME or "", leg.S or 0, leg.Z or 0, leg.DTK or 0))
    end
    if init_pos and init_pos.lat and init_pos.lon then
        table.insert(key_parts, string.format("@%.4f,%.4f", init_pos.lat, init_pos.lon))
    end
    return table.concat(key_parts, "|")
end

--- Resolve NVU route start position
--- @param legs table
--- @param ac_lat number
--- @param ac_lon number
function M.resolveNVURouteStart(legs, ac_lat, ac_lon)
    if not legs or #legs == 0 then return nil, nil end

    -- Try to get from first leg's START_LAT/START_LON
    local first_leg = legs[1]
    if first_leg and first_leg.START_LAT and first_leg.START_LON then
        return first_leg.START_LAT, first_leg.START_LON
    end

    -- Fallback to aircraft position if available
    if ac_lat and ac_lon then
        return ac_lat, ac_lon
    end

    -- Default fallback (should not happen in normal operation)
    return 0, 0
end

return M