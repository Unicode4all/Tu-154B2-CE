# X-Plane Airway Data (earth_awy.dat) Specification (XP-AWY1100)

Source: XP-AWY1100-Spec.pdf (Version 1100, 12-Sep-2016).
Revision history: 10-Aug-2016 spec updated for X-Plane 11.

## Applicability
- Supported in X-Plane 11.00 and later.
- Identified in data files as "1100 Version" on the second line.
- Replaces XP AWY640 (X-Plane 6.40-10.99).

Changes vs AWY640:
- Airway segments reference enroute fixes/navaids (no separate lat/lon points).
- Directional restrictions allow one-way segments.

## Overview / Scope
Airways are defined by listing all their segments. This data enables:
- Selection in X-Plane GPS/FMC systems.
- IFR flight planning with X-Plane ATC.
- Drawing high- and low-level airways on charts.

## Basic Concepts
- A segment can only connect points listed in the enroute portions of `earth_nav.dat` or `earth_fix.dat`.
- If a segment is both High and Low, it must be listed twice (once per category).
- If a segment is shared by multiple airways and min/max altitudes differ, the altitudes on that shared segment are undefined.

## File Characteristics
- Plain text file: `earth_awy.dat`.
- Fields separated by one or more whitespace characters (space or tab).
- Columns may be aligned for readability but alignment is not required.

## File Structure
- Header rows define byte order (`I` = Intel, `A` = Motorola) and spec version.
- Header must include AIRAC cycle (4 digits), build date (8 digits), and a reference to this spec.
- A copyright message may be appended; total line length must not exceed 1024 characters.
- File ends with a single line: `99`.

Example header line:
`1100 Version - data cycle 1602, build 20160204, metadata AwyXP1100. Copyright ...`

## Row Codes
- No row codes are used; every non-header row defines an airway segment.
- Row order is not important.

## Example Data
```
ABCDE K1 11 ABC K1 3 N 2 180 450 J13
ABC K1 3 DEF K2 3 N 2 180 450 J13
DEF K2 3 KLMNO K2 11 F 2 180 450 J13-J14-J15
```

## Field Definitions (one segment per row)
1) `start_id` - Identifier of enroute fix/navaid at the start
   - 1 to 5 characters, must be a known fix or navaid

2) `start_region` - ICAO region code for start fix/navaid
   - Must be region code according to ICAO Doc 7910

3) `start_type` - Type of start fix/navaid
   - `11` = Fix
   - `2` = Enroute NDB
   - `3` = VHF navaid (VOR, TACAN, DME)

4) `end_id` - Identifier of enroute fix/navaid at the end
   - 1 to 5 characters, must be a known fix or navaid

5) `end_region` - ICAO region code for end fix/navaid
   - Must be region code according to ICAO Doc 7910

6) `end_type` - Type of end fix/navaid
   - `11` = Fix
   - `2` = Enroute NDB
   - `3` = VHF navaid (VOR, TACAN, DME)

7) `dir` - Directional restriction
   - `N` = None (both directions)
   - `F` = Forward (start -> end only)
   - `B` = Backward (end -> start only)

8) `level` - Airway category
   - `1` = Low
   - `2` = High

9) `base` - Base altitude in hundreds of feet
   - Integer 0 to 600 (e.g., `180` = 18,000 ft)

10) `top` - Top altitude in hundreds of feet
   - Integer 0 to 600 (e.g., `450` = 45,000 ft)

11) `airway_names` - Airway name(s)
   - Up to 5 characters per name
   - Multiple names separated by hyphens (e.g., `J13-J14-J15`)

## Notes
- Each segment references existing enroute fixes/navaids only.
- If min/max altitudes are inconsistent across multiple airways sharing a segment, altitudes on that segment are undefined.
- The spec references the X-Plane Scenery Gateway for related resources.