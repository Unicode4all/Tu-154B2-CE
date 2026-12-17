-- TopoJSON parser for Tu-154 GIS module
-- Converts TopoJSON format to GeoJSON-compatible output for seamless integration
-- with existing map rendering pipeline

local M = {}

-- Import GeoJSON utilities for code reuse
local geojson = request("gis/geojson.lua")

-------------------------------------------------------------------------------
-- Arc Decoding Functions
-------------------------------------------------------------------------------

-- Decode a single TopoJSON arc with delta decompression and dequantization
--- @param arc_data table of [dx, dy] delta-encoded coordinates
--- @param Array any of [dx, dy] delta-encoded coordinates
--- @param transform table {scale = {sx, sy}, translate = {tx, ty}} for dequantization
--- @return: Array of {lon, lat} coordinate pairs
function M.decodeArc(arc_data, transform)
    if not arc_data or #arc_data == 0 then
        return {}
    end

    local coords = {}
    local x, y = 0, 0  -- Accumulate in quantized space (integers)

    -- Extract transform parameters (may be nil if no quantization used)
    local sx, sy = 1, 1
    local tx, ty = 0, 0

    if transform then
        sx = transform.scale and transform.scale[1] or 1
        sy = transform.scale and transform.scale[2] or 1
        tx = transform.translate and transform.translate[1] or 0
        ty = transform.translate and transform.translate[2] or 0
    end

    -- Decode each point (first is absolute from 0,0, rest are deltas)
    for i, point in ipairs(arc_data) do
        x = x + point[1]
        y = y + point[2]

        -- Dequantize: convert to geographic coordinates
        local lon = x * sx + tx
        local lat = y * sy + ty

        coords[i] = {lon, lat}
    end

    return coords
end

-- Stitch multiple arcs into a single coordinate array
--- @param arc_indices table of arc indices (positive = forward, negative = reversed)
--- @param Array any of arc indices (positive = forward, negative = reversed)
--- @param decoded_arcs table of decoded arc coordinate arrays (1-indexed)
--- @param Array any of decoded arc coordinate arrays (1-indexed)
--- @return: Array of {lon, lat} coordinates with duplicates at joints removed
local function stitchArcs(arc_indices, decoded_arcs)
    if not arc_indices or #arc_indices == 0 then
        return {}
    end

    local coords = {}

    for _, arc_index in ipairs(arc_indices) do
        local arc_coords

        if arc_index >= 0 then
            -- Forward arc reference (0-indexed in TopoJSON, convert to 1-indexed Lua)
            arc_coords = decoded_arcs[arc_index + 1]
        else
            -- Negative index means reversed arc
            local forward = decoded_arcs[-arc_index]
            if forward then
                arc_coords = {}
                for i = #forward, 1, -1 do
                    arc_coords[#arc_coords + 1] = forward[i]
                end
            end
        end

        if arc_coords then
            -- Append coordinates, skipping duplicate points at arc joints
            for i, coord in ipairs(arc_coords) do
                -- Skip first point of subsequent arcs (duplicates last point of previous)
                if #coords == 0 or i > 1 then
                    coords[#coords + 1] = {coord[1], coord[2]}
                end
            end
        end
    end

    return coords
end

-------------------------------------------------------------------------------
-- Geometry Conversion Functions
-------------------------------------------------------------------------------

-- Convert TopoJSON Point geometry to GeoJSON-compatible format
local function convertPoint(geometry, decoded_arcs)
    -- Point coordinates are stored directly, not as arc references
    if not geometry.coordinates then
        return nil
    end

    return {
        type = "Point",
        coordinates = geometry.coordinates,
        properties = geometry.properties or {}
    }
end

-- Convert TopoJSON MultiPoint geometry
local function convertMultiPoint(geometry, decoded_arcs)
    if not geometry.coordinates then
        return nil
    end

    return {
        type = "MultiPoint",
        coordinates = geometry.coordinates,
        properties = geometry.properties or {}
    }
end

-- Convert TopoJSON LineString geometry
local function convertLineString(geometry, decoded_arcs)
    if not geometry.arcs or #geometry.arcs == 0 then
        return nil
    end

    local coordinates = stitchArcs(geometry.arcs, decoded_arcs)

    return {
        type = "LineString",
        coordinates = coordinates,
        properties = geometry.properties or {}
    }
end

-- Convert TopoJSON MultiLineString geometry
local function convertMultiLineString(geometry, decoded_arcs)
    if not geometry.arcs or #geometry.arcs == 0 then
        return nil
    end

    local coordinates = {}
    for _, arc_sequence in ipairs(geometry.arcs) do
        local line_coords = stitchArcs(arc_sequence, decoded_arcs)
        if #line_coords > 0 then
            coordinates[#coordinates + 1] = line_coords
        end
    end

    return {
        type = "MultiLineString",
        coordinates = coordinates,
        properties = geometry.properties or {}
    }
end

-- Convert TopoJSON Polygon geometry
-- Note: Currently only processes outer ring, ignores holes (inner rings)
local function convertPolygon(geometry, decoded_arcs)
    if not geometry.arcs or #geometry.arcs == 0 then
        return nil
    end

    local coordinates = {}

    -- Process each ring (first is outer, rest are holes)
    for _, arc_sequence in ipairs(geometry.arcs) do
        local ring_coords = stitchArcs(arc_sequence, decoded_arcs)
        if #ring_coords > 0 then
            coordinates[#coordinates + 1] = ring_coords
        end
    end

    return {
        type = "Polygon",
        coordinates = coordinates,
        properties = geometry.properties or {}
    }
end

-- Convert TopoJSON MultiPolygon geometry
local function convertMultiPolygon(geometry, decoded_arcs)
    if not geometry.arcs or #geometry.arcs == 0 then
        return nil
    end

    local coordinates = {}

    -- Each polygon in the multi-polygon
    for _, polygon_arcs in ipairs(geometry.arcs) do
        local polygon_coords = {}

        -- Each ring in the polygon
        for _, arc_sequence in ipairs(polygon_arcs) do
            local ring_coords = stitchArcs(arc_sequence, decoded_arcs)
            if #ring_coords > 0 then
                polygon_coords[#polygon_coords + 1] = ring_coords
            end
        end

        if #polygon_coords > 0 then
            coordinates[#coordinates + 1] = polygon_coords
        end
    end

    return {
        type = "MultiPolygon",
        coordinates = coordinates,
        properties = geometry.properties or {}
    }
end

-- Convert TopoJSON GeometryCollection
local function convertGeometryCollection(geometry, decoded_arcs)
    if not geometry.geometries then
        return nil
    end

    local geometries = {}

    for _, geom in ipairs(geometry.geometries) do
        local converted = convertGeometry(geom, decoded_arcs)
        if converted then
            geometries[#geometries + 1] = converted
        end
    end

    return {
        type = "GeometryCollection",
        geometries = geometries,
        properties = geometry.properties or {}
    }
end

-- Convert any TopoJSON geometry to GeoJSON format
function convertGeometry(geometry, decoded_arcs)
    if not geometry or not geometry.type then
        return nil
    end

    local geom_type = geometry.type

    if geom_type == "Point" then
        return convertPoint(geometry, decoded_arcs)
    elseif geom_type == "MultiPoint" then
        return convertMultiPoint(geometry, decoded_arcs)
    elseif geom_type == "LineString" then
        return convertLineString(geometry, decoded_arcs)
    elseif geom_type == "MultiLineString" then
        return convertMultiLineString(geometry, decoded_arcs)
    elseif geom_type == "Polygon" then
        return convertPolygon(geometry, decoded_arcs)
    elseif geom_type == "MultiPolygon" then
        return convertMultiPolygon(geometry, decoded_arcs)
    elseif geom_type == "GeometryCollection" then
        return convertGeometryCollection(geometry, decoded_arcs)
    else
        sasl.logWarning("TopoJSON: Unknown geometry type '" .. geom_type .. "'")
        return nil
    end
end

-------------------------------------------------------------------------------
-- Main Parser Function
-------------------------------------------------------------------------------

-- Parse TopoJSON data into GeoJSON-compatible format
--- @param topojson table TopoJSON data structure
--- @param Parsed any TopoJSON data structure
--- @param opts table table:
--- @param Options any table:
--   - precision: Coordinate quantization (default: 0)
--   - shared_lines: Enable boundary extraction (default: true)
--   - object_name: Which TopoJSON object to parse (default: first object)
--- @return: {segments = [...], points = [...]} compatible with existing renderer
function M.parseTopoJSON(topojson, opts)
    opts = opts or {}

    -- Validate TopoJSON structure
    if not topojson or topojson.type ~= "Topology" then
        sasl.logWarning("TopoJSON: Invalid topology (expected type='Topology')")
        return {segments = {}, points = {}}
    end

    if not topojson.objects then
        sasl.logWarning("TopoJSON: No objects found in topology")
        return {segments = {}, points = {}}
    end

    -- Step 1: Decode all arcs once (shared arc optimization)
    local decoded_arcs = {}
    if topojson.arcs then
        for i, arc_data in ipairs(topojson.arcs) do
            decoded_arcs[i] = M.decodeArc(arc_data, topojson.transform)
        end
    end

    -- Step 2: Select which object to parse
    local object_name = opts.object_name
    local object_data

    if object_name then
        object_data = topojson.objects[object_name]
        if not object_data then
            sasl.logWarning("TopoJSON: Object '" .. object_name .. "' not found")
            return {segments = {}, points = {}}
        end
    else
        -- Use first object if not specified
        for name, data in pairs(topojson.objects) do
            object_name = name
            object_data = data
            break
        end
    end

    if not object_data then
        sasl.logWarning("TopoJSON: No objects to parse")
        return {segments = {}, points = {}}
    end

    -- Step 3: Convert to GeoJSON FeatureCollection format
    local features = {}

    if object_data.type == "GeometryCollection" and object_data.geometries then
        -- Most common case: object is a GeometryCollection
        for _, geometry in ipairs(object_data.geometries) do
            local converted = convertGeometry(geometry, decoded_arcs)
            if converted then
                features[#features + 1] = {
                    type = "Feature",
                    geometry = converted,
                    properties = converted.properties or {}
                }
            end
        end
    else
        -- Object is a single geometry
        local converted = convertGeometry(object_data, decoded_arcs)
        if converted then
            features[#features + 1] = {
                type = "Feature",
                geometry = converted,
                properties = converted.properties or {}
            }
        end
    end

    -- Step 4: Create GeoJSON FeatureCollection
    local geojson_data = {
        type = "FeatureCollection",
        features = features
    }

    -- Step 5: Reuse existing GeoJSON parser to generate segments/points
    -- This ensures identical rendering pipeline and caching behavior
    local parsed = geojson.parseGeoJSON(geojson_data, {
        shared_lines = opts.shared_lines ~= false,  -- Default true
        precision = opts.precision or 1e-7,
    })

    return parsed
end

-------------------------------------------------------------------------------
-- File Loading Function
-------------------------------------------------------------------------------

-- Load and parse a TopoJSON file
--- @param filepath string to TopoJSON file
--- @param Path any to TopoJSON file
--- @param json_decode function decoder function (optional, uses global json.decode if not provided)
--- @param JSON any decoder function (optional, uses global json.decode if not provided)
--- @param opts table to pass to parseTopoJSON
--- @param Options any to pass to parseTopoJSON
--- @return: {segments = [...], points = [...]}, error_message
function M.loadTopoJSONFile(filepath, json_decode, opts)
    local file = io.open(filepath, "r")
    if not file then
        return nil, "Could not open file: " .. filepath
    end

    local content = file:read("*all")
    file:close()

    -- Use provided decoder or fallback to global json
    local decode = json_decode or (json and json.decode)
    if not decode then
        return nil, "No JSON decoder available"
    end

    -- Parse JSON
    local success, topojson = pcall(function()
        return decode(content)
    end)

    if not success then
        return nil, "Failed to parse JSON: " .. tostring(topojson)
    end

    -- Parse TopoJSON
    local parsed = M.parseTopoJSON(topojson, opts)
    return parsed, nil
end

-------------------------------------------------------------------------------

return M