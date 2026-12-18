--[[
    PA-3 topographic base layers, computed per leg in the leg's S/Z frame (km along / across
    the track). Pure Lua (no SASL): moving_map.lua injects the vector feature query (native
    GIS bridge), the geo-to-leg transform and the magnetic variation function, and draws
    what comes back.

    Layers (each switchable from the PA-3 editor tab):
      Graticule   - parallels and meridians every 1°, labelled once per leg section
      Isogones    - lines of equal magnetic variation every 2°, contoured from a 0.5° grid
      Hydrography - rivers and lake centrelines, coastline, filled lakes (Natural Earth 1:50M)
]]

local M = {}

M.LAYERS = { "Graticule", "Isogones", "Hydrography" }

M.GRATICULE_STEP_DEG = 1
M.GRATICULE_SAMPLE_DEG = 0.1
M.ISOGONE_STEP_DEG = 2
M.ISOGONE_GRID_DEG = 0.5

-- Natural Earth shapefiles, read per leg through the native GIS bridge (any GDAL format works)
M.HYDRO_SOURCES = {
    { path = "data/geo/vector/ne_50m_rivers_lake_centerlines.shp", kind = "river", fields = { "name", "name_ru", "featurecla" } },
    { path = "data/geo/vector/ne_50m_coastline.shp", kind = "coast", fields = {} },
    { path = "data/geo/vector/ne_50m_lakes.shp", kind = "lake", fields = { "name", "name_ru" } },
}

-- Lakes smaller than this inside a section are filled but not named
M.LAKE_LABEL_MIN_AREA_KM2 = 400

-- Natural Earth carries English/local names only
M.RIVER_NAMES_RU = {
    ["Aldan"] = "Алдан", ["Amu  Darya"] = "Амударья", ["Amur"] = "Амур", ["Anadyr’"] = "Анадырь",
    ["Angara"] = "Ангара", ["Argun’"] = "Аргунь", ["Biya"] = "Бия", ["Chulyshman"] = "Чулышман",
    ["Danube"] = "Дунай", ["Daugava"] = "Западная Двина", ["Dnepre"] = "Днепр", ["Dnipro"] = "Днепр",
    ["Dniester"] = "Днестр", ["Don"] = "Дон", ["Ertis"] = "Иртыш", ["Ertix"] = "Иртыш",
    ["Indigirka"] = "Индигирка", ["Irtysh"] = "Иртыш", ["Kama"] = "Кама", ["Kamchatka"] = "Камчатка",
    ["Kem"] = "Кемь", ["Khatanga"] = "Хатанга", ["Kheta"] = "Хета", ["Kolyma"] = "Колыма",
    ["Kyzyl-Khem"] = "Кызыл-Хем", ["Lena"] = "Лена", ["Lower Tunguska"] = "Нижняя Тунгуска",
    ["Malyy Yenisey"] = "Малый Енисей", ["Naryn"] = "Нарын", ["Neva"] = "Нева", ["Ob"] = "Обь",
    ["Olenëk"] = "Оленёк", ["Panj"] = "Пяндж", ["Pechora"] = "Печора", ["Selenge (Selenga)"] = "Селенга",
    ["Severnaya Dvina"] = "Северная Двина", ["Sukhona"] = "Сухона", ["Svir’"] = "Свирь",
    ["Syr Darya"] = "Сырдарья", ["Taz"] = "Таз", ["Tisa"] = "Тиса", ["Tisza"] = "Тиса",
    ["Tobol"] = "Тобол", ["Tom’"] = "Томь", ["Ural"] = "Урал", ["Verkhniy Yenisey"] = "Верхний Енисей",
    ["Vilyuy"] = "Вилюй", ["Vistula"] = "Висла", ["Volga"] = "Волга", ["Vuoksi"] = "Вуокса",
    ["Vychegda"] = "Вычегда", ["Yenisey"] = "Енисей", ["Heilong Jiang"] = "Амур",
}

function M.riverNameRu(name)
    if not name or name == "" then return nil end
    return M.RIVER_NAMES_RU[name] or (name:gsub("’", ""))
end

--------------------------------------------------------------------------------
-- Geometry helpers
--------------------------------------------------------------------------------

-- Liang-Barsky clip of one segment to [minX,maxX]x[minY,maxY]; nil when outside
local function clipSegment(x1, y1, x2, y2, minX, maxX, minY, maxY)
    local dx, dy = x2 - x1, y2 - y1
    local p = { -dx, dx, -dy, dy }
    local q = { x1 - minX, maxX - x1, y1 - minY, maxY - y1 }
    local u1, u2 = 0, 1
    for i = 1, 4 do
        if p[i] == 0 then
            if q[i] < 0 then return nil end
        else
            local t = q[i] / p[i]
            if p[i] < 0 then
                if t > u2 then return nil end
                if t > u1 then u1 = t end
            else
                if t < u1 then return nil end
                if t < u2 then u2 = t end
            end
        end
    end
    return x1 + u1 * dx, y1 + u1 * dy, x1 + u2 * dx, y1 + u2 * dy
end
M.clipSegment = clipSegment

-- Clips a flat polyline {z1, s1, z2, s2, ...} to the section rect; returns a list of flat polylines
function M.clipPolyline(points, rect)
    local out, current = {}, nil
    for i = 1, #points - 3, 2 do
        local a, b, c, d = clipSegment(points[i], points[i + 1], points[i + 2], points[i + 3],
            rect.minZ, rect.maxZ, rect.minS, rect.maxS)
        if a then
            if current and current[#current - 1] == a and current[#current] == b then
                current[#current + 1] = c
                current[#current + 1] = d
            else
                current = { a, b, c, d }
                out[#out + 1] = current
            end
            -- A clipped end means the next segment starts a new piece
            if c ~= points[i + 2] or d ~= points[i + 3] then current = nil end
        else
            current = nil
        end
    end
    return out
end

-- Projects geographic points {lon, lat, ...} into leg space and clips them to the section
local function projectAndClip(lonlat, toLeg, rect)
    local flat = {}
    for i = 1, #lonlat - 1, 2 do
        local s, z = toLeg(lonlat[i + 1], lonlat[i])
        flat[#flat + 1] = z
        flat[#flat + 1] = s
    end
    return M.clipPolyline(flat, rect)
end

local function bboxOverlaps(a, minLat, maxLat, minLon, maxLon)
    return a.maxLat >= minLat and a.minLat <= maxLat and a.maxLon >= minLon and a.minLon <= maxLon
end

-- Sutherland-Hodgman clip of a closed flat polygon {z1, s1, ...} to the section rect.
-- Concave input may gain zero-width bridges along the rect edge; they fill nothing.
function M.clipPolygon(points, rect)
    local function clipEdge(pts, inside, cross)
        local out = {}
        local n = #pts
        if n < 6 then return out end
        local pz, ps = pts[n - 1], pts[n]
        local pIn = inside(pz, ps)
        for i = 1, n - 1, 2 do
            local z, s = pts[i], pts[i + 1]
            local cIn = inside(z, s)
            if cIn ~= pIn then
                local iz, is = cross(pz, ps, z, s)
                out[#out + 1] = iz
                out[#out + 1] = is
            end
            if cIn then
                out[#out + 1] = z
                out[#out + 1] = s
            end
            pz, ps, pIn = z, s, cIn
        end
        return out
    end
    local function crossZ(edge)
        return function(z1, s1, z2, s2)
            local t = (edge - z1) / (z2 - z1)
            return edge, s1 + (s2 - s1) * t
        end
    end
    local function crossS(edge)
        return function(z1, s1, z2, s2)
            local t = (edge - s1) / (s2 - s1)
            return z1 + (z2 - z1) * t, edge
        end
    end
    local pts = points
    pts = clipEdge(pts, function(z) return z >= rect.minZ end, crossZ(rect.minZ))
    pts = clipEdge(pts, function(z) return z <= rect.maxZ end, crossZ(rect.maxZ))
    pts = clipEdge(pts, function(_, s) return s >= rect.minS end, crossS(rect.minS))
    pts = clipEdge(pts, function(_, s) return s <= rect.maxS end, crossS(rect.maxS))
    return pts
end

local function polygonArea(pts)
    local a, n = 0, #pts
    for i = 1, n - 1, 2 do
        local j = i + 2 > n and 1 or i + 2
        a = a + pts[i] * pts[j + 1] - pts[j] * pts[i + 1]
    end
    return a / 2
end
M.polygonArea = polygonArea

-- Ear-clipping triangulation of a simple flat polygon; returns flat triangles {x1,y1,x2,y2,x3,y3, ...}
function M.triangulate(points)
    local idx = {}
    local n = #points / 2
    if n < 3 then return {} end
    local ccw = polygonArea(points) > 0
    for i = 1, n do idx[i] = ccw and i or (n + 1 - i) end
    local function px(k) return points[2 * k - 1] end
    local function py(k) return points[2 * k] end
    local function cross(a, b, c)
        return (px(b) - px(a)) * (py(c) - py(a)) - (py(b) - py(a)) * (px(c) - px(a))
    end
    local function inTri(p, a, b, c)
        return cross(a, b, p) >= 0 and cross(b, c, p) >= 0 and cross(c, a, p) >= 0
    end
    local tris = {}
    local i, misses = 1, 0
    while #idx > 3 do
        local m = #idx
        local a, b, c = idx[(i - 2) % m + 1], idx[i], idx[i % m + 1]
        local cr = cross(a, b, c)
        local ear = cr > 0
        if ear then
            for k = 1, m do
                local p = idx[k]
                if p ~= a and p ~= b and p ~= c and inTri(p, a, b, c)
                    and not (px(p) == px(a) and py(p) == py(a)) and not (px(p) == px(c) and py(p) == py(c)) then
                    ear = false
                    break
                end
            end
        end
        -- Degenerate (collinear or duplicate) vertices are dropped; a full pass without
        -- an ear means self-touching input, so drop a vertex rather than loop forever
        if ear or cr == 0 or misses > m then
            if ear then
                tris[#tris + 1] = px(a); tris[#tris + 1] = py(a)
                tris[#tris + 1] = px(b); tris[#tris + 1] = py(b)
                tris[#tris + 1] = px(c); tris[#tris + 1] = py(c)
            end
            table.remove(idx, i)
            misses = 0
            if i > #idx then i = 1 end
        else
            misses = misses + 1
            i = i % m + 1
        end
    end
    local a, b, c = idx[1], idx[2], idx[3]
    if cross(a, b, c) > 0 then
        for _, k in ipairs({ a, b, c }) do
            tris[#tris + 1] = px(k)
            tris[#tris + 1] = py(k)
        end
    end
    return tris
end

-- Point of a set of polylines closest to a target (z, s), within the section
local function closestPoint(polylines, tz, ts)
    local best, bz, bs = math.huge, nil, nil
    for _, pl in ipairs(polylines) do
        for i = 1, #pl - 1, 2 do
            local d = (pl[i] - tz) ^ 2 + (pl[i + 1] - ts) ^ 2
            if d < best then best, bz, bs = d, pl[i], pl[i + 1] end
        end
    end
    return bz, bs
end

--------------------------------------------------------------------------------
-- Data loading (vector features from the native GIS bridge)
--------------------------------------------------------------------------------

local function flatBBox(pts)
    local minLat, maxLat, minLon, maxLon = math.huge, -math.huge, math.huge, -math.huge
    for i = 1, #pts - 1, 2 do
        local lon, lat = pts[i], pts[i + 1]
        if lat < minLat then minLat = lat end
        if lat > maxLat then maxLat = lat end
        if lon < minLon then minLon = lon end
        if lon > maxLon then maxLon = lon end
    end
    return minLat, maxLat, minLon, maxLon
end

local function addLine(store, pts, kind, name)
    if #pts < 4 then return end
    local minLat, maxLat, minLon, maxLon = flatBBox(pts)
    store[#store + 1] = {
        pts = pts, kind = kind, name = name,
        minLat = minLat, maxLat = maxLat, minLon = minLon, maxLon = maxLon,
    }
end

-- One lake polygon: outer ring plus island rings, all flat {lon, lat, ...}
local function addLake(store, rings, name)
    local flat = {}
    for r, pts in ipairs(rings) do
        -- Source rings repeat the first point at the end
        if #pts >= 4 and pts[1] == pts[#pts - 1] and pts[2] == pts[#pts] then
            local open = {}
            for i = 1, #pts - 2 do open[i] = pts[i] end
            pts = open
        end
        flat[r] = pts
    end
    local outer = flat[1]
    if not outer or #outer < 6 then return end
    local minLat, maxLat, minLon, maxLon = flatBBox(outer)
    store[#store + 1] = {
        kind = "lake", name = name, outer = outer, islands = { unpack(flat, 2) },
        minLat = minLat, maxLat = maxLat, minLon = minLon, maxLon = maxLon,
    }
end

local function nonEmpty(v)
    return type(v) == "string" and v ~= "" and v or nil
end

-- Hydrography features around one leg.
-- query(path, geo, fields) -> { { kind, parts = { flat lon/lat, ... }, props }, ... } | nil, err
-- (NativeGIS.queryFeatures with the aircraft path prepended)
-- Even-odd ray cast against a flat {lon, lat, ...} ring
local function inRing(ring, lon, lat)
    local inside, n = false, #ring
    local j = n - 1
    for i = 1, n - 1, 2 do
        local xi, yi, xj, yj = ring[i], ring[i + 1], ring[j], ring[j + 1]
        if (yi > lat) ~= (yj > lat) and lon < (xj - xi) * (lat - yi) / (yj - yi) + xi then
            inside = not inside
        end
        j = i
    end
    return inside
end

local function inLake(lakes, lon, lat)
    for _, lake in ipairs(lakes) do
        if lat >= lake.minLat and lat <= lake.maxLat and lon >= lake.minLon and lon <= lake.maxLon
            and inRing(lake.outer, lon, lat) then
            local onIsland = false
            for _, island in ipairs(lake.islands) do
                if inRing(island, lon, lat) then onIsland = true break end
            end
            if not onIsland then return true end
        end
    end
    return false
end

function M.queryHydrography(query, geo)
    local lines, lakes = {}, {}
    local rivers = {}
    for _, src in ipairs(M.HYDRO_SOURCES) do
        local features = query(src.path, geo, src.fields) or {}
        for _, f in ipairs(features) do
            local name = nonEmpty(f.props.name_ru) or nonEmpty(f.props.name)
            if src.kind == "lake" then
                if f.kind == "polygon" then addLake(lakes, f.parts, name) end
            elseif f.kind == "line" then
                addLine(src.kind == "river" and rivers or lines, f.parts[1], src.kind, name)
                if src.kind == "river" then rivers[#rivers].centerline = f.props.featurecla == "Lake Centerline" end
            end
        end
    end
    -- Natural Earth runs a centerline through each lake to keep rivers connected; the lake
    -- fill replaces it. Not every centerline has a lake polygon at this scale, so only those
    -- whose middle lies in water are dropped.
    for _, river in ipairs(rivers) do
        local mid = math.floor(#river.pts / 4) * 2 + 1
        if not (river.centerline and inLake(lakes, river.pts[mid], river.pts[mid + 1])) then
            lines[#lines + 1] = river
        end
    end
    for _, lake in ipairs(lakes) do lines[#lines + 1] = lake end
    return lines
end

--------------------------------------------------------------------------------
-- Per-leg layers
--------------------------------------------------------------------------------

-- geo: { minLat, maxLat, minLon, maxLon } around the leg section
-- toLeg(lat, lon) -> S, Z ; rect: { minS, maxS, minZ, maxZ }

function M.graticule(geo, toLeg, rect)
    local step, sample = M.GRATICULE_STEP_DEG, M.GRATICULE_SAMPLE_DEG
    local lines, labels = {}, {}
    local function emit(lonlat, text)
        local pieces = projectAndClip(lonlat, toLeg, rect)
        if #pieces == 0 then return end
        for _, p in ipairs(pieces) do lines[#lines + 1] = p end
        -- Label near the left edge of the cursor range, mid-section
        local z, s = closestPoint(pieces, rect.minZ + 30, (rect.minS + rect.maxS) / 2)
        if z then labels[#labels + 1] = { Z = z, S = s, text = text } end
    end
    for lat = math.ceil(geo.minLat / step) * step, geo.maxLat, step do
        local pts = {}
        for lon = geo.minLon, geo.maxLon + 1e-9, sample do
            pts[#pts + 1] = lon
            pts[#pts + 1] = lat
        end
        emit(pts, string.format("%d°", lat))
    end
    for lon = math.ceil(geo.minLon / step) * step, geo.maxLon, step do
        local pts = {}
        for lat = geo.minLat, geo.maxLat + 1e-9, sample do
            pts[#pts + 1] = lon
            pts[#pts + 1] = lat
        end
        emit(pts, string.format("%d°", lon))
    end
    return { lines = lines, labels = labels }
end

-- Marching squares over a lat/lon grid of magnetic variation; one contour every ISOGONE_STEP_DEG
function M.isogones(geo, toLeg, rect, magvar)
    local d = M.ISOGONE_GRID_DEG
    local lats, lons, v = {}, {}, {}
    for lat = geo.minLat, geo.maxLat + d, d do lats[#lats + 1] = lat end
    for lon = geo.minLon, geo.maxLon + d, d do lons[#lons + 1] = lon end
    local lo, hi = math.huge, -math.huge
    for i, lat in ipairs(lats) do
        v[i] = {}
        for j, lon in ipairs(lons) do
            local m = magvar(lat, lon) or 0
            v[i][j] = m
            if m < lo then lo = m end
            if m > hi then hi = m end
        end
    end

    local step = M.ISOGONE_STEP_DEG
    local byLevel = {}
    local function edgePoint(i1, j1, i2, j2, level)
        local a, b = v[i1][j1], v[i2][j2]
        local t = (level - a) / (b - a)
        return lons[j1] + (lons[j2] - lons[j1]) * t, lats[i1] + (lats[i2] - lats[i1]) * t
    end
    for level = math.ceil(lo / step) * step, hi, step do
        local segs = {}
        for i = 1, #lats - 1 do
            for j = 1, #lons - 1 do
                -- Corners: 1 = (i,j) 2 = (i,j+1) 3 = (i+1,j+1) 4 = (i+1,j)
                local pts = {}
                local function cross(i1, j1, i2, j2)
                    if (v[i1][j1] >= level) ~= (v[i2][j2] >= level) then
                        local x, y = edgePoint(i1, j1, i2, j2, level)
                        pts[#pts + 1] = x
                        pts[#pts + 1] = y
                    end
                end
                cross(i, j, i, j + 1)
                cross(i, j + 1, i + 1, j + 1)
                cross(i + 1, j + 1, i + 1, j)
                cross(i + 1, j, i, j)
                for k = 1, #pts - 3, 4 do
                    segs[#segs + 1] = { pts[k], pts[k + 1], pts[k + 2], pts[k + 3] }
                end
            end
        end
        local pieces = {}
        for _, seg in ipairs(segs) do
            for _, p in ipairs(projectAndClip(seg, toLeg, rect)) do pieces[#pieces + 1] = p end
        end
        if #pieces > 0 then byLevel[#byLevel + 1] = { level = level, lines = pieces } end
    end

    local lines, labels = {}, {}
    for _, l in ipairs(byLevel) do
        for _, p in ipairs(l.lines) do lines[#lines + 1] = p end
        local z, s = closestPoint(l.lines, rect.maxZ - 40, (rect.minS + rect.maxS) / 2)
        local sign = l.level > 0 and "+" or (l.level < 0 and "−" or "")
        if z then labels[#labels + 1] = { Z = z, S = s, text = string.format("%s%d°", sign, math.abs(l.level)) } end
    end
    return { lines = lines, labels = labels }
end

-- Projects a flat {lon, lat, ...} ring into leg space as a flat {z, s, ...} polygon
local function projectRing(lonlat, toLeg)
    local flat = {}
    for i = 1, #lonlat - 1, 2 do
        local s, z = toLeg(lonlat[i + 1], lonlat[i])
        flat[#flat + 1] = z
        flat[#flat + 1] = s
    end
    return flat
end

-- Clipped, triangulated fill of one ring, or nil when it misses the section
local function ringFill(lonlat, toLeg, rect)
    local clipped = M.clipPolygon(projectRing(lonlat, toLeg), rect)
    if #clipped < 6 then return nil end
    local tris = M.triangulate(clipped)
    if #tris == 0 then return nil end
    return tris, math.abs(polygonArea(clipped))
end

-- Outline of a closed ring, clipped as a polyline so the section edge is not stroked
local function ringOutline(lonlat, toLeg, rect)
    local closed = {}
    for i = 1, #lonlat do closed[i] = lonlat[i] end
    closed[#closed + 1] = lonlat[1]
    closed[#closed + 1] = lonlat[2]
    return projectAndClip(closed, toLeg, rect)
end

-- Centroids of the largest triangles (always inside the fill), biggest first, as label
-- candidates for the placer; the biggest is often on the track, where there is no room
local LAKE_LABEL_CANDIDATES = 6
local function labelPoints(tris)
    local cands = {}
    for i = 1, #tris - 5, 6 do
        local a = math.abs((tris[i + 2] - tris[i]) * (tris[i + 5] - tris[i + 1])
            - (tris[i + 4] - tris[i]) * (tris[i + 3] - tris[i + 1]))
        cands[#cands + 1] = {
            a = a,
            Z = (tris[i] + tris[i + 2] + tris[i + 4]) / 3,
            S = (tris[i + 1] + tris[i + 3] + tris[i + 5]) / 3,
        }
    end
    table.sort(cands, function(x, y) return x.a > y.a end)
    local out = {}
    for k = 1, math.min(LAKE_LABEL_CANDIDATES, #cands) do out[k] = { Z = cands[k].Z, S = cands[k].S } end
    return out
end

-- Soviet chart abbreviations: "Рыбинское водохранилище" -> "Рыбинское вдхр."
function M.lakeNameShort(name)
    return (name:gsub("водохранилище", "вдхр."):gsub("озеро", "оз."))
end

-- Returns rivers/coast/lakeOutlines as flat polylines; lakes/islands as flat triangle lists
function M.hydrography(hydro, geo, toLeg, rect)
    local rivers, coast, labels = {}, {}, {}
    local lakes, islands, lakeOutlines = {}, {}, {}
    local named = {}
    for _, line in ipairs(hydro or {}) do
        if line.kind == "lake" then
            if bboxOverlaps(line, geo.minLat, geo.maxLat, geo.minLon, geo.maxLon) then
                local tris, area = ringFill(line.outer, toLeg, rect)
                if tris then
                    lakes[#lakes + 1] = tris
                    for _, p in ipairs(ringOutline(line.outer, toLeg, rect)) do lakeOutlines[#lakeOutlines + 1] = p end
                    for _, ring in ipairs(line.islands) do
                        local itris = ringFill(ring, toLeg, rect)
                        if itris then
                            islands[#islands + 1] = itris
                            for _, p in ipairs(ringOutline(ring, toLeg, rect)) do lakeOutlines[#lakeOutlines + 1] = p end
                        end
                    end
                    if line.name and area >= M.LAKE_LABEL_MIN_AREA_KM2 then
                        local pts = labelPoints(tris)
                        local len = math.sqrt(area) * 2
                        if pts[1] and (not named[line.name] or len > named[line.name].len) then
                            named[line.name] = {
                                Z = pts[1].Z, S = pts[1].S, alts = pts,
                                text = M.lakeNameShort(line.name), len = len,
                            }
                        end
                    end
                end
            end
        elseif bboxOverlaps(line, geo.minLat, geo.maxLat, geo.minLon, geo.maxLon) then
            local pieces = projectAndClip(line.pts, toLeg, rect)
            local target = line.kind == "coast" and coast or rivers
            for _, p in ipairs(pieces) do target[#target + 1] = p end
            if line.kind == "river" and #pieces > 0 then
                local ru = M.riverNameRu(line.name)
                if ru then
                    -- Longest piece per river carries its name
                    local best, bestLen = nil, 0
                    for _, p in ipairs(pieces) do
                        local len = 0
                        for i = 1, #p - 3, 2 do
                            len = len + math.sqrt((p[i + 2] - p[i]) ^ 2 + (p[i + 3] - p[i + 1]) ^ 2)
                        end
                        if len > bestLen then best, bestLen = p, len end
                    end
                    if best and bestLen > 30 and (not named[ru] or bestLen > named[ru].len) then
                        local mid = math.floor(#best / 4) * 2 + 1
                        named[ru] = { Z = best[mid], S = best[mid + 1], text = ru, len = bestLen }
                    end
                end
            end
        end
    end
    for _, lbl in pairs(named) do labels[#labels + 1] = lbl end
    table.sort(labels, function(a, b) return a.len > b.len end)
    return {
        rivers = rivers, coast = coast, labels = labels,
        lakes = lakes, islands = islands, lakeOutlines = lakeOutlines,
    }
end

return M
