-- i18n.lua: Core internationalization system for EFB and avionics UI.
-- Cockpit object language stays on the legacy binary datarefs; this module
-- now follows the EFB language selector when available.

defineProperty("language_mode", globalPropertyi("tu154b2/custom/lang/hide_eng_objects"))
defineProperty("ui_language_code", createGlobalPropertys("tu154b2/custom/i18n/ui_language", ""))

addSearchPath("main_panel/nvu/i18n")

local LangRegistry = request("i18n/lang_registry.lua")
local translations = {}
local language_catalog = {}
local loaded_language_map = {}

local function is_supported_language(language)
    return loaded_language_map[language] == true
end

function getCurrentLanguage()
    local configured_language = tostring(get(ui_language_code) or "")
    configured_language = LangRegistry.normalize_language_code(configured_language, "")
    if configured_language ~= "" and is_supported_language(configured_language) then
        return configured_language
    end

    local mode = get(language_mode)
    -- Legacy fallback when the EFB context is unavailable.
    return mode == 0 and "en" or "ru"
end

-- Main translation function
-- Usage: t("key") or t("key", {placeholder=value})
-- Returns translated string with placeholders replaced
function t(key, params)
    if not key then return "" end

    local lang = getCurrentLanguage()

    -- Try current language first
    local text = translations[lang] and translations[lang][key]

    -- Fallback to English if not found
    if not text then
        text = translations.en and translations.en[key]
    end

    -- Ultimate fallback to key itself (with warning)
    if not text then
        sasl.logWarning("i18n: Missing translation for key: " .. key)
        return key
    end

    -- Replace placeholders if params provided
    if params then
        for k, v in pairs(params) do
            text = string.gsub(text, "{" .. k .. "}", tostring(v))
        end
    end

    return text
end

-- Load translation files
local function loadTranslations()
    local loaded_languages = {}
    language_catalog = LangRegistry.get_catalog()
    for _, descriptor in ipairs(language_catalog) do
        local code = descriptor.code
        local language_module = LangRegistry.load_language_module(code)
        if type(language_module) == "table" then
            translations[code] = language_module
            loaded_language_map[code] = true
            loaded_languages[#loaded_languages + 1] = code
        else
            sasl.logWarning("i18n: Failed to load translation file for: " .. tostring(code))
        end
    end

    table.sort(loaded_languages)
    if not translations.en then
        sasl.logError("i18n: English translation is required")
        return
    end

    sasl.logInfo("i18n: Loaded translations for languages: " .. table.concat(loaded_languages, ", "))
end

-- Initialize on module load
loadTranslations()

-- Export functions
return {
    t = t,
    getCurrentLanguage = getCurrentLanguage,
    getAvailableLanguages = function()
        return language_catalog
    end,
}
