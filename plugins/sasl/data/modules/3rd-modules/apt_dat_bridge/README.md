# apt.dat Bridge

Native `apt.dat` locator used by `3rd-modules/apt_dat.lua`.

## Scope

- Memory-map the X-Plane `apt.dat` file
- Build an in-memory ICAO -> block span table on a background worker
- Return one raw airport block to Lua on demand
- For airports overridden by custom scenery, retain the final file's block
  separately. Lua can request it for missing pavement polygons without
  changing the primary lookup used by other consumers.

The bridge does not parse runways or pavement geometry. Lua keeps the existing
geometry semantics and only stops doing full-file text scans on the main thread.

## Expected Outputs

- Windows: `win64.dll`
- Linux: `lin64.so`
- macOS: `mac.dylib`

The GitHub Actions workflow `Build native modules` builds the Linux library and
Apple Silicon macOS library and publishes them with the existing Windows
library in the `native-modules-all-platforms` artifact.
