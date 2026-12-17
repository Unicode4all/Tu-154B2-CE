# Input Template Usage Guide

The `editor_textfield.lua` component now supports masked input templates for formatted data entry.

## Basic Usage

To enable template mode, set the `template` property when creating a textfield component:

```lua
editor_textfield {
    position = {10, 10, 150, 28},
    data = latitudeDataref,
    setData = function(val) set(latitudeDataref, val) end,
    label = "LAT",
    template = "DD°MM'SS\"",  -- Template pattern
    placeholder_char = "_"     -- Character shown for empty positions (optional, defaults to "_")
}
```

## Template Syntax

- Use `'D'` for digit placeholders (0-9)
- Use `'A'` for alphabetic placeholders (A-Z, auto-uppercase)
- All other characters are treated as fixed separators

### Common Examples

```lua
-- DMS Coordinates (Degrees, Minutes, Seconds with Direction)
template = "DD°DD'DD.D\"A"    -- Displays as: 54°30'21.5"N
template = "DDD°DD'DD.D\"A"   -- Displays as: 123°45'67.8"W

-- Hours and Minutes
template = "DD:DD"            -- Displays as: 12:45

-- Date format
template = "DD/DD/DDDD"       -- Displays as: 25/12/2025

-- Flight level
template = "FLDDD"            -- Displays as: FL350

-- Frequency
template = "DDD.DD"           -- Displays as: 118.50

-- Custom separators
template = "DDD-DD-DDDD"      -- Displays as: 123-45-6789

-- ICAO code with runway
template = "AAAADDAD"         -- Displays as: KJFK27L
```

## Behavior

### When Focused
- Shows the full template with underscores for empty positions: `__°__'__._"_`
- Cursor automatically positions at input locations (digits or letters)
- Arrow keys skip over separators
- At 'D' positions: only digit keys (0-9) are accepted
- At 'A' positions: only letter keys (A-Z) are accepted, automatically uppercased
- Typing automatically advances cursor to next input position
- **Ctrl+V / Cmd+V**: Paste from clipboard (automatically filters invalid characters)

### When Unfocused
- Displays the formatted value from the dataref
- Shows complete string with separators

### Data Flow

**On Focus Gain:**
- Extracts only digits from the dataref value
- Example: `"54°30'21"` → internal storage: `"543021"`

**On Focus Loss:**
- Builds formatted string from entered digits
- Example: internal `"543021"` → saves as: `"54°30'21"`
- Calls `setData()` with the formatted result

## Example: DMS Coordinate Input

```lua
local latitude = globalPropertys("aircraft/position/latitude_formatted")

function setLatitude(val)
    set(latitude, val)
end

editor_textfield {
    position = {10, 50, 200, 28},
    data = latitude,
    setData = setLatitude,
    label = "LATITUDE",
    template = "DD°DD'DD.D\"A",  -- 7 digits + 1 letter for direction
    color = {0.2, 0.2, 0.3, 1}
}
```

### User Experience:
1. Click field → sees: `__°__'__._"_`
2. Type `54302155N` → displays: `54°30'21.5"N`
   - Digits fill in positions automatically
   - Separators (°, ', ", .) appear automatically
   - Direction letter (N/S/E/W) goes in the last position
3. Arrow keys navigate between input positions, skipping separators
4. Backspace/Delete removes characters
5. To change hemisphere: arrow to direction letter, type `S` → `54°30'21.5"S`
6. **Paste coordinates**: Copy `54°30'21.5"N` and press Ctrl+V
   - Automatically extracts `54302155N` and fills the template
7. Press Enter or click away → saves `"54°30'21.5"S"` to dataref

### Paste Examples:
- Copy: `54°30'21"N` → Paste → Fills template with extracted `543021N`
- Copy: `54 30 21.5 NORTH` → Paste → Extracts `543021N` (ignores spaces, uses first letter)
- Copy: `N54°30'21.5"` → Paste → Reorders to `54302155N`
- Invalid chars are automatically filtered, only valid digits/letters are kept

## Compatibility

- Works alongside all existing textfield features (labels, colors, hover states)
- Scrolling works automatically if template is wider than field
- Click-to-position works with templates
- Leave `template = nil` or omit the property for normal textfield behavior
