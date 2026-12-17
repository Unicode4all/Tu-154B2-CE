-- Quadtree spatial index for fast viewport culling
-- Reduces segment visibility queries from O(N) to O(log N + K)
-- where N = total segments, K = visible segments

local M = {}

-------------------------------------------------------------------------------
-- Quadtree Node Structure
-------------------------------------------------------------------------------

-- Create a new quadtree node
--- @param bounds table {min_lat, max_lat, min_lon, max_lon}
--- @return: new node
local function createNode(bounds)
    return {
        bounds = bounds,
        children = nil,  -- nil = leaf node, table = internal node with 4 children
        segments = {},   -- Segment list (only populated in leaf nodes)
        segment_count = 0,  -- Total segments in this subtree
    }
end

-------------------------------------------------------------------------------
-- Bounding Box Operations
-------------------------------------------------------------------------------

-- Check if two bounding boxes overlap
--- @param a number bounding boxes {min_lat, max_lat, min_lon, max_lon}
--- @param b any bounding boxes {min_lat, max_lat, min_lon, max_lon}
--- @return: true if overlap
local function boundsOverlap(a, b)
    return not (a.max_lat < b.min_lat or a.min_lat > b.max_lat or
                a.max_lon < b.min_lon or a.min_lon > b.max_lon)
end

-- Check if segment's bounding box overlaps node bounds
--- @param segment table with bbox field
--- @param segment table with bbox field
--- @param node table node
--- @param quadtree any node
--- @return: true if overlap (or no bbox = assume overlap)
local function segmentIntersectsNode(segment, node)
    local bbox = segment.bbox
    if not bbox then
        return true  -- Conservative: assume visible if no bbox
    end

    return boundsOverlap(bbox, node.bounds)
end

-- Compute bounds that contain all segments
--- @param segments table of segments with bbox field
--- @param array any of segments with bbox field
--- @return: {min_lat, max_lat, min_lon, max_lon}
local function computeGlobalBounds(segments)
    local bounds = {
        min_lat = 90,
        max_lat = -90,
        min_lon = 180,
        max_lon = -180,
    }

    for _, seg in ipairs(segments) do
        local bbox = seg.bbox
        if bbox then
            bounds.min_lat = math.min(bounds.min_lat, bbox.min_lat)
            bounds.max_lat = math.max(bounds.max_lat, bbox.max_lat)
            bounds.min_lon = math.min(bounds.min_lon, bbox.min_lon)
            bounds.max_lon = math.max(bounds.max_lon, bbox.max_lon)
        end
    end

    return bounds
end

-------------------------------------------------------------------------------
-- Quadtree Construction
-------------------------------------------------------------------------------

-- Split node into 4 children (quadrants)
--- @param node table to split
--- @param node table to split
local function splitNode(node)
    local b = node.bounds
    local mid_lat = (b.min_lat + b.max_lat) / 2
    local mid_lon = (b.min_lon + b.max_lon) / 2

    -- Create 4 children: SW, SE, NW, NE
    node.children = {
        createNode({ min_lat = b.min_lat, max_lat = mid_lat, min_lon = b.min_lon, max_lon = mid_lon }),  -- SW
        createNode({ min_lat = b.min_lat, max_lat = mid_lat, min_lon = mid_lon,   max_lon = b.max_lon }), -- SE
        createNode({ min_lat = mid_lat,   max_lat = b.max_lat, min_lon = b.min_lon, max_lon = mid_lon }), -- NW
        createNode({ min_lat = mid_lat,   max_lat = b.max_lat, min_lon = mid_lon,   max_lon = b.max_lon }) -- NE
    }

    -- Redistribute segments to children
    for _, seg in ipairs(node.segments) do
        for _, child in ipairs(node.children) do
            if segmentIntersectsNode(seg, child) then
                table.insert(child.segments, seg)
                child.segment_count = child.segment_count + 1
            end
        end
    end

    -- Clear parent's segment list (no longer a leaf)
    node.segments = {}
end

-- Insert segment into quadtree
--- @param node table node
--- @param current any node
--- @param segment table to insert
--- @param segment table to insert
--- @param depth number depth (for max depth limit)
--- @param current any depth (for max depth limit)
--- @param max_depth number tree depth
--- @param maximum any tree depth
--- @param max_segments number segments per leaf node before splitting
--- @param maximum any segments per leaf node before splitting
local function insertSegment(node, segment, depth, max_depth, max_segments)
    node.segment_count = node.segment_count + 1

    -- Stop splitting at max depth (prevent infinite recursion)
    if depth >= max_depth then
        table.insert(node.segments, segment)
        return
    end

    -- If leaf node and under capacity, just add
    if not node.children and #node.segments < max_segments then
        table.insert(node.segments, segment)
        return
    end

    -- If leaf node and over capacity, split it
    if not node.children then
        splitNode(node)
    end

    -- Insert into appropriate children (segment may span multiple quadrants)
    for _, child in ipairs(node.children) do
        if segmentIntersectsNode(segment, child) then
            insertSegment(child, segment, depth + 1, max_depth, max_segments)
        end
    end
end

-- Build quadtree from segment list
--- @param segments table of segments (must have bbox field)
--- @param array any of segments (must have bbox field)
--- @param opts table table (optional)
--- @param options any table (optional)
--   - max_depth: maximum tree depth (default 6)
--   - max_segments: max segments per leaf before split (default 50)
--- @return: root node
function M.build(segments, opts)
    opts = opts or {}
    local max_depth = opts.max_depth or 6
    local max_segments = opts.max_segments or 50

    if not segments or #segments == 0 then
        return nil
    end

    -- Compute global bounds
    local global_bounds = computeGlobalBounds(segments)

    -- Create root node
    local root = createNode(global_bounds)

    -- Insert all segments
    for _, seg in ipairs(segments) do
        insertSegment(root, seg, 0, max_depth, max_segments)
    end

    sasl.logInfo(string.format("Quadtree built: %d segments, depth %d, max %d per leaf",
        #segments, max_depth, max_segments))

    return root
end

-------------------------------------------------------------------------------
-- Quadtree Querying
-------------------------------------------------------------------------------

-- Query quadtree for segments overlapping viewport
--- @param node table node (start with root)
--- @param current any node (start with root)
--- @param view_bounds table {min_lat, max_lat, min_lon, max_lon}
--- @param viewport table {min_lat, max_lat, min_lon, max_lon}
--- @param result table array (optional, created if not provided)
--- @param result table array (optional, created if not provided)
--- @return: array of segments overlapping viewport
function M.query(node, view_bounds, result)
    result = result or {}

    if not node then
        return result
    end

    -- Skip if node doesn't overlap viewport
    if not boundsOverlap(node.bounds, view_bounds) then
        return result
    end

    -- Add all segments in this leaf node
    for _, seg in ipairs(node.segments) do
        -- Double-check segment bbox (node bounds are conservative)
        if segmentIntersectsNode(seg, { bounds = view_bounds }) then
            table.insert(result, seg)
        end
    end

    -- Recursively query children
    if node.children then
        for _, child in ipairs(node.children) do
            M.query(child, view_bounds, result)
        end
    end

    return result
end

-- Query with detailed statistics (for debugging/profiling)
--- @param node table node
--- @param root any node
--- @param view_bounds table bounds
--- @param viewport table bounds
--- @return: result array, stats table
function M.queryWithStats(node, view_bounds)
    local stats = {
        nodes_visited = 0,
        nodes_culled = 0,
        segments_tested = 0,
        segments_found = 0,
    }

    local function queryRecursive(n, bounds)
        stats.nodes_visited = stats.nodes_visited + 1

        if not boundsOverlap(n.bounds, bounds) then
            stats.nodes_culled = stats.nodes_culled + 1
            return {}
        end

        local result = {}

        for _, seg in ipairs(n.segments) do
            stats.segments_tested = stats.segments_tested + 1
            if segmentIntersectsNode(seg, { bounds = bounds }) then
                table.insert(result, seg)
                stats.segments_found = stats.segments_found + 1
            end
        end

        if n.children then
            for _, child in ipairs(n.children) do
                local child_result = queryRecursive(child, bounds)
                for _, seg in ipairs(child_result) do
                    table.insert(result, seg)
                end
            end
        end

        return result
    end

    local result = queryRecursive(node, view_bounds)
    return result, stats
end

-------------------------------------------------------------------------------
-- Utility Functions
-------------------------------------------------------------------------------

-- Get tree statistics (for debugging)
--- @param node table node
--- @param root any node
--- @return: stats table
function M.getStats(node)
    if not node then
        return {
            total_nodes = 0,
            leaf_nodes = 0,
            max_depth = 0,
            total_segments = 0,
            avg_segments_per_leaf = 0,
        }
    end

    local stats = {
        total_nodes = 0,
        leaf_nodes = 0,
        max_depth = 0,
        total_segments = 0,
        leaf_segment_counts = {},
    }

    local function traverse(n, depth)
        stats.total_nodes = stats.total_nodes + 1
        stats.max_depth = math.max(stats.max_depth, depth)

        if not n.children then
            -- Leaf node
            stats.leaf_nodes = stats.leaf_nodes + 1
            stats.total_segments = stats.total_segments + #n.segments
            table.insert(stats.leaf_segment_counts, #n.segments)
        else
            -- Internal node
            for _, child in ipairs(n.children) do
                traverse(child, depth + 1)
            end
        end
    end

    traverse(node, 0)

    if stats.leaf_nodes > 0 then
        stats.avg_segments_per_leaf = stats.total_segments / stats.leaf_nodes
    else
        stats.avg_segments_per_leaf = 0
    end

    return stats
end

-- Print tree statistics (for debugging)
function M.printStats(node)
    local stats = M.getStats(node)

    sasl.logInfo("Quadtree Statistics:")
    sasl.logInfo(string.format("  Total nodes: %d", stats.total_nodes))
    sasl.logInfo(string.format("  Leaf nodes: %d", stats.leaf_nodes))
    sasl.logInfo(string.format("  Max depth: %d", stats.max_depth))
    sasl.logInfo(string.format("  Total segments: %d", stats.total_segments))
    sasl.logInfo(string.format("  Avg segments/leaf: %.1f", stats.avg_segments_per_leaf))

    -- Compute min/max segments per leaf
    if #stats.leaf_segment_counts > 0 then
        local min_segs = math.huge
        local max_segs = 0
        for _, count in ipairs(stats.leaf_segment_counts) do
            min_segs = math.min(min_segs, count)
            max_segs = math.max(max_segs, count)
        end
        sasl.logInfo(string.format("  Segments/leaf range: %d - %d", min_segs, max_segs))
    end
end

return M