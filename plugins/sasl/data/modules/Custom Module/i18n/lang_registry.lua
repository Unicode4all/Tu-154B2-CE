local Registry = {}

local LANGUAGE_DIR = "Custom Module/i18n/lang"
local cached_catalog = nil
local cached_map = nil

local function deep_copy(value)
    if type(value) ~= "table" then
        return value
    end

    local copy = {}
    for key, nested in pairs(value) do
        copy[key] = deep_copy(nested)
    end
    return copy
end

local function trim(value)
    if type(value) ~= "string" then
        return nil
    end
    return string.match(value, "^%s*(.-)%s*$")
end

local function language_module_dir()
    if moduleDirectory ~= "" then
        return string.gsub(moduleDirectory .. "/" .. LANGUAGE_DIR, "\\", "/")
    end
    return string.gsub("plugins/sasl/data/modules/" .. LANGUAGE_DIR, "\\", "/")
end

local function language_module_path(file_name)
    return language_module_dir() .. "/" .. tostring(file_name or "")
end

local function language_module_request_path(file_name)
    return "i18n/lang/" .. tostring(file_name or "")
end

local function language_code_from_filename(file_name)
    if type(file_name) ~= "string" then
        return nil
    end
    return string.match(string.lower(file_name), "^(.-)%.lua$")
end

local function discover_catalog()
    if cached_catalog and cached_map then
        return cached_catalog, cached_map
    end

    local catalog = {}
    local map = {}
    local entries = sasl.listFiles(language_module_dir(), false)
    for _, entry in ipairs(entries) do
        local file_name = entry.name
        local entry_type = entry.type
        local file_code = language_code_from_filename(file_name)
        if file_code and (entry_type == nil or entry_type == "file") then
            local language_module = request(language_module_request_path(file_name), false)
            local meta = language_module._meta or {}
            local code = type(meta.code) == "string" and string.lower(meta.code) or file_code
            local name = type(meta.name) == "string" and meta.name or code
            if not map[code] then
                local descriptor = {
                    code = code,
                    name = name,
                    file_name = file_name,
                }
                catalog[#catalog + 1] = descriptor
                map[code] = descriptor
            end
        end
    end

    table.sort(catalog, function(left, right)
        return tostring(left.code) < tostring(right.code)
    end)
    cached_catalog = catalog
    cached_map = map
    return cached_catalog, cached_map
end

function Registry.get_catalog()
    local catalog = discover_catalog()
    return deep_copy(catalog)
end

function Registry.get_language_display_name(code)
    local _, map = discover_catalog()
    local normalized = type(code) == "string" and string.lower(code) or nil
    local descriptor = normalized and map[normalized] or nil
    if descriptor and descriptor.name then
        return descriptor.name
    end
    return normalized or "en"
end

function Registry.normalize_language_code(value, fallback)
    local _, map = discover_catalog()
    local normalized = string.lower(trim(value) or "")
    if normalized ~= "" and map[normalized] then
        return normalized
    end
    return fallback or "en"
end

function Registry.load_language_module(code)
    local _, map = discover_catalog()
    local normalized = type(code) == "string" and string.lower(code) or nil
    local descriptor = normalized and map[normalized] or nil
    if not descriptor or not descriptor.file_name then
        return nil
    end

    return request(language_module_request_path(descriptor.file_name), false)
end

return Registry
