# Groza shader display (WIP)

Groza uses the SASL avionics device `WEATHER_RADAR` from the prototype in
`1746a56c`. The animated screen in `Groza_Screen.obj` binds to that device
with `ATTR_cockpit_device`. After changing the OBJ, reload the aircraft or
restart X-Plane. Rebooting SASL alone leaves the old mesh loaded.

## Temporary power bypass

`groza_test_power = true` in `radar.lua` allows immediate testing with the
aircraft unpowered and the radar power switch off. Select an active mode.
Standby still blanks the display. The same servo drives the beam and visor
with or without electrical power. Weather returns still come from X-Plane.

Set the flag to `false` and reload SASL to restore the normal power switch,
bus checks, device dimming and warmup. The bypass applies only to Groza.

## СНОС

The Doppler rate uses the aircraft's actual ground velocity projected
across the antenna beam. Steer the beam toward the ground track to
slow the drift pattern.

## Integration

- `radar.lua` registers the device. Its three components run in order after
  the panel update. The panel retains the reflection estimates, Kontur
  controller and Kontur test displays.
- `radar_groza.lua` controls EFIS settings, warmup, power, failures, sound,
  lamps, drift and visor lighting. The automatic sweep follows the first
  18 seconds of `video_2026-12-14_18-26-28.mp4`. It starts at centre moving
  right, crosses the ±100° sector in 3.382 seconds (6.764 seconds round trip)
  and slows from about 81°/s at centre to zero at each reversal. СНОС
  stays manually steered. Returning to automatic scan resumes at the
  selected bearing, clamped to the automatic sector.
- `antenna_logic.lua` publishes elevation and speed. Its tilt and
  stabilization commands operate the installed switches.
- `radar_screen.lua` renders only on the device. Standby clears
  the screen. Without the pilot WXR texture automatic modes show
  faint sweep noise and enabled range marks after previous returns fade. Drift uses the
  hand-steered beam without range rings.
- In ЗЕМЛЯ, the broad MAP beam aims at level terrain about 65% of the
  selected range away, using height above ground and 2–15° of depression.
  This is an approximation. КОНТРАСТ adjusts new echoes as the beam passes.
  Turn counterclockwise to brighten weaker terrain or clockwise to make
  strong landmarks stand out against a dim background. МЕТЕО and КОНТУР
  keep their fixed response. In СНОС
  the same knob controls manual antenna speed. МЕТКИ controls range marks.
- The cockpit range selector values 2 through 6 correspond to 30, 50, 125,
  250 and 375 km. Shared outputs are under `tu154b2/custom/systems/radar/`.

## ЗЕМЛЯ receiver tuning

ЧАСТОТА (left of the screen) controls `tu154b2/custom/switchers/console/rls_freq`.
Start at 0.5 and try the 30 km scale. Allow several sweeps after each
adjustment. Both stops fade the echoes completely. Range marks and the
old phosphor trace remain independent. КОНТРАСТ still sets the highlight
threshold. Other modes ignore tuning.

This is a simulated passband. MAP gain runs from 0.30 to 1.61, skipping
X-Plane's automatic gain band. Direct pilot texture captures at EGLL on
12.4.4 showed substantially more highlights at 1.55 than at 0.90, with
little further increase between 1.65 and 2.00. The shader attenuates
residual echoes near either stop before video contrast is applied.

## ЗЕМЛЯ contrast

[TUSUR §3.3, p. 73](https://edu.study.tusur.ru/publications/1187/download#page=73)
describes three tones for water, terrain and prominent landmarks. The
[video amplifier description](https://infopediasu.com/23x865d.html)
places КОНТРАСТ in the highlight channel. The background stays visible
at both stops and empty pixels stay dark. Clockwise increases the
highlight threshold in this simulation. The sources do not specify
shaft direction or exact output levels.

## СНОС display reference

The [Groza operation manual, Part 2, §11, pp. 38–40 (1971)](https://djvu.online/file/zeMDJD49mFr5z)
describes flicker of individual sections or the entire trace in a narrow
sector around the ground track. It recommends checking the outer end of
the trace for the minimum and warns that excess brightness obscures it.

Savin, Meshcheryakov and Dudko, [Радионавигационные системы, TUSUR
(2012), §3.6, pp. 75–76](https://edu.study.tusur.ru/publications/1187/download#page=75)
describe bright flecks from secondary Doppler beats in the ground return.
Both flicker frequency and apparent motion reach a minimum along the
ground track. Far from alignment, the flicker becomes too rapid to resolve.
The text describes full-length flecks on the 30, 50 and 125 km scales.
The simulator currently uses that coverage on all scales.

The [previous controller](radar_groza.lua) at commit `874cfa85` supplied
the simulation's beat law. With cross-beam velocity in m/s and time in seconds,
each point on the live trace uses the same cosine before bloom and tone mapping.

```text
f = min(12, 0.85 * abs(cross_beam_velocity))
phase = (phase + f * dt) mod 1
depth = 0.85 * min(1, f / 0.5)
gain = 1 - depth * (0.5 - 0.5 * cos(2π * (phase - range_offset)))
```

The [sweep shader](groza_sweep.frag) varies phase irregularly along the
trace so adjacent bright spots can approach or separate. This follows the
[shared visual reconstruction](https://chatgpt.com/s/t_6b201aafe7188191b8525f3b030d56fb).
The manuals leave direction and waveform unspecified. Each local phase
offset stays fixed in time. Fine grain refreshes at 30 Hz independently.

The shader blends the beat toward its time average as the uncapped rate
rises from 10 to 18 Hz. The outer trace has stronger contrast, and the
top 15% of the brightness knob slightly softens the grain while keeping the Doppler spots visible.
These thresholds and the spatial pattern are simulation choices.

## Rendering

The sweep, history and horizontal blur run at 1024 x 752. The final pass
renders at 2048 x 1504 and copies 1:1 onto the 2048-square device.
Groza_Front.obj supplies the original white backing. Groza_Screen.obj
displays the radar on a transparent surface 1.227 mm in front of it,
halfway to the etched glass. The UVs
and draw call both include a 16-pixel bottom margin for the curved edge.
The beam origin is at (1024, 246) in device coordinates.

1. `groza_sweep.frag` stores the live dots and sparse receiver noise in red.
   Noise refreshes at 30 Hz and leaves no trail. Green holds range marks.
   Alpha holds the grainy footprint that gates live returns. In drift mode
   the moving flecks drive both the live line and the echo footprint.
   Only a faint trace persists behind them. Blue holds
   the path swept since the previous draw, with a soft edge measured in
   pixels. Points crossed earlier in the frame have already begun to fade.
2. `groza_radar.frag` samples the pilot texture only inside that path.
   X-Plane 12.4.4 supplies RGBA bands from `world/maps/RADAR.png`.
   Decode these before applying the video curve and when probing nearby
   echoes. Weather and contour share WX gain. Green and yellow stay
   visible in both, while contour blanks red and magenta. Cyan falls
   below the receiver floor. The weights approximate strength within
   each band. The palette has already discarded finer intensity detail.
   MAP maps green, yellow and red to 4, 150 and 180 out of 255 to keep
   diffuse terrain dim. Drift uses yellow and stronger hits only.
   Recheck these weights if the simulator palette changes.
   Red in the output stores a grainy
   deposit for the afterglow. In automatic scan, the compressed echo
   and range mark add together so bright returns cannot erase the arcs.
   Green carries the attenuated live echo. Drift retains its own levels.
3. `groza_persistence.frag` stores peak drive, hit time (1/256 s) and
   square-root encoded luminance. It compares old and new marks in emitted
   light, accounting for the fraction of a frame since the beam crossed.
   `groza_emission.frag` resolves this history before filtering. Red holds
   the live beam and dots, alpha the live echo, and green plus blue carry
   linear afterglow for the optics passes.
   Range and active mode changes leave old echoes and rings fading in place
   as the beam paints the new picture. Switching between automatic and
   manual steering skips any jump in azimuth. Standby clears the display.
4. `groza_bloom.frag` blurs the beam and returns together in two passes.
   The vertical pass combines the sharp source and the wider yellow-green halo.
   Above 60% effective brightness the screen ramps from the original
   800-nit scale to 3200 at full drive. The soft green halo runs at half
   strength. Only strong local peaks lighten the beam core. Passive
   reflections bypass this boost.
   Range dots and arc tips flare independently.
   The display pass lifts weak swept returns and range arcs by up to
   2.25× over the ambient response, tapering off under the live beam.
   Drift mode keeps its original trace contrast.
   They remain visible longer without changing stored decay.
   The knob controls tube emission and phosphor coverage. In daylight the
   shader dims emission separately from passive light. At night the device
   dims after sampling. At zero the sweep and persistence still update.
   Normal operation also applies rheostat and bus power.
5. In parallel with bloom, `groza_glass_light.frag` reads the same phosphor
   buffer. The live beam, dots, range arcs, returns and fading trace all
   illuminate the glass. Two Gaussian passes spread near and diffuse light
   (8 and 24 logical pixels of standard deviation) into a 256 x 188 map.
   The map contains only CRT emission, so daylight reflections and backing
   shadows cannot produce green highlights.
6. `GROZA_RETICLE` samples the last completed light map in the original
   glass UVs. Local brightness drives the glow on GrozaGlass_Scale.png
   and the glints on fixed scratches and dust. Fine grains and occasional
   larger flecks scatter light equally in all directions. Their tint shifts
   from green to yellow-green as the beam brightens. The direction of increasing brightness
   favors the facing bevels in GrozaGlass_NML.png and scratches aligned
   with the light. In СНОС the light map already includes the moving
   flecks. The scope dimmer scales only the CRT contribution.
7. The glass OBJ uses GrozaGlass_NML.png for normals and GrozaGlass_MAP.png
   for glass reflectance and gloss. Clear glass uses F0 20/255 and gloss
   239/255. The shallow convex normal field tilts up by 5.88 degrees to
   redirect head-on reflections toward the upper cabin. The CRT edge
   shader subtracts that bias before evaluating the relief.
   The markings retain F0 15/255. The bevels follow the raised
   scale and are smoother than the marking interiors.
   Rebuild both with `python tools/bake_glass.py` from this directory after
   changing the procedural wear or the Scale, NRM or MAT textures. The
   offline bake requires ModernGL, NumPy and Pillow. It samples the reticle
   shader at four points per texel and combines recessed scratches and raised
   dust with the engraved bevels. Run `python tests/check_reticle.py` to
   check registration. The Scale alpha still controls transparency.
8. `radar_reticle.lua` uses 22% of the cockpit light for fine wear glints.
   The tracks and grains reflect the cockpit tint from
   `sim/graphics/misc/cockpit_light_level_r/g/b` even with the tube off.
   A broad upper-cabin source and the visor opening approximate ambient
   exposure. The groove tangent and eye direction determine which scratches
   catch light. This uses no scratch texture or per-pixel simulator lighting.
9. GrozaGlass_Cabin.png is a static aft-facing environment map baked at
   the stowed glass. The reflected eye ray from a 260 mm optical radius
   intersects a virtual cabin plane 1.25 m aft. Head movement, swivel and
   extension change the sampled region. The engraving and wear stay fixed.
   Daylight and the visor scale intensity. Rays outside the bake fade out.
   Run `python tools/bake_cabin.py` with ModernGL, NumPy, Pillow and SciPy
   to rebuild the prefiltered 768 × 528 texture from the cockpit meshes.
   The offline renderer approximates the rest pose, material lighting and
   sky beyond the windows. No simulator capture is needed.

## 14ЛМ1Н phosphor and daylight

The [indicator description](https://infopediasu.com/23x8653.html) identifies the
14ЛМ1Н tube and fixed acrylic scale. The [tube handbook, p. 186](https://www.elec.ru/files/2024/12/28/KatsnelsonElektrovakuumnye-elektronnye-i-ionnye.pdf#page=186)
specifies yellow-green emission and at least three seconds of afterglow.
[GOST 19785-88 §12.2](https://allgosts.ru/amp/31/100/gost_19785-88) allows
1% or 10% endpoints. The exact endpoint and chromaticity are unavailable.
The default curve targets 10% of the initial tone-mapped return at 3 s
and 1% at 6 s. Each hit goes through the brightness shoulder once. The curve
scales that light before linear soft focus and bloom. Stationary dithering
preserves faint returns on average across RGBA8 pixels. The reference is
isolated CRT emission, excluding the moving flare, reflections, other hits,
cockpit lighting and X-Plane exposure.

### Decay profile

At startup Groza reads six space-separated log2 brightness fractions
from `groza_decay.txt` in the aircraft folder, one for each second from
1 through 6. The initial value is 0 (100%). Values must never increase
and must stay at or above −10. Missing or invalid profiles use the default
curve. Interpolation is exponential between seconds. After 6 s the tail
drops by a factor of ten every 3 s and expires at 15 s.

Run `python tests/check_decay.py` with NumPy, ModernGL and an OpenGL 3.3
context to sample the final RGBA8 image without X-Plane. It measures
relative RGB luminance averaged over a full dither cycle.

### Daylight

The vertical bloom pass projects light through a rounded approximation of
the hood mouth about 120 mm from the glass. It uses pilot head coordinates,
aircraft attitude, sun angles, outside light and overlying cloud cover.
The screen follows the OBJ extension, pivot, swivel axis and face tilt.
The window planes approximate the side, brow and outer windscreen panes
in Cockpit_glass_out.obj. Direct sun normally misses the recessed screen.
Indirect daylight casts a soft shadow. Distance to the four inner walls
controls the falloff on the white backing, with extra darkening at the lip
and corners. The reflected sightline samples the cabin through the opening
or the rim and dark lining outside it. A fitted 320 mm optical radius
bends the reflection across the tube without distorting the engraved
cover or the radar image. Warm cabin bounce blends into cool side glare
as the eye moves. This approximates the cabin lighting without sampling
the simulator framebuffer. Both effects fade at twilight.
With the hood removed, the shader approximates ambient occlusion on the
backing from the fixed bezel using the curved opening in Groza_Screen.obj.
The contact shadow attenuates simulated skylight near the lip and brings
its tint toward neutral. Passive pixels use nearest rounding to avoid a
visible threshold pattern over the shadow. Faint CRT returns still use
dithering. Native glass reflections and surface wear remain separate. Shadow and reflections
remain visible with the tube off, in standby and at zero brightness. At night the daylight pass is bypassed.

The OBJ geometry provides sightline obstruction and parallax between
the scope and engraved glass. Only the optical calculation traces a ray
across that gap. The radar and scale texture coordinates stay fixed.

## Cockpit spill

`cockpit_lt.obj` moves the native X-Plane spill lights with the scope.
Only the bare bezel and panel use native lights. The fitted hood has
no spill lights. Its moving reflection is drawn on the inward-facing
lining in Groza_Screen.obj using WEATHER_RADAR rows 1552 through 2015.
The CRT ends at row 1519. The walls use azimuth and the lower lining uses lateral
position so the glow continues across the bottom centre. Both use depth
from 296 to 440 mm for V. The cap casts a soft shadow opposite the sweep.
Its contrast follows 16 live emission samples along the beam, excluding
stored history. The bright spot remains at 342 mm.
The lining shares the visor transform and hides when the visor is removed.

The updateSpill function in radar_groza.lua estimates left and right brightness
from beam position, range marks and the existing return estimates. The
trail decays to 10% in three seconds. This avoids reading textures back
from the GPU. The scope knob scales the lights immediately. Standby,
an inactive scan or selecting Kontur extinguishes them.

Reload the aircraft with artwork after changing light positions. Check
both visor positions at night with the cockpit floodlights off. The glow
should stay inside the fitted hood and reach the controls only with it removed.

## Simulator checks still needed

For Lua and shader changes alone, reload the Tu-154 SASL module.
With a fixed brightness setting, compare visor on/off in daylight and
at night. Move between seats and swivel the extended scope both ways.
Try low sun through a side window. A reflection should move with the eye,
while the projected shadow follows the instrument and light source.
Changing the visor must leave the fading sweep history intact.

At night, watch a bright return after the beam moves away. The nearby
engraving and scuffs should stay lit and fade with the echo. Compare
range marks on and off, allowing previously painted arcs to decay.
Standby and zero brightness should clear the emitted glass highlights.

Look for `Groza WEATHER_RADAR avionics device registered` in the SASL log.
With Kontur off, select map, weather or contour. Check
the sweep against the visor and verify that the returns and range marks
align on each scale. In ЗЕМЛЯ compare a coastline at 50 and 125 km,
allowing a full sweep after changing range or contrast. Check that the
beam tilts farther down on the shorter range at cruise altitude and
weak land returns dim clockwise while strong features stay bright.
Compare weather and contour in precipitation. Check
drift, switch to Kontur and back, and look for stale returns or double
drawing. The shader requires the pilot WXR texture available in X-Plane
12.3 with the bundled SASL. If import fails, check the SASL log for
`Groza WXR texture unavailable`.
