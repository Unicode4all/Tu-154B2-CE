--[[
    Headless SASL shim for rendering PA-3 scrolls outside X-Plane.

    Provides just enough of the SASL global environment (properties, include/request,
    sasl.* logging and paths, nav API stubs) for moving_map.lua to load, and replaces
    sasl.gl with a recorder that turns 2D draw calls into SVG primitives.

    Coordinates are recorded in SASL space (origin bottom-left, y up) and flipped when
    the SVG is written, so the output reads top-to-bottom like the scroll does in the window.
]]

local M = {}

local function fmt(v)
    return string.format("%.2f", v):gsub("%.?0+$", "")
end

local function xmlEscape(s)
    return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function rgba(color)
    color = color or { 1, 1, 1, 1 }
    local r = math.floor(math.max(0, math.min(1, color[1] or 1)) * 255 + 0.5)
    local g = math.floor(math.max(0, math.min(1, color[2] or 1)) * 255 + 0.5)
    local b = math.floor(math.max(0, math.min(1, color[3] or 1)) * 255 + 0.5)
    return string.format("#%02x%02x%02x", r, g, b), color[4] or 1
end

--------------------------------------------------------------------------------
-- SVG recorder
--------------------------------------------------------------------------------

local Recorder = {}
Recorder.__index = Recorder

-- Code point -> advance (em) for the chart font, so measured text matches the sim
function M.setTextWidths(widths)
    Recorder.isocpeurWidths = widths
end

function M.newRecorder()
    return setmetatable({
        items = {},
        fonts = {},       -- id -> { family, path }
        clips = {},       -- list of clip rects in SASL space
        currentClip = nil,
        lineWidth = 1,
        lineStack = {},
        transform = { tx = 0, ty = 0, sx = 1, sy = 1 },
        transformStack = {},
        recording = false,
        minY = math.huge,
        maxY = -math.huge,
        stats = { line = 0, text = 0, rect = 0, circle = 0, other = 0 },
    }, Recorder)
end

function Recorder:pt(x, y)
    local t = self.transform
    return x * t.sx + t.tx, y * t.sy + t.ty
end

function Recorder:track(y)
    if y < self.minY then self.minY = y end
    if y > self.maxY then self.maxY = y end
end

function Recorder:push(item, kind)
    if not self.recording then return end
    item.clip = self.currentClip
    self.items[#self.items + 1] = item
    self.stats[kind] = (self.stats[kind] or 0) + 1
end

function Recorder:line(x1, y1, x2, y2, color, width)
    local ax, ay = self:pt(x1, y1)
    local bx, by = self:pt(x2, y2)
    self:track(ay); self:track(by)
    self:push({ k = "line", x1 = ax, y1 = ay, x2 = bx, y2 = by, color = color, w = width or self.lineWidth }, "line")
end

function Recorder:rect(x, y, w, h, color, filled)
    local ax, ay = self:pt(x, y)
    local bx, by = self:pt(x + w, y + h)
    self:track(ay); self:track(by)
    self:push({
        k = "rect", x = math.min(ax, bx), y = math.min(ay, by), w = math.abs(bx - ax), h = math.abs(by - ay),
        color = color, filled = filled, lw = self.lineWidth
    }, "rect")
end

function Recorder:circle(x, y, r, filled, color)
    local cx, cy = self:pt(x, y)
    local rr = r * math.abs(self.transform.sx)
    self:track(cy - rr); self:track(cy + rr)
    self:push({ k = "circle", x = cx, y = cy, r = rr, filled = filled, color = color, lw = self.lineWidth }, "circle")
end

function Recorder:poly(points, color, filled)
    local pts = {}
    for i = 1, #points, 2 do
        local px, py = self:pt(points[i], points[i + 1])
        self:track(py)
        pts[#pts + 1] = px
        pts[#pts + 1] = py
    end
    self:push({ k = "poly", pts = pts, color = color, filled = filled, lw = self.lineWidth }, "other")
end

function Recorder:text(font, x, y, text, size, bold, italic, align, color, angle)
    if text == nil or text == "" then return end
    local ax, ay = self:pt(x, y)
    local sz = size * math.abs(self.transform.sy)
    self:track(ay); self:track(ay + sz)
    self:push({
        k = "text", x = ax, y = ay, text = tostring(text), size = sz, bold = bold, italic = italic,
        align = align, color = color, font = font, angle = angle
    }, "text")
end

-- Rough glyph metrics: ISOCPEUR is a narrow technical face, ~0.5 em average advance.
-- morse.ttf glyphs are 1.25-1.9 em wide bars, its space 0.625 em.
function Recorder:measure(text, size, font)
    text = tostring(text or "")
    local f = self.fonts[font]
    if f and f.family == "morse" then
        local _, spaces = text:gsub(" ", "")
        return ((#text - spaces) * 1.6 + spaces * 0.625) * size, size
    end
    -- ISOCPEUR advance widths (isocpeur_widths.lua, from the TTF), decoding UTF-8;
    -- 0.5 em for anything not in the table
    local widths = Recorder.isocpeurWidths
    local w = 0
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local c = ch:byte(1)
        if c >= 0xF0 then
            c = (c % 8) * 262144 + (ch:byte(2) % 64) * 4096 + (ch:byte(3) % 64) * 64 + ch:byte(4) % 64
        elseif c >= 0xE0 then
            c = (c % 16) * 4096 + (ch:byte(2) % 64) * 64 + ch:byte(3) % 64
        elseif c >= 0xC0 then
            c = (c % 32) * 64 + ch:byte(2) % 64
        end
        w = w + (widths and widths[c] or 0.5)
    end
    return w * size, size
end

function Recorder:writeSVG(path, opts)
    opts = opts or {}
    local top = opts.maxY or self.maxY
    local bottom = opts.minY or math.min(self.minY, 0)
    local width = opts.width or 2048
    local height = math.max(1, top - bottom)
    local function Y(y) return top - y end

    local out = {}
    local function w(s) out[#out + 1] = s end
    w(string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">',
        width, math.ceil(height), width, math.ceil(height)))
    w("<style>")
    for id, f in pairs(self.fonts) do
        w(string.format("@font-face{font-family:'%s';src:url('%s');}", f.family, f.url))
    end
    w("text{white-space:pre}</style>")
    w(string.format('<rect x="0" y="0" width="%d" height="%d" fill="#ffffff"/>', width, math.ceil(height)))

    -- Clip paths
    local clipIds = {}
    w("<defs>")
    for i, c in ipairs(self.clips) do
        clipIds[c] = "c" .. i
        w(string.format('<clipPath id="c%d"><rect x="%s" y="%s" width="%s" height="%s"/></clipPath>', i,
            fmt(c.x), fmt(Y(c.y + c.h)), fmt(c.w), fmt(c.h)))
    end
    w("</defs>")

    local openClip = nil
    for _, it in ipairs(self.items) do
        if it.clip ~= openClip then
            if openClip then w("</g>") end
            if it.clip then w(string.format('<g clip-path="url(#%s)">', clipIds[it.clip])) end
            openClip = it.clip
        end
        local col, a = rgba(it.color)
        local op = a < 1 and string.format(' opacity="%s"', fmt(a)) or ""
        if it.k == "line" then
            w(string.format('<line x1="%s" y1="%s" x2="%s" y2="%s" stroke="%s" stroke-width="%s"%s/>',
                fmt(it.x1), fmt(Y(it.y1)), fmt(it.x2), fmt(Y(it.y2)), col, fmt(it.w), op))
        elseif it.k == "rect" then
            local paint = it.filled and string.format('fill="%s"', col)
                or string.format('fill="none" stroke="%s" stroke-width="%s"', col, fmt(it.lw))
            w(string.format('<rect x="%s" y="%s" width="%s" height="%s" %s%s/>',
                fmt(it.x), fmt(Y(it.y + it.h)), fmt(it.w), fmt(it.h), paint, op))
        elseif it.k == "circle" then
            local paint = it.filled and string.format('fill="%s"', col)
                or string.format('fill="none" stroke="%s" stroke-width="%s"', col, fmt(it.lw))
            w(string.format('<circle cx="%s" cy="%s" r="%s" %s%s/>', fmt(it.x), fmt(Y(it.y)), fmt(it.r), paint, op))
        elseif it.k == "poly" then
            local pts = {}
            for i = 1, #it.pts, 2 do
                pts[#pts + 1] = fmt(it.pts[i]) .. "," .. fmt(Y(it.pts[i + 1]))
            end
            local paint = it.filled and string.format('fill="%s"', col)
                or string.format('fill="none" stroke="%s" stroke-width="%s"', col, fmt(it.lw))
            w(string.format('<polygon points="%s" %s%s/>', table.concat(pts, " "), paint, op))
        elseif it.k == "text" then
            local anchor = (it.align == TEXT_ALIGN_CENTER and "middle") or (it.align == TEXT_ALIGN_RIGHT and "end") or
                "start"
            local f = self.fonts[it.font]
            local family = f and ("'" .. f.family .. "', ") or ""
            w(string.format(
                '<text x="%s" y="%s"%s font-family="%sISOCPEUR, Arial Narrow, sans-serif" font-size="%s" text-anchor="%s" fill="%s"%s%s%s>%s</text>',
                fmt(it.x), fmt(Y(it.y)),
                -- SASL turns clockwise with y up; after the flip that is SVG's clockwise too
                (it.angle and it.angle ~= 0) and string.format(' transform="rotate(%s %s %s)"', fmt(it.angle),
                    fmt(it.x), fmt(Y(it.y))) or "",
                family, fmt(it.size), anchor, col,
                it.bold and ' font-weight="bold"' or "", it.italic and ' font-style="italic"' or "", op,
                xmlEscape(it.text)))
        end
    end
    if openClip then w("</g>") end
    w("</svg>")

    local f = assert(io.open(path, "wb"))
    f:write(table.concat(out, "\n"))
    f:close()
    return width, height
end

--------------------------------------------------------------------------------
-- Magnetic variation from the aircraft's mag_dec.dat (5 degree grid, east positive there;
-- sasl.getMagneticVariation below returns it west positive like X-Plane)
--------------------------------------------------------------------------------

local function loadMagGrid(path)
    local grid = {}
    local f = io.open(path, "r")
    if not f then return nil end
    for line in f:lines() do
        local _, lat, lon, _, dec = line:match("^([^,]+),([^,]+),([^,]+),([^,]+),([^,]+)")
        if lat then
            lat, lon = tonumber(lat), tonumber(lon)
            grid[lat] = grid[lat] or {}
            grid[lat][lon] = tonumber(dec)
        end
    end
    f:close()
    return grid
end

local function magAt(grid, lat, lon)
    if not grid then return 0 end
    -- Grid rows: -89, -85, -80 ... 85, 89; columns -180..180 step 5
    local function row(v)
        if v <= -85 then return -89, -85 end
        if v >= 85 then return 85, 89 end
        local lo = math.floor(v / 5) * 5
        return lo, lo + 5
    end
    local la0, la1 = row(lat)
    local lo0 = math.floor(lon / 5) * 5
    local lo1 = lo0 + 5
    local function g(a, o)
        local r = grid[a]
        if not r then return 0 end
        return r[o] or r[o - 360] or r[o + 360] or 0
    end
    local tlat = (la1 == la0) and 0 or (lat - la0) / (la1 - la0)
    local tlon = (lon - lo0) / 5
    local v0 = g(la0, lo0) + (g(la0, lo1) - g(la0, lo0)) * tlon
    local v1 = g(la1, lo0) + (g(la1, lo1) - g(la1, lo0)) * tlon
    return v0 + (v1 - v0) * tlat
end

--------------------------------------------------------------------------------
-- Global environment
--------------------------------------------------------------------------------

-- opts: moduleRoot (".../Custom Module/"), aircraftPath, xplanePath, log (bool)
function M.install(opts)
    local root = opts.moduleRoot
    local rec = M.newRecorder()
    M.recorder = rec

    package.path = root .. "?.lua;" .. root .. "../3rd-modules/?.lua;" .. package.path
    -- Native helpers used only by scroll export / custom scrolls
    package.preload["stb_stitch"] = function()
        return setmetatable({}, { __index = function() return function() end end })
    end

    -- Properties --------------------------------------------------------------
    local store = {}
    local function newProp(name, default)
        if name and store[name] then return store[name] end
        local p = { name = name, value = default }
        if name then store[name] = p end
        return p
    end
    _G.globalPropertyf = function(name) return newProp(name, 0) end
    _G.globalPropertyi = globalPropertyf
    _G.globalPropertyd = globalPropertyf
    _G.globalPropertys = function(name) return newProp(name, "") end
    _G.globalPropertyfa = function(name) return newProp(name, {}) end
    _G.globalPropertyia = globalPropertyfa
    _G.createGlobalPropertyf = function(name, v) local p = newProp(name, 0); p.value = v or p.value; return p end
    _G.createGlobalPropertyi = createGlobalPropertyf
    _G.createGlobalPropertyd = createGlobalPropertyf
    _G.createGlobalPropertys = function(name, v) local p = newProp(name, ""); p.value = v or p.value; return p end
    _G.createGlobalPropertyfa = function(name, v) local p = newProp(name, {}); p.value = v or p.value; return p end
    _G.createGlobalPropertyia = createGlobalPropertyfa
    _G.createProperty = function(v) return newProp(nil, v) end
    _G.defineProperty = function(name, v)
        if _G[name] == nil then _G[name] = v end
    end
    _G.get = function(p, idx)
        if type(p) ~= "table" then return p end
        if idx and type(p.value) == "table" then return p.value[idx] or 0 end
        return p.value
    end
    _G.set = function(p, v, idx)
        if type(p) ~= "table" then return end
        if idx and type(p.value) == "table" then p.value[idx] = v else p.value = v end
    end

    -- Loading -----------------------------------------------------------------
    local searchDirs = { root, root .. "main_panel/nvu/", root .. "gis/", root .. "../3rd-modules/" }
    _G.addSearchPath = function(dir) searchDirs[#searchDirs + 1] = dir .. "/" end
    local requestCache = {}
    _G.request = function(path)
        local full = root .. path
        if requestCache[full] == nil then
            requestCache[full] = dofile(full) or false
        end
        return requestCache[full] or nil
    end
    _G.include = function(name)
        if not name:match("%.lua$") then name = name .. ".lua" end
        for _, dir in ipairs(searchDirs) do
            local f = io.open(dir .. name, "r")
            if f then
                f:close()
                return dofile(dir .. name)
            end
        end
        error("include: cannot find " .. name)
    end

    -- Constants ---------------------------------------------------------------
    TEXT_ALIGN_LEFT, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER = 0, 1, 2
    NAV_NOT_FOUND, NAV_AIRPORT, NAV_NDB, NAV_VOR, NAV_ILS, NAV_LOCALIZER = -1, 1, 2, 4, 8, 16
    NAV_GLIDESLOPE, NAV_OUTERMARKER, NAV_MIDDLEMARKER, NAV_INNERMARKER, NAV_FIX, NAV_DME = 32, 64, 128, 256, 512, 1024
    MB_LEFT, MB_RIGHT, MB_MIDDLE = 1, 2, 3
    SASL_COMMAND_BEGIN, SASL_COMMAND_CONTINUE, SASL_COMMAND_END = 0, 1, 2
    TYPE_FLOAT, TYPE_INT, TYPE_SAMPLER = 1, 2, 3
    SHADER_TYPE_VERTEX, SHADER_TYPE_FRAGMENT = 1, 2
    AIRCRAFT_MENU_ID = 0
    size = { 2048, 2048 }
    components = {}
    isNonLitStage = function() return true end

    -- sasl --------------------------------------------------------------------
    local magGrid = loadMagGrid(opts.aircraftPath .. "/mag_dec.dat")
    local function log(level)
        return function(msg)
            if opts.log then io.stderr:write("[" .. level .. "] " .. tostring(msg) .. "\n") end
        end
    end
    local function noop() end
    local cmdId = 0
    sasl = {
        logDebug = log("DEBUG"),
        logInfo = log("INFO"),
        logWarning = function(msg) io.stderr:write("[WARN] " .. tostring(msg) .. "\n") end,
        logError = function(msg) io.stderr:write("[ERROR] " .. tostring(msg) .. "\n") end,
        getAircraftPath = function() return opts.aircraftPath end,
        getXPlanePath = function() return opts.xplanePath end,
        getProjectPath = function() return opts.aircraftPath .. "/plugins/sasl/data/modules" end,
        -- X-Plane convention: west positive (mag_dec.dat is east positive)
        getMagneticVariation = function(lat, lon) return -magAt(magGrid, lat, lon) end,
        findFirstNavAidOfType = function() return NAV_NOT_FOUND end,
        getNextNavAid = function() return NAV_NOT_FOUND end,
        findNavAid = function() return NAV_NOT_FOUND end,
        getNavAidInfo = function() return nil end,
        createCommand = function() cmdId = cmdId + 1; return cmdId end,
        findCommand = function() cmdId = cmdId + 1; return cmdId end,
        registerCommandHandler = noop,
        appendMenuItem = function() return 0 end,
        appendMenuItemWithCommand = function() return 0 end,
        createMenu = function() return 0 end,
        setMenuItemState = noop,
        listFiles = function() return {} end,
        getElapsedSeconds = function() return os.clock() end,
        gl = {},
    }

    -- X-Plane nav database lookups, served from the GIS navaid disk cache -----
    local navRefs = {}   -- ref -> record
    local navIndex = {}  -- type -> id -> { records }
    -- The GIS cache has no localizers: read ILS/LOC (row codes 4/5) from earth_nav.dat
    local function localizerIndex(navType)
        local idx = {}
        local code = navType == NAV_ILS and "4" or "5"
        for _, path in ipairs({ opts.xplanePath .. "/Custom Data/earth_nav.dat",
            opts.xplanePath .. "/Resources/default data/earth_nav.dat" }) do
            local f = io.open(path, "r")
            if f then
                for l in f:lines() do
                    local c, lat, lon, elev, freq, _, hdg, id = l:match(
                        "^%s*(%d+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
                    if c == code then
                        local key = id:upper()
                        idx[key] = idx[key] or {}
                        table.insert(idx[key], { id = id, lat = tonumber(lat), lon = tonumber(lon),
                            alt = tonumber(elev), freq = tonumber(freq), heading = tonumber(hdg) % 360 })
                    end
                end
                f:close()
                break
            end
        end
        return idx
    end
    local function indexFor(navType)
        if navIndex[navType] then return navIndex[navType] end
        if navType == NAV_ILS or navType == NAV_LOCALIZER then
            navIndex[navType] = localizerIndex(navType)
            return navIndex[navType]
        end
        local gis = request("gis/init.lua")
        if not gis.isCacheLoaded() then gis.buildNavaidCache() end
        local idx = {}
        for _, rec in ipairs(gis.queryBoundingBox(-90, 90, -180, 180, { navType })) do
            local key = tostring(rec.id or ""):upper()
            idx[key] = idx[key] or {}
            table.insert(idx[key], rec)
        end
        navIndex[navType] = idx
        return idx
    end
    _G.findNavAid = function(name, id, lat, lon, freq, navType)
        local key = tostring(id or name or ""):upper()
        if key == "" or not navType then return NAV_NOT_FOUND end
        local list = indexFor(navType)[key]
        if not list then return NAV_NOT_FOUND end
        local best, bestD = list[1], math.huge
        if lat and lon then
            for _, r in ipairs(list) do
                local d = (r.lat - lat) ^ 2 + (r.lon - lon) ^ 2
                if d < bestD then best, bestD = r, d end
            end
        end
        navRefs[#navRefs + 1] = { rec = best, type = navType }
        return #navRefs
    end
    _G.getNavAidInfo = function(ref)
        local e = navRefs[ref]
        if not e then return nil end
        local r = e.rec
        return e.type, r.lat, r.lon, r.alt or 0, r.freq or 0, r.heading or 0, r.id, r.name, true
    end
    sasl.findNavAid = _G.findNavAid
    sasl.getNavAidInfo = _G.getNavAidInfo

    -- sasl.gl -> recorder -----------------------------------------------------
    local gl = sasl.gl
    local fontId = 0
    gl.loadFont = function(fileName)
        fontId = fontId + 1
        local family = fileName:gsub("%.%w+$", "")
        local full = (root .. fileName):gsub("\\", "/")
        -- Root-relative URL works when the aircraft folder is served over HTTP, file URL when opened directly
        local rel = full:sub(#opts.aircraftPath + 1):gsub(" ", "%%20")
        local url = rel .. "'), url('file:///" .. full:gsub(" ", "%%20")
        rec.fonts[fontId] = { family = family, url = url }
        return fontId
    end
    local rtId, targets = 0, {}
    gl.createRenderTarget = function(w, h)
        rtId = rtId + 1
        targets[rtId] = { w = w, h = h }
        return rtId
    end
    gl.destroyRenderTarget = function(id)
        assert(targets[id], "destroying unknown render target")
        targets[id] = nil
    end
    gl.unloadTexture = noop
    gl.loadShader = function() return 1 end
    gl.createShaderProgram = function() return 1 end
    gl.linkShaderProgram = noop
    gl.useShaderProgram = noop
    gl.stopShaderProgram = noop
    gl.setShaderUniform = noop
    gl.drawTexturePart = noop
    gl.drawTexture = noop

    -- Record every tile in scroll coordinates; viewport clips preserve content at tile seams.
    local currentTarget
    gl.setRenderTarget = function(id)
        currentTarget = assert(targets[id], "unknown render target")
        rec.recording = M.captureEnabled
    end
    gl.restoreRenderTarget = function()
        rec.recording, rec.tileClip, rec.currentClip = false, nil, nil
        currentTarget = nil
    end

    gl.saveGraphicsContext = function()
        local t = rec.transform
        rec.transformStack[#rec.transformStack + 1] = { tx = t.tx, ty = t.ty, sx = t.sx, sy = t.sy }
    end
    gl.restoreGraphicsContext = function()
        rec.transform = table.remove(rec.transformStack) or { tx = 0, ty = 0, sx = 1, sy = 1 }
    end
    -- Tile translation is dropped: content stays in scroll (world) coordinates
    gl.setTranslateTransform = function(x, y)
        if M.honourTranslate then
            local t = rec.transform
            t.tx = t.tx + x * t.sx
            t.ty = t.ty + y * t.sy
        end
        if currentTarget then
            local c = { x = M.honourTranslate and 0 or -x, y = M.honourTranslate and 0 or -y,
                w = currentTarget.w, h = currentTarget.h }
            rec.tileClip, rec.currentClip = c, c
            rec.clips[#rec.clips + 1] = c
        end
    end
    gl.setScaleTransform = function(x, y)
        local t = rec.transform
        t.sx = t.sx * x
        t.sy = t.sy * (y or x)
    end

    gl.saveInternalLineState = function() rec.lineStack[#rec.lineStack + 1] = rec.lineWidth end
    gl.restoreInternalLineState = function() rec.lineWidth = table.remove(rec.lineStack) or 1 end
    gl.setInternalLineWidth = function(wd) rec.lineWidth = wd end
    gl.setClipArea = function(x, y, wd, h)
        local ax, ay = rec:pt(x, y)
        local c = { x = ax, y = ay, w = wd * rec.transform.sx, h = h * rec.transform.sy }
        local tile = rec.tileClip
        if tile then
            local right, top = math.min(c.x + c.w, tile.x + tile.w), math.min(c.y + c.h, tile.y + tile.h)
            c.x, c.y = math.max(c.x, tile.x), math.max(c.y, tile.y)
            c.w, c.h = math.max(0, right - c.x), math.max(0, top - c.y)
        end
        rec.clips[#rec.clips + 1] = c
        rec.currentClip = c
    end
    gl.resetClipArea = function() rec.currentClip = rec.tileClip end

    gl.drawLine = function(x1, y1, x2, y2, color) rec:line(x1, y1, x2, y2, color) end
    gl.drawWideLine = function(x1, y1, x2, y2, thickness, color) rec:line(x1, y1, x2, y2, color, thickness) end
    gl.drawPolyLine = function(points, color)
        for i = 1, #points - 3, 2 do
            rec:line(points[i], points[i + 1], points[i + 2], points[i + 3], color)
        end
    end
    gl.drawWidePolyLine = function(points, thickness, color)
        for i = 1, #points - 3, 2 do
            rec:line(points[i], points[i + 1], points[i + 2], points[i + 3], color, thickness)
        end
    end
    gl.drawRectangle = function(x, y, wd, h, color) rec:rect(x, y, wd, h, color, true) end
    gl.drawFrame = function(x, y, wd, h, color) rec:rect(x, y, wd, h, color, false) end
    gl.drawCircle = function(x, y, r, filled, color) rec:circle(x, y, r, filled, color) end
    gl.drawTriangle = function(x1, y1, x2, y2, x3, y3, color) rec:poly({ x1, y1, x2, y2, x3, y3 }, color, true) end
    gl.drawConvexPolygon = function(points, filled, thickness, color) rec:poly(points, color, filled) end
    gl.drawArc = function(x, y, rIn, rOut, startAngle, arcAngle, color)
        -- Annulus sector, anti-clockwise from +x in SASL space
        local pts, steps = {}, math.max(4, math.ceil(math.abs(arcAngle) / 6))
        for i = 0, steps do
            local a = math.rad(startAngle + arcAngle * i / steps)
            pts[#pts + 1] = x + rOut * math.cos(a)
            pts[#pts + 1] = y + rOut * math.sin(a)
        end
        for i = steps, 0, -1 do
            local a = math.rad(startAngle + arcAngle * i / steps)
            pts[#pts + 1] = x + rIn * math.cos(a)
            pts[#pts + 1] = y + rIn * math.sin(a)
        end
        rec:poly(pts, color, true)
    end
    gl.drawArcLine = function(x, y, r, startAngle, arcAngle, color)
        local steps = math.max(4, math.ceil(math.abs(arcAngle) / 6))
        local px, py
        for i = 0, steps do
            local a = math.rad(startAngle + arcAngle * i / steps)
            local nx, ny = x + r * math.cos(a), y + r * math.sin(a)
            if px then rec:line(px, py, nx, ny, color) end
            px, py = nx, ny
        end
    end
    gl.drawText = function(font, x, y, text, sz, bold, italic, align, color)
        rec:text(font, x, y, text, sz, bold, italic, align, color)
    end
    gl.measureText = function(font, text, sz) return rec:measure(text, sz, font) end
    _G.drawText = gl.drawText
    -- Pivot assumed at the text point, as the PA-3 chart draws it
    gl.drawRotatedText = function(font, x, y, px, py, angle, text, sz, bold, italic, align, color)
        rec:text(font, x, y, text, sz, bold, italic, align, color, angle)
    end

    return rec
end

return M
