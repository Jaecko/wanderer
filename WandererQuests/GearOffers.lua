local _, ns = ...
local L = ns.L

-- What the quests can give you to wear, for the family's gear sources (Wanderer's GearSources.lua): each reward of each quest
-- still open to you, its place, where you stand with it, its sheet and the way to it. Judged by who asks, nothing drawn here.

local W = Wanderer
local U = W and W.Util

local LATER = { level = true, shut = true } -- (not to be done yet, whatever the piece)

local function StateWords(quest, status)
	if status ~= "active" then return ns.StatusText(quest, status) end
	if ns.Ready(quest) then return L.NEXT_READY end
	local done, all = 0, 0
	for _, objective in ipairs(ns.Objectives(quest.id)) do
		all = all + 1
		if objective.done then done = done + 1 end
	end
	return all > 0 and L.NEXT_DOING:format(done, all) or L.STATUS_ACTIVE
end

local function Actions(quest, status)
	local list = { { text = L.NEXT_OPEN, tip = L.NEXT_OPEN_DESC, run = function() ns.Reveal(quest.id) end } }
	local words, who, info, tip = ns.MainAction(quest, status, ns.Asks(quest))
	if words then list[2] = { text = words, tip = tip, run = function() ns.Follow(who, info) end } end
	return list
end

local function Offers(most)
	if not ns.Settings() then return nil end
	local list = {}
	if not ns.HasData() then return list end
	ns.ReadYou()
	ns.EachRewardingQuest(ns.YourLevel() - ns.GEAR_BELOW, most, function(quest, status)
		local place = ns.AreaName(quest.zone) or L.QUESTS
		local tab, where = ns.PlaceOf(quest.id)
		local dungeon = ns.DUNGEONS and ns.DUNGEONS[quest.zone]
		local outing = { key = "area:" .. tostring(quest.zone), name = place, group = dungeon and (dungeon.raid and "raid" or "dungeon") or "zone", note = status == "active" and L.NEXT_OUTING or nil,
			open = function() if tab then ns.RevealPlace(tab, where) else ns.Reveal(quest.id) end end }
		local note
		for _, id in ipairs(ns.RewardIds(quest)) do
			note = note or ns.QuestName(quest) .. " · " .. StateWords(quest, status)
			list[#list + 1] = { item = id, level = quest.requiredLevel, from = L.NEXT_FROM:format(place), note = note, later = LATER[status],
				outing = outing, actions = function() return Actions(quest, status) end }
		end
	end)
	return list
end

function ns.InitGearOffers()
	W.RegisterGearSource("quest", { addon = L.QUESTS, offers = Offers })
	local told = U.Debounce(1, function() W.GearSourceChanged("quest") end)
	local frame = CreateFrame("Frame")
	U.Hear(frame, { "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "UNIT_QUEST_LOG_CHANGED" })
	frame:SetScript("OnEvent", told)
end
