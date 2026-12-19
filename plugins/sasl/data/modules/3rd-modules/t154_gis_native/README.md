# t154_gis_native

Native GIS bridge for the NVU/FPLN editor static map layers.

## Scope

- Queue pavement triangulation on one C++17 worker per Lua module on Windows, Linux and macOS.
  The module owns the queue and releases it on unload. Dropping a pending job skips its
  queued work. Older binaries use synchronous triangulation until rebuilt.
- Load vector layers with GDAL/OGR.
- Use GEOS through the bridge for validity repair before geometry extraction.
- Build native LOD geometry and viewport-filtered projected draw caches.
- Return renderer-ready typed arrays through the `3rd-modules/t154_gis_native.lua` FFI wrapper.
- Run cold layer ingestion and projected-cache jobs at Windows background priority to
  minimize contention with X-Plane's foreground simulation thread.
- Keep all native GIS result transfer on typed cdata APIs; the bridge does not serialize JSON.
- Raw feature queries (`t154_gis_query_features`, Lua `queryFeatures`): the lon/lat
  geometry and selected attributes of the features intersecting a rectangle, through the OGR
  spatial filter, for consumers that project geometry themselves (the PA-3 topographic base).
  No validity repair, LOD or projection; rectangles past ±180° longitude wrap.
- Navaid spatial index (`t154_gis_rebuild_navaid_index`, `t154_gis_query_navaids`). The FPLN
  map queries it with `t154_gis_query_navaid_indices`, which returns only each match's position
  in the record array passed to the rebuild; the Lua wrapper hands back its own record tables,
  avoiding a per-record copy out of native memory (~8 ms for 7k records). The wrapper falls back
  to the copying query when an older DLL lacks the export.

The first integration pass intentionally leaves SASL drawing, route editing, live navaids/airways,
NOTAMs, and airport `apt.dat` parsing in Lua.

## Expected Outputs

- Windows: `win64.dll`
- Linux: `lin64.so`
- macOS: `mac.dylib`

On Windows, CMake also copies dependent runtime DLLs discovered through
`$<TARGET_RUNTIME_DLLS:t154_gis_native>` into `vendor/win64`.

## Build Example

```powershell
cmake -S . -B build-win64 -DCMAKE_TOOLCHAIN_FILE=C:/vcpkg/scripts/buildsystems/vcpkg.cmake -A x64
cmake --build build-win64 --config Release
```

Required packages: GDAL and GEOS with the GEOS C API.
Linux and macOS builds link to these libraries dynamically, so their runtime
libraries must be available to the system loader.

The GitHub Actions workflow `Build native modules` builds the Linux library and
Apple Silicon macOS library and publishes them with the existing Windows
library in the `native-modules-all-platforms` artifact.
