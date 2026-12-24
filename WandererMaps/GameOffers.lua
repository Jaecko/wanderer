local _, ns = ...

-- The quests to take the game itself shows on its map ("!", the server's own list), read for the atlas by the same rules as the
-- game's own map (its QuestOfferDataProvider): neither taken, nor hidden by your choices of tracking, nor starting elsewhere. Asked of the
-- server once a map; the atlas is drawn again when they come.

local U = Wanderer and Wanderer.Util
local Safe, Clean = U and U.Safe, U and U.Clean
local EMPTY = {}

local requested -- the map last asked for

local function Tracked(name) return C_Minimap ~= nil and Clean(Safe(C_Minimap[name])) and true or false end

local function Wanted(info, map)
	if Clean(info.inProgress) then return false end
	if Clean(info.isHidden) and not Tracked("IsTrackingHiddenQuests") then return false end
	if Clean(info.isLocalStory) and Clean(Safe(GetCVarBool, "questPOILocalStory")) == false then return false end
	local start = tonumber(Clean(info.startMapID)) or 0
	if start > 0 and start ~= map and not Clean(Safe(MapUtil and MapUtil.IsChildMapCached, start, map)) then return false end
	if Clean(info.isAccountCompleted) and not Tracked("IsTrackingAccountCompletedQuests") then
		return Clean(Safe(C_QuestLine.QuestLineIgnoresAccountCompletedFiltering, map, info.questLineID))
			or Clean(Safe(C_QuestLog and C_QuestLog.QuestIgnoresAccountCompletedFiltering, info.questID)) and true or false
	end
	return true
end

-- The game's quests to take on a map: a list of { id, title, x, y }, each quest once.
function ns.GameOffers(map)
	local api = C_QuestLine
	if not (map and api and api.GetAvailableQuestLines) then return EMPTY end
	if requested ~= map then
		requested = map
		Safe(api.RequestQuestLinesForMap, map)
	end
	local found, seen = {}, {}
	local function Take(info)
		if type(info) ~= "table" then return end
		local id, x, y, title = Clean(info.questID), Clean(info.x), Clean(info.y), Clean(info.questName)
		if not (id and x and y and title) or title == "" or seen[id] then return end
		seen[id] = true
		if Wanted(info, map) then found[#found + 1] = { id = id, title = title, x = x, y = y } end
	end
	local lines = Safe(api.GetAvailableQuestLines, map)
	for _, info in ipairs(type(lines) == "table" and lines or EMPTY) do Take(info) end
	local forced = Safe(api.GetForceVisibleQuests, map)
	for _, id in ipairs(type(forced) == "table" and forced or EMPTY) do Take(Safe(api.GetQuestLineInfo, id, map)) end
	return found
end

-- (QUESTLINE_UPDATE's word: the list must be asked for again; the atlas closed: asked again at its next opening)
function ns.ForgetGameOffers() requested = nil end
