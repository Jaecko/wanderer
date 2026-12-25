local _, ns = ...
local L = ns.L

-- Elite and group quests, said where the game says nothing: a line under the
-- quest's title in its scene ("Elite · group of 3"), before you say yes, and
-- a mark in the list of what a character offers. (The quest log and the
-- tracker already show it.)

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local function On()
	local db = ns.db
	return db and db.enabled and db.quest and db.quest.tags and true or false
end

-- What a quest asks: elite, its kind (dungeon, raid, pvp), the players advised.
-- inDialog: the quest offered by a character (not in the log yet).
function ns.QuestTag(questID, inDialog)
	questID = tonumber(questID)
	if not questID then return nil end
	local kind, elite, group = U.QuestTag(questID)
	if inDialog and not (group and group > 1) then group = Clean(Safe(GetSuggestedGroupNum)) end
	group = group and group > 1 and group or nil
	if not (elite or kind or group) then return nil end
	return { elite = elite, kind = kind, group = group }
end

-- "Elite · group of 3" (short: "Elite · 3", for the tracker and the lists).
function ns.QuestTagText(questID, inDialog, short)
	local tag = ns.QuestTag(questID, inDialog)
	if not tag then return nil end
	local parts = {}
	if tag.elite then parts[#parts + 1] = L.QUEST_ELITE end
	if tag.kind then parts[#parts + 1] = L["QUEST_KIND_" .. tag.kind:upper()] end
	if tag.group then parts[#parts + 1] = short and tostring(tag.group) or L.QUEST_GROUP:format(tag.group) end
	return table.concat(parts, " · ")
end

-- The quest's scene: the line under its title, in capitals (the scene gives it its color, on paper or not).
function ns.QuestSceneTag(questID)
	if not On() then return nil end
	local text = ns.QuestTagText(questID, true)
	return text and U.Upper(text) or nil
end

-- The little sign of a quest born with Forever, from the Quests module (its mark, and its words for the tip): "" when it
-- is not one, when the setting is off there, or when that addon is not here (or older: no call made).
local FOREVER_SIZE = 14
function ns.QuestForeverMark(questID, size)
	local quests = _G.WandererQuests
	questID = tonumber(questID)
	if not (questID and type(quests) == "table" and quests.ForeverMark) then return "" end
	local ok, mark = pcall(quests.ForeverMark, questID, size or FOREVER_SIZE)
	return ok and type(mark) == "string" and mark or ""
end

function ns.QuestForeverWords()
	local words = type(_G.WandererQuests) == "table" and _G.WandererQuests.FOREVER_WORDS
	return type(words) == "string" and words ~= "" and words or nil
end

-- A quest in a character's list: its mark after its name.
function ns.QuestChoiceTag(questID)
	if not On() then return "" end
	local text = ns.QuestTagText(questID, false, true)
	return text and "  (" .. text .. ")" or ""
end
