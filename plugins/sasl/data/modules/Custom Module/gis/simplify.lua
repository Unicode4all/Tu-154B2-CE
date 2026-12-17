-- Douglas-Peucker line simplification for Level of Detail (LOD)
-- Reduces vertex count while preserving shape accuracy
-- Used to generate multiple resolution versions of GeoJSON layers

local M = {}

-------------------------------------------------------------------------------
-- Core Algorithm
-------------------------------------------------------------------------------

-- Calculate perpendicular distance from point to line segment
--- @param px number point coordinates
--- @param py number point coordinates
--- @param x1 number line segment start
--- @param y1 number line segment start
--- @param x2 number line segment end
--- @param y2 number line segment end
--- @return: distance in same units as input
local function perpendicularDistance(px, py, x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1

    -- Handle degenerate case: line segment is a point
    if dx == 0 and dy == 0 then
        local dx_p = px - x1
        local dy_p = py - y1
        return math.sqrt(dx_p * dx_p + dy_p * dy_p)
    end

    -- Perpendicular distance formula: |cross product| / |line length|
    local numerator = math.abs(dy * px - dx * py + x2 * y1 - y2 * x1)
    local denominator = math.sqrt(dx * dx + dy * dy)
    return numerator / denominator
end

-- Douglas-Peucker recursive simplification
--- @param coords table of {lon, lat} coordinate pairs
--- @param array any of {lon, lat} coordinate pairs
--- @param epsilon number in degrees (e.g., 0.01 = ~1.1km at equator)
--- @param tolerance any in degrees (e.g., 0.01 = ~1.1km at equator)
--- @param start_idx number index in coords array (default 1)
--- @param start any index in coords array (default 1)
--- @param end_idx number index in coords array (default #coords)
--- @param end any index in coords array (default #coords)
--- @return: array of simplified {lon, lat} coordinates
function M.simplifyLine(coords, epsilon, start_idx, end_idx)
    start_idx = start_idx or 1
    end_idx = end_idx or #coords

    -- Base case: less than 3 points, can't simplify
    if end_idx - start_idx < 2 then
        local result = {}
        for i = start_idx, end_idx do
            result[#result + 1] = coords[i]
        end
        return result
    end

    -- Find point with maximum distance from line segment
    local max_dist = 0
    local max_index = 0
    local first = coords[start_idx]
    local last = coords[end_idx]

    for i = start_idx + 1, end_idx - 1 do
        local dist = perpendicularDistance(
            coords[i][1], coords[i][2],  -- point
            first[1], first[2],           -- line start
            last[1], last[2]              -- line end
        )

        if dist > max_dist then
            max_dist = dist
            max_index = i
        end
    end

    -- If max distance is less than epsilon, simplify to just endpoints
    if max_dist < epsilon then
        return { first, last }
    end

    -- Recursively simplify both halves
    local left_result = M.simplifyLine(coords, epsilon, start_idx, max_index)
    local right_result = M.simplifyLine(coords, epsilon, max_index, end_idx)

    -- Combine results (avoid duplicating middle point)
    local result = {}
    for i = 1, #left_result do
        result[#result + 1] = left_result[i]
    end
    for i = 2, #right_result do  -- Skip first point (duplicate of last in left_result)
        result[#result + 1] = right_result[i]
    end

    return result
end

-------------------------------------------------------------------------------
-- GeoJSON Simplification
-------------------------------------------------------------------------------

-- Simplify a LineString geometry
--- @param coords table of {lon, lat} coordinates
--- @param array any of {lon, lat} coordinates
--- @param epsilon number in degrees
--- @param tolerance any in degrees
--- @return: simplified coordinate array
local function simplifyLineString(coords, epsilon)
    if #coords < 3 then
        return coords
    end
    return M.simplifyLine(coords, epsilon)
end

-- Simplify a Polygon geometry (multiple rings)
--- @param coords table of rings, each ring is array of {lon, lat}
--- @param array any of rings, each ring is array of {lon, lat}
--- @param epsilon number in degrees
--- @param tolerance any in degrees
--- @return: simplified coordinate array
local function simplifyPolygon(coords, epsilon)
    local result = {}
    for _, ring in ipairs(coords) do
        if #ring >= 3 then
            local simplified_ring = M.simplifyLine(ring, epsilon)
            -- Ensure ring has at least 3 points (minimum for polygon)
            if #simplified_ring >= 3 then
                result[#result + 1] = simplified_ring
            else
                result[#result + 1] = ring  -- Keep original if too simplified
            end
        else
            result[#result + 1] = ring  -- Keep degenerate rings as-is
        end
    end
    return result
end

-- Simplify a MultiLineString geometry
local function simplifyMultiLineString(coords, epsilon)
    local result = {}
    for _, line in ipairs(coords) do
        if #line >= 2 then
            local simplified = M.simplifyLine(line, epsilon)
            if #simplified >= 2 then
                result[#result + 1] = simplified
            else
                result[#result + 1] = line
            end
        else
            result[#result + 1] = line
        end
    end
    return result
end

-- Simplify a MultiPolygon geometry
local function simplifyMultiPolygon(coords, epsilon)
    local result = {}
    for _, polygon in ipairs(coords) do
        local simplified_polygon = simplifyPolygon(polygon, epsilon)
        if #simplified_polygon > 0 then
            result[#result + 1] = simplified_polygon
        end
    end
    return result
end

-- Simplify a single geometry object
--- @param geometry table geometry object
--- @param GeoJSON table geometry object
--- @param epsilon number in degrees
--- @param tolerance any in degrees
--- @return: simplified geometry object
local function simplifyGeometry(geometry, epsilon)
    if not geometry or not geometry.type then
        return geometry
    end

    local new_geom = {
        type = geometry.type
    }

    if geometry.type == "Point" or geometry.type == "MultiPoint" then
        -- No simplification for points
        new_geom.coordinates = geometry.coordinates
    elseif geometry.type == "LineString" then
        new_geom.coordinates = simplifyLineString(geometry.coordinates, epsilon)
    elseif geometry.type == "Polygon" then
        new_geom.coordinates = simplifyPolygon(geometry.coordinates, epsilon)
    elseif geometry.type == "MultiLineString" then
        new_geom.coordinates = simplifyMultiLineString(geometry.coordinates, epsilon)
    elseif geometry.type == "MultiPolygon" then
        new_geom.coordinates = simplifyMultiPolygon(geometry.coordinates, epsilon)
    elseif geometry.type == "GeometryCollection" then
        new_geom.geometries = {}
        for _, geom in ipairs(geometry.geometries or {}) do
            new_geom.geometries[#new_geom.geometries + 1] = simplifyGeometry(geom, epsilon)
        end
    else
        -- Unknown type, return as-is
        new_geom.coordinates = geometry.coordinates
    end

    return new_geom
end

-- Simplify an entire GeoJSON FeatureCollection or Topology
--- @param geojson table GeoJSON/TopoJSON data structure
--- @param parsed any GeoJSON/TopoJSON data structure
--- @param epsilon number in degrees (e.g., 0.01 = ~1.1km, 0.1 = ~11km)
--- @param tolerance any in degrees (e.g., 0.01 = ~1.1km, 0.1 = ~11km)
--- @return: simplified GeoJSON with same structure
function M.simplifyGeoJSON(geojson, epsilon)
    if not geojson or type(geojson) ~= "table" then
        return geojson
    end

    -- Handle TopoJSON (arcs are already simplified in arc format, so skip)
    if geojson.type == "Topology" then
        sasl.logWarning("Simplification not supported for TopoJSON (already optimized)")
        return geojson
    end

    -- Handle FeatureCollection
    if geojson.type == "FeatureCollection" then
        local simplified = {
            type = "FeatureCollection",
            features = {}
        }

        local original_count = 0
        local simplified_count = 0

        for _, feature in ipairs(geojson.features or {}) do
            local new_feature = {
                type = "Feature",
                geometry = simplifyGeometry(feature.geometry, epsilon),
                properties = feature.properties
            }

            simplified.features[#simplified.features + 1] = new_feature

            -- Count vertices for statistics
            if feature.geometry and feature.geometry.coordinates then
                original_count = original_count + countVertices(feature.geometry.coordinates)
                simplified_count = simplified_count + countVertices(new_feature.geometry.coordinates)
            end
        end

        if original_count > 0 then
            local reduction = 100 * (1 - simplified_count / original_count)
            sasl.logInfo(string.format("Simplification: %d → %d vertices (%.1f%% reduction)",
                original_count, simplified_count, reduction))
        end

        return simplified
    end

    -- Handle single Feature
    if geojson.type == "Feature" then
        return {
            type = "Feature",
            geometry = simplifyGeometry(geojson.geometry, epsilon),
            properties = geojson.properties
        }
    end

    -- Handle bare geometry
    if geojson.type then
        return simplifyGeometry(geojson, epsilon)
    end

    -- Unknown structure, return as-is
    return geojson
end

-- Count total vertices in a coordinate structure (for statistics)
function countVertices(coords)
    if not coords or type(coords) ~= "table" then
        return 0
    end

    -- Check if this is a point (two numbers)
    if type(coords[1]) == "number" and type(coords[2]) == "number" then
        return 1
    end

    -- Recursively count nested arrays
    local count = 0
    for _, item in ipairs(coords) do
        count = count + countVertices(item)
    end
    return count
end

-------------------------------------------------------------------------------
-- Utility Functions
-------------------------------------------------------------------------------

-- Calculate appropriate epsilon for desired vertex reduction
--- @param target_reduction number of vertices to remove (0.0-1.0, e.g., 0.9 = 90% reduction)
--- @param fraction any of vertices to remove (0.0-1.0, e.g., 0.9 = 90% reduction)
--- @return: epsilon value in degrees (approximate)
function M.epsilonForReduction(target_reduction)
    -- Empirical formula based on typical geographic data
    -- Higher reduction = larger epsilon = more aggressive simplification
    local epsilon_map = {
        [0.95] = 0.5,   -- 95% reduction: ~55km tolerance
        [0.90] = 0.2,   -- 90% reduction: ~22km
        [0.70] = 0.05,  -- 70% reduction: ~5.5km
        [0.50] = 0.01,  -- 50% reduction: ~1.1km
        [0.30] = 0.005, -- 30% reduction: ~550m
        [0.10] = 0.001, -- 10% reduction: ~110m
    }

    -- Find closest match
    local best_epsilon = 0.01
    local best_diff = math.abs(target_reduction - 0.5)

    for reduction, epsilon in pairs(epsilon_map) do
        local diff = math.abs(target_reduction - reduction)
        if diff < best_diff then
            best_diff = diff
            best_epsilon = epsilon
        end
    end

    return best_epsilon
end

-- Pre-defined LOD levels for common use cases
M.LOD_LEVELS = {
    ULTRA_LOW  = { epsilon = 0.5,   reduction = 0.95, desc = "World view (10,000+ km range)" },
    LOW        = { epsilon = 0.2,   reduction = 0.90, desc = "Continental (5,000-10,000 km)" },
    MEDIUM     = { epsilon = 0.05,  reduction = 0.70, desc = "National (1,000-5,000 km)" },
    HIGH       = { epsilon = 0.01,  reduction = 0.50, desc = "Regional (500-1,000 km)" },
    ULTRA_HIGH = { epsilon = 0.005, reduction = 0.30, desc = "Local (100-500 km)" },
    ORIGINAL   = { epsilon = 0,     reduction = 0.00, desc = "Original detail (<100 km)" },
}

return M