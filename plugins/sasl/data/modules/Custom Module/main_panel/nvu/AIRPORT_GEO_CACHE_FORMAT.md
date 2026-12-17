# Airport Geometry Disk Cache — File Format

On-disk cache of fully parsed airport surface geometry for the EFB FPLN map.
Implemented by [`airport_geo_cache.lua`](airport_geo_cache.lua); written/read by
[`airport_geometry.lua`](airport_geometry.lua).

- **File:** `plugins/sasl/data/output/fpln_apt_geo_cache.dat`
- **Purpose:** skip the per-session `apt.dat` parse → Bézier sample → RDP simplify
  → GEOS triangulate pipeline. The finished `airport` object (built by
  `createAirportObject`) is a pure function of `apt.dat`, so it is persisted once
  and read back near-instantly on warm sessions.
- **Producer:** LuaJIT + FFI only (packs IEEE-754 doubles directly). There is no
  text fallback.

This is the only on-disk cache produced by the FPLN map's airport-surface renderer.
The route / GeoJSON / static-map "screen" caches (`route_cache_key`,
`geojson_cache_valid`, screen-cache RTs, etc.) are all in-memory and are not
covered here.

> **Sibling caches:** the GIS navaid/airway databases have their own on-disk
> caches with the same fully-binary conventions, documented in
> [`../../gis/GIS_CACHE_FORMAT.md`](../../gis/GIS_CACHE_FORMAT.md). This codec is a
> standalone, indexed variant (random-access by ICAO); the GIS codec
> (`gis/cache_io.lua`) is a schema-agnostic, whole-file column store.

---

## Design

A single **append-accumulating** file: one fixed file header, followed by one
**section** per airport. A section is appended each time an airport finishes
parsing. On open, section headers are scanned to build an in-memory
`ICAO → file offset` index (blobs are skipped via `seek`, never read). On a
duplicate ICAO the **latest** appended section wins (the index is overwritten as
the scan proceeds), so stale copies earlier in the file are simply ignored — no
compaction is performed.

The whole file is discarded and lazily rebuilt on **any** mismatch of magic,
schema version, host arch (endianness / `sizeof(double)`), or fingerprint digest.
The fingerprint is computed by `computeAptGeoFingerprint()` from the scenery
`apt.dat` set (paths + mtimes); when scenery changes, the fingerprint changes and
the cache self-invalidates.

Only an 8-byte **FNV-1a hash** of the fingerprint is stored, not the raw
fingerprint text — so the header carries no human-readable key/value strings
beyond the magic. On open, the caller's fingerprint is hashed and compared to the
stored digest. (A 64-bit hash collision would silently accept a stale cache;
~2⁻⁶⁴ per open — acceptable for a rebuildable cache.)

### Primitive encodings

All multi-byte integers are **little-endian**; host endianness is validated on
open, so the file is not portable across mixed-endian hosts (by design — it lives
under `data/output/`).

| Notation | Layout |
| --- | --- |
| `u8`  | 1 byte |
| `u32` | 4 bytes, little-endian unsigned |
| `f64` | 8 bytes, native IEEE-754 double (`ffi.string` of a `double[]`) |
| `str` | `u32` length `N`, then `N` raw bytes (any byte value; **not** NUL-terminated) |

> Strings are length-prefixed, so tabs/newlines/arbitrary bytes in an ICAO or
> pool string are stored verbatim. (The pre-v3 format used tab-delimited text
> headers and could be corrupted by such bytes; the fingerprint is no longer
> stored as a string at all — see the file header.)

---

## File layout

```
File header  (fixed 22 bytes)
  magic       u8[8]   "T154AGC\0"
  version     u32     schema version (currently 4)
  endian      u8      1 = little-endian host, 0 = big-endian
  doubleSize  u8      sizeof(double) — always 8 in practice
  fpDigest    u8[8]   FNV-1a 64-bit hash of the apt.dat fingerprint (LE)

Section  (repeated, one per appended airport)
  icao        str     airport ICAO (index key)
  numCount    u32     number of f64 values in the double blob
  numBytes    u32     byte length of the double blob (== numCount * doubleSize)
  poolBytes   u32     byte length of the string pool
  doubleBlob  f64[numCount]   packed numeric stream (see traversal)
  stringPool  str-concat      packed string stream (concatenated `str` records)
```

The section's blob offset stored in the index is
`section_start + len(icao str + numCount + numBytes + poolBytes)`, i.e. the first
byte of `doubleBlob`. Because writes happen in append (`"ab"`) mode, the offset is
computed arithmetically from `seek("end")` rather than trusting `ftell` semantics.

---

## Section payload — traversal order

`doubleBlob` and `stringPool` are two parallel streams. Decoding walks a **fixed
traversal** of the `airport` object, pulling the next `f64` from the blob or the
next `str` from the pool as each field requires. Encoder (`encodeAirport`) and
decoder (`decodeAirport`) must stay in lockstep — any change to this order is a
breaking change and **must** bump `SCHEMA_VERSION`.

Sub-structures (reused below):

- **bbox** → `u8` present-flag; if `1`, then `min_lat, max_lat, min_lon, max_lon`
  (4× f64). If `0`, decodes to `nil`.
- **coordList** → `count` (f64), then `count` × (`x`, `y`) f64 pairs.
- **triList** → `count` (f64), then `count` × (`a`, `b`, `c`) integer triples
  (stored as f64, rounded on read).
- **ringList** → `count` (f64), then `count` × **coordList**.
- **id** (taxi node / edge endpoint, may be number or string) → `isNumber` flag
  (f64: 1/0) in the blob, plus the stringified value in the pool. Round-trips back
  to a number when the flag is set.

Field-by-field order:

1. **airport header** — `icao` (str), `name` (str), then `lat, lon, elevation,
   version` (4× f64), then **bbox**.
2. **runways** — `count` (f64), then per runway:
   `id1` (str), `id2` (str), `lat1, lon1, lat2, lon2, width_m, length, heading,
   surfaceType, lightingCode, displaced1_m, stopway1_m, displaced2_m, stopway2_m`
   (14× f64), **coordList** (`coords`), **triList** (`triangles`), **bbox**.
3. **pavements** — `count` (f64), then per pavement:
   `surfaceType, smoothness, textureHeading, mergedFill` (4× f64; `mergedFill` is
   1/0), `description` (str), **coordList** (`coords`), **triList** (`triangles`),
   **ringList** (`outline_rings`), **ringList** (`holes`), **bbox**.
4. **taxi nodes** — `count` (f64), then per node: **id**, `lat, lon` (2× f64),
   `usage` (str).
5. **taxi edges** — `count` (f64), then per edge: `start_id` (**id**),
   `end_id` (**id**), `direction` (str), `edgeType` (str), `name` (str),
   `isRunway` (f64: 1/0), then `activeCount` (f64) followed by `activeCount` ×
   (`mode` str, `runways` str).
6. **parking stands** — `count` (f64), then per stand: `lat, lon, heading`
   (3× f64), `parkingType, aircraftClasses, name, sizeCode, operationType,
   airlines` (6× str).
7. **hold lines** — `count` (f64), then per line: `holdType` (f64), **coordList**
   (`coords`).

On decode the reconstructed airport is marked
`ready = { runways, taxi_routes, parking_stands, pavements, hold_lines = true }`
and `status = "ok"`, and `taxi_routes.node_by_id` is rebuilt from the node list.

---

## Public API (`airport_geo_cache.lua`)

| Function | Behavior |
| --- | --- |
| `M.open(path, fingerprint)` | Open + validate the file, scan section headers into `store.index`. Returns a store handle. Mismatch → `valid_header = false` and an empty index (rebuilt on next write). |
| `M.has(store, icao)`        | `true` if the store is valid and holds a section for `icao`. |
| `M.read(store, icao)`       | Seek to the indexed offset, read the blob + pool, decode and return the airport object (or `nil` on any short read / decode error). |
| `M.write(store, airport)`   | Append one airport section. If the file is missing or has a stale header, it is first (re)created with a fresh header, dropping previously indexed sections. |

---

## Schema version history

| Version | Change |
| --- | --- |
| 2 | Per-runway displaced/stopway scalars; `airport.hold_lines` array. |
| 3 | Fully binary container (replaced the text-header / binary-blob hybrid). Header and section headers are now length-prefixed binary records instead of tab-delimited text lines. |
| 4 | Fingerprint stored as an 8-byte FNV-1a hash instead of the raw text string; the file header is now a fixed 22 bytes with no readable key/value text. |

Bump `SCHEMA_VERSION` in `airport_geo_cache.lua` whenever the traversal above or
the upstream `airport` object layout changes; old files are then discarded and
rebuilt lazily.
