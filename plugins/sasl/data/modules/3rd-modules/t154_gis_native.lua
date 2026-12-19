local NativeGIS = {}

local module_source = debug.getinfo(1, "S").source or ""
local module_path = string.sub(module_source, 1, 1) == "@" and string.sub(module_source, 2) or nil
local module_dir = module_path and string.match(module_path, "^(.*)[/\\][^/\\]+$") or nil

local ffi = nil
local lib = nil
local pavement_queue
local ffi_loaded = false
local load_attempted = false
local load_error = nil
local vendor_dir_set = false
-- The record array last passed to rebuildNavaidIndex. queryNavaids returns these tables
-- (shared, not copies) when the DLL has t154_gis_query_navaid_indices.
local navaid_index_records = nil
local has_navaid_index_query = nil -- nil until probed, then true/false
local has_rasterize_fill = nil -- nil until probed, then true/false

local function normalize_slashes(path)
    return string.gsub(path or "", "\\", "/")
end

local function join_path(base, leaf)
    if not base or base == "" then
        return leaf
    end
    if string.match(base, "[/\\]$") then
        return base .. leaf
    end
    return base .. "/" .. leaf
end

local function unique_paths(paths)
    local out = {}
    local seen = {}
    for _, path in ipairs(paths or {}) do
        local normalized = normalize_slashes(path)
        if normalized ~= "" and not seen[normalized] then
            seen[normalized] = true
            out[#out + 1] = path
        end
    end
    return out
end

local function platform_library_name()
    if ffi.os == "Windows" then
        return "win64.dll"
    end
    if ffi.os == "OSX" then
        return "mac.dylib"
    end
    return "lin64.so"
end

local function bridge_candidates()
    local lib_name = platform_library_name()
    local candidates = {}
    if module_dir then
        candidates[#candidates + 1] = join_path(module_dir, "t154_gis_native/" .. lib_name)
    end
    if type(moduleDirectory) == "string" and moduleDirectory ~= "" then
        candidates[#candidates + 1] = join_path(moduleDirectory, "3rd-modules/t154_gis_native/" .. lib_name)
    end
    -- sasl is absent when standalone luajit tools (PA-3 renderer, tests) load this module
    if sasl then
        candidates[#candidates + 1] = join_path(sasl.getProjectPath(), "3rd-modules/t154_gis_native/" .. lib_name)
    end
    return unique_paths(candidates)
end

local function vendor_candidates()
    local candidates = {}
    if ffi.os == "Windows" then
        if module_dir then
            candidates[#candidates + 1] = join_path(module_dir, "t154_gis_native/vendor/win64")
        end
        if type(moduleDirectory) == "string" and moduleDirectory ~= "" then
            candidates[#candidates + 1] = join_path(moduleDirectory, "3rd-modules/t154_gis_native/vendor/win64")
        end
        if sasl then
            candidates[#candidates + 1] = join_path(sasl.getProjectPath(), "3rd-modules/t154_gis_native/vendor/win64")
        end
    end
    return unique_paths(candidates)
end

local function ensureFFI()
    if ffi_loaded then
        return true
    end

    local ok, ffi_mod = pcall(require, "ffi")
    if not ok then
        load_error = "LuaJIT FFI is required for t154_gis_native: " .. tostring(ffi_mod)
        return false, load_error
    end

    ffi = ffi_mod
    ffi.cdef [[
        typedef struct t154_gis_view_state {
            int projection_type;
            double center_lat;
            double center_lon;
            double map_center_x;
            double map_center_y;
            double scale;
            double view_center_lat;
            double view_center_lon;
            double lat_range;
            double lon_range;
            double perspective_altitude_km;
            double grid_rotation_deg;
        } t154_gis_view_state;

        typedef struct t154_gis_navaid_record {
            int type;
            double lat;
            double lon;
            double alt;
            double freq;
            double heading;
            const char* id;
            const char* name;
            int has_dme;
        } t154_gis_navaid_record;

        typedef struct t154_gis_navaid_result {
            int type;
            double lat;
            double lon;
            double alt;
            double freq;
            double heading;
            int has_dme;
            char id[32];
            char name[128];
        } t154_gis_navaid_result;

        typedef struct t154_gis_navaid_screen_item {
            int type;
            double px;
            double py;
            double lat;
            double lon;
            double alt;
            double freq;
            double heading;
            int has_dme;
            char id[32];
            char name[128];
            char label[192];
        } t154_gis_navaid_screen_item;

        typedef struct t154_gis_span { int offset; int count; } t154_gis_span;
        typedef struct t154_gis_projected_point { double px; double py; } t154_gis_projected_point;
        typedef struct t154_gis_coord { double lon; double lat; } t154_gis_coord;
        typedef struct t154_gis_triangle { int a; int b; int c; } t154_gis_triangle;
        typedef struct t154_gis_triangle_mesh {
            int coord_count;
            t154_gis_coord* coords;
            int triangle_count;
            t154_gis_triangle* triangles;
        } t154_gis_triangle_mesh;
        typedef struct t154_gis_lod_summary {
            double min_range_km;
            int segment_count;
            int point_count;
        } t154_gis_lod_summary;
        typedef struct t154_gis_feature { int kind; int part_offset; int part_count; } t154_gis_feature;

        const char* t154_gis_version(void);
        t154_gis_triangle_mesh* t154_gis_triangulate_rings(const double* coords, const int* ring_offsets, const int* ring_counts, int ring_count);
        void t154_gis_free_triangle_mesh(t154_gis_triangle_mesh* mesh);
        typedef struct t154_gis_pavement_queue t154_gis_pavement_queue;
        typedef struct t154_gis_pavement_job t154_gis_pavement_job;
        t154_gis_pavement_queue* t154_gis_create_pavement_queue();
        void t154_gis_free_pavement_queue(t154_gis_pavement_queue*);
        t154_gis_pavement_job* t154_gis_submit_pavement(t154_gis_pavement_queue*,
            const double*, const int*, const int*, int, int);
        int t154_gis_poll_pavement(t154_gis_pavement_job*, t154_gis_triangle_mesh**);
        void t154_gis_free_pavement_job(t154_gis_pavement_job*);
        unsigned long long t154_gis_load_layer(const char* path_utf8, const char* object_name, int shared_lines, int use_lod);
        unsigned long long t154_gis_start_load_layer(const char* path_utf8, const char* object_name, int shared_lines, int use_lod);
        int t154_gis_poll_load_job(unsigned long long job_handle);
        unsigned long long t154_gis_finish_load_job(unsigned long long job_handle);
        void t154_gis_free_load_job(unsigned long long job_handle);
        void t154_gis_free_layer(unsigned long long handle);
        int t154_gis_select_lod(unsigned long long handle, double range_km);
        int t154_gis_layer_lod_count(unsigned long long handle);
        int t154_gis_layer_lod_summary(unsigned long long handle, int lod_index, t154_gis_lod_summary* out_summary);
        unsigned long long t154_gis_build_projected_cache_cdata(unsigned long long handle, int lod_index, const t154_gis_view_state* view, unsigned long long generation);
        unsigned long long t154_gis_start_projected_cache_cdata_job(unsigned long long handle, int lod_index, const t154_gis_view_state* view, unsigned long long generation);
        int t154_gis_poll_projected_cache_job(unsigned long long job_handle);
        unsigned long long t154_gis_finish_projected_cache_job(unsigned long long job_handle);
        void t154_gis_free_projected_cache_job(unsigned long long job_handle);
        void t154_gis_free_projected_cache(unsigned long long cache_handle);
        unsigned long long t154_gis_projected_cache_generation(unsigned long long cache_handle);
        int t154_gis_projected_cache_segment_count(unsigned long long cache_handle);
        const t154_gis_span* t154_gis_projected_cache_segments(unsigned long long cache_handle);
        const double* t154_gis_projected_cache_segment_coords(unsigned long long cache_handle);
        int t154_gis_projected_cache_outline_count(unsigned long long cache_handle);
        const t154_gis_span* t154_gis_projected_cache_outlines(unsigned long long cache_handle);
        const double* t154_gis_projected_cache_outline_coords(unsigned long long cache_handle);
        int t154_gis_projected_cache_triangle_count(unsigned long long cache_handle);
        const double* t154_gis_projected_cache_triangles(unsigned long long cache_handle);
        int t154_gis_projected_cache_rasterize_fill(unsigned long long cache_handle, double offset_x, double offset_y, unsigned char* rgba, int width, int height, int clear, int r, int g, int b, int a);
        int t154_gis_projected_cache_point_count(unsigned long long cache_handle);
        const t154_gis_projected_point* t154_gis_projected_cache_points(unsigned long long cache_handle);
        const char* t154_gis_projected_cache_point_property(unsigned long long cache_handle, int point_index, const char* key);
        unsigned long long t154_gis_query_features(const char* path_utf8, const char* object_name, double min_lat, double max_lat, double min_lon, double max_lon, const char* const* fields, int field_count);
        int t154_gis_feature_set_count(unsigned long long set_handle);
        const t154_gis_feature* t154_gis_feature_set_features(unsigned long long set_handle);
        const t154_gis_span* t154_gis_feature_set_parts(unsigned long long set_handle);
        const double* t154_gis_feature_set_coords(unsigned long long set_handle);
        const char* t154_gis_feature_set_property(unsigned long long set_handle, int feature_index, const char* key);
        void t154_gis_free_feature_set(unsigned long long set_handle);
        int t154_gis_rebuild_navaid_index(const t154_gis_navaid_record* records, int count);
        int t154_gis_query_navaids(double min_lat, double max_lat, double min_lon, double max_lon, const int* types, int type_count, t154_gis_navaid_result** out_records);
        int t154_gis_build_navaid_screen_cache(double min_lat, double max_lat, double min_lon, double max_lon, const int* types, int type_count, const t154_gis_view_state* view, t154_gis_navaid_screen_item** out_items);
        void t154_gis_free_navaid_results(t154_gis_navaid_result* records);
        int t154_gis_query_navaid_indices(double min_lat, double max_lat, double min_lon, double max_lon, const int* types, int type_count, int** out_indices);
        void t154_gis_free_navaid_indices(int* indices);
        void t154_gis_free_navaid_screen_items(t154_gis_navaid_screen_item* items);
        const char* t154_gis_get_last_error(void);

        int SetDllDirectoryA(const char* lpPathName);
    ]]

    ffi_loaded = true
    return true
end

local function current_error()
    if not lib then
        return load_error
    end
    local ptr = lib.t154_gis_get_last_error()
    if ptr == nil then
        return load_error
    end
    local text = ffi.string(ptr)
    if text == "" then
        return load_error
    end
    return text
end

local function set_windows_vendor_directory()
    if vendor_dir_set or ffi.os ~= "Windows" then
        return
    end
    local kernel32 = ffi.load("kernel32")
    for _, candidate in ipairs(vendor_candidates()) do
        if kernel32.SetDllDirectoryA(candidate) ~= 0 then
            vendor_dir_set = true
            return
        end
    end
end

local function ensureLib()
    local ok, err = ensureFFI()
    if not ok then
        return nil, err
    end
    if lib then
        return lib
    end
    if load_attempted then
        return nil, load_error or "t154_gis_native unavailable"
    end

    load_attempted = true
    set_windows_vendor_directory()

    local attempts = {}
    for _, candidate in ipairs(bridge_candidates()) do
        attempts[#attempts + 1] = normalize_slashes(candidate)
        local loaded_ok, loaded = pcall(ffi.load, candidate)
        if loaded_ok then
            lib = loaded
            load_error = nil
            return lib
        end
    end

    load_error = string.format(
        "failed to load t154_gis_native for %s; attempted: %s",
        tostring(ffi.os),
        table.concat(attempts, ", ")
    )
    return nil, load_error
end

function NativeGIS.init()
    local loaded, err = ensureLib()
    return loaded ~= nil, err
end

function NativeGIS.isAvailable()
    return ensureLib() ~= nil
end

function NativeGIS.version()
    local loaded = ensureLib()
    if not loaded then
        return nil
    end
    return ffi.string(loaded.t154_gis_version())
end

function NativeGIS.getLastError()
    return current_error()
end

local function unpackMesh(loaded, result_ptr)
    if result_ptr == nil then
        return nil, current_error() or "native triangulation failed"
    end
    local result = { valid = result_ptr.coord_count > 0 and result_ptr.triangle_count > 0, coords = {}, triangles = {} }
    for idx = 0, result_ptr.coord_count - 1 do
        local coord = result_ptr.coords[idx]
        result.coords[#result.coords + 1] = { tonumber(coord.lon), tonumber(coord.lat) }
    end
    for idx = 0, result_ptr.triangle_count - 1 do
        local triangle = result_ptr.triangles[idx]
        result.triangles[#result.triangles + 1] = {
            tonumber(triangle.a), tonumber(triangle.b), tonumber(triangle.c)
        }
    end
    loaded.t154_gis_free_triangle_mesh(result_ptr)
    if not result.valid then
        return nil, current_error() or "native triangulation failed"
    end
    return result
end

function NativeGIS.triangulateRings(rings, defer)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    if not rings or #rings < 1 then
        return nil, "missing polygon rings"
    end

    local total = 0
    local valid_rings = {}
    for _, ring in ipairs(rings) do
        if ring and #ring >= 3 then
            valid_rings[#valid_rings + 1] = ring
            total = total + #ring
        end
    end
    if #valid_rings < 1 or total < 3 then
        return nil, "missing valid polygon rings"
    end

    local coord_array = ffi.new("double[?]", total * 2)
    local offsets = ffi.new("int[?]", #valid_rings)
    local counts = ffi.new("int[?]", #valid_rings)

    local cursor = 0
    for ring_idx, ring in ipairs(valid_rings) do
        offsets[ring_idx - 1] = cursor
        counts[ring_idx - 1] = #ring
        for _, coord in ipairs(ring) do
            coord_array[cursor * 2] = coord[1] or 0
            coord_array[cursor * 2 + 1] = coord[2] or 0
            cursor = cursor + 1
        end
    end

    -- Deferred callers collect the result later in their pump coroutine.
    -- The worker owns copies of all inputs and never calls into Lua.
    if defer and pavement_queue == nil then
        -- Older installations can still use the synchronous entry point.
        local ok, queue = pcall(function() return loaded.t154_gis_create_pavement_queue() end)
        pavement_queue = ok and queue ~= nil and ffi.gc(queue, function(ptr)
            loaded.t154_gis_free_pavement_queue(ptr)
        end) or false
    end
    if defer and pavement_queue then
        local job = loaded.t154_gis_submit_pavement(pavement_queue, coord_array, offsets, counts, #valid_rings, total)
        if job ~= nil then
            ffi.gc(job, function(ptr) loaded.t154_gis_free_pavement_job(ptr) end)
            return function()
                local result = ffi.new("t154_gis_triangle_mesh*[1]")
                while loaded.t154_gis_poll_pavement(job, result) == 0 do coroutine.yield() end
                loaded.t154_gis_free_pavement_job(ffi.gc(job, nil))
                if result[0] ~= nil then return unpackMesh(loaded, result[0]) end
            end
        end
    end
    local result_ptr = loaded.t154_gis_triangulate_rings(coord_array, offsets, counts, #valid_rings)
    return unpackMesh(loaded, result_ptr)
end

local FEATURE_KINDS = { [1] = "point", [2] = "line", [3] = "polygon" }

-- Raw features of a vector source (any GDAL format) intersecting a lon/lat rectangle, for
-- callers that project geometry themselves. A rectangle past ±180° longitude wraps.
-- options: object_name (layer within the source), fields (attribute names to return).
-- Returns { { kind = "point"|"line"|"polygon", parts = { {lon, lat, lon, lat, ...}, ... },
--   props = { field = value } }, ... }; a polygon's first part is its exterior ring, the rest
-- are holes, and rings keep the source's closing point. Multi-geometries come split.
function NativeGIS.queryFeatures(path, bbox, options)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    options = options or {}
    local fields = options.fields or {}
    local c_fields = nil
    if #fields > 0 then
        c_fields = ffi.new("const char*[?]", #fields)
        for i, name in ipairs(fields) do c_fields[i - 1] = name end
    end
    local handle = loaded.t154_gis_query_features(
        normalize_slashes(path),
        options.object_name and tostring(options.object_name) or nil,
        bbox.minLat, bbox.maxLat, bbox.minLon, bbox.maxLon,
        c_fields, #fields
    )
    if tonumber(handle) == 0 then
        return nil, current_error() or "native feature query failed"
    end

    local out = {}
    local count = tonumber(loaded.t154_gis_feature_set_count(handle)) or 0
    if count > 0 then
        local features = loaded.t154_gis_feature_set_features(handle)
        local parts = loaded.t154_gis_feature_set_parts(handle)
        local coords = loaded.t154_gis_feature_set_coords(handle)
        for i = 0, count - 1 do
            local f = features[i]
            local feature = { kind = FEATURE_KINDS[f.kind], parts = {}, props = {} }
            for p = f.part_offset, f.part_offset + f.part_count - 1 do
                local span = parts[p]
                local pts = {}
                local base = span.offset * 2
                for k = 0, span.count * 2 - 1 do pts[k + 1] = coords[base + k] end
                feature.parts[#feature.parts + 1] = pts
            end
            for _, name in ipairs(fields) do
                local value = loaded.t154_gis_feature_set_property(handle, i, name)
                if value ~= nil then feature.props[name] = ffi.string(value) end
            end
            out[#out + 1] = feature
        end
    end
    loaded.t154_gis_free_feature_set(handle)
    return out
end

local function buildLayerSummary(loaded, handle)
    local summary = { lod_levels = {} }
    local count = tonumber(loaded.t154_gis_layer_lod_count(handle)) or 0
    for idx = 1, count do
        local lod = ffi.new("t154_gis_lod_summary[1]")
        if loaded.t154_gis_layer_lod_summary(handle, idx, lod) == 0 then
            return nil
        end
        summary.lod_levels[#summary.lod_levels + 1] = {
            min_range_km = tonumber(lod[0].min_range_km),
            segments = tonumber(lod[0].segment_count),
            points = tonumber(lod[0].point_count),
        }
    end
    return summary
end

function NativeGIS.loadLayer(path, options)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    options = options or {}
    local object_name = options.object_name
    local handle = loaded.t154_gis_load_layer(
        normalize_slashes(path),
        object_name and tostring(object_name) or nil,
        options.shared_lines == false and 0 or 1,
        options.use_lod and 1 or 0
    )
    if tonumber(handle) == 0 then
        return nil, current_error() or "native layer load failed"
    end

    local summary = buildLayerSummary(loaded, handle)
    if not summary then
        loaded.t154_gis_free_layer(handle)
        return nil, "native layer summary failed"
    end

    return {
        handle = handle,
        summary = summary,
    }
end

function NativeGIS.startLoadLayer(path, options)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    options = options or {}
    local object_name = options.object_name
    local job_handle = loaded.t154_gis_start_load_layer(
        normalize_slashes(path),
        object_name and tostring(object_name) or nil,
        options.shared_lines == false and 0 or 1,
        options.use_lod and 1 or 0
    )
    if tonumber(job_handle) == 0 then
        return nil, current_error() or "native layer load job start failed"
    end
    return {
        job_handle = job_handle,
    }
end

function NativeGIS.pollLoadLayer(job)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err, true
    end
    if not job or not job.job_handle then
        return nil, "missing native load job handle", true
    end

    local status = tonumber(loaded.t154_gis_poll_load_job(job.job_handle)) or -1
    if status == 0 then
        return nil, nil, false
    end
    if status < 0 then
        return nil, current_error() or "native load job polling failed", true
    end

    local handle = loaded.t154_gis_finish_load_job(job.job_handle)
    job.job_handle = nil
    if tonumber(handle) == 0 then
        return nil, current_error() or "native layer load job failed", true
    end

    local summary = buildLayerSummary(loaded, handle)
    if not summary then
        loaded.t154_gis_free_layer(handle)
        return nil, "native layer summary failed", true
    end

    return {
        handle = handle,
        summary = summary,
    }, nil, true
end

function NativeGIS.freeLoadJob(job)
    local loaded = ensureLib()
    if loaded and job and job.job_handle then
        loaded.t154_gis_free_load_job(job.job_handle)
        job.job_handle = nil
    end
end

function NativeGIS.freeLayer(layer)
    local loaded = ensureLib()
    if loaded and layer and layer.handle then
        loaded.t154_gis_free_layer(layer.handle)
    end
end

function NativeGIS.selectLod(layer, range_km)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    if not layer or not layer.handle then
        return nil, "missing native layer handle"
    end
    local idx = tonumber(loaded.t154_gis_select_lod(layer.handle, range_km or 0)) or 0
    if idx <= 0 then
        return nil, current_error() or "native LOD selection failed"
    end
    return idx
end

local function buildNativeView(view)
    view = view or {}

    local native_view = ffi.new("t154_gis_view_state")
    native_view.projection_type = view.projection_type_code or 0
    native_view.center_lat = view.center_lat or 0
    native_view.center_lon = view.center_lon or 0
    native_view.map_center_x = view.map_center_x or 0
    native_view.map_center_y = view.map_center_y or 0
    native_view.scale = view.scale or 1
    native_view.view_center_lat = view.view_center_lat or native_view.center_lat
    native_view.view_center_lon = view.view_center_lon or native_view.center_lon
    native_view.lat_range = view.lat_range or 180
    native_view.lon_range = view.lon_range or 360
    native_view.perspective_altitude_km = view.perspective_altitude_km or 35786
    native_view.grid_rotation_deg = view.grid_rotation_deg or 0
    return native_view
end

local function wrapProjectedCache(loaded, handle)
    if tonumber(handle) == 0 then
        return nil
    end
    local holder = ffi.new("unsigned long long[1]", handle)
    ffi.gc(holder, function(cache_holder)
        if lib and tonumber(cache_holder[0]) ~= 0 then
            lib.t154_gis_free_projected_cache(cache_holder[0])
        end
    end)
    return {
        valid = true,
        native = true,
        handle = holder,
        generation = tonumber(loaded.t154_gis_projected_cache_generation(handle)) or 0,
    }
end

local function projectedCacheHandle(cache)
    return cache and cache.handle and cache.handle[0] or nil
end

function NativeGIS.buildProjectedCache(layer, lod_idx, view)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    if not layer or not layer.handle then
        return nil, "missing native layer handle"
    end

    local native_view = buildNativeView(view)

    local handle = loaded.t154_gis_build_projected_cache_cdata(layer.handle, lod_idx or 1, native_view, 0)
    local cache = wrapProjectedCache(loaded, handle)
    if not cache then
        return nil, current_error() or "native projection cache failed"
    end
    return cache
end

function NativeGIS.startProjectedCacheJob(layer, lod_idx, view, generation)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    if not layer or not layer.handle then
        return nil, "missing native layer handle"
    end

    local native_view = buildNativeView(view)
    local job_handle = loaded.t154_gis_start_projected_cache_cdata_job(
        layer.handle,
        lod_idx or 1,
        native_view,
        generation or 0
    )
    if tonumber(job_handle) == 0 then
        return nil, current_error() or "native projected cache job start failed"
    end
    return {
        job_handle = job_handle,
        generation = generation or 0,
    }
end

function NativeGIS.pollJob(job)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err, true
    end
    if not job or not job.job_handle then
        return nil, "missing native job handle", true
    end

    local status = tonumber(loaded.t154_gis_poll_projected_cache_job(job.job_handle)) or -1
    if status == 0 then
        return nil, nil, false
    end
    if status < 0 then
        return nil, current_error() or "native projected cache job polling failed", true
    end
    return true, nil, true
end

function NativeGIS.finishProjectedCacheJob(job)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    if not job or not job.job_handle then
        return nil, "missing native job handle"
    end

    local handle = loaded.t154_gis_finish_projected_cache_job(job.job_handle)
    job.job_handle = nil
    local cache = wrapProjectedCache(loaded, handle)
    if not cache then
        return nil, current_error() or "native projected cache job failed"
    end
    return cache, nil, cache.generation
end

function NativeGIS.freeProjectedCacheJob(job)
    local loaded = ensureLib()
    if loaded and job and job.job_handle then
        loaded.t154_gis_free_projected_cache_job(job.job_handle)
        job.job_handle = nil
    end
end

function NativeGIS.getProjectedCacheArrays(cache)
    local loaded, err = ensureLib()
    local handle = projectedCacheHandle(cache)
    if not loaded or not handle then
        return nil, err or "missing native projected cache handle"
    end
    return {
        segment_count = tonumber(loaded.t154_gis_projected_cache_segment_count(handle)) or 0,
        segments = loaded.t154_gis_projected_cache_segments(handle),
        segment_coords = loaded.t154_gis_projected_cache_segment_coords(handle),
        outline_count = tonumber(loaded.t154_gis_projected_cache_outline_count(handle)) or 0,
        outlines = loaded.t154_gis_projected_cache_outlines(handle),
        outline_coords = loaded.t154_gis_projected_cache_outline_coords(handle),
        triangle_count = tonumber(loaded.t154_gis_projected_cache_triangle_count(handle)) or 0,
        triangles = loaded.t154_gis_projected_cache_triangles(handle),
        point_count = tonumber(loaded.t154_gis_projected_cache_point_count(handle)) or 0,
        points = loaded.t154_gis_projected_cache_points(handle),
    }
end

-- True when the loaded DLL exports t154_gis_projected_cache_rasterize_fill (older builds do not).
function NativeGIS.hasRasterizeFill()
    local loaded = ensureLib()
    if not loaded then
        return false
    end
    if has_rasterize_fill == nil then
        has_rasterize_fill = pcall(function()
            return loaded.t154_gis_projected_cache_rasterize_fill ~= nil
        end)
    end
    return has_rasterize_fill
end

-- Fills the cache's triangles (translated by offset_x/y) into a width x height RGBA8 buffer
-- (pointer, e.g. from sasl.gl.getTextureDataPointer; row 0 = bottom) with one colour
-- ({r, g, b[, a]}, 0..1). clear zeroes the buffer first. Returns the triangles drawn.
function NativeGIS.rasterizeProjectedCacheFill(cache, offset_x, offset_y, buffer, width, height, clear, color)
    local handle = projectedCacheHandle(cache)
    if not handle or not buffer or not NativeGIS.hasRasterizeFill() then
        return nil, "native fill rasterizer unavailable"
    end
    local function byte(v) return math.floor((tonumber(v) or 0) * 255 + 0.5) end
    local count = lib.t154_gis_projected_cache_rasterize_fill(handle, offset_x or 0, offset_y or 0,
        ffi.cast("unsigned char*", buffer), width, height, clear and 1 or 0,
        byte(color[1]), byte(color[2]), byte(color[3]), byte(color[4] or 1))
    if count < 0 then
        return nil, current_error() or "native fill rasterize failed"
    end
    return count
end

function NativeGIS.getProjectedCachePointProperty(cache, point_idx, key)
    local loaded = ensureLib()
    local handle = projectedCacheHandle(cache)
    if not loaded or not handle or not key then
        return nil
    end
    local ptr = loaded.t154_gis_projected_cache_point_property(handle, point_idx or 0, tostring(key))
    return ptr ~= nil and ffi.string(ptr) or nil
end

local function buildTypeArray(types)
    if not types or #types == 0 then
        return nil, 0
    end
    local arr = ffi.new("int[?]", #types)
    for i, nav_type in ipairs(types) do
        arr[i - 1] = tonumber(nav_type) or 0
    end
    return arr, #types
end

function NativeGIS.rebuildNavaidIndex(records)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    records = records or {}
    local native_records = ffi.new("t154_gis_navaid_record[?]", #records)
    local string_refs = {}
    for i, nav in ipairs(records) do
        local rec = native_records[i - 1]
        rec.type = tonumber(nav.type) or 0
        rec.lat = tonumber(nav.lat) or 0
        rec.lon = tonumber(nav.lon) or 0
        rec.alt = tonumber(nav.alt) or 0
        rec.freq = tonumber(nav.freq) or 0
        rec.heading = tonumber(nav.heading) or 0
        string_refs[#string_refs + 1] = tostring(nav.id or "")
        rec.id = string_refs[#string_refs]
        string_refs[#string_refs + 1] = tostring(nav.name or "")
        rec.name = string_refs[#string_refs]
        rec.has_dme = nav.hasDME and 1 or 0
    end

    local count = tonumber(loaded.t154_gis_rebuild_navaid_index(native_records, #records)) or 0
    if count <= 0 and #records > 0 then
        navaid_index_records = nil
        return nil, current_error() or "native navaid index rebuild failed"
    end
    navaid_index_records = records
    return count
end

-- True when the loaded DLL exports the index query (older builds do not).
local function navaidIndexQueryAvailable(loaded)
    if has_navaid_index_query == nil then
        has_navaid_index_query = pcall(function()
            return loaded.t154_gis_query_navaid_indices ~= nil and loaded.t154_gis_free_navaid_indices ~= nil
        end)
    end
    return has_navaid_index_query
end

-- Navaids inside the box, as the record tables passed to rebuildNavaidIndex (same
-- fields: type, lat, lon, alt, freq, heading, id, name, hasDME). They are shared with
-- the caller's record array and between queries, so treat them as read-only. With an
-- older DLL this falls back to copying each result out of native memory, which costs
-- ~8 ms per 7k records against <1 ms here.
function NativeGIS.queryNavaids(min_lat, max_lat, min_lon, max_lon, types)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    local type_arr, type_count = buildTypeArray(types)

    local index_records = navaid_index_records
    if index_records and navaidIndexQueryAvailable(loaded) then
        local out_indices = ffi.new("int*[1]")
        local count = tonumber(loaded.t154_gis_query_navaid_indices(
            min_lat or 0, max_lat or 0, min_lon or -180, max_lon or 180, type_arr, type_count, out_indices)) or 0
        if count < 0 then
            return nil, current_error() or "native navaid query failed"
        end
        local indices = out_indices[0]
        local out = {}
        if count > 0 and indices ~= nil then
            for i = 0, count - 1 do
                out[i + 1] = index_records[indices[i] + 1]
            end
            loaded.t154_gis_free_navaid_indices(indices)
        end
        return out
    end

    local out_records = ffi.new("t154_gis_navaid_result*[1]")
    local count = tonumber(loaded.t154_gis_query_navaids(
        min_lat or 0, max_lat or 0, min_lon or -180, max_lon or 180, type_arr, type_count, out_records)) or 0
    if count < 0 then
        return nil, current_error() or "native navaid query failed"
    end
    local records = out_records[0]
    if count == 0 or records == nil then
        return {}
    end
    local out = {}
    for i = 0, count - 1 do
        local rec = records[i]
        out[#out + 1] = {
            type = tonumber(rec.type) or 0,
            lat = tonumber(rec.lat) or 0,
            lon = tonumber(rec.lon) or 0,
            alt = tonumber(rec.alt) or 0,
            freq = tonumber(rec.freq) or 0,
            heading = tonumber(rec.heading) or 0,
            id = ffi.string(rec.id),
            name = ffi.string(rec.name),
            hasDME = rec.has_dme ~= 0,
        }
    end
    loaded.t154_gis_free_navaid_results(records)
    return out
end

function NativeGIS.buildNavaidScreenCache(min_lat, max_lat, min_lon, max_lon, types, view)
    local loaded, err = ensureLib()
    if not loaded then
        return nil, err
    end
    local type_arr, type_count = buildTypeArray(types)
    local native_view = buildNativeView(view)
    local out_items = ffi.new("t154_gis_navaid_screen_item*[1]")
    local count = tonumber(loaded.t154_gis_build_navaid_screen_cache(
        min_lat or -90, max_lat or 90, min_lon or -180, max_lon or 180, type_arr, type_count, native_view, out_items)) or 0
    if count < 0 then
        return nil, current_error() or "native navaid screen cache failed"
    end
    local items = out_items[0]
    local result = {
        valid = true,
        layers = {},
    }
    if count == 0 or items == nil then
        return result
    end
    for i = 0, count - 1 do
        local item = items[i]
        local layer_type = tonumber(item.type) or 0
        local layer = result.layers[layer_type]
        if not layer then
            layer = {
                type = layer_type,
                items = {},
            }
            result.layers[layer_type] = layer
        end
        local nav = {
            type = layer_type,
            lat = tonumber(item.lat) or 0,
            lon = tonumber(item.lon) or 0,
            alt = tonumber(item.alt) or 0,
            freq = tonumber(item.freq) or 0,
            heading = tonumber(item.heading) or 0,
            id = ffi.string(item.id),
            name = ffi.string(item.name),
            hasDME = item.has_dme ~= 0,
        }
        layer.items[#layer.items + 1] = {
            px = tonumber(item.px) or 0,
            py = tonumber(item.py) or 0,
            lat = nav.lat,
            lon = nav.lon,
            id = nav.id,
            type = layer_type,
            label = ffi.string(item.label),
            nav = nav,
        }
    end
    loaded.t154_gis_free_navaid_screen_items(items)
    return result
end

return NativeGIS
