-- editor_tab_pa3.lua: PA-3 scroll and map controls for the FPLN editor.

defineProperty("contentHeight", 320)
defineProperty("headerHeight", 60)

pa3Props = {
    showNDBs = createProperty(true),
    showVORs = createProperty(true),
    showAPTs = createProperty(true),
    showFIXes = createProperty(false),
    showRSBNs = createProperty(true),
    showAirwaysHigh = createProperty(false),
    showAirwaysLow = createProperty(false),
    showGraticule = createProperty(true),
    showIsogones = createProperty(true),
    showHydrography = createProperty(true),
    keepArrivalLegStrip = createProperty(false),
    selectedMark = createProperty(0),
}

local lastValues = {
    showNDBs = nil,
    showVORs = nil,
    showAPTs = nil,
    showFIXes = nil,
    showRSBNs = nil,
    showAirwaysHigh = nil,
    showAirwaysLow = nil,
    showGraticule = nil,
    showIsogones = nil,
    showHydrography = nil,
    keepArrivalLegStrip = nil,
}

-- Layout (design system 5.x): left control column of open sections, right scroll
-- preview with its drive buttons in the footer. Recomputed whenever the tab is resized.
local PAD = 24
local TOP_PAD = 20
local BOTTOM_PAD = 20
local COL_GAP = 32
local LEFT_W = 440
local SECTION_GAP = 24
local HEADER_H = GUI_EFB_HEADER_H
local BTN_H = 32
local ROW_GAP = 8
local KV_ROW_H = 22
local KV_LABEL_W = 150
local HINT_H = 18
local MARK_INPUT_W = 120
local GROUP_LABEL_H = 22
local GROUP_GAP = 8
local SWITCH_H = 24
local SWITCH_ROW_H = 28
local HOLD_BTN_W = 150
local MINIMAP_W = 64
local MINIMAP_GAP = 12

local LABEL_SIZE = 13
local VALUE_SIZE = 14

local width = 1
local height = 1
local layoutW, layoutH = -1, -1
local L = {}
local PREVIEW_X, PREVIEW_Y, PREVIEW_W, PREVIEW_H = 0, 0, 1, 1
local PREVIEW_INNER_X, PREVIEW_INNER_Y, PREVIEW_INNER_W, PREVIEW_INNER_H = 0, 0, 1, 1
local MINIMAP_X, MINIMAP_Y, MINIMAP_H = 0, 0, 1

-- Component positions are properties so the layout can move them on resize.
-- SASL fixes a component's `size` from its first position and scales drawing
-- by position/size afterwards, so each property must start at its real rect
-- (layout runs before the components are built) and resizes only move them.
local P = {}
local R = {}
local function place(name, rect)
    R[name] = rect
    if P[name] then
        set(P[name], rect)
    end
end

local function posProp(name)
    P[name] = createProperty(R[name])
    return P[name]
end

local LAYER_GROUPS = {
    {
        title = "pa3.group.navaids",
        items = {
            { prop = "showNDBs", label = "pa3.label.ndb" },
            { prop = "showVORs", label = "pa3.label.vor" },
            { prop = "showRSBNs", label = "pa3.label.rsbn" },
            { prop = "showAPTs", label = "pa3.label.apt" },
            { prop = "showFIXes", label = "pa3.label.fix" },
        },
    },
    {
        title = "pa3.group.airways",
        items = {
            { prop = "showAirwaysHigh", label = "pa3.label.airways_high_short" },
            { prop = "showAirwaysLow", label = "pa3.label.airways_low_short" },
        },
    },
    {
        title = "pa3.group.topo",
        items = {
            { prop = "showGraticule", label = "pa3.label.graticule" },
            { prop = "showIsogones", label = "pa3.label.isogones" },
            { prop = "showHydrography", label = "pa3.label.hydrography" },
        },
    },
    {
        -- Arrival chart placement: the last leg's own strip kept next to the chart
        title = "pa3.group.arrival",
        items = {
            { prop = "keepArrivalLegStrip", label = "pa3.label.arrival_leg_strip" },
        },
    },
}

local selectedScrollPath = ""
local selectedScrollName = ""
local selectedMarks = {}
local selectedMarkIndex = 0
local previewTexture = nil
local previewPath = ""
local previewImageW = 1
local previewImageH = 1
local generatedPreview = {
    tiles = {},
    width = 1,
    tileHeight = 1,
    height = 1,
    marks = {},
}
local previewOffset = 0
local previewDragging = false
local previewDragStartY = 0
local previewDragStartOffset = 0
local previewDragMoved = false
local minimapDragging = false
local minimapDragMoved = false
local lastSelectedMarkValue = 0
local heldControl = nil
local wasVisible = false
local lastPreviewWasGenerated = nil

-- Press-and-hold drive buttons for the cockpit scroll; laid out under the preview.
local holdButtons = {
    { x = 0, y = 0, w = 1, h = 1, prop = function() return PA3.ScrollUpBtn end, text = "pa3.btn.scroll_up" },
    { x = 0, y = 0, w = 1, h = 1, prop = function() return PA3.ScrollDownBtn end, text = "pa3.btn.scroll_down" },
    { x = 0, y = 0, w = 1, h = 1, prop = function() return PA3.ReleaseBtn end, text = "pa3.btn.release" },
}

local previewScale
local clampPreviewOffset

local function isVisible()
    return activeTab == "pa3"
end

local function sameBasenameJson(path)
    return string.gsub(path, "%.[Pp][Nn][Gg]$", ".json")
end

local function customScrollState()
    return getPA3CustomScrollState()
end

local function isGeneratedPreview()
    return not customScrollState().active
end

local function isCustomPreviewEditable()
    local state = customScrollState()
    return state.active and state.path ~= "" and state.path == selectedScrollPath
end

local function refreshGeneratedPreview()
    generatedPreview = getPA3GeneratedScrollPreviewState()
end

local function currentPreviewWidth()
    if isGeneratedPreview() then
        return math.max(1, generatedPreview.width or 1)
    end
    return math.max(1, previewImageW)
end

local function currentPreviewHeight()
    if isGeneratedPreview() then
        return math.max(1, generatedPreview.height or 1)
    end
    return math.max(1, previewImageH)
end

local function currentPreviewMarks()
    if isGeneratedPreview() then
        return generatedPreview.marks or {}
    end
    if isCustomPreviewEditable() then
        return selectedMarks
    end
    return customScrollState().marks or {}
end

local function hasPreview()
    if isGeneratedPreview() then
        return #(generatedPreview.tiles or {}) > 0
    end
    return previewTexture ~= nil
end

local function readMarks(path)
    local f = io.open(sameBasenameJson(path), "r")
    if f then
        local metadata = json.decode(f:read("*all"))
        f:close()
        local marks = {}
        for _, mark in ipairs(metadata.marks or {}) do
            marks[#marks + 1] = tonumber(mark) or 0
        end
        table.sort(marks)
        return marks
    end
    return {}
end

local function copyMarks(marks)
    local copy = {}
    for _, mark in ipairs(marks) do
        copy[#copy + 1] = tonumber(mark) or 0
    end
    table.sort(copy)
    return copy
end

local function syncSelectedMarkProperty()
    if selectedMarkIndex > 0 and selectedMarks[selectedMarkIndex] then
        lastSelectedMarkValue = selectedMarks[selectedMarkIndex]
        set(pa3Props.selectedMark, lastSelectedMarkValue)
    else
        lastSelectedMarkValue = 0
        set(pa3Props.selectedMark, 0)
    end
end

local function selectMark(index)
    if index >= 1 and index <= #selectedMarks then
        selectedMarkIndex = index
    else
        selectedMarkIndex = 0
    end
    syncSelectedMarkProperty()
end

local function sortMarksKeepValue(value)
    table.sort(selectedMarks)
    selectedMarkIndex = 0
    local bestDistance = nil
    for i, mark in ipairs(selectedMarks) do
        local distance = math.abs(mark - value)
        if not bestDistance or distance < bestDistance then
            bestDistance = distance
            selectedMarkIndex = i
        end
    end
    syncSelectedMarkProperty()
end

local function clampMark(value)
    return math.max(0, math.min(currentPreviewHeight(), value))
end

local function addMark(value)
    if not isCustomPreviewEditable() then return end
    local mark = clampMark(value)
    selectedMarks[#selectedMarks + 1] = mark
    sortMarksKeepValue(mark)
    setStatusLine(t("pa3.msg.mark_added", { value = string.format("%.0f", mark) }))
end

local function nearestMark(value, screenThreshold)
    local scale = PREVIEW_INNER_W / currentPreviewWidth()
    local threshold = screenThreshold / scale
    local bestIndex = 0
    local bestDistance = threshold
    for i, mark in ipairs(currentPreviewMarks()) do
        local distance = math.abs(mark - value)
        if distance <= bestDistance then
            bestDistance = distance
            bestIndex = i
        end
    end
    return bestIndex
end

local function unloadPreview()
    if previewTexture then
        sasl.gl.unloadImage(previewTexture)
        previewTexture = nil
    end
end

local function loadPreview(path)
    if previewPath == path and previewTexture then
        return
    end
    unloadPreview()
    local texture = sasl.gl.loadImage(path)
    if texture then
        previewTexture = texture
        previewImageW, previewImageH = sasl.gl.getTextureSize(previewTexture)
        previewPath = path
        previewOffset = 0
    else
        previewPath = ""
        previewImageW = 1
        previewImageH = 1
        setStatusLine(t("pa3.msg.preview_failed"))
    end
end

local function syncActivePreview()
    local state = customScrollState()
    local generated = not state.active
    if lastPreviewWasGenerated ~= nil and generated ~= lastPreviewWasGenerated then
        selectMark(0)
        previewOffset = 0
    end
    lastPreviewWasGenerated = generated
    if state.active then
        if state.path ~= "" and (previewPath ~= state.path or not previewTexture) then
            loadPreview(state.path)
        end
    else
        if previewTexture then unloadPreview() end
        refreshGeneratedPreview()
    end
    clampPreviewOffset()
end

local function browsePNG()
    openFileBrowser({
        extension = ".png",
        title = t("browser.title.pa3_scroll"),
        return_tab = "pa3",
        default_path = sasl.getAircraftPath() .. "/pa3",
        mode = "load",
        no_files_message = t("browser.msg.no_files", { extension = ".png" }),
        on_load = function(fullPath, filename)
            selectedScrollPath = fullPath
            selectedScrollName = filename
            selectedMarks = readMarks(fullPath)
            selectMark(0)
            setStatusLine(t("pa3.msg.selected_scroll", { filename = filename }))
        end
    })
end

local function runPA3Command(name)
    sasl.commandOnce(sasl.findCommand("tu154b2/custom/nvu/pa3/" .. name))
end

local function generatePA3Map()
    if not nvu_navplan or not nvu_navplan.Legs or #nvu_navplan.Legs == 0 then
        setStatusLine(t("pa3.msg.need_nvu_plan"))
        return
    end
    runPA3Command("generate_map")
    refreshGeneratedPreview()
    selectMark(0)
    previewOffset = 0
    setStatusLine(t("pa3.msg.generated_map", { count = #nvu_navplan.Legs }))
end

local function loadSelectedScroll()
    if selectedScrollPath == "" then
        setStatusLine(t("pa3.msg.no_scroll_selected"))
        return
    end
    if loadPA3CustomScroll(selectedScrollPath, selectedScrollName) then
        PA3.Configuration.Marks = copyMarks(selectedMarks)
        loadPreview(selectedScrollPath)
        previewOffset = 0
        setStatusLine(t("pa3.msg.loaded_scroll", { filename = selectedScrollName }))
    else
        setStatusLine(t("pa3.msg.load_failed", { filename = selectedScrollName }))
    end
end

local function applyMarks()
    if not isCustomPreviewEditable() then return end
    PA3.Configuration.Marks = copyMarks(selectedMarks)
    setStatusLine(t("pa3.msg.marks_applied", { count = #selectedMarks }))
end

local function saveMetadata()
    if not isCustomPreviewEditable() then return end
    if selectedScrollPath == "" then
        setStatusLine(t("pa3.msg.no_scroll_selected"))
        return
    end
    local metadataPath = sameBasenameJson(selectedScrollPath)
    local f = io.open(metadataPath, "w")
    if f then
        f:write(json.encode({ marks = copyMarks(selectedMarks) }))
        f:close()
        setStatusLine(t("pa3.msg.metadata_saved"))
    else
        setStatusLine(t("pa3.msg.metadata_save_failed"))
    end
end

local function addMarkAtViewportCenter()
    if not isCustomPreviewEditable() or not hasPreview() then return end
    addMark((previewOffset + PREVIEW_INNER_H / 2) / previewScale())
end

local function deleteSelectedMark()
    if not isCustomPreviewEditable() then return end
    if selectedMarkIndex == 0 then
        setStatusLine(t("pa3.msg.no_mark_selected"))
        return
    end
    table.remove(selectedMarks, selectedMarkIndex)
    selectMark(math.min(selectedMarkIndex, #selectedMarks))
    setStatusLine(t("pa3.msg.mark_deleted"))
end

local function clearMarks()
    if not isCustomPreviewEditable() then return end
    selectedMarks = {}
    selectMark(0)
    setStatusLine(t("pa3.msg.marks_cleared"))
end

local function resetGenerated()
    runPA3Command("reset_scroll")
    refreshGeneratedPreview()
    selectMark(0)
    previewOffset = 0
    setStatusLine(t("pa3.msg.reset_generated"))
end

local function saveCurrentScroll()
    runPA3Command("save_scroll")
    setStatusLine(t("pa3.msg.save_requested"))
end

local TOPO_LAYER_PROPS = {
    { prop = "showGraticule", key = "Graticule" },
    { prop = "showIsogones", key = "Isogones" },
    { prop = "showHydrography", key = "Hydrography" },
}

local function syncFromPA3()
    set(pa3Props.showNDBs, getPA3Visibility("NDBs"))
    set(pa3Props.showVORs, getPA3Visibility("VORs"))
    set(pa3Props.showAPTs, getPA3Visibility("APTs"))
    set(pa3Props.showFIXes, getPA3Visibility("FIXes"))
    set(pa3Props.showRSBNs, getPA3Visibility("RSBNs"))
    set(pa3Props.showAirwaysHigh, getPA3Visibility("Airways_High"))
    set(pa3Props.showAirwaysLow, getPA3Visibility("Airways_Low"))
    lastValues.showNDBs = get(pa3Props.showNDBs)
    lastValues.showVORs = get(pa3Props.showVORs)
    lastValues.showAPTs = get(pa3Props.showAPTs)
    lastValues.showFIXes = get(pa3Props.showFIXes)
    lastValues.showRSBNs = get(pa3Props.showRSBNs)
    lastValues.showAirwaysHigh = get(pa3Props.showAirwaysHigh)
    lastValues.showAirwaysLow = get(pa3Props.showAirwaysLow)
    set(pa3Props.showGraticule, getPA3Visibility("Graticule"))
    lastValues.showGraticule = get(pa3Props.showGraticule)
    set(pa3Props.showIsogones, getPA3Visibility("Isogones"))
    lastValues.showIsogones = get(pa3Props.showIsogones)
    set(pa3Props.showHydrography, getPA3Visibility("Hydrography"))
    lastValues.showHydrography = get(pa3Props.showHydrography)
    set(pa3Props.keepArrivalLegStrip, getPA3Option("KeepArrivalLegStrip") == true)
    lastValues.keepArrivalLegStrip = get(pa3Props.keepArrivalLegStrip)
end

local function applyToPA3()
    local changed = false

    if get(pa3Props.showNDBs) ~= lastValues.showNDBs then
        setPA3Visibility("NDBs", get(pa3Props.showNDBs))
        lastValues.showNDBs = get(pa3Props.showNDBs)
        changed = true
    end
    if get(pa3Props.showVORs) ~= lastValues.showVORs then
        setPA3Visibility("VORs", get(pa3Props.showVORs))
        lastValues.showVORs = get(pa3Props.showVORs)
        changed = true
    end
    if get(pa3Props.showAPTs) ~= lastValues.showAPTs then
        setPA3Visibility("APTs", get(pa3Props.showAPTs))
        lastValues.showAPTs = get(pa3Props.showAPTs)
        changed = true
    end
    if get(pa3Props.showFIXes) ~= lastValues.showFIXes then
        setPA3Visibility("FIXes", get(pa3Props.showFIXes))
        lastValues.showFIXes = get(pa3Props.showFIXes)
        changed = true
    end
    if get(pa3Props.showRSBNs) ~= lastValues.showRSBNs then
        setPA3Visibility("RSBNs", get(pa3Props.showRSBNs))
        lastValues.showRSBNs = get(pa3Props.showRSBNs)
        changed = true
    end
    if get(pa3Props.showAirwaysHigh) ~= lastValues.showAirwaysHigh then
        setPA3Visibility("Airways_High", get(pa3Props.showAirwaysHigh))
        lastValues.showAirwaysHigh = get(pa3Props.showAirwaysHigh)
        changed = true
    end
    if get(pa3Props.showAirwaysLow) ~= lastValues.showAirwaysLow then
        setPA3Visibility("Airways_Low", get(pa3Props.showAirwaysLow))
        lastValues.showAirwaysLow = get(pa3Props.showAirwaysLow)
        changed = true
    end
    -- Topographic base layers
    for _, layer in ipairs(TOPO_LAYER_PROPS) do
        local value = get(pa3Props[layer.prop])
        if value ~= lastValues[layer.prop] then
            setPA3Visibility(layer.key, value)
            lastValues[layer.prop] = value
            changed = true
        end
    end
    -- Tape layout: the last leg's own strip next to the arrival chart
    if get(pa3Props.keepArrivalLegStrip) ~= lastValues.keepArrivalLegStrip then
        setPA3Option("KeepArrivalLegStrip", get(pa3Props.keepArrivalLegStrip))
        lastValues.keepArrivalLegStrip = get(pa3Props.keepArrivalLegStrip)
        changed = true
        -- The chart moves on the tape, so the marks have to follow
        if refreshPA3Layout then
            refreshPA3Layout()
        end
    end

    if changed then
        runPA3Command("redraw")
    end
end

local function releaseHold()
    if heldControl then
        set(heldControl, 0)
        heldControl = nil
    end
end

previewScale = function()
    return PREVIEW_INNER_W / currentPreviewWidth()
end

local function maxPreviewOffset()
    return math.max(0, currentPreviewHeight() * previewScale() - PREVIEW_INNER_H)
end

clampPreviewOffset = function()
    previewOffset = math.max(0, math.min(maxPreviewOffset(), previewOffset))
end

local function hit(rect, x, y)
    return x >= rect.x and x <= rect.x + rect.w and y >= rect.y and y <= rect.y + rect.h
end

local function inPreview(x, y)
    return x >= PREVIEW_INNER_X and x <= PREVIEW_INNER_X + PREVIEW_INNER_W and y >= PREVIEW_INNER_Y and y <= PREVIEW_INNER_Y + PREVIEW_INNER_H
end

local function inMinimap(x, y)
    return x >= MINIMAP_X and x <= MINIMAP_X + MINIMAP_W and y >= MINIMAP_Y and y <= MINIMAP_Y + MINIMAP_H
end

local function themeColor(path, fallback)
    local color = getColor(path)
    return color or fallback
end

local function labelColor()
    return themeColor("textPalette.muted", { 0.435, 0.478, 0.529, 1 })
end

local function secondaryColor()
    return themeColor("textPalette.secondary", { 0.655, 0.690, 0.741, 1 })
end

local function valueColor()
    return themeColor("textPalette.primary", { 0.902, 0.922, 0.945, 1 })
end

-- Shrink a value until it fits its cell; long scroll file names must not run
-- into the next column.
local function fitText(text, size, maxWidth)
    return gui_fitTextSize(avia_font, text, size, maxWidth, 10)
end

local function drawKV(x, y, w, label, value)
    sasl.gl.drawText(avia_font, x, y + 6, label, LABEL_SIZE, false, false, TEXT_ALIGN_LEFT, labelColor())
    local valueW = w - KV_LABEL_W
    sasl.gl.drawText(avia_font, x + KV_LABEL_W, y + 6, value, fitText(value, VALUE_SIZE, valueW), false, false,
        TEXT_ALIGN_LEFT, valueColor())
end

local function computeLayout(w, h)
    layoutW, layoutH = w, h
    width, height = w, h
    local x = PAD
    local half = (LEFT_W - ROW_GAP) / 2
    local third = (LEFT_W - ROW_GAP * 2) / 3
    local quarter = (LEFT_W - ROW_GAP * 3) / 4

    -- Scroll source: what the PA-3 shows and where it comes from.
    local top = h - TOP_PAD
    local sourceH = HEADER_H + 12 + BTN_H + ROW_GAP + BTN_H + 12 + KV_ROW_H * 2
    L.source = { x = x, y = top - sourceH, w = LEFT_W, h = sourceH }
    local rowY = top - HEADER_H - 12 - BTN_H
    place("generate", { x, rowY, half, BTN_H })
    place("reset", { x + half + ROW_GAP, rowY, half, BTN_H })
    rowY = rowY - ROW_GAP - BTN_H
    place("browse", { x, rowY, third, BTN_H })
    place("load", { x + third + ROW_GAP, rowY, third, BTN_H })
    place("save", { x + (third + ROW_GAP) * 2, rowY, third, BTN_H })
    L.kvY = rowY - 12 - KV_ROW_H

    -- Mark editor.
    top = L.source.y - SECTION_GAP
    local marksH = HEADER_H + 10 + HINT_H + ROW_GAP + BTN_H + ROW_GAP + BTN_H
    L.marks = { x = x, y = top - marksH, w = LEFT_W, h = marksH }
    L.marksHintY = top - HEADER_H - 10 - HINT_H
    rowY = L.marksHintY - ROW_GAP - BTN_H
    L.markRowY = rowY
    place("markInput", { x + KV_LABEL_W, rowY, MARK_INPUT_W, BTN_H })
    local addX = x + KV_LABEL_W + MARK_INPUT_W + ROW_GAP
    place("addCenter", { addX, rowY, x + LEFT_W - addX, BTN_H })
    rowY = rowY - ROW_GAP - BTN_H
    place("deleteMark", { x, rowY, quarter, BTN_H })
    place("clearMarks", { x + (quarter + ROW_GAP), rowY, quarter, BTN_H })
    place("applyMarks", { x + (quarter + ROW_GAP) * 2, rowY, quarter, BTN_H })
    place("saveMetadata", { x + (quarter + ROW_GAP) * 3, rowY, quarter, BTN_H })

    -- Map layers, grouped two switches per row.
    top = L.marks.y - SECTION_GAP
    local y = top - HEADER_H - GROUP_GAP
    L.groupLabelY = {}
    for gi, group in ipairs(LAYER_GROUPS) do
        y = y - GROUP_LABEL_H
        L.groupLabelY[gi] = y
        for i, item in ipairs(group.items) do
            local col = (i - 1) % 2
            local row = math.floor((i - 1) / 2)
            place(item.prop, { x + col * (half + ROW_GAP),
                y - (row + 1) * SWITCH_ROW_H + (SWITCH_ROW_H - SWITCH_H) / 2, half, SWITCH_H })
        end
        y = y - math.ceil(#group.items / 2) * SWITCH_ROW_H - GROUP_GAP
    end
    L.layers = { x = x, y = y, w = LEFT_W, h = top - y }

    -- Preview column: header, scroll + minimap, drive buttons in the footer.
    PREVIEW_X = PAD + LEFT_W + COL_GAP
    PREVIEW_W = math.max(1, w - PREVIEW_X - PAD)
    PREVIEW_Y = BOTTOM_PAD
    PREVIEW_H = h - TOP_PAD - BOTTOM_PAD
    for i, item in ipairs(holdButtons) do
        item.x = PREVIEW_X + (i - 1) * (HOLD_BTN_W + ROW_GAP)
        item.y = PREVIEW_Y
        item.w = HOLD_BTN_W
        item.h = BTN_H
    end
    PREVIEW_INNER_X = PREVIEW_X
    PREVIEW_INNER_Y = PREVIEW_Y + BTN_H + 12
    PREVIEW_INNER_W = math.max(1, PREVIEW_W - MINIMAP_W - MINIMAP_GAP)
    PREVIEW_INNER_H = math.max(1, h - TOP_PAD - HEADER_H - 10 - PREVIEW_INNER_Y)
    MINIMAP_X = PREVIEW_INNER_X + PREVIEW_INNER_W + MINIMAP_GAP
    MINIMAP_Y = PREVIEW_INNER_Y
    MINIMAP_H = PREVIEW_INNER_H
    clampPreviewOffset()
end

local function drawSourceSection()
    local state = customScrollState()
    local r = L.source
    local ruleY = gui_efbSectionHeader(r.x, r.y, r.w, r.h, t("pa3.source.header"))

    local modeText = gui_utf8Upper(state.active and t("pa3.value.custom") or t("pa3.value.generated"))
    local chipW = sasl.gl.measureText(avia_font, modeText, 11, false, false) + 16
    gui_efbChip(r.x + r.w - chipW, ruleY + 5, chipW, 18, modeText,
        state.active and themeColor("state.accent", { 0.17, 0.49, 0.71, 1 }) or secondaryColor(), 11)

    drawKV(r.x, L.kvY + KV_ROW_H, r.w, t("pa3.label.active_scroll"),
        state.active and state.name or t("pa3.value.generated"))
    drawKV(r.x, L.kvY, r.w, t("pa3.label.selected_scroll"),
        selectedScrollName ~= "" and selectedScrollName or t("pa3.value.none"))
end

local function drawMarksSection()
    local r = L.marks
    gui_efbSectionHeader(r.x, r.y, r.w, r.h, t("pa3.marks.header"), tostring(#currentPreviewMarks()))

    local editable = isCustomPreviewEditable()
    if not editable then
        local hint = t("pa3.marks.readonly")
        sasl.gl.drawText(avia_font, r.x, L.marksHintY + 4, hint, fitText(hint, LABEL_SIZE, r.w), false, false,
            TEXT_ALIGN_LEFT, labelColor())
    end

    local labelY = L.markRowY + BTN_H / 2 - LABEL_SIZE / 3
    sasl.gl.drawText(avia_font, r.x, labelY, t("pa3.label.selected_mark"), LABEL_SIZE, false, false,
        TEXT_ALIGN_LEFT, labelColor())
    if not editable then
        -- The number input is hidden; show the placeholder in its slot.
        sasl.gl.drawText(avia_font, r.x + KV_LABEL_W, labelY, t("pa3.value.none"), VALUE_SIZE, false, false,
            TEXT_ALIGN_LEFT,
            themeColor("textPalette.disabled", { 0.247, 0.290, 0.333, 1 }))
    end
end

local function drawLayersSection()
    local r = L.layers
    gui_efbSectionHeader(r.x, r.y, r.w, r.h, t("pa3.layers.header"))
    for gi, group in ipairs(LAYER_GROUPS) do
        sasl.gl.drawText(avia_font, r.x, L.groupLabelY[gi] + 6, gui_utf8Upper(t(group.title)), 11, false, false,
            TEXT_ALIGN_LEFT, labelColor())
    end
end

local function drawHoldButton(item, isHeld)
    local bg = isHeld and themeColor("state.accent", { 0.17, 0.49, 0.71, 1 })
        or themeColor("button.normal", { 0.071, 0.102, 0.133, 1 })
    sasl.gl.drawRectangle(item.x, item.y, item.w, item.h, bg)
    sasl.gl.drawFrame(item.x, item.y, item.w, item.h, themeColor("line.primary", { 0.184, 0.227, 0.275, 1 }))
    local text = t(item.text)
    local size = fitText(text, VALUE_SIZE, item.w - 16)
    sasl.gl.drawText(avia_font, item.x + item.w / 2, item.y + item.h / 2 - size / 3, text, size, false, false,
        TEXT_ALIGN_CENTER, valueColor())
end

-- Footer readout right of the drive buttons: cockpit scroll position and mark count.
local function drawPreviewReadout()
    local state = customScrollState()
    local y = PREVIEW_Y + BTN_H / 2 - VALUE_SIZE / 3
    local right = PREVIEW_X + PREVIEW_W
    local pairsToDraw = {
        { t("pa3.label.marks"), tostring(#currentPreviewMarks()) },
        { t("pa3.label.scroll_pos"), string.format("%.0f", state.scroll or 0) },
    }
    for _, item in ipairs(pairsToDraw) do
        sasl.gl.drawText(avia_font, right, y, item[2], VALUE_SIZE, false, false, TEXT_ALIGN_RIGHT, valueColor())
        right = right - sasl.gl.measureText(avia_font, item[2], VALUE_SIZE, false, false) - 8
        sasl.gl.drawText(avia_font, right, y, item[1], LABEL_SIZE, false, false, TEXT_ALIGN_RIGHT, labelColor())
        right = right - sasl.gl.measureText(avia_font, item[1], LABEL_SIZE, false, false) - 24
    end
end

local function drawGeneratedTiles(x, y, scale, clipBottom, clipTop, alpha)
    local width = currentPreviewWidth()
    local tileHeight = generatedPreview.tileHeight or 1
    for index, tile in ipairs(generatedPreview.tiles or {}) do
        local tileY = y + (index - 1) * tileHeight * scale
        local drawHeight = tileHeight * scale
        if (not clipBottom or tileY + drawHeight >= clipBottom) and (not clipTop or tileY <= clipTop) then
            sasl.gl.drawTexturePart(tile, x, tileY, width * scale, drawHeight,
                0, 0, width, tileHeight, { 1, 1, 1, alpha or 1 })
        end
    end
end

local function drawPreviewTexture(x, y, w, h, clipBottom, clipTop, alpha)
    if isGeneratedPreview() then
        drawGeneratedTiles(x, y, w / currentPreviewWidth(), clipBottom, clipTop, alpha)
    else
        sasl.gl.drawTexture(previewTexture, x, y, w, h, { 1, 1, 1, alpha or 1 })
    end
end

local function drawPreview()
    gui_efbSectionHeader(PREVIEW_X, PREVIEW_Y, PREVIEW_W, PREVIEW_H, t("pa3.preview.header"),
        gui_utf8Upper(t("pa3.label.minimap")))
    local innerX = PREVIEW_INNER_X
    local innerY = PREVIEW_INNER_Y
    local innerW = PREVIEW_INNER_W
    local innerH = PREVIEW_INNER_H
    local insetColor = themeColor("base.panelInner", { 0.059, 0.082, 0.110, 1 })
    local insetFrame = themeColor("line.subtle", { 0.122, 0.153, 0.200, 1 })
    sasl.gl.drawRectangle(innerX, innerY, innerW, innerH, insetColor)
    sasl.gl.drawFrame(innerX, innerY, innerW, innerH, insetFrame)

    if not hasPreview() then
        sasl.gl.drawText(avia_font, innerX + innerW / 2, innerY + innerH / 2, t("pa3.preview.empty"), 16, false,
            false, TEXT_ALIGN_CENTER, secondaryColor())
        sasl.gl.drawRectangle(MINIMAP_X, MINIMAP_Y, MINIMAP_W, MINIMAP_H, insetColor)
        sasl.gl.drawFrame(MINIMAP_X, MINIMAP_Y, MINIMAP_W, MINIMAP_H, insetFrame)
        return
    end

    local scale = innerW / currentPreviewWidth()
    local drawW = currentPreviewWidth() * scale
    local drawH = currentPreviewHeight() * scale
    local drawX = innerX
    local drawY = innerY - previewOffset
    if drawH < innerH then
        drawY = innerY + (innerH - drawH) / 2
    end

    sasl.gl.setClipArea(innerX, innerY, innerW, innerH)
    drawPreviewTexture(drawX, drawY, drawW, drawH, innerY, innerY + innerH, 1)
    for i, mark in ipairs(currentPreviewMarks()) do
        local y = drawY + (tonumber(mark) or 0) * scale
        if y >= innerY and y <= innerY + innerH then
            local color = i == selectedMarkIndex and { 0.15, 0.85, 1.0, 1 } or { 1, 0.72, 0.15, 0.95 }
            sasl.gl.drawLine(innerX, y, innerX + innerW, y, color)
            if i == selectedMarkIndex then
                sasl.gl.drawRectangle(innerX, y - 2, innerW, 4, { 0.15, 0.85, 1.0, 0.35 })
            end
        end
    end
    sasl.gl.resetClipArea()

    sasl.gl.drawRectangle(MINIMAP_X, MINIMAP_Y, MINIMAP_W, MINIMAP_H, insetColor)
    sasl.gl.drawFrame(MINIMAP_X, MINIMAP_Y, MINIMAP_W, MINIMAP_H, insetFrame)
    local miniScale = math.min(MINIMAP_W / currentPreviewWidth(), MINIMAP_H / currentPreviewHeight())
    local miniW = currentPreviewWidth() * miniScale
    local miniH = currentPreviewHeight() * miniScale
    local miniX = MINIMAP_X + (MINIMAP_W - miniW) / 2
    local miniY = MINIMAP_Y + (MINIMAP_H - miniH) / 2
    sasl.gl.setClipArea(MINIMAP_X, MINIMAP_Y, MINIMAP_W, MINIMAP_H)
    drawPreviewTexture(miniX, miniY, miniW, miniH, MINIMAP_Y, MINIMAP_Y + MINIMAP_H, 0.85)
    for i, mark in ipairs(currentPreviewMarks()) do
        local y = miniY + (tonumber(mark) or 0) * miniScale
        local color = i == selectedMarkIndex and { 0.15, 0.85, 1.0, 1 } or { 1, 0.72, 0.15, 0.95 }
        sasl.gl.drawLine(MINIMAP_X, y, MINIMAP_X + MINIMAP_W, y, color)
    end
    local viewY = miniY + (previewOffset / scale) * miniScale
    local viewH = math.min(currentPreviewHeight(), PREVIEW_INNER_H / scale) * miniScale
    sasl.gl.drawFrame(MINIMAP_X + 2, viewY, MINIMAP_W - 4, viewH, { 0.15, 0.85, 1.0, 0.95 })
    sasl.gl.resetClipArea()
end

local function previewMarkFromY(y)
    local scale = previewScale()
    local drawH = currentPreviewHeight() * scale
    local drawY = PREVIEW_INNER_Y - previewOffset
    if drawH < PREVIEW_INNER_H then
        drawY = PREVIEW_INNER_Y + (PREVIEW_INNER_H - drawH) / 2
    end
    return clampMark((y - drawY) / scale)
end

local function handleMarkClick(value, threshold)
    local index = nearestMark(value, threshold)
    if index > 0 then
        if isCustomPreviewEditable() then
            selectMark(index)
            setStatusLine(t("pa3.msg.mark_selected", { value = string.format("%.0f", selectedMarks[index]) }))
        end
    else
        addMark(value)
    end
end

local function jumpPreviewToMark(value)
    previewOffset = value * previewScale() - PREVIEW_INNER_H / 2
    clampPreviewOffset()
end

local function minimapMarkFromY(y)
    local miniScale = math.min(MINIMAP_W / currentPreviewWidth(), MINIMAP_H / currentPreviewHeight())
    local miniH = currentPreviewHeight() * miniScale
    local miniY = MINIMAP_Y + (MINIMAP_H - miniH) / 2
    return clampMark((y - miniY) / miniScale)
end

local function handleMinimapNavigation(y)
    local mark = minimapMarkFromY(y)
    jumpPreviewToMark(mark)
end

local function ensureLayout()
    local pos = get(position)
    if pos[3] ~= layoutW or pos[4] ~= layoutH then
        computeLayout(pos[3], pos[4])
    end
end

function update()
    ensureLayout()
    local nowVisible = editorUiActive and isVisible()
    if nowVisible and not wasVisible then
        syncFromPA3()
        syncActivePreview()
    elseif not nowVisible then
        if wasVisible then unloadPreview() end
        releaseHold()
        previewDragging = false
        minimapDragging = false
    end
    wasVisible = nowVisible

    if nowVisible then
        syncActivePreview()
        if selectedMarkIndex > 0 then
            local value = get(pa3Props.selectedMark)
            if value ~= lastSelectedMarkValue then
                selectedMarks[selectedMarkIndex] = clampMark(value)
                sortMarksKeepValue(selectedMarks[selectedMarkIndex])
            end
        end
        applyToPA3()
        updateAll(components)
    end
end

function draw()
    if not isVisible() then return end

    ensureLayout()
    drawSourceSection()
    drawMarksSection()
    drawLayersSection()
    drawPreview()
    drawPreviewReadout()
    drawAll(components)

    for _, item in ipairs(holdButtons) do
        drawHoldButton(item, heldControl ~= nil and heldControl == item.prop())
    end
end

function onMouseDown(component, x, y, button)
    if not isVisible() or button ~= MB_LEFT then return false end

    for _, item in pairs(holdButtons) do
        if hit(item, x, y) then
            heldControl = item.prop()
            set(heldControl, 1)
            return true
        end
    end

    if inPreview(x, y) and hasPreview() then
        previewDragging = true
        previewDragStartY = y
        previewDragStartOffset = previewOffset
        previewDragMoved = false
        return true
    end

    if inMinimap(x, y) and hasPreview() then
        minimapDragging = true
        minimapDragMoved = false
        handleMinimapNavigation(y)
        return true
    end

    return false
end

function onMouseMove(component, x, y, button)
    if not isVisible() then return false end
    if previewDragging then
        if math.abs(y - previewDragStartY) > 3 then
            previewDragMoved = true
        end
        previewOffset = previewDragStartOffset + (previewDragStartY - y)
        clampPreviewOffset()
        return true
    end
    if minimapDragging then
        minimapDragMoved = true
        handleMinimapNavigation(y)
        return true
    end
    return false
end

function onMouseUp(component, x, y, button)
    if button == MB_LEFT then
        if heldControl then
            releaseHold()
            return true
        end
        if previewDragging then
            if not previewDragMoved then
                handleMarkClick(previewMarkFromY(y), 10)
            end
            previewDragging = false
            return true
        end
        if minimapDragging then
            if not minimapDragMoved then
                local mark = minimapMarkFromY(y)
                handleMarkClick(mark, 5)
                jumpPreviewToMark(mark)
            end
            minimapDragging = false
            return true
        end
    end
    return false
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if not isVisible() or not hasPreview() or not (inPreview(x, y) or inMinimap(x, y)) then return false end
    previewOffset = previewOffset - value * 90
    clampPreviewOffset()
    return true
end

local function actionButton(prop, textKey, kind, onClick, enabled)
    return gui_button {
        position = posProp(prop),
        text = function() return t(textKey) end,
        color = gui_efbButtonColor(kind),
        visible = isVisible,
        enabled = enabled,
        onMouseClick = onClick,
    }
end

local function hasSelectedScroll()
    return selectedScrollPath ~= ""
end

ensureLayout()

components = {
    -- Scroll source
    actionButton("generate", "pa3.btn.generate_map", "primary", generatePA3Map),
    actionButton("reset", "pa3.btn.reset_generated", nil, resetGenerated),
    actionButton("browse", "pa3.btn.browse_png", nil, browsePNG),
    actionButton("load", "pa3.btn.load_selected", "secondary", loadSelectedScroll, hasSelectedScroll),
    actionButton("save", "pa3.btn.save_scroll", nil, saveCurrentScroll),

    -- Mark editor
    gui_number_input {
        position = posProp("markInput"),
        data = pa3Props.selectedMark,
        min = 0,
        max = 30000,
        step = 1,
        precision = 0,
        suffix = "",
        visible = function() return isVisible() and isCustomPreviewEditable() end,
    },
    actionButton("addCenter", "pa3.btn.add_center", nil, addMarkAtViewportCenter, isCustomPreviewEditable),
    actionButton("deleteMark", "pa3.btn.delete_mark", "destructive", deleteSelectedMark, isCustomPreviewEditable),
    actionButton("clearMarks", "pa3.btn.clear_marks", nil, clearMarks, isCustomPreviewEditable),
    actionButton("applyMarks", "pa3.btn.apply_marks", "secondary", applyMarks, isCustomPreviewEditable),
    actionButton("saveMetadata", "pa3.btn.save_metadata", nil, saveMetadata, isCustomPreviewEditable),
}

-- Map layer switches, laid out per LAYER_GROUPS.
for _, group in ipairs(LAYER_GROUPS) do
    for _, item in ipairs(group.items) do
        local labelKey = item.label
        components[#components + 1] = gui_switch {
            position = posProp(item.prop),
            label = function() return t(labelKey) end,
            data = pa3Props[item.prop],
            visible = isVisible,
        }
    end
end
