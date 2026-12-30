local _, ns = ...
local L = ns.L

-- Wanderer's settings, declared once: each page, its sections and its rows (a switch, a slider, a list, a
-- button), drawn by Wanderer's own settings window (SettingsWindow.lua). Options that only matter when
-- another one is on sit under it, greyed while it is off. Getters always read ns.db, the active profile,
-- so switching profiles only needs a refresh.
-- The game's own panel shows a single page that opens Wanderer's window (LauncherPage, at the end): nothing
-- else of the game's settings is built.

-- The pages, in order: { key, name, group (a subject: GROUPS of SettingsWindow.lua), rows, preview, addon, part (a module turned off) }.
-- A row: { kind ("header", "check", "slider", "dropdown", "button"), label, desc, descPad (its words with a
-- controller, when they differ), get, set, parent, isOn, yield, partial, page, section, default }.
ns.SETTINGS_PAGES = {}
-- Each option's words ({ label, page, order, format, choices }) by its variable and, when known, by its path in
-- the profile ("label.scale"): "What you changed" (Changes.lua) names the settings with them.
ns.OPTION_WORDS = { variables = {}, paths = {} }

-- How a page reads, the same for all of them (Wanderer's and the modules'): first the switch that turns the
-- feature on, then the few rows most players want, then two or three sections at most (appearance, then the
-- automations, off by default), the rest folded under "More settings".
--
-- Header(text, { advanced = true }): the rows after it, up to the next Header, are less used. The window draws
-- them at the bottom of the page, folded under one quiet "More settings" row (a click unfolds them, remembered
-- for this character); the search still finds them, unfolding the page.

local page, pageName, sectionName
local advanced = false -- the rows declared now are folded (an advanced section)
local order = 0

local function AddRow(row)
	row.page, row.section = page, sectionName
	row.advanced = advanced or nil
	page.rows[#page.rows + 1] = row
	return row
end

local function Header(text, options)
	sectionName = text
	advanced = type(options) == "table" and options.advanced and true or false
	return AddRow({ kind = "header", label = text })
end

-- Starts a page: the home page first, then the others.
local function Page(name, key, group)
	pageName, sectionName, advanced = name, nil, false
	page = { key = key, name = name, group = group or "wanderer", rows = {} }
	ns.SETTINGS_PAGES[#ns.SETTINGS_PAGES + 1] = page
	return page
end

local function Button(label, text, tooltip, onClick)
	return AddRow({ kind = "button", label = label, text = text, desc = tooltip, onClick = onClick })
end

-- A shortcut of the home page (never found by the search, never in the game's settings): a button doing
-- something (onClick), or a setting of another page shown here too (Mirror: its variable, filled once every
-- page is declared, see LinkMirrors).
local function Shortcut(label, text, desc, onClick)
	return AddRow({ kind = "button", label = label, text = text, desc = desc, onClick = onClick, shortcut = true })
end

local function Mirror(variable, label, desc)
	return AddRow({ kind = "mirror", mirrorOf = variable, label = label, desc = desc, shortcut = true })
end

-- Each mirror takes its setting's control and value; one not found (a page missing) is left out.
local function LinkMirrors()
	local byVariable = {}
	for _, each in ipairs(ns.SETTINGS_PAGES) do
		for _, row in ipairs(each.rows) do
			if row.variable then byVariable[row.variable] = row end
		end
	end
	for _, each in ipairs(ns.SETTINGS_PAGES) do
		for index = #each.rows, 1, -1 do
			local row = each.rows[index]
			if row.kind == "mirror" then
				local source = byVariable[row.mirrorOf]
				if source then
					for _, field in ipairs({ "kind", "get", "set", "choices", "min", "max", "step", "text", "parent", "isOn", "yield", "partial",
						"needs", "usable" }) do
						row[field] = source[field]
					end
					row.label, row.desc = row.label or source.label, row.desc or source.desc
					row.descPad, row.hidden = row.descPad or source.descPad, row.hidden or source.hidden
				else
					table.remove(each.rows, index)
				end
			end
		end
	end
end

-- Shows an option under another one, greyed out while isOn() is false.
local function Under(row, parent, isOn)
	if not (type(row) == "table" and type(parent) == "table") then return row end
	row.parent, row.isOn = parent, isOn
	return row
end

-- A setting changed: in every profile of this character (ns.ChangeEverywhere).
local function Proxy(variable, label, setter)
	-- (its words and page, for "What you changed": Changes.lua)
	order = order + 1
	local words = { label = label, page = pageName, order = order }
	ns.OPTION_WORDS.variables[variable] = words
	-- (words.whole: a choice of several settings, all of them carried; Composite)
	return function(value) ns.ChangeEverywhere(function() setter(value) end, words.whole) end
end

-- An option whose job a module of the family may take (Compat.lua): greyed while it does, with who does it.
-- partial: only part of the job is taken (the option stays usable).
local function Yield(row, job, partial)
	if type(row) == "table" then row.yield, row.partial = job, partial end
	return row
end

-- An option that only works while another one is on, maybe another addon's (isOn(): it is; words: what it
-- needs, named as its own page names it): greyed while it is off, "Needs: words" under it.
local function Needs(row, isOn, words)
	if type(row) == "table" and type(isOn) == "function" then row.needs = { isOn = isOn, words = words } end
	return row
end

-- Every control returns its row (to put other options under it).
local function Checkbox(variable, label, tooltip, default, getter, setter)
	local set = Proxy(variable, label, setter)
	return AddRow({ kind = "check", variable = variable, label = label, desc = tooltip, get = getter, set = set, default = default })
end

-- choices: list of { value, label }, or a function returning it.
local function Dropdown(variable, label, tooltip, default, choices, getter, setter)
	local set = Proxy(variable, label, setter)
	ns.OPTION_WORDS.variables[variable].choices = choices
	return AddRow({ kind = "dropdown", variable = variable, label = label, desc = tooltip, get = getter, set = set,
		choices = choices, default = default })
end

-- One choice written in several settings of the profile (a dropdown with a getter): its paths named by its
-- words, and read(profile) gives the choice, so "What you changed" shows one line, in the choice's words
-- (Changes.lua).
local function Composite(variable, read, paths)
	local words = ns.OPTION_WORDS.variables[variable]
	if not words then return end
	words.read, words.whole = read, paths
	for _, path in ipairs(paths) do ns.OPTION_WORDS.paths[path] = words end
end

-- Slider bound to a number of a sub-table of the profile ("label.scale"),
-- with the bounds shared with the checks of saved settings (ns.RANGES).
local function Slider(variable, label, path, format, onChange)
	local section, key = ns.Util.SplitPath(path)
	local min, max, step = unpack(ns.RANGES[path])
	local getter = function() return ns.db[section][key] end
	local set = Proxy(variable, label, function(value)
		ns.db[section][key] = value
		if onChange then onChange() end
	end)
	local words = ns.OPTION_WORDS.variables[variable]
	words.format, ns.OPTION_WORDS.paths[path] = format, words
	return AddRow({ kind = "slider", variable = variable, label = label, get = getter, set = set, min = min, max = max,
		step = step, text = function(value) return ns.SettingText(words, value) end, default = ns.DEFAULTS[section][key] })
end

-- A yes or no that chooses between two looks: a list of the two, said by their names.
local function TableChoice(tableName, key, label, tooltip, on, off, onChange)
	local variable = tableName:upper() .. "_" .. key:upper()
	local row = Dropdown(variable, label, tooltip, ns.DEFAULTS[tableName][key], { { true, on }, { false, off } },
		function() return ns.db[tableName][key] and true or false end,
		function(value)
			ns.db[tableName][key] = value
			if onChange then onChange() end
		end)
	ns.OPTION_WORDS.paths[tableName .. "." .. key] = ns.OPTION_WORDS.variables[variable]
	return row
end

-- On a page whose look is set with everything else's: the way to the Styles page.
local function StylesLink()
	return Shortcut(L.SECTION_LOOK, L.PAGE_THEMES, L.STYLES_LINK_DESC, function() ns.OpenOptions("themes") end)
end

-- Several yes or no that are one question: one list, kept in the same settings as ever (paths). read(profile) gives the
-- choice, write(section, choice) sets them.
local function OneChoice(variable, label, desc, choices, paths, read, write)
	local section = ns.Util.SplitPath(paths[1])
	local row = Dropdown(variable, label, desc, read(ns.DEFAULTS), choices, function() return read(ns.db) end,
		function(value) write(ns.db[section], value) end)
	Composite(variable, function(profile) return read(profile or ns.db) end, paths)
	return row
end

-- The page of what is done for the player, whoever does it: Wanderer's own rows, then each module's (its options call
-- Automations(build)); the pages they came from lead here.
local automations
local function AutomationsLink()
	return Shortcut(L.SECTION_AUTOMATIONS, L.OPEN, L.AUTOMATIONS_LINK_DESC, function() ns.OpenOptions("automations") end)
end

local function Automations(build)
	local home, homeName = page, pageName
	page, pageName = automations, automations.name
	Header(homeName)
	local first = #page.rows + 1
	build()
	for index = first, #page.rows do
		local row = page.rows[index]
		-- (the module's switch is on its own page: greyed while it is off, saying so, before anything else it needs)
		if row.parent and row.parent.page == home then
			local own, moduleOn = row.needs, row.isOn
			local needs = { words = homeName }
			function needs.isOn()
				local on = moduleOn() and true or false
				needs.words = on and own and own.words or homeName
				return on and (not own or own.isOn())
			end
			row.needs = needs
		end
	end
	page, pageName, sectionName, advanced = home, homeName, nil, false
	AutomationsLink()
end

-- Checkbox bound to a key of a sub-table of the active profile.
local function TableCheckbox(tableName, key, label, tooltip, onChange)
	local variable = tableName:upper() .. "_" .. key:upper()
	local row = Checkbox(variable, label, tooltip, ns.DEFAULTS[tableName][key],
		function() return ns.db[tableName][key] and true or false end,
		function(value)
			ns.db[tableName][key] = value
			if onChange then onChange() end
		end)
	ns.OPTION_WORDS.paths[tableName .. "." .. key] = ns.OPTION_WORDS.variables[variable]
	return row
end

local function LabelCheckbox(key, label, tooltip)
	return TableCheckbox("label", key, label, tooltip, ns.RefreshLabel)
end

-- isOn() for an option of the profile: section.key.
local function IsOn(section, key)
	return function() return ns.db and ns.db[section][key] and true or false end
end

function ns.RefreshOptions()
	if ns.RefreshSettingsWindow then ns.RefreshSettingsWindow() end
end

-- Profile dialogs -----------------------------------------------------------------

local function UniqueName(base)
	local name, i = base, 2
	while ns.root.profiles[name] do
		name = ("%s %d"):format(base, i)
		i = i + 1
	end
	return name
end

-- A profile pasted; the profile reset; the profile deleted: each asked first.
local function ImportProfileAsk()
	ns.Skin.AskText(L.PROFILE_IMPORT_PROMPT, "", function(text)
		local ok, err = ns.ImportProfile(text, UniqueName(L.PROFILE_IMPORTED))
		ns.Tell(ok and L.IMPORT_DONE:format(ns.profileName) or err)
	end, 0)
end

-- (/wanderer reset asks the same)
function ns.AskResetProfile()
	-- (the profile the question names, whatever place you walk into before answering)
	local name = ns.profileName
	ns.Skin.Ask(L.RESET_PROFILE_PROMPT:format(name), function() ns.ResetProfile(name) end)
end

local function DeleteAsk()
	local asked = ns.profileName
	ns.Skin.Ask(L.PROFILE_DELETE_PROMPT:format(asked or ""), function()
		if not ns.DeleteProfile(asked) then ns.Tell(L.PROFILE_DELETE_OWN) end
	end)
end

-- Pages ------------------------------------------------------------------------------

-- Before another window opens in their place: the settings step aside (Wanderer's window and the game's).
local function CloseSettings()
	if ns.CloseSettingsWindow then ns.CloseSettingsWindow() end
	if not (SettingsPanel and SettingsPanel:IsShown()) then return end
	-- (the game's panel is protected: closed in a fight, the game blocks the action)
	if InCombatLockdown() then return ns.Tell(L.NOT_IN_FIGHT, { wait = 1 }) end
	-- (with a controller, the game's panel closed from here writes the game's controller state: left open)
	if ns.Util.UsingPad() then return end
	if SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel)
	elseif HideUIPanel then pcall(HideUIPanel, SettingsPanel) end
end
ns.CloseSettings = CloseSettings

local function HomePage()
	Page(L.ADDON_TITLE, "home")
	Checkbox("ENABLED", L.ENABLE, L.ENABLE_DESC, true,
		function() return ns.db.enabled end,
		function(value) ns.SetEnabled(value) end)

	-- Every page at a glance: a tile each, its state in a few words (drawn by the window).
	Header(L.SECTION_YOUR_SETTINGS)
	AddRow({ kind = "block", build = function(canvas) return ns.SettingsHomeTiles(canvas) end })

	-- Start here: the choices that change the most, each also on its own page.
	Header(L.SECTION_START)
	Shortcut(L.PAGE_THEMES, L.CHOOSE, L.START_STYLE_DESC, function() ns.OpenOptions("themes") end)
	-- (the way of this character on its button: its name, "Customised" or none yet)
	Shortcut(L.PAGE_PLAYSTYLES, function() return ns.PlaystyleWords() end, L.START_PLAYSTYLE_DESC, function() ns.OpenOptions("playstyles") end)
	Mirror("PRESET", L.SECTION_NAMES, L.PRESET_DESC)
	TableCheckbox("world", "bar", L.BAR_SHOW, L.BAR_SHOW_DESC, function() ns.SetBarShown(ns.db.world.bar) end)
	local minimap = Checkbox("MINIMAP", L.MINIMAP_BUTTON, L.MINIMAP_HINT, true,
		function() return ns.IsMinimapButtonShown() end,
		function(value) ns.SetMinimapButtonShown(value) end)
	minimap.descPad = L.MINIMAP_HINT_PAD -- (the button is the mouse's)
	Mirror("WORLD_MOVEFRAMES")
	Shortcut(L.PLACING_TITLE, L.PLACING_BUTTON, L.START_PLACE_DESC, function()
		CloseSettings()
		ns.PlaceMode()
	end)
	Button(L.WELCOME_SHOW, L.WELCOME_SHOW_BUTTON, L.WELCOME_SHOW_DESC, function()
		-- (the settings step aside: the welcome screen takes their place)
		CloseSettings()
		ns.ShowWelcome()
	end)

end

-- The row of a loaded module's own switch (its page's first setting; a part's: on its module's page), nil when it is
-- not there.
function ns.ModuleSwitch(key)
	local known = ns.ModuleOf(key)
	local wanted = "module:" .. (known and known.within or key)
	for _, each in ipairs(ns.SETTINGS_PAGES) do
		if each.key == wanted then
			for _, row in ipairs(each.rows) do
				if row.variable == key:upper() .. "_ENABLED" then return row end
			end
		end
	end
	return nil
end

-- The modules: a switch each, the same as on its own page, for this character (Modules.lua).
local function SwitchesPage()
	Page(L.MODULES_PAGE, "modules")
	Button(L.MODULES_RELOAD, L.RELOAD_NOW, L.MODULES_RELOAD_DESC, function() ns.OfferReload(true) end)
	for _, part in ipairs(ns.MODULES) do
		if not part.within then
			local row = Checkbox("MODULE_" .. part.key:upper(), ns.ModuleName(part), L[part.text], true,
				function() return ns.ModuleOn(part.addon) end,
				function(value) ns.SetModule(part.addon, value and true or false) end)
			row.icon = part.icon
			-- (loaded: the search finds the switch of its own page, once)
			row.twin = function() return ns.ModuleAtWork(part.addon) end
			row.hidden = function() return not ns.ModuleHere(part.addon) end
		end
	end
end

-- Everything about the look, in one place: Wanderer's windows, the label and the tooltips, the game's own pieces, the
-- colours. The other pages lead here (StylesLink).
local function ThemesPage()
	Page(L.PAGE_THEMES, "themes", "wanderer")
	page.desc, page.preview = L.THEMES_DESC, "styles"
	-- One choice for the frame, the font, the background and the spacing; touched up since: "Customised", never picked.
	Dropdown("LABEL_STYLE", L.LABEL_STYLE, L.LABEL_STYLE_DESC, "wanderer", function()
		local list = {}
		for _, theme in ipairs(ns.THEMES) do list[#list + 1] = { theme.key, L["STYLE_" .. theme.key:upper()] } end
		if ns.db and not ns.CurrentTheme() then list[#list + 1] = { "custom", L.WELCOME_SUM_CUSTOM } end
		return list
	end, function() return ns.CurrentTheme() or "custom" end, function(value) ns.ApplyTheme(value) end)
	-- (undone: all it had set goes back with it)
	ns.OPTION_WORDS.variables.LABEL_STYLE.with = { "label.style", "label.font", "label.bgOpacity", "label.padding" }

	Header(L.SECTION_WINDOWS)
	-- (the windows are built once: a new look shows after a /reload, offered just under it)
	Dropdown("WINDOW_LOOK", L.WINDOW_LOOK, L.WINDOW_LOOK_DESC, "wanderer",
		{ { "wanderer", L.WINDOW_LOOK_WANDERER }, { "game", L.WINDOW_LOOK_GAME } },
		ns.WindowLook, ns.SetWindowLook)
	Shortcut(L.STYLES_RELOAD, L.RELOAD_NOW, L.STYLES_RELOAD_DESC, function() ns.OfferReload(true) end).hidden = function()
		return ns.ReloadReasons()[1] == nil
	end
	Slider("LABEL_TEXT_SCALE", L.LABEL_TEXT_SCALE, "label.textScale", "%.2f", function()
		ns.Skin.ApplyFont()
		ns.RefreshAll()
	end)
	-- (the windows take the new size when they open: not while this one is being dragged)
	Slider("LABEL_WINDOW_SCALE", L.LABEL_WINDOW_SCALE, "label.windowScale", "%.2f")
	TableChoice("scene", "parchment", L.STYLES_READING, L.SCENE_PARCHMENT_DESC, L.STYLES_READING_PAPER, L.STYLES_READING_SAME, ns.RefreshScene)

	Header(L.STYLES_LABEL)
	local fontChoices = {}
	for _, font in ipairs(ns.FONTS) do fontChoices[#fontChoices + 1] = { font.key, L["FONT_" .. font.key:upper()] } end
	Dropdown("LABEL_FONT", L.LABEL_FONT, L.LABEL_FONT_DESC, "default", fontChoices,
		function() return ns.db.label.font end,
		function(value) ns.db.label.font = value; ns.RefreshAll() end)
	Slider("LABEL_SCALE", L.LABEL_SCALE, "label.scale", "%.1f", ns.RefreshAll)
	Slider("LABEL_BG_OPACITY", L.LABEL_BG_OPACITY, "label.bgOpacity", "%d %%", ns.RefreshAll)
	Slider("LABEL_PADDING", L.LABEL_PADDING, "label.padding", "%d", ns.RefreshAll)
	local styled = TableChoice("tooltips", "enabled", L.STYLES_TIPS, L.TOOLTIPS_STYLE_DESC, L.LOOK_WANDERER, L.STYLES_TIPS_OWN, ns.RefreshTooltips)
	Under(TableCheckbox("tooltips", "icon", L.TOOLTIPS_ICON, L.TOOLTIPS_ICON_DESC), styled, IsOn("tooltips", "enabled"))
	Under(TableCheckbox("tooltips", "quality", L.TOOLTIPS_QUALITY, L.TOOLTIPS_QUALITY_DESC), styled, IsOn("tooltips", "enabled"))

	Header(L.STYLES_GAME)
	-- (the game's windows dressed once: off, their own look comes back at the next /reload)
	TableChoice("label", "gameSkins", L.STYLES_GAME_WINDOWS, L.LABEL_GAME_SKINS_DESC, L.STYLES_COLOURS, L.STYLES_GAME_OWN, function()
		if not ns.db.label.gameSkins and ns.NeedReload then ns.NeedReload(L.RELOAD_FOR_GAME_SKINS) end
		ns.RefreshGameSkins()
	end)
	-- (the square map: only in Wanderer's style, which draws the map's edge itself)
	local function Minimap(profile)
		local look = ns.MinimapLook(profile)
		return look == "wanderer" and (profile or ns.db).world.squareMinimap and "square" or look
	end
	Dropdown("MINIMAP_LOOK", L.MINIMAP_LOOK, L.MINIMAP_LOOK_DESC, "game",
		{ { "game", L.WINDOW_LOOK_GAME }, { "discreet", L.STYLES_MAP_DISCREET }, { "wanderer", L.STYLES_MAP_ROUND }, { "square", L.STYLES_MAP_SQUARE } },
		function() return Minimap() end,
		function(value)
			if value == "wanderer" or value == "square" then ns.db.world.squareMinimap = value == "square" end
			ns.SetMinimapLook(value == "square" and "wanderer" or value)
		end)
	local looks = {}
	for _, key in ipairs(ns.LOOK_CHOICES) do looks[#looks + 1] = { key, L["LOOK_" .. key:upper()] } end
	-- (the Quests module's own list in the game's place: nothing of the game's to dress)
	Yield(Dropdown("TRACKER_LOOK", L.TRACKER_LOOK, L.TRACKER_LOOK_DESC, "game", looks,
		function() return ns.TrackerLook() end, function(value) ns.SetTrackerLook(value) end), "trackerLook")
	Composite("MINIMAP_LOOK", Minimap, { "world.cleanMinimap", "world.styledMinimap", "world.squareMinimap" })
	Composite("TRACKER_LOOK", ns.TrackerLook, { "world.cleanTracker", "world.styledTracker" })
	OneChoice("XPBAR_LOOK", L.PLACING_XPBAR, L.XPBAR_OPTION_DESC,
		{ { "game", L.WINDOW_LOOK_GAME }, { "thread", L.XPBAR_HEIGHT_THREAD }, { "fine", L.XPBAR_HEIGHT_FINE }, { "normal", L.XPBAR_HEIGHT_NORMAL } },
		{ "world.xpBar", "world.xpBarHeight" },
		function(profile) return profile.world.xpBar and (profile.world.xpBarHeight or ns.DEFAULTS.world.xpBarHeight) or "game" end,
		function(world, value)
			world.xpBar = value ~= "game"
			if value ~= "game" then world.xpBarHeight = value end
			ns.RefreshXPBar()
		end)
	Needs(Dropdown("METER_LOOK", L.STYLES_METER, L.METER_LOOK_DESC, "game",
		{ { "game", L.LOOK_GAME }, { "text", L.METER_LOOK_TEXT } },
		function() return ns.db.meter.look end,
		function(value)
			ns.db.meter.look = value
			ns.ApplyMeter()
		end), function() return ns.db.meter.show ~= "off" end, L.METER_SHOW)
	TableChoice("world", "noticeLook", L.STYLES_NOTICES, L.NOTICE_LOOK_DESC, L.LOOK_WANDERER, L.STYLES_GAME_OWN, ns.RefreshNotices)
	-- (the game's notice of the middle of the screen, as it shows now)
	Button(L.PREVIEW_TEST_NOTICE, L.PREVIEW_TEST, L.PREVIEW_TEST_NOTICE_DESC, function()
		local frame, info = rawget(_G, "RaidWarningFrame"), rawget(_G, "ChatTypeInfo")
		if not frame then return end
		-- (the frame's own method; RaidNotice_AddMessage is a deprecated name the game may not load)
		local add = type(frame.AddMessage) == "function" and frame.AddMessage or rawget(_G, "RaidNotice_AddMessage")
		if add then pcall(add, frame, L.STYLES_NOTICES, info and info.RAID_WARNING or { r = 1, g = 0.28, b = 0.04 }) end
	end)

	-- Colour vision: one choice for the whole family (kept for this character, outside its profiles).
	Header(L.STYLES_EYES)
	local visions = {}
	for _, key in ipairs(ns.Skin.COLOR_MODES) do visions[#visions + 1] = { key, L["COLOR_MODE_" .. key:upper()] } end
	Dropdown("COLOR_MODE", L.COLOR_MODE, L.COLOR_MODE_DESC, "normal", visions,
		function() return ns.Skin.ColorMode() end,
		ns.Skin.ChooseColorMode)
end

-- Everything done for you, in one place: at merchants, with quests, with the other players, your own hands; then the modules'
-- (Automations).
local function AutomationsPage()
	automations = Page(L.SECTION_AUTOMATIONS, "automations", "wanderer")
	page.desc = L.AUTOMATIONS_DESC
	Header(L.MERCHANT)
	TableCheckbox("merchant", "sellJunk", L.MERCHANT_SELL_JUNK, L.MERCHANT_SELL_JUNK_DESC)
	OneChoice("MERCHANT_REPAIR", L.MERCHANT_REPAIR, L.MERCHANT_REPAIR_DESC,
		{ { "none", L.REPAIR_NEVER }, { "own", L.REPAIR_OWN }, { "guild", L.MERCHANT_GUILD_REPAIR } },
		{ "merchant.repair", "merchant.guildRepair" },
		function(profile) return profile.merchant.repair and (profile.merchant.guildRepair and "guild" or "own") or "none" end,
		function(merchant, value)
			merchant.repair = value ~= "none"
			if value ~= "none" then merchant.guildRepair = value == "guild" end
		end)

	Header(L.QUESTS)
	TableCheckbox("quest", "autoAccept", L.QUEST_AUTO_ACCEPT, L.QUEST_AUTO_ACCEPT_DESC)
	TableCheckbox("quest", "autoTurnIn", L.QUEST_AUTO_TURNIN, L.QUEST_AUTO_TURNIN_DESC)
	TableCheckbox("quest", "skipGossip", L.QUEST_SKIP_GOSSIP, L.QUEST_SKIP_GOSSIP_DESC)

	-- What other players ask of you: each answer off until asked.
	Header(L.PAGE_SOCIAL)
	TableCheckbox("social", "acceptInvites", L.SOCIAL_INVITES, L.SOCIAL_INVITES_DESC)
	TableCheckbox("social", "acceptResurrect", L.SOCIAL_RESURRECT, L.SOCIAL_RESURRECT_DESC)
	TableCheckbox("social", "acceptSummon", L.SOCIAL_SUMMON, L.SOCIAL_SUMMON_DESC)
	TableCheckbox("social", "declineDuels", L.SOCIAL_DUELS, L.SOCIAL_DUELS_DESC)
	TableCheckbox("social", "layerHost", L.SOCIAL_LAYER_HOST, L.SOCIAL_LAYER_HOST_DESC, function() ns.RefreshLayer() end)
	local inviteWord = TableCheckbox("social", "inviteOnWord", L.SOCIAL_INVITE_WORD, L.SOCIAL_INVITE_WORD_DESC)
	Under(Button(L.SOCIAL_INVITE_WORD_PICK, L.CHOOSE, L.SOCIAL_INVITE_WORD_PICK_DESC, function()
		ns.Skin.AskText(L.SOCIAL_INVITE_WORD_PROMPT, ns.db.social.inviteWord or "", function(word)
			-- (a button, not a setting's control: carried to every profile of this character here)
			ns.ChangeEverywhere(function() ns.db.social.inviteWord = word end)
		end, 24)
	end), inviteWord, IsOn("social", "inviteOnWord"))

	Header(L.AUTOMATIONS_HANDS)
	TableCheckbox("hands", "bagsClosed", L.HANDS_BAGS, L.HANDS_BAGS_DESC)
	TableCheckbox("hands", "standUp", L.HANDS_STAND, L.HANDS_STAND_DESC)
	TableCheckbox("hands", "easyDestroy", L.HANDS_DESTROY, L.HANDS_DESTROY_DESC)
end

-- The ways to play: the cards of Playstyles.lua, drawn by the window (no rows either).
local function PlaystylesPage()
	Page(L.PAGE_PLAYSTYLES, "playstyles")
end

-- The names over the heads: a preset, who shows in a fight and near you; one by one; by place (folded).
local function NamesPage()
	Page(L.PAGE_NAMES, "names", "world")
	local presetChoices = {}
	for _, preset in ipairs(ns.PRESET_ORDER) do
		presetChoices[#presetChoices + 1] = { preset, L["PRESET_" .. preset:upper()] }
	end
	Dropdown("PRESET", L.PRESET, L.PRESET_DESC, "immersion", presetChoices,
		function() return ns.db.preset end,
		function(value) if value ~= "custom" then ns.SetPreset(value) end end)
	Checkbox("COMBAT_ENEMIES", L.COMBAT_ENEMIES, L.COMBAT_ENEMIES_DESC, ns.DEFAULTS.combatEnemies,
		function() return ns.db.combatEnemies end,
		function(value) ns.db.combatEnemies = value; ns.Apply() end)
	local enemyChoices = {}
	for _, choice in ipairs(ns.ENEMY_NAMES) do enemyChoices[#enemyChoices + 1] = { choice, L["ENEMY_NAMES_" .. choice:upper()] } end
	local enemyNames = Dropdown("ENEMY_NAMES", L.ENEMY_NAMES, L.ENEMY_NAMES_DESC, "names", enemyChoices,
		function() return ns.db.enemyNames end,
		function(value)
			ns.db.enemyNames = value
			ns.Apply()
			ns.RefreshPlates()
		end)
	local near = function() return ns.db.enemyNames == "near" end
	Under(Dropdown("NEAR_SHOW", L.NEAR_SHOW, L.NEAR_SHOW_DESC, "bar", { { "bar", L.NEAR_SHOW_BAR }, { "name", L.NEAR_SHOW_NAME } },
		function() return ns.db.nearNames.show end,
		function(value)
			ns.db.nearNames.show = value
			ns.RefreshPlates()
		end), enemyNames, near)
	Under(Slider("NEAR_DISTANCE", L.NEAR_DISTANCE, "nearNames.distance", L.NEAR_DISTANCE_FORMAT, ns.Apply),
		enemyNames, near)
	-- (written on the plates Wanderer keeps invisible: left with them to a nameplate addon)
	Checkbox("GROUP_MARKS", L.GROUP_MARKS, L.GROUP_MARKS_DESC, true,
		function() return ns.db.groupMarks end,
		function(value) ns.db.groupMarks = value; ns.RefreshPlates() end)
	Checkbox("GUILD_MARKS", L.GUILD_MARKS, L.GUILD_MARKS_DESC, true,
		function() return ns.db.guildMarks end,
		function(value) ns.db.guildMarks = value; ns.RefreshPlates() end)
	Checkbox("KNOWN_MARKS", L.KNOWN_MARKS, L.KNOWN_MARKS_DESC, false,
		function() return ns.db.knownMarks end,
		function(value)
			ns.db.knownMarks = value
			if value and ns.LearnGroupAcquaintances then ns.LearnGroupAcquaintances() end
			if ns.PlatesForget then ns.PlatesForget() end
			ns.RefreshPlates()
		end)
	Checkbox("PVP_SIGNS", L.PVP_SIGNS, L.PVP_SIGNS_DESC, true,
		function() return ns.db.pvpSigns end,
		function(value) ns.db.pvpSigns = value; ns.RefreshPvpSigns() end)
	Dropdown("REVEAL_MODE", L.REVEAL_MODE, L.REVEAL_DESC, "hold",
		{ { "hold", L.REVEAL_HOLD }, { "toggle", L.REVEAL_TOGGLE } },
		function() return ns.db.revealMode end,
		function(value) ns.db.revealMode = value; ns.SetRevealing(false) end)

	-- Only the categories this game client supports.
	Header(L.SECTION_NAMES_EACH)
	for _, cat in ipairs(ns.CATEGORIES) do
		if ns.IsCategoryAvailable(cat) then
			local key = cat.key
			Checkbox("SHOW_" .. key:upper(), L["CAT_" .. key], L.CAT_DESC, false,
				function() return ns.db.show[key] and true or false end,
				function(value)
					ns.db.show[key] = value
					ns.db.preset = "custom"
					ns.Apply()
					ns.RefreshOptions()
				end)
		end
	end

	Header(L.SECTION_ZONES, { advanced = true })
	local zoneChoices = {}
	for _, choice in ipairs(ns.ZONE_CHOICES) do
		zoneChoices[#zoneChoices + 1] = { choice, choice == "default" and L.ZONE_DEFAULT or L["PRESET_" .. choice:upper()] }
	end
	for _, zone in ipairs(ns.ZONES) do
		Dropdown("ZONE_" .. zone:upper(), L["ZONE_" .. zone:upper()], L.ZONE_DESC, ns.DEFAULTS.zones[zone], zoneChoices,
			function() return ns.db.zones[zone] end,
			function(value) ns.db.zones[zone] = value; ns.Apply() end)
	end
end

-- A line of the label's content: set alone, the level becomes "custom".
local function ContentCheckbox(key, label, tooltip)
	return TableCheckbox("label", key, label, tooltip, function()
		ns.db.label.content = "custom"
		ns.RefreshLabel()
		ns.RefreshOptions()
	end)
end

-- The label: what it says and where, its look, its lights and alert; its lines one by one (folded).
local function LabelPage()
	Page(L.PAGE_LABEL, "label", "world")
	page.preview = true
	local labelOn = IsOn("label", "enabled")
	local enabled = LabelCheckbox("enabled", L.LABEL_ENABLE, L.LABEL_ENABLE_DESC)
	enabled.descPad = L.LABEL_ENABLE_DESC_PAD
	-- Three levels; the lines, for whoever wants to set them one by one, under the fold.
	local levels = {}
	for _, level in ipairs(ns.LABEL_CONTENT_ORDER) do levels[#levels + 1] = { level, L["LABEL_CONTENT_" .. level:upper()] } end
	Under(Dropdown("LABEL_CONTENT", L.LABEL_CONTENT, L.LABEL_CONTENT_DESC, "complete", levels,
		function() return ns.db.label.content end,
		function(value)
			if value ~= "custom" then ns.SetLabelContent(value) else ns.db.label.content = value end
			ns.RefreshOptions()
		end), enabled, labelOn)
	Under(Dropdown("LABEL_ANCHOR", L.LABEL_ANCHOR, L.LABEL_ANCHOR_DESC, "head",
		{ { "head", L.ANCHOR_HEAD }, { "cursor", L.ANCHOR_CURSOR } },
		function() return ns.db.label.anchor end,
		function(value)
			ns.db.label.anchor = value
			ns.Apply()
			ns.RefreshPlates()
		end), enabled, labelOn)
	Under(OneChoice("LABEL_FIGHT", L.LABEL_FIGHT, L.LABEL_FIGHT_DESC,
		{ { "full", L.LABEL_FIGHT_FULL }, { "light", L.LABEL_FIGHT_LIGHT }, { "hidden", L.LABEL_FIGHT_HIDDEN } },
		{ "label.hideInCombat", "label.combatLight" },
		function(profile) return profile.label.hideInCombat and "hidden" or profile.label.combatLight and "light" or "full" end,
		function(label, value)
			label.hideInCombat, label.combatLight = value == "hidden", value == "light"
			ns.RefreshLabel()
		end), enabled, labelOn)
	Checkbox("HIDE_TOOLTIP", L.HIDE_TOOLTIP, L.HIDE_TOOLTIP_DESC, ns.DEFAULTS.hideUnitTooltip,
		function() return ns.db.hideUnitTooltip end,
		function(value) ns.db.hideUnitTooltip = value end)
	OneChoice("LABEL_ALERT", L.SECTION_THREAT, L.LABEL_ALERT_DESC,
		{ { "none", L.LABEL_ALERT_NONE }, { "red", L.LABEL_ALERT_RED }, { "sound", L.LABEL_ALERT_SOUND } },
		{ "label.threatAlert", "label.threatSound" },
		function(profile) return profile.label.threatAlert and (profile.label.threatSound and "sound" or "red") or "none" end,
		function(label, value)
			label.threatAlert = value ~= "none"
			if value ~= "none" then label.threatSound = value == "sound" end
			ns.RefreshLabel()
		end)

	StylesLink()

	Header(L.SECTION_HIGHLIGHTS)
	LabelCheckbox("highlight", L.LABEL_HIGHLIGHT, L.LABEL_HIGHLIGHT_DESC)
	LabelCheckbox("highlightQuest", L.LABEL_HIGHLIGHT_QUEST, L.LABEL_HIGHLIGHT_QUEST_DESC)
	LabelCheckbox("highlightRelations", L.LABEL_HIGHLIGHT_RELATIONS, L.LABEL_HIGHLIGHT_RELATIONS_DESC)
	LabelCheckbox("highlightRank", L.LABEL_HIGHLIGHT_RANK, L.LABEL_HIGHLIGHT_RANK_DESC)

	-- Folded: where exactly, then each line of what it says.
	Header(L.SECTION_POSITION, { advanced = true })
	Under(Slider("LABEL_OFFSET", L.LABEL_OFFSET, "label.offset", "%d"), enabled, labelOn)
	Under(TableCheckbox("label", "allHeads", L.LABEL_ALL_HEADS, L.LABEL_ALL_HEADS_DESC, function()
		ns.Apply()
		ns.RefreshPlates()
	end), enabled, labelOn)
	Under(LabelCheckbox("worldOnly", L.LABEL_WORLD_ONLY, L.LABEL_WORLD_ONLY_DESC), enabled, labelOn)
	Under(LabelCheckbox("stickyTarget", L.LABEL_STICKY_TARGET, L.LABEL_STICKY_TARGET_DESC), enabled, labelOn)

	Header(L.PLAYERS, { advanced = true })
	ContentCheckbox("showRace", L.LABEL_RACE)
	ContentCheckbox("showClass", L.LABEL_CLASS)
	ContentCheckbox("showSpec", L.LABEL_SPEC, L.LABEL_SPEC_DESC)
	ContentCheckbox("shiftDetails", L.LABEL_DETAILS, L.LABEL_DETAILS_DESC)
	ContentCheckbox("showGuild", L.LABEL_GUILD)
	local faction = ContentCheckbox("showFaction", L.LABEL_FACTION)
	Under(ContentCheckbox("showNPCFaction", L.LABEL_NPC_FACTION, L.LABEL_NPC_FACTION_DESC), faction, IsOn("label", "showFaction"))
	ContentCheckbox("showStatus", L.LABEL_STATUS, L.LABEL_STATUS_DESC)

	Header(L.SECTION_CREATURES, { advanced = true })
	ContentCheckbox("showCreatureType", L.LABEL_CREATURE_TYPE, L.LABEL_CREATURE_TYPE_DESC)
	ContentCheckbox("showClassification", L.LABEL_CLASSIFICATION, L.LABEL_CLASSIFICATION_DESC)
	ContentCheckbox("showNPCRole", L.LABEL_NPC_ROLE, L.LABEL_NPC_ROLE_DESC)
	ContentCheckbox("showReputation", L.LABEL_REPUTATION, L.LABEL_REPUTATION_DESC)
	ContentCheckbox("showTameable", L.LABEL_TAMEABLE, L.LABEL_TAMEABLE_DESC)
	ContentCheckbox("untagged", L.LABEL_UNTAGGED, L.LABEL_UNTAGGED_DESC)

	Header(L.SECTION_EVERYONE, { advanced = true })
	local level = ContentCheckbox("showLevel", L.LABEL_LEVEL)
	Under(ContentCheckbox("showDifficulty", L.LABEL_DIFFICULTY, L.LABEL_DIFFICULTY_DESC), level, IsOn("label", "showLevel"))
	ContentCheckbox("showXP", L.LABEL_XP, L.LABEL_XP_DESC)
	ContentCheckbox("showPortrait", L.LABEL_PORTRAIT, L.LABEL_PORTRAIT_DESC)
	ContentCheckbox("showHealth", L.LABEL_HEALTH, L.LABEL_HEALTH_DESC)
	ContentCheckbox("showPower", L.LABEL_POWER, L.LABEL_POWER_DESC)
	ContentCheckbox("showTarget", L.LABEL_TARGET, L.LABEL_TARGET_DESC)
	ContentCheckbox("showCasts", L.LABEL_CASTS, L.LABEL_CASTS_DESC)

	Header(L.SECTION_ACTIONS, { advanced = true })
	ContentCheckbox("showProfessions", L.LABEL_PROFESSIONS, L.LABEL_PROFESSIONS_DESC)
	ContentCheckbox("showLoot", L.LABEL_LOOT, L.LABEL_LOOT_DESC)
	ContentCheckbox("showObjects", L.LABEL_OBJECTS, L.LABEL_OBJECTS_DESC)
	ContentCheckbox("showQuests", L.LABEL_QUESTS, L.LABEL_QUESTS_DESC)

	Header(L.SECTION_RP, { advanced = true })
	TableCheckbox("rp", "leaveCard", L.RP_LEAVE_CARD, L.RP_LEAVE_CARD_DESC, ns.RefreshLabel)
	TableCheckbox("rp", "useName", L.RP_NAME, L.RP_NAME_DESC, ns.RefreshLabel)
	TableCheckbox("rp", "showTitle", L.RP_TITLE, nil, ns.RefreshLabel)
	TableCheckbox("rp", "showStatus", L.RP_STATUS, L.RP_STATUS_DESC, ns.RefreshLabel)
end

-- The game's tooltips: Wanderer's look, the lines added on items; on the portraits (folded).
local function TooltipsPage()
	Page(L.PAGE_TOOLTIPS, "tooltips", "screen")
	page.preview = "tooltips" -- (its live sample: PreviewKinds.lua)
	-- (their look: on the Styles page; the game's own follow the game's place)
	Needs(TableCheckbox("tooltips", "cursor", L.TOOLTIPS_CURSOR, L.TOOLTIPS_CURSOR_DESC), IsOn("tooltips", "enabled"),
		L.STYLES_TIPS .. " · " .. L.LOOK_WANDERER)
	StylesLink()

	Header(L.SECTION_TOOLTIP_LINES)
	TableCheckbox("tooltips", "sellPrice", L.TOOLTIPS_SELL_PRICE, L.TOOLTIPS_SELL_PRICE_DESC)
	TableCheckbox("tooltips", "reagents", L.TOOLTIPS_REAGENTS, L.TOOLTIPS_REAGENTS_DESC)
	TableCheckbox("tooltips", "verdict", L.VERDICT_OPTION, L.VERDICT_OPTION_DESC)
	TableCheckbox("tooltips", "fresh", L.FRESH_OPTION, L.FRESH_OPTION_DESC, ns.RefreshFresh)
	-- (Pawn there: it alone judges the items, the scales with it)
	local upgrade = TableCheckbox("tooltips", "upgrade", L.TOOLTIPS_UPGRADE, L.TOOLTIPS_UPGRADE_DESC, ns.ComparisonChanged)
	Under(Button(L.WEIGHTS_OPEN, L.WEIGHTS_OPEN_BUTTON, L.WEIGHTS_OPEN_DESC, function()
		CloseSettings()
		ns.ToggleWeights()
	end), upgrade, IsOn("tooltips", "upgrade"))
	Under(TableCheckbox("tooltips", "calculatedWeights", L.CALC_USE, L.CALC_USE_DESC, function()
		ns.ComparisonChanged()
		ns.RefreshWeights()
	end), upgrade, IsOn("tooltips", "upgrade"))
	Under(Button(L.UPGRADE_IMPORT, L.IMPORT, L.UPGRADE_IMPORT_DESC, ns.AskImportScale),
		upgrade, IsOn("tooltips", "upgrade"))

	Header(L.SECTION_TOOLTIP_LABEL, { advanced = true })
	LabelCheckbox("ownPortrait", L.LABEL_OWN_PORTRAIT, L.LABEL_OWN_PORTRAIT_DESC)
	Checkbox("HIDE_TARGET_TOOLTIP", L.HIDE_TARGET_TOOLTIP, L.HIDE_TARGET_TOOLTIP_DESC, true,
		function() return ns.db.hideTargetTooltip end,
		function(value) ns.db.hideTargetTooltip = value end)
end

-- The screen: the game's windows; the minimap; the fade when calm; a new level's card (folded).
local function InterfacePage()
	Page(L.PAGE_INTERFACE, "interface", "screen")
	Header(L.SECTION_GAME_WINDOWS)
	local moveFrames = TableCheckbox("world", "moveFrames", L.MOVE_FRAMES, L.MOVE_FRAMES_DESC, ns.RefreshGameFrames)
	moveFrames.descPad = L.MOVE_FRAMES_DESC_PAD -- (dragging is the mouse's)
	TableCheckbox("world", "hideTalkingHead", L.WORLD_TALKING_HEAD, L.WORLD_TALKING_HEAD_DESC)
	TableCheckbox("world", "filterErrors", L.WORLD_ERRORS, L.WORLD_ERRORS_DESC, ns.RefreshScreen)

	Header(L.SECTION_MINIMAP_TRACKER)
	StylesLink()
	TableCheckbox("world", "gatherIcons", L.GATHER_ICONS, L.GATHER_ICONS_DESC, ns.RefreshIcons)
	TableCheckbox("world", "layer", L.LAYER_OPTION, L.LAYER_OPTION_DESC, function() ns.RefreshLayer() end)

	Header(L.SECTION_BARS_NOTICES, { advanced = true })
	-- (the card of a new level, and a look at it without waiting for one)
	local levelCard = TableCheckbox("world", "levelCard", L.LEVEL_CARD_OPTION, L.LEVEL_CARD_OPTION_DESC, ns.RefreshLevelCard)
	Under(Button(L.LEVEL_CARD_OPTION, L.LEVEL_CARD_SHOW, L.LEVEL_CARD_SHOW_DESC, function()
		CloseSettings()
		ns.ShowLevelCard(true)
	end), levelCard, IsOn("world", "levelCard"))
	-- One choice for the fade (never, when calm, out of a fight), written in its two settings (cinema.enabled,
	-- cinema.combatOnly: the ways to play and the profiles by place keep them); opacity and delay under it.
	Header(L.SECTION_FADE)
	local fadeChoices = {}
	for _, key in ipairs(ns.FADE_CHOICES) do fadeChoices[#fadeChoices + 1] = { key, L["CINEMA_MODE_" .. key:upper()] } end
	local fade = Dropdown("CINEMA_MODE", L.CINEMA_MODE, L.CINEMA_MODE_DESC, "none", fadeChoices,
		function() return ns.FadeMode() end, function(value) ns.SetFadeMode(value) end)
	Composite("CINEMA_MODE", ns.FadeMode, { "cinema.enabled", "cinema.combatOnly" })
	local fading = function() return ns.db and ns.FadeMode() ~= "none" end
	Under(Slider("CINEMA_ALPHA", L.CINEMA_ALPHA, "cinema.alpha", "%d %%"), fade, fading)
	Under(Slider("CINEMA_DELAY", L.CINEMA_DELAY, "cinema.delay", "%d s"), fade, fading)

end

-- The signs in the world: herbs, veins, quest objects and chests near you, then the look of the sign.
local function SignalsPage()
	Page(L.PAGE_SIGNALS, "signals", "world")
	Header(L.SIGNALS_WHAT)
	local nodes = TableCheckbox("sparkles", "nodes", L.SPARKLE_NODES, L.SPARKLE_NODES_DESC, ns.RefreshSparkles)
	Under(TableCheckbox("sparkles", "questObjects", L.SPARKLE_QUEST_OBJECTS, L.SPARKLE_QUEST_OBJECTS_DESC,
		ns.RefreshSparkles), nodes, IsOn("sparkles", "nodes"))
	-- (chests, the look, its colour and size, where it stays off, the names left aside: 2026-12-20)
	local marking = function() return ns.db and (ns.db.sparkles.nodes or ns.db.sparkles.questObjects) and true or false end
	Under(TableCheckbox("sparkles", "chests", L.SPARKLE_CHESTS, L.SPARKLE_CHESTS_DESC, ns.RefreshSparkles), nodes, marking)
	TableCheckbox("world", "lootSparkle", L.LOOT_SPARKLE, L.LOOT_SPARKLE_DESC, ns.Apply)
	TableCheckbox("world", "navigation", L.NAV_MARKER, L.NAV_MARKER_DESC, ns.Apply)

	Header(L.SECTION_LOOK)
	local styles = {}
	for _, key in ipairs(ns.SPARKLE_STYLES) do styles[#styles + 1] = { key, L["SPARKLE_STYLE_" .. key:upper()] } end
	Under(Dropdown("SPARKLE_STYLE", L.SPARKLE_STYLE, L.SPARKLE_STYLE_DESC, ns.DEFAULTS.sparkles.style, styles,
		function() return ns.db.sparkles.style or ns.DEFAULTS.sparkles.style end,
		function(value)
			ns.db.sparkles.style = value
			ns.RefreshSparkles()
		end), nodes, marking)
	Under(TableCheckbox("sparkles", "colorByKind", L.SPARKLE_COLOR_BY_KIND, L.SPARKLE_COLOR_BY_KIND_DESC, ns.RefreshSparkles),
		nodes, marking)
	Under(Slider("SPARKLE_SIZE", L.SPARKLE_SIZE, "sparkles.size", "%d %%", ns.RefreshSparkles), nodes, marking)
	Under(TableCheckbox("sparkles", "hideInInstance", L.SPARKLE_HIDE_IN_INSTANCE, L.SPARKLE_HIDE_IN_INSTANCE_DESC,
		ns.RefreshSparkles), nodes, marking)
	Under(Button(L.SPARKLE_IGNORED, L.SPARKLE_FORGET, L.SPARKLE_FORGET_DESC, function()
		local count = ns.SparkleIgnoredCount()
		ns.ChangeEverywhere(function() ns.db.sparkles.ignore = {} end)
		ns.RefreshSparkles()
		ns.Tell(L.SPARKLE_FORGOTTEN:format(count))
	end), nodes, marking)
end

-- The game's picture settings (Image.lua declares its rows).
local function ImagePage()
	Page(L.PAGE_IMAGE, "image", "screen")
	ns.ImageRows(AddRow, Header)
end

-- The unit frames (UnitFrames.lua, Portraits.lua): the switch, what the game decides, the three looks; the bars,
-- the portraits; frame by frame and the rarer touches (folded). Every choice in view, the preview beside it.
local function UnitFramesPage()
	Page(L.PAGE_UNIT_FRAMES, "unitframes", "screen")
	page.preview = "unitframes"
	local function Apply() ns.ApplyUnitFrames() end
	local switch = TableCheckbox("unitFrames", "enabled", L.UF_ENABLE, L.UF_ENABLE_DESC, Apply)
	local on = IsOn("unitFrames", "enabled")
	AddRow({ kind = "block", build = function(canvas) return ns.UnitFramesGameCard(canvas) end })
	AddRow({ kind = "block", build = function(canvas) return ns.UnitFramesPresetBlock(canvas) end })
	-- A row of choices (every one in view) for a setting of the look; under the switch.
	local function Choice(field, label, desc, list)
		local variable = "UF_" .. field:upper()
		local choices = function()
			local made = {}
			for _, value in ipairs(type(list) == "function" and list() or list) do
				made[#made + 1] = { value, L["UF_" .. field:upper() .. "_" .. value:upper()] }
			end
			return made
		end
		local row = Dropdown(variable, label, desc, ns.DEFAULTS.unitFrames[field], choices,
			function() return ns.db.unitFrames[field] end,
			function(value)
				ns.db.unitFrames[field] = value
				Apply()
			end)
		ns.OPTION_WORDS.paths["unitFrames." .. field] = ns.OPTION_WORDS.variables[variable]
		return Under(row, switch, on)
	end
	local function Health()
		local list = {}
		for _, value in ipairs(ns.UF_CHOICES.health) do
			-- (the gradient only where the game colours a hidden health itself)
			if value ~= "gradient" or ns.UnitFramesGradient() or ns.db.unitFrames.health == "gradient" then list[#list + 1] = value end
		end
		return list
	end

	Header(L.UF_SECTION_BARS)
	Choice("health", L.UF_HEALTH, L.UF_HEALTH_DESC, Health)
	Choice("texture", L.UF_TEXTURE, L.UF_TEXTURE_DESC, ns.UF_CHOICES.texture)
	Choice("ground", L.UF_GROUND, L.UF_GROUND_DESC, ns.UF_CHOICES.ground)
	Choice("power", L.UF_POWER, L.UF_POWER_DESC, ns.UF_CHOICES.power)
	Choice("art", L.UF_ART, L.UF_ART_DESC, ns.UF_CHOICES.art)
	Choice("texts", L.UF_TEXTS, L.UF_TEXTS_DESC, ns.UF_CHOICES.texts)
	-- (the block's thickness: Ink lines only, where the bars are Wanderer's)
	local thickness = Choice("thickness", L.UF_THICKNESS, L.UF_THICKNESS_DESC, ns.UF_CHOICES.thickness)
	thickness.isOn = function() return ns.db.unitFrames.enabled and ns.db.unitFrames.art == "lines" end
	Under(TableCheckbox("unitFrames", "lowHealth", L.UF_LOW_HEALTH, L.UF_LOW_HEALTH_DESC, Apply), switch, on)
	local castInBlock = TableCheckbox("unitFrames", "castInBlock", L.UF_CAST_IN_BLOCK, L.UF_CAST_IN_BLOCK_DESC, Apply)
	castInBlock.isOn = function() return ns.db.unitFrames.enabled and ns.db.unitFrames.art == "lines" end
	castInBlock.parent = switch
	-- (the raid style frames' resource bars: the game's own two options, read and written there, with the look or not)
	if ns.GroupPower() then
		AddRow({ kind = "dropdown", label = L.UF_GROUP_POWER, desc = L.UF_GROUP_POWER_DESC,
			choices = { { "all", L.UF_GROUP_POWER_ALL }, { "healers", L.UF_GROUP_POWER_HEALERS }, { "off", L.UF_GROUP_POWER_OFF } },
			get = ns.GroupPower, set = ns.SetGroupPower })
	end

	Header(L.UF_SECTION_PORTRAITS)
	Choice("ring", L.UF_RING, L.UF_RING_DESC, ns.UF_CHOICES.ring)
	Choice("badge", L.UF_BADGE, L.UF_BADGE_DESC, ns.UF_CHOICES.badge)
	Choice("iconStyle", L.UF_ICONSTYLE, L.UF_ICONSTYLE_DESC, ns.UF_CHOICES.iconStyle)
	Under(TableCheckbox("unitFrames", "greyDead", L.UF_GREY_DEAD, L.UF_GREY_DEAD_DESC, Apply), switch, on)

	-- The class assistant (ClassAssist.lua): with Wanderer's frames or the game's, so under no switch of theirs.
	Header(L.ASSIST_SECTION)
	local function Assist() if ns.RefreshClassAssist then ns.RefreshClassAssist() end end
	local assist = TableCheckbox("classAssist", "enabled", L.ASSIST_ENABLE, L.ASSIST_ENABLE_DESC, Assist)
	Under(TableCheckbox("classAssist", "sparks", L.ASSIST_SPARKS, L.ASSIST_SPARKS_DESC, Assist), assist, IsOn("classAssist", "enabled"))
	Under(TableCheckbox("classAssist", "druidMana", L.ASSIST_DRUID_MANA, L.ASSIST_DRUID_MANA_DESC, Assist), assist, IsOn("classAssist", "enabled"))

	-- Folded: what each portrait shows, frame by frame; which frames; the rarer touches.
	Header(L.UF_SECTION_SHOWS, { advanced = true })
	for _, key in ipairs(ns.UF_SHOWS) do
		local variable = "UF_SHOW_" .. key:upper()
		local choices = {}
		for _, value in ipairs(ns.UF_CHOICES.show) do choices[#choices + 1] = { value, L["UF_SHOW_" .. value:upper()] } end
		local row = Dropdown(variable, L["UF_SHOW_ROW_" .. key:upper()], key == "party" and L.UF_SHOW_PARTY_DESC or L.UF_SHOW_DESC,
			"game", choices,
			function() return ns.db.unitFrames.show[key] end,
			function(value)
				ns.db.unitFrames.show[key] = value
				Apply()
			end)
		ns.OPTION_WORDS.paths["unitFrames.show." .. key] = ns.OPTION_WORDS.variables[variable]
		Under(row, switch, on)
	end
	Header(L.UF_SECTION_FRAMES, { advanced = true })
	for _, key in ipairs(ns.UF_FRAMES) do
		local variable = "UF_FRAME_" .. key:upper()
		local row = Checkbox(variable, L["UF_FRAME_" .. key:upper()], key == "group" and L.UF_FRAME_GROUP_DESC or nil, true,
			function() return ns.db.unitFrames.frames[key] ~= false end,
			function(value)
				ns.db.unitFrames.frames[key] = value and true or false
				Apply()
			end)
		ns.OPTION_WORDS.paths["unitFrames.frames." .. key] = ns.OPTION_WORDS.variables[variable]
		Under(row, switch, on)
	end
	Header(L.UF_SECTION_TOUCHES, { advanced = true })
	Under(TableCheckbox("unitFrames", "shortNumbers", L.UF_SHORT_NUMBERS, L.UF_SHORT_NUMBERS_DESC, Apply), switch, on)
	Under(TableCheckbox("unitFrames", "quarterMarks", L.UF_QUARTER_MARKS, L.UF_QUARTER_MARKS_DESC, Apply), switch, on)
	Under(TableCheckbox("unitFrames", "wanderer", L.UF_FOLLOW, L.UF_FOLLOW_DESC, Apply), switch, on)
end

-- The action bars: which ones, their slots, and the Edit Mode layouts that place them.
local function ActionBarsPage()
	Page(L.PAGE_ACTION_BARS, "bars", "screen")
	page.preview = "bars" -- (its live sample: PreviewKinds.lua)
	-- (a first section named as the page: no title of its own)
	Header(L.PAGE_ACTION_BARS)
	-- Which bars show, the bars locked, the cooldowns' numbers: the game's own settings of its Action Bars page, here
	-- as the same boxes (in the game's own words), so nothing sends you to the game's options. Each character's, kept
	-- by the game; nothing written in Wanderer's profile.
	local function GameText(name, fallback) return rawget(_G, name) or fallback end
	for bar = 2, 8 do
		AddRow({ kind = "check", label = GameText("OPTION_SHOW_ACTION_BAR", "%d"):format(bar),
			desc = GameText("OPTION_SHOW_ACTION_BAR" .. bar .. "_TOOLTIP", nil),
			get = function() return ns.ActionBarShown(bar - 1) end,
			set = function(value) ns.SetActionBarShown(bar - 1, value) end,
			hidden = function() return ns.ActionBarsForced() end })
	end
	local function CVarOn(name) return ns.Util.Safe(GetCVarBool, name) and true or false end
	local function SetCVarOn(name, value)
		local set = (C_CVar and C_CVar.SetCVar) or SetCVar
		if set then pcall(set, name, value and "1" or "0") end
	end
	local lock = AddRow({ kind = "check", label = GameText("LOCK_ACTIONBAR_TEXT", ""), desc = GameText("OPTION_TOOLTIP_LOCK_ACTIONBAR", nil),
		get = function() return CVarOn("lockActionBars") end, set = function(value) SetCVarOn("lockActionBars", value) end })
	-- (the key that still picks a spell up from a locked bar)
	local PICKUP = { { "SHIFT", GameText("SHIFT_KEY", "SHIFT") }, { "CTRL", GameText("CTRL_KEY", "CTRL") },
		{ "ALT", GameText("ALT_KEY", "ALT") }, { "NONE", GameText("NONE_KEY", "NONE") } }
	Under(AddRow({ kind = "dropdown", label = GameText("PICKUP_ACTION_KEY_TEXT", ""), desc = GameText("OPTION_TOOLTIP_PICKUP_ACTION_KEY_TEXT", nil),
		choices = PICKUP,
		get = function() return (GetModifiedClick and ns.Util.Safe(GetModifiedClick, "PICKUPACTION")) or "SHIFT" end,
		set = function(value)
			if not SetModifiedClick then return end
			pcall(SetModifiedClick, "PICKUPACTION", value)
			if SaveBindings and GetCurrentBindingSet then pcall(SaveBindings, GetCurrentBindingSet()) end
		end }), lock, function() return CVarOn("lockActionBars") end)
	AddRow({ kind = "check", label = GameText("COUNTDOWN_FOR_COOLDOWNS_TEXT", ""), desc = GameText("OPTION_TOOLTIP_COUNTDOWN_FOR_COOLDOWNS", nil),
		get = function() return CVarOn("countdownForCooldowns") end, set = function(value) SetCVarOn("countdownForCooldowns", value) end })
	-- (Wanderer's fade dims the bars out of combat: said here, its setting one click away)
	AddRow({ kind = "button", label = L.BARS_FADE, desc = L.BARS_FADE_DESC,
		text = function()
			local fade = ns.BarsFade and ns.BarsFade()
			return fade == "combat" and L.BARS_FADE_COMBAT or fade == "calm" and L.BARS_FADE_CALM or L.BARS_FADE_NONE
		end,
		onClick = function() ns.OpenOptions("interface") end })

	-- (a shaman's: the game's bar of totem shortcuts, which its Edit Mode cannot hide)
	local _, class = UnitClass("player")
	if class == "SHAMAN" then TableCheckbox("bars", "hideTotems", L.BARS_HIDE_TOTEMS, L.BARS_HIDE_TOTEMS_DESC, ns.RefreshTotemBar) end

	Header(L.SECTION_SLOTS)
	Slider("BARS_BORDER", L.BARS_BORDER, "bars.border", "%d %%", ns.RefreshBarSlots)
	Slider("BARS_BACKGROUND", L.BARS_BACKGROUND, "bars.background", "%d %%", ns.RefreshBarSlots)

	Header(L.SECTION_LAYOUT)
	Button(L.LAYOUT_STACKED_OPTION, L.LAYOUT_MAKE_BUTTON, L.LAYOUT_STACKED_DESC, function() ns.MakeLayout("stacked") end)
	Button(L.LAYOUT_CLEAN_OPTION, L.LAYOUT_MAKE_BUTTON, L.LAYOUT_CLEAN_DESC, function() ns.MakeLayout("clean") end)
	Button(L.LAYOUT_BLIZZARD_OPTION, L.LAYOUT_MAKE_BUTTON, L.LAYOUT_BLIZZARD_DESC, function() ns.MakeLayout("blizzard") end)
	Dropdown("EDIT_LAYOUT", L.EDIT_LAYOUT, L.EDIT_LAYOUT_DESC, "",
		function()
			local list = { { "", L.EDIT_LAYOUT_KEEP } }
			for _, name in ipairs(ns.EditModeLayouts()) do list[#list + 1] = { name, name } end
			return list
		end,
		function() return ns.db.world.editLayout end,
		function(value)
			ns.db.world.editLayout = value
			ns.ApplyEditLayout()
		end)
end

-- Conversations: the scenes and the reading window, the quests in them.
local function ConversationsPage()
	Page(L.PAGE_CONVERSATIONS, "conversations", "world")
	page.preview = "scene" -- (its live sample: PreviewKinds.lua)
	-- (Spoken installed: the scenes follow its voice, said where the scenes are switched on)
	local spoken = ns.SpokenLoaded and ns.SpokenLoaded()
	local sceneDesc = spoken and (L.SCENE_ENABLE_DESC .. "\n\n" .. L.SCENE_SPOKEN_HINT) or L.SCENE_ENABLE_DESC
	local scene = TableCheckbox("scene", "enabled", L.SCENE_ENABLE, sceneDesc, ns.RefreshScene)
	scene.descPad = spoken and (L.SCENE_ENABLE_DESC_PAD .. "\n\n" .. L.SCENE_SPOKEN_HINT) or L.SCENE_ENABLE_DESC_PAD
	Under(Slider("SCENE_TEXT_SIZE", L.SCENE_TEXT_SIZE, "scene.textSize", "%d"), scene, IsOn("scene", "enabled"))
	Under(Slider("SCENE_BG_OPACITY", L.SCENE_BG_OPACITY, "scene.bgOpacity", "%d %%", ns.RefreshScene), scene,
		IsOn("scene", "enabled"))
	TableCheckbox("scene", "hush", L.SCENE_HUSH, L.SCENE_HUSH_DESC)
	TableCheckbox("scene", "reader", L.SCENE_READER, L.SCENE_READER_DESC, ns.RefreshReader)
	StylesLink()
	local camera = OneChoice("SCENE_CAMERA", L.SCENE_CAMERA_MODE, L.SCENE_CAMERA_MODE_DESC,
		{ { "still", L.SCENE_CAMERA_STILL }, { "near", L.SCENE_CAMERA_NEAR }, { "frame", L.SCENE_CAMERA_FRAMED } },
		{ "scene.camera", "scene.cameraFrame" },
		function(profile) return profile.scene.camera and (profile.scene.cameraFrame and "frame" or "near") or "still" end,
		function(settings, value)
			settings.camera = value ~= "still"
			if value ~= "still" then settings.cameraFrame = value == "frame" end
		end)
	Under(TableCheckbox("scene", "cameraShops", L.SCENE_CAMERA_SHOPS, L.SCENE_CAMERA_SHOPS_DESC),
		camera, IsOn("scene", "camera"))
	Under(TableCheckbox("scene", "cameraSide", L.SCENE_CAMERA_SIDE, L.SCENE_CAMERA_SIDE_DESC,
		function() ns.root.experimentalRefused = nil end),
		camera, IsOn("scene", "camera"))

	Header(L.QUESTS)
	TableCheckbox("quest", "tags", L.QUEST_TAGS, L.QUEST_TAGS_DESC)
	TableCheckbox("quest", "bestReward", L.QUEST_BEST_REWARD, L.QUEST_BEST_REWARD_DESC)
	AutomationsLink()
end

-- Immersion: travels, photos, the away ambiance, the camera, the emotes; gestures; the sounds (folded).
local function ImmersionPage()
	Page(L.PAGE_IMMERSION, "immersion", "world")
	-- (a module naming the flight itself, the Maps module: the card's title is its, the fade and the camera stay)
	local travel = Yield(TableCheckbox("travel", "enabled", L.TRAVEL_ENABLE, L.TRAVEL_ENABLE_DESC,
		function() ns.RefreshCurtain() end), "flightCard", true)
	travel.descPad = L.TRAVEL_ENABLE_DESC_PAD
	Under(TableCheckbox("travel", "camera", L.TRAVEL_CAMERA, L.TRAVEL_CAMERA_DESC), travel,
		IsOn("travel", "enabled"))
	Under(TableCheckbox("travel", "cinemaButton", L.TRAVEL_CINEMA_BUTTON, L.TRAVEL_CINEMA_DESC, function() ns.RefreshTravelCam() end), travel,
		IsOn("travel", "enabled"))
	local away = TableCheckbox("away", "enabled", L.AWAY_ENABLE, L.AWAY_ENABLE_DESC, ns.RefreshAway)
	Under(Dropdown("AWAY_STYLE", L.AWAY_STYLE, L.AWAY_STYLE_DESC, "hearth",
		function()
			local list = {}
			for _, key in ipairs(ns.AWAY_STYLES) do list[#list + 1] = { key, L["AWAY_STYLE_" .. key:upper()] } end
			return list
		end,
		function() return ns.db.away.style end,
		function(value)
			ns.db.away.style = value
			ns.RefreshAway()
		end), away, IsOn("away", "enabled"))
	Button(L.AWAY_TRY, L.AWAY_TRY_BUTTON, L.AWAY_TRY_DESC, function()
		CloseSettings()
		ns.GoAway()
	end)
	local photo = Button(L.PHOTO, L.PHOTO_BUTTON, L.PHOTO_DESC, function()
		CloseSettings()
		ns.TogglePhotoMode()
	end)
	photo.descPad = L.PHOTO_DESC_PAD
	TableCheckbox("world", "actionCam", L.WORLD_ACTION_CAM, L.WORLD_ACTION_CAM_DESC, ns.RefreshAll)
	TableCheckbox("world", "calmMotion", L.WORLD_CALM_MOTION, L.WORLD_CALM_MOTION_DESC)
	local emotes = TableCheckbox("emotes", "enabled", L.EMOTES_BAR, L.EMOTES_BAR_DESC, ns.RefreshEmotes)
	emotes.descPad = L.EMOTES_BAR_DESC_PAD

	Header(L.SECTION_GESTURES)
	TableCheckbox("gestures", "sitAtFire", L.GESTURES_SIT_FIRE, L.GESTURES_SIT_FIRE_DESC).descPad = L.GESTURES_SIT_FIRE_DESC_PAD
	TableCheckbox("gestures", "read", L.GESTURES_READ, L.GESTURES_READ_DESC)
	TableCheckbox("gestures", "levelUp", L.GESTURES_LEVEL, L.GESTURES_LEVEL_DESC)
	TableCheckbox("gestures", "greet", L.GESTURES_GREET, L.GESTURES_GREET_DESC)

	Header(L.SECTION_SOUNDS, { advanced = true })
	local sounds = TableCheckbox("sounds", "enabled", L.SOUNDS_ENABLE, L.SOUNDS_ENABLE_DESC, ns.RefreshSounds)
	Under(Button(L.SOUNDS_LIST, L.SOUNDS_LIST_BUTTON, L.SOUNDS_LIST_DESC, function() ns.EditSounds() end),
		sounds, IsOn("sounds", "enabled"))
end

-- Fishing and the trades' progress: at the end of the Professions module's page, or with the every day's when it is off.
local function Crafts()
	local home, trades
	for _, each in ipairs(ns.SETTINGS_PAGES) do
		if each.key == "practical" then home = each elseif each.key == "module:professions" then trades = each end
	end
	page = trades or home
	pageName = page.name
	local first = #page.rows + 1
	Header(L.CRAFTS_FISHING)
	TableCheckbox("fishing", "doubleClick", L.FISHING_DOUBLE_CLICK, L.FISHING_DOUBLE_CLICK_DESC).descPad = L.FISHING_DOUBLE_CLICK_DESC_PAD
	TableCheckbox("fishing", "tell", L.FISHING_TELL, L.FISHING_TELL_DESC)
	TableCheckbox("fishing", "splash", L.FISHING_SPLASH, L.FISHING_SPLASH_DESC)
	TableCheckbox("crafts", "gatherReach", L.CRAFTS_GATHER_REACH, L.CRAFTS_GATHER_REACH_DESC)
	TableCheckbox("crafts", "ceiling", L.CRAFTS_CEILING, L.CRAFTS_CEILING_DESC)
	TableCheckbox("crafts", "skillUps", L.CRAFTS_SKILL_UPS, L.CRAFTS_SKILL_UPS_DESC)
	if trades then return end
	-- (declared last: set before the folded rows)
	local made = {}
	while page.rows[first] do made[#made + 1] = table.remove(page.rows, first) end
	for index, row in ipairs(made) do table.insert(page.rows, home.craftsAt + index - 1, row) end
end

-- Every day: merchants and trainers; loot; the reminders and the errors (folded).
local function PracticalPage()
	Page(L.PAGE_PRACTICAL, "practical", "character")
	page.preview = "loot" -- (its live sample: PreviewKinds.lua)
	-- Wanderer's merchant window (MerchantWindow.lua); off: the game's own, the automations below still there.
	TableCheckbox("merchant", "window", L.MERCHANT_WINDOW, L.MERCHANT_WINDOW_DESC, function() ns.RefreshMerchantWindow() end)
	TableCheckbox("merchant", "repairReminder", L.REPAIR_REMINDER, L.REPAIR_REMINDER_DESC)
	TableCheckbox("world", "townCard", L.TOWN_CARD, L.TOWN_CARD_DESC)
	TableCheckbox("merchant", "provisions", L.PROVISIONS_OPTION, L.PROVISIONS_OPTION_DESC, ns.RefreshProvisions)
	-- (a module showing the trainers in its own window, the Training module: its buttons buy there)
	Yield(TableCheckbox("trainer", "learnAll", L.TRAINER_LEARN_ALL_OPTION, L.TRAINER_LEARN_ALL_DESC, ns.RefreshTrainer), "trainerWindow")
	AutomationsLink()

	Header(L.SECTION_LOOT)
	TableCheckbox("loot", "fast", L.LOOT_FAST, L.LOOT_FAST_DESC)
	-- Wanderer's loot window and the group's rolls (LootWindow.lua, LootRolls.lua).
	TableCheckbox("loot", "window", L.LOOT_WINDOW, L.LOOT_WINDOW_DESC, function() ns.RefreshLootWindow() end)
	TableCheckbox("loot", "rolls", L.ROLLS_WINDOW, L.ROLLS_WINDOW_DESC, function() ns.RefreshLootRolls() end)
	-- (your bags full: what could go; an item still of use sold or destroyed: said)
	TableCheckbox("world", "bagsFull", L.ROOM_OPTION, L.ROOM_OPTION_DESC)
	TableCheckbox("world", "itemGuard", L.GUARD_OPTION, L.GUARD_OPTION_DESC)
	-- The loot feed (LootFeed.lua): what you pick up, one line each.
	local feed = TableCheckbox("loot", "feed", L.LOOT_FEED, L.LOOT_FEED_DESC, ns.RefreshLootFeed)
	feed.descPad = L.LOOT_FEED_DESC_PAD -- (without the mouse's Shift click)
	local feedOn = IsOn("loot", "feed")
	local qualities = {}
	for quality = 0, 4 do qualities[#qualities + 1] = { tostring(quality), L["LOOT_FEED_QUALITY_" .. quality] } end
	Under(Dropdown("LOOT_FEED_QUALITY", L.LOOT_FEED_QUALITY, L.LOOT_FEED_QUALITY_DESC, "1", qualities,
		function() return tostring(ns.db.loot.feedQuality) end,
		function(value) ns.db.loot.feedQuality = tonumber(value) or 1 end), feed, feedOn)
	Under(TableCheckbox("loot", "feedMoney", L.LOOT_FEED_MONEY, L.LOOT_FEED_MONEY_DESC), feed, feedOn)
	Under(TableCheckbox("loot", "feedReceived", L.LOOT_FEED_RECEIVED, L.LOOT_FEED_RECEIVED_DESC), feed, feedOn)
	Under(Slider("LOOT_FEED_TIME", L.LOOT_FEED_TIME, "loot.feedTime", "%d s"), feed, feedOn)
	-- (a few lines picked up as an example, at their place: LootFeed.lua)
	Under(Button(L.PREVIEW_TEST_LOOT, L.PREVIEW_TEST, L.PREVIEW_TEST_LOOT_DESC, function() ns.LootFeedTry() end), feed, feedOn)

	page.craftsAt = #page.rows + 1 -- (Crafts: here without the Professions module)

	-- The kinds of notices silenced for good on this character (a right click on one): taken back here; the
	-- reminders. One quiet section for both.
	Header(L.SECTION_NOTICES_REMINDERS, { advanced = true })
	AddRow({ kind = "button", label = L.NOTICES_SILENCED, desc = L.NOTICES_SILENCED_DESC, descPad = L.NOTICES_SILENCED_DESC_PAD,
		text = function() local count = #ns.SilencedNotices() return count > 0 and L.NOTICES_MANAGE:format(count) or L.NOTICES_NONE end,
		onClick = function(owner) ns.ShowSilencedNotices(owner) end, usable = function() return ns.SilencedNotices()[1] ~= nil end })
	Button(L.TODO_TITLE, L.OPEN, L.TODO_OPEN_DESC, function()
		CloseSettings()
		ns.ToggleTodo()
	end)
	Checkbox("TODO_AT_LOGIN", L.TODO_AT_LOGIN, L.TODO_AT_LOGIN_DESC, true,
		function() return not (ns.root and ns.Mine().todoAtLogin == false) end,
		function(value)
			-- (ticked: nil, the default)
			if value then ns.Mine().todoAtLogin = nil else ns.Mine().todoAtLogin = false end
		end)

	-- The Lua errors of every addon, to read and send.
	Header(L.ERRORS_TITLE, { advanced = true })
	local kept = TableCheckbox("errors", "on", L.ERRORS_ON, L.ERRORS_ON_DESC, ns.Apply)
	Under(TableCheckbox("errors", "notice", L.ERRORS_NOTICE, L.ERRORS_NOTICE_DESC, function() ns.Errors.Apply() ns.Apply() end), kept, IsOn("errors", "on"))
	Button(L.ERRORS_OPEN, L.OPEN, L.ERRORS_DESC, function() ns.Errors.Open() end)
end

-- In a group and in a fight: threat, the blessings to cast again, the dungeon's door; the damage meter; your
-- damage over time.
local function GroupPage()
	Page(L.PAGE_GROUP, "group", "people")
	TableCheckbox("threat", "number", L.THREAT_NUMBER, L.THREAT_NUMBER_DESC, function()
		ns.Apply()
		if ns.RefreshThreat then ns.RefreshThreat() end
	end)
	TableCheckbox("threat", "list", L.THREAT_LIST, L.THREAT_LIST_DESC, function()
		if ns.RefreshThreatList then ns.RefreshThreatList() end
	end)
	TableCheckbox("buffs", "remind", L.BUFF_REMIND, L.BUFF_REMIND_DESC)
	local supplies = TableCheckbox("buffs", "supplies", L.SUPPLIES, L.SUPPLIES_DESC)
	Under(Dropdown("BUFFS_SUPPLIESWHERE", L.SUPPLIES_WHERE, L.SUPPLIES_WHERE_DESC, "instances",
		{ { "instances", L.SUPPLIES_INSTANCES }, { "everywhere", L.SUPPLIES_EVERYWHERE } },
		function() return ns.db.buffs.suppliesWhere end,
		function(value) ns.db.buffs.suppliesWhere = value end), supplies, function() return ns.db.buffs.supplies end)
	TableCheckbox("world", "threshold", L.THRESHOLD, L.THRESHOLD_DESC)
	AutomationsLink()

	-- The game's damage meter: shown by profile (the dungeons' one: shown), text only is Wanderer's.
	Header(L.SECTION_METER)
	Dropdown("METER_SHOW", L.METER_SHOW, L.METER_SHOW_DESC, "own",
		{ { "own", L.METER_SHOW_OWN }, { "on", L.METER_SHOW_ON }, { "off", L.METER_SHOW_OFF } },
		function() return ns.db.meter.show end,
		function(value)
			ns.db.meter.show = value
			ns.Apply()
		end)
	StylesLink()

	Header(L.SECTION_DOTS)
	-- (where it shows, in one choice; the skull and the plus; each place by itself, folded)
	local function Places(name, label, desc, few, parts, refresh)
		local paths = { name .. ".enabled" }
		for _, part in ipairs(parts) do paths[#paths + 1] = name .. "." .. part end
		local function Chosen(profile)
			local settings, all, some = profile[name], true, true
			for _, part in ipairs(parts) do
				all = all and settings[part] and true or false
				some = some and (settings[part] and true or false) == (few[part] or false)
			end
			return all and "all" or some and "few" or "custom"
		end
		local function Read(profile) return profile[name].enabled and Chosen(profile) or "none" end
		local where = OneChoice(name:upper() .. "_WHERE", label, desc, function()
			local list = { { "none", L.WHERE_NONE }, { "few", few.words }, { "all", L.WHERE_ALL } }
			if ns.db and Chosen(ns.db) == "custom" then list[#list + 1] = { "custom", L.WELCOME_SUM_CUSTOM } end
			return list
		end, paths, Read, function(settings, value)
			settings.enabled = value ~= "none"
			-- (your own places are kept while it is off: chosen again, they come back as they were)
			if value ~= "none" and value ~= "custom" then for _, part in ipairs(parts) do settings[part] = value == "all" or few[part] or false end end
			refresh()
		end)
		local key = name:upper() .. "_MARK"
		Under(TableCheckbox(name, "mark", L[key], L[key .. "_DESC"], refresh), where, IsOn(name, "enabled"))
		return function()
			Header(L[name:upper() .. "_PLACES"], { advanced = true })
			for _, part in ipairs(parts) do
				key = name:upper() .. "_" .. part:upper()
				Under(TableCheckbox(name, part, L[key], L[key .. "_DESC"], refresh), where, IsOn(name, "enabled"))
			end
			-- (one line for all of them in "What you changed")
			Composite(name:upper() .. "_WHERE", function(profile) return Read(profile or ns.db) end, paths)
		end
	end
	local dots = Places("dots", L.DOTS_ENABLE, L.DOTS_ENABLE_DESC, { target = true, words = L.DOTS_TARGET }, { "target", "focus", "tot", "plates" }, ns.RefreshDots)
	local hots = Places("hots", L.HOTS_ENABLE, L.HOTS_ENABLE_DESC, { player = true, group = true, words = L.HOTS_FEW },
		{ "player", "group", "target", "plates" }, ns.RefreshHots)
	dots()
	hots()
end

-- Profiles: the one in use and its care, your characters; a profile by place; sharing.
local function ProfilesPage()
	Page(L.PAGE_PROFILES, "profiles", "wanderer")
	-- (the game's Defaults button: back to this character's own profile)
	Dropdown("PROFILE", L.PROFILE, L.PROFILE_DESC, (ns.root.ownProfile or {})[ns.CharacterKey()] or ns.profileName,
		function()
			local list = {}
			for _, name in ipairs(ns.ListProfiles()) do list[#list + 1] = { name, name } end
			return list
		end,
		function() return ns.profileName end,
		function(value) ns.SetProfile(value) end)
	Button(L.PROFILE_NEW, L.PROFILE_NEW_BUTTON, L.PROFILE_NEW_DESC, function()
		-- (a name already taken: a number after it, never another character's profile opened)
		ns.Skin.AskText(L.PROFILE_NEW_PROMPT, "", function(name) ns.SetProfile(UniqueName(name)) end)
	end)
	Button(L.PROFILE_COPY, L.COPY, L.PROFILE_COPY_DESC, function()
		-- (a name already taken: a number after it, never another profile written over)
		local source = ns.profileName
		ns.Skin.AskText(L.PROFILE_COPY_PROMPT, "", function(name) ns.CopyProfile(UniqueName(name), source) end)
	end)
	-- (a character's own profile is never deleted: greyed while it is the one in use)
	local delete = Button(L.PROFILE_DELETE, L.DELETE, L.PROFILE_DELETE_DESC, DeleteAsk)
	delete.usable = function() return ns.profileName ~= ns.OwnProfile() end
	Button(L.RESET_PROFILE, L.RESET_PROFILE_BUTTON, L.RESET_PROFILE_DESC, ns.AskResetProfile)
	Button(L.YOUR_CHARACTERS, L.OPEN, L.CHARACTERS_DESC, function()
		CloseSettings()
		ns.ToggleCharacters()
	end)

	-- A profile for each kind of place, switched by itself on arrival.
	Header(L.SECTION_PLACES)
	Button(L.PLACE_PROFILES_MAKE, L.PLACE_PROFILES_MAKE_BUTTON, L.PLACE_PROFILES_MAKE_DESC, function() ns.MakePlaceProfiles() end)
	for _, zone in ipairs(ns.ZONES) do
		Dropdown("PLACE_" .. zone:upper(), L["ZONE_" .. zone:upper()], L.PLACE_PROFILE_DESC, "",
			function()
				local list = { { "", L.PLACE_PROFILE_OWN } }
				for _, name in ipairs(ns.ListProfiles()) do list[#list + 1] = { name, name } end
				return list
			end,
			function() return ns.PlaceProfiles()[zone] or "" end,
			function(value)
				ns.PlaceProfiles()[zone] = value ~= "" and value or nil
				ns.UpdatePlaceProfile()
			end)
	end
	Header(L.SHARE)
	Button(L.PROFILE_EXPORT, L.PROFILE_EXPORT, L.PROFILE_EXPORT_DESC, function() ns.Skin.ShowCopy(L.PROFILE_EXPORT_PROMPT, ns.ExportProfile()) end)
	Button(L.PROFILE_IMPORT, L.PROFILE_IMPORT, L.PROFILE_IMPORT_DESC, ImportProfileAsk)
end

-- The game's settings ------------------------------------------------------------------

-- Its panel (Esc > Options > AddOns > Wanderer): one page saying where the settings are, a button opening them.
local function LauncherPage()
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory and CreateFrame) then return end
	local Skin = ns.Skin
	local frame = CreateFrame("Frame")
	local kicker = Skin.CreateKicker(frame, L.ADDON_TITLE)
	kicker:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -24)
	local title = Skin.CreateText(frame, "GameFontNormalHuge", ns.Skin.RGB("gold"))
	title:SetPoint("TOPLEFT", kicker, "BOTTOMLEFT", 0, -6)
	title:SetText(L.SETTINGS)
	local text = Skin.Text(frame, "GameTooltipText", "soft")
	text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -14)
	text:SetPoint("RIGHT", frame, "RIGHT", -40, 0)
	text:SetText(L.SETTINGS_LAUNCHER_DESC)
	local open = Skin.Button(frame, L.SETTINGS_LAUNCHER_BUTTON, function()
		CloseSettings()
		ns.OpenOptions()
	end, "main", 260)
	open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -22)
	local hint = Skin.Text(frame, "GameTooltipTextSmall", "muted")
	hint:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -12)
	hint:SetText(L.SETTINGS_LAUNCHER_HINT)
	-- (its words follow the hands: on show, and when the controller is taken or left while it is open)
	local function Hint()
		local pad = ns.Util.UsingPad()
		hint:SetText(pad and ns.Skin.PadHome(L.SETTINGS_LAUNCHER_HINT_PAD) or L.SETTINGS_LAUNCHER_HINT)
	end
	frame:HookScript("OnShow", Hint)
	ns.RefreshLauncherHint = function() if frame:IsShown() then Hint() end end
	local launcher = Settings.RegisterCanvasLayoutCategory(frame, L.ADDON_TITLE)
	if launcher and launcher.AddSearchTags then pcall(launcher.AddSearchTags, launcher, "Wanderer") end
	Settings.RegisterAddOnCategory(launcher)
end

function ns.InitOptions()
	HomePage()
	SwitchesPage()
	ThemesPage()
	AutomationsPage()
	PlaystylesPage()
	for _, each in ipairs({ NamesPage, LabelPage, TooltipsPage, InterfacePage, SignalsPage, ImagePage, UnitFramesPage, ActionBarsPage, ConversationsPage, ImmersionPage,
		PracticalPage, GroupPage }) do
		each()
	end
end

-- The loaded modules' pages. A part's options follow its module's on the same page, under its own heading, its
-- switch kept out of sight: the module's one switch sets every folder of it.
local function ModulePages(tools)
	local pages, switches = {}, {} -- module key -> its page; its folders' own switches
	for _, parts in ipairs({ false, true }) do
		for _, module in ipairs(ns.LOADED) do
			local known = ns.ModuleOf(module.key)
			if module.options and (known and known.within ~= nil or false) == parts then
				local _, main = ns.ModuleFamily(module.key)
				local key = main and main.key or tostring(module.key)
				local shared = pages[key]
				if shared then
					page, pageName, sectionName, advanced = shared, shared.name, nil, false
					page.parts[module.key] = Header(module.title)
				else
					pages[key] = Page(main and ns.ModuleName(main) or module.title, "module:" .. key, main and main.group or "more")
					page.addon, page.parts = main and main.addon or module.addon, {}
					switches[key] = {}
				end
				-- (an error in one page is told as the game tells them; the other pages go on)
				ns.Util.Try(module.options, tools)
				local switch = known and ns.ModuleSwitch(module.key)
				if switch then
					local first = switches[key][1]
					if first then
						local variable = module.key:upper() .. "_ENABLED"
						switch.hidden = function() return true end
						ns.OPTION_WORDS.variables[variable], ns.OPTION_WORDS.paths[module.key .. ".enabled"] = nil, nil
						for _, row in ipairs(page.rows) do
							if row.parent == switch then row.parent = first.row end
						end
					end
					switches[key][#switches[key] + 1] = { row = switch, set = switch.set }
				end
			end
		end
	end
	-- (one switch: every folder's setting with it, and what the game loads next time follows)
	for key, list in pairs(switches) do
		for _, each in ipairs(list) do
			each.row.set = function(value)
				for _, other in ipairs(list) do other.set(value) end
				local main = ns.ModuleOf(key)
				if value then ns.WantModule(main.addon) end
				ns.KeepModule(main.addon, value and true or false)
			end
		end
	end
end

-- Once logged in (the modules are loaded by then): their pages, the profiles last, the game's page.
local finished = false
function ns.FinishOptions()
	if finished or not ns.SETTINGS_PAGES[1] then return end
	finished = true
	-- (Toggle: a check box whose value the module keeps itself, e.g. for each character; Yield: an option
	-- whose job a module may take, see Compat.lua; Header(text, { advanced = true }): the rows after it
	-- folded under "More settings", see the top of this file)
	local tools = { Header = Header, Checkbox = TableCheckbox, Toggle = Checkbox, Slider = Slider, Dropdown = Dropdown,
		Button = Button, Under = Under, IsOn = IsOn, CloseSettings = CloseSettings, Yield = Yield, Needs = Needs, Automations = Automations }
	ModulePages(tools)
	Crafts()
	-- (the mirrors linked once every page is there, the modules' too: a mirror of a missing one is dropped)
	LinkMirrors()
	-- The modules turned off: a page each (one card: what it does, its switch), muted in the sidebar.
	for _, part in ipairs(ns.ModulesOff()) do
		ns.SETTINGS_PAGES[#ns.SETTINGS_PAGES + 1] = { key = "module:" .. part.key, name = ns.ModuleName(part),
			group = part.group, rows = {}, part = part }
	end
	ProfilesPage()
	LauncherPage()
end
