local M = {}

local function assertTrue(value, message)
    if not value then
        error(message or "assertion failed", 2)
    end
end

local function buildView(projection_type_code)
    return {
        projection_type_code = projection_type_code,
        center_lat = projection_type_code == 0 and 90 or 0,
        center_lon = 0,
        map_center_x = 512,
        map_center_y = 384,
        scale = 0.5,
        view_center_lat = projection_type_code == 0 and 90 or 0,
        view_center_lon = 0,
        lat_range = 180,
        lon_range = 360,
        perspective_altitude_km = 35786,
        grid_rotation_deg = projection_type_code == 2 and 27 or 0,
    }
end

local function assertCacheNotEmpty(native, cache, dataset_name, projection_type_code)
    local arrays, err = native.getProjectedCacheArrays(cache)
    assertTrue(arrays ~= nil, dataset_name .. ": native cache arrays unavailable: " .. tostring(err))
    assertTrue(
        arrays.segment_count > 0 or arrays.outline_count > 0 or arrays.triangle_count > 0 or arrays.point_count > 0,
        string.format("native cache is empty for %s in projection %s", dataset_name, tostring(projection_type_code))
    )
end

local function exerciseDataset(native, dataset)
    local path = sasl.getAircraftPath() .. "/" .. dataset.path
    local layer, load_err = native.loadLayer(path, {
        shared_lines = true,
        use_lod = dataset.use_lod and true or false,
    })
    assertTrue(layer ~= nil, dataset.name .. ": native loadLayer failed: " .. tostring(load_err or native.getLastError()))
    local summary = layer.summary or {}
    if dataset.expected_lod_count ~= nil then
        assertTrue(
            #(summary.lod_levels or {}) == dataset.expected_lod_count,
            string.format(
                "%s: expected %d LOD levels, got %d",
                dataset.name,
                dataset.expected_lod_count,
                #(summary.lod_levels or {})))
    end

    local lod_idx = native.selectLod(layer, dataset.range_km or 5000)
    assertTrue(lod_idx ~= nil and lod_idx > 0, dataset.name .. ": native selectLod failed")

    for _, projection_type_code in ipairs({ 0, 1, 2, 3 }) do
        local cache, cache_err = native.buildProjectedCache(layer, lod_idx, buildView(projection_type_code))
        assertTrue(cache ~= nil,
            dataset.name .. ": native buildProjectedCache failed: " .. tostring(cache_err or native.getLastError()))
        assertTrue(cache.valid == true, dataset.name .. ": native cache not marked valid")
        assertCacheNotEmpty(native, cache, dataset.name, projection_type_code)
    end

    native.freeLayer(layer)
end

function M.runAllTests()
    local ok, native = pcall(require, "t154_gis_native")
    assertTrue(ok and native, "t154_gis_native Lua wrapper not loadable")

    local init_ok, init_err = native.init()
    if not init_ok then
        sasl.logWarning("Native GIS smoke tests skipped: " .. tostring(init_err or native.getLastError()))
        return true, "skipped"
    end

    local datasets = {
        {
            name = "polygon shapefile",
            path = "data/geo/vector/ne_50m_land.shp",
            use_lod = true,
            expected_lod_count = 5,
            range_km = 5000,
        },
        {
            name = "line shapefile",
            path = "data/geo/vector/ne_50m_coastline.shp",
            use_lod = false,
            expected_lod_count = 1,
            range_km = 5000,
        },
        {
            name = "json regression",
            path = "data/geo/ne_110m_admin_0_countries.json",
            use_lod = true,
            expected_lod_count = 5,
            range_km = 5000,
        },
    }

    for _, dataset in ipairs(datasets) do
        exerciseDataset(native, dataset)
    end

    sasl.logInfo("Native GIS smoke tests passed")
    return true
end

return M
