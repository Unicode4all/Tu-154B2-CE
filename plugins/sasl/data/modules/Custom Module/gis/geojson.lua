-- gis/geojson.lua: GeoJSON parsing and polygon triangulation
-- Parses GeoJSON FeatureCollections and provides polygon triangulation for rendering

local M = {}
--------------------------------------------------------------------------------
-- Shared-line optimization helpers
--------------------------------------------------------------------------------

-- Quantize coordinates so near-identical floats dedupe reliably.
-- Set precision ~= 0 to enable, e.g. 1e-7 (~1cm-ish at equator for lon/lat).
local function quantize(x, precision)
    if not precision or precision <= 0 then return x end
    return math.floor(x / precision + 0.5) * precision
end

local function coordKey(lon, lat, precision)
    lon = quantize(lon, precision)
    lat = quantize(lat, precision)
    -- Using string keys is fast enough in Lua for typical GeoJSON sizes.
    return tostring(lon) .. "," .. tostring(lat)
end

-- Intern vertices into a global list; return vertex id (1-based).
local function internVertex(state, lon, lat)
    local key = coordKey(lon, lat, state.precision)
    local id = state.vmap[key]
    if id then return id end

    id = #state.vertices + 1
    state.vertices[id] = { lon, lat } -- store original (or quantized) as needed
    state.vmap[key] = id
    return id
end

-- Convert a coords array {{lon,lat},...} -> vertex id array {vid,...}
local function coordsToVertexIds(state, coords)
    local vids = {}
    for i = 1, #coords do
        local c = coords[i]
        vids[i] = internVertex(state, c[1], c[2])
    end
    return vids
end

-- Remove duplicate closing vertex id if ring is explicitly closed.
local function stripClosingVertexId(vids)
    local n = #vids
    if n >= 2 and vids[1] == vids[n] then
        table.remove(vids, n)
    end
    return vids
end

-- Undirected edge key from two vertex ids (so shared edges match regardless of direction)
local function edgeKey(a, b)
    if a < b then
        return a .. ":" .. b
    else
        return b .. ":" .. a
    end
end

--------------------------------------------------------------------------------
-- Bounding Box Computation
--------------------------------------------------------------------------------

--- Compute bounding box for a coordinate array
--- @param coords table
function M.computeBoundingBox(coords)
    if not coords or #coords < 1 then
        return nil
    end

    local min_lat, max_lat = 90, -90
    local min_lon, max_lon = 180, -180

    for _, coord in ipairs(coords) do
        local lon, lat = coord[1], coord[2]
        if lat < min_lat then min_lat = lat end
        if lat > max_lat then max_lat = lat end
        if lon < min_lon then min_lon = lon end
        if lon > max_lon then max_lon = lon end
    end

    return {
        min_lat = min_lat,
        max_lat = max_lat,
        min_lon = min_lon,
        max_lon = max_lon
    }
end

--------------------------------------------------------------------------------
-- Polygon Triangulation (Ear Clipping Algorithm)
--------------------------------------------------------------------------------
-- Triangulates a simple polygon into triangles for rendering.

--- Check if polygon vertices are in clockwise order
local function isClockwise(coords)
    local sum = 0
    local n = #coords
    for i = 1, n do
        local j = (i % n) + 1
        sum = sum + (coords[j][1] - coords[i][1]) * (coords[j][2] + coords[i][2])
    end
    return sum > 0
end
M.isClockwise = isClockwise

--- Calculate signed area of triangle (positive = counter-clockwise)
local function triangleArea(p1, p2, p3)
    return (p2[1] - p1[1]) * (p3[2] - p1[2]) - (p3[1] - p1[1]) * (p2[2] - p1[2])
end
M.triangleArea = triangleArea

--- Check if point p is inside triangle (p1, p2, p3)
local function pointInTriangle(p, a, b, c)
    local ab = triangleArea(a, b, p)
    local bc = triangleArea(b, c, p)
    local ca = triangleArea(c, a, p)

    -- Strictly inside: no zero-area allowed
    return (ab > 0 and bc > 0 and ca > 0)
end
M.pointInTriangle = pointInTriangle

--- Check if vertex at index i is an "ear" (can be clipped)
local function isEar(coords, indices, i, n)
    local prev_idx = indices[((i - 2) % n) + 1]
    local curr_idx = indices[i]
    local next_idx = indices[(i % n) + 1]

    local p1 = coords[prev_idx]
    local p2 = coords[curr_idx]
    local p3 = coords[next_idx]

    if not (p1 and p2 and p3) then
        return false
    end

    -- Check if the triangle is convex (counter-clockwise for CCW polygon)
    local area = triangleArea(p1, p2, p3)

    -- Reject reflex AND collinear vertices
    if area <= 1e-12 then
        return false
    end


    -- Check if any other vertex is inside this triangle
    for j = 1, n do
        local idx = indices[j]
        if idx ~= prev_idx and idx ~= curr_idx and idx ~= next_idx then
            local q = coords[idx]

            -- Skip points nearly on the ear edges
            if math.abs(triangleArea(p1, p2, q)) < 1e-12 or
                math.abs(triangleArea(p2, p3, q)) < 1e-12 or
                math.abs(triangleArea(p3, p1, q)) < 1e-12 then
                goto continue
            end

            if pointInTriangle(q, p1, p2, p3) then
                return false
            end
            ::continue::
        end
    end


    return true
end

local function samePoint(a, b)
    return a and b and a[1] == b[1] and a[2] == b[2]
end

-- Remove invalid points, consecutive duplicates, and duplicate closing vertex.
-- Returns a NEW coords array (dense 1..n).
local function sanitizeRing(coords)
    if not coords or #coords < 3 then return {} end

    local out = {}
    local last = nil

    for i = 1, #coords do
        local c = coords[i]
        if type(c) == "table" then
            local lon, lat = c[1], c[2]
            if type(lon) == "number" and type(lat) == "number" then
                -- drop consecutive duplicates
                if not last or lon ~= last[1] or lat ~= last[2] then
                    out[#out + 1] = { lon, lat }
                    last = out[#out]
                end
            end
        end
    end

    -- drop duplicate closing vertex
    local n = #out
    if n >= 2 and samePoint(out[1], out[n]) then
        table.remove(out, n)
    end

    return out
end


--- Triangulate a simple polygon using ear clipping algorithm
--- @param coords table
function M.triangulatePolygon(coords)
    coords = sanitizeRing(coords)

    local n = #coords
    if n < 3 then return {} end

    if n < 3 then return {} end

    -- Create working copy of indices
    local indices = {}
    for i = 1, n do
        indices[i] = i
    end

    -- Ensure counter-clockwise winding for ear clipping
    local is_ccw = not isClockwise(coords)

    -- If clockwise, reverse indices AND flip orientation logic
    if not is_ccw then
        local reversed = {}
        for i = 1, n do
            reversed[i] = indices[n - i + 1]
        end
        indices = reversed
        is_ccw = true
    end


    local triangles = {}
    local remaining = n

    -- Ear clipping loop
    local max_iterations = n * n -- Safety limit
    local iterations = 0
    local i = 1

    while remaining > 3 and iterations < max_iterations do
        iterations = iterations + 1

        if isEar(coords, indices, i, remaining) then
            -- Found an ear, clip it
            local prev_i = ((i - 2) % remaining) + 1
            local next_i = (i % remaining) + 1

            table.insert(triangles, {
                indices[prev_i],
                indices[i],
                indices[next_i]
            })

            -- Remove the clipped vertex
            table.remove(indices, i)
            remaining = remaining - 1

            -- Adjust index after removal
            if i > remaining then
                i = 1
            end
        else
            -- Move to next vertex
            i = (i % remaining) + 1
        end
    end

    -- Add the final triangle
    if remaining == 3 then
        table.insert(triangles, { indices[1], indices[2], indices[3] })
    end

    return triangles
end

--------------------------------------------------------------------------------
-- Shared polygon edge dedupe helpers (boundary extraction)
--------------------------------------------------------------------------------

local function quantize(x, precision)
    if not precision or precision <= 0 then return x end
    return math.floor(x / precision + 0.5) * precision
end

local function coordKey(lon, lat, precision)
    lon = quantize(lon, precision)
    lat = quantize(lat, precision)
    return tostring(lon) .. "," .. tostring(lat)
end

local function edgeKey(a, b)
    -- undirected key
    if a < b then return a .. ":" .. b end
    return b .. ":" .. a
end

local function internVertex(state, lon, lat)
    local key = coordKey(lon, lat, state.precision)
    local id = state.vmap[key]
    if id then return id end
    id = #state.vertices + 1
    state.vertices[id] = { lon, lat }
    state.vmap[key] = id
    return id
end

local function coordsToVids(state, coords)
    local vids = {}
    for i = 1, #coords do
        local c = coords[i]
        vids[i] = internVertex(state, c[1], c[2])
    end
    -- Strip duplicate closing vertex (GeoJSON rings often repeat first point)
    local n = #vids
    if n >= 2 and vids[1] == vids[n] then
        table.remove(vids, n)
    end
    return vids
end

local function vidsToCoords(vertices, vids)
    local out = {}
    for i = 1, #vids do
        local v = vertices[vids[i]]
        out[i] = { v[1], v[2] }
    end
    return out
end

-- Build stitched polylines from a set of boundary edges (undirected), by walking adjacency.
-- Returns array of polylines (each polyline is a vids array).
local function stitchBoundaryPolylines(boundaryEdges)
    -- adjacency: vid -> {neighbor1, neighbor2, ...}
    local adj = {}
    local function addAdj(a, b)
        local t = adj[a]
        if not t then
            t = {}; adj[a] = t
        end
        t[#t + 1] = b
    end

    -- Track each undirected edge as unused/used
    local unused = {}
    for k, e in pairs(boundaryEdges) do
        unused[k] = { a = e.a, b = e.b }
        addAdj(e.a, e.b)
        addAdj(e.b, e.a)
    end

    local function degree(v)
        local t = adj[v]
        return t and #t or 0
    end

    local function popUnusedEdge(a, b)
        local k = edgeKey(a, b)
        local e = unused[k]
        unused[k] = nil
        return e
    end

    local function pickNextNeighbor(curr, prev)
        local nbrs = adj[curr]
        if not nbrs then return nil end
        if #nbrs == 1 then return nbrs[1] end
        -- prefer not going back to prev
        if nbrs[1] ~= prev then return nbrs[1] end
        if nbrs[2] ~= prev then return nbrs[2] end
        -- fallback
        return nbrs[1]
    end

    local polylines = {}

    -- Start from “endpoints” first (degree != 2), then remaining loops.
    local starts = {}
    for v, _ in pairs(adj) do
        local d = degree(v)
        if d ~= 2 then starts[#starts + 1] = v end
    end

    local function walkFrom(start)
        local nbrs = adj[start]
        if not nbrs or #nbrs == 0 then return end

        for _, first in ipairs(nbrs) do
            -- if this edge still unused, start a new polyline
            local k = edgeKey(start, first)
            if unused[k] then
                local line = { start }
                local prev = start
                local curr = first
                popUnusedEdge(prev, curr)
                line[#line + 1] = curr

                while true do
                    local nxt = pickNextNeighbor(curr, prev)
                    if not nxt then break end
                    local nk = edgeKey(curr, nxt)
                    if not unused[nk] then
                        break
                    end
                    prev, curr = curr, nxt
                    popUnusedEdge(prev, curr)
                    line[#line + 1] = curr

                    -- For open polylines, stop at endpoints
                    if degree(curr) ~= 2 then break end
                end

                polylines[#polylines + 1] = line
            end
        end
    end

    for i = 1, #starts do
        walkFrom(starts[i])
    end

    -- Remaining edges are loops
    while true do
        local anyKey, anyEdge = next(unused)
        if not anyKey then break end
        local start = anyEdge.a
        -- force a walk from start
        walkFrom(start)
    end

    return polylines
end


--------------------------------------------------------------------------------
-- GeoJSON Parsing
--------------------------------------------------------------------------------

--- Parse GeoJSON FeatureCollection into arrays of geometry elements
-- Supports: Point, MultiPoint, LineString, MultiLineString, Polygon, MultiPolygon
--         segments: Array of { coords = [[lon,lat], ...], bbox = {...}, is_polygon = bool, triangles = [...] }
--         points: Array of { lon = num, lat = num, properties = {...} }
--- @param geojson table
--- @param opts table
function M.parseGeoJSON(geojson, opts)
    opts = opts or {}

    local result = {
        segments = {},
        points = {},
    }

    if geojson.type ~= "FeatureCollection" or not geojson.features then
        return result
    end

    local state = {
        precision = opts.precision or 0, -- e.g. 1e-7 to dedupe float noise
        vertices = {},
        vmap = {},
        edgeCount = {}, -- undirected edge -> count across polygon outers
        edgeStore = {}, -- undirected edge -> {a=vid, b=vid}
    }

    local polygon_outers = {} -- store for second pass: { coords=..., vids=..., triangles=... }

    local function countOuterEdges(vids)
        local n = #vids
        if n < 2 then return end
        for i = 1, n do
            local a = vids[i]
            local b = vids[(i % n) + 1]
            local k = edgeKey(a, b)
            state.edgeCount[k] = (state.edgeCount[k] or 0) + 1
            if not state.edgeStore[k] then
                state.edgeStore[k] = { a = a, b = b }
            end
        end
    end

    -- Pass 1: parse features. For polygons, compute triangles + count edges.
    for _, feature in ipairs(geojson.features) do
        local geom = feature.geometry
        local props = feature.properties or {}

        if geom then
            if geom.type == "Point" then
                local c = geom.coordinates
                table.insert(result.points, { lon = c[1], lat = c[2], properties = props })
            elseif geom.type == "MultiPoint" then
                for _, c in ipairs(geom.coordinates) do
                    table.insert(result.points, { lon = c[1], lat = c[2], properties = props })
                end
            elseif geom.type == "LineString" then
                local coords = geom.coordinates
                table.insert(result.segments, {
                    coords = coords,
                    bbox = M.computeBoundingBox(coords),
                    is_polygon = false,
                    properties = props,
                })
            elseif geom.type == "MultiLineString" then
                for _, line in ipairs(geom.coordinates) do
                    table.insert(result.segments, {
                        coords = line,
                        bbox = M.computeBoundingBox(line),
                        is_polygon = false,
                        properties = props,
                    })
                end
            elseif geom.type == "Polygon" then
                local coords = geom.coordinates and geom.coordinates[1]
                if coords and #coords >= 3 then
                    local vids = coordsToVids(state, coords)
                    countOuterEdges(vids)

                    local triangles = M.triangulatePolygon(coords)
                    table.insert(polygon_outers, {
                        coords = coords,
                        vids = vids,
                        triangles = triangles,
                        properties = props,
                    })

                    -- Keep polygon fill as before (your cache builder needs coords+triangles)
                    table.insert(result.segments, {
                        coords = coords,
                        bbox = M.computeBoundingBox(coords),
                        is_polygon = true,
                        triangles = triangles,
                        properties = props,
                    })
                end
            elseif geom.type == "MultiPolygon" then
                for _, poly in ipairs(geom.coordinates or {}) do
                    local coords = poly and poly[1]
                    if coords and #coords >= 3 then
                        local vids = coordsToVids(state, coords)
                        countOuterEdges(vids)

                        local triangles = M.triangulatePolygon(coords)
                        table.insert(polygon_outers, {
                            coords = coords,
                            vids = vids,
                            triangles = triangles,
                            properties = props,
                        })

                        table.insert(result.segments, {
                            coords = coords,
                            bbox = M.computeBoundingBox(coords),
                            is_polygon = true,
                            triangles = triangles,
                            properties = props,
                        })
                    end
                end
            end
        end
    end

    -- Pass 2: build global boundary linework once:
    -- boundary edges are those used exactly once among all polygon outers.
    if opts.shared_lines ~= false then
        local boundaryEdges = {}
        for k, cnt in pairs(state.edgeCount) do
            if cnt == 1 then
                boundaryEdges[k] = state.edgeStore[k]
            end
        end

        -- Stitch edges into longer polylines to reduce segment count further
        local polylines = stitchBoundaryPolylines(boundaryEdges)

        for _, vids in ipairs(polylines) do
            local coords = vidsToCoords(state.vertices, vids)
            table.insert(result.segments, {
                coords = coords,
                bbox = M.computeBoundingBox(coords),
                is_polygon = false,
                is_boundary = true,
                properties = opts.boundary_properties, -- optionally attach style props
            })
        end
    end

    return result
end

--- Load and parse a GeoJSON file
--- @param filepath string
--- @param json_decode function
function M.loadGeoJSONFile(filepath, json_decode)
    local file = io.open(filepath, "r")
    if not file then
        return nil, "Could not open file: " .. filepath
    end

    local content = file:read("*all")
    file:close()

    -- Use provided decoder or try global json
    local decode = json_decode or (json and json.decode)
    if not decode then
        return nil, "No JSON decoder available"
    end

    local success, geojson = pcall(function()
        return decode(content)
    end)

    if not success then
        return nil, "Failed to parse JSON: " .. tostring(geojson)
    end

    return M.parseGeoJSON(geojson)
end

return M