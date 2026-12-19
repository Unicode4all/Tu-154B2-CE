-- airport_geo_cache.lua: on-disk cache for parsed airport surface geometry.
--
-- The FPLN map rebuilds each airport's runways/pavements/taxiways/parking from
-- apt.dat every session (parse + Bezier sample + RDP simplify + GEOS
-- triangulate). That geometry is purely a function of apt.dat, so we persist the
-- finished `airport` object (the structure built by createAirportObject in
-- airport_geometry.lua) and read it back near-instantly on warm sessions.
--
-- Storage is a single append-accumulating file with a fully binary layout (no
-- text lines mixed in with the double-blobs). All integers are little-endian
-- u32; all strings are length-prefixed (u32 length, then raw bytes), so any byte
-- value — including tabs/newlines — is stored verbatim.
--
--   file header (fixed 22 bytes — no human-readable text beyond the magic):
--     magic[8]  = "T154AGC\0"
--     u32       = SCHEMA_VERSION
--     u8        = endian flag (1 = little-endian host)
--     u8        = sizeof(double)
--     u64[8]    = FNV-1a digest of the fingerprint (the raw apt.dat fingerprint
--                 string is NOT stored; only its hash, compared for equality)
--   then one section per airport:
--     str       = ICAO
--     u32       = numCount   (count of packed doubles)
--     u32       = numBytes   (byte length of the double blob)
--     u32       = poolBytes  (byte length of the string pool)
--     blob      = <numBytes> of packed IEEE doubles
--     pool      = <poolBytes> string pool
-- A section is appended whenever an airport finishes parsing; the in-memory
-- index maps ICAO -> blob file offset (latest wins on duplicate appends). On any
-- magic/version/arch/fingerprint mismatch the whole file is treated as stale.
--
-- FFI (LuaJIT) is assumed present; there is no text fallback.

local ffi = require("ffi")
local bit = require("bit")

local M = {}

local FILE_MAGIC = "T154AGC\0"        -- 8 bytes
-- Bump when the encode/decode traversal or the upstream airport object layout
-- changes; mismatching files are discarded and rebuilt lazily.
-- v2: per-runway displaced/stopway scalars + airport.hold_lines array.
-- v3: fully binary container (was text-header/binary-blob hybrid).
-- v4: fingerprint stored as an 8-byte hash instead of the raw text string.
local SCHEMA_VERSION = 4

local DOUBLE_SIZE = ffi.sizeof("double")
local ENDIAN_FLAG = ffi.abi("le") and 1 or 0
-- magic(8) + version(4) + endian(1) + doubleSize(1) + fingerprint digest(8)
local FIXED_HEADER_LEN = 8 + 4 + 1 + 1 + 8

-- Encode a 32-bit unsigned integer as 4 little-endian bytes.
local function u32(n)
    n = n % 4294967296
    return string.char(
        n % 256,
        math.floor(n / 256) % 256,
        math.floor(n / 65536) % 256,
        math.floor(n / 16777216) % 256)
end

-- Decode 4 little-endian bytes at 1-based position `pos` into a u32, or nil if
-- the string is too short.
local function readU32(s, pos)
    local b0, b1, b2, b3 = string.byte(s, pos, pos + 3)
    if not b3 then
        return nil
    end
    return b0 + b1 * 256 + b2 * 65536 + b3 * 16777216
end

-- Stable 64-bit FNV-1a digest of the fingerprint, as 8 little-endian bytes. We
-- store the hash rather than the raw fingerprint string so the header carries no
-- human-readable text; on read we hash the caller's fingerprint and compare.
local FNV_OFFSET = 0xcbf29ce484222325ULL
local FNV_PRIME = 0x100000001b3ULL
local function fingerprintDigest(fp)
    fp = fp or ""
    local h = FNV_OFFSET
    for i = 1, #fp do
        h = bit.bxor(h, string.byte(fp, i))
        h = h * FNV_PRIME
    end
    return ffi.string(ffi.new("uint64_t[1]", h), 8)
end

--------------------------------------------------------------------------------
-- Encode: airport object -> (numbers array, string pool)
--------------------------------------------------------------------------------

-- An id (taxi node / edge endpoint) may be a number or a string; we store a
-- "is number" flag alongside the stringified value so node_by_id lookups round
-- trip exactly.
local function pushId(nums, strs, id)
    nums[#nums + 1] = (type(id) == "number") and 1 or 0
    strs[#strs + 1] = tostring(id == nil and "" or id)
end

local function pushBBox(nums, bbox)
    if bbox and bbox.min_lat and bbox.max_lat and bbox.min_lon and bbox.max_lon then
        nums[#nums + 1] = 1
        nums[#nums + 1] = bbox.min_lat
        nums[#nums + 1] = bbox.max_lat
        nums[#nums + 1] = bbox.min_lon
        nums[#nums + 1] = bbox.max_lon
    else
        nums[#nums + 1] = 0
    end
end

-- Append an array of {x, y} coordinate pairs as: count, then x,y pairs.
local function pushCoordList(nums, coords)
    coords = coords or {}
    nums[#nums + 1] = #coords
    for i = 1, #coords do
        local c = coords[i]
        nums[#nums + 1] = c[1] or 0
        nums[#nums + 1] = c[2] or 0
    end
end

-- Append an array of {a, b, c} triangle index triples.
local function pushTriList(nums, tris)
    tris = tris or {}
    nums[#nums + 1] = #tris
    for i = 1, #tris do
        local t = tris[i]
        nums[#nums + 1] = t[1] or 0
        nums[#nums + 1] = t[2] or 0
        nums[#nums + 1] = t[3] or 0
    end
end

-- Append an array of rings (each ring an array of {x, y}).
local function pushRingList(nums, rings)
    rings = rings or {}
    nums[#nums + 1] = #rings
    for i = 1, #rings do
        pushCoordList(nums, rings[i])
    end
end

local function encodeAirport(airport, checkpoint)
    local nums = {}
    local strs = {}

    strs[#strs + 1] = tostring(airport.icao or "")
    strs[#strs + 1] = tostring(airport.name or "")
    nums[#nums + 1] = airport.lat or 0
    nums[#nums + 1] = airport.lon or 0
    nums[#nums + 1] = airport.elevation or 0
    nums[#nums + 1] = airport.version or 0
    pushBBox(nums, airport.bbox)

    -- runways
    local runways = airport.runways or {}
    nums[#nums + 1] = #runways
    for i = 1, #runways do
        if checkpoint and i % 16 == 1 then checkpoint() end
        local rw = runways[i]
        strs[#strs + 1] = tostring(rw.id1 or "")
        strs[#strs + 1] = tostring(rw.id2 or "")
        nums[#nums + 1] = rw.lat1 or 0
        nums[#nums + 1] = rw.lon1 or 0
        nums[#nums + 1] = rw.lat2 or 0
        nums[#nums + 1] = rw.lon2 or 0
        nums[#nums + 1] = rw.width_m or 0
        nums[#nums + 1] = rw.length or 0
        nums[#nums + 1] = rw.heading or 0
        nums[#nums + 1] = rw.surfaceType or 0
        nums[#nums + 1] = rw.lightingCode or 0
        nums[#nums + 1] = rw.displaced1_m or 0
        nums[#nums + 1] = rw.stopway1_m or 0
        nums[#nums + 1] = rw.displaced2_m or 0
        nums[#nums + 1] = rw.stopway2_m or 0
        pushCoordList(nums, rw.coords)
        pushTriList(nums, rw.triangles)
        pushBBox(nums, rw.bbox)
    end

    -- pavements
    local pavements = airport.pavements or {}
    nums[#nums + 1] = #pavements
    for i = 1, #pavements do
        if checkpoint and i % 16 == 1 then checkpoint() end
        local pv = pavements[i]
        nums[#nums + 1] = pv.surfaceType or 0
        nums[#nums + 1] = pv.smoothness or 0
        nums[#nums + 1] = pv.textureHeading or 0
        nums[#nums + 1] = pv.mergedFill and 1 or 0
        strs[#strs + 1] = tostring(pv.description or "")
        pushCoordList(nums, pv.coords)
        pushTriList(nums, pv.triangles)
        pushRingList(nums, pv.outline_rings)
        pushRingList(nums, pv.holes)
        pushBBox(nums, pv.bbox)
    end

    -- taxi routes: nodes
    local taxi = airport.taxi_routes or { nodes = {}, edges = {} }
    local nodes = taxi.nodes or {}
    nums[#nums + 1] = #nodes
    for i = 1, #nodes do
        if checkpoint and i % 16 == 1 then checkpoint() end
        local node = nodes[i]
        pushId(nums, strs, node.id)
        nums[#nums + 1] = node.lat or 0
        nums[#nums + 1] = node.lon or 0
        strs[#strs + 1] = tostring(node.usage or "")
    end

    -- taxi routes: edges
    local edges = taxi.edges or {}
    nums[#nums + 1] = #edges
    for i = 1, #edges do
        if checkpoint and i % 16 == 1 then checkpoint() end
        local edge = edges[i]
        pushId(nums, strs, edge.start_id)
        pushId(nums, strs, edge.end_id)
        strs[#strs + 1] = tostring(edge.direction or "")
        strs[#strs + 1] = tostring(edge.edgeType or "")
        strs[#strs + 1] = tostring(edge.name or "")
        nums[#nums + 1] = edge.isRunway and 1 or 0
        local active = edge.active or {}
        nums[#nums + 1] = #active
        for a = 1, #active do
            strs[#strs + 1] = tostring(active[a].mode or "")
            strs[#strs + 1] = tostring(active[a].runways or "")
        end
    end

    -- parking stands
    local stands = airport.parking_stands or {}
    nums[#nums + 1] = #stands
    for i = 1, #stands do
        if checkpoint and i % 16 == 1 then checkpoint() end
        local st = stands[i]
        nums[#nums + 1] = st.lat or 0
        nums[#nums + 1] = st.lon or 0
        nums[#nums + 1] = st.heading or 0
        strs[#strs + 1] = tostring(st.parkingType or "")
        strs[#strs + 1] = tostring(st.aircraftClasses or "")
        strs[#strs + 1] = tostring(st.name or "")
        strs[#strs + 1] = tostring(st.sizeCode or "")
        strs[#strs + 1] = tostring(st.operationType or "")
        strs[#strs + 1] = tostring(st.airlines or "")
    end

    -- hold lines (runway/ILS/taxiway hold-position markings)
    local hold_lines = airport.hold_lines or {}
    nums[#nums + 1] = #hold_lines
    for i = 1, #hold_lines do
        if checkpoint and i % 16 == 1 then checkpoint() end
        local hl = hold_lines[i]
        nums[#nums + 1] = hl.holdType or 0
        pushCoordList(nums, hl.coords)
    end

    return nums, strs
end

--------------------------------------------------------------------------------
-- Decode: (doubles array cursor, string pool cursor) -> airport object
--------------------------------------------------------------------------------

-- A small stateful reader over the packed doubles (FFI array, 0-indexed) and the
-- length-prefixed string pool.
local function newReader(arr, numCount, pool, checkpoint)
    local ni = 0
    local pi = 1
    local byte = string.byte
    local r = {}

    function r.num()
        if checkpoint and ni % 1024 == 0 then checkpoint() end
        local v = arr[ni]
        ni = ni + 1
        return v
    end

    function r.int()
        return math.floor(r.num() + 0.5)
    end

    function r.str()
        local b0, b1, b2, b3 = byte(pool, pi), byte(pool, pi + 1), byte(pool, pi + 2), byte(pool, pi + 3)
        local len = b0 + b1 * 256 + b2 * 65536 + b3 * 16777216
        pi = pi + 4
        local s = pool:sub(pi, pi + len - 1)
        pi = pi + len
        return s
    end

    function r.id()
        local is_num = r.int()
        local s = r.str()
        if is_num == 1 then
            return tonumber(s)
        end
        return s
    end

    function r.bbox()
        if r.int() == 1 then
            return {
                min_lat = r.num(),
                max_lat = r.num(),
                min_lon = r.num(),
                max_lon = r.num(),
            }
        end
        return nil
    end

    function r.coordList()
        local n = r.int()
        local out = {}
        for i = 1, n do
            out[i] = { r.num(), r.num() }
        end
        return out
    end

    function r.triList()
        local n = r.int()
        local out = {}
        for i = 1, n do
            out[i] = { r.int(), r.int(), r.int() }
        end
        return out
    end

    function r.ringList()
        local n = r.int()
        local out = {}
        for i = 1, n do
            out[i] = r.coordList()
        end
        return out
    end

    r.numCount = numCount
    return r
end

local function decodeAirport(arr, numCount, pool, checkpoint)
    local r = newReader(arr, numCount, pool, checkpoint)

    local airport = {
        icao = r.str(),
        name = r.str(),
        runways = {},
        pavements = {},
        taxi_routes = { nodes = {}, node_by_id = {}, edges = {} },
        parking_stands = {},
        hold_lines = {},
    }
    airport.lat = r.num()
    airport.lon = r.num()
    airport.elevation = r.num()
    airport.version = r.num()
    airport.bbox = r.bbox()

    -- runways
    local rw_count = r.int()
    for i = 1, rw_count do
        local rw = {}
        rw.id1 = r.str()
        rw.id2 = r.str()
        rw.lat1 = r.num()
        rw.lon1 = r.num()
        rw.lat2 = r.num()
        rw.lon2 = r.num()
        rw.width_m = r.num()
        rw.length = r.int()
        rw.heading = r.num()
        rw.surfaceType = r.int()
        rw.lightingCode = r.int()
        rw.displaced1_m = r.num()
        rw.stopway1_m = r.num()
        rw.displaced2_m = r.num()
        rw.stopway2_m = r.num()
        rw.coords = r.coordList()
        rw.triangles = r.triList()
        rw.bbox = r.bbox()
        airport.runways[i] = rw
    end

    -- pavements
    local pv_count = r.int()
    for i = 1, pv_count do
        local pv = {}
        pv.surfaceType = r.int()
        pv.smoothness = r.num()
        pv.textureHeading = r.num()
        pv.mergedFill = r.int() == 1
        pv.description = r.str()
        pv.coords = r.coordList()
        pv.triangles = r.triList()
        pv.outline_rings = r.ringList()
        pv.holes = r.ringList()
        pv.bbox = r.bbox()
        airport.pavements[i] = pv
    end

    -- taxi nodes
    local node_count = r.int()
    for i = 1, node_count do
        local node = {}
        node.id = r.id()
        node.lat = r.num()
        node.lon = r.num()
        node.usage = r.str()
        airport.taxi_routes.nodes[i] = node
        airport.taxi_routes.node_by_id[node.id] = node
    end

    -- taxi edges
    local edge_count = r.int()
    for i = 1, edge_count do
        local edge = {}
        edge.start_id = r.id()
        edge.end_id = r.id()
        edge.direction = r.str()
        edge.edgeType = r.str()
        edge.name = r.str()
        edge.isRunway = r.int() == 1
        edge.active = {}
        local active_count = r.int()
        for a = 1, active_count do
            edge.active[a] = { mode = r.str(), runways = r.str() }
        end
        airport.taxi_routes.edges[i] = edge
    end

    -- parking stands
    local stand_count = r.int()
    for i = 1, stand_count do
        local st = {}
        st.lat = r.num()
        st.lon = r.num()
        st.heading = r.num()
        st.parkingType = r.str()
        st.aircraftClasses = r.str()
        st.name = r.str()
        st.sizeCode = r.str()
        st.operationType = r.str()
        st.airlines = r.str()
        airport.parking_stands[i] = st
    end

    -- hold lines
    local hold_count = r.int()
    for i = 1, hold_count do
        airport.hold_lines[i] = {
            holdType = r.int(),
            coords = r.coordList(),
        }
    end

    airport.ready = {
        runways = true,
        taxi_routes = true,
        parking_stands = true,
        pavements = true,
        hold_lines = true,
    }
    airport.status = "ok"
    return airport
end

--------------------------------------------------------------------------------
-- Low-level pack helpers
--------------------------------------------------------------------------------

local function packDoubles(nums, checkpoint)
    local n = #nums
    local arr = ffi.new("double[?]", n > 0 and n or 1)
    for i = 1, n do
        if checkpoint and i % 4096 == 1 then checkpoint() end
        arr[i - 1] = nums[i]
    end
    return ffi.string(arr, n * DOUBLE_SIZE), n
end

local function packPool(strs, checkpoint)
    local parts = {}
    for i = 1, #strs do
        if checkpoint and i % 16 == 1 then checkpoint() end
        local s = strs[i]
        local len = #s
        parts[#parts + 1] = string.char(
            len % 256,
            math.floor(len / 256) % 256,
            math.floor(len / 65536) % 256,
            math.floor(len / 16777216) % 256)
        parts[#parts + 1] = s
    end
    return table.concat(parts)
end

--------------------------------------------------------------------------------
-- Public API: a stateful store bound to one file path + fingerprint
--------------------------------------------------------------------------------

-- Open (or validate) the cache file and build the in-memory ICAO -> offset index
-- by scanning section headers (blobs are skipped via seek). Returns a store
-- handle. A header/arch/fingerprint mismatch yields an empty (to-be-rebuilt)
-- index; the stale file is overwritten on the next append.
function M.open(path, fingerprint, checkpoint)
    local store = {
        path = path,
        fingerprint = fingerprint,
        index = {},  -- icao -> { offset, numCount, numBytes, poolBytes }
        valid_header = false,
    }

    local f = io.open(path, "rb")
    if f then
        local fixed = f:read(FIXED_HEADER_LEN)
        if fixed and #fixed == FIXED_HEADER_LEN
            and fixed:sub(1, 8) == FILE_MAGIC
            and readU32(fixed, 9) == SCHEMA_VERSION
            and string.byte(fixed, 13) == ENDIAN_FLAG
            and string.byte(fixed, 14) == DOUBLE_SIZE
            and fixed:sub(15, 22) == fingerprintDigest(fingerprint)
        then
            store.valid_header = true
            do
                while true do
                    if checkpoint then checkpoint() end
                    -- section header: str(icao) + u32 numCount + u32 numBytes + u32 poolBytes
                    local icaoLenBytes = f:read(4)
                    if not icaoLenBytes or #icaoLenBytes < 4 then
                        break
                    end
                    local icaoLen = readU32(icaoLenBytes, 1)
                    local icao = icaoLen > 0 and f:read(icaoLen) or ""
                    if not icao or #icao ~= icaoLen then
                        break
                    end
                    local counts = f:read(12)
                    if not counts or #counts < 12 then
                        break
                    end
                    local numCount = readU32(counts, 1)
                    local numBytes = readU32(counts, 5)
                    local poolBytes = readU32(counts, 9)
                    local offset = f:seek()
                    store.index[icao] = {
                        offset = offset,
                        numCount = numCount,
                        numBytes = numBytes,
                        poolBytes = poolBytes,
                    }
                    f:seek("set", offset + numBytes + poolBytes)
                end
            end
        end
        f:close()
    end

    return store
end

-- Read one airport from the store by ICAO. Returns the airport object or nil.
function M.read(store, icao, checkpoint)
    if not store or not store.valid_header then
        return nil
    end
    local entry = store.index[icao]
    if not entry then
        return nil
    end

    local f = io.open(store.path, "rb")
    if not f then
        return nil
    end
    f:seek("set", entry.offset)
    local blob = entry.numBytes > 0 and f:read(entry.numBytes) or ""
    local pool = entry.poolBytes > 0 and f:read(entry.poolBytes) or ""
    f:close()

    if #blob ~= entry.numBytes or #pool ~= entry.poolBytes then
        return nil
    end

    local arr = ffi.new("double[?]", entry.numCount > 0 and entry.numCount or 1)
    if entry.numBytes > 0 then
        ffi.copy(arr, blob, entry.numBytes)
    end

    local ok, airport = pcall(decodeAirport, arr, entry.numCount, pool, checkpoint)
    if not ok or not airport then
        return nil
    end
    return airport
end

-- Append one airport's geometry to the store. If the on-disk file is missing or
-- has a stale header, it is (re)created with a fresh header first, dropping any
-- previously indexed (stale) airports.
function M.write(store, airport, checkpoint)
    if not store or not airport or not airport.icao then
        return false
    end

    if not store.valid_header then
        local f = io.open(store.path, "wb")
        if not f then
            return false
        end
        f:write(FILE_MAGIC)
        f:write(u32(SCHEMA_VERSION))
        f:write(string.char(ENDIAN_FLAG, DOUBLE_SIZE))
        f:write(fingerprintDigest(store.fingerprint))
        f:close()
        store.valid_header = true
        store.index = {}
    end

    local nums, strs = encodeAirport(airport, checkpoint)
    local doubleBytes, numCount = packDoubles(nums, checkpoint)
    local poolStr = packPool(strs, checkpoint)
    local icao = tostring(airport.icao)

    local f = io.open(store.path, "ab")
    if not f then
        return false
    end
    -- In append mode every write lands at end-of-file, so the section starts at
    -- the current size; the blob begins right after the section header. Computing
    -- the offset arithmetically avoids relying on ftell() semantics in "a" mode.
    local section_start = f:seek("end")
    local section_header = u32(#icao) .. icao .. u32(numCount) .. u32(#doubleBytes) .. u32(#poolStr)
    local offset = section_start + #section_header
    f:write(section_header)
    f:write(doubleBytes)
    f:write(poolStr)
    f:close()

    store.index[icao] = {
        offset = offset,
        numCount = numCount,
        numBytes = #doubleBytes,
        poolBytes = #poolStr,
    }
    return true
end

function M.has(store, icao)
    return store and store.valid_header and store.index[icao] ~= nil
end

return M
