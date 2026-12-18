-- gis/cache_io.lua: schema-agnostic disk codec for the navaid/airway map caches.
--
-- Primary format is a compact binary blob (FFI) so the one-time warm-load parse
-- is ~7x faster than tokenizing text. A pure-Lua text format is kept as a
-- fallback for the (unexpected) case where the FFI library is unavailable.
--
-- A "section" is an array of plain record tables described by column-name lists:
--   { name = "vor", records = {...},
--     doubleCols = { "lat", "lon", "alt", "freq", "heading", "hasDME" },
--     stringCols = { "id", "name" } }
-- All numeric columns are stored as IEEE doubles (ints fit exactly); booleans are
-- coerced to 1/0 on write and returned as 1/0 numbers on read. Strings live in a
-- length-prefixed pool. On read, each record is rebuilt as a fresh table keyed by
-- the same column names.
--
-- The binary container is FULLY BINARY (little-endian u32 counts + length-
-- prefixed strings for the header AND every section header — no text lines mixed
-- in with the double-blobs). Endianness / sizeof(double) are validated on read so
-- a file written for one ABI is rejected (then rebuilt) on a mismatching machine.
-- The byte layout is documented in GIS_CACHE_FORMAT.md (this directory).

local M = {}

local HAS_FFI, ffi = pcall(require, "ffi")
local HAS_BIT, bit = pcall(require, "bit")

local BIN_MAGIC = "T154BCAC"          -- 8 bytes
-- v2: fully binary container (was text-header / binary-blob hybrid).
-- v3: fingerprint stored as an 8-byte hash instead of the raw text string.
local BIN_VERSION = 3
local TXT_MAGIC = "T154TCAC"          -- 8 bytes

-- Encode a 32-bit unsigned integer as 4 little-endian bytes.
local function u32(n)
    n = n % 4294967296
    return string.char(
        n % 256,
        math.floor(n / 256) % 256,
        math.floor(n / 65536) % 256,
        math.floor(n / 16777216) % 256)
end

-- Stable 64-bit FNV-1a digest of the fingerprint, as 8 little-endian bytes. The
-- binary header stores this hash rather than the raw fingerprint string so it
-- carries no human-readable text; on read we hash the caller's fingerprint and
-- compare. (Only reachable when HAS_FFI, i.e. the binary path is in use.)
local function fingerprintDigest(fp)
    fp = fp or ""
    local h = 0xcbf29ce484222325ULL
    local prime = 0x100000001b3ULL
    for i = 1, #fp do
        h = bit.bxor(h, string.byte(fp, i))
        h = h * prime
    end
    return ffi.string(ffi.new("uint64_t[1]", h), 8)
end

-- Decode 4 little-endian bytes at 1-based position `pos` into a u32, or nil if
-- the buffer is too short.
local function readU32(s, pos)
    local b0, b1, b2, b3 = string.byte(s, pos, pos + 3)
    if not b3 then
        return nil
    end
    return b0 + b1 * 256 + b2 * 65536 + b3 * 16777216
end

-- Read one length-prefixed string (u32 len + bytes) from an open file handle.
-- Returns the string, or nil on clean EOF / truncation (caller disambiguates).
local function freadStr(f)
    local lenBytes = f:read(4)
    if not lenBytes or #lenBytes < 4 then
        return nil
    end
    local len = readU32(lenBytes, 1)
    if len == 0 then
        return ""
    end
    local s = f:read(len)
    if not s or #s ~= len then
        return nil
    end
    return s
end

local function numField(rec, col)
    local v = rec[col]
    return tonumber(v) or (v and 1 or 0)
end

local function strField(rec, col)
    return tostring(rec[col] or "")
end

--------------------------------------------------------------------------------
-- Binary codec (FFI)
--------------------------------------------------------------------------------

local function writeBinary(path, fingerprint, sections)
    local f = io.open(path, "wb")
    if not f then
        return false
    end

    -- file header: magic(8) + version(u32) + endian(u8) + doubleSize(u8) + fpDigest(8)
    f:write(BIN_MAGIC)
    f:write(u32(BIN_VERSION))
    f:write(string.char(ffi.abi("le") and 1 or 0, ffi.sizeof("double")))
    f:write(fingerprintDigest(fingerprint))

    for _, sec in ipairs(sections) do
        local records = sec.records
        local dcols = sec.doubleCols
        local scols = sec.stringCols
        local n = #records
        local nd = #dcols
        local ns = #scols

        -- numeric columns -> one contiguous (aligned) double array
        local arr = ffi.new("double[?]", n * nd > 0 and n * nd or 1)
        local idx = 0
        for i = 1, n do
            local rec = records[i]
            for c = 1, nd do
                arr[idx] = numField(rec, dcols[c])
                idx = idx + 1
            end
        end
        local doubleBytes = ffi.string(arr, n * nd * ffi.sizeof("double"))

        -- string columns -> length-prefixed pool (uint32 LE len + bytes)
        local pool = {}
        for i = 1, n do
            local rec = records[i]
            for c = 1, ns do
                local s = strField(rec, scols[c])
                local len = #s
                pool[#pool + 1] = string.char(
                    len % 256,
                    math.floor(len / 256) % 256,
                    math.floor(len / 65536) % 256,
                    math.floor(len / 16777216) % 256)
                pool[#pool + 1] = s
            end
        end
        local poolStr = table.concat(pool)

        -- section header: name(str) + n(u32) + nd(u32) + ns(u32) + poolBytes(u32)
        -- + ns string-column names (str each). doubleCol names are NOT stored;
        -- the caller supplies them via `spec` on read (positional mapping).
        f:write(u32(#sec.name))
        f:write(sec.name)
        f:write(u32(n))
        f:write(u32(nd))
        f:write(u32(ns))
        f:write(u32(#poolStr))
        for c = 1, ns do
            f:write(u32(#scols[c]))
            f:write(scols[c])
        end
        f:write(doubleBytes)
        f:write(poolStr)
    end

    f:close()
    return true
end

local function readBinary(f, fingerprint)
    -- file header already consumed and validated by M.read
    local out = {}
    while true do
        -- section header: name(str) + n,nd,ns,poolBytes(u32) + scols(str each)
        local nameLenBytes = f:read(4)
        if nameLenBytes == nil then
            break  -- clean EOF between sections
        end
        if #nameLenBytes < 4 then
            f:close()
            return nil
        end
        local nameLen = readU32(nameLenBytes, 1)
        local name = nameLen > 0 and f:read(nameLen) or ""
        if not name or #name ~= nameLen then
            f:close()
            return nil
        end

        local counts = f:read(16)
        if not counts or #counts < 16 then
            f:close()
            return nil
        end
        local n = readU32(counts, 1)
        local nd = readU32(counts, 5)
        local ns = readU32(counts, 9)
        local poolBytes = readU32(counts, 13)

        local scols = {}
        for c = 1, ns do
            local col = freadStr(f)
            if col == nil then
                f:close()
                return nil
            end
            scols[c] = col
        end

        -- doubles: read exact byte count, copy into an aligned ffi array
        local doubleBytes = n * nd * ffi.sizeof("double")
        local blob = doubleBytes > 0 and f:read(doubleBytes) or ""
        local arr = ffi.new("double[?]", n * nd > 0 and n * nd or 1)
        if doubleBytes > 0 then
            ffi.copy(arr, blob, doubleBytes)
        end

        -- strings: read the whole pool, walk it with byte/sub
        local pool = poolBytes > 0 and f:read(poolBytes) or ""

        local records = {}
        local p = 1
        local b = string.byte
        for i = 1, n do
            local rec = {}
            local base = (i - 1) * nd
            -- doubleCols names aren't stored; caller passes them to M.read via spec.
            -- We stash the raw doubles array slice positionally; caller maps names.
            rec.__d = arr
            rec.__dbase = base
            for c = 1, ns do
                local b0, b1, b2, b3 = b(pool, p), b(pool, p + 1), b(pool, p + 2), b(pool, p + 3)
                local len = b0 + b1 * 256 + b2 * 65536 + b3 * 16777216
                p = p + 4
                rec[scols[c]] = pool:sub(p, p + len - 1)
                p = p + len
            end
            records[i] = rec
        end

        out[name] = { records = records, nd = nd }
    end
    f:close()
    return out
end

--------------------------------------------------------------------------------
-- Text codec (fallback) - single-match parse, no per-line field table
--------------------------------------------------------------------------------

local function cleanField(text)
    return (tostring(text or "")):gsub("[\t\r\n]", " ")
end

local function writeText(path, fingerprint, sections)
    -- "wb" so no platform \r is inserted; readers open "rb" for a clean round-trip.
    local f = io.open(path, "wb")
    if not f then
        return false
    end
    f:write(string.format("%s\t%d\t%s\n", TXT_MAGIC, BIN_VERSION, fingerprint))

    local buf = {}
    local function flush()
        f:write(table.concat(buf)); buf = {}
    end
    for _, sec in ipairs(sections) do
        local records, dcols, scols = sec.records, sec.doubleCols, sec.stringCols
        f:write(string.format("@%s\t%d\t%s\t%s\n", sec.name, #records,
            table.concat(dcols, ","), table.concat(scols, ",")))
        for i = 1, #records do
            local rec = records[i]
            local parts = {}
            for c = 1, #dcols do
                parts[#parts + 1] = string.format("%.10g", numField(rec, dcols[c]))
            end
            for c = 1, #scols do
                parts[#parts + 1] = cleanField(rec[scols[c]])
            end
            buf[#buf + 1] = table.concat(parts, "\t") .. "\n"
            if #buf >= 4096 then flush() end
        end
    end
    flush()
    f:close()
    return true
end

local function readText(f)
    local out = {}
    local section, dcols, scols, pat
    for line in f:lines() do
        line = line:gsub("\r$", "")
        local name, dcsv, scsv = line:match("^@([%w]+)\t%d+\t(.-)\t(.*)$")
        if name then
            dcols, scols = {}, {}
            for col in dcsv:gmatch("[^,]+") do dcols[#dcols + 1] = col end
            for col in scsv:gmatch("[^,]+") do scols[#scols + 1] = col end
            local caps = {}
            for _ = 1, #dcols + #scols do caps[#caps + 1] = "([^\t]*)" end
            pat = "^" .. table.concat(caps, "\t") .. "$"
            section = { records = {}, dcols = dcols, scols = scols }
            out[name] = section
        elseif section then
            local v = { line:match(pat) }
            if #v == #dcols + #scols then
                local rec = {}
                for c = 1, #dcols do rec[dcols[c]] = tonumber(v[c]) end
                for c = 1, #scols do rec[scols[c]] = v[#dcols + c] end
                section.records[#section.records + 1] = rec
            end
        end
    end
    f:close()
    return out
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------

-- Write sections to disk. Uses binary when FFI is available, else text.
function M.write(path, fingerprint, sections)
    if HAS_FFI and HAS_BIT then
        return writeBinary(path, fingerprint, sections)
    end
    return writeText(path, fingerprint, sections)
end

-- Read sections from disk, validating magic/arch/fingerprint. Returns a table
-- keyed by section name. For binary sections, numeric columns are exposed via a
-- positional helper: call rec helpers below. To keep callers uniform, M.read
-- accepts the same `sections` spec used for writing (name -> doubleCols) so it
-- can map the positional doubles back to named fields. Returns nil on any
-- mismatch (caller should rebuild from source).
function M.read(path, fingerprint, spec)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    -- Both magics are exactly 8 bytes; sniff them without consuming a text line.
    local magic = f:read(8)
    if magic == BIN_MAGIC then
        if not (HAS_FFI and HAS_BIT) then
            f:close()
            return nil
        end
        -- file header remainder: version(u32) + endian(u8) + doubleSize(u8) + fpDigest(8)
        local hdr = f:read(14)
        if not hdr or #hdr < 14 then
            f:close()
            return nil
        end
        local ver = readU32(hdr, 1)
        local endian = string.byte(hdr, 5)
        local dsize = string.byte(hdr, 6)
        if ver ~= BIN_VERSION
            or endian ~= (ffi.abi("le") and 1 or 0)
            or dsize ~= ffi.sizeof("double")
            or hdr:sub(7, 14) ~= fingerprintDigest(fingerprint) then
            f:close()
            return nil
        end
        local raw = readBinary(f, fingerprint)
        if not raw then return nil end
        -- map positional doubles -> named fields using the caller's spec
        local specByName = {}
        for _, sec in ipairs(spec) do specByName[sec.name] = sec.doubleCols end
        local out = {}
        for name, secRaw in pairs(raw) do
            local dcols = specByName[name]
            local records = secRaw.records
            if dcols then
                for i = 1, #records do
                    local rec = records[i]
                    local arr, base = rec.__d, rec.__dbase
                    rec.__d, rec.__dbase = nil, nil
                    for c = 1, #dcols do
                        rec[dcols[c]] = arr[base + c - 1]
                    end
                end
            end
            out[name] = { records = records }
        end
        return out
    elseif magic == TXT_MAGIC then
        -- Text format is fully line-based; rewind and parse the header line.
        f:seek("set", 0)
        local header = (f:read("*line") or ""):gsub("\r$", "")
        local _, ver, fp = header:match("^(%S+)\t(%d+)\t(.*)$")
        if tonumber(ver) ~= BIN_VERSION or fp ~= fingerprint then
            f:close()
            return nil
        end
        local raw = readText(f)
        local out = {}
        for name, sec in pairs(raw) do
            out[name] = { records = sec.records }
        end
        return out
    end

    f:close()
    return nil
end

M.HAS_FFI = HAS_FFI

return M
