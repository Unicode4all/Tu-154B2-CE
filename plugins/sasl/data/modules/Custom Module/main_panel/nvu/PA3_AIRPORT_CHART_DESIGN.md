# PA-3 airport chart

Status: implemented 2026-10-24 (`pa3_chart_model.lua`, `pa3_chart_draw.lua`); replaced the old
`drawPeriodAirportChart` renderer in `moving_map.lua`.

References (Russian AIP, https://auth.caica.ru/ANI_Official/Aip/html/rus.htm):
- UWUU AD 2.1-99 "ILS Y RWY 14R" (DME-arc scheme; matches X-Plane CIFP `I14RY`) and
  AD 2.1-97 "ILS Z RWY 14R" — page format template.
- GEN 2.3 "Условные знаки на картах", pp. 2.3-8 … 2.3-10: approach-chart symbology.
- GEN 2.2: official Russian abbreviations (table below).
- РЛЭ Ту-154Б кн.1 §4.3.13.2 (p.683-684): PA-3 airport map-schemes, aerodrome coordinates.

## Fixed constraints

- **Scale 1:500 000** (25.6 px/km, `PA3_SCALE_ALT`), the PA-3 Аэродр. scale. 2048 px = 80 km.
- **A page with a terminal procedure is as long as the scheme.** A departure plan reaches the
  SID's last fix, the first ППМ; an arrival plan reaches the STAR's entry when the FPL has a STAR
  (`opts.starLegs` / `opts.starIdent`, from `normal_fpln.procedures.star` through
  `selectedProcedureForChart(fpln, "star")`). Such pages take the height the scheme needs up to
  `LAYOUT.planMaxExtended` (5 200 px = 203 km); the plain approach page keeps `planMax`
  (2 600 px = 101 km). Otherwise a long scheme is cut in half (UUEE KOGO3K RW24R is 144 km:
  MOLZI → KOGOM fell off the page; UWUU OGME3T + ILS Y RWY 14R is 161 km). A scheme still longer
  than 5 200 px is cropped at its far end, keeping the aerodrome on the page. These pages are
  taller than the 2048 px tablet window and are read by scrolling, like the tape itself.
- **An arrival carries its STAR.** The STAR legs are drawn before the approach's own legs, in the
  same weight as the selected transition (`path.style = "star"`): the STAR is the route, the other
  initial transitions stay thin alternatives. It is not part of the profile, which stays the
  approach's. The header names it before the approach ("OGME3T / ILS Y ВПП 14П"). The page is
  80 km wide, so a STAR entering more than ~40 km off the axis leaves the sheet sideways: its path
  is clipped and a fix just outside keeps its flag at the frame edge, without a symbol.
- **Orientation: landing course up, runway centre on the tape axis (Z = 0).** In the airport
  area the NVU counts Z/S from the runway centre along the landing direction (РЛЭ §4.3.13.2
  (4)-(5)), so the chart is drawn in that frame: `layout.axisX` / `layout.originY` are the
  runway centre, `layout.upCourse` the course pointing up. Without a runway (no procedure) the
  chart is magnetic-north-up around the ARP.
- **Two frames meet on the tape.** The en-route strips are drawn each in its leg's frame (Z = 0 on
  the leg's line); the arrival chart is in the aerodrome frame, so the same point carries two Z
  values across the junction, and a STAR that enters off the extended centreline sits off the
  axis on the chart (UWUU OGME3T: Z +39.1 km at S −102.2 km). That is not a drawing error but the
  РЛЭ switch: method (5) has the crew set the entry ППМ's Z/S on the free indicators and force the
  changeover when the ЛУР distance to that ППМ is reached (§4.3.13.2 (5), `airdrome_planner.plan`).
  The chart therefore names the numbers: the STAR's first fix — the route ППМ the crew enters the
  aerodrome frame over — gets an `Аэродр.: ЗПУ 137°34'` line, the frame course to dial in
  instead of the route leg's ЗПУ/ОЗМПУ, then `Аэродр. Z +39.1  S −102.2`, and the
  last route leg's line is drawn from it to the runway centre as a thin dashed reference, so the
  en-route frame's continuation is visible on the aerodrome page. The arrival chart and planner
  share `airdrome_planner.runway_frame` / `leg_frame`, including the spherical runway centre,
  course and Z/S projection; CIFP runway endpoints take precedence over scenery geometry.
  The published landing course remains in the landing-aid box (`layout.landingCourse`, e.g.
  138°); the NVU setting annotation uses its own frame's course rounded to a minute, with
  degree and minute signs (`137°34'`), so it matches its Z/S. All numerical calculations remain
  in decimal degrees. The planner's airdrome settings and en-route ЗПУ labels use the same format.
  Editable route courses use `DDD.mm` while typing, and degree/minute signs at rest.
  `opts.aerodromeEntry` overrides the derived point when the FPL's last ППМ is different.
- **Fork transition on the en-route strip.** РЛЭ кн.1 pp.4.203-4.204 prescribes the transition
  after passing the return point to the departure airport, preferably between two similarly
  directed legs. Preparation starts 20-30 km before the selected transition waypoint; the
  actual reference change is made over it. There is no prescribed route-midpoint rule.
  `pa3_scroll_layout.forkTransition` suggests the waypoint nearest half the planned distance
  within the middle half of the route, with a turn no greater than 10° and both adjacent legs
  at least 30 km long. These numeric limits are a chart-planning heuristic, not РЛЭ limits.
  No candidate means no marker. The plan contains no return-point calculation: the crew must
  establish that the chosen point meets that requirement.
  The waypoint's en-route circle carries a navaid-style leader and `Вилка +13.69°` / `Fork
  +13.69°` label, independent of the FIX visibility switch. UUEE-UWUU selects NAMER, 570 km
  into 1213.6 km (47%), with a 5.22° turn. Printed course settings after the marker use
  ОЗМПУп (or departure course + fork); geometry continues to use the common original reference.
  The annotation does not change TKS or NVU settings.
- **Departure: first route leg's frame.** The РЛЭ has no departure aerodrome frame: before
  flight the PA-3 is on Аэродр. with the visir on the departure aerodrome (or the ИПМ),
  and the NVU counts Z/S along the first leg from there (§4.3.13.2.1 (2), §4.3.13.1 p.4.189).
  So the departure chart is drawn in that leg's частно-ортодромические coordinates
  (`airdrome_planner.leg_frame`, passed as `opts.departureFrame`): the leg on the tape axis,
  its course up, `originY` at the aerodrome's foot on the leg. `generateNVU` starts the first
  leg at the take-off runway centre when the route starts at the departure airport and its
  runway is set, so the runway sits on the axis (Z = 0) and the first leg's ordinary
  settings (ЗПУ, Z 0, S = −leg length) are the departure settings; otherwise the aerodrome is
  off the axis by its Z.
- **SID steering aids** (departure only): TF legs carry their magnetic track (from the fixes,
  CIFP codes no course) and distance like coded-course legs, and each SID fix short of the
  first ППМ gets a `Z +x.x  S -y.y` line under its name: the NVU counters over that fix while
  it counts along the first leg. SID fix labels are placed before the leg text so the
  altitude constraints win the space. `layout.markY` is where S reaches 0 (the first ППМ, also kept in the plan bounds); the
  moving map uses it as the first leg's mark on Аэродр. and the route-strip mark on Маршр.
  Once the NVU changes to the second leg the chart no longer applies (UUEE KOGO3E: RW06R →
  EE306 lies on the runway axis, then ~85° right to BESTA). Without a route the chart falls back
  to take-off-runway-up.
  `orientation = "north"` gives a north-up chart if ever needed.
- **Seat legibility**: text tiers 60 / 80 / 104 px (same as the scroll); labels that do not fit
  are dropped by priority rather than shrunk.
- **Metric first**: altitudes and elevations in metres with feet in parentheses
  (`1524 м (5000')`, `2134 м (FL070)`), heights above threshold in metres, distances in km.
- **Language follows the EFB** (`tu154b2/custom/i18n/ui_language`): Russian for `ru`, English
  otherwise. Chart abbreviations live in `pa3_chart_model.STRINGS`, not the UI i18n files:
  they are AIP chart terms, not UI text. Navaid idents and Morse stay Latin.
- **Content and hierarchy**: selected paths stay dark and heavier; alternative transitions and
  their flags use lighter ink. RNAV procedures and the selected transition are identified in the
  header, followed by the units legend. Long titles wrap at the existing text sizes. FAF coordinates
  occupy a separate reference strip beside the radio-aid table, leaving the plan flags compact.
  Coded speed constraints appear at fixes and missed-approach turns and in the missed-approach text.

## Page layout (a page is read from its bottom edge up)

The tape is fed from the top down: the paper moves down the tablet window, and the pen — the
aircraft — walks a page from its **bottom edge upward**. A page is therefore laid out in the order
it is met, not like the paper sheet it copies: title and data first (at the bottom edge), then the
radio aids, then the plan, then — on an arrival only — the DME table, the profile and the ground
speed table above the aerodrome, at the far end. That is the AIP sheet's own reading order
(title → data → aids → plan → profile → tables) turned to the direction the tape runs.

A departure page is the bottom of its plan: header and radio aids at the tape's start, plan above
them, the scheme read from the aerodrome up. The title names the STAR and the approach together
when both are flown.

The arrival page stands **in place of the last route leg**. That leg is the terminal area (as a
rule the STAR entry to the aerodrome), it is what the chart shows at 1:500 000, and the leg's
last ППМ is where the crew sets the NVU to the aerodrome frame (РЛЭ §4.3.13.2), so the chart is
met at that switch and the pen crosses the chart while the leg is flown: `layout.markY` (the
runway centre) is that leg's mark. A single-leg route keeps its strip and the chart follows it —
otherwise nothing would be left on the tape.

The EFB option **ПА-3 → Схемы → Полоса последнего участка** (`PA3.Configuration.Options.
KeepArrivalLegStrip`, `--arrival-leg-strip` in the renderer) keeps that leg's own 1:2 000 000
strip and draws the chart before it, with a third of the inter-leg gap between the chart's edge
and the strip's section. The chart then gets no mark of its own: the legs keep their end marks,
and its runway centre is paired with the last leg's end (`PA3.Configuration.ArrivalMark`, like
`DepartureMark` for the first leg), so a leg change on the chart still finds the right mark.

```
┌──────────────────────────────────────────────── 2048 ┐
│ GS km/h, kt / ROD m/s, ft/min / time FAF–THR         │ arrival only,
│ profile: IF → FAF → THR, GP, markers, missed climb   │ met last, over
│ DME IPT 8.0 | 6.0 | 4.0 | 2.0 / ALT (HGT), m         │ the aerodrome
├──────────────────────────────────────────────────────┤
│ plan view 1:500 000, fitted to the scheme            │ 1400–2600 px,
│                                                      │ 5200 with SID/STAR
├──────────────────────────────────────────────────────┤
│ ILS  138° 110.3 IPT  ·−·· │ NDB 435 L           ·−·· │ radio aids (GEN 2.3-10
│ VOR/DME 112.3 RG    ·−· … │ …                        │ data boxes, as a table)
├───────────────────────────┬──────────────────────────┤
│ TRL FL070                 │ AD ELEV 137 m (450')     │ data strip
│ TA 1524 m (5000')         │ THR ELEV 14R 113.4 m ... │
│ TH 1410 m                 │ VAR +13°                 │
├───────────────────────────┴──────────────────────────┤
│ UWUU             UFA                 ILS Y RWY 14R   │ title, met first
└──────────────────────────────────────────────── 2048 ┘
   ▲ the pen walks the page from this edge up (the tape is fed top-down)
```

The radio aids table exists because the aerodrome cluster (typically VOR, RSBN, 4–6 NDBs
within 8 km) leaves no room for full data boxes at seat-legible sizes; the plan shows the
symbols with callsign tags. The ILS box stays on the plan along the final, as in the AIP.

## Plan content (full scheme)

All transitions of the selected procedure are drawn; the FPL-selected transition and the
final are heavier and darker, the missed approach dashed with solid arrowheads, holds solid. An arrival adds
the FPL's STAR ahead of the approach (`star` style, the weight of the selected transition), its
fixes labelled like the rest with their altitude constraints.

| Element | Source | Drawing |
|---|---|---|
| STAR | FPL `procedures.star` → `gis.buildProcedureSelection` | the arrival's first part, up to the approach's IAF; its fixes keep their names and constraints (`OGMEL`, `2134 м (FL070)`), its legs their track and distance |
| DME arcs | CIFP AF legs | one label per DME/radius, bent along the arc glyph by glyph: `ДУГА ДМЕ 23.0` / `23.0 DME ARC` (ident only when arcs use several DMEs) |
| Straight legs ≥ 8 km | CIFP | written along the leg: track (bold) on one side, distance km on the other |
| Holds | CIFP HM/HA/HF, or derived at a missed-approach fix coded "H" | inbound course (bold) and outbound course along the racetrack sides; the leg flown in on the same course drops its own track label. A derived hold has no published turn: it takes the missed approach's last turn (UWUU: left, as on the AIP), else right |
| IAF / IF / FAF / MAPt | CIFP waypoint description | open triangle / FAF Maltese cross; range, role and altitude on the plan, full FAF coordinates in the reference strip. Repeated visits to one fix keep separate MAPt and initial constraints. AIP flag label: staff facing the fix, role bold, description italic over a rule, altitude bold, leader from the staff end |
| Final course | CIFP | large `138°` |
| Navaids | GIS + ILS lookup | VOR/DME rose+square, NDB stippled ring, LOM/LMM ring + lens, RSBN |
| ILS | CIFP + `findNavAid` | feather, landing-aid box with Morse |
| MSAAT ring | `pa3_msa.lua` | inset ring `914 (800) м`, caption |
| North arrows, scale bar | frame | insets in free corners; labelled true and magnetic arrows from a common foot, variation behind it; AIP ruled scale with 1 km subdivisions left of 0 |
| Lat/long ticks | frame | every 10′ where a graticule line meets the plan frame, labelled `54-40` on the edges it meets squarely |
| Rivers | `pa3_topo` hydrography | blue, under everything |

Fix descriptions: on an arc → radial/distance from the arc DME (distance = arc radius); on a
leg with a VOR/DME → radial/distance; CIFP-coded names starting with a VOR ident (RG27B) →
from that VOR. On the final, known DME station positions are used consistently in both plan and
profile. An ILS ident alone does not establish a DME datum: use an explicitly labelled distance
to the threshold instead. Without either datum, keep the ident.

Placement: one grid-indexed placer holds symbols, path segments and placed labels. Order:
final course, runway tag, FAF, MAPt, IF, insets, missed-turn speed, ILS box, IAFs (selected first), text along the
procedure (arcs, tracks, holds), navaid tags, river names, lat/long tick labels. Labels may
move away on a leader, which must not cross another label or symbol. Text along lines is
reserved as a row of squares, so slanted text packs tightly. Ties go top to bottom, then
left to right, so the layout is repeatable. `PA3_CHART_DEBUG=1` logs dropped labels.

Styling follows the AIP sheet: primary information dark, alternatives lighter (РСБН stays red),
navaid data box with a drop shadow and centred lines (`ILS DME` caption when the final is
ranged from the ILS DME), missed approach heavy dashed with solid arrowheads.

## Profile (arrival)

Reworked 2026-10-25 against the UWUU ILS Y RWY 14R AIP profile. The model (`buildProfile`,
`layoutProfile`) positions everything in chart px; `drawProfile` only draws.

| Element | Source | Drawing |
|---|---|---|
| Missed approach text | CIFP missed legs | band across the top of the section: `Climb on track 138° to D10.0 RG, turn LEFT to VOR/DME RG, then proceed on R291° RG to D23.0 RG climbing to at least 914 m (3000').` Heading legs use `on heading` / `с курсом`; track legs use `on track` / `с МПУ`. Altitude qualifiers are retained (CD distance and CF radial/rho in km; stops at the first hold leg) |
| Fix columns | final legs, incl. a MAPt before the threshold | role bold, ranges italic over a rule, altitude with qualifier, `HGT 805 m`; centred over the fix, pushed right of the previous column when they would overlap |
| Ranges | known DME station / threshold | station-referenced ranges (`D13.7 RG`), otherwise explicit km to THR; second line from the procedure's other VOR/DME. Distance tables include their units |
| Flown path | fix altitudes | descent at ≤ 5.2 %, then level for up to 2.8 km (1.5 NM) before the next lower fix (PANS-OPS intermediate segment); final descent to assumed TCH |
| Glide slope | ILS/GLS | GEN 2.3-10 wedge, upper half shaded; final course bold along the path after the FAF |
| Navaids | aids within 1 km of the extended centreline | locator/marker fan over the plot height (`LMM P`, range, GP height over it); other aids a staff with a foot triangle (`VOR/DME RG`) |
| Missed approach | coded MAPt, else schematic connection at THR | heavy dashed climb, solid arrowhead, missed course along it; no decision height is inferred |
| TCH, GPA | assumed TCH 50 ft, CIFP vertical angle when present | profile is labelled schematic; the assumed threshold crossing height is explained in both languages without claiming an ILS RDH, and the 3° fallback is labelled assumed when no coded angle exists |

Labels in the plot (course texts, GPA, TCH, navaid tags) go through their own placer in that
order and are dropped, not shrunk, when they do not fit (D14R: the LMM tag gives way to the
MAPt column). The DME table uses even DME readings below the FAF; with a VOR/DME on the
centreline they are offset by the station's distance past the threshold.

## Data sources

| Item | Source |
|---|---|
| TA / TRL / AD elev | `earth_aptmeta.dat` (`airport_meta.lua`; Custom Data first) |
| TH | TA − THR elev |
| THR position / elev | CIFP `RWY:` record (field 4 = threshold elevation, ft) |
| ILS frequency | `findNavAid` NAV_ILS/NAV_LOCALIZER (the GIS cache has no localizers) |
| Mag var | `sasl.getMagneticVariation` |
| MSAAT/MSHAT | `pa3_msa.lua` published-value table (UWUU seeded); otherwise “unavailable”, without an estimated ring |

Not drawn: OCA(H) minima (not in CIFP), spot heights/obstacles (no terrain data), segment
MNM altitudes (not in CIFP; the AIP's shaded `1500'(345)` box under the intermediate segment).

## Terminology (GEN 2.2 Russian equivalents)

| en | ru |
|---|---|
| IAF / IF / FAF / FAP / MAPt | КТН / КТП / КТК / ТКЭ / ТУВК (FAF on an ILS: `ТКЭ/КТК`, `FAP/FAF`) |
| DME / GPA / RDH | ДМЕ / УНГ / Нот |
| LOC | КРМ |
| LOM / LMM / NDB / MKR | ДПРМ / БПРМ / ОПРС / МРМ |
| ARP | КТА |
| MSAAT / MSHAT | НМБВ |
| CH, ALT, HGT | no GEN 2.2 abbreviation: канал, Абс. (отн.) выс. |
| TRL / TA / TH | Эш. перех. / Абс. выс. перех. / Отн. выс. перех. (no official abbreviations) |

## Open items

- **Airdrome-mode pen tracking on the chart.** The chart is drawn in the NVU aerodrome frame
  and `airportData.scrollSpan` + `layout.originY` give the runway centre on the tape, but the
  pen still follows the current leg's Z/S from the leg mark; nothing yet switches it to
  runway-centre coordinates. The crew settings for that switch (МКпос, Z/S of the entry ППМ
  in the runway-centre frame, ЛУР for "Принуд.", РЛЭ §4.3.13.2 (4)-(5)) are computed by
  `airdrome_planner.lua` and shown on the planner's NVU → Аэродр. sub-tab.
- **A scheme wider than the page.** The plan is fixed at 80 km wide, so a STAR that enters far
  off the runway axis is clipped at the frame (its entry fix keeps its flag at the edge, with the
  aerodrome-frame Z/S of the switch — see the frames bullet); the alternative is a per-page scale,
  which would break the 1:500 000 the tape and the scale bar are printed in.
- "Рамка предпосадочного маневрирования" (approach frame on the scheme): shape not documented.
- MSA values for airports other than UWUU.

## Checking

```
luajit main_panel/nvu/test_pa3_chart_model.lua
luajit pa3_render/render.lua <plan.json> --app=UWUU:I14RY.RG27B --star=UWUU:OGME3T --lang=ru --chart=arrival
luajit pa3_render/render.lua <plan.json> --app=UWUU:I14RY.D291L --sid=USRR:KARP1E --lang=ru --chart=arrival
```
