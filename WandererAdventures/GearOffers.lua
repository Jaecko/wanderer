local _, ns = ...
local L = ns.L

-- What the bosses can leave you to wear, for the family's gear sources (Wanderer's GearSources.lua): each piece of each boss of
-- the game's dungeons, then of its raids, its chance, its page and the groups that go there. Judged by who asks.

local W = Wanderer
local U = W and W.Util

-- Groups of the last search with a free place for your role, for a place (nil: not searched, or none). Nothing is searched here.
local function Groups(category, activity)
	local snapshot = ns.Snapshot(category)
	local count = snapshot and ns.Needing(snapshot.byActivity[activity.id], ns.Role()) or 0
	return count > 0 and (count == 1 and L.NEED_LINE_ONE or L.NEED_LINE):format(count, ns.RoleWord(ns.Role())) or nil
end

-- "Name of the boss · 32 %", or how many times you saw it fall when nobody knows its chance.
local function Note(boss, item)
	if item.chance then return boss.name .. " · " .. L.NEXT_CHANCE:format(L.CHANCE:format(item.chance < 1 and "< 1" or tostring(item.chance))) end
	return item.found and boss.name .. " · " .. L.SEEN_TIMES:format(item.found) or boss.name
end

local function Offers(page, words, most)
	if not ns.On() then return nil end
	local list, seen = {}, {}
	for _, activity in ipairs(ns.Activities(ns.CATEGORIES[page])) do
		-- (the wings of one place share its bosses: once, at its first level)
		if activity.map and not seen[activity.map] and activity.low <= most and ns.Loot.Has(activity.map) then
			seen[activity.map] = true
			local area = ns.Loot.Area(activity.map)
			local outing = { key = "area:" .. tostring(area or activity.map), name = activity.name, note = Groups(ns.CATEGORIES[page], activity),
				open = function() ns.OpenPlace(page, activity.id, "bosses") end }
			for _, boss in ipairs(ns.Loot.Bosses(activity.map)) do
				for _, item in ipairs(boss.items) do
					list[#list + 1] = { item = item.id, level = activity.low, from = words:format(activity.name), note = Note(boss, item), chance = item.chance,
						outing = outing, actions = function()
							return { { text = L.NEXT_BOSS, tip = L.NEXT_BOSS_DESC, run = function() ns.OpenPlace(page, activity.id, "bosses", boss.id) end },
								{ text = L.NEXT_GROUP, tip = L.NEXT_GROUP_DESC, run = function() ns.OpenPlace(page, activity.id, "groups") end } }
						end }
				end
			end
		end
	end
	return list
end

-- At the door of a dungeon or a raid: the pieces of your gear plan its bosses have, still to get, each with its boss.
local DOOR_MOST = 4
local function Door(map)
	local plan = ns.On() and W.GearPlan()
	if not (plan and map) then return nil end
	local list, seen = {}, {}
	for _, boss in ipairs(ns.Loot.Bosses(map)) do
		for _, item in ipairs(boss.items) do
			if plan.has(item.id) and not seen[item.id] and U.ItemCount(item.id, true) == 0 then
				seen[item.id] = true
				list[#list + 1] = ("%s (%s)"):format((U.ItemLabel(item.id)), boss.name)
			end
		end
	end
	if not list[1] then return nil end
	local more = #list - DOOR_MOST
	if more > 0 then list = { unpack(list, 1, DOOR_MOST) } list[#list + 1] = "+" .. more end
	return L.PLAN_DOOR:format(table.concat(list, ", "))
end

function ns.InitGearOffers()
	W.ThresholdLine(Door, "gearPlan")
	W.OnGearPlan(ns.Changed)
	W.RegisterGearSource("boss", { addon = W.ModuleName("adventures"), offers = function(most) return Offers("dungeons", L.NEXT_FROM, most) end })
	W.RegisterGearSource("raid", { addon = W.ModuleName("adventures"), offers = function(most) return Offers("raids", L.NEXT_FROM_RAID, most) end })
end
