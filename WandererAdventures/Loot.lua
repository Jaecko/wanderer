local _, ns = ...

-- The bosses of each dungeon and raid and what they leave: LootData.lua for the loot known beforehand, and what you see
-- fall yourself (kept in the book, for every character), the only source for WoW Forever's own bosses. An item is
-- credited to a boss only when it is sure: its own corpse, the game saying so (ENCOUNTER_LOOT_RECEIVED), or a chest
-- opened just after its fall. What an item is worth to you is Wanderer's own verdict, asked once per item.

local W = Wanderer
local L = ns.L
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local Loot = {}
ns.Loot = Loot
local CHEST_TIME = 120 -- (seconds after a boss's fall: a chest opened then is its own)
local UNCOMMON, RARE = 2, 3
local EVENTS = { "ENCOUNTER_END", "ENCOUNTER_LOOT_RECEIVED", "LOOT_READY", "LOOT_OPENED" }

local fallen -- the last boss defeated: { row, at }
local counted = {} -- "source:item" -> true (a corpse opened twice, the game and the corpse saying the same item)

-- The record ----------------------------------------------------------------------------------------------------------

local function Records() return U.Sub(ns.BookStore(), "loot") end

local rowOf -- encounter -> its line of the data
local function RowOf(encounter)
	if not rowOf then
		rowOf = {}
		for _, place in pairs(ns.BOSSES) do for _, row in ipairs(place) do rowOf[row[1]] = row end end
	end
	return rowOf[encounter]
end

local function NameOf(row) return ns.BOSS_NAMES and ns.BOSS_NAMES[row[1]] or L.UNKNOWN_NAME end

local function Credit(row, item, source)
	local key = source .. ":" .. item
	if counted[key] then return end
	counted[key] = true
	local items = U.Sub(U.Sub(Records(), row[1]), "items")
	items[item] = (tonumber(items[item]) or 0) + 1
	ns.Changed()
end

-- The boss a creature is, in the place you are in: by its number, else (its number not known) by the name of the corpse
-- you hold; learned then.
local function BossOf(guid)
	local npc = U.NpcID(guid)
	local place = npc and ns.BOSSES[Clean((select(8, Safe(GetInstanceInfo)))) or 0]
	for _, row in ipairs(place or {}) do
		local record = Records()[row[1]]
		if row[2] == npc or type(record) == "table" and record.npc == npc then return row end
	end
	if not place or Clean(Safe(UnitGUID, "target")) ~= guid then return nil end
	local name = U.PlainName(Clean(Safe(UnitName, "target")))
	for _, row in ipairs(place) do
		if name and row[2] == 0 and U.PlainName(NameOf(row)) == name then
			U.Sub(Records(), row[1]).npc = npc
			return row
		end
	end
end

local function Looted()
	for slot = 1, Clean(Safe(GetNumLootItems)) or 0 do
		local link = Clean(Safe(GetLootSlotLink, slot))
		local item = U.ItemID(link)
		local quality = item and U.ItemQuality(item) or 0
		local guid = Clean((Safe(GetLootSourceInfo, slot)))
		if type(guid) == "string" and quality >= UNCOMMON then
			local row = BossOf(guid)
			if row then
				Credit(row, item, fallen and fallen.row == row and fallen.key or guid)
			elseif quality >= RARE and guid:find("^GameObject") and fallen and GetTime() - fallen.at <= CHEST_TIME then
				Credit(fallen.row, item, fallen.key)
			end
		end
	end
end

local function Fell(encounter, name, _, _, success)
	if Clean(success) ~= 1 then return end
	local row = RowOf(Clean(encounter))
	if not row then return end
	local record = U.Sub(Records(), row[1])
	record.kills = (tonumber(record.kills) or 0) + 1
	fallen = { row = row, at = GetTime(), key = "fall" .. row[1] .. "." .. record.kills, name = Clean(name) }
	ns.Changed()
end

-- What an item is worth to you --------------------------------------------------------------------------------------------

-- Wanderer's shared judge: nil while the game fetches the item, false when it does not have it.
function Loot.Judge(item) return W.JudgeItem(item) end

-- The bosses ----------------------------------------------------------------------------------------------------------------

function Loot.Has(map) return map ~= nil and ns.BOSSES[map] ~= nil end
function Loot.Area(map) return ns.BOSSES[map] and ns.BOSSES[map].area or nil end

-- A boss whose picture the data does not have (WoW Forever's own): asked of the game once per session by its creature, on a model
-- nobody sees, then kept in its record. The game answers when it has loaded the creature, in a moment.
local probe
local waiting, asked = {}, {} -- the bosses still to ask; creature -> true
local ASK_TRIES, ASK_EVERY = 6, 0.5
local AskNext
local function Answer(boss, tries)
	local face = Clean(Safe(probe.GetDisplayInfo, probe))
	-- (the last one's again: not this creature's yet)
	if type(face) == "number" and face > 0 and face ~= probe.last then
		probe.last = face
		U.Sub(Records(), boss.id).face = face
		ns.Changed()
	elseif tries < ASK_TRIES then
		return C_Timer.After(ASK_EVERY, function() Answer(boss, tries + 1) end)
	end
	AskNext()
end
function AskNext()
	local boss = table.remove(waiting, 1)
	probe.busy = boss ~= nil
	if not boss then return probe:Hide() end
	probe:Show()
	Safe(probe.ClearModel, probe)
	Safe(probe.SetCreature, probe, boss.npc)
	C_Timer.After(ASK_EVERY, function() Answer(boss, 1) end)
end
function Loot.WantFace(boss)
	if boss.face or not boss.npc or asked[boss.npc] then return end
	asked[boss.npc] = true
	if probe == nil then
		local ok, made = pcall(CreateFrame, "PlayerModel", nil, UIParent)
		probe = ok and made and made.SetCreature and made.GetDisplayInfo and made or false
		if probe then
			probe:SetSize(1, 1)
			probe:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
			probe:SetAlpha(0)
			probe:EnableMouse(false)
		end
	end
	if not probe then return end
	waiting[#waiting + 1] = boss
	if not probe.busy then AskNext() end
end

-- A place's bosses in their order: { id, index, name, npc (nil: not known), face (its picture), kills, items = { { id, chance (percent, nil: not
-- known), found (times you saw it) } } }.
function Loot.Bosses(map)
	local list = {}
	for index, row in ipairs(ns.BOSSES[map] or {}) do
		local record = Records()[row[1]]
		if type(record) ~= "table" then record = {} end
		local boss = { id = row[1], index = index, name = NameOf(row), npc = row[2] > 0 and row[2] or tonumber(record.npc), face = row[3] > 0 and row[3] or tonumber(record.face),
			kills = tonumber(record.kills) or 0, items = {} }
		local at = {}
		for place = 1, #(row[4] or {}), 2 do
			local chance = row[4][place + 1]
			local item = { id = row[4][place], chance = chance > 0 and chance or nil }
			boss.items[#boss.items + 1], at[item.id] = item, item
		end
		for id, count in pairs(type(record.items) == "table" and record.items or {}) do
			if type(id) == "number" then
				if not at[id] then
					at[id] = { id = id }
					boss.items[#boss.items + 1] = at[id]
				end
				at[id].found = tonumber(count) or 1
			end
		end
		list[index] = boss
	end
	return list
end

-- A boss's items judged, the better ones for you first (the greater gain first), then the likelier; how many are better, and
-- how many the game still fetches.
function Loot.Items(boss)
	local list, better, fetching = {}, 0, 0
	for _, item in ipairs(boss.items) do
		local one = Loot.Judge(item.id)
		if one then
			list[#list + 1] = { item = item, judged = one }
			if one.better then better = better + 1 end
		elseif one == nil then
			fetching = fetching + 1
		end
	end
	table.sort(list, function(a, b)
		if a.judged.better ~= b.judged.better then return a.judged.better end
		local x, y = a.judged.better and a.judged.percent or 0, b.judged.better and b.judged.percent or 0
		if x ~= y then return x > y end
		if (a.item.chance or 0) ~= (b.item.chance or 0) then return (a.item.chance or 0) > (b.item.chance or 0) end
		return a.item.id < b.item.id
	end)
	return list, better, fetching
end

-- Events ----------------------------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ENCOUNTER_END" then Fell(...)
	elseif event == "ENCOUNTER_LOOT_RECEIVED" then
		local encounter, item = ...
		local row = RowOf(Clean(encounter))
		item = tonumber(Clean(item))
		if row and item and (U.ItemQuality(item) or 0) >= UNCOMMON then
			Credit(row, item, fallen and fallen.row == row and fallen.key or "said" .. row[1] .. "." .. math.floor(GetTime() / CHEST_TIME))
		end
	else Looted() end
end)

function Loot.Listen(on) U.Hear(frame, EVENTS, on and true or false) end
function Loot.Init()
	W.OnComparisonChanged(ns.Changed)
	W.OnItemJudged(ns.Changed)
end
