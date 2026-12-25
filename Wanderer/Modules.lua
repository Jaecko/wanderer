local _, ns = ...

-- Wanderer's modules: the parts of it that a player may do without, each in a folder of its own so that one turned off
-- is not loaded at all. One switch each (the settings' Modules page, its own page, the welcome screen): off, the module
-- stops at once and is left out from the next start of the interface; on again, it takes a reload once left out.

local CHAT_ICON = "Interface\\Icons\\INV_Letter_17"

-- In one fixed order (the settings' sidebar, the Modules page, the welcome): inventory and money, then the world, then
-- the character, then people, then the game.
ns.MODULES = {
	{ key = "bags", addon = "WandererBags", word = "MODULE_BAGS_NAME", icon = "Interface\\Icons\\INV_Misc_Bag_07", text = "MODULE_BAGS", group = "goods" },
	{ key = "auction", addon = "WandererAuction", word = "AUCTION_HOUSE", icon = "Interface\\Icons\\INV_Misc_Coin_01", text = "MODULE_AUCTION", group = "goods" },
	{ key = "mail", addon = "WandererMail", word = "MODULE_MAIL_NAME", icon = "Interface\\Icons\\INV_Letter_15", text = "MODULE_MAIL", group = "goods" },
	{ key = "quests", addon = "WandererQuests", word = "QUESTS", icon = "Interface\\Icons\\INV_Misc_Book_09", text = "MODULE_QUESTS", group = "world" },
	{ key = "maps", addon = "WandererMaps", word = "MODULE_MAPS_NAME", icon = "Interface\\Icons\\INV_Misc_Map_01", text = "MODULE_MAPS", group = "world" },
	{ key = "bestiary", addon = "WandererBestiary", word = "MODULE_BESTIARY_NAME", icon = "Interface\\Icons\\Ability_Tracking", text = "MODULE_BESTIARY", group = "world" },
	{ key = "training", addon = "WandererTraining", word = "MODULE_TRAINING_NAME", icon = "Interface\\Icons\\INV_Misc_Book_07", text = "MODULE_TRAINING", group = "character" },
	{ key = "outfits", addon = "WandererOutfits", word = "MODULE_OUTFITS_NAME", icon = "Interface\\Icons\\INV_Chest_Cloth_17", text = "MODULE_OUTFITS", group = "character" },
	{ key = "chat", addon = "WandererChat", word = "MODULE_CHAT_NAME", icon = CHAT_ICON, text = "MODULE_CHAT", group = "people" },
	{ key = "guild", addon = "WandererGuilds", word = "GUILD", icon = "Interface\\Icons\\INV_Shirt_GuildTabard_01", text = "MODULE_GUILD", group = "people" },
	{ key = "adventures", addon = "WandererAdventures", word = "MODULE_ADVENTURES_NAME", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore", text = "MODULE_ADVENTURES", group = "people" },
	{ key = "professions", addon = "WandererProfessions", word = "SECTION_CRAFTS", icon = "Interface\\Icons\\Trade_BlackSmithing", text = "MODULE_PROFESSIONS", group = "character" },
}
local PART = {}
for _, part in ipairs(ns.MODULES) do PART[part.addon], PART[part.key] = part, part end

-- A module by its key ("maps") or its folder's name.
function ns.ModuleOf(name) return PART[name] end

-- A module's name in the player's language: by its line, its key or its folder's name.
function ns.ModuleName(part)
	if type(part) ~= "table" then part = PART[part] end
	return part and ns.L[part.word] or nil
end

-- Its folder is there.
function ns.ModuleHere(addon)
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
function ns.ModuleLoaded(addon)
	for _, module in ipairs(ns.LOADED) do
		if module.addon == addon then return true end
	end
	return false
end

local function Settings(addon) return ns.db and PART[addon] and ns.db[PART[addon].key] or nil end

local old = {} -- folder -> its name: those of another version, never started (OtherVersion)

-- A copy of another version: never started, whatever its switch says.
function ns.ModuleOld(addon) return old[addon] ~= nil end

-- The game loads it for this character.
local function Kept(addon)
	local read = C_AddOns and C_AddOns.GetAddOnEnableState
	if read then
		local ok, state = pcall(read, addon, UnitGUID("player"))
		if ok and type(state) == "number" then return state > 0 end
	end
	return false
end

-- Wanted by this character: at work now, or after the next reload.
function ns.ModuleOn(addon)
	if ns.ModuleLoaded(addon) then
		local settings = Settings(addon)
		return not (settings and settings.enabled == false)
	end
	return not old[addon] and Kept(addon)
end

-- The modules there but not at work in this session.
function ns.ModulesOff()
	local list = {}
	for _, part in ipairs(ns.MODULES) do
		if ns.ModuleHere(part.addon) and not ns.ModuleLoaded(part.addon) then list[#list + 1] = part end
	end
	return list
end

local leftOut = {} -- those Wanderer itself took off the game's list in this session

local function Write(addon, on)
	local addons = C_AddOns or {}
	local write = on and addons.EnableAddOn or not on and addons.DisableAddOn
	local me = UnitGUID("player")
	-- (never without a character: the game would change it for all of them)
	if not (write and me) then return false end
	local ok = pcall(write, addon, me)
	if ok then leftOut[addon] = not on or nil end
	if ok and addons.SaveAddOns then pcall(addons.SaveAddOns) end
	return ok
end

-- What the game loads next time follows the switch. A place's profile only speaks for that place: the module is still
-- loaded then. Turned off in a session where it runs, nothing waits for a reload.
function ns.KeepModule(addon, on)
	if not PART[addon] then return false end
	if on or not ns.ModuleLoaded(addon) or not next(ns.PlaceProfiles()) then
		if not Write(addon, on) then return false end
	end
	local waiting = false
	for _, part in ipairs(ns.MODULES) do
		if ns.ModuleHere(part.addon) and not ns.ModuleLoaded(part.addon) and ns.ModuleOn(part.addon) then waiting = true end
	end
	ns.NeedReload(ns.L.RELOAD_FOR_MODULES, not waiting)
	return true
end

-- The settings changed as a whole (another profile, one reset or copied, a way to play): a module at work again by its
-- setting is loaded next time too. (one the player took off the game's own list is theirs: left as it is)
function ns.FollowModules()
	for _, part in ipairs(ns.MODULES) do
		if leftOut[part.addon] and ns.ModuleLoaded(part.addon) and ns.ModuleOn(part.addon) then Write(part.addon, true) end
	end
end

-- The one switch of a module, for this character: at once when it is loaded (its page's own row does it), else from
-- the next reload.
function ns.SetModule(addon, on)
	local part = PART[addon]
	if not part or old[addon] then return false end
	local row = ns.ModuleLoaded(addon) and ns.ModuleSwitch(part.key)
	if row then
		row.set(on)
		return true
	end
	if not ns.KeepModule(addon, on) then return false end
	-- (turned off by its own setting before it was left out: wanted again, in this character's places too)
	if on then
		local function Want(profile)
			local settings = type(profile) == "table" and profile[part.key]
			if type(settings) == "table" and settings.enabled == false then settings.enabled = true end
		end
		Want(ns.db)
		Want(ns.root.profiles[ns.ChosenProfile()])
		for _, name in pairs(ns.PlaceProfiles()) do Want(ns.root.profiles[name]) end
	end
	return true
end

-- The first launch of the single download -----------------------------------------------------------------------------
-- Before it, each module was an addon of its own. An account that already had Wanderer keeps the ones it used; the
-- others came with the update: left off, once for each character, never started without being asked for. A new
-- account has them all on.

-- (read as Wanderer's saved file is, before any module is loaded; fresh: no file before)
function ns.ReadModules(root, fresh)
	if type(root.partsNew) == "table" then return end
	root.partsNew = {}
	if fresh then return end
	-- (a module's news once seen: it was at work on this account)
	local seen = type(root.seenNews) == "table" and root.seenNews or {}
	for _, part in ipairs(ns.MODULES) do
		if seen[part.addon] == nil then root.partsNew[part.addon] = true end
	end
end

-- A module of another version than Wanderer's (a copy of the time each was an addon of its own, put back by an addon
-- manager): never started, said once at each arrival.
local function OtherVersion(addon)
	if not PART[addon] then return false end
	old[addon] = nil
	local mine, its = ns.Util.AddonMeta("Wanderer", "Version"), ns.Util.AddonMeta(addon, "Version")
	if type(mine) ~= "string" or type(its) ~= "string" or mine == its then return false end
	old[addon] = ns.ModuleName(addon)
	return true
end

-- A module about to start: true when it has to stay off (another version, or it came with the update).
function ns.ModuleStaysOff(addon)
	if OtherVersion(addon) then return true end
	local root = ns.root
	if not (PART[addon] and root and type(root.partsNew) == "table" and root.partsNew[addon]) then return false end
	if ns.Mine().partsSettled then return false end
	-- (its own saved file: it was used, its news never read)
	for _, name in ipairs({ "DB", "AccountDB", "Book", "Gear" }) do
		local kept = rawget(_G, addon .. name)
		if type(kept) == "table" and next(kept) ~= nil then
			root.partsNew[addon] = nil
			return false
		end
	end
	-- (kept until it is told: a fight or a logout may come first)
	ns.Util.Sub(ns.Mine(), "partsLeft")[addon] = true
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
				ns.TellModules()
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
	if not root or ns.ModuleLoaded("WandererChat") then return false end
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
function ns.TellModules()
	local copies, left = {}, 0
	for _, part in ipairs(ns.MODULES) do copies[#copies + 1] = old[part.addon] end
	if copies[1] and not InCombatLockdown() then
		ns.Toast(ns.L.MODULES_OLD_TITLE, ns.L.MODULES_OLD_TEXT:format(table.concat(copies, ", ")), { icon = "Interface\\Icons\\INV_Misc_Spyglass_03", kicker = "Wanderer", duration = 20 })
		return true
	end
	-- (those turned on since are not counted)
	for addon in pairs(ns.Mine().partsLeft or {}) do
		if not ns.ModuleOn(addon) then left = left + 1 end
	end
	if left > 0 and not ns.Mine().partsTold then
		return TellOnce("partsTold", ns.L.MODULES_TOLD_TITLE, ns.L.MODULES_TOLD_TEXT:format(left), "Interface\\Icons\\INV_Misc_Spyglass_03")
	end
	return ns.TellChatWaiting()
end

-- (every module had its turn by then: this character's choices are its own from now on)
function ns.SettleModules()
	if not ns.root then return end
	local mine = ns.Mine()
	mine.partsSettled, mine.hideOffers = true, nil
end
