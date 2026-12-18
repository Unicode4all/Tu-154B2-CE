-- Integration check for real CIFP selections; accepts render.lua's plan/output/options.
local dir = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*[/\\])") or ""
RENDER_NO_EXIT = true
dofile(dir .. "render.lua")
local checked = 0
for _, kind in ipairs({ "departure", "arrival" }) do
    local chart = airportChartCache[kind]
    local model = chart and chart.chartModel
    if model then
        local labels = {}
        for _, label in ipairs(model.plan.labels) do
            if label.fix then labels[label.fix] = label end
        end
        for _, label in ipairs(model.plan.fixNotes) do labels[label.fix] = label end
        for _, fix in ipairs(model.plan.fixes) do
            if fix.selected or fix.onStar or fix.onMissed then
                local represented = labels[fix]
                if not fix.constraints and not fix.speed then
                    for _, label in ipairs(model.plan.labels) do
                        for _, nav in ipairs(label.nav and label.nav.members or {}) do
                            if nav.ident == fix.ident and (nav.x - fix.x)^2 + (nav.y - fix.y)^2 < 30^2 then
                                represented = true
                            end
                        end
                    end
                end
                assert(represented, "flown fix label lost: " .. fix.ident)
                checked = checked + 1
            end
            if fix.selected and fix.speed then
                assert(labels[fix], "selected speed restriction lost: " .. fix.ident)
                checked = checked + 1
            end
            if fix.roles.MAPt then assert(not fix.roles.IAF, "MAPt merged with initial visit: " .. fix.ident) end
            if fix.roles.FAF and labels[fix] and model.profile then
                for _, p in ipairs(model.profile.points) do
                    if p.ident == fix.ident then
                        local text = {}
                        for _, line in ipairs(labels[fix].block.lines) do text[#text + 1] = line.text end
                        assert(table.concat(text, " "):find(p.descLines[1], 1, true), "FAF range differs between plan and profile")
                        checked = checked + 1
                    end
                end
            end
        end
        local drawn = {}
        for _, item in ipairs(PA3_RENDER.recorder.items) do if item.k == "text" then drawn[item.text] = true end end
        for _, note in ipairs(model.plan.fixNotes) do
            for _, line in ipairs(note.block.lines) do assert(drawn[line.text], "overflow restriction was not drawn") end
        end
        for _, note in ipairs(model.header.notes) do assert(drawn[note], "chart legend was not drawn") end
        assert(not model.header.procedure:find("RNAV RNAV", 1, true), "duplicate RNAV designation")
        assert(drawn[model.plan.north.trueLabel] and drawn[model.plan.north.magneticLabel], "north labels were not drawn")
    end
end
local strings = request("main_panel/nvu/pa3_chart_model.lua").STRINGS
local function checkScrollLanguage(lang)
    local drawn = {}
    for _, item in ipairs(PA3_RENDER.recorder.items) do
        if item.k == "text" then
            drawn[item.text] = true
            if lang == "en" then
                assert(not item.text:match("^ЗПУ ") and not item.text:match("^→ ЗПУ "), "Russian course label in English scroll")
                assert(not item.text:find(" кн:", 1, true), "Russian RSBN channel label in English scroll")
            end
        end
    end
    for _, key in ipairs({ "scrollStart", "scrollEnd", "routeChart" }) do
        assert(drawn[strings[lang][key]], "missing " .. lang .. " scroll label: " .. key)
        local other = lang == "en" and "ru" or "en"
        assert(not drawn[strings[other][key]], "stale scroll language: " .. key)
    end
end
local languageProperty = globalPropertys("tu154b2/custom/i18n/ui_language")
local initialLanguage = get(languageProperty) == "ru" and "ru" or "en"
checkScrollLanguage(initialLanguage)
-- Redraw on language changes, including a scroll with no available airport charts.
for _, lang in ipairs({ initialLanguage == "en" and "ru" or "en", initialLanguage }) do
    set(languageProperty, lang)
    PA3_RENDER.recorder.items = {}
    PA3_RENDER.headless.captureEnabled = true
    update()
    PA3_RENDER.headless.captureEnabled = false
    checkScrollLanguage(lang)
    airportChartCache = {}
end
print("test_content: PASS (" .. checked .. " fix restrictions/ranges, legends, north labels and scroll language changes)")
io.stdout:flush()
io.stderr:flush()
local ffi = require("ffi")
if ffi.os == "Windows" then
    ffi.cdef[[void* __stdcall GetCurrentProcess(void); int __stdcall TerminateProcess(void*, unsigned int);]]
    ffi.C.TerminateProcess(ffi.C.GetCurrentProcess(), 0)
end
