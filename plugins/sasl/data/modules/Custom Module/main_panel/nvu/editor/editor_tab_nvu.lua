-- editor_tab_nvu.lua: NVU Plan tab content
-- Uses property-based data binding for gui framework compatibility
-- Accesses globals: activeTab, status, filename, nvu_navplan, nvu_navplan_changed

defineProperty("contentHeight", 320)
defineProperty("headerHeight", 60)

-- NVU plan browse path (set by file browser)
nvu_browse_path              = ""

-- Horizontal scroll for leg list (Soviet NVU fields make rows wider than panel)
nvu_hscroll_offset           = 0
local HSCROLLBAR_HEIGHT      = 10
local HSCROLL_STEP           = 40

local TABLE_HEADER_HEIGHT    = 22
local TABLE_TOP_PADDING      = 6
local SUBTAB_BAR_HEIGHT      = 24
local SUBTAB_TOP_PADDING     = 6

-- Column widths, shared with editor_leg.lua (rows) and the header below. Sized from DIN
-- metrics: row values at ~13.6 px (20 px field, "large" scale) plus ~8 px padding, and
-- header labels at NVU_HEADER_FONT_SIZE; all nine fit the 430 px dock without h-scroll.
spacing                      = 0
nameWidth                    = 80 -- "NAMER-GEMKI"
sWidth                       = 40 -- "1234.5"
dtkWidth                     = 42 -- DDD°MM' at rest, DDD.mm while editing
fieldHeight                  = 20
labelWidth                   = 0

-- NVU variable field widths
ipuNachWidth                 = 36
sigmaWidth                   = 34
prefixSigmaWidth             = 36
suffixSigmaWidth             = 36
ozmpuVWidth                  = 47
ozmpuPWidth                  = 47

local NVU_HEADER_FONT_SIZE   = 14
NVU_LEG_X0                   = 2
-- Total width of all leg fields (header and rows start at NVU_LEG_X0)
local NVU_LEG_CONTENT_WIDTH  = NVU_LEG_X0 + nameWidth + sWidth + dtkWidth + labelWidth + ipuNachWidth +
    sigmaWidth + prefixSigmaWidth + suffixSigmaWidth + ozmpuVWidth + ozmpuPWidth + spacing * 9

-- Create properties for NVU navplan metadata
nvuProps                     = {
    Name = createProperty(""),
    ShortDesc = createProperty(""),
    LongDesc = createProperty(""),
    initLat = createProperty(""),
    initLon = createProperty(""),
    -- Soviet NVU total values (read-only)
    vilka = createProperty(""),
    total_sigma = createProperty(""),
    magvar_departure = createProperty(""),
    magvar_arrival = createProperty(""),
}

-- Track last sync state
local lastNavplanRef         = nil
local nvu_active_subtab      = "route"
local hScrollDragging        = false
local hScrollDragStartX      = 0
local hScrollDragStartOffset = 0
local vScrollDragging        = false
local vScrollDragStartY      = 0
local vScrollDragStartOffset = 0

local function isVisible()
    return activeTab == "map"
end

local ACTIONS_HEIGHT = 34
local SECTION_GAP = 6
local DETAILS_PADDING = 6
local LIST_BOTTOM_PADDING = 6

local function isRouteSubtabVisible()
    return isVisible() and nvu_active_subtab == "route"
end

local function isMetadataSubtabVisible()
    return isVisible() and nvu_active_subtab == "metadata"
end

local function isRsbnSubtabVisible()
    return isVisible() and nvu_active_subtab == "rsbn"
end

local function isAirdromeSubtabVisible()
    return isVisible() and nvu_active_subtab == "airdrome"
end

local function setNVUSubtab(subtab)
    nvu_active_subtab = subtab
    hScrollDragging = false
    vScrollDragging = false
end

local function subtabBarY()
    local pos = get(position)
    return pos[4] - SUBTAB_TOP_PADDING - SUBTAB_BAR_HEIGHT
end

local function routeActionsY()
    return DETAILS_PADDING
end

local function hScrollbarY()
    return routeActionsY() + ACTIONS_HEIGHT + LIST_BOTTOM_PADDING
end

local function listRowsBottomY()
    return hScrollbarY() + HSCROLLBAR_HEIGHT + 2
end

local function listHeaderY()
    return subtabBarY() - TABLE_TOP_PADDING - TABLE_HEADER_HEIGHT
end

local function drawNVUTabStrip(w, frameColor, subtleLine)
    local y = subtabBarY()
    -- Flat tabs on the panel surface, one line.primary rule under them (design 7.2).
    sasl.gl.drawRectangle(4, y - 3, w - 8, 1, frameColor)
end

-- Данные sub-tab geometry, filled once the panel size is known (see META_* below the draw
-- code); shared by drawNVUMetadataLayout and the component positions.
local META = {}

local function drawNVUMetadataLayout(w, frameColor, subtleLine, labelColor)
    local x, contentW = META.x, META.w
    local muted = getColor("textPalette.muted")
    local primary = getColor("textPalette.primary")

    -- Open sections (design 6.3): CAPS title + rule, content on the panel surface.
    for _, sec in ipairs(META.sections) do
        gui_efbSectionHeader(x, sec.bottom, contentW, META.section_h, sec.title(), nil, META.section_h)
    end

    -- Row labels, vertically centred on their fields.
    for _, row in ipairs(META.rows) do
        sasl.gl.drawText(avia_font, x, row.y + META.row_h / 2 - META.label_size / 3, row.label(),
            META.label_size, false, false, TEXT_ALIGN_LEFT, labelColor)
    end

    -- Totals as metric blocks (design 12): muted caption over a large value.
    for _, m in ipairs(META.metrics) do
        sasl.gl.drawText(avia_font, m.x, META.metric_caption_y, t(m.key), META.label_size, false, false,
            TEXT_ALIGN_LEFT, muted)
        local value = get(m.prop)
        if value == nil or value == "" then value = "—" end
        sasl.gl.drawText(avia_font, m.x, META.metric_value_y, value, META.metric_size, false, false,
            TEXT_ALIGN_LEFT, primary)
    end

    -- Action row separated from the form by a hairline, like the Маршрут sub-tab.
    sasl.gl.drawRectangle(x, META.action_rule_y, contentW, 1, subtleLine)
end

--------------------------------------------------------------------------------
-- РСБН sub-tab: correction beacon per leg, laid out like Table 1 of the Методика
-- (маяк, № канала, ИЗПУ, Zрм, Sрм, "на ППМ" A и Sрп). Choices live on the legs as
-- leg.RSBN and are saved with the plan; vn_correction prefers them in flight.
--------------------------------------------------------------------------------

local rsbn_planner = request("main_panel/nvu/rsbn_planner.lua")
local rsbn_gis = request("gis/init.lua")
local rsbn_names = request("main_panel/nvu/rsbn_names_ru.lua")

local RSBN_ROW_H = NVU_LEG_HEIGHT
local RSBN_FONT_SIZE = 13
local RSBN_DETAIL_H = 36
local RSBN_COLUMNS = {
    { key = "nvu.rsbn.col.leg",     w = 24, align = TEXT_ALIGN_RIGHT },
    { key = "nvu.rsbn.col.beacon",  w = 94, align = TEXT_ALIGN_LEFT },
    { key = "nvu.rsbn.col.channel", w = 30, align = TEXT_ALIGN_RIGHT },
    { key = "nvu.rsbn.col.uk",      w = 56, align = TEXT_ALIGN_RIGHT },
    { key = "nvu.rsbn.col.zm",      w = 48, align = TEXT_ALIGN_RIGHT },
    { key = "nvu.rsbn.col.sm",      w = 50, align = TEXT_ALIGN_RIGHT },
    { key = "nvu.rsbn.col.az",      w = 34, align = TEXT_ALIGN_RIGHT },
    { key = "nvu.rsbn.col.srp",     w = 48, align = TEXT_ALIGN_RIGHT },
}

local rsbn_scroll = 0
local rsbn_selected = nil
local rsbn_cand_cache = { leg = nil, ref = nil, list = nil }

local function rsbnRowsBottomY()
    return routeActionsY() + ACTIONS_HEIGHT + 4 + RSBN_DETAIL_H + 4
end

local function rsbnMaxRows()
    return math.max(1, math.floor((listHeaderY() - rsbnRowsBottomY()) / RSBN_ROW_H))
end

local function rsbnClampScroll()
    local maxScroll = math.max(0, #nvu_navplan.Legs - rsbnMaxRows())
    rsbn_scroll = math.max(0, math.min(maxScroll, rsbn_scroll))
end

local function rsbnBeaconName(name)
    local lang = type(getCurrentLanguage) == "function" and getCurrentLanguage() or "en"
    if (lang == "ru" or lang == "ua") and rsbn_names and rsbn_names.translate then
        return rsbn_names.translate(name)
    end
    return name or ""
end

local function utf8Truncate(s, max_chars)
    local out, n = {}, 0
    for ch in string.gmatch(s or "", "[%z\1-\127\194-\244][\128-\191]*") do
        n = n + 1
        if n > max_chars then
            out[#out] = "…"
            break
        end
        out[#out + 1] = ch
    end
    return table.concat(out)
end

local function rsbnHasGeometry()
    for _, leg in ipairs(nvu_navplan.Legs) do
        if rsbn_planner.has_geometry(leg) then
            return true
        end
    end
    return false
end

local function rsbnCandidates(index)
    local leg = nvu_navplan.Legs[index]
    if rsbn_cand_cache.leg ~= index or rsbn_cand_cache.ref ~= leg then
        rsbn_cand_cache.leg = index
        rsbn_cand_cache.ref = leg
        rsbn_cand_cache.list = leg and rsbn_planner.candidates(leg, rsbn_gis.getAllRSBN()) or {}
    end
    return rsbn_cand_cache.list
end

local function rsbnAutoSelect()
    if not rsbnHasGeometry() then
        setStatusLine(t("nvu.rsbn.msg.no_geometry"))
        return
    end
    -- Crew overrides stay pinned; everything else is re-planned.
    local pinned = {}
    for i, leg in ipairs(nvu_navplan.Legs) do
        if type(leg.RSBN) == "table" and leg.RSBN.manual and leg.RSBN.key then
            pinned[i] = leg.RSBN.key
        end
    end
    local plan = rsbn_planner.plan(nvu_navplan.Legs, rsbn_gis.getAllRSBN(), { pinned = pinned })
    local covered = 0
    for i, leg in ipairs(nvu_navplan.Legs) do
        local choice = plan[i] and plan[i].choice
        if choice then
            leg.RSBN = rsbn_planner.to_record(choice, pinned[i] ~= nil)
            covered = covered + 1
        else
            leg.RSBN = nil
        end
    end
    rsbn_cand_cache.leg = nil
    set(nvu_navplan_changed, 1)
    setStatusLine(t("nvu.rsbn.msg.selected", { count = covered, total = #nvu_navplan.Legs }))
end

-- Cycle the selected leg to the next ranked candidate and pin it.
local function rsbnNextBeacon()
    local leg = rsbn_selected and nvu_navplan.Legs[rsbn_selected]
    if not leg then
        setStatusLine(t("nvu.rsbn.hint"))
        return
    end
    if not rsbn_planner.has_geometry(leg) then
        setStatusLine(t("nvu.rsbn.msg.no_geometry"))
        return
    end
    local list = rsbnCandidates(rsbn_selected)
    if #list == 0 or (#list == 1 and leg.RSBN and leg.RSBN.key == list[1].key) then
        setStatusLine(t("nvu.rsbn.msg.no_candidates", { leg = rsbn_selected }))
        return
    end
    local current = 0
    for i, c in ipairs(list) do
        if leg.RSBN and c.key == leg.RSBN.key then
            current = i
            break
        end
    end
    leg.RSBN = rsbn_planner.to_record(list[current % #list + 1], true)
    set(nvu_navplan_changed, 1)
end

local function rsbnClear()
    for _, leg in ipairs(nvu_navplan.Legs) do
        leg.RSBN = nil
    end
    rsbn_cand_cache.leg = nil
    set(nvu_navplan_changed, 1)
    setStatusLine(t("nvu.rsbn.msg.cleared"))
end

local function fmtSigned(v)
    if v == nil then return "" end
    if math.abs(v) < 0.05 then return "0.0" end
    return string.format("%.1f", v)
end

local function drawRsbnLayout(w, subtleLine, labelColor)
    local tableX = 4
    local tableW = math.max(0, w - 28)
    local headerY = listHeaderY()
    local rowsBottom = rsbnRowsBottomY()
    local primary = getColor("textPalette.primary")
    local muted = getColor("textPalette.muted")
    local accent = getColor("state.accent") or primary
    local legs = nvu_navplan.Legs

    rsbnClampScroll()
    if rsbn_selected and not legs[rsbn_selected] then
        rsbn_selected = nil
    end

    gui_efbTableFrame(tableX, rowsBottom, tableW, headerY + TABLE_HEADER_HEIGHT, TABLE_HEADER_HEIGHT)

    local header_text_y = headerY + (TABLE_HEADER_HEIGHT - NVU_HEADER_FONT_SIZE) / 2 + 3
    local x = tableX + 2
    for i, col in ipairs(RSBN_COLUMNS) do
        local tx = col.align == TEXT_ALIGN_RIGHT and (x + col.w - 3) or (x + 3)
        sasl.gl.drawText(avia_font, tx, header_text_y, t(col.key), NVU_HEADER_FONT_SIZE, false, false,
            col.align, labelColor)
        x = x + col.w
        if i < #RSBN_COLUMNS then
            sasl.gl.drawLine(x, headerY + 4, x, headerY + TABLE_HEADER_HEIGHT - 4, subtleLine)
        end
    end

    local maxRows = rsbnMaxRows()
    if #legs == 0 or not rsbnHasGeometry() then
        local key = #legs == 0 and "nvu.rsbn.msg.no_legs" or "nvu.rsbn.msg.no_geometry"
        sasl.gl.drawText(avia_font, tableX + tableW / 2, headerY - 2 * RSBN_ROW_H, t(key), 12, false, false,
            TEXT_ALIGN_CENTER, muted)
    end

    sasl.gl.setClipArea(tableX, rowsBottom, tableW, headerY - rowsBottom)
    for r = 1, maxRows do
        local index = rsbn_scroll + r
        local leg = legs[index]
        if not leg then break end
        local rowY = headerY - r * RSBN_ROW_H
        if index == rsbn_selected then
            sasl.gl.drawRectangle(tableX + 1, rowY + 1, tableW - 2, RSBN_ROW_H - 1,
                { accent[1], accent[2], accent[3], 0.22 })
        end
        gui_efbTableRowDivider(tableX + 1, rowY, tableW - 2)

        local rec = type(leg.RSBN) == "table" and leg.RSBN or nil
        local cells
        if rec then
            cells = {
                tostring(index),
                utf8Truncate(rsbnBeaconName(rec.name), 13),
                string.format("%02d", tonumber(rec.channel) or 0),
                string.format("%.1f", rec.uk or 0),
                fmtSigned(rec.zm),
                fmtSigned(rec.sm),
                string.format("%.0f", rec.a_ppm or 0),
                string.format("%.1f", rec.s_rp or 0),
            }
        else
            cells = { tostring(index), "—" }
        end
        local textY = rowY + (RSBN_ROW_H - RSBN_FONT_SIZE) / 2 + 2
        local cx = tableX + 2
        for i, col in ipairs(RSBN_COLUMNS) do
            local text = cells[i]
            if text then
                local color = primary
                if i == 1 then
                    color = muted
                elseif i == 2 and rec and rec.manual then
                    color = accent
                end
                local tx = col.align == TEXT_ALIGN_RIGHT and (cx + col.w - 3) or (cx + 3)
                sasl.gl.drawText(avia_font, tx, textY, text, RSBN_FONT_SIZE, false, false, col.align, color)
            end
            cx = cx + col.w
        end
    end
    sasl.gl.resetClipArea()

    -- Vertical scrollbar, same look as the route table.
    if #legs > maxRows then
        local trackH = maxRows * RSBN_ROW_H
        local sbY = headerY - trackH
        sasl.gl.drawRectangle(w - 20, sbY, 12, trackH, getColor("line.subtle"))
        local thumbH = math.max(20, trackH * maxRows / #legs)
        local range = #legs - maxRows
        local thumbY = sbY + trackH - thumbH - (rsbn_scroll / range) * (trackH - thumbH)
        sasl.gl.drawRectangle(w - 19, thumbY, 10, thumbH, getColor("line.primary"))
    end

    -- Detail strip for the selected leg: leg name, fix point, reception, alternatives.
    local detailY = routeActionsY() + ACTIONS_HEIGHT + 4
    local leg = rsbn_selected and legs[rsbn_selected]
    local line1, line2 = t("nvu.rsbn.hint"), ""
    if leg then
        local rec = type(leg.RSBN) == "table" and leg.RSBN or nil
        line1 = string.format("%d · %s", rsbn_selected, tostring(leg.NAME or ""))
        if rec then
            line1 = line1 .. string.format(" · %s %02d", rsbnBeaconName(rec.name), tonumber(rec.channel) or 0)
            if rec.manual then
                line1 = line1 .. " (" .. t("nvu.rsbn.detail.manual") .. ")"
            end
        end
        if rsbn_planner.has_geometry(leg) then
            local n = #rsbnCandidates(rsbn_selected)
            if rec and rec.fix_s and rec.coverage then
                line2 = t("nvu.rsbn.detail", {
                    fix = fmtSigned(rec.fix_s),
                    cov = string.format("%.0f", rec.coverage * 100),
                    n = n,
                })
            else
                line2 = n > 0 and t("nvu.rsbn.detail.unset", { n = n }) or t("nvu.rsbn.no_beacon")
            end
        else
            line2 = t("nvu.rsbn.msg.no_geometry")
        end
    end
    sasl.gl.drawText(avia_font, tableX + 2, detailY + RSBN_DETAIL_H - 14, utf8Truncate(line1, 60), 12,
        false, false, TEXT_ALIGN_LEFT, primary)
    sasl.gl.drawText(avia_font, tableX + 2, detailY + 4, utf8Truncate(line2, 64), 12,
        false, false, TEXT_ALIGN_LEFT, muted)

    sasl.gl.drawRectangle(tableX, routeActionsY() + ACTIONS_HEIGHT + 3, w - 8, 1, subtleLine)
end

local function rsbnMouseDown(x, y, button)
    if button ~= MB_LEFT then return false end
    local headerY = listHeaderY()
    local rowsBottom = rsbnRowsBottomY()
    if x >= 4 and x <= get(position)[3] - 24 and y >= rowsBottom and y < headerY then
        local r = math.floor((headerY - y) / RSBN_ROW_H) + 1
        local index = rsbn_scroll + r
        if r >= 1 and r <= rsbnMaxRows() and nvu_navplan.Legs[index] then
            rsbn_selected = index
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- Аэродр. sub-tab: NVU settings for the PA-3 Airdrome mode (РЛЭ 4.3.13.2 (4)-(5)).
-- Z/S of each route ППМ near the arrival runway, counted from the runway centre along
-- the landing course, with МКпос and the ЛУР for the forced changeover.
--------------------------------------------------------------------------------

local airdrome_planner = request("main_panel/nvu/airdrome_planner.lua")

local AD_ROW_H = NVU_LEG_HEIGHT
local AD_FONT_SIZE = 13
local AD_DETAIL_H = 54
local AD_COLUMNS = {
    { key = "nvu.ad.col.leg",  w = 24,  align = TEXT_ALIGN_RIGHT },
    { key = "nvu.ad.col.ppm",  w = 108, align = TEXT_ALIGN_LEFT },
    { key = "nvu.ad.col.dist", w = 48,  align = TEXT_ALIGN_RIGHT },
    { key = "nvu.ad.col.z",    w = 56,  align = TEXT_ALIGN_RIGHT },
    { key = "nvu.ad.col.s",    w = 60,  align = TEXT_ALIGN_RIGHT },
    { key = "nvu.ad.col.turn", w = 44,  align = TEXT_ALIGN_RIGHT },
    { key = "nvu.ad.col.lur",  w = 44,  align = TEXT_ALIGN_RIGHT },
}

local ad_scroll = 0
local ad_selected = nil       -- index into the plan's points; nil follows the entry ППМ
local ad_runway_override = nil -- runway picked with the ВПП button, keyed by airport
local ad_cache = { key = nil, time = -100, state = nil }

local function adLang()
    return type(getCurrentLanguage) == "function" and getCurrentLanguage() or "en"
end

-- "RW14R" -> "14R" (en) / "14П" (ru)
local function adRunwayLabel(id)
    local label = tostring(id or ""):gsub("^RW", "")
    local lang = adLang()
    if lang == "ru" or lang == "ua" then
        label = label:gsub("L$", "Л"):gsub("R$", "П"):gsub("C$", "Ц")
    end
    return label
end

local function adCoord(value, width)
    local a = math.abs(value)
    local deg = math.floor(a)
    local min = (a - deg) * 60
    if min >= 59.95 then
        deg, min = deg + 1, 0
    end
    return string.format("%s%0" .. width .. "d°%04.1f'", value < 0 and "-" or "", deg, min)
end

local function adSigned(v)
    if math.abs(v) < 0.05 then return "0.0" end
    return string.format("%+.1f", v)
end

local function adPpmName(leg)
    local name = tostring(leg and leg.NAME or "")
    return name:match("%-([^%-]+)$") or name
end

-- Arrival airport and landing runway: the selected approach first, then the FPLN arrival
-- runway, then the crew's pick with the ВПП button.
local function adResolveRunway()
    local fpln = (rawget(_G, "NVU_SHARED") and NVU_SHARED.normal_fpln) or rawget(_G, "normal_fpln")
    local ctx = fpln and fpln.procedureContext or {}
    local approach = fpln and fpln.procedures and fpln.procedures.approach
    local cifp = rsbn_gis.cifp_database
    local icao = approach and (approach.airportIcao or (approach.airport and approach.airport.icao)) or
        ctx.arrAirport
    icao = string.upper(tostring(icao or ""))
    if icao == "" then
        return nil, "nvu.ad.msg.no_airport"
    end
    local airport = approach and approach.airport
    if not (airport and airport.runways) then
        airport = cifp.loadAirport(icao)
    end
    if not (airport and airport.runways) then
        return nil, "nvu.ad.msg.no_cifp", icao
    end

    local id = ""
    if ad_runway_override and ad_runway_override.icao == icao then
        id = ad_runway_override.id
    end
    if id == "" and approach then
        id = cifp.normalizeRunway(approach.runway)
        if id == "" then
            for rw in pairs(approach.procedure and approach.procedure.runways or {}) do
                id = cifp.normalizeRunway(rw)
                break
            end
        end
    end
    if id == "" then
        id = cifp.normalizeRunway(ctx.arrRunway)
    end
    if id == "" or not airport.runways[id] then
        return nil, "nvu.ad.msg.no_runway", icao, airport
    end
    local thr = airport.runways[id]
    local far = airport.runways[airdrome_planner.reciprocal(id) or ""]
    if not (thr.latitude and far and far.latitude) then
        return nil, "nvu.ad.msg.no_runway", icao, airport
    end
    return {
        icao = icao,
        id = id,
        airport = airport,
        thrLat = thr.latitude,
        thrLon = thr.longitude,
        farLat = far.latitude,
        farLon = far.longitude,
        magvar = sasl.getMagneticVariation(thr.latitude, thr.longitude) or 0,
    }
end

-- Recomputed when the plan or runway changes, and every 2 s for edits made in place.
local function adState()
    local fpln = (rawget(_G, "NVU_SHARED") and NVU_SHARED.normal_fpln) or rawget(_G, "normal_fpln")
    local approach = fpln and fpln.procedures and fpln.procedures.approach
    local key = table.concat({
        tostring(nvu_navplan.Legs), #nvu_navplan.Legs, tostring(approach),
        tostring(fpln and fpln.procedureContext and fpln.procedureContext.arrRunway),
        tostring(ad_runway_override and ad_runway_override.id),
    }, "|")
    local now = os.clock()
    if ad_cache.key == key and now - ad_cache.time < 2 then
        return ad_cache.state
    end
    local rwy, err, icao, airport = adResolveRunway()
    local state = { runway = rwy, err = err, icao = icao, airport = airport }
    if rwy then
        state.airport = rwy.airport
        state.plan = airdrome_planner.plan(nvu_navplan.Legs, rwy)
        if not state.plan then
            state.err = "nvu.ad.msg.no_runway"
        end
    end
    ad_cache.key, ad_cache.time, ad_cache.state = key, now, state
    return state
end

local function adRowsBottomY()
    return routeActionsY() + ACTIONS_HEIGHT + 4 + AD_DETAIL_H + 4
end

local function adMaxRows()
    return math.max(1, math.floor((listHeaderY() - adRowsBottomY()) / AD_ROW_H))
end

local function adClampScroll(count)
    ad_scroll = math.max(0, math.min(math.max(0, count - adMaxRows()), ad_scroll))
end

-- Cycle the landing runway through the airport's CIFP runways.
local function adNextRunway()
    local state = adState()
    local airport = state and state.airport
    local order = airport and airport.runway_order or {}
    if #order == 0 then
        setStatusLine(t(state and state.err or "nvu.ad.msg.no_airport"))
        return
    end
    local current = state.runway and state.runway.id
    local index = 0
    for i, id in ipairs(order) do
        if id == current then
            index = i
            break
        end
    end
    local icao = state.runway and state.runway.icao or state.icao
    ad_runway_override = { icao = icao, id = order[index % #order + 1] }
    ad_selected = nil
    ad_cache.key = nil
    setStatusLine(t("nvu.ad.msg.runway", { icao = icao, rwy = adRunwayLabel(ad_runway_override.id) }))
end

-- Back to the FPLN runway and the suggested entry ППМ.
local function adReset()
    ad_runway_override = nil
    ad_selected = nil
    ad_cache.key = nil
end

local function drawAirdromeLayout(w, subtleLine, labelColor)
    local tableX = 4
    local tableW = math.max(0, w - 28)
    local headerY = listHeaderY()
    local rowsBottom = adRowsBottomY()
    local primary = getColor("textPalette.primary")
    local muted = getColor("textPalette.muted")
    local accent = getColor("state.accent") or primary
    local state = adState()
    local plan = state and state.plan
    local points = plan and plan.points or {}

    adClampScroll(#points)
    if ad_selected and not points[ad_selected] then
        ad_selected = nil
    end
    local selected = ad_selected or (plan and plan.entry)

    gui_efbTableFrame(tableX, rowsBottom, tableW, headerY + TABLE_HEADER_HEIGHT, TABLE_HEADER_HEIGHT)

    local header_text_y = headerY + (TABLE_HEADER_HEIGHT - NVU_HEADER_FONT_SIZE) / 2 + 3
    local x = tableX + 2
    for i, col in ipairs(AD_COLUMNS) do
        local tx = col.align == TEXT_ALIGN_RIGHT and (x + col.w - 3) or (x + 3)
        sasl.gl.drawText(avia_font, tx, header_text_y, t(col.key), NVU_HEADER_FONT_SIZE, false, false,
            col.align, labelColor)
        x = x + col.w
        if i < #AD_COLUMNS then
            sasl.gl.drawLine(x, headerY + 4, x, headerY + TABLE_HEADER_HEIGHT - 4, subtleLine)
        end
    end

    local message
    if #nvu_navplan.Legs == 0 then
        message = "nvu.rsbn.msg.no_legs"
    elseif not rsbnHasGeometry() then
        message = "nvu.rsbn.msg.no_geometry"
    elseif state.err then
        message = state.err
    elseif #points == 0 then
        message = "nvu.ad.msg.no_points"
    end
    if message then
        sasl.gl.drawText(avia_font, tableX + tableW / 2, headerY - 2 * AD_ROW_H,
            t(message, { icao = state.icao or "" }), 12, false, false, TEXT_ALIGN_CENTER, muted)
    end

    local maxRows = adMaxRows()
    sasl.gl.setClipArea(tableX, rowsBottom, tableW, headerY - rowsBottom)
    for r = 1, maxRows do
        local index = ad_scroll + r
        local p = points[index]
        if not p then break end
        local rowY = headerY - r * AD_ROW_H
        if index == selected then
            sasl.gl.drawRectangle(tableX + 1, rowY + 1, tableW - 2, AD_ROW_H - 1,
                { accent[1], accent[2], accent[3], 0.22 })
        end
        gui_efbTableRowDivider(tableX + 1, rowY, tableW - 2)
        local name = utf8Truncate(adPpmName(nvu_navplan.Legs[p.leg]), 12)
        local cells = {
            tostring(p.leg),
            name,
            string.format("%.1f", p.dist_km),
            adSigned(p.z),
            adSigned(p.s),
            string.format("%.0f°", math.abs(p.turn)),
            string.format("%.1f", p.lur_km),
        }
        local textY = rowY + (AD_ROW_H - AD_FONT_SIZE) / 2 + 2
        local cx = tableX + 2
        for i, col in ipairs(AD_COLUMNS) do
            local color = primary
            if i == 1 then
                color = muted
            elseif i == 2 and index == plan.entry then
                color = accent
            end
            local tx = col.align == TEXT_ALIGN_RIGHT and (cx + col.w - 3) or (cx + 3)
            sasl.gl.drawText(avia_font, tx, textY, cells[i], AD_FONT_SIZE, false, false, col.align, color)
            cx = cx + col.w
        end
    end
    sasl.gl.resetClipArea()

    if #points > maxRows then
        local trackH = maxRows * AD_ROW_H
        local sbY = headerY - trackH
        sasl.gl.drawRectangle(w - 20, sbY, 12, trackH, getColor("line.subtle"))
        local thumbH = math.max(20, trackH * maxRows / #points)
        local range = #points - maxRows
        local thumbY = sbY + trackH - thumbH - (ad_scroll / range) * (trackH - thumbH)
        sasl.gl.drawRectangle(w - 19, thumbY, 10, thumbH, getColor("line.primary"))
    end

    -- Detail strip: runway frame, settings for the selected ППМ, the short-leg method.
    local detailY = routeActionsY() + ACTIONS_HEIGHT + 4
    local rwy = state and state.runway
    local lines = { t("nvu.ad.hint"), "", "" }
    if rwy and plan then
        local f = plan.frame
        lines[1] = t("nvu.ad.detail.runway", {
            icao = rwy.icao,
            rwy = adRunwayLabel(rwy.id),
            mk = airdrome_planner.format_course(f.mk_pos),
            lat = adCoord(f.lat, 2),
            lon = adCoord(f.lon, 3),
        })
        local p = selected and points[selected]
        if p then
            lines[2] = t("nvu.ad.detail.point", {
                ppm = adPpmName(nvu_navplan.Legs[p.leg]),
                mk = airdrome_planner.format_course(f.mk_pos),
                z = adSigned(p.z),
                s = adSigned(p.s),
                lur = string.format("%.1f", p.lur_km),
            })
        end
        lines[3] = t("nvu.ad.detail.short", {
            mk = airdrome_planner.format_course(f.mk_pos),
            km = string.format("%d-%d", airdrome_planner.SWITCH_KM[1], airdrome_planner.SWITCH_KM[2]),
            pa3 = string.format("%d-%d", airdrome_planner.PA3_KM[1], airdrome_planner.PA3_KM[2]),
        })
    end
    for i, line in ipairs(lines) do
        sasl.gl.drawText(avia_font, tableX + 2, detailY + AD_DETAIL_H - 14 - (i - 1) * 17, utf8Truncate(line, 66),
            12, false, false, TEXT_ALIGN_LEFT, i == 1 and primary or muted)
    end

    sasl.gl.drawRectangle(tableX, routeActionsY() + ACTIONS_HEIGHT + 3, w - 8, 1, subtleLine)
end

local function airdromeMouseDown(x, y, button)
    if button ~= MB_LEFT then return false end
    local headerY = listHeaderY()
    local rowsBottom = adRowsBottomY()
    local state = ad_cache.state
    local points = state and state.plan and state.plan.points or {}
    if x >= 4 and x <= get(position)[3] - 24 and y >= rowsBottom and y < headerY then
        local r = math.floor((headerY - y) / AD_ROW_H) + 1
        local index = ad_scroll + r
        if r >= 1 and r <= adMaxRows() and points[index] then
            ad_selected = index
            return true
        end
    end
    return false
end

local function getMaxVisibleLegs()
    local pos = get(position)
    local listHeight = listHeaderY() - listRowsBottomY()
    return math.max(3, math.floor(listHeight / NVU_LEG_HEIGHT))
end

-- Horizontal scroll helpers
local function needsHorizontalScroll()
    local pos = get(position)
    return NVU_LEG_CONTENT_WIDTH > (pos[3] - 30) -- Match the row scrollport
end

local function getMaxHScrollOffset()
    local pos = get(position)
    local viewportWidth = pos[3] - 30 -- Match the row scrollport
    return math.max(0, NVU_LEG_CONTENT_WIDTH - viewportWidth)
end

local function clampHScrollOffset()
    local maxOffset = getMaxHScrollOffset()
    if nvu_hscroll_offset < 0 then
        nvu_hscroll_offset = 0
    elseif nvu_hscroll_offset > maxOffset then
        nvu_hscroll_offset = maxOffset
    end
end

local function redrawMap()
    local cmd = sasl.findCommand("tu154b2/custom/nvu/pa3/redraw")
    if cmd then
        sasl.commandOnce(cmd)
    end
end

-- Sync properties from nvu_navplan
local function formatTotal(value)
    if value == nil then
        return ""
    end
    return string.format("%.2f°", value)
end

local function syncTotalsFromNavplan()
    -- Soviet NVU total values (read-only)
    set(nvuProps.vilka, formatTotal(nvu_navplan.vilka))
    set(nvuProps.total_sigma, formatTotal(nvu_navplan.total_sigma))
    set(nvuProps.magvar_departure, formatTotal(nvu_navplan.magvar_departure))
    set(nvuProps.magvar_arrival, formatTotal(nvu_navplan.magvar_arrival))
end

local function syncFromNavplan()
    set(nvuProps.Name, nvu_navplan.Name or "")
    set(nvuProps.ShortDesc, nvu_navplan.ShortDesc or "")
    set(nvuProps.LongDesc, nvu_navplan.LongDesc or "")
    if nvu_navplan.init_pos and type(nvu_navplan.init_pos) == "table" then
        if nvu_navplan.init_pos[1] then
            set(nvuProps.initLat, string.format("%.4f", nvu_navplan.init_pos[1]))
        else
            set(nvuProps.initLat, "")
        end
        if nvu_navplan.init_pos[2] then
            set(nvuProps.initLon, string.format("%.4f", nvu_navplan.init_pos[2]))
        else
            set(nvuProps.initLon, "")
        end
    else
        set(nvuProps.initLat, "")
        set(nvuProps.initLon, "")
    end
    syncTotalsFromNavplan()
end

local function ensureInitPosFromLoadedPlan()
    if nvu_navplan.init_pos and type(nvu_navplan.init_pos) == "table" and
        tonumber(nvu_navplan.init_pos[1]) ~= nil and tonumber(nvu_navplan.init_pos[2]) ~= nil then
        return false
    end

    local first_leg = nvu_navplan.Legs and nvu_navplan.Legs[1] or nil
    if first_leg and tonumber(first_leg.startLat) ~= nil and tonumber(first_leg.startLon) ~= nil then
        nvu_navplan.init_pos = { tonumber(first_leg.startLat), tonumber(first_leg.startLon) }
        set(nvu_navplan_changed, 1)
        sasl.logDebug(string.format("NVU: init_pos inferred from first loaded leg %.6f, %.6f",
            nvu_navplan.init_pos[1], nvu_navplan.init_pos[2]))
        return true
    end

    local first_wp = normal_fpln and normal_fpln.waypoints and normal_fpln.waypoints[1] or nil
    if first_wp and tonumber(first_wp.lat) ~= nil and tonumber(first_wp.lon) ~= nil then
        nvu_navplan.init_pos = { tonumber(first_wp.lat), tonumber(first_wp.lon) }
        set(nvu_navplan_changed, 1)
        sasl.logDebug(string.format("NVU: init_pos inferred from first FPLN waypoint %.6f, %.6f",
            nvu_navplan.init_pos[1], nvu_navplan.init_pos[2]))
        return true
    end

    return false
end

-- Apply property changes to nvu_navplan
local function applyName()
    nvu_navplan.Name = get(nvuProps.Name)
    set(nvu_navplan_changed, 1)
end

local function applyShortDesc()
    nvu_navplan.ShortDesc = get(nvuProps.ShortDesc)
    set(nvu_navplan_changed, 1)
end

local function applyLongDesc()
    nvu_navplan.LongDesc = get(nvuProps.LongDesc)
    set(nvu_navplan_changed, 1)
end

local function applyInitLat()
    local num = tonumber(get(nvuProps.initLat))
    if num and num >= -90 and num <= 90 then
        if not nvu_navplan.init_pos or type(nvu_navplan.init_pos) ~= "table" then
            nvu_navplan.init_pos = { nil, nil }
        end
        nvu_navplan.init_pos[1] = num
        set(nvu_navplan_changed, 1)
        redrawMap()
    end
end

local function applyInitLon()
    local num = tonumber(get(nvuProps.initLon))
    if num and num >= -180 and num <= 180 then
        if not nvu_navplan.init_pos or type(nvu_navplan.init_pos) ~= "table" then
            nvu_navplan.init_pos = { nil, nil }
        end
        nvu_navplan.init_pos[2] = num
        set(nvu_navplan_changed, 1)
        redrawMap()
    end
end

-- Use current aircraft position as initial position
local function useAircraftPosition()
    local lat = get(globalPropertyf("sim/flightmodel/position/latitude"))
    local lon = get(globalPropertyf("sim/flightmodel/position/longitude"))
    nvu_navplan.init_pos = { lat, lon }
    set(nvu_navplan_changed, 1)
    syncFromNavplan()
    redrawMap()
    setStatusLine(string.format("Init pos set to %.4f, %.4f", lat, lon))
end

-- Get default NVU plans path
local function getDefaultNVUPath()
    return sasl.getAircraftPath() .. "/pa3/gen_plans"
end

-- Open file browser for NVU plan JSON files
local function browseNVU()
    openFileBrowser({
        extension = ".json",
        title = t("browser.title.nvu"),
        return_tab = "map",
        default_path = getDefaultNVUPath(),
        no_files_message = t("browser.msg.no_files", { extension = ".json" }),
        on_load = function(fullPath, selectedFilename, basePath)
            local nameWithoutExt = string.gsub(selectedFilename, "%.json$", "")
            filename = nameWithoutExt
            nvu_browse_path = basePath
            load_nvu_plan()
            syncFromNavplan()
        end
    })
end

local function getNVUSaveInitialFilename()
    local candidate = filename ~= "" and filename or (nvu_navplan.Name or "")
    candidate = string.gsub(candidate, "%.json$", "")
    candidate = string.match(candidate, "^%s*(.-)%s*$") or ""
    candidate = string.gsub(candidate, "[<>:\"/\\|%?%*]", "_")
    if candidate == "" then
        candidate = "fpln"
    end
    return candidate
end

local function browseNVUForSave()
    openFileBrowser({
        extension = ".json",
        title = t("browser.title.nvu_save"),
        return_tab = "map",
        default_path = nvu_browse_path ~= "" and nvu_browse_path or getDefaultNVUPath(),
        mode = "save",
        initial_filename = getNVUSaveInitialFilename(),
        no_files_message = t("browser.msg.no_files", { extension = ".json" }),
        on_save = function(fullPath, selectedFilename, basePath)
            local nameWithoutExt = string.gsub(selectedFilename, "%.json$", "")
            filename = nameWithoutExt
            nvu_browse_path = basePath
            saveFPLN()
        end
    })
end

function addLeg()
    table.insert(nvu_navplan.Legs, {
        NAME = "",
        S = 100,
        Z = 0,
        DTK = 0
    })
    local maxScroll = math.max(0, #nvu_navplan.Legs - getMaxVisibleLegs())
    nvu_scroll_offset = maxScroll
    redrawMap()
end

function removeLeg()
    table.remove(nvu_navplan.Legs)
    local maxScroll = math.max(0, #nvu_navplan.Legs - getMaxVisibleLegs())
    if nvu_scroll_offset > maxScroll then
        nvu_scroll_offset = maxScroll
    end
    redrawMap()
end

function saveFPLN()
    sasl.logDebug("Saving flight plan to file")
    local j = json.encode(nvu_navplan)
    local path = nvu_browse_path ~= "" and nvu_browse_path or getDefaultNVUPath()
    local fname = filename ~= "" and filename .. ".json" or "fpln.json"
    local fullpath = path .. "/" .. fname
    local f = io.open(fullpath, "w")
    if f then
        f:write(j)
        f:close()
        setStatusLine(t("nvu.msg.saved", { filename = fname }))
    else
        sasl.logWarning("saveFPLN: Cannot open file for writing: " .. fullpath)
        setStatusLine(t("nvu.msg.error_saving"))
    end
end

load_nvu_plan = function()
    sasl.logDebug("PA-3: Loading flight plan from file")
    local path = nvu_browse_path ~= "" and nvu_browse_path or getDefaultNVUPath()
    local fname = filename ~= "" and filename .. ".json" or "fpln.json"
    local fullpath = path .. "/" .. fname
    local f = io.open(fullpath, "r")
    if f then
        local loaded = json.decode(f:read("*all"))
        if type(loaded) == "table" then
            for k, v in pairs(nvu_navplan) do
                nvu_navplan[k] = nil
            end
            for k, v in pairs(loaded) do
                if type(v) == "table" and type(nvu_navplan[k]) == "table" then
                    for kk, vv in pairs(nvu_navplan[k]) do
                        nvu_navplan[k][kk] = nil
                    end
                    for kk, vv in pairs(v) do
                        nvu_navplan[k][kk] = vv
                    end
                else
                    nvu_navplan[k] = v
                end
            end
        end
        f:close()
        ensureInitPosFromLoadedPlan()
        set(nvu_navplan_changed, 1)
        syncFromNavplan()
        redrawMap()
        setStatusLine(t("nvu.msg.loaded", { filename = fname }))
    else
        sasl.logWarning("PA-3: loadFPLN: Cannot open file for reading: " .. fullpath)
        setStatusLine(t("nvu.msg.error_loading"))
    end
end

function update()
    -- Sync properties when nvu_navplan changes (detected by changed flag)
    if get(nvu_navplan_changed) == 1 then
        syncFromNavplan()
        set(nvu_navplan_changed, 0)
    elseif editorUiActive and isVisible() then
        -- Moving map may clear the change flag before this tab sees it,
        -- so keep read-only totals in sync while visible.
        local expectedVilka = formatTotal(nvu_navplan.vilka)
        local expectedSigma = formatTotal(nvu_navplan.total_sigma)
        local expectedMagDep = formatTotal(nvu_navplan.magvar_departure)
        local expectedMagArr = formatTotal(nvu_navplan.magvar_arrival)
        if get(nvuProps.vilka) ~= expectedVilka or
            get(nvuProps.total_sigma) ~= expectedSigma or
            get(nvuProps.magvar_departure) ~= expectedMagDep or
            get(nvuProps.magvar_arrival) ~= expectedMagArr then
            syncTotalsFromNavplan()
        end
    end

    if not editorUiActive then return end
    _G.nvu_leg_hscroll_offset = nvu_hscroll_offset
    updateAll(components)
end

function draw()
    if not isVisible() then return end

    local pos = get(position)
    local w = pos[3]
    local theme = type(getTheme) == "function" and getTheme() or nil
    local colors = theme and theme.colors or {}
    local frameColor = (colors.line and colors.line.primary) or { 0.20, 0.25, 0.30, 1 }
    local subtleLine = (colors.line and colors.line.subtle) or { 0.13, 0.16, 0.21, 1 }
    local labelColor = (colors.textPalette and colors.textPalette.secondary) or { 0.72, 0.76, 0.82, 1 }
    local tableX = 4
    local tableW = math.max(0, w - 28)
    local headerY = listHeaderY()
    local rowsBottom = listRowsBottomY()

    drawNVUTabStrip(w, frameColor, subtleLine)

    if isMetadataSubtabVisible() then
        drawNVUMetadataLayout(w, frameColor, subtleLine, labelColor)
        drawAll(components)
        return
    end

    if isRsbnSubtabVisible() then
        drawRsbnLayout(w, subtleLine, labelColor)
        drawAll(components)
        return
    end

    if isAirdromeSubtabVisible() then
        drawAirdromeLayout(w, subtleLine, labelColor)
        drawAll(components)
        return
    end

    local actionsY = routeActionsY()
    -- Action row: open on the panel, separated from the table by a hairline (design 6.3).
    sasl.gl.drawRectangle(tableX, actionsY + ACTIONS_HEIGHT + 3, w - 8, 1, subtleLine)

    gui_efbTableFrame(tableX, rowsBottom, tableW, headerY + TABLE_HEADER_HEIGHT, TABLE_HEADER_HEIGHT)
    local occupied = math.min(getMaxVisibleLegs(), #nvu_navplan.Legs - nvu_scroll_offset)
    for i = 1, occupied do
        local rowY = headerY - i * NVU_LEG_HEIGHT
        if rowY > rowsBottom then
            gui_efbTableRowDivider(tableX + 1, rowY, tableW - 2)
        end
    end

    do
        local baseX = 5 - nvu_hscroll_offset
        -- Same order and widths as the row fields in editor_leg.lua.
        local columns = {
            { key = "nvu.label.name",         w = nameWidth,        align = TEXT_ALIGN_LEFT },
            { key = "nvu.label.distance",     w = sWidth,           align = TEXT_ALIGN_RIGHT },
            { key = "nvu.label.dtk",          w = dtkWidth,         align = TEXT_ALIGN_RIGHT },
            { key = "nvu.label.ipu_nach",     w = ipuNachWidth,     align = TEXT_ALIGN_RIGHT },
            { key = "nvu.label.sigma",        w = sigmaWidth,       align = TEXT_ALIGN_RIGHT },
            { key = "nvu.label.prefix_sigma", w = prefixSigmaWidth, align = TEXT_ALIGN_RIGHT },
            { key = "nvu.label.suffix_sigma", w = suffixSigmaWidth, align = TEXT_ALIGN_RIGHT },
            { key = "nvu.label.ozmpu_v",      w = ozmpuVWidth,      align = TEXT_ALIGN_RIGHT },
            { key = "nvu.label.ozmpu_p",      w = ozmpuPWidth,      align = TEXT_ALIGN_RIGHT },
        }
        local headerCenterY = headerY + TABLE_HEADER_HEIGHT / 2 + 3
        sasl.gl.setClipArea(5, headerY, math.max(0, w - 30), TABLE_HEADER_HEIGHT)
        local x = baseX + NVU_LEG_X0
        for i, col in ipairs(columns) do
            -- Same 3 px inset as the cell values (gui_textfield), so labels sit over their data.
            local text_x = col.align == TEXT_ALIGN_RIGHT and (x + col.w - 3) or (x + 3)
            local title = t(col.key)
            local size = gui_fitTextSize(avia_font, title, NVU_HEADER_FONT_SIZE, col.w - 6)
            sasl.gl.drawText(avia_font, text_x, headerCenterY - size / 2, title, size, false, false,
                col.align, labelColor)
            x = x + col.w + spacing
            if i < #columns then
                -- Column dividers only in the header row; rows use hairlines.
                sasl.gl.drawLine(x, headerY + 4, x, headerY + TABLE_HEADER_HEIGHT - 4, subtleLine)
            end
        end
        sasl.gl.resetClipArea()
    end

    -- Scrollbar colors
    local thumbNormalColor = getColor("line.primary")
    local thumbDragColor = getColor("textPalette.muted")
    local trackColor = getColor("line.subtle")

    -- Vertical scrollbar if needed
    local totalLegs = #nvu_navplan.Legs
    local maxVisibleLegs = getMaxVisibleLegs()
    if totalLegs > maxVisibleLegs then
        local scrollbarX = w - 20
        local scrollbarY = rowsBottom
        local scrollbarHeight = maxVisibleLegs * NVU_LEG_HEIGHT

        sasl.gl.drawRectangle(scrollbarX, scrollbarY, 12, scrollbarHeight, trackColor)

        local thumbHeight = math.max(20, scrollbarHeight * maxVisibleLegs / totalLegs)
        local scrollRange = totalLegs - maxVisibleLegs
        local thumbPos = scrollbarY + scrollbarHeight - thumbHeight
        if scrollRange > 0 then
            thumbPos = thumbPos - (nvu_scroll_offset / scrollRange) * (scrollbarHeight - thumbHeight)
        end
        local vThumbColor = vScrollDragging and thumbDragColor or thumbNormalColor
        sasl.gl.drawRectangle(scrollbarX + 1, thumbPos, 10, thumbHeight, vThumbColor)

        -- Visible range, right-aligned in the strip under the table (the h-scrollbar's
        -- slot, which is only used when the columns don't fit the dock).
        if not needsHorizontalScroll() then
            sasl.gl.drawText(avia_font, tableX + tableW, hScrollbarY() + 1,
                string.format("%d-%d / %d", nvu_scroll_offset + 1,
                    math.min(nvu_scroll_offset + maxVisibleLegs, totalLegs), totalLegs),
                12, false, false, TEXT_ALIGN_RIGHT, labelColor)
        end
    end

    -- Horizontal scrollbar if content is wider than viewport
    if needsHorizontalScroll() then
        clampHScrollOffset()
        local hsbY = hScrollbarY()
        local hsbWidth = w - 30
        local viewportWidth = hsbWidth
        local maxHOffset = getMaxHScrollOffset()

        -- Track
        sasl.gl.drawRectangle(5, hsbY, hsbWidth, HSCROLLBAR_HEIGHT, trackColor)

        -- Thumb
        local thumbWidth = math.max(30, hsbWidth * viewportWidth / NVU_LEG_CONTENT_WIDTH)
        local thumbX = 5
        if maxHOffset > 0 then
            thumbX = 5 + (nvu_hscroll_offset / maxHOffset) * (hsbWidth - thumbWidth)
        end
        local hThumbColor = hScrollDragging and thumbDragColor or thumbNormalColor
        sasl.gl.drawRectangle(thumbX, hsbY + 1, thumbWidth, HSCROLLBAR_HEIGHT - 2, hThumbColor)
    end

    -- The route viewport draws and clips its registered interactive row children.
    drawAll(components)
end

function onMouseWheel(component, x, y, button, parentX, parentY, value)
    if isRsbnSubtabVisible() then
        rsbn_scroll = rsbn_scroll + (value > 0 and -1 or (value < 0 and 1 or 0))
        rsbnClampScroll()
        return true
    end
    if isAirdromeSubtabVisible() then
        ad_scroll = ad_scroll + (value > 0 and -1 or (value < 0 and 1 or 0))
        local state = ad_cache.state
        adClampScroll(state and state.plan and #state.plan.points or 0)
        return true
    end
    if not isRouteSubtabVisible() then return false end

    -- Check for shift key (button mask includes shift state)
    local shiftHeld = (button and (button % 2 == 1)) or false

    -- Shift+wheel = horizontal scroll, regular wheel = vertical scroll
    if shiftHeld and needsHorizontalScroll() then
        -- Horizontal scrolling
        if value > 0 then
            nvu_hscroll_offset = nvu_hscroll_offset - HSCROLL_STEP
        elseif value < 0 then
            nvu_hscroll_offset = nvu_hscroll_offset + HSCROLL_STEP
        end
        clampHScrollOffset()
    else
        -- Vertical scrolling
        local maxScroll = math.max(0, #nvu_navplan.Legs - getMaxVisibleLegs())
        if value > 0 then
            nvu_scroll_offset = math.max(0, nvu_scroll_offset - 1)
        elseif value < 0 then
            nvu_scroll_offset = math.min(maxScroll, nvu_scroll_offset + 1)
        end
    end

    return true
end

function onMouseDown(component, x, y, button)
    if isRsbnSubtabVisible() then
        return rsbnMouseDown(x, y, button)
    end
    if isAirdromeSubtabVisible() then
        return airdromeMouseDown(x, y, button)
    end
    if not isRouteSubtabVisible() then return false end
    if button ~= MB_LEFT then return false end

    local pos = get(position)
    local w = pos[3]

    -- Check if clicking on horizontal scrollbar
    if needsHorizontalScroll() then
        local hsbY = hScrollbarY()
        local hsbWidth = w - 30
        local viewportWidth = hsbWidth
        local maxHOffset = getMaxHScrollOffset()

        if y >= hsbY and y <= hsbY + HSCROLLBAR_HEIGHT and x >= 5 and x <= w - 25 then
            -- Calculate thumb position and size
            local thumbWidth = math.max(30, hsbWidth * viewportWidth / NVU_LEG_CONTENT_WIDTH)
            local thumbX = 5
            if maxHOffset > 0 then
                thumbX = 5 + (nvu_hscroll_offset / maxHOffset) * (hsbWidth - thumbWidth)
            end

            -- Check if clicking on thumb (start drag) or track (jump)
            if x >= thumbX and x <= thumbX + thumbWidth then
                -- Start dragging the thumb
                hScrollDragging = true
                hScrollDragStartX = x
                hScrollDragStartOffset = nvu_hscroll_offset
            else
                -- Click on track - jump to position
                local clickFraction = (x - 5) / hsbWidth
                nvu_hscroll_offset = math.floor(clickFraction * maxHOffset)
                clampHScrollOffset()
            end
            return true
        end
    end

    -- Check if clicking on vertical scrollbar
    local totalLegs = #nvu_navplan.Legs
    local maxVisibleLegs = getMaxVisibleLegs()
    if totalLegs > maxVisibleLegs then
        local scrollbarX = w - 20
        local scrollbarY = listRowsBottomY()
        local scrollbarHeight = maxVisibleLegs * NVU_LEG_HEIGHT

        if x >= scrollbarX and x <= scrollbarX + 12 and y >= scrollbarY and y <= scrollbarY + scrollbarHeight then
            -- Calculate thumb position and size
            local thumbHeight = math.max(20, scrollbarHeight * maxVisibleLegs / totalLegs)
            local scrollRange = totalLegs - maxVisibleLegs
            local thumbPos = scrollbarY + scrollbarHeight - thumbHeight
            if scrollRange > 0 then
                thumbPos = thumbPos - (nvu_scroll_offset / scrollRange) * (scrollbarHeight - thumbHeight)
            end

            -- Check if clicking on thumb (start drag) or track (jump)
            if y >= thumbPos and y <= thumbPos + thumbHeight then
                -- Start dragging the thumb
                vScrollDragging = true
                vScrollDragStartY = y
                vScrollDragStartOffset = nvu_scroll_offset
            else
                -- Click on track - jump to position
                local clickFraction = 1 - (y - scrollbarY) / scrollbarHeight
                nvu_scroll_offset = math.floor(clickFraction * scrollRange)
                nvu_scroll_offset = math.max(0, math.min(scrollRange, nvu_scroll_offset))
            end
            return true
        end
    end

    return false
end

function onMouseMove(component, x, y, button)
    if not isRouteSubtabVisible() then
        hScrollDragging = false
        vScrollDragging = false
        return false
    end

    local pos = get(position)
    local w = pos[3]

    -- Handle horizontal scrollbar dragging
    if hScrollDragging then
        local hsbWidth = w - 30
        local viewportWidth = hsbWidth
        local maxHOffset = getMaxHScrollOffset()
        local thumbWidth = math.max(30, hsbWidth * viewportWidth / NVU_LEG_CONTENT_WIDTH)
        local trackRange = hsbWidth - thumbWidth

        if trackRange > 0 and maxHOffset > 0 then
            local deltaX = x - hScrollDragStartX
            local deltaScroll = (deltaX / trackRange) * maxHOffset
            nvu_hscroll_offset = hScrollDragStartOffset + deltaScroll
            clampHScrollOffset()
        end
        return true
    end

    -- Handle vertical scrollbar dragging
    if vScrollDragging then
        local totalLegs = #nvu_navplan.Legs
        local maxVisibleLegs = getMaxVisibleLegs()
        local scrollbarHeight = maxVisibleLegs * NVU_LEG_HEIGHT
        local thumbHeight = math.max(20, scrollbarHeight * maxVisibleLegs / totalLegs)
        local scrollRange = totalLegs - maxVisibleLegs
        local trackRange = scrollbarHeight - thumbHeight

        if trackRange > 0 and scrollRange > 0 then
            local deltaY = vScrollDragStartY - y -- Inverted because Y increases upward
            local deltaScroll = (deltaY / trackRange) * scrollRange
            nvu_scroll_offset = math.floor(vScrollDragStartOffset + deltaScroll)
            nvu_scroll_offset = math.max(0, math.min(scrollRange, nvu_scroll_offset))
        end
        return true
    end

    return false
end

function onMouseUp(component, x, y, button)
    if button == MB_LEFT then
        if hScrollDragging or vScrollDragging then
            hScrollDragging = false
            vScrollDragging = false
            return true
        end
    end
    return false
end

local pos = get(position)
local width = pos[3]
local height = pos[4]
local CONTROL_GAP = 6
local ACTION_BUTTON_H = 22
local ACTION_COL_WIDTH = math.floor((width - DETAILS_PADDING * 2 - CONTROL_GAP) / 2)
local ACTION_ROW_1_Y = routeActionsY() + 6
local SUBTAB_BUTTON_Y = height - SUBTAB_TOP_PADDING - SUBTAB_BAR_HEIGHT
local SUBTAB_BUTTON_W = math.floor((width - DETAILS_PADDING * 2 - CONTROL_GAP * 3) / 4)
local SUBTAB_ROUTE_X = DETAILS_PADDING
local SUBTAB_METADATA_X = SUBTAB_ROUTE_X + SUBTAB_BUTTON_W + CONTROL_GAP
local SUBTAB_RSBN_X = SUBTAB_METADATA_X + SUBTAB_BUTTON_W + CONTROL_GAP
local SUBTAB_AIRDROME_X = SUBTAB_RSBN_X + SUBTAB_BUTTON_W + CONTROL_GAP
local ACTION_THIRD_W = math.floor((width - DETAILS_PADDING * 2 - CONTROL_GAP * 2) / 3)
-- Данные sub-tab: three open sections laid out top-down from the tab strip, with the file
-- actions pinned to the bottom. Coordinates are bottom-left; `cursor` walks downwards.
local META_ROW_H = 22
local META_ROW_GAP = 6
local META_SECTION_H = 26
local META_SECTION_GAP = 10
local META_LABEL_WIDTH = 112
local DATA_FIELD_WIDTH = width - DETAILS_PADDING * 2
local META_VALUE_X = DETAILS_PADDING + META_LABEL_WIDTH + CONTROL_GAP
local META_VALUE_WIDTH = DATA_FIELD_WIDTH - META_LABEL_WIDTH - CONTROL_GAP

META.x = DETAILS_PADDING
META.w = DATA_FIELD_WIDTH
META.row_h = META_ROW_H
META.section_h = META_SECTION_H
META.label_size = 12
META.metric_size = 18
META.sections = {}
META.rows = {}

local cursor = SUBTAB_BUTTON_Y - SECTION_GAP
local function metaSection(title_fn)
    cursor = cursor - META_SECTION_H
    META.sections[#META.sections + 1] = { bottom = cursor, title = title_fn }
    cursor = cursor - 4
end
local function metaRow(label_fn)
    cursor = cursor - META_ROW_H
    local y = cursor
    if label_fn then
        META.rows[#META.rows + 1] = { y = y, label = label_fn }
    end
    cursor = cursor - META_ROW_GAP
    return y
end

metaSection(function() return t("nvu.section.plan") end)
local META_FILE_Y = metaRow(function() return t("nvu.label.file") end)
local META_NAME_Y = metaRow(function() return t("nvu.label.fpln_name") end)
local META_SHORT_Y = metaRow(function() return t("nvu.label.short_desc") end)
local META_DESC_Y = metaRow(function() return t("nvu.label.desc") end)
cursor = cursor - META_SECTION_GAP
metaSection(function() return t("nvu.label.init_pos") end)
local META_INIT_Y = metaRow(nil)
cursor = cursor - META_SECTION_GAP
metaSection(function() return t("nvu.label.soviet_totals") end)
META.metric_caption_y = cursor - 13
META.metric_value_y = cursor - 36

local INIT_BUTTON_WIDTH = 128
local INIT_FIELD_WIDTH = math.floor((DATA_FIELD_WIDTH - INIT_BUTTON_WIDTH - CONTROL_GAP * 2) / 2)
local INIT_LAT_X = DETAILS_PADDING
local INIT_LON_X = INIT_LAT_X + INIT_FIELD_WIDTH + CONTROL_GAP
local INIT_BUTTON_X = INIT_LON_X + INIT_FIELD_WIDTH + CONTROL_GAP

local TOTALS_COL_WIDTH = math.floor((DATA_FIELD_WIDTH - CONTROL_GAP * 3) / 4)
META.metrics = {}
for i, m in ipairs({
    { key = "nvu.label.vilka",       prop = nvuProps.vilka },
    { key = "nvu.label.total_sigma", prop = nvuProps.total_sigma },
    { key = "nvu.label.magvar_dep",  prop = nvuProps.magvar_departure },
    { key = "nvu.label.magvar_arr",  prop = nvuProps.magvar_arrival },
}) do
    m.x = DETAILS_PADDING + (i - 1) * (TOTALS_COL_WIDTH + CONTROL_GAP)
    META.metrics[i] = m
end

local METADATA_ACTION_Y = DETAILS_PADDING
META.action_rule_y = METADATA_ACTION_Y + ACTION_BUTTON_H + 6

components = {
    gui_button {
        position = { SUBTAB_ROUTE_X, SUBTAB_BUTTON_Y, SUBTAB_BUTTON_W, SUBTAB_BAR_HEIGHT },
        text = function() return t("nvu.subtab.route") end,
        flat = true,
        selected = function() return nvu_active_subtab == "route" end,
        textColor = function() return gui_efbTabTextColor(nvu_active_subtab == "route") end,
        visible = isVisible,
        onMouseClick = function()
            setNVUSubtab("route")
        end,
    },
    gui_button {
        position = { SUBTAB_METADATA_X, SUBTAB_BUTTON_Y, SUBTAB_BUTTON_W, SUBTAB_BAR_HEIGHT },
        text = function() return t("nvu.subtab.metadata") end,
        flat = true,
        selected = function() return nvu_active_subtab == "metadata" end,
        textColor = function() return gui_efbTabTextColor(nvu_active_subtab == "metadata") end,
        visible = isVisible,
        onMouseClick = function()
            setNVUSubtab("metadata")
        end,
    },
    gui_button {
        position = { SUBTAB_RSBN_X, SUBTAB_BUTTON_Y, SUBTAB_BUTTON_W, SUBTAB_BAR_HEIGHT },
        text = function() return t("nvu.subtab.rsbn") end,
        flat = true,
        selected = function() return nvu_active_subtab == "rsbn" end,
        textColor = function() return gui_efbTabTextColor(nvu_active_subtab == "rsbn") end,
        visible = isVisible,
        onMouseClick = function()
            setNVUSubtab("rsbn")
        end,
    },
    gui_button {
        position = { SUBTAB_AIRDROME_X, SUBTAB_BUTTON_Y, SUBTAB_BUTTON_W, SUBTAB_BAR_HEIGHT },
        text = function() return t("nvu.subtab.airdrome") end,
        flat = true,
        selected = function() return nvu_active_subtab == "airdrome" end,
        textColor = function() return gui_efbTabTextColor(nvu_active_subtab == "airdrome") end,
        visible = isVisible,
        onMouseClick = function()
            setNVUSubtab("airdrome")
        end,
    },
    -- Аэродр. actions
    gui_button {
        position = { DETAILS_PADDING, ACTION_ROW_1_Y, ACTION_THIRD_W, ACTION_BUTTON_H },
        text = function() return t("nvu.ad.btn.runway") end,
        color = gui_efbButtonColor("primary"),
        visible = isAirdromeSubtabVisible,
        onMouseClick = adNextRunway,
    },
    gui_button {
        position = { DETAILS_PADDING + ACTION_THIRD_W + CONTROL_GAP, ACTION_ROW_1_Y, ACTION_THIRD_W, ACTION_BUTTON_H },
        text = function() return t("nvu.ad.btn.reset") end,
        visible = isAirdromeSubtabVisible,
        onMouseClick = adReset,
    },
    -- РСБН actions
    gui_button {
        position = { DETAILS_PADDING, ACTION_ROW_1_Y, ACTION_THIRD_W, ACTION_BUTTON_H },
        text = function() return t("nvu.rsbn.btn.auto") end,
        color = gui_efbButtonColor("primary"),
        visible = isRsbnSubtabVisible,
        onMouseClick = rsbnAutoSelect,
    },
    gui_button {
        position = { DETAILS_PADDING + ACTION_THIRD_W + CONTROL_GAP, ACTION_ROW_1_Y, ACTION_THIRD_W, ACTION_BUTTON_H },
        text = function() return t("nvu.rsbn.btn.next") end,
        visible = isRsbnSubtabVisible,
        onMouseClick = rsbnNextBeacon,
    },
    gui_button {
        position = { DETAILS_PADDING + (ACTION_THIRD_W + CONTROL_GAP) * 2, ACTION_ROW_1_Y, ACTION_THIRD_W, ACTION_BUTTON_H },
        text = function() return t("nvu.rsbn.btn.clear") end,
        color = gui_efbButtonColor("destructive"),
        visible = isRsbnSubtabVisible,
        onMouseClick = rsbnClear,
    },
    -- Grouped route actions
    gui_button {
        position = { DETAILS_PADDING, ACTION_ROW_1_Y, ACTION_COL_WIDTH, ACTION_BUTTON_H },
        text = function() return t("nvu.btn.add_leg") end,
        visible = isRouteSubtabVisible,
        onMouseClick = addLeg,
    },
    gui_button {
        position = { DETAILS_PADDING + ACTION_COL_WIDTH + CONTROL_GAP, ACTION_ROW_1_Y, ACTION_COL_WIDTH, ACTION_BUTTON_H },
        text = function() return t("nvu.btn.remove_leg") end,
        color = gui_efbButtonColor("destructive"),
        visible = isRouteSubtabVisible,
        onMouseClick = removeLeg,
    },
    gui_button {
        position = { DETAILS_PADDING, METADATA_ACTION_Y, ACTION_COL_WIDTH, ACTION_BUTTON_H },
        text = function() return t("nvu.btn.browse") end,
        visible = isMetadataSubtabVisible,
        onMouseClick = browseNVU,
    },
    gui_button {
        position = { DETAILS_PADDING + ACTION_COL_WIDTH + CONTROL_GAP, METADATA_ACTION_Y, ACTION_COL_WIDTH, ACTION_BUTTON_H },
        text = function() return t("nvu.btn.save") end,
        color = gui_efbButtonColor("primary"),
        visible = isMetadataSubtabVisible,
        onMouseClick = browseNVUForSave,
    },
    gui_label {
        -- gui_label baselines at h/2 - size/2; +2 matches the row labels (h/2 - size/3).
        position = { META_VALUE_X, META_FILE_Y + 2, META_VALUE_WIDTH, META_ROW_H },
        text = function()
            if filename ~= "" then
                local pathInfo = ""
                if nvu_browse_path ~= "" and nvu_browse_path ~= getDefaultNVUPath() then
                    local shortPath = string.match(nvu_browse_path, "[^/\\]+$") or nvu_browse_path
                    pathInfo = " [" .. shortPath .. "]"
                end
                return filename .. ".json" .. pathInfo
            else
                return t("nvu.msg.default_file")
            end
        end,
        size = 12,
        color = function() return getColor("textPalette.muted") end,
        visible = isMetadataSubtabVisible,
    },
    -- Metadata fields (bottom data section)
    gui_textfield {
        position = { META_VALUE_X, META_NAME_Y, META_VALUE_WIDTH, META_ROW_H },
        data = nvuProps.Name,
        onSetData = applyName,
        label = nil,
        inputType = "string",
        max_length = 32,
        visible = isMetadataSubtabVisible,
    },
    gui_textfield {
        position = { META_VALUE_X, META_SHORT_Y, META_VALUE_WIDTH, META_ROW_H },
        data = nvuProps.ShortDesc,
        onSetData = applyShortDesc,
        label = nil,
        inputType = "string",
        max_length = 32,
        visible = isMetadataSubtabVisible,
    },
    gui_textfield {
        position = { META_VALUE_X, META_DESC_Y, META_VALUE_WIDTH, META_ROW_H },
        data = nvuProps.LongDesc,
        onSetData = applyLongDesc,
        label = nil,
        inputType = "string",
        max_length = 32,
        visible = isMetadataSubtabVisible,
    },
    gui_textfield {
        position = { INIT_LAT_X, META_INIT_Y, INIT_FIELD_WIDTH, META_ROW_H },
        data = nvuProps.initLat,
        onSetData = applyInitLat,
        label = function() return t("nvu.label.init_lat") end,
        inputType = "string",
        max_length = 12,
        visible = isMetadataSubtabVisible,
    },
    gui_textfield {
        position = { INIT_LON_X, META_INIT_Y, INIT_FIELD_WIDTH, META_ROW_H },
        data = nvuProps.initLon,
        onSetData = applyInitLon,
        label = function() return t("nvu.label.init_lon") end,
        inputType = "string",
        max_length = 13,
        visible = isMetadataSubtabVisible,
    },
    gui_button {
        position = { INIT_BUTTON_X, META_INIT_Y, INIT_BUTTON_WIDTH, META_ROW_H },
        text = function() return t("nvu.btn.use_aircraft_pos") end,
        visible = isMetadataSubtabVisible,
        onMouseClick = useAircraftPosition,
    },
    -- Soviet NVU totals are drawn as metric blocks in drawNVUMetadataLayout.
}

-- Register rows in the SASL component tree so mouse and keyboard events reach the fields.
local LEG_START_Y = listHeaderY() - listRowsBottomY() - NVU_LEG_HEIGHT
local MAX_VISIBLE_NVU_PANEL_LEGS = getMaxVisibleLegs()
legComponents = {} -- Separate array for scrollable leg components
for i = 1, MAX_VISIBLE_NVU_PANEL_LEGS do
    local visibleIndex = i
    local yPos = LEG_START_Y - (i - 1) * NVU_LEG_HEIGHT
    table.insert(legComponents, editor_leg {
        position = { 0, yPos, NVU_LEG_CONTENT_WIDTH, NVU_LEG_HEIGHT },
        legData = function()
            local actualIndex = visibleIndex + nvu_scroll_offset
            return nvu_navplan.Legs[actualIndex]
        end,
        visible = function()
            local actualIndex = visibleIndex + nvu_scroll_offset
            return isRouteSubtabVisible() and nvu_navplan.Legs[actualIndex] ~= nil
        end,
    })
end
table.insert(components, gui_scrollport {
    position = { 5, listRowsBottomY(), math.max(0, width - 30), listHeaderY() - listRowsBottomY() },
    contentHeight = listHeaderY() - listRowsBottomY(),
    visible = isRouteSubtabVisible,
    components = legComponents,
})
