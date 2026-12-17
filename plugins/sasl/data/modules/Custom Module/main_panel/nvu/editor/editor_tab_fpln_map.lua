--------------------------------------------------------------------------------
-- Flight Planner's main view (orchestrator)
--------------------------------------------------------------------------------
-- Interactive map with route visualization, navaids, airways, NOTAMs and tools.
-- The implementation is split into main_panel/nvu/editor/fpln_map/*.lua, all
-- pulled in with include() so they share this component's single module scope.
--------------------------------------------------------------------------------

include("nav_funcs.lua")

-- External module dependencies (module-scoped so all included files see them)

-- Load GIS modules
gis          = request("gis/init.lua")
include("main_panel/rsdn/rsdn_catalog.lua")
gis.navaid_database.setStationCatalog(rsdn_catalog)
airport_geometry   = request("main_panel/nvu/airport_geometry.lua")
airport_surface_async = request("main_panel/nvu/editor/editor_tab_fpln_map_airport_surface.lua")
procedure_annotation_model = request("main_panel/nvu/procedure_annotation_model.lua")
projections  = gis.projections
geojson_mod  = gis.geojson
geodesic     = gis.geodesic
map_funcs    = gis.map_funcs
map_symbols  = gis.map_symbols

-- Get theme for colors
theme              = getTheme()
font               = theme.fonts.default or avia_font

-- Subsystem modules (config & state first; render pipeline last)
include("main_panel/nvu/editor/fpln_map/config.lua")
include("main_panel/nvu/editor/fpln_map/state.lua")
include("main_panel/nvu/editor/fpln_map/layers.lua")
include("main_panel/nvu/editor/fpln_map/view.lua")
include("main_panel/nvu/editor/fpln_map/invalidation.lua")
include("main_panel/nvu/editor/fpln_map/helpers.lua")
include("main_panel/nvu/editor/fpln_map/projection.lua")
include("main_panel/nvu/editor/fpln_map/vector_layers.lua")
include("main_panel/nvu/editor/fpln_map/navaids.lua")
include("main_panel/nvu/editor/fpln_map/label_declutter.lua")
include("main_panel/nvu/editor/fpln_map/hyperbolics.lua")
include("main_panel/nvu/editor/fpln_map/airways.lua")
include("main_panel/nvu/editor/fpln_map/fra.lua")
include("main_panel/nvu/editor/fpln_map/notams.lua")
include("main_panel/nvu/editor/fpln_map/surface.lua")
include("main_panel/nvu/editor/fpln_map/routes.lua")
include("main_panel/nvu/editor/fpln_map/overlays.lua")
include("main_panel/nvu/editor/fpln_map/info.lua")
include("main_panel/nvu/editor/fpln_map/ui.lua")
include("main_panel/nvu/editor/fpln_map/chrome_layout.lua")
include("main_panel/nvu/editor/fpln_map/input.lua")
include("main_panel/nvu/editor/fpln_map/render.lua")

-- Deferred init (runs after all definitions exist; original order preserved)

initializeNativeGISBridge()

sasl.startTimer(map_rt_refresh_timer)
for icon_id, filename in pairs(toolbar_icon_files) do
    local icon_path = sasl.getAircraftPath() ..
        "/plugins/sasl/data/modules/Custom Module/main_panel/nvu/editor/assets/" .. filename
    toolbar_icon_textures[icon_id] = sasl.gl.loadImage(icon_path)
end

-- DataRef references for aircraft position
defineProperty("latitude", globalPropertyd("sim/flightmodel/position/latitude"))
defineProperty("longitude", globalPropertyd("sim/flightmodel/position/longitude"))
defineProperty("heading", globalPropertyf("sim/flightmodel/position/true_psi"))

-- SASL component entry points

function draw()
    if not isVisible() then return end
    set(map_footer_range_km_prop, map_view.range_km)
    if map_view.projection == "mercator" then
        set(map_footer_mode_key_prop, "efb.footer.map_mode_mercator")
    elseif map_view.projection == "perspective" then
        set(map_footer_mode_key_prop, "efb.footer.map_mode_perspective")
    elseif map_view.projection == "grid" then
        set(map_footer_mode_key_prop, "efb.footer.map_mode_grid")
    elseif map_view.center_mode == "equatorial" then
        set(map_footer_mode_key_prop, "efb.footer.map_mode_equatorial")
    elseif map_view.center_mode == "start" then
        set(map_footer_mode_key_prop, "efb.footer.map_mode_start")
    else
        set(map_footer_mode_key_prop, "efb.footer.map_mode_polar")
    end

    local map_x, map_y, map_w, map_h = getMapViewportRect()
    local ac_lat = get(latitude)
    local ac_lon = get(longitude)

    local t0 = profileStart()
    drawStaticMapRenderTarget(map_x, map_y, map_w, map_h)
    profileStop("draw.map_rt", t0)

    if navaid_build_in_progress then
        drawMapText(font, map_x + map_w * 0.5, map_y + map_h * 0.5,
            "Loading navigation data...", 18, false, false, TEXT_ALIGN_CENTER, { 1.0, 0.8, 0.2, 1.0 })
    end

    t0 = profileStart()
    drawLiveMapOverlays(map_x, map_y, map_w, map_h, normal_fpln.waypoints, ac_lat, ac_lon)
    profileStop("draw.live_overlays", t0)
    t0 = profileStart()
    drawToolbar(map_x, map_y, map_w, map_h)
    profileStop("draw.toolbar", t0)
    t0 = profileStart()
    drawLayersPanel(map_x, map_y, map_w, map_h)
    profileStop("draw.layers_panel", t0)
    t0 = profileStart()
    route_info_state.draw(map_x, map_y, map_w, map_h)
    drawInfoCard(map_x, map_y, map_w, map_h) -- hangs below the route infobox
    profileStop("draw.route_info", t0)
    t0 = profileStart()
    drawAll(components)
    profileStop("draw.components", t0)

    profileFrameTick()
end

function update()
    local tp = profileStart()
    -- Build the navaid + airway databases incrementally (non-blocking)
    pumpNavaidDatabaseInit()
    -- Lazy load vector layers on first update
    loadVectorLayers()
    airport_geometry.beginPrewarm()
    if not isMapInteractionPreviewActive() then
        local airport_geometry_progressed = airport_geometry.pumpAirportGeometryJobs(AIRPORT_GEOMETRY_PUMP_BUDGET_SEC)
        if airport_geometry_progressed then
            invalidateAirportSurfaceCache()
        end
    end
    profileStop("update.pumps", tp)

    local map_x, map_y, map_w, map_h = getMapViewportRect()
    local ac_lat = get(latitude)
    local ac_lon = get(longitude)
    local ac_hdg = get(heading)
    updateStartupCentering(isVisible())
    updateRouteAutoFit(isVisible())
    if isVisible() then
        expireOldNavaids()
        tp = profileStart()
        updateLiveAircraftProjection(map_x, map_y, map_w, map_h, ac_lat, ac_lon, ac_hdg)
        profileStop("update.aircraft", tp)
        -- Rebuild the static-chrome RT here (outside the EFB screen_rt pass) when its
        -- key changes; draw() only blits it. Cheap no-op during pan (key unchanged).
        tp = profileStart()
        updateChromeRenderTarget(map_w, map_h)
        profileStop("update.chrome_rt", tp)
        if not isMapInteractionPreviewActive() then
            tp = profileStart()
            updateAirportSurfaceAsyncState(map_x, map_y, map_w, map_h, ac_lat, ac_lon)
            profileStop("update.surface_async", tp)
        end

        -- Create/resize the per-layer RTs first (before the worker), so the first-frame
        -- creation's resize-dirty is set ahead of the worker run rather than resetting it
        -- afterward. No-op once sized.
        ensureLayerRenderTargets(map_w, map_h)
        updateHyperbolicLayerState()

        -- Build the screen caches (one worker, budgeted). It bumps per-layer source
        -- generations as each stage completes, which the layer scheduler picks up.
        if map_rt_state.dirty and (isStaticMapRebuildDebounceElapsed() or isStaticMapPanNearEdge()) then
            tp = profileStart()
            resumeStaticMapRefresh(0, 0, map_w, map_h, normal_fpln.waypoints, ac_lat, ac_lon, ac_hdg)
            profileStop("update.worker", tp)
            if static_map_refresh_state.ready then
                finalizeStaticMapWorker()
            end
        end

        -- Async per-layer bakes: schedule any layer whose caches changed, then pump one
        -- layer step this frame (base + routes first, navaids streams in last).
        tp = profileStart()
        scheduleLayerBakes(map_w, map_h, ac_lat, ac_lon)
        local baked_id = pumpLayerBake()
        profileStop("update.bake." .. (baked_id or "idle"), tp)
    end
    tp = profileStart()
    updateAll(components)
    profileStop("update.components", tp)
    updateMapDrawThrottle()
end

function onModuleInit()
    -- Kick off the non-blocking navaid/airway database build; update() drives it.
    pumpNavaidDatabaseInit()
end

function onModuleDone()
    -- Join outstanding jobs before unloading the native bridge.
    if not t154_gis_available then return end
    abandonStaticMapNativeJobs(static_map_refresh_state.request)
    for _, job in ipairs(abandoned_native_projected_cache_jobs) do
        t154_gis_native.freeProjectedCacheJob(job)
    end
    for _, active in ipairs(vector_layer_load_state.active_jobs or {}) do
        t154_gis_native.freeLoadJob(active.job)
    end
    for _, layer in pairs(vector_layer_data) do
        if layer.native_layer then t154_gis_native.freeLayer(layer.native_layer) end
    end
end

components = {}
