local _, ns = ...
local L = ns.L

-- Your gear plan: for each place of your character the piece you aim at (two for the rings and the trinkets), and the others you
-- would take. Chosen from your next pieces, from every level (Next.lua's third tab), or on a boss's page (the Adventures module).
-- Kept for this character: place's key -> { { id, item (its link when it has one of its own), from, note, need } }, the goals first.

local W = Wanderer
local U = W and W.Util
local Clean, Safe = U and U.Clean, U and U.Safe

local Plan = {}
ns.Plan = Plan
local STATS = 4 -- (the characteristics said of the whole plan)

local function Store() return U.Sub(ns.DB(), "plan") end
local function Id(item) return tonumber(item) or U.ItemID(item) end

function Plan.List(place) return U.Sub(Store(), place) end

-- Where a piece stands in the plan: "goal" or "wish", its place, its rank; nil when it is not there.
function Plan.Has(item)
	local id = Id(item)
	for _, place in ipairs(ns.Next.PLACES) do
		for rank, one in ipairs(type(Store()[place[1]]) == "table" and Store()[place[1]] or {}) do
			if one.id == id then return rank <= #place[2] and "goal" or "wish", place[1], rank end
		end
	end
end

-- You have it: worn, in your bags or in the bank.
function Plan.Got(one) return U.ItemCount(one.id, true) > 0 end

local function Remove(id)
	local _, place, rank = Plan.Has(id)
	if place then table.remove(Plan.List(place), rank) end
end

-- A piece put in the plan or taken out of it. words: { from, note, need, item }. The first ones of a place are its goals.
function Plan.Set(item, on, words)
	local id = Id(item)
	if not id then return false end
	if on and not Plan.Has(id) then
		local place = ns.Next.PlaceOf(item)
		if not place then return false end
		words = words or {}
		local list = Plan.List(place)
		list[#list + 1] = { id = id, item = type(item) == "string" and item or nil, from = words.from, note = words.note, need = words.need }
	elseif not on then Remove(id) end
	W.GearPlanChanged()
	return true
end

-- One of the others becomes the goal of its place.
function Plan.Aim(item)
	local _, place, rank = Plan.Has(item)
	if not place then return end
	local list = Plan.List(place)
	table.insert(list, 1, table.remove(list, rank))
	W.GearPlanChanged()
end

-- Every goal: fn(one, place).
local function EachGoal(fn)
	for _, place in ipairs(ns.Next.PLACES) do
		local list = Store()[place[1]]
		for rank = 1, math.min(#place[2], type(list) == "table" and #list or 0) do fn(list[rank], place) end
	end
end

-- How many goals, how many you have.
function Plan.Count()
	local chosen, got = 0, 0
	EachGoal(function(one)
		chosen = chosen + 1
		if Plan.Got(one) then got = got + 1 end
	end)
	return chosen, got
end

local function Add(sum, link, sign)
	for key, value in pairs(U.ItemStats(link)) do
		value = tonumber(Clean(value))
		if value then sum[key] = (sum[key] or 0) + sign * value end
	end
end

-- What the goals change of your characteristics, in the places they go to: { { name, change } }, the greatest first; nil while the
-- game fetches one of them.
function Plan.Stats()
	local sum, waiting, done = {}, false, {}
	EachGoal(function(one, place)
		local _, link = U.ItemInfo(one.item or one.id)
		if not link then
			U.LoadItem(one.id)
			waiting = true
			return
		end
		Add(sum, link, 1)
		-- (as many worn pieces leave as goals come; a two-handed goal takes the other hand's place too)
		done[place[1]] = (done[place[1]] or 0) + 1
		local worn = Clean(Safe(GetInventoryItemLink, "player", place[2][done[place[1]]]))
		if worn then Add(sum, worn, -1) end
		if place[1] == "main" and select(4, U.ItemInstant(one.id)) == "INVTYPE_2HWEAPON" and #Plan.List("off") == 0 then
			local off = Clean(Safe(GetInventoryItemLink, "player", 17))
			if off then Add(sum, off, -1) end
		end
	end)
	if waiting then return nil end
	local list = {}
	for key, change in pairs(sum) do
		local name = rawget(_G, key)
		if type(name) == "string" and math.abs(change) >= 1 and not key:find("SOCKET") then list[#list + 1] = { name = name, change = change } end
	end
	table.sort(list, function(a, b)
		if math.abs(a.change) ~= math.abs(b.change) then return math.abs(a.change) > math.abs(b.change) end
		return a.name < b.name
	end)
	return list
end
function Plan.StatWords(list)
	local words = {}
	for index = 1, math.min(STATS, #list) do words[index] = ("%s%d %s"):format(list[index].change > 0 and "+" or "", math.floor(list[index].change + 0.5), list[index].name) end
	if #list > STATS then words[#words + 1] = "+" .. (#list - STATS) end
	return table.concat(words, ", ")
end

-- A set's words in an item's tooltip: its name and its pieces, its bonuses with the pieces each asks. The patterns are the game's own.
local function Pattern(text, fallback)
	text = type(text) == "string" and text or fallback
	return "^" .. text:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%?%d*%$?s", "(.+)"):gsub("%%%%?%d*%$?d", "(%%d+)") .. "$"
end
local function SetWords(link)
	local data = Safe(C_TooltipInfo and C_TooltipInfo.GetHyperlink, link)
	local name, total, bonuses = nil, 0, {}
	local title, closed = Pattern(rawget(_G, "ITEM_SET_NAME"), "%s (%d/%d)"), Pattern(rawget(_G, "ITEM_SET_BONUS_GRAY"), "(%d) Set: %s")
	for _, line in ipairs(type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
		local text = Clean(line.leftText)
		if type(text) == "string" then
			local called, _, all = text:match(title)
			if called and not name then name, total = called, tonumber(all) or 0 end
			local asked, words = text:match(closed)
			if name and asked then bonuses[#bonuses + 1] = { at = tonumber(asked), text = words } end
		end
	end
	return name, total, bonuses
end

-- The sets of the plan, two goals at least: { { name, count, total, bonuses = { { at, text, on } } } }, the fullest first.
function Plan.Sets()
	local by, list = {}, {}
	EachGoal(function(one)
		local api = C_Item and C_Item.GetItemInfo or rawget(_G, "GetItemInfo")
		local values = { Safe(api, one.item or one.id) }
		local set = Clean(values[16])
		if set and Clean(values[2]) then
			by[set] = by[set] or { count = 0, link = Clean(values[2]) }
			by[set].count = by[set].count + 1
		end
	end)
	for _, set in pairs(by) do
		if set.count > 1 then
			set.name, set.total, set.bonuses = SetWords(set.link)
			for _, bonus in ipairs(set.bonuses) do bonus.on = bonus.at <= set.count end
			if set.name then list[#list + 1] = set end
		end
	end
	table.sort(list, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
	return list
end

-- What is to be done of a piece for the plan: added to what its source already offers.
function Plan.Actions(offer)
	local id = offer.judged.id
	local state = Plan.Has(id)
	local list = {}
	if state ~= "goal" and state then list[1] = { text = L.PLAN_AIM, tip = L.PLAN_AIM_DESC, run = function() Plan.Aim(id) end } end
	list[#list + 1] = state and { text = L.PLAN_REMOVE, tip = L.PLAN_REMOVE_DESC, run = function() Plan.Set(id, false) end }
		or { text = L.PLAN_ADD, tip = L.PLAN_ADD_DESC, run = function()
			local own = offer.judged.link
			-- (a piece with a suffix of its own is another piece: its link kept; any other by its number)
			local fields = U.ItemFields(own)
			local item = fields and (tonumber(fields[7]) or 0) ~= 0 and own or id
			Plan.Set(item, true, { from = offer.from, note = offer.kind ~= "auction" and offer.kind ~= "bags" and offer.note or nil, need = offer.need })
		end }
	return list
end

function ns.InitPlan()
	W.OwnGearPlan({ on = ns.On, has = function(id) return (Plan.Has(id)) end, set = Plan.Set })
	W.ItemVerdict(function(item)
		if ns.On() and Plan.Has(item.id) then return { keep = true, text = L.PLAN_VERDICT, weight = 90 } end
	end, "gearPlan")
end
