local _, ns = ...
local L = ns.L

-- Your consumables (option, on, in dungeons and raids at first): the elixirs, the food, the oils and stones this character
-- uses, learned as they are used (an item of your bags, then the long effect it leaves on you or on your weapon). Out of a
-- fight, one short notice when one is about to end or has ended, and one of all those missing at a dungeon's door or at a
-- ready check, with how many are left in your bags. Nothing is used for you, nothing new is drawn on the screen.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local LOOK_EVERY = 5 -- seconds between two looks
local LASTING = 300 -- seconds: a shorter effect is not one to keep up
local SOON = 120 -- seconds left: said
local FORGET_AFTER = 21 * 86400 -- seconds without using it again
local AFTER_USE, AFTER_FOOD = 4, 35 -- seconds after an item's use its effect may begin (food: once eaten long enough)
local CALL_GAP = 300 -- seconds between two lists of what is missing
local MAX_AURAS = 40
local CONSUMABLE, TRADE_GOODS, FOOD = 0, 7, 5 -- (the game's classes of items)

local itemOf = {} -- spell -> { id, food }: what an item of your bags casts
local known = {} -- item -> its spell read already
local uses = {} -- the items just used, their effect not seen yet: { item, food, at }
local cast = {} -- name of a spell of yours -> when it was cast: its effect is no item's
local before = {} -- hand -> seconds left at the last look
local was, told = {}, {} -- by effect: there at the last look; its end said already
local calledAt

local function On() return ns.db and ns.db.enabled and ns.db.buffs.supplies and true or false end

-- This character's: effect's name (or "hand1", "hand2") -> { item, icon, t (last used), hand, weapon }.
local function Store()
	local root = ns.root
	if not root then return {} end
	local store = U.Sub(U.Sub(root, "supplies"), ns.CharacterKey())
	for key, entry in pairs(store) do
		if type(entry) ~= "table" or not tonumber(entry.item) or time() - (tonumber(entry.t) or 0) > FORGET_AFTER then store[key] = nil end
	end
	return store
end

-- An effect these notices look after: the blessings' own (Buffs.lua) leave it.
function ns.SupplyAura(name) return On() and Store()[name] ~= nil end

local function Here()
	if ns.db.buffs.suppliesWhere == "everywhere" then return true end
	local inside, kind = Safe(IsInInstance)
	kind = Clean(kind)
	return Clean(inside) and (kind == "party" or kind == "raid") or false
end

local function ReadBags()
	if not On() then return end
	U.EachBagItem(function(_, _, info)
		local id = Clean(info.itemID)
		if not id or known[id] then return end
		known[id] = true
		local _, _, _, _, _, class, kind = U.ItemInstant(id)
		if class ~= CONSUMABLE and class ~= TRADE_GOODS then return end
		local api = C_Item and C_Item.GetItemSpell or rawget(_G, "GetItemSpell")
		local _, spell = Safe(api, id)
		spell = Clean(spell)
		if spell then itemOf[spell] = { id = id, food = class == CONSUMABLE and kind == FOOD } end
	end)
end

local function Weapon(hand) return U.ItemID(Clean(Safe(GetInventoryItemLink, "player", hand == 1 and 16 or 17))) end

-- The effects on you: name -> { left, since, icon, mine }; nil when the game hides one (nothing is known then).
local function Auras()
	local found, now = {}, GetTime()
	local api = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
	if not api then return nil end
	for _, filter in ipairs({ "HELPFUL", "HELPFUL|PLAYER" }) do
		for index = 1, MAX_AURAS do
			local aura = Safe(api, "player", index, filter)
			if U.IsSecret(aura) then return nil end
			if type(aura) ~= "table" then break end
			local name, duration, ends = Clean(aura.name), Clean(aura.duration), Clean(aura.expirationTime)
			if not name then return nil end
			if filter == "HELPFUL" then
				local lasting = duration and ends and duration > 0
				found[name] = { left = lasting and ends - now or math.huge, since = lasting and ends - duration or 0, icon = Clean(aura.icon), long = lasting and duration >= LASTING }
			elseif found[name] then found[name].mine = true end
		end
	end
	return found
end

-- The effect of an item just used, seen for the first time or again: kept.
local function Learn(store, auras)
	local now = GetTime()
	for at = #uses, 1, -1 do
		local use = uses[at]
		local most = use.food and AFTER_FOOD or AFTER_USE
		local done = now - use.at > most + LOOK_EVERY + 1
		for name, aura in pairs(auras) do
			if aura.mine and aura.long and aura.since >= use.at - 1 and aura.since <= use.at + most and not (cast[name] and cast[name] >= use.at - 1) then
				store[name], told[name] = { item = use.item, icon = aura.icon, t = time() }, nil
				done = true
			end
		end
		for hand = 1, 2 do
			local has, left = ns.WeaponEnchant(hand)
			if has and left and left >= LASTING and left > (before[hand] or 0) + 60 then
				store["hand" .. hand] = { item = use.item, icon = U.ItemIcon(use.item), t = time(), hand = hand, weapon = Weapon(hand) }
				told["hand" .. hand], done = nil, true
			end
		end
		if done then table.remove(uses, at) end
	end
end

-- Seconds left of one of yours; false when it is not there; nil when it cannot be told (another weapon in hand).
local function Left(key, entry, auras)
	if entry.hand then
		if Weapon(entry.hand) ~= entry.weapon then return nil end
		local has, left = ns.WeaponEnchant(entry.hand)
		if has == nil then return nil end
		return has and (left or math.huge) or false
	end
	return auras[key] and auras[key].left or false
end

local function Words(entry, left)
	local count = U.ItemCount(entry.item)
	local icon = entry.icon and ("|T%s:16:16:0:0|t "):format(entry.icon) or ""
	local parts = {}
	if left then parts[1] = left > 0 and L.SUPPLIES_TIME:format(U.Duration(left)) or L.SUPPLIES_OVER end
	parts[#parts + 1] = count > 0 and L.SUPPLIES_BAGS:format(count) or L.SUPPLIES_NONE
	return icon .. L.BUFF_FADED_TEXT:format((U.ItemLabel(entry.item)), table.concat(parts, U.SEPARATOR))
end

local function Say(title, lines)
	table.sort(lines)
	ns.Toast(title, table.concat(lines, "\n"), { kind = "supplies", kindName = L.SUPPLIES, duration = 8 })
end

local function Quiet() return ns.inCombat or InCombatLockdown() or Clean(Safe(UnitIsDeadOrGhost, "player")) end

local function Look()
	if not On() or Quiet() then return end
	local store = Store()
	if not (next(store) or uses[1]) then return end
	local auras = Auras()
	if not auras then return end
	if uses[1] then Learn(store, auras) end
	local here, lines = Here(), {}
	for key, entry in pairs(store) do
		local left = Left(key, entry, auras)
		if left ~= nil then
			if left and left > SOON then told[key] = nil
			elseif (left or was[key]) and not told[key] then
				told[key] = true
				if here then lines[#lines + 1] = Words(entry, left or 0) end
			end
			was[key] = left and true or nil
		end
	end
	for hand = 1, 2 do before[hand] = select(2, ns.WeaponEnchant(hand)) or 0 end
	if lines[1] then Say(L.SUPPLIES_ENDING, lines) end
end
ns.LookSupplies = Look -- (tests)

-- What you usually have, have in your bags and lack now: at a dungeon's door, at a ready check.
local function Call()
	if not On() or Quiet() or calledAt and GetTime() - calledAt < CALL_GAP then return end
	local auras = Auras()
	if not auras then return end
	local lines, items = {}, {}
	for key, entry in pairs(Store()) do
		if Left(key, entry, auras) == false and not items[entry.item] and U.ItemCount(entry.item) > 0 then
			items[entry.item], told[key] = true, true
			lines[#lines + 1] = Words(entry)
		end
	end
	if not lines[1] then return end
	calledAt = GetTime()
	Say(L.SUPPLIES_MISSING, lines)
end
ns.CallSupplies = Call -- (tests)

function ns.InitSupplies()
	local frame = CreateFrame("Frame")
	local read = U.Debounce(1, ReadBags)
	U.Hear(frame, { "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "READY_CHECK" })
	frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	frame:SetScript("OnEvent", function(_, event, _, _, spell)
		if event == "UNIT_SPELLCAST_SUCCEEDED" then
			spell = Clean(spell)
			if not (spell and On()) then return end
			local item = itemOf[spell]
			if item then uses[#uses + 1] = { item = item.id, food = item.food, at = GetTime() }
			else
				local name = U.SpellName(spell)
				if name then cast[name] = GetTime() end
			end
		elseif event == "READY_CHECK" then Call()
		else
			read()
			-- (the place is told a moment after the loading screen; its own notice first)
			if event == "PLAYER_ENTERING_WORLD" then C_Timer.After(6, function() if On() and select(2, Safe(IsInInstance)) ~= "none" and Here() then Call() end end) end
		end
	end)
	C_Timer.NewTicker(LOOK_EVERY, Look)
end
ns.ReadSupplies = ReadBags -- (tests)
