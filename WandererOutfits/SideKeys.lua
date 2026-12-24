local _, ns = ...

-- Opening the game's pages and sheet WITHOUT our code doing it. Whatever our code calls (ToggleCharacter, ShowUIPanel,
-- HideUIPanel, CharacterFrame:Show) runs the game's whole opening of its character frame, and what it does then (a status
-- bar reading secret numbers), under our taint: errors, and a game that blocks its own actions after. So no call of
-- ours ever opens or closes the sheet; a button of the game's (the micro button of the character, a tab of its sheet)
-- is clicked by a secure button of ours, the game answering in its own clean run; our code only comes after (PostClick):
-- the drawer opened, a sound. Attributes of a secure button cannot change in a fight: set out of one, left as they are
-- in one, put again at its end (never wrong: they only ever click a button of the game's that is there).
--
-- Here: that helper, and the game's own keys for its character pages (reputation, currency, skills, PvP) opening
-- Wanderer's sheet with the drawer on that page, a second press shutting the drawer. Done with replacement bindings of
-- ours (never a hook that hides the game's window after it opened): one button of ours for each page, bound to the keys the
-- player gave those actions, put again when the bindings change, taken away when Outfits or its sheet is turned off. Out of
-- a fight only: given back to the game as a fight starts, ours again as it ends.

local W = Wanderer
local U = W and W.Util
local Safe = U and U.Safe

-- (the secure buttons are the kit's: Skin.SecureButton, Skin.SecureInside)

-- The game's button that opens its character frame (a click on it is a press of the key of the sheet).
function ns.GameOpener()
	return rawget(_G, "CharacterMicroButton")
end

-- The game's tab for one of its pages ("ReputationFrame"...): its sheet's own modes, made by it and named by what they show.
function ns.GameTab(frameName)
	local sheet = rawget(_G, "CharacterFrame")
	local modes = sheet and type(sheet.ModeTabs) == "table" and sheet.ModeTabs.Tabs
	if type(modes) ~= "table" then return nil end
	for _, tab in ipairs(modes) do
		if type(tab) == "table" and tab.frameName == frameName then return tab end
	end
	return nil
end

-- The keys ---------------------------------------------------------------------------------------------------------------

-- (the game's actions and the page each one shows; skills, honor and rank have the classic ones too)
local ACTIONS = { TOGGLECHARACTER1 = "skills", TOGGLECHARACTER2 = "reputation", TOGGLECHARACTER3 = "pvp", TOGGLECHARACTER4 = "pvp",
	TOGGLECURRENCY = "currency" }
local NAMES = { skills = "WandererOutfitsKeySkills", reputation = "WandererOutfitsKeyReputation", pvp = "WandererOutfitsKeyPvP",
	currency = "WandererOutfitsKeyCurrency" }

local holder, pending
local bound = {} -- the keys bound now (each taken away by its own: nothing of the game's or the controller's is touched)

local function SheetShown()
	local sheet = ns.Sheet()
	return sheet ~= nil and sheet:IsShown()
end

-- Whether the keys are ours now: the pane wanted, the game's whole sheet not chosen.
local function Ours()
	return ns.SideWanted() and ns.DB().sheetGame ~= true
end

-- The press, after the game's click (the sheet opened by it when it was shut): the drawer on the page, or shut.
local function Pressed(page)
	if InCombatLockdown() or not Ours() then return end
	if ns.SideIsOpen() and ns.SidePage() == page and SheetShown() then return ns.SideClose() end
	local wasShut = not ns.SideIsOpen()
	local function Open()
		if SheetShown() then ns.SideOpen(page, wasShut and true or false) end
	end
	if SheetShown() then return Open() end
	-- (the sheet comes with the game's own opening, a frame later at most)
	C_Timer.After(0, Open)
end

function ns.SideKeysApply(fightStarts)
	if not holder then return end
	if InCombatLockdown() then
		pending = true
		return
	end
	pending = false
	for key in pairs(bound) do Safe(SetOverrideBinding, holder, false, key, nil) end
	bound = {}
	W.Skin.SecureRefresh()
	if fightStarts or not Ours() then return end
	for action, page in pairs(ACTIONS) do
		for _, key in ipairs({ GetBindingKey(action) }) do
			if type(key) == "string" and key ~= "" then
				Safe(SetOverrideBindingClick, holder, false, key, NAMES[page], "LeftButton")
				bound[key] = true
			end
		end
	end
end

function ns.SideKeysPending() return pending end

function ns.InitSideKeys()
	if holder then return end
	holder = CreateFrame("Frame", "WandererOutfitsKeys", UIParent)
	for page, name in pairs(NAMES) do
		-- (the sheet shut: the click goes to the game's button that opens it; open: nothing of the game's, our drawer only)
		W.Skin.SecureButton(name, UIParent, function()
			if SheetShown() or not Ours() then return nil end
			local opener = ns.GameOpener()
			return opener and { "click", opener } or nil
		end, function() Pressed(page) end, { sound = false })
	end
	for _, event in ipairs({ "UPDATE_BINDINGS", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do
		pcall(holder.RegisterEvent, holder, event)
	end
	holder:SetScript("OnEvent", function(_, event) ns.SideKeysApply(event == "PLAYER_REGEN_DISABLED") end)
	ns.SideKeysFrame = function() return holder end -- (tests)
	ns.OnChanged(function() ns.SideKeysApply() end)
	ns.SideKeysApply()
end

-- (started with the sheet, once Wanderer's check has passed)
local init = ns.InitSheet
if init then
	function ns.InitSheet(...)
		init(...)
		ns.InitSideKeys()
	end
end
