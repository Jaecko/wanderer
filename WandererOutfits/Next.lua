local _, ns = ...
local L = ns.L

-- Your next piece: everything the family knows that is better for you than what you wear, place by place. Each source answers
-- for itself (Wanderer's GearSources.lua: quests, bosses, the auction house, your professions, merchants, raids), your bags
-- are read here; the pieces are judged a little at a time, never a frame held, by Wanderer's own verdict. Drawn by NextPage.lua.

local W = Wanderer
local U = W and W.Util
local Clean, Safe = U and U.Clean, U and U.Safe

local Clock = rawget(_G, "debugprofilestop") or function() return GetTime() * 1000 end

local Next = {}
ns.Next = Next

local AHEAD = 6 -- (levels over yours: "later")
local TOP = 60 -- (the plan: every level)
local BUDGET = 4 -- (milliseconds of a frame)
local WAIT = 10 -- (seconds without news of the items the game still fetches: done without them)
local GREAT = 15 -- (a gain counted at most so much for an outing: an empty place is not worth ten pieces)

-- The kinds, in their chips' order: the source's key, its words, whose it is (said when it is not there).
Next.KINDS = {
	{ key = "quest", words = L.QUESTS, addon = W.ModuleName("quests") }, { key = "boss", words = L.NEXT_KIND_BOSS, addon = W.ModuleName("adventures") },
	{ key = "auction", words = L.NEXT_KIND_AUCTION, addon = W.ModuleName("auction") }, { key = "craft", words = L.NEXT_KIND_CRAFT, addon = W.ModuleName("professions") },
	{ key = "merchant", words = L.NEXT_KIND_MERCHANT }, { key = "raid", words = L.RAIDS, addon = W.ModuleName("adventures") },
}

-- The places, head to ranged: { key, its slots } (the two rings, the two trinkets: one place).
Next.PLACES = {
	{ "head", { 1 } }, { "neck", { 2 } }, { "shoulder", { 3 } }, { "back", { 15 } }, { "chest", { 5 } }, { "wrist", { 9 } }, { "hand", { 10 } }, { "waist", { 6 } },
	{ "legs", { 7 } }, { "feet", { 8 } }, { "finger", { 11, 12 } }, { "trinket", { 13, 14 } }, { "main", { 16 } }, { "off", { 17 } }, { "ranged", { 18 } },
}
local PLACE_OF = { INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "back", INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest",
	INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hand", INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "finger",
	INVTYPE_TRINKET = "trinket", INVTYPE_WEAPON = "main", INVTYPE_2HWEAPON = "main", INVTYPE_WEAPONMAINHAND = "main", INVTYPE_WEAPONOFFHAND = "off",
	INVTYPE_SHIELD = "off", INVTYPE_HOLDABLE = "off", INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged", INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged" }

-- What a piece's outing is (outing.group: "zone", "dungeon", "raid"), by its source when it does not say; those without one: a place of their own (the way there is the same).
local GROUP_OF = { quest = "zone", merchant = "zone", boss = "dungeon", raid = "raid" }
local SITE_OF = { auction = L.NEXT_KIND_AUCTION, craft = L.NEXT_KIND_CRAFT, bags = L.NEXT_IN_BAGS, merchant = L.NEXT_KIND_MERCHANT, quest = L.QUESTS, boss = L.NEXT_KIND_BOSS,
	raid = L.RAIDS }
local RANK = { zone = 1, dungeon = 2, raid = 3 } -- (a place that is several: what it is most)
-- The groups of places, in their order.
Next.GROUPS = { { "zone", L.NEXT_GROUP_ZONES }, { "dungeon", L.DUNGEONS }, { "raid", L.RAIDS }, { "other", L.NEXT_GROUP_OTHER } }

-- This character's choices: later (what comes in a few levels), off (the kinds left aside; the raids at first), place (the one shown),
-- sites (the pieces by where they are, not by where they are worn), site (the one shown then).
function Next.Prefs()
	local prefs = U.Sub(ns.DB(), "next")
	if type(prefs.off) ~= "table" then prefs.off = { raid = true } end
	return prefs
end

-- The place an item goes to, by its key (nil: not gear you wear).
function Next.PlaceOf(item) return PLACE_OF[W.GearFits(item) or ""] end

local function Level() return Clean(Safe(UnitLevel, "player")) or 1 end

-- The link of what you wear in a slot.
local function Worn(slot) return Clean(Safe(GetInventoryItemLink, "player", slot)) end
Next.Worn = Worn

-- A piece's characteristics added to a sum (sign -1: taken away).
function Next.AddStats(sum, link, sign)
	for key, value in pairs(U.ItemStats(link)) do
		value = tonumber(Clean(value))
		if value then sum[key] = (sum[key] or 0) + sign * value end
	end
end

-- What your bags hold ---------------------------------------------------------------------------------------------------------

-- The place a piece of your bags goes to: an empty one, else the one worth less to you.
local function SlotFor(place)
	local best, least
	for _, slot in ipairs(place[2]) do
		local worn = Worn(slot)
		local worth = worn and W.UpgradeScore(worn) or -1
		if not least or worth < least then best, least = slot, worth end
	end
	return best
end

function Next.PlaceByKey(key)
	for _, place in ipairs(Next.PLACES) do if place[1] == key then return place end end
end
local PlaceByKey = Next.PlaceByKey

-- The area of the dungeon or raid an offer or a site is of (nil: elsewhere), for the way to its entrance.
function Next.Area(to) return to and tonumber(tostring(to.key):match("^area:(%d+)$")) or nil end

local function InBags()
	local list = {}
	U.EachBagItem(function(bag, slot, info)
		local link = Clean(info.hyperlink)
		if link and W.GearFits(link) then
			list[#list + 1] = { item = link, from = L.NEXT_IN_BAGS, actions = function(offer)
				return { { text = L.NEXT_PUT_ON, tip = L.NEXT_PUT_ON_DESC, run = function()
					-- (the bags moved since: the piece is no longer there, nothing is put on)
					local now = Safe(C_Container and C_Container.GetContainerItemInfo, bag, slot)
					if type(now) == "table" and Clean(now.hyperlink) == link then ns.SheetPutOn(SlotFor(PlaceByKey(offer.place)), { bag = bag, place = slot }) end
				end } }
			end }
		end
	end)
	return list
end

-- Gathered --------------------------------------------------------------------------------------------------------------------

local found, sources -- the last gathering done: every better piece { ..., kind, place, judged, need }; kind -> { on, say }
local run -- the one under way: { found, sources, raw, at (the next to judge), waiting, place (the plan's: this place alone, every level) }
local planned -- the plan's last gathering: { place, found }
local everything -- what every source said for the plan: { raw, sources }, asked once
local wanted = false -- (the page is shown)
local changed = U.Signal()
Next.OnChanged = changed.On

local worker = CreateFrame("Frame")
worker:Hide()

-- An offer judged: kept when it is better for you; true when the game still fetches the item.
local function Weigh(offer)
	local place = PLACE_OF[W.GearFits(offer.item) or ""]
	if not place or run.place and run.place ~= place then return false end
	local one = W.JudgeItem(offer.item)
	if one == nil or (one and one.state == "unknown") then return true end
	if one and one.better then
		offer.place, offer.judged, offer.need = place, one, math.max(offer.level or 0, one.level)
		-- (what its source offers to do, then the plan's own)
		if not offer.planned then
			local own = offer.actions
			offer.planned = true
			offer.actions = function(self)
				local list = { unpack(own and own(self) or {}) } -- (a list of its own: a source may give the same one each time)
				local go = U.DoorGo(Next.Area(self.site or self.outing))
				if go then list[#list + 1] = { text = L.GO_THERE, tip = L.DOOR_GO_DESC, run = go } end
				for _, act in ipairs(ns.Plan.Actions(self)) do list[#list + 1] = act end
				return list
			end
		end
		run.found[#run.found + 1] = offer
	end
	return false
end

local function Done()
	worker:Hide()
	if run.place then planned, run = { place = run.place, found = run.found }, nil
	else found, sources, run = run.found, run.sources, nil end
	changed.Fire()
end

local function Ask(kind, offers, most)
	local ok, list, say = pcall(offers, most)
	list = ok and type(list) == "table" and list or nil
	for _, offer in ipairs(list or {}) do
		offer.kind = kind
		run.raw[#run.raw + 1] = offer
	end
	return { on = list ~= nil, say = say }
end

-- One frame's work: a source asked, or pieces judged for as long as the frame can give.
worker:SetScript("OnUpdate", function()
	if not run then return worker:Hide() end
	run.step = run.step + 1
	local kind = Next.KINDS[run.step]
	if kind then
		local source = W.GearSource(kind.key)
		if source then run.sources[kind.key] = Ask(kind.key, source.offers, run.place and math.max(TOP, Level()) or Level() + AHEAD) end
		return
	end
	if run.place and not everything then everything = { raw = { unpack(run.raw) }, sources = run.sources } end
	local started = Clock()
	while run.raw[run.at] do
		local offer = run.raw[run.at]
		run.at = run.at + 1
		if Weigh(offer) then run.waiting[#run.waiting + 1] = offer end
		if Clock() - started > BUDGET then return end
	end
	if not run.waiting[1] or GetTime() - run.news > WAIT then return Done() end
	-- (the rest is on its way: awake again when it comes, or once it was waited for enough)
	worker:Hide()
	local mine = run
	C_Timer.After(WAIT + 0.1, function() if run == mine then worker:Show() end end)
end)

-- (an item waited for has come: those waiting judged again)
local more = U and U.Debounce(0.2, function()
	if not (run and run.waiting[1]) then
		-- (a goal of the plan the game had not told yet: the page drawn again)
		if Next.goalLate and wanted then
			Next.goalLate = nil
			changed.Fire()
		end
		return
	end
	run.news = GetTime()
	for _, offer in ipairs(run.waiting) do run.raw[#run.raw + 1] = offer end
	run.waiting = {}
	worker:Show()
end)

-- (the plan's tab: one place at a time, what the sources said kept from one place to the next)
function Next.Gather(place)
	if place and everything then
		run = { found = {}, sources = everything.sources, raw = { unpack(everything.raw) }, waiting = {}, at = 1, step = #Next.KINDS, news = GetTime(), place = place }
		return worker:Show()
	end
	run = { found = {}, sources = {}, raw = {}, waiting = {}, at = 1, step = 0, news = GetTime(), place = place }
	Ask("bags", InBags)
	worker:Show()
end
function Next.Busy() return run ~= nil end
-- What is shown now, gathered when it is not known nor on its way.
function Next.Want()
	local place = Next.PlanPlace()
	if wanted and not Next.Known(place) and not (run and run.place == place) then Next.Gather(place) end
end
function Next.Known(place)
	if place then return planned ~= nil and planned.place == place end
	return found ~= nil
end
function Next.Source(key)
	local from = Next.Prefs().plan and everything and everything.sources or sources
	return from and from[key] or nil
end

-- Shown -----------------------------------------------------------------------------------------------------------------------

local function Better(a, b)
	local x, y = a.judged.percent or 0, b.judged.percent or 0
	if x ~= y then return x > y end
	if a.worth ~= b.worth then return a.worth > b.worth end
	if a.need ~= b.need then return a.need < b.need end
	return a.judged.id < b.judged.id
end

-- The same piece twice from the same kind (two bosses, two quests): the surer, then the cheaper one.
local function Surer(a, b)
	if (a.chance or 0) ~= (b.chance or 0) then return (a.chance or 0) > (b.chance or 0) end
	return (a.price or math.huge) < (b.price or math.huge)
end

-- The place an offer is found at, made when it is the first one there: two sources of one place (its quests, its bosses, its
-- merchants) meet by their key, else by its name.
local function SiteOf(sites, list, offer)
	local to = offer.site or offer.outing
	local key, name = to and to.key or offer.kind, to and to.name or SITE_OF[offer.kind]
	local one = sites[key] or sites["=" .. name]
	if not one then
		one = { key = key, name = name, group = "other", offers = {}, best = {}, gains = {}, items = {}, sum = 0, pieces = 0, places = 0 }
		list[#list + 1] = one
	end
	sites[key], sites["=" .. name] = one, one
	local group = to and to.group or GROUP_OF[offer.kind]
	if (RANK[group] or 0) > (RANK[one.group] or 0) then one.group = group end
	one.open, one.note = one.open or (to and to.open), one.note or (to and to.note)
	return one
end

-- What to show for your choices: { places = place's key -> its offers, the best first, counts = kind -> pieces, better = how many
-- places can be better, best = the piece that brings the most of all, outings = the outings that bring the most, coming = place's key -> the level of its next known piece,
-- sites = every place where something is, in its group's order, what brings the most first, site = key -> that place }.
function Next.View()
	local prefs, level = Next.Prefs(), Level()
	local view = { places = {}, counts = {}, better = 0, outings = {}, coming = {}, sites = {}, site = {} }
	local best = {}
	for _, offer in ipairs(found or {}) do
		local late = offer.later or offer.need > level
		if late and offer.need > level and not prefs.off[offer.kind] then
			view.coming[offer.place] = math.min(view.coming[offer.place] or offer.need, offer.need)
		end
		if late == (prefs.later and true or false) then
			local key = offer.kind .. ":" .. offer.judged.link
			if not best[key] then view.counts[offer.kind] = (view.counts[offer.kind] or 0) + 1 end
			if not best[key] or Surer(offer, best[key]) then best[key] = offer end
			if offer.kind == "bags" or not prefs.off[offer.kind] then
				local one = SiteOf(view.site, view.sites, offer)
				if not one.best[key] or Surer(offer, one.best[key]) then one.best[key] = offer end
			end
		end
	end
	local outings = {}
	for _, offer in pairs(best) do
		if offer.kind == "bags" or not prefs.off[offer.kind] then
			offer.worth = offer.worth or W.UpgradeScore(offer.judged.link) or 0
			local list = view.places[offer.place]
			if not list then
				list, view.better = {}, view.better + 1
				view.places[offer.place] = list
			end
			list[#list + 1] = offer
			local to = offer.outing
			if to then
				local one = outings[to.key] or { key = to.key, name = to.name, offers = {}, gains = {}, items = {}, quests = {}, sum = 0, pieces = 0, tasks = 0 }
				outings[to.key] = one
				one.open, one.note, one.say = one.open or to.open, one.note or to.note, one.say or to.say
				one.offers[#one.offers + 1] = offer
				if not one.items[offer.judged.id] then one.items[offer.judged.id], one.pieces = true, one.pieces + 1 end
				if offer.kind == "quest" and not one.quests[offer.note] then one.quests[offer.note], one.tasks = true, one.tasks + 1 end
				one.gains[offer.place] = math.max(one.gains[offer.place] or 0, math.min(GREAT, offer.judged.percent or 0))
			end
		end
	end
	for _, list in pairs(view.places) do
		table.sort(list, Better)
		if not view.best or Better(list[1], view.best) then view.best = list[1] end
	end
	for _, one in pairs(outings) do
		for _, gain in pairs(one.gains) do one.sum = one.sum + gain end
		view.outings[#view.outings + 1] = one
	end
	table.sort(view.outings, function(a, b)
		if a.sum ~= b.sum then return a.sum > b.sum end
		return a.key < b.key
	end)
	for _, one in ipairs(view.sites) do
		for _, offer in pairs(one.best) do
			offer.worth = offer.worth or W.UpgradeScore(offer.judged.link) or 0
			one.offers[#one.offers + 1] = offer
			if not one.items[offer.judged.id] then one.items[offer.judged.id], one.pieces = true, one.pieces + 1 end
			if not one.gains[offer.place] then one.places = one.places + 1 end
			one.gains[offer.place] = math.max(one.gains[offer.place] or 0, math.min(GREAT, offer.judged.percent or 0))
		end
		for _, gain in pairs(one.gains) do one.sum = one.sum + gain end
		table.sort(one.offers, Better)
	end
	local order = {}
	for index, group in ipairs(Next.GROUPS) do order[group[1]] = index end
	table.sort(view.sites, function(a, b)
		if a.group ~= b.group then return order[a.group] < order[b.group] end
		if a.sum ~= b.sum then return a.sum > b.sum end
		return a.name < b.name
	end)
	return view
end

-- Your characteristics if you wore the best piece of each place -------------------------------------------------------------

-- The game's name of each, the items' key of it, the game's number of the attribute (none: armor).
local STATS = {
	{ "SPELL_STAT1_NAME", "ITEM_MOD_STRENGTH_SHORT", 1 }, { "SPELL_STAT2_NAME", "ITEM_MOD_AGILITY_SHORT", 2 },
	{ "SPELL_STAT3_NAME", "ITEM_MOD_STAMINA_SHORT", 3 }, { "SPELL_STAT4_NAME", "ITEM_MOD_INTELLECT_SHORT", 4 },
	{ "SPELL_STAT5_NAME", "ITEM_MOD_SPIRIT_SHORT", 5 }, { "ARMOR", "RESISTANCE0_NAME" },
}

local function WornWorth(slot)
	local link = Worn(slot)
	return link and W.UpgradeScore(link) or -1
end
local function Kind(link) return Clean(select(4, U.ItemInstant(link or 0))) end

-- The pieces the page puts forward, each with the worn places it takes: { offer, slot, ... }. Never one piece twice, never
-- a two-handed weapon beside another hand.
local function Swaps(view)
	local swaps = {}
	for _, place in ipairs(Next.PLACES) do
		local key, offers = place[1], view.places[place[1]]
		if offers and key ~= "main" and key ~= "off" then
			-- (the weaker worn one leaves first; the second piece only if it is worth more than the other)
			local slots = { unpack(place[2]) }
			if slots[2] and WornWorth(slots[2]) < WornWorth(slots[1]) then slots[1], slots[2] = slots[2], slots[1] end
			local taken, used = 0, {}
			for _, offer in ipairs(offers) do
				local slot = slots[taken + 1]
				if not slot then break end
				if not used[offer.judged.id] and (taken == 0 or offer.worth > WornWorth(slot)) then
					used[offer.judged.id], taken = true, taken + 1
					swaps[#swaps + 1] = { offer, slot }
				end
			end
		end
	end
	local main, off = view.places.main and view.places.main[1], view.places.off and view.places.off[1]
	local kind = main and W.GearFits(main.judged.link)
	-- (a two-handed weapon or the other hand's piece: the one that brings more)
	if kind == "INVTYPE_2HWEAPON" and off then
		if (off.judged.percent or 0) > (main.judged.percent or 0) then main = nil else off = nil end
	end
	if main then
		local slot = 16
		-- (a one-handed weapon in the weaker hand, when you may hold two)
		if kind == "INVTYPE_WEAPON" and Worn(16) and Clean(Safe(rawget(_G, "CanDualWield"))) and Kind(Worn(16)) ~= "INVTYPE_2HWEAPON" then
			local held = Worn(17) and Kind(Worn(17))
			if (not held or held == "INVTYPE_WEAPON" or held == "INVTYPE_WEAPONOFFHAND") and WornWorth(17) < WornWorth(16) then slot = 17 end
		end
		if slot == 17 and off then
			if (off.judged.percent or 0) > (main.judged.percent or 0) then main = nil else off = nil end
		end
		if main then swaps[#swaps + 1] = { main, slot, kind == "INVTYPE_2HWEAPON" and 17 or nil } end
	end
	if off then swaps[#swaps + 1] = { off, 17 } end
	return swaps
end

-- Your characteristics now and with those pieces: { { name, now, with } }; nil while the pieces are sought, before you say
-- what you play, or when none of them would change.
function Next.Stats(view)
	if Next.Busy() or not Next.Known() or not W.ComparisonOn() or not W.PlayChoice() then return nil end
	local sum = {}
	local Add = Next.AddStats
	for _, swap in ipairs(Swaps(view)) do
		Add(sum, swap[1].judged.link, 1)
		for index = 2, 3 do
			local worn = swap[index] and Worn(swap[index])
			if worn then Add(sum, worn, -1) end
		end
	end
	local list, changed_ = {}, false
	for index, stat in ipairs(STATS) do
		local now
		if stat[3] then now = select(2, Safe(UnitStat, "player", stat[3]))
		else now = select(2, Safe(UnitArmor, "player")) end
		now = Clean(now)
		if not now then return nil end
		local change = math.floor((sum[stat[2]] or 0) + 0.5)
		changed_ = changed_ or change ~= 0
		list[index] = { name = rawget(_G, stat[1]) or stat[1], now = now, with = now + change }
	end
	return changed_ and list or nil
end

-- The plan of one place: { offers = what you chose, the goal first, then what could be, the best first, counts = kind -> pieces }.
function Next.PlanView(place)
	local off = U.Sub(Next.Prefs(), "planOff")
	local view, best, chosen = { offers = {}, counts = {} }, {}, {}
	for _, offer in ipairs(planned and planned.place == place and planned.found or {}) do
		local key = offer.judged.link
		if not best[key] or Surer(offer, best[key]) then best[key] = offer end
	end
	local rest = {}
	for _, offer in pairs(best) do
		view.counts[offer.kind] = (view.counts[offer.kind] or 0) + 1
		offer.worth = offer.worth or W.UpgradeScore(offer.judged.link) or 0
		if ns.Plan.Has(offer.judged.id) then chosen[offer.judged.id] = offer
		elseif offer.kind == "bags" or not off[offer.kind] then rest[#rest + 1] = offer end
	end
	table.sort(rest, Better)
	for _, one in ipairs(ns.Plan.List(place)) do
		local offer = chosen[one.id]
		if not offer then
			-- (no source tells of it now, or it is no longer better: as it was when you chose it)
			local judged = W.JudgeItem(one.item or one.id)
			if not judged then Next.goalLate = true end
			if judged then offer = { kind = "plan", place = place, judged = judged, need = one.need or judged.level, from = one.from, note = one.note, actions = ns.Plan.Actions } end
		end
		if offer then view.offers[#view.offers + 1] = offer end
	end
	for _, offer in ipairs(rest) do view.offers[#view.offers + 1] = offer end
	return view
end

-- The place where most of the plan's missing goals are: { name, count, open }, nil when none says where.
function Next.PlanOuting()
	local sites, best = {}, nil
	local seen = {}
	for _, offer in ipairs(everything and everything.raw or {}) do
		local id, to = tonumber(offer.item) or U.ItemID(offer.item), offer.outing or offer.site
		if to and offer.kind ~= "auction" and ns.Plan.Has(id) == "goal" and U.ItemCount(id, true) == 0 and not seen[to.name .. id] then
			seen[to.name .. id] = true
			local one = sites[to.name] or { name = to.name, count = 0, open = to.open }
			sites[to.name], one.count = one, one.count + 1
			if not best or one.count > best.count or one.count == best.count and one.name < best.name then best = one end
		end
	end
	return best
end

-- Listens only while the page is shown (NextPage.lua): what you wear, your bags, a source, the items come.
local again = U and U.Debounce(0.6, function()
	if not wanted then return end
	-- (the tab shown is read again; the other one when it comes back)
	everything = nil
	local place = Next.PlanPlace()
	if place then found, sources = nil, nil else planned = nil end
	Next.Gather(place)
end)
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function() again() end)
function Next.Watch(on)
	wanted = on and true or false
	U.Hear(frame, { "BAG_UPDATE_DELAYED", "PLAYER_MONEY", "PLAYER_LEVEL_UP" }, wanted)
	if wanted then Next.Gather(Next.PlanPlace()) else
		run, everything, planned = nil, nil, nil
		worker:Hide()
	end
end

-- The place of the plan shown; nil in the other tabs.
function Next.PlanPlace()
	local prefs = Next.Prefs()
	return prefs.plan and (PlaceByKey(prefs.place) or Next.PLACES[1])[1] or nil
end

function ns.InitNext()
	ns.InitMerchants()
	ns.InitPlan()
	W.OnGearPlan(changed.Fire)
	W.OnItemJudged(function() more() end)
	W.OnComparisonChanged(function() if wanted then again() end end)
	W.OnGearSource(function() if wanted then again() end end)
end
function Next.Forget() found, sources, run, planned, everything = nil, nil, nil, nil, nil end -- (tests)
