local AptDat = {}

local module_source = debug.getinfo(1, "S").source or ""
local module_path = string.sub(module_source, 1, 1) == "@" and string.sub(module_source, 2) or nil
local module_dir = module_path and string.match(module_path, "^(.*)[/\\][^/\\]+$") or nil

local ffi = nil
local lib = nil
local fallback_lookup = nil
local ffi_loaded = false
local load_attempted = false
local load_error = nil
local bridge_status_names = {
    [0] = "idle",
    [1] = "building",
    [2] = "ready",
    [3] = "error",
}
local lookup_status_names = {
    [0] = "ok",
    [1] = "pending",
    [2] = "not_found",
    [3] = "error",
}

local function normalize_slashes(path)
    return string.gsub(path or "", "\\", "/")
end

local function encode_path_argument(path_or_paths)
    if type(path_or_paths) == "table" then
        local paths = {}
        for _, path in ipairs(path_or_paths) do
            local normalized = normalize_slashes(path)
            if normalized ~= "" then
                paths[#paths + 1] = normalized
            end
        end
        return table.concat(paths, "\n")
    end
    return normalize_slashes(path_or_paths)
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
    if not ffi then
        return nil
    end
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
        candidates[#candidates + 1] = join_path(module_dir, "apt_dat_bridge/" .. lib_name)
    end
    if type(moduleDirectory) == "string" and moduleDirectory ~= "" then
        candidates[#candidates + 1] = join_path(moduleDirectory, "3rd-modules/apt_dat_bridge/" .. lib_name)
    end
    if type(sasl) == "table" and type(sasl.getProjectPath) == "function" then
        candidates[#candidates + 1] = join_path(sasl.getProjectPath(), "3rd-modules/apt_dat_bridge/" .. lib_name)
    end
    return unique_paths(candidates)
end

local function ensureFFI()
    if ffi_loaded then
        return
    end

    local ok, ffi_mod = pcall(require, "ffi")
    if not ok then
        error("LuaJIT FFI is required for the native apt.dat bridge: " .. tostring(ffi_mod), 2)
    end

    ffi = ffi_mod
    ffi.cdef [[
        int apt_dat_begin_prewarm(const char* path_utf8);
        int apt_dat_get_status(void);
        const char* apt_dat_get_status_detail(void);
        const char* apt_dat_get_airport_block(const char* icao);
        const char* apt_dat_get_fallback_block(const char* icao);
        int apt_dat_get_last_lookup_status(void);
        void apt_dat_invalidate(void);
        void apt_dat_free_string(const char* ptr);
    ]]

    ffi_loaded = true
end

local function ensureLib()
    ensureFFI()
    if lib then
        return lib
    end
    if load_attempted then
        error(load_error or "native apt.dat bridge unavailable", 2)
    end

    load_attempted = true

    local attempts = {}
    for _, candidate in ipairs(bridge_candidates()) do
        attempts[#attempts + 1] = normalize_slashes(candidate)
        local ok, loaded = pcall(ffi.load, candidate)
        if ok then
            lib = loaded
            -- A SASL reload can leave the previous bridge mapped until restart.
            local supported, lookup = pcall(function() return loaded.apt_dat_get_fallback_block end)
            if supported then fallback_lookup = lookup end
            load_error = nil
            return lib
        end
    end

    load_error = string.format(
        "failed to load native apt.dat bridge for %s; attempted: %s",
        tostring(ffi.os),
        table.concat(attempts, ", ")
    )
    error(load_error, 2)
end

local function resolveDefaultPath(path_or_nil)
    if path_or_nil and path_or_nil ~= "" then
        return encode_path_argument(path_or_nil)
    end
    return normalize_slashes(sasl.getXPlanePath() .. "/Global Scenery/Global Airports/Earth nav data/apt.dat")
end

local function currentStatusDetail()
    if not lib then
        return load_error
    end
    local detail_ptr = lib.apt_dat_get_status_detail()
    if detail_ptr == nil then
        return nil
    end
    return ffi.string(detail_ptr)
end

function AptDat.beginPrewarm(path_or_nil)
    local ok, loaded = pcall(ensureLib)
    if not ok then
        load_error = tostring(loaded)
        return false, load_error
    end

    local path = resolveDefaultPath(path_or_nil)
    local result = loaded.apt_dat_begin_prewarm(path)
    if result == 0 then
        return false, currentStatusDetail() or "begin_prewarm_failed"
    end
    return true
end

function AptDat.getStatus()
    local ok, loaded = pcall(ensureLib)
    if not ok then
        load_error = tostring(loaded)
        return "error", load_error
    end

    local status_code = tonumber(loaded.apt_dat_get_status()) or 3
    local detail = currentStatusDetail()
    return bridge_status_names[status_code] or "error", detail
end

function AptDat.hasFallbackLookup()
    return fallback_lookup ~= nil
end

function AptDat.getAirportBlock(icao, fallback)
    if not icao or icao == "" then
        return nil, "not_found"
    end

    local ok, loaded = pcall(ensureLib)
    if not ok then
        load_error = tostring(loaded)
        return nil, "error"
    end

    if fallback and not fallback_lookup then return nil, "not_found" end
    local lookup = fallback and fallback_lookup or loaded.apt_dat_get_airport_block
    local ptr = lookup(string.upper(icao))
    if ptr ~= nil then
        local text = ffi.string(ptr)
        loaded.apt_dat_free_string(ptr)
        return text
    end

    local lookup_code = tonumber(loaded.apt_dat_get_last_lookup_status()) or 3
    return nil, lookup_status_names[lookup_code] or "error"
end

function AptDat.invalidate()
    local ok, loaded = pcall(ensureLib)
    if not ok then
        load_error = tostring(loaded)
        return false, load_error
    end
    loaded.apt_dat_invalidate()
    return true
end

return AptDat
