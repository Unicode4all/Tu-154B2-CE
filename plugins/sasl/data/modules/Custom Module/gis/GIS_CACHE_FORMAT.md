# GIS Navaid / Airway Disk Cache — File Format

On-disk caches of the parsed, resolved GIS databases used by the FPLN map and the
PA-3 moving map. A single schema-agnostic codec, [`cache_io.lua`](cache_io.lua),
serializes both. It is a sibling of the airport-geometry cache
([`../main_panel/nvu/AIRPORT_GEO_CACHE_FORMAT.md`](../main_panel/nvu/AIRPORT_GEO_CACHE_FORMAT.md))
and follows the same fully-binary conventions.

| File | Producer | Contents |
| --- | --- | --- |
| `plugins/sasl/data/output/fpln_navaid_cache.dat` | [`navaid_database.lua`](navaid_database.lua) | VOR/NDB/DME/fix/airport from `earth_nav.dat`/`earth_fix.dat`, plus RSBN (`rsbn.dat`) and VLF (`rsdn_*.dat`) beacons |
| `plugins/sasl/data/output/fpln_airway_cache.dat` | [`airway_database.lua`](airway_database.lua) | Resolved high/low airway segments from `earth_awy.dat` (fix coords already resolved against the navaid DB) |

**Purpose:** the one-time warm-load of a binary blob is ~7× faster than
re-tokenizing the source `.dat` files and re-resolving airway fixes. Both caches
self-invalidate when their source fingerprint changes.

---

## Container model

The codec is **schema-agnostic**: it knows nothing about navaids or airways. A
file is a list of named **sections**, each an array of record tables described by
column-name lists supplied by the caller (`buildNavaidSpec` /`buildAirwaySpec`):

```lua
{ name = "vor", records = {...},
  doubleCols = { "lat", "lon", "alt", "freq", "heading", "hasDME" },
  stringCols = { "id", "name" } }
```

- Every numeric column is stored as an IEEE-754 **double** (integers fit exactly).
  Booleans are coerced to `1`/`0` on write and returned as `1`/`0` numbers.
- String columns live in a per-section length-prefixed **pool**.
- **`doubleCols` names are NOT stored on disk.** The reader receives the same
  `spec` used for writing and maps the positional double stream back onto field
  names. `stringCols` names *are* stored (so string decoding is self-describing).
- On read, each record is rebuilt as a fresh table keyed by the column names.

There are **two** container encodings sharing this model, selected by whether
LuaJIT FFI is available. They are distinguished by an 8-byte magic:

| Magic | Encoding | Written when |
| --- | --- | --- |
| `T154BCAC` | Binary (this doc, primary) | FFI available (normal case) |
| `T154TCAC` | Text fallback (below) | FFI unavailable |

`M.read` sniffs the first 8 bytes and dispatches. On **any** mismatch of magic,
version, host ABI (binary only), or fingerprint it returns `nil`, and the caller
rebuilds from source. Whole-file replacement only — no in-place update.

---

## Primitive encodings (binary)

All integers little-endian; host endianness and `sizeof(double)` are validated on
read, so the file is not portable across mismatching ABIs (by design — it lives
under `data/output/`).

| Notation | Layout |
| --- | --- |
| `u8`  | 1 byte |
| `u32` | 4 bytes, little-endian unsigned |
| `f64` | 8 bytes, native IEEE-754 double |
| `str` | `u32` length `N`, then `N` raw bytes (any byte value; not NUL-terminated) |

> Length-prefixed strings make every field binary-safe: tabs, newlines, commas,
> spaces — all stored verbatim. (The pre-v2 binary format used a tab-delimited
> text header and a comma-separated column list, which those bytes could corrupt.)
>
> The fingerprint itself is not stored as a string at all: only an 8-byte
> **FNV-1a hash** of it lives in the header (compared for equality on read), so the
> header carries no human-readable key/value text beyond the magic. A 64-bit
> collision would silently accept a stale cache (~2⁻⁶⁴ per open — fine for a
> rebuildable cache).

---

## Binary layout (`T154BCAC`, version 3)

```
File header  (fixed 22 bytes)
  magic       u8[8]   "T154BCAC"
  version     u32     BIN_VERSION (currently 3)
  endian      u8      1 = little-endian host, 0 = big-endian
  doubleSize  u8      sizeof(double) — always 8 in practice
  fpDigest    u8[8]   FNV-1a 64-bit hash of the source fingerprint (LE)

Section  (repeated until EOF, one per spec entry)
  name        str     section name (e.g. "vor", "awy")
  n           u32     record count
  nd          u32     number of double columns
  ns          u32     number of string columns
  poolBytes   u32     byte length of the string pool
  strCols     str[ns] the ns string-column names (doubleCols are NOT stored)
  doubleBlob  f64[n*nd]   row-major: record 0's nd doubles, then record 1's, ...
  stringPool  ...         n*ns length-prefixed strings, row-major
                          (record 0 col 0, record 0 col 1, ..., record 1 col 0, ...)
```

`doubleBlob` is one contiguous, naturally aligned array copied straight into an
FFI `double[]`. Sections are read sequentially until a clean EOF at a section
boundary; a short read mid-section is treated as corruption (→ `nil` → rebuild).

---

## Text fallback (`T154TCAC`)

Used only when FFI is unavailable. Fully line-based, tab-separated, opened `"wb"`
so no platform `\r` is inserted. Tabs/CRs/LFs inside string fields are replaced
with spaces on write (lossy — acceptable for the fallback path). Unlike the binary
format, the text header **does** store the `doubleCols` names.

```
line   : "T154TCAC" \t version \t fingerprint
per section:
  line : @<name> \t <recordCount> \t <doubleCols csv> \t <stringCols csv>
  rows : <doubleCols...> \t <stringCols...>   (one line per record, %.10g doubles)
```

---

## Section specs (as of writing)

**Navaid cache** (`buildNavaidSpec`, `navaid_database.lua`) — 6 sections:

| Section | doubleCols | stringCols |
| --- | --- | --- |
| `vor`     | lat, lon, alt, freq, heading, hasDME | id, name |
| `ndb`     | lat, lon, alt, freq, heading, hasDME | id, name |
| `fix`     | lat, lon, alt, freq, heading, hasDME | id, name |
| `airport` | lat, lon, alt | id, name |
| `rsbn`    | lat, lon, alt, freq, channel | id, name |
| `vlf`     | type, lat, lon, freq, power | id, name, system |

**Airway cache** (`buildAirwaySpec`, `airway_database.lua`) — 1 section:

| Section | doubleCols | stringCols |
| --- | --- | --- |
| `awy` | startType, endType, level, baseAlt, topAlt, startLat, startLon, endLat, endLon | startId, startRegion, endId, endRegion, direction, airwayNames |

The airway cache stores **resolved** segments (fix lat/lon already looked up), and
its fingerprint folds in *both* the `earth_awy.dat` AIRAC cycle *and* the full
navaid source fingerprint — so re-resolving is skipped only when both are stable.

---

## Fingerprints

| Cache | Composed from (`compute…Fingerprint`) |
| --- | --- |
| Navaid  | `earth_nav.dat` + `earth_fix.dat` AIRAC cycles, plus `rsbn.dat` / `rsdn_alpha.dat` / `rsdn_omega.dat` file sizes |
| Airway  | `earth_awy.dat` AIRAC cycle + the full navaid fingerprint above |

---

## Public API (`cache_io.lua`)

| Function | Behavior |
| --- | --- |
| `M.write(path, fingerprint, sections)` | Write all sections. Binary if `M.HAS_FFI`, else text. Whole-file (re)create. |
| `M.read(path, fingerprint, spec)`      | Validate + load. Returns `{ [name] = { records = {...} } }`, or `nil` on any mismatch. `spec` must match what was written (supplies positional `doubleCols`). |
| `M.HAS_FFI`                            | Whether the binary path is active. |

---

## Version history

| `BIN_VERSION` | Change |
| --- | --- |
| 1 | Original binary format: text file-header + `@name…` text section headers interleaved with binary double-blobs. |
| 2 | Fully binary container — length-prefixed strings + `u32` counts for the file header and every section header; no text lines mixed with blobs. |
| 3 | Fingerprint stored as an 8-byte FNV-1a hash instead of the raw text string; the file header is now a fixed 22 bytes with no readable key/value text. |

Bump `BIN_VERSION` in `cache_io.lua` whenever the binary container layout changes;
old files fail validation and are rebuilt from source.
