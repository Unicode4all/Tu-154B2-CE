-- editor_leg.lua: Horizontal NVU leg editor row
-- Uses property-based data binding for gui framework compatibility

defineProperty("legData", nil)
local course_format = request("main_panel/nvu/airdrome_planner.lua")

local label_font = sasl.gl.loadFont("Verdana.ttf")



local y               = 0 -- cells fill the row (NVU_LEG_HEIGHT == fieldHeight)

local x_name          = NVU_LEG_X0
local x_s             = x_name + nameWidth + spacing
local x_dtk           = x_s + sWidth + spacing
local x_dtk_label     = x_dtk + dtkWidth + spacing
-- Soviet NVU variable positions (after DTK label)
local x_ipuNach       = x_dtk_label + labelWidth + spacing
local x_sigma         = x_ipuNach + ipuNachWidth + spacing
local x_prefixSigma   = x_sigma + sigmaWidth + spacing
local x_suffixSigma   = x_prefixSigma + prefixSigmaWidth + spacing
local x_ozmpuV        = x_suffixSigma + suffixSigmaWidth + spacing
local x_ozmpuP        = x_ozmpuV + ozmpuVWidth + spacing

-- Create properties for this row's fields
legProps              = {
    NAME = createProperty(""),
    S = createProperty(0),
    DTK = createProperty(""),
    -- Soviet NVU variables (read-only)
    IPU_nach = createProperty(""),     -- Initial True Track (ИПУнач)
    sigma = createProperty(""),        -- Segment Convergence (σ)
    prefix_sigma = createProperty(""), -- Cumul. Conv. from Dep (Σσв)
    suffix_sigma = createProperty(""), -- Cumul. Conv. to Arr (Σσп)
    OZMPU_v = createProperty(""),      -- GC Mag Track Dep Ref (ОЗМПУв)
    OZMPU_p = createProperty(""),      -- GC Mag Track Arr Ref (ОЗМПУп)
}

-- Position properties (adjusted for horizontal scroll)
local pos_name        = createProperty({ x_name, y, nameWidth, fieldHeight })
local pos_s           = createProperty({ x_s, y, sWidth, fieldHeight })
local pos_dtk         = createProperty({ x_dtk, y, dtkWidth, fieldHeight })
local pos_dtk_label   = createProperty({ x_dtk_label, y, labelWidth, fieldHeight })
local pos_ipuNach     = createProperty({ x_ipuNach, y, ipuNachWidth, fieldHeight })
local pos_sigma       = createProperty({ x_sigma, y, sigmaWidth, fieldHeight })
local pos_prefixSigma = createProperty({ x_prefixSigma, y, prefixSigmaWidth, fieldHeight })
local pos_suffixSigma = createProperty({ x_suffixSigma, y, suffixSigmaWidth, fieldHeight })
local pos_ozmpuV      = createProperty({ x_ozmpuV, y, ozmpuVWidth, fieldHeight })
local pos_ozmpuP      = createProperty({ x_ozmpuP, y, ozmpuPWidth, fieldHeight })

-- Track the last leg reference to detect changes
local lastLegRef      = nil
local lastHOffset     = nil
local fieldFocus = { NAME = createProperty(false), S = createProperty(false), DTK = createProperty(false) }

local function syncPositions(hOffset)
    hOffset = hOffset or 0
    if lastHOffset == hOffset then
        return
    end
    lastHOffset = hOffset
    set(pos_name, { x_name - hOffset, y, nameWidth, fieldHeight })
    set(pos_s, { x_s - hOffset, y, sWidth, fieldHeight })
    set(pos_dtk, { x_dtk - hOffset, y, dtkWidth, fieldHeight })
    set(pos_dtk_label, { x_dtk_label - hOffset, y, labelWidth, fieldHeight })
    set(pos_ipuNach, { x_ipuNach - hOffset, y, ipuNachWidth, fieldHeight })
    set(pos_sigma, { x_sigma - hOffset, y, sigmaWidth, fieldHeight })
    set(pos_prefixSigma, { x_prefixSigma - hOffset, y, prefixSigmaWidth, fieldHeight })
    set(pos_suffixSigma, { x_suffixSigma - hOffset, y, suffixSigmaWidth, fieldHeight })
    set(pos_ozmpuV, { x_ozmpuV - hOffset, y, ozmpuVWidth, fieldHeight })
    set(pos_ozmpuP, { x_ozmpuP - hOffset, y, ozmpuPWidth, fieldHeight })
end

function update()
    syncPositions(_G.nvu_leg_hscroll_offset or 0)
    local leg_ref = get(legData)
    if leg_ref ~= lastLegRef and lastLegRef then
        -- Commit a focused edit to its original leg before this visible row is recycled.
        for _, focused in pairs(fieldFocus) do set(focused, false) end
        updateAll(components)
    end
    if leg_ref == nil then
        set(visible, false)
        lastLegRef = nil
    else
        set(visible, true)
        -- Sync properties from data when leg changes
        if leg_ref ~= lastLegRef then
            set(legProps.NAME, leg_ref.NAME or "")
            set(legProps.S, leg_ref.S or 0)
            set(legProps.DTK, course_format.format_course(leg_ref.DTK or 0, true))
            -- Soviet NVU variables
            set(legProps.IPU_nach, leg_ref.IPU_nach and string.format("%.1f", leg_ref.IPU_nach) or "")
            set(legProps.sigma, leg_ref.sigma and string.format("%+.1f", leg_ref.sigma) or "")
            set(legProps.prefix_sigma, leg_ref.prefix_sigma and string.format("%.1f", leg_ref.prefix_sigma) or "")
            set(legProps.suffix_sigma, leg_ref.suffix_sigma and string.format("%.1f", leg_ref.suffix_sigma) or "")
            set(legProps.OZMPU_v, leg_ref.OZMPU_v and course_format.format_course(leg_ref.OZMPU_v) or "")
            set(legProps.OZMPU_p, leg_ref.OZMPU_p and course_format.format_course(leg_ref.OZMPU_p) or "")
            lastLegRef = leg_ref
        end
    end

    updateAll(components)
end

function draw()
    drawAll(components)
end

-- Callbacks to apply property changes back to the data
local function applyNAME()
    local leg_ref = lastLegRef
    if leg_ref then
        leg_ref.NAME = get(legProps.NAME)
        set(nvu_navplan_changed, 1)
    end
end

local function applyS()
    local leg_ref = lastLegRef
    if leg_ref then
        leg_ref.S = get(legProps.S)
        set(nvu_navplan_changed, 1)
    end
end

local function applyDTK()
    local leg_ref = lastLegRef
    if leg_ref then
        local course = course_format.parse_course(get(legProps.DTK))
        if course then
            leg_ref.DTK = course
            set(nvu_navplan_changed, 1)
        else
            setStatusLine(t("nvu.msg.invalid_dtk"))
        end
        set(legProps.DTK, course_format.format_course(leg_ref.DTK or 0, true))
    end
end

-- Table cells (design system 11): inline, no per-cell box; numbers right-aligned.
local function computedCell(pos_prop, data_prop, field)
    return gui_textfield {
        position = pos_prop,
        data = data_prop,
        inline = true,
        autoFit = true,
        readOnly = true,
        align = TEXT_ALIGN_RIGHT,
        visible = function()
            local leg_ref = get(legData)
            return leg_ref ~= nil and leg_ref[field] ~= nil
        end,
    }
end

components = {
    gui_textfield {
        position = pos_name,
        data = legProps.NAME,
        focused = fieldFocus.NAME,
        onSetData = applyNAME,
        inputType = "string",
        max_length = 16,
        inline = true,
        autoFit = true,
    },
    gui_textfield {
        position = pos_s,
        data = legProps.S,
        focused = fieldFocus.S,
        onSetData = applyS,
        inputType = "number",
        max_length = 6,
        inline = true,
        autoFit = true,
        align = TEXT_ALIGN_RIGHT,
    },
    gui_textfield {
        position = pos_dtk,
        data = legProps.DTK,
        displayText = function()
            local leg_ref = get(legData)
            return leg_ref and course_format.format_course(leg_ref.DTK or 0) or ""
        end,
        focused = fieldFocus.DTK,
        onSetData = applyDTK,
        inputType = "string",
        max_length = 6,
        inline = true,
        autoFit = true,
        align = TEXT_ALIGN_RIGHT,
    },
    -- Soviet NVU variables (computed, shown only when values exist)
    computedCell(pos_ipuNach, legProps.IPU_nach, "IPU_nach"),
    computedCell(pos_sigma, legProps.sigma, "sigma"),
    computedCell(pos_prefixSigma, legProps.prefix_sigma, "prefix_sigma"),
    computedCell(pos_suffixSigma, legProps.suffix_sigma, "suffix_sigma"),
    computedCell(pos_ozmpuV, legProps.OZMPU_v, "OZMPU_v"),
    computedCell(pos_ozmpuP, legProps.OZMPU_p, "OZMPU_p"),
}
