-- BAR-TR-Steampunk Live Locale Manager Widget
-- License: GNU GPL, v2 or later

local widget = widget ---@type Widget

function widget:GetInfo()
	return {
		name = "Locale Manager (BAR-TR-Steampunk)",
		desc = "Varsayılan Türkçe (tr) ve yeniden başlatmadan canlı dil değişimi yöneticisi",
		author = "BAR-TR-Steampunk",
		date = "2027-01-02",
		license = "GNU GPL, v2 or later",
		layer = -999998,
		enabled = true,
	}
end

local LOG_SECTION = "LocaleManager"
local DEFAULT_LOCALE = "tr"
local FALLBACK_LOCALE = "en"
local LOCALE_REGISTRY_PATH = "language/locales.json"
local MISSING_SENTINEL = "\0__BAR_TR_MISSING__\0"

local i18nHelper = nil
local listeners = {}
local missingKeys = {}
local loadedFlatTables = {}
local localeRegistry = {}
local auditReport = nil
local auditLogged = false
local isSwitching = false
local wrappedOriginalSetLanguage = nil
local localeManagerAPI = nil

local function logMessage(level, msg)
	if Spring and Spring.Log then
		Spring.Log(LOG_SECTION, level, tostring(msg))
	end
end

local function trimString(s)
	if type(s) ~= "string" then
		return ""
	end
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function extractLocaleCode(dirPath)
	if type(dirPath) ~= "string" then
		return nil
	end
	local cleaned = dirPath:gsub("\\", "/"):gsub("/+$", "")
	local code = cleaned:match("([^/]+)$")
	if code and code ~= "" then
		return code
	end
	return nil
end

local function flattenTable(target, prefix, source)
	if type(source) ~= "table" then
		return
	end
	for k, v in pairs(source) do
		local composed = prefix and (prefix .. "." .. tostring(k)) or tostring(k)
		if type(v) == "string" then
			target[composed] = v
		elseif type(v) == "table" then
			flattenTable(target, composed, v)
		end
	end
end

local function refreshRmlTranslations(lang)
	if not RmlUi or not RmlUi.ClearTranslations or not RmlUi.AddTranslationString then
		return false
	end
	local flat = loadedFlatTables[lang]
	if type(flat) ~= "table" then
		return false
	end
	local ok, err = pcall(function()
		RmlUi.ClearTranslations()
		for k, v in pairs(flat) do
			RmlUi.AddTranslationString("!!" .. k, v)
		end
	end)
	if not ok then
		logMessage(LOG.WARNING, "RmlUi çeviri yenileme hatası (" .. tostring(lang) .. "): " .. tostring(err))
		return false
	end
	return true
end

local function loadLocaleRegistry()
	localeRegistry = {}
	if not VFS or not VFS.LoadFile or not Json or not Json.decode then
		return
	end
	local okRead, raw = pcall(VFS.LoadFile, LOCALE_REGISTRY_PATH)
	if not okRead or type(raw) ~= "string" or raw == "" then
		return
	end
	local okDecode, decoded = pcall(Json.decode, raw)
	if okDecode and type(decoded) == "table" and type(decoded.locales) == "table" then
		localeRegistry = decoded.locales
	end
end

local function registerDiscoveredLocales()
	loadLocaleRegistry()
	if not BAR or not BAR.I18N then
		return
	end
	if type(BAR.I18N.languages) ~= "table" then
		BAR.I18N.languages = {}
	end
	for code, meta in pairs(localeRegistry) do
		if type(code) == "string" and code ~= "" and type(meta) == "table" then
			local label = meta.native_name or meta.name or code:upper()
			if BAR.I18N.languages[code] == nil then
				BAR.I18N.languages[code] = label
			end
		end
	end
	if VFS and VFS.SubDirs then
		local ok, subDirs = pcall(VFS.SubDirs, "language")
		if ok and type(subDirs) == "table" then
			for i = 1, #subDirs do
				local code = extractLocaleCode(subDirs[i])
				if code and code ~= "" and code ~= "test_unicode" and BAR.I18N.languages[code] == nil then
					BAR.I18N.languages[code] = code:upper()
				end
			end
		end
	end
end

local function getLocaleDisplayName(code)
	local meta = localeRegistry[code]
	if type(meta) == "table" and (meta.native_name or meta.name) then
		return tostring(meta.native_name or meta.name)
	end
	if BAR and BAR.I18N and type(BAR.I18N.languages) == "table" and BAR.I18N.languages[code] then
		return tostring(BAR.I18N.languages[code])
	end
	return tostring(code)
end

local function getAvailableLocales()
	local seen = {}
	local list = {}

	local function add(code)
		if type(code) == "string" and code ~= "" and code ~= "test_unicode" and not seen[code] then
			seen[code] = true
			list[#list + 1] = code
		end
	end

	if VFS and VFS.SubDirs then
		local ok, subDirs = pcall(VFS.SubDirs, "language")
		if ok and type(subDirs) == "table" then
			for i = 1, #subDirs do
				add(extractLocaleCode(subDirs[i]))
			end
		end
	end

	if BAR and BAR.I18N and type(BAR.I18N.languages) == "table" then
		for code in pairs(BAR.I18N.languages) do
			add(code)
		end
	end

	add(DEFAULT_LOCALE)
	add(FALLBACK_LOCALE)
	table.sort(list)
	return list
end

local function isLocaleAvailable(lang)
	if type(lang) ~= "string" or lang == "" then
		return false
	end
	local available = getAvailableLocales()
	for i = 1, #available do
		if available[i] == lang then
			return true
		end
	end
	return false
end

local function getLocale()
	local configured = Spring.GetConfigString("language", "")
	if configured and configured ~= "" then
		return configured
	end
	if BAR and BAR.I18N and BAR.I18N.getLocale then
		local ok, loc = pcall(BAR.I18N.getLocale)
		if ok and type(loc) == "string" and loc ~= "" then
			return loc
		end
	end
	return DEFAULT_LOCALE
end

local function loadLocaleFromVFS(lang)
	if not VFS or not VFS.DirList or not VFS.LoadFile then
		return false
	end
	if not Json or not Json.decode then
		logMessage(LOG.ERROR, "Json.decode bulunamadı; '" .. tostring(lang) .. "' yüklenemedi.")
		return false
	end

	local okList, files = pcall(VFS.DirList, "language/" .. lang, "*.json")
	if not okList or type(files) ~= "table" or #files == 0 then
		logMessage(LOG.WARNING, "Dil dosyası bulunamadı: language/" .. tostring(lang))
		return false
	end

	table.sort(files)
	local flat = {}
	local loadedAny = false
	local hadError = false

	for i = 1, #files do
		local filePath = files[i]
		local okRead, content = pcall(VFS.LoadFile, filePath)
		if not okRead or type(content) ~= "string" then
			logMessage(LOG.ERROR, "Dil dosyası okunamadı: " .. tostring(filePath))
			hadError = true
		else
			local okDecode, decoded = pcall(Json.decode, content)
			if not okDecode or type(decoded) ~= "table" then
				logMessage(LOG.ERROR, "Bozuk JSON atlandı: " .. tostring(filePath) .. " (" .. tostring(decoded) .. ")")
				hadError = true
			else
				flattenTable(flat, nil, decoded)
				if BAR and BAR.I18N and BAR.I18N.load then
					local okLoad, loadErr = pcall(BAR.I18N.load, { [lang] = decoded })
					if not okLoad then
						logMessage(LOG.ERROR, "BAR.I18N.load hatası (" .. tostring(filePath) .. "): " .. tostring(loadErr))
						hadError = true
					else
						loadedAny = true
					end
				else
					loadedAny = true
				end
			end
		end
	end

	if loadedAny then
		loadedFlatTables[lang] = flat
	end
	return loadedAny and not hadError, loadedAny
end

local function refreshDefsSafe()
	if i18nHelper and i18nHelper.RefreshDefs then
		local ok, err = pcall(i18nHelper.RefreshDefs)
		if not ok then
			logMessage(LOG.WARNING, "i18nHelper.RefreshDefs hatası: " .. tostring(err))
		end
	end
end

local function reload(lang)
	local targetLang = (type(lang) == "string" and lang ~= "") and lang or getLocale()
	local fullOk, loadedAny = loadLocaleFromVFS(targetLang)
	if not loadedAny then
		return false
	end

	if targetLang == getLocale() then
		refreshRmlTranslations(targetLang)
	end
	refreshDefsSafe()
	return fullOk
end

local function notifyListeners(lang)
	for id, fn in pairs(listeners) do
		if type(fn) == "function" then
			local ok, err = pcall(fn, lang)
			if not ok then
				logMessage(LOG.WARNING, "Dinleyici hatası [" .. tostring(id) .. "]: " .. tostring(err))
			end
		end
	end
end

local function registerListener(id, fn)
	if id == nil or type(fn) ~= "function" then
		return false
	end
	listeners[id] = fn
	return true
end

local function unregisterListener(id)
	if id == nil then
		return false
	end
	listeners[id] = nil
	return true
end

local function triggerLanguageChanged()
	if Script and Script.LuaUI then
		local hasHandler = false
		local okCheck, checkVal = pcall(Script.LuaUI, "LanguageChanged")
		if okCheck and checkVal then
			hasHandler = true
		end
		if hasHandler and Script.LuaUI.LanguageChanged then
			local okCall, err = pcall(Script.LuaUI.LanguageChanged)
			if not okCall then
				logMessage(LOG.WARNING, "Script.LuaUI.LanguageChanged hatası: " .. tostring(err))
			end
		end
	end
end

local function setLocale(lang)
	if isSwitching then
		return false
	end

	local requested = trimString(lang):lower()
	local target = requested
	if not isLocaleAvailable(target) then
		if isLocaleAvailable(DEFAULT_LOCALE) then
			target = DEFAULT_LOCALE
		else
			target = FALLBACK_LOCALE
		end
		if requested ~= "" then
			logMessage(LOG.WARNING, "Bilinmeyen dil '" .. requested .. "', '" .. target .. "' seçildi.")
		end
	end

	isSwitching = true
	local ok, result = pcall(function()
		Spring.SetConfigString("language", target)

		if BAR and BAR.I18N and BAR.I18N.setLanguage then
			local okSet, errSet = pcall(BAR.I18N.setLanguage, target)
			if not okSet then
				logMessage(LOG.WARNING, "BAR.I18N.setLanguage hatası: " .. tostring(errSet))
			end
		end

		local reloadFullOk = reload(target)
		notifyListeners(target)
		triggerLanguageChanged()
		return reloadFullOk
	end)
	isSwitching = false

	if not ok then
		logMessage(LOG.ERROR, "setLocale hatası: " .. tostring(result))
		return false
	end
	return result ~= false
end

local function copyTable(src)
	local dst = {}
	if type(src) == "table" then
		for k, v in pairs(src) do
			dst[k] = v
		end
	end
	return dst
end

local function recordMissingKey(locale, key)
	local cacheKey = tostring(locale) .. ":" .. tostring(key)
	if not missingKeys[cacheKey] then
		missingKeys[cacheKey] = true
		logMessage(LOG.DEBUG, "Eksik çeviri anahtarı [" .. tostring(locale) .. "]: " .. tostring(key))
	end
end

local function t(key, params)
	if type(key) ~= "string" or key == "" then
		return ""
	end

	local callerDefault = nil
	if type(params) == "table" and params.default ~= nil then
		callerDefault = params.default
	end

	local activeLocale = getLocale()
	if BAR and BAR.I18N then
		local opts = copyTable(params)
		opts.default = MISSING_SENTINEL
		if opts.locale == nil then
			opts.locale = activeLocale
		end

		local ok, val = pcall(BAR.I18N, key, opts)
		if ok and type(val) == "string" and val ~= MISSING_SENTINEL and val ~= "" then
			return val
		end

		if opts.locale ~= FALLBACK_LOCALE then
			local fallbackOpts = copyTable(params)
			fallbackOpts.locale = FALLBACK_LOCALE
			fallbackOpts.default = MISSING_SENTINEL
			local okFb, valFb = pcall(BAR.I18N, key, fallbackOpts)
			if okFb and type(valFb) == "string" and valFb ~= MISSING_SENTINEL and valFb ~= "" then
				recordMissingKey(activeLocale, key)
				return valFb
			end
		end
	end

	recordMissingKey(activeLocale, key)
	if callerDefault ~= nil then
		return tostring(callerDefault)
	end
	return key
end

local function auditHardcoded(forceLog)
	local report = {
		locale = getLocale(),
		side_data_raw = {},
		modinfo = {},
		widgets_without_language_changed = {},
		missing_keys_count = 0,
	}

	if Spring and Spring.GetSideData then
		local ok, sides = pcall(Spring.GetSideData)
		if ok and type(sides) == "table" then
			for i = 1, #sides do
				local side = sides[i]
				if type(side) == "table" then
					report.side_data_raw[#report.side_data_raw + 1] = {
						sideName = side.sideName,
						startUnit = side.startUnit,
					}
				end
			end
		end
	end

	if Game then
		report.modinfo = {
			gameName = Game.gameName,
			gameVersion = Game.gameVersion,
			gameShortName = Game.gameShortName,
		}
	end

	local activeWidgetsByName = {}
	if widgetHandler and type(widgetHandler.widgets) == "table" then
		for i = 1, #widgetHandler.widgets do
			local w = widgetHandler.widgets[i]
			if type(w) == "table" and w.GetInfo then
				local okInfo, info = pcall(w.GetInfo, w)
				if okInfo and type(info) == "table" and info.name then
					activeWidgetsByName[info.name] = w
				end
			end
		end
	end

	if widgetHandler and type(widgetHandler.knownWidgets) == "table" then
		for name, info in pairs(widgetHandler.knownWidgets) do
			if type(info) == "table" and info.active then
				local w = activeWidgetsByName[name]
				if w and type(w.LanguageChanged) ~= "function" then
					report.widgets_without_language_changed[#report.widgets_without_language_changed + 1] = name
				end
			end
		end
		table.sort(report.widgets_without_language_changed)
	end

	local count = 0
	for _ in pairs(missingKeys) do
		count = count + 1
	end
	report.missing_keys_count = count

	auditReport = report

	if forceLog or not auditLogged then
		auditLogged = true
		local sideNames = {}
		for i = 1, #report.side_data_raw do
			sideNames[#sideNames + 1] = tostring(report.side_data_raw[i].sideName)
		end
		logMessage(
			LOG.WARNING,
			string.format(
				"Statik metin denetimi | aktif=%s | sideData=[%s] | mod=%s %s | LanguageChanged eksik aktif widget=%d | eksik anahtar=%d",
				tostring(report.locale),
				table.concat(sideNames, ", "),
				tostring(report.modinfo.gameName),
				tostring(report.modinfo.gameVersion),
				#report.widgets_without_language_changed,
				report.missing_keys_count
			)
		)
	end

	return report
end

local function getHardcodedAudit()
	if not auditReport then
		return auditHardcoded(false)
	end
	return auditReport
end

local function echoToChat(msg)
	if Spring and Spring.Echo then
		Spring.Echo("[BAR-TR-Steampunk] " .. tostring(msg))
	end
end

function widget:Initialize()
	local okReq, helper = pcall(require, "luaui/i18nhelpers")
	if okReq and type(helper) == "table" then
		i18nHelper = helper
	end

	registerDiscoveredLocales()

	if Spring.GetConfigString("language", "") == "" then
		Spring.SetConfigString("language", DEFAULT_LOCALE)
	end

	-- Ensure localized unit names are shown by default (players may still opt in to English via Settings)
	if Spring.GetConfigInt("language_english_unit_names", -1) == -1 then
		Spring.SetConfigInt("language_english_unit_names", 0)
	end

	-- Ensure fallback ("en") and active locale ("tr" default) tables are loaded
	loadLocaleFromVFS(FALLBACK_LOCALE)
	local activeLocale = getLocale()
	if activeLocale ~= FALLBACK_LOCALE then
		loadLocaleFromVFS(activeLocale)
	end

	if BAR and BAR.I18N and BAR.I18N.setLanguage then
		pcall(BAR.I18N.setLanguage, activeLocale)
	end
	refreshRmlTranslations(activeLocale)
	refreshDefsSafe()

	localeManagerAPI = {
		getLocale = getLocale,
		getAvailableLocales = getAvailableLocales,
		reload = reload,
		setLocale = setLocale,
		t = t,
		registerListener = registerListener,
		unregisterListener = unregisterListener,
		auditHardcoded = auditHardcoded,
		getHardcodedAudit = getHardcodedAudit,
	}

	WG.LocaleManager = localeManagerAPI

	-- Route Settings UI language changes through LocaleManager without restart
	if WG.language and type(WG.language.setLanguage) == "function" then
		wrappedOriginalSetLanguage = WG.language.setLanguage
		WG.language.setLanguage = function(lang)
			return setLocale(lang)
		end
	end

	auditHardcoded(false)
end

function widget:Shutdown()
	if wrappedOriginalSetLanguage and WG.language then
		WG.language.setLanguage = wrappedOriginalSetLanguage
		wrappedOriginalSetLanguage = nil
	end
	if WG.LocaleManager == localeManagerAPI then
		WG.LocaleManager = nil
	end
	listeners = {}
end

function widget:LanguageChanged()
	if isSwitching then
		return
	end
	local currentLocale = getLocale()
	refreshRmlTranslations(currentLocale)
	notifyListeners(currentLocale)
end

function widget:TextCommand(command)
	local raw = trimString(command)
	if raw:sub(1, 1) == "/" then
		raw = raw:sub(2)
	end

	local cmd, arg = raw:match("^(%S+)%s*(.*)$")
	if not cmd or cmd:lower() ~= "lang" then
		return false
	end

	local sub = trimString(arg):lower()
	if sub == "list" then
		local avail = getAvailableLocales()
		local parts = {}
		for i = 1, #avail do
			local code = avail[i]
			parts[#parts + 1] = code .. " (" .. getLocaleDisplayName(code) .. ")"
		end
		echoToChat("Diller: " .. table.concat(parts, ", ") .. " | aktif: " .. getLocale())
		return true
	elseif sub == "reload" then
		local current = getLocale()
		local ok = reload(current)
		if not isSwitching then
			isSwitching = true
			pcall(function()
				notifyListeners(current)
				triggerLanguageChanged()
			end)
			isSwitching = false
		end
		echoToChat("Çeviriler yeniden yüklendi: " .. current .. (ok and " (tamam)" or " (kısmi hata)"))
		return true
	elseif sub == "audit" then
		local report = auditHardcoded(true)
		echoToChat(
			string.format(
				"Denetim: dil=%s, LanguageChanged eksik widget=%d, eksik anahtar=%d",
				tostring(report.locale),
				#report.widgets_without_language_changed,
				report.missing_keys_count
			)
		)
		return true
	elseif sub == "" then
		echoToChat("Kullanım: /lang <dil_kodu|list|reload|audit> | aktif: " .. getLocale())
		return true
	elseif isLocaleAvailable(sub) then
		local ok = setLocale(sub)
		echoToChat("Dil güncellendi: " .. sub .. " (" .. getLocaleDisplayName(sub) .. ")" .. (ok and " (tamam)" or " (kısmi hata)"))
		return true
	end

	echoToChat("Bilinmeyen dil/komut: " .. sub .. " | Kullanım: /lang <dil_kodu|list|reload|audit>")
	return true
end
