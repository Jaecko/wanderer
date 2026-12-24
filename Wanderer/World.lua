local _, ns = ...

-- Knowledge about what is hovered in the world: difficulty colors of the
-- original game, reputation with an NPC's faction, beasts a hunter can tame,
-- and the kills left before the next level.

local World = {}
ns.World = World

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

-- Difficulty ------------------------------------------------------------------------

-- isGreen(level, player, gap): whether a level under the yellow ones still gives something.
local function ScaleColor(level, player, isGreen)
	local gap = level - player
	if gap >= 5 then return 1, 0.1, 0.1 end
	if gap >= 3 then return 1, 0.5, 0.25 end
	if gap >= -2 then return 1, 0.82, 0 end
	if isGreen(level, player, gap) then return 0.25, 0.75, 0.25 end
	return 0.5, 0.5, 0.5
end

local function CreatureGreen(level, player) return level > ns.Util.GreyLevel(player) end

local function QuestGreen(level, player, gap)
	local green = Clean(Safe(GetQuestGreenRange))
	if green then return -gap <= green end
	return level > ns.Util.GreyLevel(player)
end

local function CreatureColor(level)
	return ScaleColor(level, Clean(Safe(UnitLevel, "player")) or level, CreatureGreen)
end

-- Color of a level compared to the player's: grey, green, yellow, orange, red.
-- forQuest: the quests' own scale (slightly different from creatures').
-- unit: the character itself, as the game's own frames color it (its
-- difficulty for you, not only its level); else the level alone.
local function PlainLevelColor(level, forQuest, unit)
	if unit and C_PlayerInfo and C_PlayerInfo.GetContentDifficultyCreatureForPlayer and GetDifficultyColor then
		local difficulty = Clean(Safe(C_PlayerInfo.GetContentDifficultyCreatureForPlayer, unit))
		local color = difficulty and Safe(GetDifficultyColor, difficulty)
		if type(color) == "table" and color.r then return color.r, color.g, color.b end
	end
	if not level or level <= 0 then return 1, 0.1, 0.1 end -- "??": far above you
	-- A quest: the quest log's own rule, the original game's (yellow only down to two levels under you, then
	-- green while it still gives something), not the newer function's wider yellow.
	if forQuest then
		local player = Clean(Safe(UnitEffectiveLevel, "player")) or Clean(Safe(UnitLevel, "player")) or level
		return ScaleColor(level, player, QuestGreen)
	end
	local color = Safe(GetCreatureDifficultyColor, level)
	if type(color) == "table" and color.r then return color.r, color.g, color.b end
	return CreatureColor(level)
end
-- (in the player's colour vision: the five tiers keep their order, in colors it tells apart, Skin.DifficultyRGB)
function World.LevelColor(level, forQuest, unit)
	return ns.Skin.DifficultyRGB(PlainLevelColor(level, forQuest, unit))
end

-- Reputation --------------------------------------------------------------------------

local factions = {} -- faction name -> { reaction, value, min, max, id }

-- (added to, never emptied: the game's list leaves out what is under a folded header; a header may hold a reputation too)
local function RefreshFactions()
	local Reputation = C_Reputation
	if Reputation and Reputation.GetNumFactions and Reputation.GetFactionDataByIndex then
		for i = 1, (Clean(Safe(Reputation.GetNumFactions)) or 0) do
			local data = Safe(Reputation.GetFactionDataByIndex, i)
			if type(data) == "table" and Clean(data.name) and (not data.isHeader or data.isHeaderWithRep) then
				factions[data.name] = { reaction = data.reaction, value = data.currentStanding,
					min = data.currentReactionThreshold, max = data.nextReactionThreshold, id = data.factionID }
			end
		end
	elseif GetNumFactions and GetFactionInfo then
		for i = 1, (Clean(Safe(GetNumFactions)) or 0) do
			local name, _, reaction, min, max, value, _, _, isHeader, _, hasRep, _, _, id = Safe(GetFactionInfo, i)
			if Clean(name) and (not isHeader or hasRep) then
				factions[name] = { reaction = reaction, value = value, min = min, max = max, id = id }
			end
		end
	end
end

-- Once a session, as soon as the game's list is there: its folded headers opened, all of it read, and folded again (found
-- by name, the places moving), so the game's own window keeps no trace.
local unfolded, unfolding = false, false
local function ReadFactions()
	if unfolding then return end
	local api = C_Reputation
	local many = api and (Clean(Safe(api.GetNumFactions)) or 0) or 0
	if unfolded or many == 0 or not (api.ExpandFactionHeader and api.CollapseFactionHeader) then return RefreshFactions() end
	unfolded = true
	local function Header(index)
		local data = Safe(api.GetFactionDataByIndex, index)
		local name = type(data) == "table" and data.isHeader and Clean(data.name)
		return name or nil, name and Clean(data.isCollapsed) == true
	end
	-- (what the game says of these moves is not a change of your reputation)
	unfolding = true
	-- (one by one, down the list: a folded header inside another folded one is seen once its own is open)
	local folded, row = {}, 1
	while row <= (Clean(Safe(api.GetNumFactions)) or 0) do
		local name, closed = Header(row)
		if closed then
			folded[#folded + 1] = name
			Safe(api.ExpandFactionHeader, row)
		end
		row = row + 1
	end
	RefreshFactions()
	-- (the inner ones first, while they are in sight)
	for at = #folded, 1, -1 do
		for index = 1, Clean(Safe(api.GetNumFactions)) or 0 do
			local name, closed = Header(index)
			if name == folded[at] and not closed then
				Safe(api.CollapseFactionHeader, index)
				break
			end
		end
	end
	C_Timer.After(0, function() unfolding = false end)
end

-- Your reputations: { [faction id] = standing (1 hated ... 8 exalted) }, those under a folded header too (their standing asked
-- again: the game's list no longer tells of them).
function World.Reputations()
	local out = {}
	for _, faction in pairs(factions) do
		local id = tonumber(Clean(faction.id))
		if id then
			local _, now = U.Faction(id)
			out[id] = tonumber(now) or tonumber(Clean(faction.reaction))
		end
	end
	return out
end

function World.IsFaction(text)
	return factions[text] ~= nil
end

-- The game writes an NPC's faction in its tooltip: "Stormwind". Returns the
-- line of the reputation with it: "Stormwind: Honored (45 %)".
function World.Reputation(lines)
	for _, line in ipairs(lines) do
		local faction = line.text and factions[line.text]
		if faction then
			local standing = _G["FACTION_STANDING_LABEL" .. tostring(faction.reaction)] or "?"
			local color = FACTION_BAR_COLORS and FACTION_BAR_COLORS[faction.reaction]
			local code = color and U.ColorCode(color.r, color.g, color.b) or "|cffffffff"
			local text = ns.L.LABEL_REPUTATION_LINE:format(line.text, code .. standing .. "|r")
			if faction.max and faction.min and faction.value and faction.max > faction.min then
				text = text .. " " .. ns.Skin.Colorize(("(%d %%)"):format(math.floor((faction.value - faction.min) / (faction.max - faction.min) * 100)), "muted")
			end
			return text
		end
	end
end

-- Tameable beasts (hunters) -------------------------------------------------------------

-- Lines the game uses for tameable beasts, when it provides them.
local TAMEABLE_GLOBALS = { "TAMEABLE", "TAMEABLE_EXOTIC", "UNIT_TAMEABLE" }

function World.IsTameable(lines)
	local _, class = Safe(UnitClass, "player")
	if class ~= "HUNTER" then return false end
	local texts = { ns.L.TAMEABLE_LINE }
	for _, name in ipairs(TAMEABLE_GLOBALS) do
		if type(_G[name]) == "string" then texts[#texts + 1] = _G[name] end
	end
	for _, line in ipairs(lines) do
		for _, text in ipairs(texts) do
			if line.text and line.text:find(text, 1, true) then return true end
		end
	end
	return false
end

-- Experience ---------------------------------------------------------------------------
-- Learned from the game's own messages ("Wolf dies, you gain 45 experience"),
-- for this session and this level: the real numbers, not a formula.

local xpByName, xpByLevel, levelByName = {}, {}, {}
local xpPatterns -- built from the game's messages, once

local function XPPatterns()
	if not xpPatterns then
		xpPatterns = {}
		for _, name in ipairs({ "COMBATLOG_XPGAIN_FIRSTPERSON", "COMBATLOG_XPGAIN_FIRSTPERSON_RESTED",
			"COMBATLOG_XPGAIN_FIRSTPERSON_GROUP", "COMBATLOG_XPGAIN_FIRSTPERSON_RAID" }) do
			local format = _G[name]
			if type(format) == "string" then
				local pattern, kinds = U.FormatPattern(format, true)
				xpPatterns[#xpPatterns + 1] = { pattern = pattern, kinds = kinds }
			end
		end
	end
	return xpPatterns
end

-- Name of the monster and experience gained, from a message of the game.
function World.ParseKillXP(message)
	message = Clean(message)
	if type(message) ~= "string" then return end
	for _, entry in ipairs(XPPatterns()) do
		local captures = { message:match(entry.pattern) }
		if captures[1] then
			local name, xp
			for i, kind in ipairs(entry.kinds) do
				if kind == "s" and not name then name = captures[i] end
				if kind == "d" and not xp then xp = tonumber(captures[i]) end
			end
			if name and xp then return name, xp end
		end
	end
end

-- The label tells the level of what it describes (to estimate unknown kills
-- of the same level).
function World.NoteLevel(name, level)
	name, level = Clean(name), Clean(level)
	if name and level then levelByName[name] = level end
end

-- About how many kills like this one before the next level, or nil.
function World.KillsToLevel(name, level)
	name, level = Clean(name), Clean(level)
	local xp = (name and xpByName[name]) or (level and xpByLevel[level])
	local current, maximum = Clean(Safe(UnitXP, "player")), Clean(Safe(UnitXPMax, "player"))
	if not (xp and xp > 0 and current and maximum and maximum > 0) then return end
	if Clean(Safe(IsPlayerAtEffectiveMaxLevel)) then return end
	return math.ceil((maximum - current) / xp)
end

local function OnXPMessage(message)
	local name, xp = World.ParseKillXP(message)
	if not name then return end
	xpByName[name] = xp
	local level = levelByName[name]
	if level then xpByLevel[level] = xp end
end

-- Events -------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("UPDATE_FACTION")
events:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:SetScript("OnEvent", function(_, event, message)
	if event == "CHAT_MSG_COMBAT_XP_GAIN" then
		OnXPMessage(message)
	elseif event == "PLAYER_LEVEL_UP" then
		-- Each kill is worth differently at the new level.
		wipe(xpByName)
		wipe(xpByLevel)
	else
		ReadFactions()
	end
end)
