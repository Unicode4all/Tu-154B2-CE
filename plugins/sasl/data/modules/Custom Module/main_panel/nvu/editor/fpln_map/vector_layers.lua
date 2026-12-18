--------------------------------------------------------------------------------
-- Flight Planner Map - vector map layers and native GIS bridge
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- Loads and draws the background vector layers (country outlines, airports) from
-- config.vector_layers. Any GDAL-readable source works (currently ESRI Shapefiles and
-- GeoJSON); the native t154_gis_native bridge does the parsing, level-of-detail
-- generation, triangulation and projection. A pure-Lua GeoJSON/TopoJSON path is retained
-- as a fallback, and a layer that neither path can load is disabled (logged once).
--
-- initializeNativeGISBridge : one-time bridge probe (called from the deferred-init block).
-- loadVectorLayers / pumpVectorLayerLoads : non-blocking cold load, a few layers per frame.
-- buildVectorLayerCache[Async] : project one layer's segments/polygons/points to screen
--   space, handling antimeridian splits and viewport culling; the async variant offloads
--   native projection to a background job and yields.
-- drawVectorLayers -> drawVectorLayer : per-frame draw, LOD chosen by range_km, pan
--   applied in pixels at draw time. toggleVectorLayer / getVectorLayer : layer state.
--------------------------------------------------------------------------------


function mergeNativeNavaidScreenLayers(target_layers, native_layers)
    for nav_type, native_layer in pairs(native_layers or {}) do
        local layer_type = tonumber(native_layer and native_layer.type) or tonumber(nav_type) or nav_type
        local target_layer = target_layers[layer_type]
        if target_layer and native_layer.items then
            local items = {}
            for _, item in ipairs(native_layer.items) do
                local item_type = tonumber(item.type) or (item.nav and tonumber(item.nav.type)) or layer_type
                if item_type == layer_type then
                    item.type = layer_type
                    if item.nav then
                        item.nav.type = layer_type
                    end
                    items[#items + 1] = item
                end
            end
            target_layer.items = items
        end
    end
end

function initializeNativeGISBridge()
    local ok, native_or_err = pcall(require, "t154_gis_native")
    if ok and native_or_err then
        t154_gis_native = native_or_err
        local init_ok, init_err = t154_gis_native.init()
        if init_ok then
            t154_gis_available = true
            sasl.logInfo("FPLN Map: native GIS bridge ready (" .. tostring(t154_gis_native.version() or "unknown") .. ")")
        else
            t154_gis_error = init_err or t154_gis_native.getLastError()
            sasl.logWarning("FPLN Map: native GIS bridge unavailable; static GIS layers will be disabled: " ..
                tostring(t154_gis_error))
        end
    else
        t154_gis_error = native_or_err
        sasl.logWarning("FPLN Map: native GIS bridge module unavailable; static GIS layers will be disabled: " ..
            tostring(t154_gis_error))
    end
end

function getNativeProjectionTypeCode(proj_type)
    if proj_type == "mercator" then
        return 1
    elseif proj_type == "grid" then
        return 2
    elseif proj_type == "perspective" then
        return 3
    end
    return 0
end

function buildNativeGISView(center_lat, center_lon, map_center_x, map_center_y, scale,
                            view_center_lat, view_center_lon, lat_range, lon_range)
    return {
        projection_type_code = getNativeProjectionTypeCode(map_view.projection),
        center_lat = center_lat,
        center_lon = center_lon,
        map_center_x = map_center_x,
        map_center_y = map_center_y,
        scale = scale,
        view_center_lat = view_center_lat,
        view_center_lon = view_center_lon,
        lat_range = lat_range,
        lon_range = lon_range,
        perspective_altitude_km = map_view.persp_alt_km,
        grid_rotation_deg = map_view.grid_rot,
    }
end

function buildNativeLODLevels(native_layer)
    local lod_levels = {}
    local summary = native_layer and native_layer.summary or {}
    for idx, lod in ipairs(summary.lod_levels or {}) do
        lod_levels[#lod_levels + 1] = {
            min_range_km = lod.min_range_km or 0,
            native = true,
            native_layer = native_layer,
            native_lod_idx = idx,
            segment_count = lod.segments or 0,
            point_count = lod.points or 0,
        }
    end
    if #lod_levels == 0 then
        lod_levels[1] = {
            min_range_km = 0,
            native = true,
            native_layer = native_layer,
            native_lod_idx = 1,
            segment_count = 0,
            point_count = 0,
        }
    end
    return lod_levels
end

function finishNativeVectorLayerLoad(layer, native_layer)
    local layer_id = layer.id
    vector_layer_data[layer_id] = {
        loaded = true,
        native = true,
        native_layer = native_layer,
        lod_levels = buildNativeLODLevels(native_layer),
    }

    local full_lod = vector_layer_data[layer_id].lod_levels[#vector_layer_data[layer_id].lod_levels]
    sasl.logInfo(string.format(
        "FPLN Map: Loaded native layer '%s' with %d LOD levels (%d segs, %d pts at full detail)",
        layer_id,
        #vector_layer_data[layer_id].lod_levels,
        full_lod.segment_count or 0,
        full_lod.point_count or 0))
    invalidateMapCaches({ "vector:" .. layer_id })
end

function failNativeVectorLayerLoad(layer, err)
    layer.enabled = false
    vector_layer_data[layer.id] = {
        loaded = false,
        native_error = err,
        lod_levels = {},
    }
    sasl.logWarning("FPLN Map: native layer '" .. tostring(layer.id) .. "' failed and was disabled: " ..
        tostring(err))
    invalidateMapCaches({ "vector:" .. layer.id })
end

function shouldUseNativeLayerLod(layer)
    return layer and layer.useLod == true
end

function logNativeLayerLoadDuration(layer_id, started_at, loaded, native_layer, err)
    local elapsed = started_at and (os.clock() - started_at) or 0
    if loaded and native_layer then
        local summary = native_layer.summary or {}
        sasl.logInfo(string.format(
            "FPLN Map: native layer '%s' ready in %.2fs (%d LOD levels)",
            tostring(layer_id),
            elapsed,
            #(summary.lod_levels or {})))
        return
    end

    sasl.logWarning(string.format(
        "FPLN Map: native layer '%s' failed after %.2fs: %s",
        tostring(layer_id),
        elapsed,
        tostring(err)))
end

function finalizeNativeLayerLoad(active_job, native_layer, native_err)
    local err_text = native_err or (t154_gis_native and t154_gis_native.getLastError and t154_gis_native.getLastError()) or
        "native layer load failed"
    if native_layer then
        finishNativeVectorLayerLoad(active_job.layer, native_layer)
        logNativeLayerLoadDuration(active_job.layer.id, active_job.started_at, true, native_layer, nil)
    else
        failNativeVectorLayerLoad(active_job.layer, err_text)
        logNativeLayerLoadDuration(active_job.layer.id, active_job.started_at, false, nil, err_text)
    end

    vector_layer_load_state.loaded_layers = (vector_layer_load_state.loaded_layers or 0) + 1
end

function logNativeLayerLoadTotalIfComplete()
    if vector_layer_load_state.logged_total then
        return
    end

    if #(vector_layer_load_state.active_jobs or {}) > 0 then
        return
    end

    if #(vector_layer_load_state.queue or {}) > 0 then
        return
    end

    vector_layer_load_state.logged_total = true
    if vector_layer_load_state.started_at and (vector_layer_load_state.total_layers or 0) > 0 then
        sasl.logInfo(string.format(
            "FPLN Map: native vector cold load complete in %.2fs (%d/%d layers)",
            os.clock() - vector_layer_load_state.started_at,
            vector_layer_load_state.loaded_layers or 0,
            vector_layer_load_state.total_layers or 0))
    end
end

--------------------------------------------------------------------------------
-- Vector Layer Loading
--------------------------------------------------------------------------------
-- Load a single vector layer by its configuration
-- OPTIMIZATION: Generates multiple LOD (Level of Detail) levels for filled polygon layers
function loadVectorLayer(layer)
    local layer_id = layer.id

    -- Skip if already loaded
    if vector_layer_data[layer_id] and vector_layer_data[layer_id].loaded then
        return
    end

    local path = sasl.getAircraftPath() .. "/" .. layer.file
    local use_lod = shouldUseNativeLayerLod(layer)

    if t154_gis_available and t154_gis_native then
        local native_layer, native_err = t154_gis_native.loadLayer(path, {
            object_name = layer.object_name,
            shared_lines = true,
            use_lod = use_lod,
        })

        if native_layer then
            finishNativeVectorLayerLoad(layer, native_layer)
            return
        end

        failNativeVectorLayerLoad(layer, native_err or t154_gis_native.getLastError())
        return
    end

    failNativeVectorLayerLoad(layer, t154_gis_error or "native GIS bridge unavailable")
    do
        return
    end

    local file = io.open(path, "r")

    if not file then
        sasl.logWarning("FPLN Map: Could not load layer '" .. layer_id .. "' from " .. path)
        return
    end

    local content = file:read("*all")
    file:close()

    local success, data = pcall(function()
        return json.decode(content)
    end)

    if not success or not data then
        sasl.logWarning("FPLN Map: Failed to parse JSON for layer '" .. layer_id .. "'")
        return
    end

    -- Load simplification module for LOD generation
    local simplify_mod = request("gis/simplify.lua")

    -- Determine if we should use LOD for this layer
    -- Only use LOD for filled polygon layers (countries, etc.) to save memory
    -- Define LOD levels with range thresholds and simplification tolerances
    local lod_specs = {
        { min_range_km = 10000, epsilon = 0.5 },  -- Ultra-low: world view (~55km tolerance)
        { min_range_km = 5000,  epsilon = 0.2 },  -- Low: continental (~22km tolerance)
        { min_range_km = 1000,  epsilon = 0.05 }, -- Medium: national (~5.5km tolerance)
        { min_range_km = 500,   epsilon = 0.01 }, -- High: regional (~1.1km tolerance)
        { min_range_km = 0,     epsilon = 0 },    -- Ultra-high: original detail
    }

    -- Initialize layer data with LOD levels array
    vector_layer_data[layer_id] = {
        loaded = true,
        lod_levels = {}
    }

    local start_time = os.clock()

    if use_lod then
        -- Generate multiple LOD levels
        sasl.logInfo("FPLN Map: Generating LOD levels for '" .. layer_id .. "'...")

        for lod_idx, lod_spec in ipairs(lod_specs) do
            local geojson_data = data

            -- Simplify geometry if not highest detail level
            if lod_spec.epsilon > 0 then
                if data.type == "Topology" then
                    -- TopoJSON is already optimized via arc topology, skip simplification
                    geojson_data = data
                elseif data.type == "FeatureCollection" then
                    -- Simplify GeoJSON using Douglas-Peucker
                    geojson_data = simplify_mod.simplifyGeoJSON(data, lod_spec.epsilon)
                end
            end

            -- Parse the (possibly simplified) data
            local parsed
            if geojson_data.type == "Topology" then
                parsed = gis.parseTopoJSON(geojson_data, {
                    shared_lines = true,
                    precision = 1e-7,
                    object_name = layer.object_name,
                })
            elseif geojson_data.type == "FeatureCollection" then
                parsed = parseGeoJSON(geojson_data, {
                    shared_lines = true,
                    precision = 1e-7,
                })
            else
                sasl.logWarning("FPLN Map: Unknown format in LOD generation")
                parsed = { segments = {}, points = {} }
            end

            -- Store this LOD level
            local lod_data = {
                min_range_km = lod_spec.min_range_km,
                segments = parsed.segments,
                points = parsed.points,
            }

            vector_layer_data[layer_id].lod_levels[#vector_layer_data[layer_id].lod_levels + 1] = lod_data

            -- Calculate reduction percentage for logging
            local original_count = 0
            local current_count = #parsed.segments + #parsed.points

            if lod_idx == #lod_specs then
                -- This is the original (highest detail) level
                original_count = current_count
            else
                -- Compare to original level (last in array)
                local original_lod = vector_layer_data[layer_id].lod_levels[#lod_specs]
                if original_lod then
                    original_count = #original_lod.segments + #original_lod.points
                else
                    original_count = current_count
                end
            end

            local reduction_pct = 0
            if original_count > 0 then
                reduction_pct = 100 * (1 - current_count / original_count)
            end

            if ENABLE_PERF_LOGGING then
                sasl.logInfo(string.format("  LOD %dkm+: %d segs, %d pts (%.1f%% reduction)",
                    lod_spec.min_range_km, #parsed.segments, #parsed.points, reduction_pct))
            end
        end

        local elapsed = os.clock() - start_time
        local original_lod = vector_layer_data[layer_id].lod_levels[#vector_layer_data[layer_id].lod_levels]
        sasl.logInfo(string.format("FPLN Map: Loaded '%s' with %d LOD levels in %.2fs (%d segs, %d pts at full detail)",
            layer_id, #vector_layer_data[layer_id].lod_levels, elapsed,
            #original_lod.segments, #original_lod.points))
    else
        -- No LOD for simple layers (coastlines, airports, etc.) - just single level
        local parsed
        if data.type == "Topology" then
            parsed = gis.parseTopoJSON(data, {
                shared_lines = true,
                precision = 1e-7,
                object_name = layer.object_name,
            })
        elseif data.type == "FeatureCollection" then
            parsed = parseGeoJSON(data, {
                shared_lines = true,
                precision = 1e-7,
            })
        else
            sasl.logWarning("FPLN Map: Unknown format for layer '" .. layer_id .. "'")
            parsed = { segments = {}, points = {} }
        end

        -- Store as single LOD level
        vector_layer_data[layer_id].lod_levels = { {
            min_range_km = 0,
            segments = parsed.segments,
            points = parsed.points,
        } }

        sasl.logInfo("FPLN Map: Loaded layer '" .. layer_id .. "' with " ..
            #parsed.segments .. " segments, " .. #parsed.points .. " points")
    end
end
function beginVectorLayerLoads()
    if vector_layer_load_state.initialized then
        return
    end
    vector_layer_load_state.initialized = true

    if not t154_gis_available or not t154_gis_native then
        for _, layer in ipairs(vector_layers) do
            failNativeVectorLayerLoad(layer, t154_gis_error or "native GIS bridge unavailable")
        end
        vector_layer_load_state.complete = true
        vector_layers_initialized = true
        vector_layer_load_state.logged_total = true
        return
    end

    vector_layer_load_state.started_at = os.clock()
    vector_layer_load_state.total_layers = 0
    vector_layer_load_state.loaded_layers = 0
    vector_layer_load_state.logged_total = false

    for _, layer in ipairs(vector_layers) do
        local existing = vector_layer_data[layer.id]
        if not existing or not existing.loaded then
            vector_layer_load_state.queue[#vector_layer_load_state.queue + 1] = layer
            vector_layer_load_state.total_layers = vector_layer_load_state.total_layers + 1
            vector_layer_data[layer.id] = {
                loaded = false,
                loading = false,
                lod_levels = {},
            }
        end
    end

    if vector_layer_load_state.total_layers == 0 then
        vector_layer_load_state.complete = true
        vector_layers_initialized = true
        vector_layer_load_state.logged_total = true
    end
end

function pumpVectorLayerLoads()
    beginVectorLayerLoads()
    if vector_layer_load_state.complete then
        return
    end

    local active_jobs = vector_layer_load_state.active_jobs
    for idx = #active_jobs, 1, -1 do
        local active = active_jobs[idx]
        local native_layer, native_err, done = t154_gis_native.pollLoadLayer(active.job)
        if done then
            finalizeNativeLayerLoad(active, native_layer, native_err)
            table.remove(active_jobs, idx)
        end
    end

    while #active_jobs < MAX_CONCURRENT_VECTOR_LOADS do
        local next_layer = table.remove(vector_layer_load_state.queue, 1)
        if not next_layer then
            break
        end

        local path = sasl.getAircraftPath() .. "/" .. next_layer.file
        local started_at = os.clock()
        local job, start_err = t154_gis_native.startLoadLayer(path, {
            object_name = next_layer.object_name,
            shared_lines = true,
            use_lod = shouldUseNativeLayerLod(next_layer),
        })
        if not job then
            local err_text = start_err or t154_gis_native.getLastError()
            failNativeVectorLayerLoad(next_layer, err_text)
            logNativeLayerLoadDuration(next_layer.id, started_at, false, nil, err_text)
            vector_layer_load_state.loaded_layers = (vector_layer_load_state.loaded_layers or 0) + 1
        else
            vector_layer_data[next_layer.id] = {
                loaded = false,
                loading = true,
                lod_levels = {},
            }
            active_jobs[#active_jobs + 1] = {
                layer = next_layer,
                job = job,
                started_at = started_at,
            }
            sasl.logInfo("FPLN Map: Started native layer load '" .. tostring(next_layer.id) .. "'")
        end
    end

    if #(vector_layer_load_state.queue or {}) == 0 and #active_jobs == 0 then
        vector_layer_load_state.complete = true
        vector_layers_initialized = true
        logNativeLayerLoadTotalIfComplete()
    end
end

function loadVectorLayers()
    pumpVectorLayerLoads()
end

-- Wrapper for segment visibility (extracts bbox from segment)
function isSegmentPotentiallyVisible(segment, center_lat, center_lon, lat_range, lon_range)
    local bbox = segment.bbox
    if not bbox then
        local coords = segment.coords
        if not coords or #coords < 2 then return false end
        bbox = computeBoundingBox(coords)
    end
    return map_funcs.isSegmentPotentiallyVisible(bbox, center_lat, center_lon, lat_range, lon_range)
end

-- Check if a line segment between two coordinates crosses the antimeridian (±180° longitude)
-- Returns: crosses (bool), crossing_lat (number or nil)
function checkAntimeridianCrossing(lon1, lat1, lon2, lat2)
    local lon_diff = lon2 - lon1
    -- If the longitude difference is greater than 180°, the segment crosses the antimeridian
    if math.abs(lon_diff) > 180 then
        -- Interpolate to find the latitude at the crossing point
        -- Normalize longitudes to handle the crossing
        local norm_lon1 = lon1
        local norm_lon2 = lon2
        if lon_diff > 180 then
            -- lon1 is positive (east), lon2 is negative (west) - crossing eastward
            norm_lon2 = lon2 + 360
        else
            -- lon1 is negative (west), lon2 is positive (east) - crossing westward
            norm_lon1 = lon1 + 360
        end
        -- Find where we cross 180° (or -180° which is the same line)
        local target_lon = (lon1 > 0) and 180 or -180
        if lon_diff > 180 then
            target_lon = 180  -- crossing from east to west (positive to wrapped negative)
        else
            target_lon = -180 -- crossing from west to east (negative to wrapped positive)
        end
        -- Linear interpolation factor
        local t = (target_lon - lon1) / (norm_lon2 - norm_lon1)
        if t < 0 then t = (target_lon + 360 - lon1) / (norm_lon2 - norm_lon1) end
        if t > 1 then t = 1 end
        if t < 0 then t = 0 end
        local crossing_lat = lat1 + t * (lat2 - lat1)
        return true, crossing_lat
    end
    return false, nil
end

function normalizeLonDeg(lon)
    while lon > 180 do lon = lon - 360 end
    while lon < -180 do lon = lon + 360 end
    return lon
end

-- Check crossing relative to current map center (Mercator edges at center_lon +/- 180)
-- Returns: crosses (bool), crossing_lat (number or nil), edge_sign (number: +180 or -180)
function checkDatelineCrossingForCenter(lon1, lat1, lon2, lat2, center_lon)
    local lon1r = normalizeLonDeg(lon1 - center_lon)
    local lon2r = normalizeLonDeg(lon2 - center_lon)
    local diff = lon2r - lon1r

    if math.abs(diff) <= 180 then
        return false, nil, nil
    end

    -- Unwrap to compute interpolation across the dateline
    local lon1u = lon1r
    local lon2u = lon2r
    if lon2u - lon1u > 180 then lon2u = lon2u - 360 end
    if lon2u - lon1u < -180 then lon2u = lon2u + 360 end

    local edge_sign = (lon1u > 0) and 180 or -180
    local t = (edge_sign - lon1u) / (lon2u - lon1u)
    if t < 0 then t = 0 end
    if t > 1 then t = 1 end

    local crossing_lat = lat1 + t * (lat2 - lat1)
    return true, crossing_lat, edge_sign
end

-- Build projection cache for a single vector layer
-- Called when view state changes or cache is invalid
function buildVectorLayerCache(layer_id, layer_data, center_lat, center_lon, map_center_x, map_center_y,
                                scale, view_center_lat, view_center_lon, lat_range, lon_range, proj_func)
    if layer_data and layer_data.native then
        -- Native projection caches are produced only by the background worker.
        -- Returning an empty cache keeps direct draws responsive until it publishes.
        return {
            valid = true,
            segments = {},
            polygons = {},
            points = {},
        }
    end

    local cache = {
        valid = true,
        segments = {}, -- Array of flat point arrays for visible line segments
        polygons = {}, -- Array of {outlines = {[polyline], ...}, triangles = {...}}
        points = {},   -- Array of {px, py, properties} for visible points
    }
    --sasl.logDebug("Building vector layer cache")
    -- Project visible segments
    local segments = layer_data.segments or {}
    for seg_idx, segment in ipairs(segments) do
        if isSegmentPotentiallyVisible(segment, view_center_lat, view_center_lon, lat_range, lon_range) then
            local coords = segment.coords
            local n_coords = #coords
            local projected_coords = {} -- Array of {px, py, valid} for each coord

            -- Project all coordinates
            for i, coord in ipairs(coords) do
                local lon, lat = coord[1], coord[2]
                local px, py = proj_func(center_lat, center_lon, lat, lon,
                    map_center_x, map_center_y, scale)
                projected_coords[i] = { px = px, py = py, valid = (px ~= nil and py ~= nil) }
            end

            -- Build outline as multiple polyline segments, handling clipped edges and antimeridian crossings
            local outline_segments = {}
            local current_segment = {}
            local is_polygon = segment.is_polygon
            local antimeridian_edges = { left = {}, right = {} }

            function recordAntimeridianPoint(lon, px, py)
                if lon == 180 then
                    table.insert(antimeridian_edges.right, { x = px, y = py })
                elseif lon == -180 then
                    table.insert(antimeridian_edges.left, { x = px, y = py })
                end
            end

            for i = 1, n_coords do
                local curr = projected_coords[i]
                local prev_i = ((i - 2) % n_coords) + 1
                local prev = projected_coords[prev_i]
                local curr_coord = coords[i]
                local prev_coord = coords[prev_i]

                if curr.valid then
                    -- Check if we're entering from an invalid vertex
                    if not prev.valid and i > 1 then
                        -- Find edge crossing point
                        local edge_px, edge_py = findEdgeCrossing(
                            prev_coord, curr_coord,
                            center_lat, center_lon, map_center_x, map_center_y, scale, proj_func,
                            false -- valid is second (current)
                        )
                        if edge_px and edge_py then
                            -- Start new segment at edge crossing
                            if #current_segment >= 4 then
                                table.insert(outline_segments, current_segment)
                            end
                            current_segment = { edge_px, edge_py }
                        end
                    elseif prev.valid and i > 1 then
                        -- Both points are valid - check for antimeridian crossing (Mercator only)
                        -- For Gnomonic projections (especially polar), this check is skipped because:
                        --   - Longitude differences are meaningless near the poles
                        --   - Segments are already clipped by projection validity (gnomonic ~90° from center)
                        --   - Incorrect splitting causes rendering artifacts in polar regions
                        if map_view.projection == "mercator" then
                            local prev_lon, prev_lat = prev_coord[1], prev_coord[2]
                            local curr_lon, curr_lat = curr_coord[1], curr_coord[2]
                            local crosses, crossing_lat, edge_sign =
                                checkDatelineCrossingForCenter(prev_lon, prev_lat, curr_lon, curr_lat, center_lon)

                            if crosses and crossing_lat then
                                -- Split the segment at the antimeridian
                                local exit_lon = normalizeLonDeg(center_lon + edge_sign)
                                local exit_px, exit_py = proj_func(center_lat, center_lon, crossing_lat, exit_lon,
                                    map_center_x, map_center_y, scale)

                                if exit_px and exit_py then
                                    table.insert(current_segment, exit_px)
                                    table.insert(current_segment, exit_py)
                                    if is_polygon then
                                        recordAntimeridianPoint(exit_lon, exit_px, exit_py)
                                    end
                                end

                                if #current_segment >= 4 then
                                    table.insert(outline_segments, current_segment)
                                end

                                -- Start new segment on the entry side
                                local entry_lon = normalizeLonDeg(center_lon - edge_sign)
                                local entry_px, entry_py = proj_func(center_lat, center_lon, crossing_lat, entry_lon,
                                    map_center_x, map_center_y, scale)

                                if entry_px and entry_py then
                                    current_segment = { entry_px, entry_py }
                                    if is_polygon then
                                        recordAntimeridianPoint(entry_lon, entry_px, entry_py)
                                    end
                                else
                                    current_segment = {}
                                end
                            end
                        end
                    end

                    -- Add current valid point
                    table.insert(current_segment, curr.px)
                    table.insert(current_segment, curr.py)
                else
                    -- Current is invalid
                    if prev.valid then
                        -- Find edge crossing point (exiting valid region)
                        local edge_px, edge_py = findEdgeCrossing(
                            prev_coord, curr_coord,
                            center_lat, center_lon, map_center_x, map_center_y, scale, proj_func,
                            true -- valid is first (prev)
                        )
                        if edge_px and edge_py then
                            table.insert(current_segment, edge_px)
                            table.insert(current_segment, edge_py)
                        end
                        -- End current segment
                        if #current_segment >= 4 then
                            table.insert(outline_segments, current_segment)
                        end
                        current_segment = {}
                    end
                end
            end

            -- Handle closing the polygon (connect last to first)
            if is_polygon and n_coords > 0 then
                local first = projected_coords[1]
                local last = projected_coords[n_coords]
                local first_coord = coords[1]
                local last_coord = coords[n_coords]

                if first.valid and last.valid then
                    -- Both endpoints valid - check for antimeridian crossing (Mercator only)
                    if map_view.projection == "mercator" then
                        local last_lon, last_lat = last_coord[1], last_coord[2]
                        local first_lon, first_lat = first_coord[1], first_coord[2]
                        local crosses, crossing_lat, edge_sign =
                            checkDatelineCrossingForCenter(last_lon, last_lat, first_lon, first_lat, center_lon)

                        if crosses and crossing_lat then
                            -- Split at antimeridian when closing
                            local exit_lon = normalizeLonDeg(center_lon + edge_sign)
                            local exit_px, exit_py = proj_func(center_lat, center_lon, crossing_lat, exit_lon,
                                map_center_x, map_center_y, scale)

                            if exit_px and exit_py then
                                table.insert(current_segment, exit_px)
                                table.insert(current_segment, exit_py)
                                recordAntimeridianPoint(exit_lon, exit_px, exit_py)
                            end

                            if #current_segment >= 4 then
                                table.insert(outline_segments, current_segment)
                            end

                            local entry_lon = normalizeLonDeg(center_lon - edge_sign)
                            local entry_px, entry_py = proj_func(center_lat, center_lon, crossing_lat, entry_lon,
                                map_center_x, map_center_y, scale)

                            if entry_px and entry_py and #outline_segments > 0 then
                                local first_seg = outline_segments[1]
                                table.insert(first_seg, 1, entry_py)
                                table.insert(first_seg, 1, entry_px)
                                recordAntimeridianPoint(entry_lon, entry_px, entry_py)
                            end
                            current_segment = {}
                        else
                            -- No antimeridian crossing, close the loop normally
                            if #current_segment >= 4 then
                                if #outline_segments > 0 then
                                    local first_seg = outline_segments[1]
                                    if first_seg[1] == first.px and first_seg[2] == first.py then
                                        for idx = #current_segment, 1, -2 do
                                            table.insert(first_seg, 1, current_segment[idx])
                                            table.insert(first_seg, 1, current_segment[idx - 1])
                                        end
                                        current_segment = {}
                                    end
                                end
                            end
                        end
                    else
                        -- Gnomonic projection: close the loop normally (no antimeridian split needed)
                        if #current_segment >= 4 then
                            if #outline_segments > 0 then
                                local first_seg = outline_segments[1]
                                if first_seg[1] == first.px and first_seg[2] == first.py then
                                    for idx = #current_segment, 1, -2 do
                                        table.insert(first_seg, 1, current_segment[idx])
                                        table.insert(first_seg, 1, current_segment[idx - 1])
                                    end
                                    current_segment = {}
                                end
                            end
                        end
                    end
                elseif first.valid and not last.valid then
                    -- Find crossing from last to first
                    local edge_px, edge_py = findEdgeCrossing(
                        last_coord, first_coord,
                        center_lat, center_lon, map_center_x, map_center_y, scale, proj_func,
                        false
                    )
                    if edge_px and edge_py and #current_segment == 0 then
                        current_segment = { edge_px, edge_py }
                    end
                elseif not first.valid and last.valid then
                    -- Find crossing from last to first
                    local edge_px, edge_py = findEdgeCrossing(
                        last_coord, first_coord,
                        center_lat, center_lon, map_center_x, map_center_y, scale, proj_func,
                        true
                    )
                    if edge_px and edge_py then
                        table.insert(current_segment, edge_px)
                        table.insert(current_segment, edge_py)
                    end
                end
            end


            -- Add final segment
            if #current_segment >= 4 then
                table.insert(outline_segments, current_segment)
            end

            -- Close polygon at antimeridian edges for Mercator
            if is_polygon and map_view.projection == "mercator" then
                function addEdgeClosures(edge_points)
                    local n = #edge_points
                    if n >= 2 then
                        for i = 1, n - 1, 2 do
                            local p1 = edge_points[i]
                            local p2 = edge_points[i + 1]
                            if p1 and p2 then
                                table.insert(outline_segments, { p1.x, p1.y, p2.x, p2.y })
                            end
                        end
                    end
                end

                addEdgeClosures(antimeridian_edges.left)
                addEdgeClosures(antimeridian_edges.right)
            end

            if segment.is_polygon and segment.triangles and #segment.triangles > 0 then
                -- This is a polygon with triangulation
                local projected_triangles = {}

                for _, tri in ipairs(segment.triangles) do
                    local p1 = projected_coords[tri[1]]
                    local p2 = projected_coords[tri[2]]
                    local p3 = projected_coords[tri[3]]

                    -- Only add triangle if all vertices are valid
                    if p1 and p2 and p3 and p1.valid and p2.valid and p3.valid then
                        local should_skip = false

                        -- Antimeridian crossing check: only needed for Mercator projection
                        --
                        -- For GNOMONIC projections (especially polar):
                        --   - The projection itself handles invalid vertices (returns nil for points beyond ~90° from center)
                        --   - Near the poles, longitude differences are meaningless (all longitudes converge at the pole)
                        --   - A polygon at 85°N with vertices at [0°, 90°, 180°, -90°] might only span a few hundred km
                        --   - Checking raw longitude differences would incorrectly filter these triangles
                        --   - This was causing filled polygons to disappear during zooming in polar regions
                        --
                        -- For MERCATOR projections:
                        --   - Need to check for antimeridian crossings with normalized coordinates
                        --   - Normalization matches the logic used in the projection functions themselves
                        if map_view.projection == "mercator" then
                            local c1 = coords[tri[1]]
                            local c2 = coords[tri[2]]
                            local c3 = coords[tri[3]]

                            -- Helper function: normalize longitude difference (same logic as projection functions)
                            function normLonDiff(lon1, lon2)
                                local lon1r = normalizeLonDeg(lon1 - center_lon)
                                local lon2r = normalizeLonDeg(lon2 - center_lon)
                                local diff = lon2r - lon1r
                                if diff > 180 then diff = diff - 360 end
                                if diff < -180 then diff = diff + 360 end
                                return math.abs(diff)
                            end

                            -- Check if any edge spans > 180° AFTER normalization
                            -- This correctly identifies true antimeridian crossings (e.g., 170° to -170° is ~340° span)
                            -- while avoiding false positives (e.g., 179° to -179° is only ~2° span after normalization)
                            local diff1 = normLonDiff(c1[1], c2[1])
                            local diff2 = normLonDiff(c2[1], c3[1])
                            local diff3 = normLonDiff(c3[1], c1[1])

                            should_skip = diff1 > 180 or diff2 > 180 or diff3 > 180
                        end

                        if not should_skip then
                            table.insert(projected_triangles, {
                                p1.px, p1.py,
                                p2.px, p2.py,
                                p3.px, p3.py
                            })
                        end
                    end
                end

                if #projected_triangles > 0 or #outline_segments > 0 then
                    table.insert(cache.polygons, {
                        outlines = outline_segments,
                        triangles = projected_triangles
                    })
                end
            else
                -- Regular line segment (not a polygon)
                -- Collect segments for batching rather than storing individually
                for _, seg in ipairs(outline_segments) do
                    table.insert(cache.segments, seg)
                end
            end
        end
    end

    -- OPTIMIZATION: Batch all line segments into a single array with NaN separators
    -- This reduces draw calls from N segments to 1 call per layer
    if #cache.segments > 0 then
        local batched = {}
        for _, seg in ipairs(cache.segments) do
            -- Add all points from this segment
            for i = 1, #seg do
                table.insert(batched, seg[i])
            end
            -- Add NaN separator to break the polyline between disconnected segments
            table.insert(batched, 0 / 0) -- NaN x
            table.insert(batched, 0 / 0) -- NaN y
        end
        -- Replace individual segments with single batched array
        cache.segments = { batched }
    end

    -- Project visible points
    local points = layer_data.points or {}
    for _, pt in ipairs(points) do
        if isPointVisible(pt.lat, pt.lon, view_center_lat, view_center_lon, lat_range, lon_range) then
            local px, py = proj_func(center_lat, center_lon, pt.lat, pt.lon,
                map_center_x, map_center_y, scale)

            if px and py then
                table.insert(cache.points, {
                    px = px,
                    py = py,
                    properties = pt.properties
                })
            end
        end
    end

    return cache
end

function buildVectorLayerCacheAsync(job, request)
    local layer_data = job and job.layer_data
    if not layer_data or not layer_data.native or not t154_gis_available or not t154_gis_native or
        not t154_gis_native.startProjectedCacheJob then
        return buildVectorLayerCache(job.cache_key, layer_data,
            request.ctx.center_lat, request.ctx.center_lon, request.ctx.map_center_x, request.ctx.map_center_y,
            request.ctx.scale, request.vector_state.view_center_lat, request.vector_state.view_center_lon,
            request.vector_state.lat_range, request.vector_state.lon_range, request.vector_state.proj_func)
    end

    local generation = request.generation or 0
    local native_job, native_err = t154_gis_native.startProjectedCacheJob(
        layer_data.native_layer,
        layer_data.native_lod_idx or 1,
        buildNativeGISView(request.ctx.center_lat, request.ctx.center_lon, request.ctx.map_center_x,
            request.ctx.map_center_y, request.ctx.scale,
            request.vector_state.view_center_lat, request.vector_state.view_center_lon,
            request.vector_state.lat_range, request.vector_state.lon_range),
        generation
    )

    if native_job then
        request.active_native_jobs = request.active_native_jobs or {}
        request.active_native_jobs[job.cache_key] = native_job

        while true do
            if request.cancelled then
                return {
                    valid = false,
                    segments = {},
                    polygons = {},
                    points = {},
                }
            end

            local _, poll_err, done = t154_gis_native.pollJob(native_job)
            if done then
                request.active_native_jobs[job.cache_key] = nil
                if poll_err then
                    native_err = poll_err
                    break
                end

                local native_cache, finish_err, finished_generation = t154_gis_native.finishProjectedCacheJob(native_job)
                if native_cache and (not finished_generation or finished_generation == generation) then
                    native_cache.valid = true
                    native_cache.segments = native_cache.segments or {}
                    native_cache.polygons = native_cache.polygons or {}
                    native_cache.points = native_cache.points or {}
                    return native_cache
                end
                native_err = finish_err or "stale native projected cache generation"
                break
            end
            coroutine.yield()
        end
    end

    if not native_projection_error_logged[job.cache_key] then
        native_projection_error_logged[job.cache_key] = true
        sasl.logWarning("FPLN Map: native async projection failed for '" .. tostring(job.cache_key) ..
            "'; skipping layer cache to keep the flight loop responsive: " ..
            tostring(native_err or t154_gis_native.getLastError()))
    end

    -- Left invalid so the next worker run retries it instead of keeping an empty layer.
    return {
        valid = false,
        segments = {},
        polygons = {},
        points = {},
    }
end

-- Per-layer fill rasters: { texture, storage, pointer, w, h }. A layer's polygon fill is
-- rasterised natively into a texture storage and drawn as one texture, instead of one
-- sasl.gl.drawTriangle per triangle (50m countries: up to ~75k calls per base bake).
-- Each layer owns its texture, so an upload never rewrites a texture still queued for draw.
local vector_fill_rasters = {}
local vector_fill_raster_unavailable = false

local function getVectorFillRaster(layer_id, w, h)
    local r = vector_fill_rasters[layer_id]
    if r and r.w == w and r.h == h then
        return r
    end
    if r then
        sasl.gl.deleteTextureDataStorage(r.storage)
        sasl.gl.unloadTexture(r.texture)
        vector_fill_rasters[layer_id] = nil
    end
    local texture = sasl.gl.createTexture(w, h)
    local storage = texture and sasl.gl.createTextureDataStorage(w, h)
    local pointer = storage and sasl.gl.getTextureDataPointer(storage)
    if not pointer then
        if storage then sasl.gl.deleteTextureDataStorage(storage) end
        if texture then sasl.gl.unloadTexture(texture) end
        return nil
    end
    r = { texture = texture, storage = storage, pointer = pointer, w = w, h = h }
    vector_fill_rasters[layer_id] = r
    return r
end

-- Draw the cache's polygon fill as one raster texture covering the base render target.
-- Returns false when the raster path is unavailable (old DLL, no texture storage, e.g.
-- offline), and the caller falls back to per-triangle drawing.
local function drawNativeFillRaster(cache, layer, fillColor, offset_x, offset_y)
    if vector_fill_raster_unavailable or not t154_gis_native.hasRasterizeFill
        or not t154_gis_native.hasRasterizeFill() then
        return false
    end
    local w, h = map_rt_state.width, map_rt_state.height
    if not (w and h and w > 0 and h > 0) then
        return false
    end
    local r = getVectorFillRaster(layer.id, w, h)
    if not r then
        vector_fill_raster_unavailable = true
        sasl.logWarning("FPLN Map: texture storage unavailable, vector fills use per-triangle drawing")
        return false
    end
    local count, err = t154_gis_native.rasterizeProjectedCacheFill(cache, offset_x, offset_y, r.pointer, w, h, true,
        fillColor)
    if not count then
        sasl.logWarning("FPLN Map: native fill rasterize failed for '" .. tostring(layer.id) .. "': " .. tostring(err))
        return false
    end
    sasl.gl.setRawTextureData(r.texture, r.storage)
    sasl.gl.drawTexture(r.texture, 0, 0, w, h, { 1, 1, 1, 1 })
    return true
end

function drawNativeProjectedCache(cache, layer, color, fillColor, labelColor, offset_x, offset_y)
    local arrays, err = t154_gis_native.getProjectedCacheArrays(cache)
    if not arrays then
        sasl.logWarning("FPLN Map: native projected cache unavailable: " .. tostring(err))
        return
    end

    if fillColor and arrays.triangles and arrays.triangle_count > 0
        and drawNativeFillRaster(cache, layer, fillColor, offset_x, offset_y) then
        fillColor = nil
    end

    if fillColor and arrays.triangles then
        for idx = 0, arrays.triangle_count - 1 do
            local offset = idx * 6
            sasl.gl.drawTriangle(
                arrays.triangles[offset] + offset_x, arrays.triangles[offset + 1] + offset_y,
                arrays.triangles[offset + 2] + offset_x, arrays.triangles[offset + 3] + offset_y,
                arrays.triangles[offset + 4] + offset_x, arrays.triangles[offset + 5] + offset_y,
                fillColor)
        end
    end

    local function drawSpans(spans, coords, count)
        if not spans or not coords then return end
        for idx = 0, count - 1 do
            local span = spans[idx]
            local points = {}
            for coord_idx = 0, span.count - 1, 2 do
                points[#points + 1] = coords[span.offset + coord_idx] + offset_x
                points[#points + 1] = coords[span.offset + coord_idx + 1] + offset_y
            end
            if #points >= 4 then
                sasl.gl.drawPolyLine(points, color)
            end
        end
    end

    drawSpans(arrays.outlines, arrays.outline_coords, arrays.outline_count)
    drawSpans(arrays.segments, arrays.segment_coords, arrays.segment_count)

    if arrays.points then
        local point_radius = layer.pointRadius or 3
        local label_field = layer.labelField
        local label_size = layer.labelSize or 9
        local label_offset_x = layer.labelOffsetX or 5
        local label_offset_y = layer.labelOffsetY or 0
        for idx = 0, arrays.point_count - 1 do
            local point = arrays.points[idx]
            local px = point.px + offset_x
            local py = point.py + offset_y
            sasl.gl.drawCircle(px, py, point_radius, true, color)
            local label = label_field and t154_gis_native.getProjectedCachePointProperty(cache, idx, label_field) or nil
            if label then
                drawMapText(font, px + label_offset_x, py + label_offset_y, label,
                    label_size, false, false, TEXT_ALIGN_LEFT, labelColor)
            end
        end
    end
end

-- Draw a single vector layer (segments and points)
-- Uses projection cache when view state unchanged
-- offset_x, offset_y: pan offset in pixels to apply at draw time
function drawVectorLayer(layer, center_lat, center_lon, map_center_x, map_center_y, scale, view_center_lat,
                          view_center_lon, lat_range, lon_range, proj_func, cache_valid, offset_x, offset_y, range_km,
                          allow_cache_build)
    local layer_id = layer.id
    local layer_data_full = vector_layer_data[layer_id]
    if not layer_data_full then return end

    offset_x = offset_x or 0
    offset_y = offset_y or 0
    range_km = range_km or 1000 -- Default to medium range if not specified

    -- OPTIMIZATION: Select appropriate LOD level based on current map range
    local layer_data = layer_data_full
    local selected_lod_idx = #(layer_data_full.lod_levels or {}) -- Default to highest detail

    if layer_data_full.lod_levels and #layer_data_full.lod_levels > 1 then
        -- Find the best LOD level for current range (first level where range >= min_range)
        for idx, lod in ipairs(layer_data_full.lod_levels) do
            if range_km >= lod.min_range_km then
                layer_data = lod
                selected_lod_idx = idx
                break
            end
        end

        if ENABLE_PERF_LOGGING then
            local lod_range = layer_data.min_range_km
            local seg_count = layer_data.segment_count or #(layer_data.segments or {})
            local pt_count = layer_data.point_count or #(layer_data.points or {})
            sasl.logInfo(string.format(
                "LOD selection for '%s': range=%.0fkm, using LOD %d (min_range=%dkm, %d segs, %d pts)",
                layer_id, range_km, selected_lod_idx, lod_range, seg_count, pt_count))
        end
    elseif layer_data_full.lod_levels and #layer_data_full.lod_levels == 1 then
        -- Single LOD level (simple layer without LOD)
        layer_data = layer_data_full.lod_levels[1]
    end

    local color, fillColor, labelColor = resolveVectorLayerColors(layer)

    -- Check if we need to rebuild cache for this layer
    -- Cache key now includes selected LOD index
    local cache_key = layer_id .. "_lod" .. selected_lod_idx
    local cache = vector_projection_cache[cache_key]
    if not cache_valid or not cache or not cache.valid then
        -- Native caches come only from the worker; a synchronous build would store an
        -- empty valid cache and hide the layer until the next reprojection.
        if allow_cache_build == false or layer_data.native then
            return
        end
        cache = buildVectorLayerCache(cache_key, layer_data, center_lat, center_lon,
            map_center_x, map_center_y, scale, view_center_lat, view_center_lon,
            lat_range, lon_range, proj_func)
        vector_projection_cache[cache_key] = cache
    end

    if cache.native then
        drawNativeProjectedCache(cache, layer, color, fillColor, labelColor, offset_x, offset_y)
        return
    end

    -- Draw filled polygons first (underneath outlines) with offset
    -- OPTIMIZATION: Batch triangles to reduce draw calls from 40,000+ to ~40
    -- Groups triangles into batches of 1000 before issuing draw calls
    if fillColor then
        local batch_size = 1000 -- triangles per batch
        local batched_triangles = {}
        local triangle_count = 0

        -- Collect all triangles with offsets applied
        for _, poly in ipairs(cache.polygons or {}) do
            for _, tri in ipairs(poly.triangles or {}) do
                -- Add triangle vertices with offset
                batched_triangles[#batched_triangles + 1] = tri[1] + offset_x
                batched_triangles[#batched_triangles + 1] = tri[2] + offset_y
                batched_triangles[#batched_triangles + 1] = tri[3] + offset_x
                batched_triangles[#batched_triangles + 1] = tri[4] + offset_y
                batched_triangles[#batched_triangles + 1] = tri[5] + offset_x
                batched_triangles[#batched_triangles + 1] = tri[6] + offset_y
                triangle_count = triangle_count + 1

                -- Draw batch when full (1000 triangles = 6000 values)
                if #batched_triangles >= batch_size * 6 then
                    for i = 1, #batched_triangles, 6 do
                        sasl.gl.drawTriangle(
                            batched_triangles[i], batched_triangles[i + 1],
                            batched_triangles[i + 2], batched_triangles[i + 3],
                            batched_triangles[i + 4], batched_triangles[i + 5],
                            fillColor
                        )
                    end
                    batched_triangles = {} -- Clear batch
                end
            end
        end

        -- Draw remaining triangles in final batch
        if #batched_triangles > 0 then
            for i = 1, #batched_triangles, 6 do
                sasl.gl.drawTriangle(
                    batched_triangles[i], batched_triangles[i + 1],
                    batched_triangles[i + 2], batched_triangles[i + 3],
                    batched_triangles[i + 4], batched_triangles[i + 5],
                    fillColor
                )
            end
        end

        -- Performance logging (enable with ENABLE_PERF_LOGGING flag)
        if ENABLE_PERF_LOGGING and triangle_count > 0 then
            local batch_count = math.ceil(triangle_count / batch_size)
            local old_draw_calls = triangle_count
            local new_draw_calls = batch_count * batch_size
            local improvement = old_draw_calls / new_draw_calls
            sasl.logInfo(string.format("Triangle batching for '%s': %d triangles, %d batches (~%.1fx fewer calls)",
                layer_id, triangle_count, batch_count, improvement))
        end
    end

    -- Draw polygon outlines (may be multiple segments when clipped by map bounds) with offset
    -- OPTIMIZATION: Batch all polygon outlines into single draw call
    local all_polygon_outlines = {}
    for _, poly in ipairs(cache.polygons or {}) do
        for _, outline in ipairs(poly.outlines or {}) do
            if #outline >= 4 then
                for i = 1, #outline, 2 do
                    table.insert(all_polygon_outlines, outline[i] + offset_x)
                    table.insert(all_polygon_outlines, outline[i + 1] + offset_y)
                end
                -- Add NaN separator between disconnected outlines
                table.insert(all_polygon_outlines, 0 / 0)
                table.insert(all_polygon_outlines, 0 / 0)
            end
        end
    end
    if #all_polygon_outlines >= 4 then
        sasl.gl.drawPolyLine(all_polygon_outlines, color)
    end

    -- Draw line segments from cache (no projection needed) with offset
    -- Segments are already batched in buildVectorLayerCache
    for _, points in ipairs(cache.segments) do
        if #points >= 4 then
            local offset_points = {}
            for i = 1, #points, 2 do
                table.insert(offset_points, points[i] + offset_x)
                table.insert(offset_points, points[i + 1] + offset_y)
            end
            sasl.gl.drawPolyLine(offset_points, color)
        end
    end

    -- Draw points from cache with offset
    if #cache.points > 0 then
        local pointRadius = layer.pointRadius or 3
        local labelField = layer.labelField
        local labelSize = layer.labelSize or 9
        local labelOffsetX = layer.labelOffsetX or 5
        local labelOffsetY = layer.labelOffsetY or 0

        for _, pt in ipairs(cache.points) do
            local px = pt.px + offset_x
            local py = pt.py + offset_y

            -- Draw point marker
            sasl.gl.drawCircle(px, py, pointRadius, true, color)

            -- Draw label if configured
            if labelField and pt.properties and pt.properties[labelField] then
                local label = tostring(pt.properties[labelField])
                drawMapText(font, px + labelOffsetX, py + labelOffsetY, label,
                    labelSize, false, false, TEXT_ALIGN_LEFT, labelColor)
            end
        end
    end
end

-- Draw all enabled vector layers
-- Uses projection caching when view state unchanged
-- range_km: current map range in km (used for scale-based visibility)
-- pan_offset_px_x/y: pan offset in PIXELS to apply at draw time (for optimized panning)
function drawVectorLayers(center_lat, center_lon, map_center_x, map_center_y, scale, approx_deg_range, pan_x_km,
                           pan_y_km, proj_type, map_w, map_h, range_km, pan_offset_px_x, pan_offset_px_y,
                           allow_cache_build)
    -- Convert pan offset from km to degrees (111 km per degree latitude)
    local pan_deg_x = (pan_x_km or 0) / 111
    local pan_deg_y = (pan_y_km or 0) / 111

    -- Extend range to account for panning plus margin for partial visibility
    local view_center_lat, view_center_lon, lat_range, lon_range

    if proj_type ~= "mercator" then
        -- Gnomonic projections: the visible area is a circular cap on the sphere.
        -- Longitude-based culling is incorrect because the viewport is not a lat/lon rectangle.
        -- Use projection center (not panned viewport center) for latitude-based culling only.
        view_center_lat = center_lat
        view_center_lon = center_lon
        lat_range = approx_deg_range * 1.5 + math.abs(pan_deg_y)
        lon_range = 360 -- Disable longitude culling for gnomonic
    else
        -- Mercator: standard rectangular viewport with pan offset
        view_center_lat = center_lat - pan_deg_y
        view_center_lon = center_lon - pan_deg_x
        lat_range = approx_deg_range * 1.5 + math.abs(pan_deg_y)
        lon_range = approx_deg_range * 2.0 + math.abs(pan_deg_x)
    end

    -- Get the projection function for the current projection type
    local proj_func = getProjectionFunc(proj_type)

    -- The cache worker owns view-change detection and the vector projection caches
    -- (it flags them stale on a reprojection and commits cached_view_state when it
    -- finishes). This runs inside the base bake, which starts mid-run before that
    -- commit, so diffing the view here would flag the just-built caches stale and
    -- bake the backdrop without vectors. Draw whatever valid cache exists.
    local cache_valid = true

    -- Pan offset in pixels for draw-time translation
    local offset_x = pan_offset_px_x or 0
    local offset_y = pan_offset_px_y or 0

    -- Draw each enabled layer in order (with scale-based visibility check)
    for _, layer in ipairs(vector_layers) do
        if layer.enabled then
            -- Check scale visibility bounds
            local in_range = true
            if range_km then
                if layer.minRangeKm and range_km < layer.minRangeKm then
                    in_range = false
                end
                if layer.maxRangeKm and range_km > layer.maxRangeKm then
                    in_range = false
                end
            end
            if in_range then
                drawVectorLayer(layer, center_lat, center_lon, map_center_x, map_center_y, scale,
                    view_center_lat, view_center_lon, lat_range, lon_range, proj_func, cache_valid,
                    offset_x, offset_y, range_km, allow_cache_build)
            end
        end
    end
end

-- Toggle a vector layer by ID
function toggleVectorLayer(layer_id)
    for _, layer in ipairs(vector_layers) do
        if layer.id == layer_id then
            layer.enabled = not layer.enabled
            invalidateMapCaches({ "vector:" .. layer_id })
            return layer.enabled
        end
    end
    return nil
end

-- Get a vector layer by ID
function getVectorLayer(layer_id)
    for _, layer in ipairs(vector_layers) do
        if layer.id == layer_id then
            return layer
        end
    end
    return nil
end
