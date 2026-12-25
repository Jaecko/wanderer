local _, ns = ...
local L = ns.L

-- Which languages the group finder's search lists: the game's (the default, nothing changes), every language
-- the game offers, or your own selection, kept for this character. A small button under the filters of the
-- game's window says which, and opens the card of choices. Nothing is translated.
--
-- WoW Forever's window searches without saying any language (C_LFGList.Search's fourth argument nil). The
-- choice is given twice: saved as the game's own search filter, and, right after the game's search, the same
-- search asked again with the languages, in the same click (the game wants one for a search). No function of
-- the game is replaced: hooksecurefunc and HookScript only.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local GAP = 5 -- seconds between two searches, as the Adventures module waits
local button, card
local hooked, again = false, false
local lastSearch = -math.huge -- (any search: the game's, ours)

local function Has(...)
	if not C_LFGList then return false end
	for i = 1, select("#", ...) do
		if type(C_LFGList[select(i, ...)]) ~= "function" then return false end
	end
	return true
end

-- The languages the game offers, as codes ("enUS"...); empty when it can't say.
local function Available()
	if not Has("Search", "GetAvailableLanguageSearchFilter") then return {} end
	local list = Safe(C_LFGList.GetAvailableLanguageSearchFilter)
	local codes = {}
	for _, code in ipairs(type(list) == "table" and not U.IsSecret(list) and list or {}) do
		if type(Clean(code)) == "string" then codes[#codes + 1] = code end
	end
	return codes
end

local function NameOf(code) return _G["LFG_LIST_LANGUAGE_" .. code:upper()] or code end

-- The same with their names, for every window that offers them (Wanderer's API): { { code, name } } in the game's
-- order, two languages of one name told apart by their code.
function ns.Languages()
	local list, seen = {}, {}
	for _, code in ipairs(Available()) do
		local name = NameOf(code)
		list[#list + 1] = { code = code, name = seen[name] and name .. " (" .. code .. ")" or name }
		seen[name] = true
	end
	return list
end

function ns.LanguageName(code)
	code = Clean(code)
	if type(code) ~= "string" then return nil end
	for _, one in ipairs(ns.Languages()) do
		if one.code == code then return one.name end
	end
	return NameOf(code)
end

local function Choice()
	local mine = ns.Mine()
	local choice = type(mine.groupLanguages) == "table" and mine.groupLanguages or {}
	choice.mode = (choice.mode == "all" or choice.mode == "mine") and choice.mode or "game"
	choice.chosen = type(choice.chosen) == "table" and choice.chosen or {}
	mine.groupLanguages = choice
	return choice
end

-- The set the search is to ask for ({ enUS = true... }) and how many; nil: the game's own.
local function Wanted()
	if not (ns.db and ns.db.enabled) then return nil end
	local choice = Choice()
	if choice.mode == "game" then return nil end
	local set, count = {}, 0
	for _, code in ipairs(Available()) do
		if choice.mode == "all" or choice.chosen[code] then set[code], count = true, count + 1 end
	end
	if count == 0 then return nil end
	return set, count
end

-- The game keeps one search filter for every character: what it held before ours is put back as soon as this
-- character wants the game's.
local function SaveFilter()
	if not (Has("GetLanguageSearchFilter", "SaveLanguageSearchFilter") and ns.root) then return end
	local set = Wanted()
	if set then
		if type(ns.root.languageFilterBefore) ~= "table" then
			local before = Safe(C_LFGList.GetLanguageSearchFilter)
			local kept = {}
			for code, on in pairs(type(before) == "table" and before or {}) do kept[code] = on end
			ns.root.languageFilterBefore = kept
		end
		Safe(C_LFGList.SaveLanguageSearchFilter, set)
	elseif type(ns.root.languageFilterBefore) == "table" then
		local before = ns.root.languageFilterBefore
		if not next(before) and Has("GetDefaultLanguageSearchFilter") then before = Safe(C_LFGList.GetDefaultLanguageSearchFilter) or before end
		Safe(C_LFGList.SaveLanguageSearchFilter, before)
		ns.root.languageFilterBefore = nil
	end
end

-- The game's search of its window, asked again with the languages.
local function AfterSearch(category, filter, preferred, languages, crossFaction, advanced, activities)
	if again or languages ~= nil or not (LFGBrowseFrame and LFGBrowseFrame:IsVisible()) then return end
	local set = Wanted()
	if not set then return end
	again = true
	pcall(C_LFGList.Search, category, filter, preferred, set, crossFaction, advanced, activities)
	again = false
end

-- What the window's filters show, nil while no category is picked.
local function Selection()
	local frame = LFGBrowseFrame
	local dropdown = frame and frame.CategoryDropdown
	local category = dropdown and dropdown.GetValue and Clean(Safe(dropdown.GetValue, dropdown))
	if type(category) ~= "number" or category <= 0 then return nil end
	local activities = frame.ActivityDropdown and frame.ActivityDropdown.selectedValues
	if not activities or #activities == 0 then
		activities = LFGUtil_GetFilteredActivities and Safe(LFGUtil_GetFilteredActivities, category) or nil
	end
	return category, activities
end

-- A click of ours (the card's button): one search, the languages said.
local function SearchNow()
	local category, activities = Selection()
	if not category or LFGBrowseFrame.searching then return end
	local wait = math.ceil(GAP - (GetTime() - lastSearch))
	if wait > 0 then return ns.Tell(L.GROUPLANG_WAIT:format(wait)) end
	SaveFilter()
	again = true
	pcall(C_LFGList.Search, category, 0, 0, Wanted(), false, nil, activities)
	again = false
end

local function Label()
	local choice = Choice()
	local _, count = Wanted()
	local word = L.GROUPLANG_SHORT_GAME
	if count then word = choice.mode == "all" and L.GROUPLANG_SHORT_ALL or tostring(count) end
	return L.GROUPLANG_BUTTON:format(word)
end

local Fill

local function Choose(change)
	change(Choice())
	SaveFilter()
	if button then button:SetLabel(Label()) end
	Fill()
end

function Fill()
	local choice = Choice()
	local rows = {}
	for _, mode in ipairs({ "game", "all", "mine" }) do
		rows[#rows + 1] = { text = L["GROUPLANG_ROW_" .. mode:upper()], checked = choice.mode == mode,
			onClick = function() Choose(function(c) c.mode = mode end) end }
	end
	if choice.mode == "mine" then
		for _, language in ipairs(ns.Languages()) do
			local code = language.code
			rows[#rows + 1] = { text = "     " .. language.name, checked = choice.chosen[code] == true,
				onClick = function() Choose(function(c) c.chosen[code] = not c.chosen[code] or nil end) end }
		end
	end
	local category = Selection()
	if category then rows[#rows + 1] = { text = L.GROUPLANG_REFRESH, main = true, onClick = SearchNow } end
	local note = category and L.GROUPLANG_NOTE or L.GROUPLANG_PICK
	if choice.mode == "mine" and not Wanted() then note = L.GROUPLANG_NONE end
	card:Fill({ title = L.GROUPLANG_TITLE, now = Label(), rows = rows, note = note, minWidth = 230 })
end

local function Toggle()
	card = card or ns.Skin.Card("WandererGroupLanguagesCard")
	if card:IsShown() then return card:Hide() end
	Fill()
	card:Present(button)
end

-- One choice for every search of Wanderer's: the Adventures module's window reads and writes this one (Wanderer's API),
-- then says so, so that the game's filter and this button follow it.
ns.LanguageChoice, ns.LanguageSet = Choice, Wanted
function ns.LanguagesChanged()
	SaveFilter()
	if button then button:SetLabel(Label()) end
	if card and card:IsShown() then Fill() end
end

-- The window shown (or a choice made elsewhere): the filter saved, the button saying it. Nothing shown when the
-- game offers no choice of language.
local inGame -- (the kit's button in a game window)
local function Usable() return ns.db and ns.db.enabled and #Available() > 1 or false end
local function Update()
	SaveFilter()
	if not inGame and Usable() then
		inGame = ns.Skin.GameWindowButton({ frame = function() return rawget(_G, "LFGBrowseFrame") end, text = Label, tip = L.GROUPLANG_TIP,
			onClick = Toggle, point = { "TOPRIGHT", "TOPRIGHT", -14, -76 }, shown = Usable })
		button = inGame.Button()
	end
	if inGame then
		inGame.Refresh()
		button = inGame.Button()
	end
end

-- The game's group finder is loaded when first opened.
local function Install()
	if hooked or not (LFGBrowseFrame and Has("Search", "GetAvailableLanguageSearchFilter")) then return hooked end
	hooked = true
	hooksecurefunc(C_LFGList, "Search", function(...)
		lastSearch = GetTime()
		AfterSearch(...)
	end)
	LFGBrowseFrame:HookScript("OnShow", Update)
	Update()
	return true
end

function ns.InitGroupLanguages()
	-- (another character's choice still in the game's filter, one for the whole account: put right at once, the game's
	-- window opened or not)
	SaveFilter()
	if Install() then return end
	local events = CreateFrame("Frame")
	events:RegisterEvent("ADDON_LOADED")
	events:SetScript("OnEvent", function(self)
		if Install() then self:UnregisterEvent("ADDON_LOADED") end
	end)
end
