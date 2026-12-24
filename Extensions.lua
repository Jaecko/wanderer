local _, ns = ...

-- Wanderer's modules: twelve addons' folders that come with it in one download. Each is turned on or off for this
-- character (the settings' Modules page, its own page, the welcome screen); one turned off is not loaded at all after
-- the next reload. What the game keeps in its own addons' list is the only store of it.

local CHAT_ICON = "Interface\\Icons\\INV_Letter_17"

-- In one fixed order (the settings' sidebar, the Modules page, the welcome): inventory and money, then the world, then
-- the character, then people, then the game.
ns.PARTS = {
	{ addon = "WandererBags", name = "Wanderer Bags", icon = "Interface\\Icons\\INV_Misc_Bag_07", text = "EXT_BAGS" },
	{ addon = "WandererAuction", name = "Wanderer Auction", icon = "Interface\\Icons\\INV_Misc_Coin_01", text = "EXT_AUCTION" },
	{ addon = "WandererMail", name = "Wanderer Mail", icon = "Interface\\Icons\\INV_Letter_15", text = "EXT_MAIL" },
	{ addon = "WandererQuests", name = "Wanderer Quests", icon = "Interface\\Icons\\INV_Misc_Book_09", text = "EXT_QUESTS" },
	{ addon = "WandererMaps", name = "Wanderer Maps", icon = "Interface\\Icons\\INV_Misc_Map_01", text = "EXT_MAPS" },
	{ addon = "WandererBestiary", name = "Wanderer Bestiary", icon = "Interface\\Icons\\Ability_Tracking", text = "EXT_BESTIARY" },
	{ addon = "WandererTraining", name = "Wanderer Training", icon = "Interface\\Icons\\INV_Misc_Book_11", text = "EXT_TRAINING" },
	{ addon = "WandererOutfits", name = "Wanderer Outfits", icon = "Interface\\Icons\\INV_Chest_Cloth_21", text = "EXT_OUTFITS" },
	{ addon = "WandererChat", name = "Wanderer Chat", icon = CHAT_ICON, text = "EXT_CHAT" },
	{ addon = "WandererGuilds", name = "Wanderer Guilds", icon = "Interface\\Icons\\INV_Shirt_GuildTabard_01", text = "EXT_GUILD" },
	{ addon = "WandererAdventures", name = "Wanderer Adventures", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore", text = "EXT_ADVENTURES" },
	{ addon = "WandererProfessions", name = "Wanderer Professions", icon = "Interface\\Icons\\Trade_BlackSmithing", text = "EXT_PROFESSIONS" },
}
local PART = {}
for _, part in ipairs(ns.PARTS) do PART[part.addon] = part end

-- A module's name without "Wanderer" (its page, its row).
function ns.PartName(part) return (part.name:gsub("^Wanderer%s+", "")) end

-- Its folder is there.
function ns.PartHere(addon)
	local addons = C_AddOns or {}
	if addons.DoesAddOnExist then
		local ok, exists = pcall(addons.DoesAddOnExist, addon)
		if ok then return exists and true or false end
	end
	if not addons.GetAddOnInfo then return false end
	local ok, name, _, _, _, reason = pcall(addons.GetAddOnInfo, addon)
	return ok and name ~= nil and reason ~= "MISSING"
end

-- At work in this session: it registered with Wanderer.
function ns.PartLoaded(addon)
	for _, extension in ipairs(ns.EXTENSIONS) do
		if extension.addon == addon then return true end
	end
	return false
end

-- Wanted by this character (at work now, or after the next reload).
function ns.PartOn(addon)
	local read = C_AddOns and C_AddOns.GetAddOnEnableState
	if read then
		local ok, state = pcall(read, addon, UnitGUID("player"))
		if ok and type(state) == "number" then return state > 0 end
	end
	return ns.PartLoaded(addon)
end

-- The modules there but not at work in this session.
function ns.PartsOff()
	local list = {}
	for _, part in ipairs(ns.PARTS) do
		if ns.PartHere(part.addon) and not ns.PartLoaded(part.addon) then list[#list + 1] = part end
	end
	return list
end

local function Write(addon, on)
	local addons = C_AddOns or {}
	local write = on and addons.EnableAddOn or not on and addons.DisableAddOn
	local me = UnitGUID("player")
	-- (never without a character: the game would change it for all of them)
	if not (write and me) then return false end
	local ok = pcall(write, addon, me)
	if ok and addons.SaveAddOns then pcall(addons.SaveAddOns) end
	return ok
end

-- Turned on or off for this character, from the next reload. The reload is no longer waited for once every module is
-- back as it runs.
function ns.SetPart(addon, on)
	if not PART[addon] or not Write(addon, on) then return false end
	local waiting = false
	for _, part in ipairs(ns.PARTS) do
		if ns.PartHere(part.addon) and ns.PartOn(part.addon) ~= ns.PartLoaded(part.addon) then waiting = true end
	end
	ns.NeedReload(ns.L.RELOAD_FOR_PARTS, not waiting)
	return true
end

-- The first launch of the single download -----------------------------------------------------------------------------
-- Before it, each module was an addon of its own. An account that already had Wanderer keeps the ones it used; the
-- others came with the update: left off, once for each character, never started without being asked for. A new
-- account has them all on.

-- (read as Wanderer's saved file is, before any module is loaded; fresh: no file before)
function ns.ReadParts(root, fresh)
	if type(root.partsNew) == "table" then return end
	root.partsNew = {}
	if fresh then return end
	-- (a module's news once seen: it was at work on this account)
	local seen = type(root.seenNews) == "table" and root.seenNews or {}
	for _, part in ipairs(ns.PARTS) do
		if seen[part.addon] == nil then root.partsNew[part.addon] = true end
	end
end

local leftOff = {} -- those left off in this session

-- A module about to start: true when it has to stay off (it came with the update).
function ns.PartStaysOff(addon)
	local root = ns.root
	if not (PART[addon] and root and type(root.partsNew) == "table" and root.partsNew[addon]) then return false end
	if ns.Mine().partsSettled then return false end
	-- (its own saved file: it was used, its news never read)
	for _, name in ipairs({ "DB", "AccountDB" }) do
		local kept = rawget(_G, addon .. name)
		if type(kept) == "table" and next(kept) ~= nil then
			root.partsNew[addon] = nil
			return false
		end
	end
	leftOff[#leftOff + 1] = addon
	Write(addon, false)
	return true
end

-- A notice told once to this character, never in a fight (it waits for the end of it): noted once really shown (one
-- dropped from the queue is told again at a next arrival); one still waiting is not asked for twice.
local later
local function TellOnce(key, title, text, icon)
	local mine = ns.Mine()
	if mine[key] then return false end
	if InCombatLockdown() then
		if not later then
			later = CreateFrame("Frame")
			later:SetScript("OnEvent", function(self)
				self:UnregisterAllEvents()
				ns.TellParts()
			end)
		end
		later:RegisterEvent("PLAYER_REGEN_ENABLED")
		return false
	end
	if ns.ToastWaiting(title) then return false end
	ns.Toast(title, text, { icon = icon, kicker = "Wanderer", duration = 12, onShow = function() mine[key] = true end })
	return true
end

-- The chat lived in Wanderer before 0.45: what it kept (the lines, the sent messages, the conversations, the
-- bubbles' colors) waits here for the Chat module. While it is off, each character is told once where they are.
local CHAT_KEPT = { "chatHistory", "chatLog", "messages" }

function ns.ChatWaiting()
	local root = ns.root
	if not root or ns.PartLoaded("WandererChat") then return false end
	local key = ns.CharacterKey()
	for _, name in ipairs(CHAT_KEPT) do
		local mine = type(root[name]) == "table" and root[name][key]
		if type(mine) == "table" and next(mine) ~= nil then return true end
	end
	return type(root.messageColors) == "table" and next(root.messageColors) ~= nil
end

function ns.TellChatWaiting()
	if not ns.ChatWaiting() then return false end
	return TellOnce("chatWaitingTold", ns.L.CHAT_WAITING_TITLE, ns.L.CHAT_WAITING_TEXT, CHAT_ICON)
end

-- What there is to tell of the modules at an arrival: those the update brought, else the chat that waits.
function ns.TellParts()
	if leftOff[1] and not ns.Mine().partsTold then
		return TellOnce("partsTold", ns.L.PARTS_TOLD_TITLE, ns.L.PARTS_TOLD_TEXT:format(#leftOff), "Interface\\Icons\\INV_Misc_Spyglass_03")
	end
	return ns.TellChatWaiting()
end

-- (every module had its turn by then: this character's choices are its own from now on)
function ns.SettleParts()
	if not ns.root then return end
	local mine = ns.Mine()
	mine.partsSettled, mine.hideOffers = true, nil
end
