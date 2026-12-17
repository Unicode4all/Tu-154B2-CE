--------------------------------------------------------------------------------
-- Flight Planner Map - cache worker and layer render-target pipeline
-- Part of editor_tab_fpln_map; included into the FPLN map component scope.
--------------------------------------------------------------------------------
-- The compositing layer. Expensive map content is drawn into per-layer offscreen render
-- targets (the layers registered in layers.lua) and blitted every frame; only cheap
-- live overlays are redrawn per frame. A cache rebuild is triggered by markStaticMapDirty
-- and runs on a debounced background coroutine; as each stage completes it bumps that
-- layer's source generation, and scheduleLayerBakes/pumpLayerBake rebake that layer into
-- its own RT (one step per frame) so fast layers appear without waiting for slow ones.
--
-- markStaticMapDirty(reason) : flag caches stale (reason drives zoom/pan debounce).
-- ensureLayerRenderTargets : per-layer render-target lifecycle. scheduleLayerBakes /
-- pumpLayerBake : the async per-layer bake (bodies via bakeMapLayerStep). The base
-- (backdrop) layer body is registered here. drawStaticMapRenderTarget : composite the
-- layer RTs. getCurrentViewState / viewStateChanged
--   [Detailed] / updateCachedViewState : the projection-vs-pan view diff that decides which
--   caches rebuild. isMapBackgroundWorkRunning /
--   isMapInteractionPreviewActive : gate work while the user is actively panning/zooming.
--------------------------------------------------------------------------------

-- File-local render-pipeline state. Must stay local (not a component global): it is
-- assigned nil at runtime, and assigning nil to a SASL component global removes the key,
-- so later reads trigger the component-loader __index error. The per-RT "built-for view"
-- state that used to live here (last_completed_rt_*) is now per layer in map_layers[id].
local pending_rebuild_reason = ""

function getMapViewportRect()
    local pos = get(position)
    return 5, 35, pos[3] - 10, pos[4] - 40, pos[3], pos[4]
end

function resetZoomPreviewState()
    zoom_preview_state.active = false
    zoom_preview_state.source_range_km = nil
    zoom_preview_state.target_range_km = nil
    zoom_preview_state.source_projection_key = nil
    zoom_preview_state.last_input_at = 0
end

function buildStaticMapProjectionKey()
    return table.concat({
        tostring(map_view.projection or ""),
        tostring(map_view.center_mode or ""),
        string.format("%.4f", map_view.polar_rot or 0),
        string.format("%.4f", map_view.eq_rot or 0),
        string.format("%.4f", map_view.persp_lat or 0),
        string.format("%.4f", map_view.persp_lon or 0),
        string.format("%.4f", map_view.persp_alt_km or 0),
        string.format("%.4f", map_view.grid_rot or 0),
    }, ":")
end

function isStaticMapRebuildDebounceElapsed()
    if pending_rebuild_reason == "zoom" then
        return (os.clock() - (zoom_preview_state.last_input_at or 0)) >= ZOOM_REBUILD_DEBOUNCE_SEC
    end

    if pending_rebuild_reason == "pan" then
        return not interaction_preview_state.pan_active and
            (os.clock() - (interaction_preview_state.last_pan_input_at or 0)) >= PAN_REBUILD_DEBOUNCE_SEC
    end

    return true
end

function isMapInteractionPreviewActive()
    return interaction_preview_state.pan_active or
        (pending_rebuild_reason == "zoom" and not isStaticMapRebuildDebounceElapsed())
end

-- True when the pan has moved far enough from the RT's built-for pan that the viewport
-- is approaching the edge of the over-rendered margin. Used to force a recenter rebuild
-- (even mid-drag, past the pan debounce) before the margin runs out and blanks.
function isStaticMapPanNearEdge()
    -- Measured against the backdrop layer (the one the whole view is anchored to).
    local L = getBackdropLayer()
    if not (L and L.baked_range and L.baked_pan_x and L.baked_pan_y) then
        return false
    end
    -- A projection/zoom change is handled by its own rebuild; only pan matters here.
    if L.baked_projkey ~= buildStaticMapProjectionKey() then
        return false
    end
    local mx = map_rt_state.margin_x or 0
    local my = map_rt_state.margin_y or 0
    if mx <= 0 and my <= 0 then
        return false
    end
    local _, _, map_w, map_h = getMapViewportRect()
    local current_scale = math.min(map_w, map_h) / (2 * math.max(MAP_RANGE_KM_MIN, map_view.range_km))
    local dx = math.abs((map_view.pan_x - L.baked_pan_x) * current_scale)
    local dy = math.abs((map_view.pan_y - L.baked_pan_y) * current_scale)
    local edge = 0.8
    return (mx > 0 and dx >= mx * edge) or (my > 0 and dy >= my * edge)
end

function isProjectedCacheInteractionSuppressed()
    return zoom_preview_state.active or
        pending_rebuild_reason == "zoom" or
        isActiveCoroutineThread(static_map_refresh_state.worker)
end

-- Transform a baked static-cache pixel (navaid/airway/route/notam/surface screen
-- caches) to a screen position for hit-testing. The caches are baked on the enlarged
-- canvas whose center (rt/2) maps to the viewport center at draw time, so the baked
-- origin sits margin px left/below the viewport origin; subtract the margin to match.
function getStaticCacheScreenOffsets(scale)
    local map_x, map_y = getMapViewportRect()
    local pan_offset_px_x = (map_view.pan_x or 0) * scale
    local pan_offset_px_y = (map_view.pan_y or 0) * scale
    return map_x - (map_rt_state.margin_x or 0) + pan_offset_px_x,
        map_y - (map_rt_state.margin_y or 0) + pan_offset_px_y
end

function startZoomPreview(previous_range_km)
    -- The visual zoom preview (scaling the last bake while the new one builds) is now
    -- intrinsic to the per-layer blit, which scales each layer by baked_range/map_range_km.
    -- This only tracks the debounce timer + active flag used to gate work during a zoom.
    zoom_preview_state.last_input_at = os.clock()
    zoom_preview_state.target_range_km = map_view.range_km

    local projection_key = buildStaticMapProjectionKey()
    if zoom_preview_state.active then
        return
    end

    local backdrop = getBackdropLayer()
    if backdrop and backdrop.handle and previous_range_km and previous_range_km > 0 and
        backdrop.baked_range and backdrop.baked_projkey == projection_key then
        zoom_preview_state.active = true
        zoom_preview_state.source_range_km = previous_range_km
        zoom_preview_state.source_projection_key = projection_key
    end
end

-- Per-frame profiling (ENABLE_FRAME_PROFILING). profileStart returns a timestamp (or
-- nil when disabled, so profileStop is a no-op); profileStop accumulates the elapsed
-- time under a section name; profileFrameTick counts frames and, once per second, logs
-- the observed fps and average ms/section, then resets the window.
function profileStart()
    if ENABLE_FRAME_PROFILING then
        return os.clock()
    end
    return nil
end

function profileStop(name, t0)
    if not t0 then
        return
    end
    local fp = frame_profile
    local dt = os.clock() - t0
    fp.sections[name] = (fp.sections[name] or 0) + dt
    if dt > (fp.maxes[name] or 0) then
        fp.maxes[name] = dt
    end
end

function profileFrameTick()
    if not ENABLE_FRAME_PROFILING then
        return
    end
    local fp = frame_profile
    local now = os.clock()
    if fp.window_start == 0 then
        fp.window_start = now
        fp.frames = 0
        return
    end
    fp.frames = fp.frames + 1
    local elapsed = now - fp.window_start
    if elapsed < 1.0 then
        return
    end

    local parts = {}
    local frames = math.max(1, fp.frames)
    for name, sec in pairs(fp.sections) do
        parts[#parts + 1] = string.format("%s=%.2f/%.1fms", name,
            (sec / frames) * 1000, (fp.maxes[name] or 0) * 1000)
    end
    table.sort(parts)
    sasl.logInfo(string.format("FPLN Map frame: fps=%.1f frames=%d (section=avg/max) %s",
        fp.frames / elapsed, fp.frames, table.concat(parts, " ")))

    fp.window_start = now
    fp.frames = 0
    for k in pairs(fp.sections) do
        fp.sections[k] = nil
    end
    for k in pairs(fp.maxes) do
        fp.maxes[k] = nil
    end
end

function logStaticMapRefreshPerf(request)
    if not ENABLE_PERF_LOGGING or not request or not request.perf then
        return
    end

    local parts = {}
    for _, stage in ipairs(request.perf.stages or {}) do
        local suffix = stage.meta and ("[" .. stage.meta .. "]") or ""
        parts[#parts + 1] = string.format("%s=%.3fs%s", stage.name, stage.elapsed, suffix)
    end

    local total_elapsed = (request.perf.completed_at or os.clock()) - (request.perf.started_at or os.clock())
    sasl.logInfo(string.format(
        "FPLN Map: static rebuild total=%.3fs reason=%s range=%.1fkm %s",
        total_elapsed,
        tostring(request.reason or "general"),
        tonumber(request.range_km) or -1,
        table.concat(parts, ", ")))
end

function beginPerfStage(request)
    if not ENABLE_PERF_LOGGING then
        return nil
    end
    return os.clock()
end

function endPerfStage(request, name, started_at, meta)
    if not ENABLE_PERF_LOGGING or not request or not request.perf or not started_at then
        return
    end

    request.perf.stages[#request.perf.stages + 1] = {
        name = name,
        elapsed = os.clock() - started_at,
        meta = meta,
    }
end

function abandonStaticMapNativeJobs(request)
    if not request or not request.active_native_jobs then
        return
    end

    request.cancelled = true
    for _, job in pairs(request.active_native_jobs) do
        if job and job.job_handle then
            abandoned_native_projected_cache_jobs[#abandoned_native_projected_cache_jobs + 1] = job
        end
    end
    request.active_native_jobs = {}
end

function pumpAbandonedNativeProjectedCacheJobs()
    if not t154_gis_native or not t154_gis_native.pollJob then
        abandoned_native_projected_cache_jobs = {}
        return
    end

    for idx = #abandoned_native_projected_cache_jobs, 1, -1 do
        local job = abandoned_native_projected_cache_jobs[idx]
        local _, _, done = t154_gis_native.pollJob(job)
        if done then
            if t154_gis_native.finishProjectedCacheJob then
                t154_gis_native.finishProjectedCacheJob(job)
            elseif t154_gis_native.freeProjectedCacheJob then
                t154_gis_native.freeProjectedCacheJob(job)
            end
            table.remove(abandoned_native_projected_cache_jobs, idx)
        end
    end
end

-- Signal that a layer's source cache(s) finished (re)building; scheduleLayerBakes will
-- rebake that layer on a following frame. Called from the worker as each stage completes.
-- range_km/projkey: the view those caches were built for. Callers outside the worker
-- (airport surface, hyperbolic toggles) omit them: the layer keeps the view of its last
-- worker bump (its other caches are still at that view), or takes the current view on the
-- very first bump.
function bumpLayerGen(id, range_km, projkey)
    layer_source_gen[id] = (layer_source_gen[id] or 0) + 1
    if range_km and projkey then
        layer_source_view[id] = { range_km = range_km, projkey = projkey }
    elseif not layer_source_view[id] then
        layer_source_view[id] = { range_km = map_view.range_km, projkey = buildStaticMapProjectionKey() }
    end
end

-- True when a layer's source caches match the current view and no in-flight worker run for
-- another view may be rewriting them in place. Only then is a (re)bake at the current
-- range/projection consistent with the cached screen coordinates.
local function isLayerSourceCurrent(id, projkey)
    local sv = layer_source_view[id]
    if not (sv and sv.range_km == map_view.range_km and sv.projkey == projkey) then
        return false
    end
    local request = static_map_refresh_state.request
    if request and static_map_refresh_state.worker and
        (request.range_km ~= sv.range_km or request.projkey ~= sv.projkey) then
        return false
    end
    return true
end

-- Drop any in-flight per-layer bakes (their frozen ctx/caches are about to change).
function cancelLayerBakes()
    for _, id in ipairs(map_layer_order) do
        local L = map_layers[id]
        L.bake_active = false
        L.bake_ctx = false
        L.bake_state = false
    end
end

function markStaticMapDirty(reason)
    reason = reason or pending_rebuild_reason or "general"
    map_rt_state.dirty = true

    -- Pan is applied at blit time and the screen caches are pan-independent, so a pan
    -- must NOT abandon an in-progress build: that would prevent the mid-drag recenter
    -- and needlessly restart work on every drag frame. Just flag dirty. Keep any
    -- pending hard reason (so its debounce still applies); otherwise record "pan".
    if reason == "pan" then
        if not pending_rebuild_reason or pending_rebuild_reason == "" or pending_rebuild_reason == "pan" then
            pending_rebuild_reason = "pan"
        end
        return
    end

    pending_rebuild_reason = reason
    static_map_refresh_state.generation = static_map_refresh_state.generation + 1
    abandonStaticMapNativeJobs(static_map_refresh_state.request)
    static_map_refresh_state.worker = nil
    static_map_refresh_state.request = nil
    static_map_refresh_state.ready = false
    static_map_refresh_state.progressed = false
    -- A projection/zoom/resize change makes in-flight bakes stale (they draw from caches
    -- about to be rebuilt); drop them. Fresh bakes start once the worker bumps the layer
    -- source generations again on completion.
    cancelLayerBakes()
end

-- Resolve the enlarged static-map canvas for a given viewport size.
-- The static content is rendered onto (viewport + 2*margin) per side so panning
-- within the margin needs no rebuild. Scale stays pinned to the viewport (see
-- buildMapRenderContext scale basis); only the canvas extent and map_center grow.
-- Returns: margin_x, margin_y, rt_w, rt_h, view_w, view_h, frac (all deterministic
-- from the viewport size + the persisted margin fraction, so the request/build path
-- and the render/blit path derive identical values within a frame).
function getStaticCanvasParams(view_w, view_h)
    view_w = math.max(1, math.floor((view_w or 0) + 0.5))
    view_h = math.max(1, math.floor((view_h or 0) + 0.5))
    local frac = getMapRtMarginFrac()
    local mx = math.floor(view_w * frac + 0.5)
    local my = math.floor(view_h * frac + 0.5)
    return mx, my, view_w + 2 * mx, view_h + 2 * my, view_w, view_h, frac
end

-- (Re)create every layer's double-buffered RT when the viewport size or margin fraction
-- changes. All layers share one size (map_rt_state). Cheap no-op when unchanged.
function ensureLayerRenderTargets(view_w, view_h)
    local mx, my, rt_w, rt_h, vw, vh, frac = getStaticCanvasParams(view_w, view_h)

    local backdrop = getBackdropLayer()
    if backdrop and backdrop.handle and map_rt_state.view_w == vw and map_rt_state.view_h == vh and
        map_rt_state.margin_frac == frac then
        return
    end

    cancelLayerBakes()
    for _, id in ipairs(map_layer_order) do
        local L = map_layers[id]
        if L.handle then
            sasl.gl.destroyRenderTarget(L.handle)
            L.handle = nil
        end
        if L.build_handle then
            sasl.gl.destroyRenderTarget(L.build_handle)
            L.build_handle = nil
        end
        L.handle = sasl.gl.createRenderTarget(rt_w, rt_h)
        L.build_handle = sasl.gl.createRenderTarget(rt_w, rt_h)
        L.baked_range = false
        L.baked_projkey = false
        L.baked_pan_x = false
        L.baked_pan_y = false
        -- Mark as current so no stale bake fires; the resize-triggered worker will bump the
        -- generations again and drive fresh bakes at the new size.
        L.baked_source_gen = layer_source_gen[id]
    end

    map_rt_state.width = rt_w
    map_rt_state.height = rt_h
    map_rt_state.view_w = vw
    map_rt_state.view_h = vh
    map_rt_state.margin_x = mx
    map_rt_state.margin_y = my
    map_rt_state.margin_frac = frac
    resetZoomPreviewState()
    markStaticMapDirty("resize")
end

function isActiveCoroutineThread(worker)
    if type(worker) ~= "thread" then
        return false
    end

    local ok, status = pcall(coroutine.status, worker)
    return ok and status ~= "dead"
end

function hasPendingVectorLayerLoads()
    if #(vector_layer_load_state.active_jobs or {}) > 0 then
        return true
    end

    if not vector_layer_load_state.complete and #(vector_layer_load_state.queue or {}) > 0 then
        return true
    end

    return false
end

function hasPendingAirportGeometryJobs()
    if not airport_geometry or type(airport_geometry.hasPendingJobs) ~= "function" then
        return false
    end

    local ok, pending = pcall(airport_geometry.hasPendingJobs)
    return ok and pending == true
end

function isMapBackgroundWorkRunning()
    return hasPendingVectorLayerLoads() or
        isActiveCoroutineThread(static_map_refresh_state.worker) or
        isActiveCoroutineThread(airport_surface_query_state.worker) or
        isActiveCoroutineThread(airport_surface_rebuild_state.worker) or
        hasPendingAirportGeometryJobs()
end

-- Build current view state table for comparison (excludes pan offset for projection caching)
-- map_center_x/y should be the pure screen center WITHOUT pan offset applied
function getCurrentViewState(center_lat, center_lon, map_center_x, map_center_y, scale, map_w, map_h)
    local state = map_funcs.buildViewState(map_view.projection, map_view.center_mode, map_view.range_km,
        center_lat, center_lon, 0, 0, -- Pan offset excluded from projection state
        map_center_x, map_center_y, scale, map_w, map_h, map_view.grid_rot)
    -- Add rotation to view state for cache invalidation
    state.polar_rotation = map_view.polar_rot
    state.equatorial_rotation = map_view.eq_rot
    state.perspective_center_lat = map_view.persp_lat
    state.perspective_center_lon = map_view.persp_lon
    state.perspective_altitude_km = map_view.persp_alt_km
    return state
end

-- Check if view state has changed from cached state (projection-affecting changes only)
function viewStateChanged(new_state)
    return map_funcs.viewStateChanged(new_state, cached_view_state)
end

-- Check if view state has changed with detailed breakdown
-- Returns: projection_changed, pan_changed
function viewStateChangedDetailed(new_state, current_pan_x, current_pan_y)
    local projection_changed = map_funcs.viewStateChanged(new_state, cached_view_state)
    local pan_changed = (current_pan_x ~= cached_pan_offset_x) or (current_pan_y ~= cached_pan_offset_y)
    return projection_changed, pan_changed
end

-- Update cached view state
function updateCachedViewState(new_state, current_pan_x, current_pan_y)
    cached_view_state = new_state
    cached_pan_offset_x = current_pan_x or 0
    cached_pan_offset_y = current_pan_y or 0
end

-- Optional scale_w/scale_h: when the content is rendered onto an enlarged canvas
-- (viewport + margin) the map_center/extent come from the passed rect (w, h) while
-- the scale must stay pinned to the *viewport* size. Pass the viewport w/h as
-- scale_w/scale_h in that case; omit them for plain viewport rendering.
function buildMapRenderContext(x, y, w, h, ac_lat, ac_lon, scale_w, scale_h)
    local center_lat, center_lon
    local is_polar = (map_view.center_mode == "polar")

    if map_view.projection == "mercator" then
        center_lat = 0
        center_lon = map_view.eq_rot
    elseif map_view.projection == "perspective" then
        center_lat = map_view.persp_lat
        center_lon = map_view.persp_lon
    elseif is_polar then
        center_lat = 90
        center_lon = map_view.polar_rot
    elseif map_view.center_mode == "equatorial" then
        center_lat = 0
        center_lon = map_view.eq_rot
    else
        center_lat = ac_lat
        center_lon = ac_lon
    end

    local scale = math.min(scale_w or w, scale_h or h) / (2 * map_view.range_km)
    local map_center_x = x + w / 2
    local map_center_y = y + h / 2
    local pan_offset_px_x = map_view.pan_x * scale
    local pan_offset_px_y = map_view.pan_y * scale

    return {
        x = x,
        y = y,
        w = w,
        h = h,
        center_lat = center_lat,
        center_lon = center_lon,
        is_polar = is_polar,
        scale = scale,
        map_center_x = map_center_x,
        map_center_y = map_center_y,
        pan_offset_px_x = pan_offset_px_x,
        pan_offset_px_y = pan_offset_px_y,
        eff_center_x = map_center_x + pan_offset_px_x,
        eff_center_y = map_center_y + pan_offset_px_y,
        approx_deg_range = map_view.range_km / 111,
    }
end

function updateLiveAircraftProjection(x, y, w, h, ac_lat, ac_lon, ac_hdg)
    local ctx = buildMapRenderContext(x, y, w, h, ac_lat, ac_lon)
    updateAircraftCache(ac_lat, ac_lon, ac_hdg, ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y,
        ctx.scale)
end

function buildWaypointsKey(waypoints)
    if not waypoints or #waypoints == 0 then
        return ""
    end

    local parts = {}
    for i, wp in ipairs(waypoints) do
        parts[#parts + 1] = string.format("%d:%s:%s:%s",
            i,
            tostring(wp.name or ""),
            tostring(wp.lat or 0),
            tostring(wp.lon or 0))
    end
    return table.concat(parts, "|")
end

function buildVectorProjectionState(center_lat, center_lon, map_center_x, map_center_y, scale, approx_deg_range,
                                     pan_x_km, pan_y_km, proj_type)
    local pan_deg_x = (pan_x_km or 0) / 111
    local pan_deg_y = (pan_y_km or 0) / 111
    local view_center_lat, view_center_lon, lat_range, lon_range

    if proj_type ~= "mercator" then
        view_center_lat = center_lat
        view_center_lon = center_lon
        lat_range = approx_deg_range * 1.5 + math.abs(pan_deg_y)
        lon_range = 360
    else
        view_center_lat = center_lat - pan_deg_y
        view_center_lon = center_lon - pan_deg_x
        lat_range = approx_deg_range * 1.5 + math.abs(pan_deg_y)
        lon_range = approx_deg_range * 2.0 + math.abs(pan_deg_x)
    end

    return {
        view_center_lat = view_center_lat,
        view_center_lon = view_center_lon,
        lat_range = lat_range,
        lon_range = lon_range,
        proj_func = getProjectionFunc(proj_type),
    }
end

function buildVectorRefreshJobs(request)
    local jobs = {}
    for _, layer in ipairs(vector_layers) do
        if layer.enabled then
            local in_range = true
            if layer.minRangeKm and request.range_km < layer.minRangeKm then
                in_range = false
            end
            if layer.maxRangeKm and request.range_km > layer.maxRangeKm then
                in_range = false
            end

            if in_range then
                local layer_data_full = vector_layer_data[layer.id]
                if layer_data_full then
                    local layer_data = layer_data_full
                    local selected_lod_idx = #(layer_data_full.lod_levels or {})

                    if layer_data_full.lod_levels and #layer_data_full.lod_levels > 1 then
                        for idx, lod in ipairs(layer_data_full.lod_levels) do
                            if request.range_km >= lod.min_range_km then
                                layer_data = lod
                                selected_lod_idx = idx
                                break
                            end
                        end
                    elseif layer_data_full.lod_levels and #layer_data_full.lod_levels == 1 then
                        layer_data = layer_data_full.lod_levels[1]
                    end

                    local cache_key = layer.id .. "_lod" .. selected_lod_idx
                    local cache = vector_projection_cache[cache_key]
                    if request.projection_changed or not cache or not cache.valid then
                        jobs[#jobs + 1] = {
                            cache_key = cache_key,
                            layer_data = layer_data,
                        }
                    end
                end
            end
        end
    end

    return jobs
end

function computeStaticMapRefreshRequest(x, y, w, h, waypoints, ac_lat, ac_lon, ac_hdg)
    -- Toggling the grid flags grid_cache stale (ui.lua), so re-enabling it after a view
    -- change rebuilds it here.
    local grid_enabled = toolbar_state.toggles.grid_toggle == true

    if map_view.projection == "grid" then
        map_view.grid_rot = computeGridRotationDeg()
    else
        map_view.grid_rot = 0
    end

    -- Build/render the static content on an enlarged canvas (viewport + margin) so
    -- panning within the margin needs no rebuild. Scale stays pinned to the viewport.
    -- Reassigning x,y,w,h to the enlarged rect propagates to screen_center, the view
    -- state, the grid label-cull bounds (request.x/y/w/h), and map_center = rt/2.
    local view_w, view_h = w, h
    local _, _, rt_w, rt_h = getStaticCanvasParams(view_w, view_h)
    x, y, w, h = 0, 0, rt_w, rt_h
    local ctx = buildMapRenderContext(x, y, w, h, ac_lat, ac_lon, view_w, view_h)
    local new_view_state = getCurrentViewState(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y,
        ctx.scale, w, h)
    local projection_changed, pan_changed = viewStateChangedDetailed(new_view_state, map_view.pan_x, map_view.pan_y)
    local waypoints_key = buildWaypointsKey(waypoints)
    local nvu_legs = nvu_navplan and nvu_navplan.Legs or nil
    local nvu_key = buildNVURouteKey(nvu_legs, nvu_navplan and nvu_navplan.init_pos or nil)
    local waypoints_changed = waypoints_key ~= route_cache_waypoints_key
    local nvu_changed = nvu_key ~= nvu_route_cache_key

    local pan_offset_px_x = map_view.pan_x * ctx.scale
    local pan_offset_px_y = map_view.pan_y * ctx.scale
    local eff_center_x = ctx.map_center_x + pan_offset_px_x
    local eff_center_y = ctx.map_center_y + pan_offset_px_y
    local reverse_proj = getReverseProjectionFunc(map_view.projection)
    local screen_center_x = x + w / 2
    local screen_center_y = y + h / 2
    local view_center_lat, view_center_lon = reverse_proj(ctx.center_lat, ctx.center_lon,
        screen_center_x, screen_center_y, eff_center_x, eff_center_y, ctx.scale)

    if not view_center_lat or not view_center_lon then
        local pan_deg_x = (map_view.pan_x or 0) / 111
        local pan_deg_y = (map_view.pan_y or 0) / 111
        view_center_lat = ctx.center_lat - pan_deg_y
        view_center_lon = ctx.center_lon - pan_deg_x
    end

    local navaid_query_needed = not navaid_cache.valid or
        hasMapRangeChanged(navaid_cache.last_range, map_view.range_km) or
        hasMapCenterChanged(navaid_cache.last_center_lat, navaid_cache.last_center_lon, view_center_lat, view_center_lon,
            map_view.range_km)

    local navaid_screen_needed = projection_changed or not navaid_screen_cache.valid or
        navaid_screen_cache.version ~= visibleNavaids_version

    local airway_screen_needed = projection_changed or
        not airway_screen_cache.valid or
        airway_screen_cache.version ~= visibleNavaids_version or
        hasMapRangeChanged(airway_cache.last_range, map_view.range_km) or
        hasMapCenterChanged(airway_cache.last_center_lat, airway_cache.last_center_lon, view_center_lat, view_center_lon,
            map_view.range_km)

    local fra_screen_needed = projection_changed or
        not fra_screen_cache.valid or
        hasMapRangeChanged(fra_screen_cache.last_range, map_view.range_km) or
        hasMapCenterChanged(fra_screen_cache.last_center_lat, fra_screen_cache.last_center_lon, view_center_lat,
            view_center_lon, map_view.range_km)

    local vector_state = buildVectorProjectionState(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y,
        ctx.scale, ctx.approx_deg_range, map_view.pan_x, map_view.pan_y, map_view.projection)
    local airport_surface_context = buildAirportSurfaceQueryContext(view_center_lat, view_center_lon, map_view.range_km, ctx,
        reverse_proj, map_view.projection)
    scheduleAirportSurfaceQuery(airport_surface_context)
    ensureAirportSurfaceRebuildScheduled(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y, ctx.scale,
        map_view.projection)

    local request = {
        generation = static_map_refresh_state.generation,
        x = x,
        y = y,
        w = w,
        h = h,
        ac_lat = ac_lat,
        ac_lon = ac_lon,
        ac_hdg = ac_hdg,
        ctx = ctx,
        new_view_state = new_view_state,
        projection_changed = projection_changed,
        pan_changed = pan_changed,
        pan_x = map_view.pan_x,
        pan_y = map_view.pan_y,
        grid_enabled = grid_enabled,
        waypoints = waypoints,
        waypoints_key = waypoints_key,
        waypoints_changed = waypoints_changed,
        nvu_legs = nvu_legs,
        nvu_key = nvu_key,
        nvu_changed = nvu_changed,
        range_km = map_view.range_km,
        projkey = buildStaticMapProjectionKey(), -- after grid_rot above
        view_center_lat = view_center_lat,
        view_center_lon = view_center_lon,
        navaid_query_needed = navaid_query_needed,
        navaid_screen_needed = navaid_screen_needed,
        navaid_layout_uncovered = not navaidLayoutCovers(pan_offset_px_x, pan_offset_px_y, w, h),
        airway_screen_needed = airway_screen_needed,
        fra_screen_needed = fra_screen_needed,
        notam_view_key = buildNotamViewKey(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y, ctx.scale),
        vector_state = vector_state,
        active_native_jobs = {},
        reason = pending_rebuild_reason or "general",
        -- Layers asked to rebake by invalidateMapCaches (e.g. a toggle that turned content
        -- off and so rebuilds no cache); bumped by this run even if nothing rebuilds.
        rebake_layers = snapshotLayerRebakeRequests(),
        bumped_layers = {},
    }

    if ENABLE_PERF_LOGGING then
        request.perf = {
            started_at = os.clock(),
            stages = {},
        }
    end

    request.vector_jobs = buildVectorRefreshJobs(request)
    request.needs_grid = grid_enabled and (projection_changed or not grid_cache.valid)
    request.needs_route = projection_changed or waypoints_changed
    request.needs_nvu = projection_changed or nvu_changed

    local notam_layer = getNotamLayer("simbrief_notams")
    request.needs_notam = notam_layer and notam_layer.enabled and
        (not notam_screen_cache.valid or
            notam_screen_cache.payload_key ~= tostring(getSimBriefPayload()) or
            notam_screen_cache.view_key ~= request.notam_view_key)

    -- The base layer bundles grid + vectors + NOTAMs (airport surface has its own async
    -- rebuild path that bumps base separately). It should rebake only when one of those
    -- actually changed, not on every worker run (e.g. a pure navaid re-query).
    request.base_changed = request.projection_changed or request.needs_grid or
        (#request.vector_jobs > 0) or (request.needs_notam and true or false)

    return request
end

-- Bump a layer's source generation once per worker run (stage completion, rebake request).
local function bumpRequestLayer(request, id)
    if not request.bumped_layers[id] then
        request.bumped_layers[id] = true
        bumpLayerGen(id, request.range_km, request.projkey)
    end
end

function runStaticMapRefreshWorker(request)
    -- The new view state is committed only when the run completes (end of this function):
    -- a run abandoned by markStaticMapDirty must leave projection_changed set for the next
    -- one, or stages it never reached (labels, bumps) would be skipped at the new view.
    if request.projection_changed then
        flagMapCachesStale(MAP_CACHE_GROUPS.reprojection)
    end

    if request.needs_route then
        local perf_started_at = beginPerfStage(request)
        updateRouteCache(request.waypoints, request.ctx.center_lat, request.ctx.center_lon,
            request.ctx.map_center_x, request.ctx.map_center_y, request.ctx.scale)
        endPerfStage(request, "route", perf_started_at)
        route_cache_waypoints_key = request.waypoints_key
        coroutine.yield()
    end

    if request.needs_nvu then
        local perf_started_at = beginPerfStage(request)
        updateNVURouteCache(request.nvu_legs, request.ctx.center_lat, request.ctx.center_lon,
            request.ctx.map_center_x, request.ctx.map_center_y, request.ctx.scale, request.ac_lat, request.ac_lon)
        endPerfStage(request, "nvu", perf_started_at)
        nvu_route_cache_key = request.nvu_key
        coroutine.yield()
    end

    -- Routes layer caches are done: let it bake now (early), independent of navaids.
    if request.needs_route or request.needs_nvu or request.rebake_layers.routes then
        bumpRequestLayer(request, "routes")
    end

    if request.needs_grid then
        local perf_started_at = beginPerfStage(request)
        local approx_deg_range, grid_range_mult, grid_spacing_deg = computeGridParams()
        updateGridCache(request.ctx.center_lat, request.ctx.center_lon, request.ctx.map_center_x,
            request.ctx.map_center_y,
            request.ctx.scale, approx_deg_range, grid_range_mult, grid_spacing_deg, request.x, request.y, request.w,
            request.h)
        endPerfStage(request, "grid", perf_started_at)
        coroutine.yield()
    end

    if request.navaid_query_needed then
        local perf_started_at = beginPerfStage(request)
        if request.range_km <= MAP_RANGE_KM_MAX then
            -- A changed visible set needs the navaid screen cache (and the airway VOR
            -- nodes, which follow visibleNavaids_version) rebuilt in this same run.
            if requestNavaidUpdate(request.view_center_lat, request.view_center_lon, request.range_km) then
                request.navaid_screen_needed = true
                request.airway_screen_needed = true
            end
            navaid_cache.navaids = currentNavaids
            navaid_cache.rsbn = currentRSBN
        else
            navaid_cache.navaids = {}
            navaid_cache.rsbn = {}
        end
        navaid_cache.vlf_alpha, navaid_cache.vlf_omega = queryVLFStations()
        navaid_cache.valid = true
        navaid_cache.last_range = request.range_km
        navaid_cache.last_center_lat = request.view_center_lat
        navaid_cache.last_center_lon = request.view_center_lon
        endPerfStage(request, "navaid_query", perf_started_at)
        coroutine.yield()
    end

    if request.needs_notam then
        local perf_started_at = beginPerfStage(request)
        ensureNotamScreenCache(request.ctx.center_lat, request.ctx.center_lon, request.ctx.map_center_x,
            request.ctx.map_center_y, request.ctx.scale)
        endPerfStage(request, "notam", perf_started_at)
        coroutine.yield()
    end

    for _, job in ipairs(request.vector_jobs) do
        local perf_started_at = beginPerfStage(request)
        vector_projection_cache[job.cache_key] = buildVectorLayerCacheAsync(job, request)
        endPerfStage(request, "vector", perf_started_at, job.cache_key)
        coroutine.yield()
    end

    -- Base layer caches (grid + vectors + NOTAMs) are done: bake the backdrop now, before
    -- the heavy navaid stage below, so it appears while navaids are still building.
    if request.base_changed or request.rebake_layers.base then
        bumpRequestLayer(request, "base")
    end
    if request.projection_changed then
        bumpRequestLayer(request, "hyperbolics")
    end

    if request.navaid_screen_needed then
        local perf_started_at = beginPerfStage(request)
        buildNavaidScreenCacheProgressive(request.ctx.center_lat, request.ctx.center_lon, request.ctx.map_center_x,
            request.ctx.map_center_y, request.ctx.scale, request.range_km, map_view.projection)
        navaid_screen_cache.version = visibleNavaids_version
        endPerfStage(request, "navaid_screen", perf_started_at)
        coroutine.yield()
    end

    -- Label layout depends on the navaid screen cache and on the route waypoints (their
    -- labels are reserved space), so rebuild it when either changed. The sequence check
    -- catches a screen cache rebuilt by a run abandoned before this stage. The layout is
    -- culled to the canvas plus one over-render margin per side, so a pan-drift rebake
    -- (scheduleLayerBakes, at 0.8 margin) still finds every symbol; a longer pan makes
    -- the next run re-lay out (navaid_layout_uncovered).
    if request.navaid_screen_needed or request.needs_route or request.navaid_layout_uncovered or
        navaid_label_layout.source_seq ~= navaid_screen_cache.build_seq then
        local perf_started_at = beginPerfStage(request)
        rebuildNavaidLabelLayout(request.range_km, navaidCanvasRect(request.ctx.pan_offset_px_x,
            request.ctx.pan_offset_px_y, request.w, request.h, map_rt_state.margin_x or 0, map_rt_state.margin_y or 0))
        endPerfStage(request, "navaid_labels", perf_started_at)
        bumpRequestLayer(request, "navaids")
        coroutine.yield()
    end

    if request.airway_screen_needed then
        local perf_started_at = beginPerfStage(request)
        buildAirwayScreenCacheProgressive(request.ctx.center_lat, request.ctx.center_lon, request.ctx.map_center_x,
            request.ctx.map_center_y, request.ctx.scale, request.range_km, map_view.projection)
        airway_screen_cache.version = visibleNavaids_version
        airway_cache.last_range = request.range_km
        airway_cache.last_center_lat = request.view_center_lat
        airway_cache.last_center_lon = request.view_center_lon
        endPerfStage(request, "airway_screen", perf_started_at)
        bumpRequestLayer(request, "airways")
        coroutine.yield()
    end

    if request.fra_screen_needed then
        local perf_started_at = beginPerfStage(request)
        buildFraScreenCacheProgressive(request.ctx.center_lat, request.ctx.center_lon, request.ctx.map_center_x,
            request.ctx.map_center_y, request.ctx.scale, request.range_km, map_view.projection)
        fra_screen_cache.last_range = request.range_km
        fra_screen_cache.last_center_lat = request.view_center_lat
        fra_screen_cache.last_center_lon = request.view_center_lon
        endPerfStage(request, "fra_screen", perf_started_at)
        bumpRequestLayer(request, "fra")
        coroutine.yield()
    end

    -- Remaining rebake requests (layers whose content changed without a cache rebuild).
    for id in pairs(request.rebake_layers) do
        bumpRequestLayer(request, id)
    end

    if request.projection_changed then
        updateCachedViewState(request.new_view_state, request.pan_x, request.pan_y)
    end

    -- Aircraft is drawn live (not via the RT) and is rebaked in viewport-screen
    -- coordinates every frame by updateLiveAircraftProjection, so it must NOT be baked
    -- here in the enlarged RT-center space (that would jump the marker by the margin
    -- for one frame on each rebuild completion).

    if request.perf then
        request.perf.completed_at = os.clock()
    end
end

-- Housekeeping when the cache-build worker finishes (called from update()). Clears the
-- dirty flag and pending reason (a render.lua file-local, so it must be cleared here) and
-- logs the rebuild perf. Per-layer bakes are then driven by the bumped source generations.
function finalizeStaticMapWorker()
    map_rt_state.dirty = false
    static_map_refresh_state.ready = false
    static_map_refresh_state.progressed = false
    local request = static_map_refresh_state.request
    if request then
        markLayerRebakesServed(request.rebake_layers)
    end
    logStaticMapRefreshPerf(request)
    -- The screen caches now match the current range, so end the zoom preview. Without
    -- this it stays active forever and isProjectedCacheInteractionSuppressed() blocks all
    -- hit-testing (info tool, navaid picking) after the first wheel zoom.
    if request and request.range_km == map_view.range_km then
        resetZoomPreviewState()
    end
    static_map_refresh_state.request = nil
    pending_rebuild_reason = nil
end

function resumeStaticMapRefresh(x, y, w, h, waypoints, ac_lat, ac_lon, ac_hdg)
    pumpAbandonedNativeProjectedCacheJobs()

    if static_map_refresh_state.worker == nil then
        local request = computeStaticMapRefreshRequest(x, y, w, h, waypoints, ac_lat, ac_lon, ac_hdg)
        static_map_refresh_state.request = request
        static_map_refresh_state.ready = false
        static_map_refresh_state.worker = coroutine.create(function()
            runStaticMapRefreshWorker(request)
        end)
    end

    local start_time = os.clock()
    while static_map_refresh_state.worker and (os.clock() - start_time) < STATIC_MAP_BUILD_BUDGET_SEC do
        local worker = static_map_refresh_state.worker
        if type(worker) ~= "thread" then
            logError("Static map refresh worker handle became invalid: " .. tostring(worker))
            abandonStaticMapNativeJobs(static_map_refresh_state.request)
            static_map_refresh_state.worker = nil
            static_map_refresh_state.request = nil
            static_map_refresh_state.ready = false
            static_map_refresh_state.progressed = false
            return false
        end

        local ok, err = coroutine.resume(worker)
        if not ok then
            logError("Static map refresh worker failed: " .. tostring(err))
            abandonStaticMapNativeJobs(static_map_refresh_state.request)
            static_map_refresh_state.worker = nil
            static_map_refresh_state.request = nil
            static_map_refresh_state.ready = false
            static_map_refresh_state.progressed = false
            return false
        end

        -- The worker can be invalidated during resume via markStaticMapDirty().
        if static_map_refresh_state.worker ~= worker then
            return static_map_refresh_state.ready
        end

        static_map_refresh_state.progressed = true

        if coroutine.status(worker) == "dead" then
            static_map_refresh_state.worker = nil
            static_map_refresh_state.ready = true
            static_map_refresh_state.progressed = true
            return true
        end
    end

    return static_map_refresh_state.ready
end

-- Centre and radius (px) of the visible projection disk, or nil for mercator (no disk).
-- Polar: the MIN_LAT circle around the pole; otherwise the gnomonic angular limit.
function getProjectionDiskPx(ctx)
    if map_view.projection == "mercator" then
        return nil
    end
    if map_view.center_mode == "polar" then
        local pole_x, pole_y = geoToMap(ctx.center_lat, ctx.center_lon, 90, 0,
            ctx.eff_center_x, ctx.eff_center_y, ctx.scale)
        if not (pole_x and pole_y) then
            return nil
        end
        return pole_x, pole_y, EARTH_RADIUS_KM * math.tan(math.rad(90 - MIN_LAT)) * ctx.scale
    end
    local max_ang = projections.GNOMONIC_MAX_ANGULAR_DIST or 70
    return ctx.eff_center_x, ctx.eff_center_y, EARTH_RADIUS_KM * math.tan(math.rad(max_ang)) * ctx.scale
end

function beginMaskedMapDraw(ctx, color_grid)
    sasl.gl.setClipArea(ctx.x, ctx.y, ctx.w, ctx.h)

    if map_view.projection ~= "mercator" then
        sasl.gl.drawMaskStart()
        local cx, cy, r = getProjectionDiskPx(ctx)
        if cx then
            sasl.gl.drawCircle(cx, cy, r, true, color_grid)
        end
        sasl.gl.drawUnderMask()
    end
end

function endMaskedMapDraw()
    if map_view.projection ~= "mercator" then
        sasl.gl.drawMaskEnd()
    end
    sasl.gl.resetClipArea()
end

-- Layer bodies are registered with registerMapLayer (layers.lua), which wraps each draw in
-- the clip + projection mask. `ctx` is a frozen snapshot render context
-- (buildMapRenderContext) so a layer stays geometrically consistent even if it bakes across
-- several frames while the user keeps panning. The overlay layers live with their
-- subsystems (airways.lua, navaids.lua, hyperbolics.lua, routes.lua).

-- base: the opaque backdrop. Grid + vector layers + airport surface + NOTAMs + reference
-- meridian.
local function renderLayerBase(ctx)
    local w, h = ctx.w, ctx.h
    local allow_cache_build = static_map_refresh_state.worker == nil

    -- Sea: drawn under the projection mask, so outside the disk the darker
    -- MAP_BACKGROUND_COLOR (laid down by bakeMapLayerStep) marks the projection edge.
    sasl.gl.drawRectangle(ctx.x, ctx.y, w, h, MAP_SEA_COLOR)

    drawVectorLayers(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y, ctx.scale,
        ctx.approx_deg_range, map_view.pan_x, map_view.pan_y, map_view.projection, w, h, map_view.range_km,
        ctx.pan_offset_px_x, ctx.pan_offset_px_y, allow_cache_build)

    -- Graticule over land (it used to sit under the land fill and vanish there).
    if toolbar_state.toggles.grid_toggle then
        renderGridCache(ctx.pan_offset_px_x, ctx.pan_offset_px_y, MAP_GRID_COLOR, MAP_GRID_EMPHASIS_COLOR,
            MAP_GRID_LABEL_COLOR)
    elseif map_view.projection == "perspective" then
        local horizon_radius_px = computePerspectiveHorizonRadiusPx(ctx.scale)
        if isValidCoord(horizon_radius_px) and horizon_radius_px > 0 then
            sasl.gl.saveInternalLineState()
            sasl.gl.setInternalLineWidth(2)
            sasl.gl.drawCircle(ctx.map_center_x + ctx.pan_offset_px_x, ctx.map_center_y + ctx.pan_offset_px_y,
                horizon_radius_px, false, MAP_PROJECTION_RIM_COLOR)
            sasl.gl.restoreInternalLineState()
        end
    end

    -- Projection rim: a crisp edge where sea meets off-projection space. Drawn 2 px wide
    -- under the mask, so the inner 1 px shows.
    local disk_x, disk_y, disk_r = getProjectionDiskPx(ctx)
    if disk_x and map_view.projection ~= "perspective" then
        sasl.gl.saveInternalLineState()
        sasl.gl.setInternalLineWidth(2)
        sasl.gl.drawCircle(disk_x, disk_y, disk_r, false, MAP_PROJECTION_RIM_COLOR)
        sasl.gl.restoreInternalLineState()
    end

    renderAirportSurfaceScreenCache(ctx.pan_offset_px_x, ctx.pan_offset_px_y)
    drawNotamLayers(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y, ctx.scale,
        ctx.pan_offset_px_x, ctx.pan_offset_px_y, allow_cache_build)
    drawReferenceMeridian(ctx.center_lat, ctx.center_lon, ctx.map_center_x, ctx.map_center_y, ctx.scale,
        ctx.pan_offset_px_x, ctx.pan_offset_px_y, ctx.x, ctx.y, w, h)
end

registerMapLayer({
    id = "base",
    z = 0,
    bake_priority = 0, -- backdrop first
    opaque = true,
    -- The airport surface is reprojected by its own async rebuild after a zoom: hold the
    -- backdrop until it catches up, or the bake would drop it and the next one restore it.
    hold_bake = function() return isAirportSurfaceBehindView() end,
    draw = renderLayerBase,
})

-- Static map chrome (frame, scale bar, range/rotation text, N/pole indicator, legend)
-- is screen-space and pan-independent, so it must NOT live in the translated map RT.
-- Instead it is baked once into its own viewport-sized chrome RT and blitted every
-- frame; it is only re-rendered when a cheap chrome key changes (range/projection/
-- rotation/size/language/legend layers). Layout comes from chrome_layout.lua. This removes ~18 drawText + dozens of primitives from the
-- per-frame pan path, leaving just one drawTexture. The pan-varying bits (reset button,
-- "Pan:" readout), the animated busy indicator and the hoverable projection widget stay
-- live in drawLiveMapOverlays.

function buildChromeKey(w, h)
    return table.concat({
        tostring(w),
        tostring(h),
        string.format("%.3f", map_view.range_km or 0),
        tostring(map_view.projection or ""),
        tostring(map_view.center_mode or ""),
        string.format("%.3f", map_view.polar_rot or 0),
        string.format("%.3f", map_view.eq_rot or 0),
        string.format("%.3f", map_view.persp_lat or 0),
        string.format("%.3f", map_view.persp_lon or 0),
        buildLegendKey(), -- language + enabled/range-hidden layers
        toolbar_state.toggles.layers and "lp" or "", -- layers panel replaces the legend
    }, "|")
end

function ensureChromeRenderTarget(w, h)
    w = math.max(1, math.floor((w or 0) + 0.5))
    h = math.max(1, math.floor((h or 0) + 0.5))
    if chrome_rt_state.handle and chrome_rt_state.width == w and chrome_rt_state.height == h then
        return chrome_rt_state.handle
    end
    if chrome_rt_state.handle then
        sasl.gl.destroyRenderTarget(chrome_rt_state.handle)
        chrome_rt_state.handle = nil
    end
    chrome_rt_state.handle = sasl.gl.createRenderTarget(w, h)
    chrome_rt_state.width = w
    chrome_rt_state.height = h
    chrome_rt_state.key = false -- force a rebuild for the new size
    return chrome_rt_state.handle
end

-- Draw the static chrome at origin (0,0) into the currently-bound chrome RT. Positions
-- come from getMapChromeLayout (chrome_layout.lua), shared with the hit tests.
function renderChromeContents(w, h)
    local x, y = 0, 0
    local L = getMapChromeLayout(x, y, w, h)
    local scale = math.min(w, h) / (2 * map_view.range_km)
    local text_size = CHROME_TEXT_SIZE
    local hint_color = { 0.7, 0.8, 0.9, 0.8 }

    sasl.gl.drawFrame(x, y, w, h, theme.colors.border)

    -- Bottom-left: scale bar, range above it.
    local scale_len_km = getNiceScaleLengthKm(map_view.range_km)
    local scale_len_px = scale_len_km * scale
    local sx, sy = L.scale.x, L.scale.y
    sasl.gl.drawLine(sx, sy, sx + scale_len_px, sy, theme.colors.text)
    sasl.gl.drawLine(sx, sy - 3, sx, sy + 3, theme.colors.text)
    sasl.gl.drawLine(sx + scale_len_px, sy - 3, sx + scale_len_px, sy + 3, theme.colors.text)
    drawMapText(font, sx + scale_len_px / 2, sy + 5, formatScaleDistance(scale_len_km), text_size, false, false,
        TEXT_ALIGN_CENTER, theme.colors.text)
    drawMapText(font, L.range.x, L.range.y, t("map.range", { range = formatMapRangeKm(map_view.range_km) }),
        text_size, false, false, TEXT_ALIGN_LEFT, theme.colors.label)

    -- Bottom-right: projection interaction hint above the projection widget.
    local hint
    if map_view.projection == "gnomonic" then
        if map_view.center_mode == "polar" then
            hint = t("map.hint.rotation", { deg = string.format("%d", math.floor(map_view.polar_rot + 0.5)) })
        elseif map_view.center_mode == "equatorial" then
            hint = t("map.hint.rotation", { deg = string.format("%d", math.floor(map_view.eq_rot + 0.5)) })
        end
    elseif map_view.projection == "perspective" then
        hint = t("map.hint.view", {
            lat = string.format("%.1f°%s", math.abs(map_view.persp_lat), map_view.persp_lat >= 0 and "N" or "S"),
            lon = string.format("%.1f°%s", math.abs(map_view.persp_lon), map_view.persp_lon >= 0 and "E" or "W"),
        })
    end
    if hint then
        drawMapText(font, L.hint.x, L.hint.y, hint, CHROME_HINT_SIZE, false, false, TEXT_ALIGN_RIGHT, hint_color)
    end

    -- Top-centre: north arrow, or the pole badge when the pole is the centre.
    local nx, ny = L.north.x, L.north.y
    if map_view.center_mode ~= "polar" then
        drawMapText(font, nx, ny - 14, t("map.north"), 14, false, false, TEXT_ALIGN_CENTER, theme.colors.text)
        sasl.gl.drawLine(nx, ny - 20, nx, ny - 30, theme.colors.text)
        sasl.gl.drawLine(nx, ny - 20, nx - 4, ny - 25, theme.colors.text)
        sasl.gl.drawLine(nx, ny - 20, nx + 4, ny - 25, theme.colors.text)
    else
        drawMapText(font, nx, ny - 12, t("map.pole_center"), text_size, false, false, TEXT_ALIGN_CENTER,
            { 0.4, 0.8, 1.0, 1.0 })
    end

    -- Top-left: legend (the layers panel takes this slot while it is open).
    if not toolbar_state.toggles.layers then
        drawMapLegend(L.legend)
    end
end

-- Rebuild the chrome RT if its key changed. MUST be called from update() (outside the
-- EFB screen_rt pass): setRenderTarget/restoreRenderTarget here would otherwise nest
-- inside the EFB composite and corrupt it. draw() only blits via drawChromeRenderTarget.
function updateChromeRenderTarget(w, h)
    ensureChromeRenderTarget(w, h)
    if not chrome_rt_state.handle then
        return
    end
    local key = buildChromeKey(chrome_rt_state.width, chrome_rt_state.height)
    if chrome_rt_state.key == key then
        return
    end
    sasl.gl.setRenderTarget(chrome_rt_state.handle, true)
    renderChromeContents(chrome_rt_state.width, chrome_rt_state.height)
    sasl.gl.restoreRenderTarget()
    chrome_rt_state.key = key
end

function drawChromeRenderTarget(x, y, w, h)
    if not chrome_rt_state.handle then
        return
    end
    sasl.gl.drawTexture(chrome_rt_state.handle, x, y, w, h, { 1, 1, 1, 1 })
end

function drawLiveMapOverlays(x, y, w, h, waypoints, ac_lat, ac_lon)
    local ctx = buildMapRenderContext(x, y, w, h, ac_lat, ac_lon)
    local color_grid = theme.colors.grid

    beginMaskedMapDraw(ctx, color_grid)
    drawInfoHighlight() -- projected live from lat/lon; the card itself is chrome (draw())
    drawToolOverlays(x, y, w, h)

    if map_view.projection ~= "mercator" then
        sasl.gl.drawMaskEnd()
    end

    -- Re-project here, not only in update(): a wheel zoom lands between update() and draw(),
    -- so the update()-time position is one frame behind the composite and the marker jumps.
    updateAircraftCache(ac_lat, ac_lon, aircraft_cache.ac_hdg, ctx.center_lat, ctx.center_lon, ctx.map_center_x,
        ctx.map_center_y, ctx.scale)
    renderAircraftCache(ctx.pan_offset_px_x, ctx.pan_offset_px_y, theme)
    drawAddWaypointCursorOverlay(x, y, w, h)
    sasl.gl.resetClipArea()

    -- Static chrome (frame, scale, range, rotation text, N/pole indicator, legend) is
    -- baked into chrome_rt by updateChromeRenderTarget (in update()); blit it in one call.
    drawChromeRenderTarget(x, y, w, h)
    -- Animated / hover-driven chrome stays live (changes without a chrome-key change).
    drawMapBusyIndicator(x, y, w, h)
    drawToolHint(x, y, w, h)
    drawProjectionWidget(x, y, w, h)

    -- Bottom-left: reset-view button + pan offset, only while panned.
    if map_view.pan_x ~= 0 or map_view.pan_y ~= 0 then
        local L = getMapChromeLayout(x, y, w, h)
        local r = L.reset
        sasl.gl.drawRectangle(r.x, r.y, r.w, r.h, { 0.2, 0.3, 0.4, 0.9 })
        sasl.gl.drawFrame(r.x, r.y, r.w, r.h, theme.colors.border)
        drawMapText(font, r.x + r.w / 2, r.y + 4, t("map.reset_view"), CHROME_TEXT_SIZE, false, false,
            TEXT_ALIGN_CENTER, theme.colors.text)
        drawMapText(font, L.pan_text.x, L.pan_text.y,
            t("map.pan_offset", { x = string.format("%.0f", map_view.pan_x), y = string.format("%.0f", map_view.pan_y) }),
            CHROME_HINT_SIZE, false, false, TEXT_ALIGN_LEFT, { 0.7, 0.7, 0.5, 1 })
    end
end

-- Start a bake for one layer: snapshot the render context, pan, range, projection and the
-- source generation being satisfied. The snapshot freezes geometry so the layer stays
-- aligned even if it bakes across several frames while the user keeps panning.
function beginLayerBake(id, projkey, ac_lat, ac_lon)
    local L = map_layers[id]
    L.bake_ctx = buildMapRenderContext(0, 0, map_rt_state.width, map_rt_state.height,
        ac_lat, ac_lon, map_rt_state.view_w, map_rt_state.view_h)
    L.bake_active = true
    L.bake_step = 0
    L.bake_pan_x = map_view.pan_x
    L.bake_pan_y = map_view.pan_y
    L.bake_range = map_view.range_km
    L.bake_projkey = projkey
    L.bake_source_gen = layer_source_gen[id]
    beginMapLayerBake(id, L)
end

-- Each frame: (re)start a bake for any layer whose source cache generation changed, or whose
-- baked projection/range no longer matches the current view. Cheap: just snapshots.
function scheduleLayerBakes(view_w, view_h, ac_lat, ac_lon)
    ensureLayerRenderTargets(view_w, view_h)
    local backdrop = getBackdropLayer()
    if not (backdrop and backdrop.handle) then
        return
    end
    local projkey = buildStaticMapProjectionKey()
    local mx = map_rt_state.margin_x or 0
    local my = map_rt_state.margin_y or 0
    local _, _, map_w, map_h = getMapViewportRect()
    local current_scale = math.min(map_w, map_h) / (2 * math.max(MAP_RANGE_KM_MIN, map_view.range_km))

    for _, id in ipairs(map_layer_order) do
        local L = map_layers[id]
        -- Caches still at another range/projection (zoom debounce, worker mid-run, or an
        -- airport-surface/hyperbolic bump during a zoom): keep showing the old bake scaled
        -- by the blit until the worker bumps this layer for the current view.
        if not L.bake_active and isLayerSourceCurrent(id, projkey) and not isMapLayerBakeHeld(id) then
            -- The source caches for this layer finished (re)building. This is the trigger for
            -- projection/zoom/center changes too: those go through the worker, which rebuilds
            -- the caches and bumps the generation. Until then the old bake keeps showing,
            -- scaled/translated by the per-layer blit preview -- never rebake against stale
            -- caches (that would draw old-scale pixels at the new scale).
            local gen_changed = (L.baked_source_gen ~= layer_source_gen[id])
            -- Pan drifted far enough from this layer's baked pan that its over-render margin
            -- is about to run out: rebake at the current pan to recenter it (the caches are
            -- pan-independent, so this just re-renders them at a new offset). Same trigger
            -- as the old single-RT recenter, now per layer.
            local pan_drift = false
            if L.baked_range and L.baked_pan_x and L.baked_pan_y and L.baked_projkey == projkey then
                local dx = math.abs((map_view.pan_x - L.baked_pan_x) * current_scale)
                local dy = math.abs((map_view.pan_y - L.baked_pan_y) * current_scale)
                pan_drift = (mx > 0 and dx >= mx * 0.8) or (my > 0 and dy >= my * 0.8)
            end
            if gen_changed or pan_drift then
                beginLayerBake(id, projkey, ac_lat, ac_lon)
            end
        end
    end
end

-- Pump queued layer bakes in map_layer_bake_priority order until this frame's
-- LAYER_BAKE_BUDGET_SEC is spent: always one step, then further layers while time is
-- left (a zoom queues every layer; one per frame used to hold the navaids back ~4 frames
-- behind base/airways/hyperbolics/routes). A sliced layer that returns unfinished has
-- spent the budget. Must be called from update() (outside the EFB screen_rt pass).
-- Returns the id of the last layer it stepped, or false.
function pumpLayerBake()
    layer_bake_deadline = os.clock() + LAYER_BAKE_BUDGET_SEC
    local stepped = false
    for _, id in ipairs(map_layer_bake_priority) do
        local L = map_layers[id]
        if stepped and os.clock() >= layer_bake_deadline then
            break
        end
        if L.bake_active and L.bake_ctx and L.build_handle then
            -- Freeze pan to the snapshot so a later-frame step matches earlier steps.
            -- Direct map_view write on purpose: temporary, restored below, must not
            -- invalidate anything (so not setMapPan).
            local saved_x, saved_y = map_view.pan_x, map_view.pan_y
            map_view.pan_x, map_view.pan_y = L.bake_pan_x, L.bake_pan_y

            local first = (L.bake_step == 0)
            sasl.gl.setRenderTarget(L.build_handle, first)
            local done = bakeMapLayerStep(id, L)
            sasl.gl.restoreRenderTarget()

            map_view.pan_x, map_view.pan_y = saved_x, saved_y
            L.bake_step = L.bake_step + 1

            if done then
                requestMapRedraw() -- show the new bake on the next draw, not the next idle tick
                L.handle, L.build_handle = L.build_handle, L.handle
                L.baked_range = L.bake_range
                L.baked_projkey = L.bake_projkey
                L.baked_pan_x = L.bake_pan_x
                L.baked_pan_y = L.bake_pan_y
                L.baked_source_gen = L.bake_source_gen
                L.bake_active = false
                L.bake_ctx = false
                L.bake_state = false
            end
            stepped = id
            if not done then
                break
            end
        end
    end
    return stepped
end

-- Ask for the map FBO to be redrawn on the next frame (input, a finished bake).
function requestMapRedraw()
    map_draw_throttle.requested = true
end

-- Decide whether SASL redraws the map component's FBO this frame (call last in update()).
-- Between redraws SASL blits the previous FBO contents, so skipping is free. Redraw when
-- asked (requestMapRedraw), while a pan/zoom/tool drag is live, or at MAP_IDLE_DRAW_FPS
-- for the animated bits (aircraft, busy indicator). noRenderSignal is written every frame:
-- SASL only clears it after a draw, so a stale true would survive a hidden tab.
-- Idle redraws follow a deadline schedule (next_draw_at advances by one interval per
-- redraw) rather than "time since the last redraw": with the sim at or just above the
-- target rate, frame-time jitter would otherwise skip every other frame. A quarter
-- interval of slack catches a frame landing just before the deadline; the schedule still
-- keeps the average at MAP_IDLE_DRAW_FPS.
function updateMapDrawThrottle()
    local now = os.clock()
    local interval = 1 / MAP_IDLE_DRAW_FPS
    local live = map_draw_throttle.requested or interaction_preview_state.pan_active or
        zoom_preview_state.active or tool_drag.active
    if live or now >= map_draw_throttle.next_draw_at - interval * 0.25 then
        local next_at = map_draw_throttle.next_draw_at + interval
        if live or next_at <= now then
            next_at = now + interval -- after live input or a stall, restart the schedule
        end
        map_draw_throttle.next_draw_at = next_at
        map_draw_throttle.requested = false
        set(noRenderSignal, false)
    else
        set(noRenderSignal, true)
    end
end

-- Composite the map: blit each layer RT bottom-to-top, each with its own pan-delta + zoom
-- scale about the viewport centre (same math the single RT used, now per layer so layers
-- baked at different pan snapshots still line up on the current pan).
function drawStaticMapRenderTarget(map_x, map_y, map_w, map_h)
    sasl.gl.setClipArea(map_x, map_y, map_w, map_h)
    sasl.gl.drawRectangle(map_x, map_y, map_w, map_h, MAP_BACKGROUND_COLOR)

    local rt_w = map_rt_state.width
    local rt_h = map_rt_state.height
    if rt_w > 0 and rt_h > 0 then
        local center_x = map_x + map_w / 2
        local center_y = map_y + map_h / 2
        local cur_projkey = buildStaticMapProjectionKey()
        local current_scale = math.min(map_w, map_h) / (2 * math.max(MAP_RANGE_KM_MIN, map_view.range_km))

        for _, id in ipairs(map_layer_order) do
            local L = map_layers[id]
            if L.handle and L.baked_range then
                local scale_factor = 1
                local dx, dy = 0, 0
                if L.baked_range > 0 and L.baked_pan_x and L.baked_pan_y and L.baked_projkey == cur_projkey then
                    scale_factor = L.baked_range / math.max(MAP_RANGE_KM_MIN, map_view.range_km)
                    dx = (map_view.pan_x - L.baked_pan_x) * current_scale
                    dy = (map_view.pan_y - L.baked_pan_y) * current_scale
                end
                local draw_w = rt_w * scale_factor
                local draw_h = rt_h * scale_factor
                sasl.gl.drawTexture(L.handle, center_x - draw_w / 2 + dx, center_y - draw_h / 2 + dy,
                    draw_w, draw_h, { 1, 1, 1, 1 })
            end
        end
    end

    sasl.gl.resetClipArea()
end
