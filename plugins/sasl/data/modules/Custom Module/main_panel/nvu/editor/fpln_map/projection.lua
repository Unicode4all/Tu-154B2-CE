--------------------------------------------------------------------------------
-- Flight Planner Map - map projections and grid caches
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Wraps the low-level gis.projections functions with the map's current settings
-- (map_view: projection, center mode, rotation, perspective altitude).
--
-- geoToMap / getProjectionFunc / getReverseProjectionFunc : forward and reverse
--   projection selected by map_view.projection ("gnomonic" | "mercator" | "grid" |
--   "perspective"). All layer builders project through these, never the raw ones.
-- build*GridCache : one graticule builder per projection (mercator/polar/equatorial/
--   start-gnomonic/perspective); drawGridFromCache paints a built grid with a pan offset.
-- getMapParams / getProjectionParams : resolve center/scale/screen-rect for callers
--   outside the update loop (input hit-testing, tools).
--------------------------------------------------------------------------------


geoToMap                              = function(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale)
    if map_view.projection == "grid" then
        return projections.geoToGrid(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale,
            map_view.grid_rot)
    elseif map_view.projection == "perspective" then
        -- Use perspective viewpoint center instead of ref_lat/ref_lon
        return projections.geoToPerspective(map_view.persp_lat, map_view.persp_lon,
            target_lat, target_lon, center_x, center_y, scale, map_view.persp_alt_km)
    end
    return projections.geoToGnomonic(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale)
end

getReverseProjectionFunc              = function(proj_type)
    if proj_type == "grid" then
        return function(ref_lat, ref_lon, px, py, center_x, center_y, scale)
            return projections.gridToGeo(ref_lat, ref_lon, px, py, center_x, center_y, scale, map_view.grid_rot)
        end
    elseif proj_type == "perspective" then
        return function(ref_lat, ref_lon, px, py, center_x, center_y, scale)
            -- Use perspective viewpoint center for reverse projection
            return projections.perspectiveToGeo(map_view.persp_lat, map_view.persp_lon,
                px, py, center_x, center_y, scale, map_view.persp_alt_km)
        end
    end
    return projections.getReverseProjectionFunc(proj_type)
end

getProjectionFunc                     = function(proj_type)
    if proj_type == "grid" then
        return function(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale)
            return projections.geoToGrid(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale,
                map_view.grid_rot)
        end
    elseif proj_type == "perspective" then
        return function(ref_lat, ref_lon, target_lat, target_lon, center_x, center_y, scale)
            -- Use perspective viewpoint center instead of ref_lat/ref_lon
            return projections.geoToPerspective(map_view.persp_lat, map_view.persp_lon,
                target_lat, target_lon, center_x, center_y, scale, map_view.persp_alt_km)
        end
    end
    return projections.getProjectionFunc(proj_type)
end

-- Return the aircraft's heading in screen coordinates.  A geographic heading
-- cannot be used directly for the icon: polar/grid rotations and perspective
-- projection all change the direction of a local north/east vector on screen.
-- Project a short great-circle tangent instead, so the icon follows the same
-- transform as every other map layer.
function getAircraftScreenHeading(ac_lat, ac_lon, ac_hdg, center_lat, center_lon, center_x, center_y, scale,
                                  ac_x, ac_y)
    local heading = tonumber(ac_hdg) or 0
    -- Mercator is conformal and never rotated, so true heading is already the screen
    -- heading. Sampling would break there: a tangent across the antimeridian wraps to the
    -- far map edge (icon flips 180°), and above the 85.05° clamp both samples share a y.
    if map_view.projection == "mercator" then
        return heading % 360
    end
    local proj_func = geoToMap

    if not ac_x or not ac_y then
        ac_x, ac_y = proj_func(center_lat, center_lon, ac_lat, ac_lon, center_x, center_y, scale)
    end
    if not ac_x or not ac_y then
        return heading
    end

    -- Use a small but visible distance at every map scale.  Trying both sides
    -- of the aircraft also keeps the tangent available when one side is just
    -- beyond the visible horizon in the perspective projection.
    local sample_km = math.max(0.25, math.min(2.0, (map_view.range_km or 25) * 0.01))
    local forward_lat, forward_lon = geodesic.destinationPoint(ac_lat, ac_lon, heading, sample_km)
    local reverse_lat, reverse_lon = geodesic.destinationPoint(ac_lat, ac_lon, heading + 180, sample_km)
    local forward_x, forward_y = proj_func(center_lat, center_lon, forward_lat, forward_lon,
        center_x, center_y, scale)
    local reverse_x, reverse_y = proj_func(center_lat, center_lon, reverse_lat, reverse_lon,
        center_x, center_y, scale)

    local dx, dy
    if forward_x and forward_y and reverse_x and reverse_y then
        dx, dy = forward_x - reverse_x, forward_y - reverse_y
    elseif forward_x and forward_y then
        dx, dy = forward_x - ac_x, forward_y - ac_y
    elseif reverse_x and reverse_y then
        dx, dy = ac_x - reverse_x, ac_y - reverse_y
    end

    if dx and dy and (math.abs(dx) > 0.000001 or math.abs(dy) > 0.000001) then
        local screen_heading = math.deg(math.atan2(dx, dy)) % 360
        return screen_heading
    end

    -- The aircraft can be exactly on a projection boundary.  Keep the icon
    -- visible in that degenerate case; the normal path above is projection-
    -- correct whenever a local tangent can be projected.
    return heading
end

function isProjectionChoiceActive(choice)
    if choice.proj ~= map_view.projection then
        return false
    end
    if choice.proj == "mercator" then
        return true
    end
    return map_view.center_mode == choice.center
end

function computeGridParams()
    local approx_deg_range = map_view.range_km / 111
    local grid_spacing_deg
    if approx_deg_range < 2 then
        grid_spacing_deg = 0.5
    elseif approx_deg_range < 5 then
        grid_spacing_deg = 1
    elseif approx_deg_range < 10 then
        grid_spacing_deg = 2
    elseif approx_deg_range < 20 then
        grid_spacing_deg = 5
    else
        grid_spacing_deg = 10
    end

    local pan_deg_x = math.abs(map_view.pan_x) / 111
    local pan_deg_y = math.abs(map_view.pan_y) / 111
    local pan_deg_extra = math.max(pan_deg_x, pan_deg_y)

    local grid_range_mult = 3.0
    if approx_deg_range > 0 then
        grid_range_mult = grid_range_mult + pan_deg_extra / approx_deg_range
    end

    return approx_deg_range, grid_range_mult, grid_spacing_deg
end

function getMaxVisibleMeridianDistanceKm()
    if map_view.projection == "perspective" then
        local P = 1 + map_view.persp_alt_km / EARTH_RADIUS_KM
        if P <= 1 then return nil end
        return EARTH_RADIUS_KM * math.acos(1 / P) * 0.98
    elseif map_view.projection == "mercator" then
        return EARTH_RADIUS_KM * math.pi
    end
    local max_ang_deg = projections.GNOMONIC_MAX_ANGULAR_DIST or 70
    return EARTH_RADIUS_KM * math.rad(max_ang_deg) * 0.98
end

function clampMeridianLengthKm(len_km)
    local max_len = getMaxVisibleMeridianDistanceKm()
    if not max_len then return len_km end
    return math.min(len_km, max_len)
end

--- Compute perspective altitude from map range for dynamic zoom feel
-- Maps map_range_km to altitude: small range → low altitude (gnomonic-like),
-- large range → high altitude (orthographic-like)
-- Uses logarithmic scaling for smooth transitions across zoom levels
function computePerspectiveAltitude(range_km)
    -- At 50km range: ~500km altitude (low Earth orbit feel)
    -- At 500km range: ~5000km altitude
    -- At 5000km range: ~35000km altitude (geostationary)
    -- At 20000km range: ~100000km altitude (lunar distance feel)
    local min_alt = 200      -- km, minimum altitude (very close view)
    local max_alt = 384400   -- km, lunar distance (maximum orthographic feel)
    local min_range = 5      -- km
    local max_range = 100000 -- km

    -- Logarithmic interpolation
    local t = math.log(math.max(min_range, math.min(max_range, range_km)) / min_range) /
        math.log(max_range / min_range)
    return min_alt * math.pow(max_alt / min_alt, t)
end

function computePerspectiveHorizonRadiusPx(scale)
    if not scale or scale <= 0 then return nil end
    local P = 1 + map_view.persp_alt_km / EARTH_RADIUS_KM
    if P <= 1 then return nil end
    local max_angular_rad = math.acos(1 / P)
    local sin_horizon = math.sin(max_angular_rad)
    local k_horizon = P / (P + 1)
    local horizon_radius_km = EARTH_RADIUS_KM * sin_horizon * k_horizon
    return horizon_radius_km * scale
end

function applyProjectionChoice(choice)
    setMapProjection(choice.proj, choice.center)
end

function getProjectionWidgetRect(x, y, w, h)
    local r = getMapChromeLayout(x, y, w, h).proj
    return r.x, r.y, r.w, r.h
end

function normalizeLongitude180(lon)
    while lon > 180 do lon = lon - 360 end
    while lon < -180 do lon = lon + 360 end
    return lon
end

function getMeridianLineWidth(lon)
    local norm_lon = math.abs(normalizeLongitude180(lon))
    if norm_lon < GRID_ZERO_EPSILON or math.abs(norm_lon - 180) < GRID_ZERO_EPSILON then
        return GRID_LINE_WIDTH_EMPHASIZED
    end
    return GRID_LINE_WIDTH_NORMAL
end

function getParallelLineWidth(lat)
    if math.abs(lat) < GRID_ZERO_EPSILON then
        return GRID_LINE_WIDTH_EMPHASIZED
    end
    return GRID_LINE_WIDTH_NORMAL
end

-- MARK: GRID BUILDING
--------------------------------------------------------------------------------
-- Grid Cache Builder Functions
--------------------------------------------------------------------------------
-- Build grid cache for Mercator projection
function buildMercatorGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
                                approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    local cache = { lines = {}, circles = {}, labels = {} }
    local MAX_LON_RANGE = 170
    local lon_range = math.min(approx_deg_range * grid_range_mult, MAX_LON_RANGE)
    local lon_start = math.floor((center_lon - lon_range) / grid_spacing_deg) * grid_spacing_deg
    local lon_end = math.ceil((center_lon + lon_range) / grid_spacing_deg) * grid_spacing_deg

    -- Meridians (vertical lines)
    for lon = lon_start, lon_end, grid_spacing_deg do
        local north_lat = math.min(85, center_lat + approx_deg_range * grid_range_mult)
        local south_lat = math.max(-85, center_lat - approx_deg_range * grid_range_mult)
        local px1, py1 = geoToMapMercator(center_lat, center_lon, south_lat, lon, map_center_x, map_center_y, scale)
        local px2, py2 = geoToMapMercator(center_lat, center_lon, north_lat, lon, map_center_x, map_center_y, scale)

        -- Validate coordinates before adding to cache
        if px1 and py1 and px2 and py2 and isValidPoint(px1, py1) and isValidPoint(px2, py2) then
            table.insert(cache.lines, {
                x1 = px1,
                y1 = py1,
                x2 = px2,
                y2 = py2,
                width = getMeridianLineWidth(lon)
            })
            -- Label
            local label_lon = lon
            if label_lon > 180 then label_lon = label_lon - 360 end
            if label_lon < -180 then label_lon = label_lon + 360 end
            if px1 > x + 5 and px1 < x + w - 25 and py1 > y + 5 and py1 < y + h - 15 then
                table.insert(cache.labels,
                    { x = px1 + 2, y = py1 + 2, text = string.format("%.0f", label_lon), align = TEXT_ALIGN_LEFT })
            end
        end
    end

    -- Parallels (horizontal lines)
    local lat_start = math.max(-85,
        math.floor((center_lat - approx_deg_range * grid_range_mult) / grid_spacing_deg) * grid_spacing_deg)
    local lat_end = math.min(85,
        math.ceil((center_lat + approx_deg_range * grid_range_mult) / grid_spacing_deg) * grid_spacing_deg)

    for lat = lat_start, lat_end, grid_spacing_deg do
        local west_lon = center_lon - lon_range
        local east_lon = center_lon + lon_range
        local px1, py1 = geoToMapMercator(center_lat, center_lon, lat, west_lon, map_center_x, map_center_y, scale)
        local px2, py2 = geoToMapMercator(center_lat, center_lon, lat, east_lon, map_center_x, map_center_y, scale)

        -- Validate coordinates before adding to cache
        if px1 and py1 and px2 and py2 and isValidPoint(px1, py1) and isValidPoint(px2, py2) then
            table.insert(cache.lines, {
                x1 = px1,
                y1 = py1,
                x2 = px2,
                y2 = py2,
                width = getParallelLineWidth(lat)
            })
            if py1 > y + 15 and py1 < y + h - 15 and px1 > x and px1 < x + w - 40 then
                table.insert(cache.labels,
                    { x = px1 + 2, y = py1 + 2, text = string.format("%.0f", lat), align = TEXT_ALIGN_LEFT })
            end
        end
    end

    return cache
end

-- MARK: Polar Grid
-- Build grid cache for Polar gnomonic projection
function buildPolarGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
                             approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    local cache = { lines = {}, circles = {}, labels = {} }
    local EARTH_RADIUS_KM = 6371.0
    local merid_spacing = (approx_deg_range < 30) and 15 or 30

    -- Get pole position
    local pole_x, pole_y = geoToMap(center_lat, center_lon, 90, 0, map_center_x, map_center_y, scale)
    if not pole_x then pole_x = map_center_x end
    if not pole_y then pole_y = map_center_y end

    -- Meridians as radial lines
    for lon = 0, 360 - merid_spacing, merid_spacing do
        local angle_deg = lon - center_lon + 180
        local end_lat = MIN_LAT
        local px, py = geoToMap(center_lat, center_lon, end_lat, lon, map_center_x, map_center_y, scale)

        -- Validate coordinates before adding to cache
        if px and py and isValidPoint(px, py) then
            table.insert(cache.lines, {
                x1 = pole_x,
                y1 = pole_y,
                x2 = px,
                y2 = py,
                width = getMeridianLineWidth(lon)
            })
            -- Label
            local label_lon = lon
            if label_lon > 180 then label_lon = label_lon - 360 end
            local angle_rad = math.rad(angle_deg)
            local label_offset = 12
            local lx = px + math.sin(angle_rad) * label_offset
            local ly = py - math.cos(angle_rad) * label_offset
            if lx > x + 5 and lx < x + w - 25 and ly > y + 5 and ly < y + h - 15 then
                table.insert(cache.labels,
                    { x = lx, y = ly, text = string.format("%.0f", label_lon), align = TEXT_ALIGN_CENTER })
            end
        end
    end

    -- Parallels as circles
    local parallel_spacing = grid_spacing_deg
    if parallel_spacing < 5 then parallel_spacing = 5 end

    for lat = 90 - parallel_spacing, MIN_LAT, -parallel_spacing do
        if lat < 90 - approx_deg_range * grid_range_mult and lat ~= MIN_LAT then break end
        local colatitude_rad = math.rad(90 - lat)
        local radius_km = EARTH_RADIUS_KM * math.tan(colatitude_rad)
        local radius_px = radius_km * scale
        local parallel_width = getParallelLineWidth(lat)

        -- Validate circle parameters before adding to cache
        if isValidCoord(pole_x) and isValidCoord(pole_y) and isValidCoord(radius_px) and radius_px > 0 then
            table.insert(cache.circles, {
                cx = pole_x,
                cy = pole_y,
                radius = radius_px,
                width = parallel_width,
                emphasized = parallel_width > GRID_LINE_WIDTH_NORMAL
            })
            -- Label
            local label_angle = math.rad(center_lon + 90)
            local lx = pole_x + radius_px * math.sin(label_angle)
            local ly = pole_y - radius_px * math.cos(label_angle)
            if lx > x + 5 and lx < x + w - 25 and ly > y + 15 and ly < y + h - 15 then
                table.insert(cache.labels,
                    { x = lx + 3, y = ly - 4, text = string.format("%.0f", lat), align = TEXT_ALIGN_LEFT })
            end
        end
    end

    -- MIN_LAT circle (thicker line)
    local min_lat_radius_km = EARTH_RADIUS_KM * math.tan(math.rad(90 - MIN_LAT))
    local min_lat_radius_px = min_lat_radius_km * scale
    if isValidCoord(pole_x) and isValidCoord(pole_y) and isValidCoord(min_lat_radius_px) and min_lat_radius_px > 0 then
        table.insert(cache.circles, { cx = pole_x, cy = pole_y, radius = min_lat_radius_px, width = 2 })
    end

    return cache
end

-- Build grid cache for Equatorial gnomonic projection
function buildEquatorialGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
                                  approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    local cache = { lines = {}, polylines = {}, labels = {}, circles = {} }

    -- Maximum angular distance from center
    local MAX_ANGULAR_DIST = projections.GNOMONIC_MAX_ANGULAR_DIST or 70

    -- Limit latitude and longitude ranges to the angular distance limit
    local lat_limit = math.min(approx_deg_range * grid_range_mult, MAX_ANGULAR_DIST)
    local lon_limit = math.min(approx_deg_range * grid_range_mult, MAX_ANGULAR_DIST)

    -- Meridians (curved lines approximated by segments)
    local lon_start = math.floor((center_lon - lon_limit) / grid_spacing_deg) * grid_spacing_deg
    local lon_end = math.ceil((center_lon + lon_limit) / grid_spacing_deg) * grid_spacing_deg

    for lon = lon_start, lon_end, grid_spacing_deg do
        local lat_north = math.min(85, center_lat + lat_limit)
        local lat_south = math.max(-85, center_lat - lat_limit)
        if map_view.center_mode == "start" then
            local delta_n = lat_north - center_lat
            local delta_s = center_lat - lat_south
            local delta = math.min(delta_n, delta_s)
            lat_north = center_lat + delta
            lat_south = center_lat - delta
        end
        local num_segments = 12
        local points = {}
        local first_px, first_py = nil, nil

        for i = 0, num_segments do
            local sample_lat = lat_south + (lat_north - lat_south) * i / num_segments
            local px, py = geoToMap(center_lat, center_lon, sample_lat, lon, map_center_x, map_center_y, scale)

            -- Validate coordinates before adding to points array
            if px and py and isValidPoint(px, py) then
                table.insert(points, px)
                table.insert(points, py)
                if not first_px then first_px, first_py = px, py end
            end
        end

        -- Only cache if we have at least 2 points (4 values: x1,y1,x2,y2)
        if #points >= 4 then
            points.width = getMeridianLineWidth(lon)
            table.insert(cache.polylines, points)
        end

        if first_px and first_py then
            local label_lon = lon
            if label_lon > 180 then label_lon = label_lon - 360 end
            if label_lon < -180 then label_lon = label_lon + 360 end
            if first_py > y + 5 and first_py < y + h - 20 and first_px > x + 5 and first_px < x + w - 30 then
                table.insert(cache.labels,
                    {
                        x = first_px + 2,
                        y = first_py + 2,
                        text = string.format("%.0f", label_lon),
                        align =
                            TEXT_ALIGN_LEFT
                    })
            end
        end
    end

    -- Parallels (bezier curves - cache control points)
    local lat_start = math.max(-85,
        math.floor((center_lat - lat_limit) / grid_spacing_deg) * grid_spacing_deg)
    local lat_end = math.min(85,
        math.ceil((center_lat + lat_limit) / grid_spacing_deg) * grid_spacing_deg)
    if map_view.center_mode == "start" then
        local delta_n = lat_end - center_lat
        local delta_s = center_lat - lat_start
        local delta = math.min(delta_n, delta_s)
        lat_end = center_lat + delta
        lat_start = center_lat - delta
    end

    for lat = lat_start, lat_end, grid_spacing_deg do
        local num_samples = 16
        local points = {}
        local first_px, first_py = nil, nil

        for i = 0, num_samples do
            local sample_lon = center_lon - lon_limit +
                (lon_limit * 2) * i / num_samples
            local px, py = geoToMap(center_lat, center_lon, lat, sample_lon, map_center_x, map_center_y, scale)

            -- Validate coordinates before adding to points array
            if px and py and isValidPoint(px, py) then
                table.insert(points, { x = px, y = py })
                if not first_px then first_px, first_py = px, py end
            end
        end

        -- Only cache if we have at least 2 valid points
        if #points >= 2 then
            table.insert(cache.polylines, {
                bezier = true,
                points = points,
                width = getParallelLineWidth(lat)
            })
        end

        if first_px and first_py then
            if first_py > y + 15 and first_py < y + h - 15 and first_px > x and first_px < x + w - 40 then
                table.insert(cache.labels,
                    { x = first_px + 2, y = first_py + 2, text = string.format("%.0f", lat), align = TEXT_ALIGN_LEFT })
            end
        end
    end

    -- Draw boundary circle at the angular distance limit
    -- In gnomonic projection, a circle of constant angular distance from center
    -- projects to a circle. The radius in km = R * tan(angular_dist)
    local boundary_radius_km = EARTH_RADIUS_KM * math.tan(math.rad(MAX_ANGULAR_DIST))
    local boundary_radius_px = boundary_radius_km * scale

    -- Validate circle parameters before adding to cache
    if isValidCoord(map_center_x) and isValidCoord(map_center_y) and
        isValidCoord(boundary_radius_px) and boundary_radius_px > 0 then
        table.insert(cache.circles, {
            cx = map_center_x,
            cy = map_center_y,
            radius = boundary_radius_px,
            width = 2, -- Thicker line for boundary (like MIN_LAT circle in polar mode)
            is_boundary = true
        })
    end

    return cache
end

-- MARK: Gnomonic Graticule
-- Build grid cache for "start" gnomonic projection (centered on aircraft)
function buildStartGnomonicGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
                                     approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    local cache = { lines = {}, polylines = {}, labels = {}, circles = {} }

    local max_ang_deg = projections.GNOMONIC_MAX_ANGULAR_DIST or 70
    local max_ang_rad = math.rad(max_ang_deg)
    local lat_limit = math.min(approx_deg_range * grid_range_mult, max_ang_deg)
    local lon_limit = math.min(approx_deg_range * grid_range_mult, max_ang_deg)

    function wrapLon(lon)
        while lon > 180 do lon = lon - 360 end
        while lon < -180 do lon = lon + 360 end
        return lon
    end

    function withinBoundary(lat, lon)
        local dist_km = geodesic.haversineDistance(center_lat, center_lon, lat, lon)
        return (dist_km / EARTH_RADIUS_KM) <= max_ang_rad
    end

    local lat_start = math.max(-85, math.floor((center_lat - lat_limit) / grid_spacing_deg) * grid_spacing_deg)
    local lat_end = math.min(85, math.ceil((center_lat + lat_limit) / grid_spacing_deg) * grid_spacing_deg)
    local lon_start = math.floor((center_lon - lon_limit) / grid_spacing_deg) * grid_spacing_deg
    local lon_end = math.ceil((center_lon + lon_limit) / grid_spacing_deg) * grid_spacing_deg

    -- Meridians (constant longitude)
    for lon = lon_start, lon_end, grid_spacing_deg do
        local sample_lon = wrapLon(lon)
        local meridian_width = getMeridianLineWidth(sample_lon)
        local segment = {}
        local first_px, first_py = nil, nil
        local num_segments = 24

        for i = 0, num_segments do
            local sample_lat = lat_start + (lat_end - lat_start) * i / num_segments
            if withinBoundary(sample_lat, sample_lon) then
                local px, py = geoToMap(center_lat, center_lon, sample_lat, sample_lon,
                    map_center_x, map_center_y, scale)
                if px and py and isValidPoint(px, py) then
                    table.insert(segment, px)
                    table.insert(segment, py)
                    if not first_px then first_px, first_py = px, py end
                else
                    if #segment >= 4 then
                        segment.width = meridian_width
                        table.insert(cache.polylines, segment)
                    end
                    segment = {}
                end
            else
                if #segment >= 4 then
                    segment.width = meridian_width
                    table.insert(cache.polylines, segment)
                end
                segment = {}
            end
        end

        if #segment >= 4 then
            segment.width = meridian_width
            table.insert(cache.polylines, segment)
        end

        if first_px and first_py then
            local label_lon = sample_lon
            if first_py > y + 5 and first_py < y + h - 20 and first_px > x + 5 and first_px < x + w - 30 then
                table.insert(cache.labels,
                    {
                        x = first_px + 2,
                        y = first_py + 2,
                        text = string.format("%.0f", label_lon),
                        align =
                            TEXT_ALIGN_LEFT
                    })
            end
        end
    end

    -- Parallels (constant latitude)
    for lat = lat_start, lat_end, grid_spacing_deg do
        local parallel_width = getParallelLineWidth(lat)
        local segment = {}
        local first_px, first_py = nil, nil
        local num_samples = 32

        for i = 0, num_samples do
            local sample_lon = wrapLon(lon_start + (lon_end - lon_start) * i / num_samples)
            if withinBoundary(lat, sample_lon) then
                local px, py = geoToMap(center_lat, center_lon, lat, sample_lon,
                    map_center_x, map_center_y, scale)
                if px and py and isValidPoint(px, py) then
                    table.insert(segment, px)
                    table.insert(segment, py)
                    if not first_px then first_px, first_py = px, py end
                else
                    if #segment >= 4 then
                        segment.width = parallel_width
                        table.insert(cache.polylines, segment)
                    end
                    segment = {}
                end
            else
                if #segment >= 4 then
                    segment.width = parallel_width
                    table.insert(cache.polylines, segment)
                end
                segment = {}
            end
        end

        if #segment >= 4 then
            segment.width = parallel_width
            table.insert(cache.polylines, segment)
        end

        if first_px and first_py then
            if first_py > y + 15 and first_py < y + h - 15 and first_px > x and first_px < x + w - 40 then
                table.insert(cache.labels,
                    { x = first_px + 2, y = first_py + 2, text = string.format("%.0f", lat), align = TEXT_ALIGN_LEFT })
            end
        end
    end

    -- Boundary circle at angular distance limit
    local boundary_radius_km = EARTH_RADIUS_KM * math.tan(math.rad(max_ang_deg))
    local boundary_radius_px = boundary_radius_km * scale

    if isValidCoord(map_center_x) and isValidCoord(map_center_y) and
        isValidCoord(boundary_radius_px) and boundary_radius_px > 0 then
        table.insert(cache.circles, {
            cx = map_center_x,
            cy = map_center_y,
            radius = boundary_radius_px,
            width = 2,
            is_boundary = true
        })
    end

    return cache
end

-- MARK: Perspetive Graticule
-- Build grid cache for General Perspective projection
-- Uses perspective_center_lat/lon and perspective_altitude_km for projection
function buildPerspectiveGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
                                   approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    local cache = { lines = {}, polylines = {}, labels = {}, circles = {} }

    -- P = viewing distance from Earth center in Earth radii
    local P = 1 + map_view.persp_alt_km / EARTH_RADIUS_KM

    -- Maximum angular distance from nadir (horizon limit)
    -- Visible when cos_c >= 1/P, so max_cos_c = 1/P, max_c = acos(1/P)
    local max_angular_rad = math.acos(1 / P)
    local max_angular_deg = math.deg(max_angular_rad)

    -- Use perspective center for projection (not center_lat/center_lon)
    local proj_center_lat = map_view.persp_lat
    local proj_center_lon = map_view.persp_lon

    -- Helper to check if point is within the visible horizon
    local function withinHorizon(lat, lon)
        local dist_km = geodesic.haversineDistance(proj_center_lat, proj_center_lon, lat, lon)
        local angular_dist_rad = dist_km / EARTH_RADIUS_KM
        return angular_dist_rad < max_angular_rad * 0.98 -- slight margin for numerical stability
    end

    local function wrapLon(lon)
        while lon > 180 do lon = lon - 360 end
        while lon < -180 do lon = lon + 360 end
        return lon
    end

    -- For perspective projection, iterate through ALL meridians and parallels
    -- and let withinHorizon() handle visibility culling (not limited by approx_deg_range)

    -- Meridians: all longitudes from -180 to 180 (or 0 to 360)
    local lon_start = math.floor(-180 / grid_spacing_deg) * grid_spacing_deg
    local lon_end = math.ceil(180 / grid_spacing_deg) * grid_spacing_deg

    -- Parallels: all latitudes from -90 to 90
    local lat_start = math.floor(-90 / grid_spacing_deg) * grid_spacing_deg
    local lat_end = math.ceil(90 / grid_spacing_deg) * grid_spacing_deg

    -- Meridians (constant longitude lines) - sample full latitude range
    for lon = lon_start, lon_end - grid_spacing_deg, grid_spacing_deg do
        local sample_lon = wrapLon(lon)
        local meridian_width = getMeridianLineWidth(sample_lon)
        local segment = {}
        local first_px, first_py = nil, nil
        local num_segments = 64 -- more segments for full-sphere coverage

        for i = 0, num_segments do
            local sample_lat = -90 + 180 * i / num_segments
            if withinHorizon(sample_lat, sample_lon) then
                local px, py = projections.geoToPerspective(proj_center_lat, proj_center_lon,
                    sample_lat, sample_lon, map_center_x, map_center_y, scale, map_view.persp_alt_km)
                if px and py and isValidPoint(px, py) then
                    table.insert(segment, px)
                    table.insert(segment, py)
                    if not first_px then first_px, first_py = px, py end
                else
                    if #segment >= 4 then
                        segment.width = meridian_width
                        table.insert(cache.polylines, segment)
                    end
                    segment = {}
                end
            else
                if #segment >= 4 then
                    segment.width = meridian_width
                    table.insert(cache.polylines, segment)
                end
                segment = {}
            end
        end

        if #segment >= 4 then
            segment.width = meridian_width
            table.insert(cache.polylines, segment)
        end

        -- Add label at first valid point
        if first_px and first_py then
            local label_lon = sample_lon
            if first_py > y + 5 and first_py < y + h - 20 and first_px > x + 5 and first_px < x + w - 30 then
                table.insert(cache.labels, {
                    x = first_px + 2,
                    y = first_py + 2,
                    text = string.format("%.0f", label_lon),
                    align = TEXT_ALIGN_LEFT
                })
            end
        end
    end

    -- Parallels (constant latitude lines) - sample full longitude range (360°)
    for lat = lat_start, lat_end, grid_spacing_deg do
        if lat < -89 or lat > 89 then goto continue_parallel end -- skip poles (degenerate)

        local parallel_width = getParallelLineWidth(lat)
        local segment = {}
        local first_px, first_py = nil, nil
        local num_samples = 72 -- full circle sampling

        for i = 0, num_samples do
            local sample_lon = wrapLon(-180 + 360 * i / num_samples)
            if withinHorizon(lat, sample_lon) then
                local px, py = projections.geoToPerspective(proj_center_lat, proj_center_lon,
                    lat, sample_lon, map_center_x, map_center_y, scale, map_view.persp_alt_km)
                if px and py and isValidPoint(px, py) then
                    table.insert(segment, px)
                    table.insert(segment, py)
                    if not first_px then first_px, first_py = px, py end
                else
                    if #segment >= 4 then
                        segment.width = parallel_width
                        table.insert(cache.polylines, segment)
                    end
                    segment = {}
                end
            else
                if #segment >= 4 then
                    segment.width = parallel_width
                    table.insert(cache.polylines, segment)
                end
                segment = {}
            end
        end

        if #segment >= 4 then
            segment.width = parallel_width
            table.insert(cache.polylines, segment)
        end

        -- Add label at first valid point
        if first_px and first_py then
            if first_py > y + 15 and first_py < y + h - 15 and first_px > x and first_px < x + w - 40 then
                table.insert(cache.labels, {
                    x = first_px + 2,
                    y = first_py + 2,
                    text = string.format("%.0f", lat),
                    align = TEXT_ALIGN_LEFT
                })
            end
        end

        ::continue_parallel::
    end

    -- Draw horizon circle (Earth limb)
    -- In perspective projection, the horizon projects to a circle
    -- The radius is: r = R * sin(max_angular_rad) * k where k = (P-1)/(P-cos(max_angular_rad))
    -- At the horizon, cos_c = 1/P, so k = (P-1)/(P - 1/P) = (P-1)*P/(P²-1) = P/(P+1)
    local sin_horizon = math.sin(max_angular_rad)
    local k_horizon = P / (P + 1)
    local horizon_radius_km = EARTH_RADIUS_KM * sin_horizon * k_horizon
    local horizon_radius_px = horizon_radius_km * scale

    if isValidCoord(map_center_x) and isValidCoord(map_center_y) and
        isValidCoord(horizon_radius_px) and horizon_radius_px > 0 then
        table.insert(cache.circles, {
            cx = map_center_x,
            cy = map_center_y,
            radius = horizon_radius_px,
            width = 2,
            is_boundary = true
        })
    end

    return cache
end

-- Draw grid from cache with optional pan offset
-- offset_x, offset_y: pan offset in pixels to apply at draw time
function drawGridFromCache(cache, color_grid, color_grid_emphasized, color_label, offset_x, offset_y)
    offset_x = offset_x or 0
    offset_y = offset_y or 0
    color_grid_emphasized = color_grid_emphasized or color_grid

    local function appendSegment(batch, x1, y1, x2, y2)
        table.insert(batch, x1)
        table.insert(batch, y1)
        table.insert(batch, x2)
        table.insert(batch, y2)
        -- Add NaN separator to break polyline between disconnected lines
        table.insert(batch, 0 / 0)
        table.insert(batch, 0 / 0)
    end

    local function drawPolylineBatch(batch, width, color)
        if #batch < 4 then return end
        if width and width > GRID_LINE_WIDTH_NORMAL then
            sasl.gl.saveInternalLineState()
            sasl.gl.setInternalLineWidth(width)
            sasl.gl.drawPolyLine(batch, color)
            sasl.gl.restoreInternalLineState()
        else
            sasl.gl.drawPolyLine(batch, color)
        end
    end

    local function drawLineWithWidth(x1, y1, x2, y2, width, color)
        if width and width > GRID_LINE_WIDTH_NORMAL then
            sasl.gl.saveInternalLineState()
            sasl.gl.setInternalLineWidth(width)
            sasl.gl.drawLine(x1, y1, x2, y2, color)
            sasl.gl.restoreInternalLineState()
        else
            sasl.gl.drawLine(x1, y1, x2, y2, color)
        end
    end

    -- OPTIMIZATION: Batch all grid lines into single polyline call with NaN separators
    -- This reduces draw calls from N lines to 1 call per width bucket
    local batched_lines = {}
    local batched_emphasized_lines = {}
    for _, line in ipairs(cache.lines or {}) do
        local width = line.width or GRID_LINE_WIDTH_NORMAL
        local target = (width > GRID_LINE_WIDTH_NORMAL) and batched_emphasized_lines or batched_lines
        appendSegment(target, line.x1 + offset_x, line.y1 + offset_y, line.x2 + offset_x, line.y2 + offset_y)
    end
    drawPolylineBatch(batched_lines, GRID_LINE_WIDTH_NORMAL, color_grid)
    drawPolylineBatch(batched_emphasized_lines, GRID_LINE_WIDTH_EMPHASIZED, color_grid_emphasized)

    -- Draw polylines with offset
    -- Separate bezier curves from regular polylines for batching
    local batched_regular_polylines = {}
    local batched_emphasized_polylines = {}
    for _, poly in ipairs(cache.polylines or {}) do
        local width = poly.width or GRID_LINE_WIDTH_NORMAL
        if poly.bezier then
            -- Bezier curve - can't batch these, draw individually
            if #poly.points >= 3 then
                local offset_points = {}
                for _, pt in ipairs(poly.points) do
                    table.insert(offset_points, { x = pt.x + offset_x, y = pt.y + offset_y })
                end
                local poly_color = (width > GRID_LINE_WIDTH_NORMAL) and color_grid_emphasized or color_grid
                drawBezierCurve(offset_points, poly_color, false, width)
            elseif #poly.points == 2 then
                local poly_color = (width > GRID_LINE_WIDTH_NORMAL) and color_grid_emphasized or color_grid
                drawLineWithWidth(poly.points[1].x + offset_x, poly.points[1].y + offset_y,
                    poly.points[2].x + offset_x, poly.points[2].y + offset_y, width, poly_color)
            end
        else
            -- Regular polyline (flat array x1,y1,x2,y2,...) - batch these
            local target = (width > GRID_LINE_WIDTH_NORMAL) and batched_emphasized_polylines or
                batched_regular_polylines
            for i = 1, #poly, 2 do
                table.insert(target, poly[i] + offset_x)
                table.insert(target, poly[i + 1] + offset_y)
            end
            -- Add NaN separator between disconnected polylines
            table.insert(target, 0 / 0)
            table.insert(target, 0 / 0)
        end
    end
    -- Draw all regular polylines in one call per width bucket
    drawPolylineBatch(batched_regular_polylines, GRID_LINE_WIDTH_NORMAL, color_grid)
    drawPolylineBatch(batched_emphasized_polylines, GRID_LINE_WIDTH_EMPHASIZED, color_grid_emphasized)

    -- Draw circles with offset
    for _, circle in ipairs(cache.circles or {}) do
        local circle_color = circle.emphasized and color_grid_emphasized or color_grid
        if circle.width and circle.width > 1 then
            sasl.gl.saveInternalLineState()
            sasl.gl.setInternalLineWidth(circle.width)
            sasl.gl.drawCircle(circle.cx + offset_x, circle.cy + offset_y, circle.radius, false, circle_color)
            sasl.gl.restoreInternalLineState()
        else
            sasl.gl.drawCircle(circle.cx + offset_x, circle.cy + offset_y, circle.radius, false, circle_color)
        end
    end

    -- Draw labels with offset
    for _, label in ipairs(cache.labels or {}) do
        drawMapLabel(font, label.x + offset_x, label.y + offset_y, label.text, MAP_GRID_LABEL_SIZE, false, false,
            label.align, color_label)
    end
end

--MARK: CACHE UPDATE

--------------------------------------------------------------------------------
-- Cache Update Functions (compute projections in update(), not draw())
--------------------------------------------------------------------------------

-- Update grid cache based on current view parameters
function updateGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
                         approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    -- Determine which grid type to build based on current projection settings
    if map_view.projection == "mercator" then
        grid_cache = buildMercatorGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
            approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    elseif map_view.projection == "perspective" then
        grid_cache = buildPerspectiveGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
            approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    elseif map_view.center_mode == "start" then
        grid_cache = buildStartGnomonicGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
            approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    elseif map_view.center_mode == "polar" then
        grid_cache = buildPolarGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
            approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    else
        grid_cache = buildEquatorialGridCache(center_lat, center_lon, map_center_x, map_center_y, scale,
            approx_deg_range, grid_range_mult, grid_spacing_deg, x, y, w, h)
    end
    grid_cache.valid = true
end

function computeGridRotationDeg()
    if nvu_route_screen_cache and nvu_route_screen_cache.legs and nvu_route_screen_cache.legs[1] and
        nvu_route_screen_cache.legs[1].convergence ~= nil then
        return (nvu_route_screen_cache.legs[1].convergence or 0)
    end
    return 0
end

-- MARK: Cache End

function getMapParams()
    local pos = get(position)
    local x, y, w, h = pos[1], pos[2], pos[3], pos[4]
    local map_x = 5
    local map_y = 35
    local map_w = w - 10
    local map_h = h - 40

    local center_lat, center_lon
    local is_polar = (map_view.center_mode == "polar")
    if map_view.projection == "mercator" then
        center_lat = 0
        center_lon = map_view.eq_rot
    elseif is_polar then
        center_lat = 90
        center_lon = map_view.polar_rot
    elseif map_view.center_mode == "equatorial" then
        center_lat = 0
        center_lon = map_view.eq_rot
    elseif map_view.center_mode == "start" then
        center_lat = get(latitude)
        center_lon = get(longitude)
    end

    local scale = math.min(map_w, map_h) / (2 * map_view.range_km)
    local map_center_x = map_x + map_w / 2
    local map_center_y = map_y + map_h / 2
    local pan_offset_px_x = map_view.pan_x * scale
    local pan_offset_px_y = map_view.pan_y * scale
    local eff_center_x = map_center_x + pan_offset_px_x
    local eff_center_y = map_center_y + pan_offset_px_y

    return center_lat, center_lon, scale, eff_center_x, eff_center_y, map_x, map_y, map_w, map_h
end

function getProjectionParams()
    local center_lat, center_lon, scale, eff_center_x, eff_center_y, map_x, map_y, map_w, map_h = getMapParams()
    local proj_func = getProjectionFunc(map_view.projection)
    return center_lat, center_lon, scale, eff_center_x, eff_center_y, map_x, map_y, map_w, map_h, proj_func
end

--------------------------------------------------------------------------------
-- Cached Rendering Functions (draw using cached screen coordinates)
--------------------------------------------------------------------------------

-- Render grid from cache
function renderGridCache(pan_offset_px_x, pan_offset_px_y, COLOR_GRID, COLOR_GRID_EMPHASIZED, COLOR_GRID_LABEL)
    if grid_cache.valid then
        drawGridFromCache(grid_cache, COLOR_GRID, COLOR_GRID_EMPHASIZED, COLOR_GRID_LABEL, pan_offset_px_x,
            pan_offset_px_y)
    end
end

function drawReferenceMeridian(center_lat, center_lon, map_center_x, map_center_y, scale,
                                     pan_offset_px_x, pan_offset_px_y, x, y, w, h)
    if not toolbar_state.toggles.ref_meridian then return end
    local init_lat
    local init_lon
    if nvu_navplan and nvu_navplan.init_pos then
        init_lat = nvu_navplan.init_pos[1]
        init_lon = nvu_navplan.init_pos[2]
    end
    if (init_lat == nil or init_lon == nil) and normal_fpln then
        init_lat = normal_fpln.initPosLat or init_lat
        init_lon = normal_fpln.initPosLon or init_lon
        if (init_lat == nil or init_lon == nil) and normal_fpln.waypoints and normal_fpln.waypoints[1] then
            init_lat = normal_fpln.waypoints[1].lat or init_lat
            init_lon = normal_fpln.waypoints[1].lon or init_lon
        end
    end
    if init_lat == nil or init_lon == nil then return end

    local proj_func = getProjectionFunc(map_view.projection)
    local len_km = clampMeridianLengthKm(math.max(200, map_view.range_km * 2))
    local end_lat, end_lon = geodesic.destinationPoint(init_lat, init_lon, 0, len_km)
    local start_lat, start_lon = geodesic.destinationPoint(init_lat, init_lon, 180, len_km)
    if not end_lat or not end_lon or not start_lat or not start_lon then return end

    local max_angular_rad = nil
    local horizon_center_lat = nil
    local horizon_center_lon = nil
    if map_view.projection == "perspective" then
        local P = 1 + map_view.persp_alt_km / EARTH_RADIUS_KM
        if P > 1 then
            max_angular_rad = math.acos(1 / P) * 0.98
            horizon_center_lat = map_view.persp_lat
            horizon_center_lon = map_view.persp_lon
        end
    end

    local COLOR_REF_MERIDIAN = REF_MERIDIAN_COLOR
    local num_segs = getArcSegments(start_lat, start_lon, end_lat, end_lon)
    local arc_points = subdivideGreatCircle(start_lat, start_lon, end_lat, end_lon, num_segs)
    local poly = {}

    for _, pt in ipairs(arc_points) do
        if max_angular_rad then
            local dist_km = geodesic.haversineDistance(horizon_center_lat, horizon_center_lon, pt.lat, pt.lon)
            if (dist_km / EARTH_RADIUS_KM) > max_angular_rad then
                if #poly >= 4 then
                    sasl.gl.drawPolyLine(poly, COLOR_REF_MERIDIAN)
                end
                poly = {}
                goto continue_point
            end
        end

        local px, py = proj_func(center_lat, center_lon, pt.lat, pt.lon, map_center_x, map_center_y, scale)
        if px and py and isValidPoint(px, py) then
            poly[#poly + 1] = px + pan_offset_px_x
            poly[#poly + 1] = py + pan_offset_px_y
        else
            if #poly >= 4 then
                sasl.gl.drawPolyLine(poly, COLOR_REF_MERIDIAN)
            end
            poly = {}
        end

        ::continue_point::
    end

    if #poly >= 4 then
        sasl.gl.drawPolyLine(poly, COLOR_REF_MERIDIAN)
    end

    local label = _G.t and _G.t("map.ref_meridian") or "Ref"
    local lx, ly = proj_func(center_lat, center_lon, end_lat, end_lon, map_center_x, map_center_y, scale)
    if lx and ly then
        local tx = lx + pan_offset_px_x + 4
        local ty = ly + pan_offset_px_y + 4
        if tx > x + 2 and tx < x + w - 10 and ty > y + 2 and ty < y + h - 10 then
            drawMapLabel(font, tx, ty, label, 10, false, false, TEXT_ALIGN_LEFT, withAlpha(COLOR_REF_MERIDIAN, 0.8))
        end
    end
end
