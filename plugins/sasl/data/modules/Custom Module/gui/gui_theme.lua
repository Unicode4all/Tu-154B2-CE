-- gui_theme.lua: Theme system for the Tu-154 GUI framework
-- Provides centralized color and font management for the EFB design system.

local function clamp01(value)
    return math.max(0, math.min(1, value or 0))
end

local function deepCopy(orig)
    if type(orig) ~= "table" then
        return orig
    end

    local copy = {}
    for k, v in pairs(orig) do
        copy[k] = deepCopy(v)
    end
    return copy
end

local function colorWithAlpha(color, alpha)
    color = color or { 1, 1, 1, 1 }
    return {
        color[1] or 0,
        color[2] or 0,
        color[3] or 0,
        alpha ~= nil and alpha or color[4] or 1,
    }
end

local function mixColor(a, b, amount, alpha)
    a = a or { 0, 0, 0, 1 }
    b = b or { 1, 1, 1, 1 }
    amount = clamp01(amount or 0)
    return {
        clamp01((a[1] or 0) + ((b[1] or 0) - (a[1] or 0)) * amount),
        clamp01((a[2] or 0) + ((b[2] or 0) - (a[2] or 0)) * amount),
        clamp01((a[3] or 0) + ((b[3] or 0) - (a[3] or 0)) * amount),
        alpha ~= nil and alpha or ((a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * amount),
    }
end

local function shadeColor(color, factor, alpha)
    color = color or { 1, 1, 1, 1 }
    factor = factor or 1
    return {
        clamp01((color[1] or 0) * factor),
        clamp01((color[2] or 0) * factor),
        clamp01((color[3] or 0) * factor),
        alpha ~= nil and alpha or color[4] or 1,
    }
end

local function makeAccentOverlay(accent, alpha)
    return colorWithAlpha(accent, alpha)
end

local function buildDarkTheme(accent, accentDark)
    accent = accent or { 0.173, 0.490, 0.710, 1 } -- #2C7DB5
    accentDark = accentDark or shadeColor(accent, 0.72, 1)

    local theme = {
        name = "efb_design_dark",
        colors = {},
        fonts = {
            default = nil,
        },
        fontSizes = {
            small = 13,
            normal = 16,
            medium = 18,
            large = 22,
            title = 28,
            caption = 13,
            data = 18,
            metric = 28,
        },
        fontScale = {
            small = 0.52,
            normal = 0.68,
            medium = 0.72,
            large = 0.68,
            title = 0.64,
            caption = 0.60,
            data = 0.52,
            metric = 0.64,
        },
        fontMin = 13,
        fontMax = 28,
        titleBarHeight = 24,
        padding = 8,
        spacing = 8,
    }

    local c = theme.colors
    local white = { 1, 1, 1, 1 }

    local baseBg = { 0.039, 0.059, 0.078, 1 }        -- #0A0F14
    local panelBg = { 0.071, 0.102, 0.133, 1 }       -- #121A22
    local panelElevated = { 0.102, 0.137, 0.188, 1 } -- #1A2330
    local panelInner = { 0.059, 0.082, 0.110, 1 }    -- #0F151C
    local linePrimary = { 0.184, 0.227, 0.275, 1 }   -- #2F3A46
    local lineSubtle = { 0.122, 0.153, 0.200, 1 }    -- #1F2733
    local textPrimary = { 0.902, 0.922, 0.945, 1 }   -- #E6EBF1
    local textSecondary = { 0.655, 0.690, 0.741, 1 } -- #A7B0BD
    local textMuted = { 0.435, 0.478, 0.529, 1 }     -- #6F7A87
    local textDisabled = { 0.247, 0.290, 0.333, 1 }  -- #3F4A55
    local success = { 0.184, 0.639, 0.420, 1 }       -- #2FA36B
    local warning = { 0.831, 0.627, 0.090, 1 }       -- #D4A017
    local critical = { 0.753, 0.224, 0.169, 1 }      -- #C0392B
    local dataCyan = { 0.000, 0.784, 0.843, 1 }      -- #00C8D7
    local amber = { 0.882, 0.545, 0.102, 1 }         -- #E18B1A

    c.base = {
        bg = baseBg,
        panel = panelBg,
        panelElevated = panelElevated,
        panelInner = panelInner,
    }

    c.line = {
        primary = linePrimary,
        subtle = lineSubtle,
        focus = accent,
    }

    c.textPalette = {
        primary = textPrimary,
        secondary = textSecondary,
        muted = textMuted,
        disabled = textDisabled,
    }

    c.state = {
        accent = accent,
        accentDark = accentDark,
        amber = amber,
        success = success,
        warning = warning,
        critical = critical,
        data = dataCyan,
    }

    -- Legacy compatibility keys expected by existing widgets/callers.
    c.background = baseBg
    c.panel = panelBg
    c.border = linePrimary
    c.text = textPrimary
    c.label = textSecondary
    c.value = accent
    c.success = success
    c.warning = warning
    c.error = critical
    c.grid = lineSubtle

    c.button = {
        normal = panelBg,
        hover = mixColor(panelBg, panelElevated, 0.58, 1),
        pressed = mixColor(panelElevated, accent, 0.20, 1),
        text = textPrimary,
        border = linePrimary,
        borderHover = mixColor(linePrimary, accent, 0.26, 1),
        borderActive = accent,
        disabled = mixColor(panelBg, lineSubtle, 0.45, 1),
        disabledBorder = colorWithAlpha(linePrimary, 0.48),
        disabledText = textDisabled,
    }

    c.input = {
        background = panelInner,
        backgroundHover = mixColor(panelInner, panelBg, 0.45, 1),
        backgroundFocused = mixColor(panelInner, accent, 0.10, 1),
        text = textPrimary,
        placeholder = textMuted,
        border = linePrimary,
        borderHover = mixColor(linePrimary, accent, 0.24, 1),
        borderFocused = accent,
        cursor = accent,
        selection = colorWithAlpha(accent, 0.30),
        separator = lineSubtle,
        disabledBackground = mixColor(panelInner, baseBg, 0.40, 1),
        disabledText = textDisabled,
    }

    c.switch = {
        off = mixColor(panelElevated, linePrimary, 0.34, 1),
        on = accent,
        knob = textPrimary,
        border = linePrimary,
        borderOn = accent,
    }

    c.checkbox = {
        background = panelInner,
        border = linePrimary,
        check = accent,
        activeBackground = mixColor(panelInner, accent, 0.15, 1),
        hoverBorder = mixColor(linePrimary, accent, 0.28, 1),
    }

    c.radio = {
        background = panelInner,
        border = linePrimary,
        selected = accent,
        activeBackground = mixColor(panelInner, accent, 0.12, 1),
        hoverBorder = mixColor(linePrimary, accent, 0.28, 1),
    }

    c.combobox = {
        background = c.input.background,
        backgroundHover = c.input.backgroundHover,
        backgroundOpen = c.input.backgroundFocused,
        text = textPrimary,
        placeholder = textMuted,
        border = linePrimary,
        borderHover = c.input.borderHover,
        borderOpen = accent,
        arrow = textSecondary,
        separator = lineSubtle,
        dropdown = {
            background = panelBg,
            border = linePrimary,
            itemHover = mixColor(panelBg, accent, 0.14, 1),
            itemSelected = makeAccentOverlay(accent, 0.28),
            itemDivider = lineSubtle,
            scrollbar = panelInner,
            scrollThumb = mixColor(linePrimary, accent, 0.24, 1),
            scrollThumbHover = mixColor(linePrimary, accent, 0.34, 1),
        },
    }

    c.tabs = {
        background = baseBg,
        active = panelElevated,
        activeText = textPrimary,
        inactive = baseBg,
        inactiveText = textSecondary,
        border = linePrimary,
        divider = lineSubtle,
        indicator = accent,
        hover = mixColor(panelInner, accent, 0.10, 1),
    }

    c.table = {
        background = panelInner,
        header = panelBg,
        headerText = textSecondary,
        headerBorder = linePrimary,
        headerDivider = lineSubtle,
        sortArrow = accent,
        rowAlternate = mixColor(panelInner, baseBg, 0.22, 1),
        rowDefault = panelInner,
        rowDivider = lineSubtle,
        selectedRow = makeAccentOverlay(accent, 0.24),
        hoverRow = makeAccentOverlay(accent, 0.10),
        selectedText = textPrimary,
    }

    c.progress = {
        background = panelInner,
        fill = accent,
        border = linePrimary,
        text = textPrimary,
        segmentedGap = baseBg,
    }

    c.slider = {
        track = linePrimary,
        fill = accent,
        knob = panelElevated,
        knobActive = mixColor(accent, white, 0.18, 1),
        frame = linePrimary,
        label = textSecondary,
        value = textPrimary,
    }

    c.scrollbar = {
        track = panelInner,
        thumb = mixColor(linePrimary, accent, 0.18, 1),
        thumbHover = mixColor(linePrimary, accent, 0.30, 1),
    }

    c.indicator = {
        off = mixColor(panelInner, linePrimary, 0.42, 1),
        defaultColor = success,
        border = linePrimary,
    }

    c.toolbar = {
        background = panelInner,
        active = panelElevated,
        activeText = textPrimary,
        inactive = panelBg,
        inactiveText = textSecondary,
        hover = mixColor(panelBg, accent, 0.10, 1),
        border = linePrimary,
        divider = lineSubtle,
    }

    c.separator = {
        color = linePrimary,
        text = textMuted,
        background = baseBg,
    }

    c.tree = {
        expandIcon = textSecondary,
        indentLine = lineSubtle,
    }

    c.card = {
        background = panelBg,
        border = linePrimary,
        accent = accent,
        title = textPrimary,
        subtitle = textSecondary,
    }

    c.alert = {
        errorBg = mixColor(panelBg, critical, 0.20, 1),
        warningBg = mixColor(panelBg, warning, 0.18, 1),
        infoBg = mixColor(panelBg, dataCyan, 0.14, 1),
        successBg = mixColor(panelBg, success, 0.18, 1),
        text = textPrimary,
        dismiss = textSecondary,
        borderError = critical,
        borderWarning = warning,
        borderInfo = dataCyan,
        borderSuccess = success,
    }

    c.gauge = {
        arc = linePrimary,
        needle = textPrimary,
        value = textPrimary,
        label = textSecondary,
    }

    c.accordion = {
        header = panelBg,
        headerHover = mixColor(panelBg, accent, 0.12, 1),
        headerText = textPrimary,
        border = linePrimary,
        expandIcon = textSecondary,
    }

    c.tooltip = {
        background = { 0.025, 0.028, 0.034, 0.96 },
        text = textPrimary,
        border = linePrimary,
    }

    c.modal = {
        overlay = { 0, 0, 0, 0.70 },
        background = panelBg,
        border = linePrimary,
        header = mixColor(panelBg, baseBg, 0.28, 1),
        title = textPrimary,
        okBackground = mixColor(panelBg, success, 0.22, 1),
        okBorder = success,
        cancelBackground = panelElevated,
        cancelBorder = linePrimary,
        buttonText = textPrimary,
    }

    return theme
end

local function buildLightTheme(accent, accentDark)
    local theme = buildDarkTheme(accent, accentDark)
    theme.name = "efb_design_light"

    local c = theme.colors
    c.base.bg = { 0.95, 0.96, 0.97, 1 }
    c.base.panel = { 0.99, 0.99, 1.00, 1 }
    c.base.panelElevated = { 0.94, 0.95, 0.97, 1 }
    c.base.panelInner = { 0.97, 0.98, 0.99, 1 }
    c.line.primary = { 0.78, 0.81, 0.85, 1 }
    c.line.subtle = { 0.87, 0.89, 0.92, 1 }
    c.textPalette.primary = { 0.08, 0.09, 0.10, 1 }
    c.textPalette.secondary = { 0.32, 0.35, 0.40, 1 }
    c.textPalette.muted = { 0.46, 0.50, 0.56, 1 }
    c.textPalette.disabled = { 0.62, 0.66, 0.71, 1 }

    c.background = c.base.bg
    c.panel = c.base.panel
    c.border = c.line.primary
    c.text = c.textPalette.primary
    c.label = c.textPalette.secondary
    c.grid = c.line.subtle

    return theme
end

local Theme = buildDarkTheme()
local LightTheme = buildLightTheme()
local currentTheme = deepCopy(Theme)

function buildEfbDesignTheme(accent, accentDark)
    local theme = buildDarkTheme(accent, accentDark)
    theme.fonts.default = currentTheme and currentTheme.fonts and currentTheme.fonts.default or Theme.fonts.default
    return theme
end

function applyEfbDesignTheme(accent, accentDark)
    setTheme(buildEfbDesignTheme(accent, accentDark))
    return currentTheme
end

function applyEfbDesignThemeFromW8(w8)
    w8 = w8 or W8
    if type(w8) ~= "table" then
        return applyEfbDesignTheme()
    end
    return applyEfbDesignTheme(w8.ACCENT, w8.ACCENT_DARK)
end

-- Backward-compatible wrappers.
function buildEfbMetroTheme(accent, accentDark)
    return buildEfbDesignTheme(accent, accentDark)
end

function applyEfbMetroTheme(accent, accentDark)
    return applyEfbDesignTheme(accent, accentDark)
end

function applyEfbMetroThemeFromW8(w8)
    return applyEfbDesignThemeFromW8(w8)
end

function getTheme()
    return currentTheme
end

function setTheme(newTheme)
    if type(newTheme) == "table" then
        currentTheme = deepCopy(newTheme)
    end
end

function getColor(path)
    if not path or path == "" then
        return nil
    end

    local current = currentTheme.colors
    for part in string.gmatch(path, "[^%.]+") do
        if type(current) ~= "table" then
            return nil
        end
        current = current[part]
    end

    return current
end

function getFontSize(sizeOrName)
    if type(sizeOrName) == "number" then
        return sizeOrName
    end
    if type(sizeOrName) == "string" then
        return currentTheme.fontSizes[sizeOrName] or currentTheme.fontSizes.normal
    end
    return currentTheme.fontSizes.normal
end

function getScaledFontSize(height, sizeOrName)
    if type(sizeOrName) == "number" then
        return sizeOrName
    end
    if type(height) ~= "number" or height <= 0 then
        return getFontSize(sizeOrName)
    end

    local scale = currentTheme.fontScale and currentTheme.fontScale.normal or 0.48
    if type(sizeOrName) == "string" and currentTheme.fontScale then
        scale = currentTheme.fontScale[sizeOrName] or scale
    end

    local size = height * scale
    local minSize = currentTheme.fontMin or currentTheme.fontSizes.small
    local maxSize = currentTheme.fontMax or currentTheme.fontSizes.title
    return math.max(minSize, math.min(maxSize, size))
end

function getFont()
    return currentTheme.fonts.default
end

function setFont(font)
    sasl.gl.setFontSize(font, 24)
    currentTheme.fonts.default = font
end

function multiplyColor(color, factor)
    if not color then
        return nil
    end
    factor = factor or 1
    return {
        math.min(1, (color[1] or 0) * factor),
        math.min(1, (color[2] or 0) * factor),
        math.min(1, (color[3] or 0) * factor),
        color[4] or 1,
    }
end

function blendColors(color1, color2, t)
    if not color1 or not color2 then
        return color1 or color2
    end
    t = clamp01(t)
    return {
        (color1[1] or 0) + ((color2[1] or 0) - (color1[1] or 0)) * t,
        (color1[2] or 0) + ((color2[2] or 0) - (color1[2] or 0)) * t,
        (color1[3] or 0) + ((color2[3] or 0) - (color1[3] or 0)) * t,
        (color1[4] or 1) + ((color2[4] or 1) - (color1[4] or 1)) * t,
    }
end

DefaultTheme = deepCopy(Theme)
