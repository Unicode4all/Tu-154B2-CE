# PA-3 standalone scroll renderer

Renders the PA-3 moving-map scroll to SVG without X-Plane, by running the real
`moving_map.lua` drawing code against a headless SASL shim.

```
luajit render.lua <plan.json> [out.svg] [--log]
```

Options:

- `--app=ICAO:PROC.TRANS` / `--sid=ICAO:PROC.TRANS` / `--star=ICAO:PROC.TRANS` select a CIFP
  procedure for the arrival / departure chart, as the FPL editor would (e.g.
  `--app=UWUU:I14RY.RG27B`, `--star=UWUU:OGME3T`, `--sid=USRR:KARP1E`). A `--star` is drawn on the
  arrival chart before the approach. Without them the airport charts show no procedure.
- `--rnav` lets `--app` / `--sid` select RNAV procedures (e.g. `--sid=UUEE:KOGO3E.RW06R`), like
  the FPL editor's RNAV option.
- `--lang=ru|en` sets the EFB language the airport charts and route scroll follow.
- `--arrival-leg-strip` keeps the last route leg's own strip and draws the arrival chart before it,
  like the EFB option ПА-3 → Схемы → Полоса последнего участка.
- `--chart=arrival|departure` writes only that airport chart, to `<plan>.<chart>.svg`; the
  browser will not paint far down a full 37 000 px scroll, so use this to look at charts.

- `plan.json` is an NVU flight plan saved from the editor (e.g. `pa3/gen_plans/USRR-UWUU.json`).
- Default output is `<aircraft>/pa3/renders/<plan>.svg` (git-ignored).
- Nav data comes from the GIS disk caches in `plugins/sasl/data/output/` (navaids, airways,
  airport geometry), which the sim writes on first use, plus CIFP from the X-Plane install
  two folders above the aircraft. Magnetic variation comes from `mag_dec.dat`.

## Viewing

Serve the aircraft folder (the `pa3-render-view` entry in `.claude/launch.json` runs
`python -m http.server 8765` there) and open:

```
http://localhost:8765/plugins/sasl/data/modules/Custom%20Module/main_panel/nvu/pa3_render/viewer.html?f=/pa3/renders/<plan>.svg
```

The viewer starts at the bottom of the scroll (start of the flight), has zoom, and a
"Tablet window" toggle that frames the 2048 px slice the cockpit shows. It inlines the SVG
rather than using `<img>`, because browsers do not load `@font-face` fonts (ISOCPEUR,
morse) inside image-loaded SVGs.

Topographic layers (graticule, isogones, hydrography) come from `pa3_topo.lua` and the
Natural Earth shapefiles in `<aircraft>/data/geo/vector/`, read per leg through the native
GIS bridge (`3rd-modules/t154_gis_native`), which luajit loads over FFI as the sim does;
they render here exactly as in the sim. Without the bridge there is no hydrography.

## How it works

- `headless_sasl.lua` stubs properties, `include`/`request`, `sasl.*` and the X-Plane nav
  lookups (served from the GIS navaid cache), and replaces `sasl.gl` with a recorder.
- The PA-3 draws only sections meeting each 4096 px tile and reuses route label placements
  within that redraw. The recorder captures every tile in scroll coordinates, with viewport
  clips so sections crossing tile boundaries are joined as they are in the sim.
- SASL draws with y up; the SVG is flipped so the start of the route is at the bottom.
- `measureText` uses ISOCPEUR's advance widths (`isocpeur_widths.lua`, generated from the
  TTF with fontTools); Morse is approximated.
- ILS/LOC lookups (`findNavAid` NAV_ILS/NAV_LOCALIZER) read `earth_nav.dat` rows 4/5, since
  the GIS cache has no localizers.
- Not reproduced: the hand-drawn paper shader, custom PNG scrolls.

## Tile regression check

`test_tiles.lua` accepts the same plan, output path and procedure options as `render.lua`.
It compares visible drawing commands in every tile with a single-pass full-scroll reference,
checks that label collision searches run once per redraw, then repeats after toggling FIX
visibility. It also reports drawing submissions saved by skipping off-tile sections.

```
luajit test_tiles.lua <plan.json> [out.svg] [--app=ICAO:PROC.TRANS] [--arrival-leg-strip]
```

`test_content.lua` takes the same arguments and checks real CIFP charts for retained selected-fix
speed restrictions, separate MAPt visits, consistent FAF ranges, drawn units/north labels,
and route-scroll captions switching language even without airport charts.
