-- Shared X-Plane scenery data path discovery.
-- Custom Scenery entries are returned before Global Scenery so custom airport
-- definitions override stock airport data.

local M = {}
local logged_custom_paths = false
local logged_apt_order = false

local function normalizePath(path)
    return string.gsub(path or "", "\\", "/")
end

local function trim(text)
    return (text or ""):match("^%s*(.-)%s*$")
end

local function joinPath(base, leaf)
    base = normalizePath(base or "")
    leaf = normalizePath(leaf or "")
    if base == "" then
        return leaf
    end
    if string.sub(base, -1) == "/" then
        return base .. leaf
    end
    return base .. "/" .. leaf
end

local function fileExists(path)
    local file = io.open(path, "rb")
    if not file then
        return false
    end
    file:close()
    return true
end

local function addUnique(list, seen, path)
    path = normalizePath(path)
    if path ~= "" and fileExists(path) and not seen[path] then
        seen[path] = true
        list[#list + 1] = path
    end
end

local function logPathList(title, paths)
    sasl.logInfo(title .. " (" .. tostring(#(paths or {})) .. ")")
    for index, path in ipairs(paths or {}) do
        sasl.logInfo(string.format("  %02d: %s", index, tostring(path)))
    end
end

local function getXPlanePath()
    return normalizePath(sasl.getXPlanePath())
end

local function customAptPathForPack(root, pack_path)
    pack_path = normalizePath(trim(pack_path))
    pack_path = string.gsub(pack_path, "/+$", "")
    if pack_path == "" then
        return nil
    end

    if string.match(pack_path, "^Custom Scenery/") then
        return joinPath(root, joinPath(pack_path, "Earth nav data/apt.dat"))
    end

    return nil
end

local function addSceneryPacksIniAptPaths(paths, seen)
    local root = getXPlanePath()
    local ini_path = joinPath(root, "Custom Scenery/scenery_packs.ini")
    local file = io.open(ini_path, "r")
    if not file then
        return
    end

    for line in file:lines() do
        local pack_path = line:match("^%s*SCENERY_PACK%s+(.+)%s*$")
        if pack_path then
            addUnique(paths, seen, customAptPathForPack(root, pack_path))
        end
    end

    file:close()
end

local function addDirectCustomAptPaths(paths, seen)
    local root = getXPlanePath()
    local custom_root = joinPath(root, "Custom Scenery")
    local files = sasl.listFiles("Custom Scenery/", false)
    if not files then
        return
    end

    for _, entry in ipairs(files) do
        if entry and entry.type == "directory" and entry.name and entry.name ~= "." and entry.name ~= ".." then
            addUnique(paths, seen, joinPath(custom_root, joinPath(entry.name, "Earth nav data/apt.dat")))
        end
    end
end

function M.getGlobalAptDatPath()
    return joinPath(getXPlanePath(), "Global Scenery/Global Airports/Earth nav data/apt.dat")
end

function M.getCustomAptDatPaths()
    local paths = {}
    local seen = {}

    addSceneryPacksIniAptPaths(paths, seen)
    addDirectCustomAptPaths(paths, seen)

    if not logged_custom_paths then
        logged_custom_paths = true
        logPathList("FPLN Map: Custom Scenery apt.dat files found", paths)
    end

    return paths
end

function M.getAptDatPaths()
    local paths = M.getCustomAptDatPaths()
    local seen = {}
    for _, path in ipairs(paths) do
        seen[path] = true
    end
    addUnique(paths, seen, M.getGlobalAptDatPath())

    if not logged_apt_order then
        logged_apt_order = true
        logPathList("FPLN Map: airport apt.dat load order", paths)
    end

    return paths
end

function M.fileExists(path)
    return fileExists(path)
end

return M
