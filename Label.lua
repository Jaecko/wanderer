local _, ns = ...
local L = ns.L

-- Floating label shown while hovering a character (above its head when it has
-- a nameplate, otherwise next to the cursor) or a gatherable object.
-- Since Midnight, some unit information can be "secret" in combat or in
-- instances: those values may be displayed but never compared or combined,
-- so every read is guarded and simply skipped when it is protected.
--
-- Hovering runs a full analysis (tooltip lines, profession, quest, loot...),
-- repeated every SCAN_DELAY, and a light refresh of the changing parts
-- (health, target, status, threat) every REFRESH_DELAY.
--
-- Look: drawn by the shared engine (Skin.lua), like every Wanderer window.

-- The character described: the one hovered, or (option) your target when
-- nothing is hovered. TARGET: what that character looks at.
local UNIT = "mouseover"
local TARGET = "mouseovertarget"
local FADE_IN, FADE_OUT = 0.2, 0.25
local HEALTH_HEIGHT = 4
local POWER_HEIGHT = 3
-- What the unit targets: a block under a thin line.
local TARGET_PORTRAIT = 30
local TARGET_GAP = 6
local TARGET_BAR_HEIGHT = 4
local TARGET_BAR_WIDTH = 90
local TARGET_POWER_HEIGHT = 2
local LINE_GAP = 2 -- as between the lines of the game's tooltips
local RANK_ICON_SIZE = 20
local PORTRAIT_SIZE = 40 -- the hovered character's portrait, left of the label
local PORTRAIT_GAP = 8
local FALLBACK_WIDTH, FALLBACK_HEIGHT = 160, 16
local FISH_ICON = "Interface\\Icons\\Trade_Fishing"
local REFRESH_DELAY = 0.2
local SCAN_DELAY = 1
local ALERT_SOUND_DELAY = 60 -- seconds before the same player can trigger the sound again
local HEAD_OFFSET = 4
local HOLD_GRACE = 0.4 -- seconds the label waits after a click before leaving
local MAX_QUEST_LINES = 3 -- (shown, Shift shows all; all are read, so the quest's state stays right)
-- What the label says: your choices, or in a fight (option) only what matters
-- for it: level and difficulty, rank, health and power, the spell cast, who
-- it looks at, a monster not yet yours, your quest objectives. A Shift look
-- stays yours to ask.
local COMBAT_CONTENT = { showLevel = true, showDifficulty = true, showClassification = true, showHealth = true,
	showPower = true, showCasts = true, showTarget = true, untagged = true, shiftDetails = true, showQuests = true }
local contentKeys = {}
for _, key in ipairs(ns.LABEL_CONTENT_KEYS) do contentKeys[key] = true end
contentKeys.showPower = true
local combatView = setmetatable({}, { __index = function(_, key)
	if contentKeys[key] and not COMBAT_CONTENT[key] then return false end
	return ns.db.label[key]
end })

local function Content()
	if ns.inCombat and ns.db.label.combatLight then return combatView end
	return ns.db.label
end

local LOOT_ICON = "Interface\\Icons\\INV_Misc_Bag_08"
local INTERACT_ICON = "Interface\\Cursor\\Interact"
local TAME_ICON = "Interface\\Icons\\Ability_Hunter_BeastTaming"
local MAX_OBJECT_DETAILS = 2
-- Only characters present in the game fonts (Latin-1): no arrows or bullets.
local SEPARATOR = ns.Util.SEPARATOR

local U = ns.Util
local Safe, Clean, IsSecret = U.Safe, U.Clean, U.IsSecret
local Measure, IsOverWorld, HasAtlas = U.Measure, U.IsOverWorld, U.HasAtlas
-- Words in one of the family's colors (its role).
local function Paint(text, role) return ns.Skin.ScreenColorize(text, role) end

-- The game draws a text a little wider than it measures it (more so at some
-- interface scales): the label keeps a margin, so nothing ever overflows.
local TEXT_SLACK = 1.1 -- measured: up to 7 % in game
local function TextWidth(fontString, fallback)
	return math.ceil(Measure(fontString, "GetStringWidth", fallback) * TEXT_SLACK) + 6
end
local World = ns.World

local REACTION_COLORS = {
	hostile = { 1, 0.32, 0.28 },
	neutral = { 1, 0.85, 0.35 },
	friendly = { 0.45, 1, 0.5 },
	unknown = { 1, 1, 1 },
	tapped = { 0.6, 0.6, 0.6 },
}
-- (by colour vision: a friend in blue and a foe in orange for the red-green kind; a lighter red for the blue-yellow one)
REACTION_COLORS.modes = {
	redgreen = { hostile = { 1, 0.58, 0.24 }, neutral = { 1, 0.9, 0.4 }, friendly = { 0.5, 0.8, 1 } },
	blueyellow = { hostile = { 1, 0.4, 0.4 }, neutral = { 1, 0.7, 0.3 }, friendly = { 0.45, 1, 0.5 } },
}

-- Quest visuals, using the game's own markers (atlas when available).
local QUEST_STYLES = {
	turnin = { atlas = "QuestTurnin", texture = "Interface\\GossipFrame\\ActiveQuestIcon", text = "QUEST_TURNIN", color = "ffffd100" },
	giver = { atlas = "QuestNormal", texture = "Interface\\GossipFrame\\AvailableQuestIcon", text = "QUEST_GIVER", color = "ffffd100" },
	objective = { atlas = nil, texture = "Interface\\TargetingFrame\\PortraitQuestBadge", text = "QUEST_OBJECTIVE", role = "gold" },
}

local FACTIONS = {
	Alliance = { icon = "Interface\\FriendsFrame\\PlusManz-Alliance", color = "ff4a8cff" },
	Horde = { icon = "Interface\\FriendsFrame\\PlusManz-Horde", color = "ffff4a4a" },
}

-- Rank: dragon icon before the name (as on the game's nameplates), a capital
-- tag and a colored border.
local CLASSIFICATIONS = {
	worldboss = { key = "CLASSIF_BOSS", highlight = "boss", color = "ffff4de6",
		atlas = nil, texture = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
	rareelite = { key = "CLASSIF_RAREELITE", highlight = "rare", color = "ffd9e6ff",
		atlas = "nameplates-icon-elite-silver", texture = "Interface\\Tooltips\\EliteNameplateIcon" },
	elite = { key = "CLASSIF_ELITE", highlight = "elite", color = "ffffb826",
		atlas = "nameplates-icon-elite-gold", texture = "Interface\\Tooltips\\EliteNameplateIcon" },
	rare = { key = "CLASSIF_RARE", highlight = "rare", color = "ffd9e6ff",
		atlas = "nameplates-icon-elite-silver", texture = "Interface\\Tooltips\\EliteNameplateIcon" },
}

local frame, skin, rankIcon
local nameText, alertText, titleText, questStatusText, identityText, actionText, questText, detailText, moreText, targetText, healthBar, powerBar
local cast, targetCast -- what the character casts, and what its target casts
local shiftDown = false -- Shift held over a character: the closer look
local unitPortrait -- round, left of the name; .wanted while a character is hovered
local target = {} -- the target block: line, portrait, info, bar (targetText is its name)
local LINES -- display order under the name, set in InitLabel
local targetAlpha, sinceRefresh, sinceScan = 0, 0, 0
local objectMode = false -- hovering a gatherable object instead of a character
local fishLock = false -- the bobber was hovered: the label stays on it while the line is in the water
local current = nil -- result of the last full analysis
local lastAlert = {} -- player GUID -> time of the last alert sound

local function IconMarkup(atlas, texture, size)
	if HasAtlas(atlas) then return ("|A:%s:%d:%d|a"):format(atlas, size, size) end
	return ("|T%s:%d:%d:0:0|t"):format(texture, size, size)
end

-- Professions ----------------------------------------------------------------
-- Actions are detected from the tooltip lines the game writes for the hovered
-- creature or object ("Skinnable", "Requires Mining 150", "Herbalism"...).

local SKILL = { HERBALISM = 182, MINING = 186, SKINNING = 393, ENGINEERING = 202, FISHING = 356, ARCHAEOLOGY = 794 }
local ACTION_KEYS = {
	[SKILL.HERBALISM] = "ACTION_HERBALISM",
	[SKILL.MINING] = "ACTION_MINING",
	[SKILL.SKINNING] = "ACTION_SKINNING",
	[SKILL.ENGINEERING] = "ACTION_ENGINEERING",
	[SKILL.FISHING] = "ACTION_FISHING",
	[SKILL.ARCHAEOLOGY] = "ACTION_ARCHAEOLOGY",
}
-- Game strings shown on corpses that can be harvested.
local CORPSE_LINES = {
	UNIT_SKINNABLE_LEATHER = SKILL.SKINNING,
	UNIT_SKINNABLE_HERB = SKILL.HERBALISM,
	UNIT_SKINNABLE_ROCK = SKILL.MINING,
	UNIT_SKINNABLE_BOLTS = SKILL.ENGINEERING,
}

local professions = {} -- list of { name, icon, rank, skillLine }

local function RefreshProfessions()
	wipe(professions)
	-- Primary professions, archaeology, fishing and cooking (missing ones are nil).
	for _, known in ipairs(U.Professions()) do
		professions[#professions + 1] = { name = known.name, icon = known.icon, rank = known.rank, skillLine = known.line }
	end
end

local function FindProfessionBySkill(skillLine)
	for _, prof in ipairs(professions) do
		if prof.skillLine == skillLine then return prof end
	end
end

-- Red tooltip lines mean the requirement is not met.
local function IsRed(r, g, b)
	return r and r > 0.9 and g < 0.3 and b < 0.3
end

-- lines: list of { text, r, g, b }. Returns the detected action or nil.
-- An herb or a vein of your trade: Wanderer Professions knows the skill it asks, and its color for you as for a recipe
-- (red, orange, yellow, green, grey): action.gather = { skill, color, word, r, g, b }.
local function DetectProfessionAction(lines)
	for _, line in ipairs(lines) do
		local text = line.text
		for globalName, skillLine in pairs(CORPSE_LINES) do
			if text == _G[globalName] then
				local prof = FindProfessionBySkill(skillLine)
				return { prof = prof, skillLine = skillLine, possible = prof ~= nil and not IsRed(line.r, line.g, line.b),
					text = text, corpse = true }
			end
		end
		for _, prof in ipairs(professions) do
			if text:find(prof.name, 1, true) then
				local required = tonumber(text:match("%d+"))
				local possible = not IsRed(line.r, line.g, line.b) and (not required or prof.rank >= required)
				local api = (prof.skillLine == SKILL.HERBALISM or prof.skillLine == SKILL.MINING) and rawget(_G, "WandererProfessions")
				local ok, gather = false, nil
				if type(api) == "table" and type(api.GatherTip) == "function" then
					ok, gather = pcall(api.GatherTip, lines[1].text, prof.skillLine, required)
				end
				gather = ok and type(gather) == "table" and gather or nil
				if gather then
					required = gather.skill
					possible = possible and gather.color ~= "red"
				end
				return { prof = prof, skillLine = prof.skillLine, possible = possible, required = required, text = text,
					gather = gather }
			end
		end
	end
end

local function FormatProfessionAction(action)
	if not action then return nil end
	local prof = action.prof
	if action.possible and prof then
		local verb = L[ACTION_KEYS[prof.skillLine] or ""] or prof.name
		local icon = prof.icon and ("|T%s:14:14:0:0|t "):format(prof.icon) or ""
		-- (an herb or a vein known: the verb and the points it gives in its color; below, the skill it asks and yours)
		local gather = action.gather
		if gather then
			return icon .. U.Colorize(verb .. " · " .. gather.word, gather.r, gather.g, gather.b) .. "\n"
				.. Paint(L.PROFESSION_TOO_LOW:format(prof.name, gather.skill, prof.rank), "muted")
		end
		return icon .. Paint(verb, "gold") .. "  " .. Paint(("(%s %d)"):format(prof.name, prof.rank), "muted")
	end
	-- Shown, but not highlighted: the player lacks the profession or the skill.
	if action.required and prof then
		return Paint(L.PROFESSION_TOO_LOW:format(prof.name, action.required, prof.rank), "bad")
	end
	return Paint(action.text, "bad")
end

-- Tooltip reading ------------------------------------------------------------

local LineType = Enum and Enum.TooltipDataLineType

-- Tooltip lines of the hovered character (protected lines kept in place).
local function ReadUnitTooltipLines()
	local data = C_TooltipInfo and Safe(C_TooltipInfo.GetUnit, UNIT)
	return U.TooltipLines(data and data.lines, true)
end

local function ReadGameTooltipLines()
	local lines = {}
	for i = 1, GameTooltip:NumLines() do
		local fontString = _G["GameTooltipTextLeft" .. i]
		local text = fontString and Clean(fontString:GetText())
		if text then
			local r, g, b = fontString:GetTextColor()
			lines[#lines + 1] = { text = text, r = r, g = g, b = b }
		end
	end
	return lines
end

-- "Wolf slain: 3/8" style lines, identified by type when the game provides it.
-- In a group, the game names each member before their own objectives: each
-- objective keeps whose it is.
local function DetectQuests(lines)
	local quests = {}
	local who
	for i, line in ipairs(lines) do
		if i > 1 and line.text then
			if LineType and LineType.QuestPlayer and line.type == LineType.QuestPlayer then
				who = strtrim(line.text)
			elseif LineType and LineType.QuestTitle and line.type == LineType.QuestTitle then
				who = nil
			else
				local isObjective = LineType and LineType.QuestObjective and line.type == LineType.QuestObjective
				local done, total = line.text:match("(%d+)%s*/%s*(%d+)")
				if isObjective or done then
					local complete = done and tonumber(done) >= tonumber(total)
					quests[#quests + 1] = { text = strtrim((line.text:gsub("^%s*%-%s*", ""))), complete = complete, who = who }
				end
			end
		end
	end
	return quests
end
ns.DetectQuests = DetectQuests -- (tests)

-- In a fight the game protects a character's tooltip, its quest lines too:
-- the objectives read before are remembered for each kind of creature, and
-- their progress is taken from your quest log (never protected) meanwhile.
local remembered = {} -- creature id -> objectives last read


-- protected: some of the tooltip's lines could not be read.
local function RememberedQuests(guid, quests, protected)
	local key = U.NpcID(guid)
	if not key then return quests end
	if not protected then
		remembered[key] = quests and quests[1] and quests or nil
		return quests
	end
	if quests and quests[1] then return quests end
	local before = remembered[key]
	if not before then return quests end
	local now, log = {}, ns.QuestObjectives()
	for _, quest in ipairs(before) do
		local inLog = log[ns.ObjectiveName(quest.text)]
		if inLog then
			now[#now + 1] = { text = inLog.text, complete = inLog.complete, who = quest.who }
		elseif quest.who then
			now[#now + 1] = quest -- (a group member's: not in your log, kept as last read)
		end
	end
	return now
end

-- The items your quests ask for that this creature drops (the game says nothing of them here): their
-- objectives' lines added after the tooltip's own, once each. (a new list: the remembered one stays as read)
local function WithDrops(guid, quests)
	local drops = ns.QuestDrops and ns.QuestDrops(guid)
	if not drops then return quests end
	local list, seen = {}, {}
	for _, quest in ipairs(quests or {}) do
		list[#list + 1] = quest
		seen[ns.ObjectiveName(quest.text)] = true
	end
	for _, objective in ipairs(drops) do
		local name = ns.ObjectiveName(objective.text)
		if not seen[name] then
			seen[name] = true
			list[#list + 1] = { text = objective.text, complete = objective.complete }
		end
	end
	return list
end

-- NPC function such as "<Blacksmith>": the second line, when it is not the
-- level/type line or another known line.
local function DetectRole(lines)
	local line = lines[2]
	if not (line and line.text) then return end
	local text = line.text
	if text:find(LEVEL, 1, true) or text:match("%d+%s*/%s*%d+") then return end
	for globalName in pairs(CORPSE_LINES) do
		if text == _G[globalName] then return end
	end
	if World.IsFaction(text) then return end
	text = U.Grammar(text):gsub("^<", ""):gsub(">$", "")
	return "<" .. text .. ">"
end

-- The innkeeper: where your home is (here or elsewhere), and your hearthstone.
-- Known by the role the game gives them, in every language.
local HEARTHSTONE = 6948
local HEARTH_ICON = "Interface\\Icons\\INV_Misc_Rune_01"
local INNKEEPER_WORDS = { "innkeeper", "aubergiste", "gastwirt", "tabern", "posader", "locandier", "estalajadeir",
	"таверн", "여관", "旅店" }

local function IsInnkeeper(lines)
	local role = lines[2] and lines[2].text
	if not role then return false end
	role = role:lower()
	for _, word in ipairs(INNKEEPER_WORDS) do
		if role:find(word, 1, true) then return true end
	end
	return false
end

local function HearthLine()
	local home = Clean(Safe(GetBindLocation))
	local here = home and (home == Clean(Safe(GetSubZoneText)) or home == Clean(Safe(GetRealZoneText)))
	local text = here and L.HEARTH_HERE or (home and L.HEARTH_ELSEWHERE:format(home) or L.HEARTH_NONE)
	local cooldown = C_Container and C_Container.GetItemCooldown or GetItemCooldown
	local start, duration = Safe(cooldown, HEARTHSTONE)
	start, duration = Clean(start), Clean(duration)
	local left = start and duration and duration > 2 and (start + duration - GetTime()) or 0
	local stone = left > 0 and L.HEARTH_WAIT:format(Safe(SecondsToTime, left, true) or "") or L.HEARTH_READY
	return ("|T%s:14:14:0:0|t "):format(HEARTH_ICON) .. Paint(text, "gold") .. "  " .. Paint(stone, "muted")
end

-- Total RP 3 ------------------------------------------------------------------

-- Returns the TRP3 profile of the hovered player, if they have one.
local function GetRPPlayer()
	local api = AddOn_TotalRP3 and AddOn_TotalRP3.Player
	if not (api and api.CreateFromUnit) then return end
	local player = Safe(api.CreateFromUnit, UNIT)
	if player and Clean(Safe(player.GetProfileID, player)) then return player end
end

-- The inspection of other players (talents, branches, item level): Inspect.lua.
local Inspect = ns.Inspect

-- Colors & text lines ----------------------------------------------------------

-- A class's color, as a text code without its "|c" ("ffrrggbb"; white when unknown).
local function ClassColorCode(classFile)
	local r, g, b = U.ClassColor(classFile)
	return r and U.ColorCode(r, g, b):sub(3) or "ffffffff"
end

local function GetUnitColor(unit, isPlayer)
	if isPlayer then
		local _, classFile = Safe(UnitClass, unit)
		local r, g, b = U.ClassColor(Clean(classFile))
		if r then return r, g, b end
	end
	if Clean(Safe(UnitIsTapDenied, unit)) then return unpack(REACTION_COLORS.tapped) end
	local reaction = Clean(Safe(UnitReaction, unit, "player"))
	if not reaction then return unpack(REACTION_COLORS.unknown) end
	local colors = REACTION_COLORS.modes[ns.Skin.ColorMode()] or REACTION_COLORS
	if reaction <= 3 then return unpack(colors.hostile) end
	if reaction == 4 then return unpack(colors.neutral) end
	return unpack(colors.friendly)
end

ns.UnitColor = GetUnitColor

-- A member of your group, by the name the game gives: their class's color.
local function MemberColorCode(name)
	local raid = Clean(Safe(IsInRaid))
	local units = { "player" }
	for index = 1, raid and 40 or 4 do units[#units + 1] = (raid and "raid" or "party") .. index end
	for _, unit in ipairs(units) do
		local unitName = Clean(Safe(UnitName, unit))
		if unitName and unitName == name then
			local _, classFile = Safe(UnitClass, unit)
			return ClassColorCode(Clean(classFile))
		end
	end
	return "ffc8b896"
end
local ColorCode = U.ColorCode

-- Without real specializations (WoW Forever), the only "spec" is the class
-- name itself, often in the other gender: not worth repeating.
local function RepeatsClass(spec, className, classFile)
	if spec == className then return true end
	local male = classFile and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]
	local female = classFile and LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE[classFile]
	return spec == male or spec == female
end

-- Players: "Race Class (Spec)". Creatures: "Type · Elite/Rare/Boss".
local function BuildIdentityLine(a)
	local db = Content()
	local isPlayer = a.isPlayer
	local parts = {}
	if isPlayer then
		if db.showRace then
			parts[#parts + 1] = Clean(Safe(UnitRace, UNIT))
		end
		local className, classFile = Safe(UnitClass, UNIT)
		className, classFile = Clean(className), Clean(classFile)
		if db.showClass then
			if className then
				parts[#parts + 1] = "|c" .. ClassColorCode(classFile) .. className .. "|r"
			end
		end
		local text = table.concat(parts, " ")
		if db.showSpec then
			local spec = Inspect.Spec(UNIT)
			if spec and not RepeatsClass(spec, className, classFile) then text = text ~= "" and (text .. " (" .. spec .. ")") or spec end
		end
		return text
	end
	if db.showCreatureType then
		parts[#parts + 1] = Clean(Safe(UnitCreatureType, UNIT))
	end
	if db.showClassification and a.rank then
		parts[#parts + 1] = ("|c%s%s|r"):format(a.rank.color, L[a.rank.key .. "_TAG"])
	end
	if a.tameable then
		parts[#parts + 1] = ("|T%s:14:14:0:0|t %s"):format(TAME_ICON, Paint(L.TAMEABLE, "good"))
	end
	return table.concat(parts, " · ")
end

-- Relation with the player: party/raid, guild, friend.
local function DetectRelation(isPlayer, guid)
	if not isPlayer or Clean(Safe(UnitIsUnit, UNIT, "player")) then return end
	if Clean(Safe(UnitInParty, UNIT)) or Clean(Safe(UnitInRaid, UNIT)) then return "party" end
	if Clean(Safe(UnitIsInMyGuild, UNIT)) then return "guild" end
	if guid and C_FriendList and Clean(Safe(C_FriendList.IsFriend, guid)) then return "friend" end
end

local function BuildStatus(isPlayer, rpPlayer, relation)
	local parts = {}
	if Clean(Safe(UnitIsGhost, UNIT)) then
		parts[#parts + 1] = Paint(L.STATUS_GHOST, "muted")
	elseif Clean(Safe(UnitIsDead, UNIT)) then
		parts[#parts + 1] = Paint(L.STATUS_DEAD, "muted")
	end
	if isPlayer then
		if relation then
			local color = ns.Skin.HIGHLIGHTS[relation].color
			parts[#parts + 1] = ColorCode(color[1], color[2], color[3]) .. L["RELATION_" .. relation:upper()] .. "|r"
		end
		if Clean(Safe(UnitIsAFK, UNIT)) then
			parts[#parts + 1] = Paint(L.STATUS_AFK, "gold")
		elseif Clean(Safe(UnitIsDND, UNIT)) then
			parts[#parts + 1] = Paint(L.STATUS_DND, "warn")
		end
		if rpPlayer and ns.db.rp.showStatus then
			local inCharacter = Clean(Safe(rpPlayer.IsInCharacter, rpPlayer))
			parts[#parts + 1] = inCharacter and Paint(L.STATUS_IC, "good") or Paint(L.STATUS_OOC, "bad")
		end
	end
	-- (a creature or a guard too, unless it is of your own side: fighting it flags you)
	if Clean(Safe(UnitIsPVP, UNIT)) and (isPlayer or not Clean(Safe(_G.UnitIsFriend, "player", UNIT))) then
		parts[#parts + 1] = Paint(L.STATUS_PVP, "bad")
	end
	return parts
end

-- "Level 60 · <Guild> · [icon] Alliance · Stormwind: Honored · Status"
local function BuildDetailLine(a)
	local db = Content()
	local isPlayer = a.isPlayer
	local parts = {}
	if db.showLevel then
		local level = Clean(Safe(UnitLevel, UNIT))
		if level then
			local text = LEVEL .. " " .. (level > 0 and level or "??")
			-- Colored by difficulty, as in the original game.
			if db.showDifficulty then text = ColorCode(World.LevelColor(level, false, UNIT)) .. text .. "|r" end
			parts[#parts + 1] = text
			if not isPlayer then World.NoteLevel(a.name, level) end
		end
	end
	if not isPlayer and db.showXP and Clean(Safe(UnitCanAttack, "player", UNIT)) then
		local kills = World.KillsToLevel(a.name, Clean(Safe(UnitLevel, UNIT)))
		if kills then parts[#parts + 1] = Paint(L.XP_KILLS:format(kills), "blue") end
	end
	if isPlayer and db.showGuild then
		local guild = Clean(Safe(GetGuildInfo, UNIT))
		if guild then parts[#parts + 1] = "<" .. guild .. ">" end
	end
	if db.showFaction then
		local faction, localized = Safe(UnitFactionGroup, UNIT)
		local style = Clean(faction) and FACTIONS[faction]
		if style and (isPlayer or db.showNPCFaction) then
			parts[#parts + 1] = ("|T%s:14:14:0:0|t|c%s%s|r"):format(style.icon, style.color, Clean(localized) or faction)
		end
	end
	if a.reputation then parts[#parts + 1] = a.reputation end
	if db.showStatus then
		for _, status in ipairs(BuildStatus(isPlayer, a.rpPlayer, a.relation)) do parts[#parts + 1] = status end
	end
	return table.concat(parts, SEPARATOR)
end

-- The mouse on a unit frame (the frame itself or its portrait, never its
-- auras: their tooltips stay the game's).
local function Over(unitFrame)
	local focus = unitFrame and U.MouseFocus()
	for _ = 1, 4 do
		if not focus then return false end
		if focus == unitFrame then return true end
		local ok, parent = pcall(focus.GetParent, focus)
		focus = ok and parent or nil
	end
	return false
end

-- Your own portrait: the label shows you there, the closer look included.
local function OverOwnPortrait()
	local db = ns.db
	return db and db.label.ownPortrait and Over(PlayerFrame) and Clean(Safe(UnitIsUnit, UNIT, "player")) and true or false
end

-- The closer look, while Shift is held over a player: role, talents, item
-- level, rank in the guild. Waits for the inspection, says why when it cannot come.
-- A creature's notes from the extensions (Wanderer Bestiary: "Killed ×12"): fn(guid) -> a short line or nil.
local unitNotes = {}
function ns.UnitNote(fn) if type(fn) == "function" then unitNotes[#unitNotes + 1] = fn end end

local function BuildMoreLines(a)
	if not a.isPlayer then
		local notes = {}
		for _, fn in ipairs(unitNotes) do
			local ok, line = pcall(fn, a.guid)
			if ok and type(line) == "string" and line ~= "" then notes[#notes + 1] = line end
		end
		return table.concat(notes, "\n")
	end
	if not (a.isPlayer and ns.db.label.shiftDetails and (shiftDown or OverOwnPortrait())) then return "" end
	local talents, itemLevel, yours = Inspect.Known(UNIT, true)
	local lines = {}
	local talentLine = Inspect.TalentLine(talents, UNIT)
	if talentLine then lines[#lines + 1] = talentLine end
	local second = {}
	if itemLevel then second[#second + 1] = Inspect.ItemLevelText(itemLevel) end
	local guild, rank = Safe(GetGuildInfo, UNIT)
	if Clean(guild) and Clean(rank) then second[#second + 1] = Paint(L.DETAILS_RANK, "label") .. "  " .. rank end
	-- (with Wanderer Guilds: "Alt of Kaelis" for a character of your guild linked to its main)
	local guildAddon = rawget(_G, "WandererGuilds")
	local main = type(guildAddon) == "table" and type(guildAddon.MainLine) == "function" and Clean(Safe(UnitName, UNIT))
	main = main and Safe(guildAddon.MainLine, main)
	if type(main) == "string" then second[#second + 1] = Paint(main, "label") end
	if #second > 0 then lines[#lines + 1] = table.concat(second, SEPARATOR) end
	-- Nothing known yet: why.
	if not (talentLine or itemLevel or yours) then
		local why = InCombatLockdown() and L.DETAILS_COMBAT or (not Inspect.InReach(UNIT) and L.DETAILS_FAR) or L.DETAILS_WAIT
		lines[#lines + 1] = Paint(why, "muted")
	end
	return table.concat(lines, "\n")
end

-- What is known of a player shown in the game's own tooltip (your group's
-- frames): you always, the others once inspected. Lines for the tooltip.
local function KnownDetails(unit)
	if not Clean(Safe(UnitIsPlayer, unit)) and not Clean(Safe(UnitIsUnit, unit, "player")) then return end
	local talents, itemLevel = Inspect.Known(unit, false)
	local lines = {}
	local talentLine = Inspect.TalentLine(talents, unit)
	if talentLine then lines[#lines + 1] = talentLine end
	if itemLevel then lines[#lines + 1] = Inspect.ItemLevelText(itemLevel) end
	return lines
end

local function TargetPrefix()
	return Paint(L.TARGET_PREFIX, "muted") .. " "
end

-- What the unit targets (you, or someone else): portrait, "Target: Name",
-- level and kind (class, or creature type), health. Protected names and
-- health are shown as they are, never looked into.
local function UpdateTargetLine()
	targetText:SetText("")
	target.info:SetText("")
	if not Content().showTarget or not Clean(Safe(UnitExists, TARGET)) then return false end
	local isPlayer = Clean(Safe(UnitIsPlayer, TARGET)) and true or false
	local shown = false
	if Clean(Safe(UnitIsUnit, TARGET, "player")) then
		targetText:SetText(TargetPrefix() .. Paint(L.TARGET_YOU, "bad"))
		shown = true
	else
		local name = Safe(UnitName, TARGET)
		if Clean(name) then
			local r, g, b = GetUnitColor(TARGET, isPlayer)
			targetText:SetText(TargetPrefix() .. ColorCode(r, g, b) .. name .. "|r")
			shown = true
		elseif IsSecret(name) then
			shown = pcall(targetText.SetFormattedText, targetText, "%s%s", TargetPrefix(), name)
		end
	end
	if not shown then return false end
	local parts = {}
	local level = Clean(Safe(UnitLevel, TARGET))
	if level then
		local text = LEVEL .. " " .. (level > 0 and level or "??")
		-- An enemy: colored by difficulty, as in the label above.
		if Content().showDifficulty and Clean(Safe(UnitCanAttack, "player", TARGET)) then
			text = ColorCode(World.LevelColor(level, false, TARGET)) .. text .. "|r"
		end
		parts[#parts + 1] = text
	end
	local kind = isPlayer and Clean((Safe(UnitClass, TARGET))) or Clean(Safe(UnitCreatureType, TARGET))
	if kind then parts[#parts + 1] = kind end
	target.info:SetText(table.concat(parts, " "))
	-- The portrait is drawn again only when the target changes.
	local guid = Safe(UnitGUID, TARGET)
	if IsSecret(guid) or guid ~= target.guid then
		target.guid = not IsSecret(guid) and guid or nil
		ns.SetPortrait(target.portrait, TARGET, "label")
	end
	-- Health: status bars accept protected values.
	local health, maximum = Safe(UnitHealth, TARGET), Safe(UnitHealthMax, TARGET)
	local bar = (IsSecret(maximum) or (maximum and maximum > 0))
		and pcall(target.bar.SetMinMaxValues, target.bar, 0, maximum) and pcall(target.bar.SetValue, target.bar, health)
	target.bar.wanted = bar and true or false
	if bar then target.bar:SetStatusBarColor(GetUnitColor(TARGET, isPlayer)) end
	target.power.wanted = bar and Content().showPower and U.FillPowerBar(target.power, TARGET) or false
	return true
end

-- Every character and every ally; enemy players show theirs above them.
local function UpdateHealth(isPlayer)
	if not Content().showHealth then return false end
	if isPlayer then
		local hostile = Safe(UnitCanAttack, "player", UNIT)
		if IsSecret(hostile) or hostile then return false end
	end
	local health, maximum = Safe(UnitHealth, UNIT), Safe(UnitHealthMax, UNIT)
	if not IsSecret(health) and health == nil then return false end
	if not IsSecret(maximum) and (maximum == nil or maximum <= 0) then return false end
	-- Status bars accept secret values, so health still shows in combat.
	if not (pcall(healthBar.SetMinMaxValues, healthBar, 0, maximum) and pcall(healthBar.SetValue, healthBar, health)) then
		return false
	end
	healthBar:SetStatusBarColor(GetUnitColor(UNIT, isPlayer))
	return true
end

-- Its power, right under its health, for the same characters.
local function UpdatePower(healthShown)
	if not (healthShown and Content().showPower) then return false end
	return U.FillPowerBar(powerBar, UNIT)
end

-- A player who can attack you right now (both flagged for PvP, War Mode, duel...).
local function IsThreat(isPlayer)
	if not (isPlayer and ns.db.label.threatAlert) then return false end
	if Clean(Safe(UnitIsDeadOrGhost, UNIT)) or Clean(Safe(UnitIsUnit, UNIT, "player")) then return false end
	return Clean(Safe(UnitCanAttack, UNIT, "player")) and true or false
end

local function PlayAlertSound(guid)
	if not ns.db.label.threatSound or not guid then return end
	if lastAlert[guid] and GetTime() - lastAlert[guid] < ALERT_SOUND_DELAY then return end
	local now = GetTime()
	for known, at in pairs(lastAlert) do
		if now - at >= ALERT_SOUND_DELAY then lastAlert[known] = nil end
	end
	lastAlert[guid] = now
	-- (the effects' channel: its slider, never above the rest)
	U.PlaySound("RAID_WARNING", "SFX")
end

-- Layout & look ----------------------------------------------------------------

local remeasure -- (a second measure, on the next frame, is coming)
local laidText -- the texts of the last layout (a second measure only when they change)
local laidParts = {} -- (the texts gathered for that comparison: one table, filled again each layout)
local targetParts -- the target block's line, portrait and words (shown or hidden together)

-- The name and the lines under it, measured at their own width (bounded again once the label is sized):
-- width, height, and the rank icon's room before the name.
local function MeasureLines()
	nameText:SetWidth(0)
	cast.text:SetWidth(0)
	for _, line in ipairs(LINES) do
		line:SetWidth(0)
		line:SetShown(line.forceShow or Clean(line:GetText()) ~= nil)
	end
	local iconSpace = rankIcon:IsShown() and (RANK_ICON_SIZE + 4) or 0
	local width = TextWidth(nameText, FALLBACK_WIDTH) + iconSpace
	nameText.measured = Measure(nameText, "GetStringHeight", FALLBACK_HEIGHT)
	local height = math.max(nameText.measured, iconSpace > 0 and RANK_ICON_SIZE or 0)
	for _, line in ipairs(LINES) do
		if line:IsShown() then
			width = math.max(width, TextWidth(line, FALLBACK_WIDTH))
			-- (lines of their own, one under the other: each measured alone, the game giving a block of lines
			-- less than its longest, which then folded under itself)
			local text = Clean(line:GetText())
			if type(text) == "string" and text:find("\n", 1, true) then
				-- (a hidden text: a block's lines measured one by one)
				frame.probe = frame.probe or ns.Skin.CreateText(frame, "GameTooltipText")
				local probe = frame.probe
				local object = line.GetFontObject and line:GetFontObject()
				if object then probe:SetFontObject(object) end
				local font, size, flags = line:GetFont()
				if font then probe:SetFont(font, size, flags) end
				probe:SetWidth(0)
				for part in text:gmatch("[^\n]+") do
					probe:SetText(part)
					width = math.max(width, TextWidth(probe, 0))
				end
				probe:SetText("")
				probe:Hide()
			end
			line.measured = Measure(line, "GetStringHeight", 10)
			height = height + LINE_GAP + line.measured
		end
	end
	return width, height, iconSpace
end

-- The target block, under a thin line: which of its parts show, and the label's width and height with it.
local function MeasureTarget(width, height)
	local block = targetText.forceShow and true or false
	local info = block and Clean(target.info:GetText()) ~= nil
	local bar = block and target.bar.wanted or false
	local power = bar and target.power.wanted or false
	targetParts = targetParts or { target.line, target.portrait, targetText }
	for _, part in ipairs(targetParts) do part:SetShown(block) end
	target.portrait.ring:SetShown(block and target.portrait.ringShown or false)
	target.info:SetShown(info)
	target.bar:SetShown(bar)
	target.power:SetShown(power)
	if block then
		local castWidth, castHeight = targetCast:Size(TextWidth)
		local textWidth = math.max(TextWidth(targetText, FALLBACK_WIDTH),
			info and TextWidth(target.info, FALLBACK_WIDTH) or 0, bar and TARGET_BAR_WIDTH or 0, castWidth)
		width = math.max(width, TARGET_PORTRAIT + TARGET_GAP + textWidth)
		local textHeight = Measure(targetText, "GetStringHeight", 10)
			+ (info and LINE_GAP + Measure(target.info, "GetStringHeight", 10) or 0)
			+ (bar and TARGET_GAP + TARGET_BAR_HEIGHT or 0)
			+ (power and 1 + TARGET_POWER_HEIGHT or 0)
			+ (castHeight > 0 and TARGET_GAP + castHeight or 0)
		height = height + TARGET_GAP * 2 + 1 + math.max(TARGET_PORTRAIT, textHeight)
	end
	return block, info, bar, power, width, height
end

-- The column beside the portrait: the name, its lines, the unit's own health, power and cast, each under the
-- one before. Returns the last one placed and the offset the next one takes from it.
local function PlaceColumn(column, portraitSpace, iconSpace, top, margin, castHeight)
	-- Never past the frame: a text drawn wider than measured is cut, not spilled.
	nameText:SetWidth(math.max(1, column - iconSpace))
	for _, line in ipairs(LINES) do
		if line:IsShown() then line:SetWidth(math.max(1, column)) end
	end
	unitPortrait:ClearAllPoints()
	unitPortrait:SetPoint("TOPLEFT", frame, "TOPLEFT", margin, -top)
	nameText:ClearAllPoints()
	nameText:SetPoint("TOPLEFT", frame, "TOPLEFT", margin + portraitSpace + iconSpace, -top)
	-- Lines stacked under the name, aligned on the left margin.
	local previous, offset = nameText, -iconSpace
	for _, line in ipairs(LINES) do
		if line:IsShown() then
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", offset, -LINE_GAP)
			previous, offset = line, 0
		end
	end
	-- The unit's own health, right under its lines; its target comes after.
	if healthBar:IsShown() then
		healthBar:ClearAllPoints()
		healthBar:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", offset, -LINE_GAP * 2)
		healthBar:SetPoint("RIGHT", frame, "RIGHT", -margin, 0)
		previous, offset = healthBar, 0
	end
	if powerBar:IsShown() then
		powerBar:ClearAllPoints()
		powerBar:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", offset, -1)
		powerBar:SetPoint("RIGHT", frame, "RIGHT", -margin, 0)
		previous, offset = powerBar, 0
	end
	if castHeight > 0 then
		-- (never past the frame: cut, not spilled, if the game measured it short)
		cast.text:SetWidth(math.max(1, column - (cast.icon.wanted and ns.Casts.ICON_SPACE or 0)))
		previous, offset = cast:Place(previous, offset, LINE_GAP * 2), 0
	end
	return previous, offset
end

-- The target block placed under the column (its parts as MeasureTarget chose them).
local function PlaceTarget(previous, offset, block, info, bar, power, margin)
	if not block then
		targetCast.active = false
		targetCast:Size(TextWidth)
		return
	end
	target.line:ClearAllPoints()
	target.line:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", offset, -TARGET_GAP)
	target.line:SetPoint("RIGHT", frame, "RIGHT", -margin, 0)
	target.portrait:ClearAllPoints()
	target.portrait:SetPoint("TOPLEFT", target.line, "BOTTOMLEFT", 0, -TARGET_GAP)
	targetText:ClearAllPoints()
	targetText:SetPoint("TOPLEFT", target.portrait, "TOPRIGHT", TARGET_GAP, 0)
	target.info:ClearAllPoints()
	target.info:SetPoint("TOPLEFT", targetText, "BOTTOMLEFT", 0, -LINE_GAP)
	target.bar:ClearAllPoints()
	target.bar:SetPoint("TOPLEFT", info and target.info or targetText, "BOTTOMLEFT", 0, -TARGET_GAP)
	target.bar:SetPoint("RIGHT", frame, "RIGHT", -margin, 0)
	target.power:ClearAllPoints()
	target.power:SetPoint("TOPLEFT", target.bar, "BOTTOMLEFT", 0, -1)
	target.power:SetPoint("RIGHT", frame, "RIGHT", -margin, 0)
	if targetCast.active then
		targetCast:Place(power and target.power or (bar and target.bar or (info and target.info or targetText)), 0, TARGET_GAP)
	end
end

-- (a line just shown or changed may be measured short by the game until it is drawn: measured again on the
-- next frame, so nothing spills out)
local Layout
local function RemeasureNextFrame()
	wipe(laidParts)
	laidParts[1], laidParts[2] = tostring(Clean(nameText:GetText())), tostring(Clean(cast.text:GetText()))
	laidParts[3] = tostring(Clean(targetText:GetText()))
	for _, line in ipairs(LINES) do laidParts[#laidParts + 1] = tostring(Clean(line:GetText())) end
	local texts = table.concat(laidParts, "\n")
	if texts == laidText or remeasure then return end
	laidText = texts
	remeasure = true
	C_Timer.After(0, function()
		remeasure = false
		-- (hidden meanwhile: measured again the next time it shows)
		if frame:IsShown() then Layout() else laidText = nil end
	end)
end

-- Laid out like the game's tooltips: left aligned, same margins and room for the badge (ns.Skin metrics), so
-- every window looks the same.
function Layout()
	local margin = ns.Skin.Margin()
	local width, height, iconSpace = MeasureLines()
	local block, info, bar, power
	block, info, bar, power, width, height = MeasureTarget(width, height)
	-- Same margins as the tooltips, on every side; room at the top only for a badge.
	if healthBar:IsShown() then
		height = height + LINE_GAP * 2 + HEALTH_HEIGHT
	end
	if powerBar:IsShown() then
		height = height + 1 + POWER_HEIGHT
	end
	local castWidth, castHeight = cast:Size(TextWidth)
	if castHeight > 0 then
		width = math.max(width, castWidth)
		height = height + LINE_GAP * 2 + castHeight
	end
	-- The portrait on the left; everything else in a column beside it.
	local portrait = unitPortrait.wanted and true or false
	unitPortrait:SetShown(portrait)
	unitPortrait.ring:SetShown(portrait and unitPortrait.ringShown or false)
	local portraitSpace = portrait and (PORTRAIT_SIZE + PORTRAIT_GAP) or 0
	width = width + portraitSpace
	height = math.max(height, portrait and PORTRAIT_SIZE or 0)
	local insetTop, insetBottom = skin:Insets()
	local top, bottom = margin + insetTop, margin + insetBottom
	width = math.max(width, skin:MinWidth())
	local previous, offset = PlaceColumn(width - portraitSpace, portraitSpace, iconSpace, top, margin, castHeight)
	-- (a line the game wraps once its width is set, a long quest line above all: the label grows with it, so its
	-- target and bars never spill under the frame)
	local grown = math.max(0, Measure(nameText, "GetStringHeight", FALLBACK_HEIGHT) - (nameText.measured or 0))
	for _, line in ipairs(LINES) do
		if line:IsShown() and line.measured then grown = grown + math.max(0, Measure(line, "GetStringHeight", 10) - line.measured) end
	end
	height = height + grown
	PlaceTarget(previous, offset, block, info, bar, power, margin)
	frame:SetSize(width + margin * 2, height + top + bottom)
	skin:Layout()
	RemeasureNextFrame()
end

local function PickHighlight(a)
	if a.threat then return "threat" end
	if a.questStatus == "turnin" or a.questStatus == "giver" then return a.questStatus end
	if a.action and a.action.possible or a.loot then return "action" end
	if a.questStatus == "objective" then return "objective" end
	if a.interactable then return "interact" end
	if a.relation then return a.relation end
	return a.rank and a.rank.highlight or nil
end

local function ClearLines()
	for _, line in ipairs(LINES) do
		line:SetText("")
		line.forceShow = nil
	end
	targetText:SetText("")
	targetText.forceShow = nil
	target.guid = nil
	cast.active, targetCast.active = false, false
	healthBar:Hide()
	powerBar:Hide()
	unitPortrait.wanted = false
	rankIcon:Hide()
	skin:ClearTopBadge()
end

-- Analysis ---------------------------------------------------------------------

local function AnalyzeUnit()
	local db = Content()
	local isPlayer = Clean(Safe(UnitIsPlayer, UNIT)) and true or false
	local guid = Clean(Safe(UnitGUID, UNIT))
	local a = { kind = "unit", isPlayer = isPlayer, guid = guid, lines = {} }
	a.rpPlayer = isPlayer and GetRPPlayer()
	if not isPlayer then
		a.lines = ReadUnitTooltipLines()
		local clean = {}
		for _, line in ipairs(a.lines) do if line.text then clean[#clean + 1] = line end end
		-- (the name and the role say nothing of what can be done: a "Herbalism Trainer" gathers no herb)
		local role, below = DetectRole(clean), {}
		for index = role and 3 or 2, #clean do below[#below + 1] = clean[index] end
		a.action = db.showProfessions and DetectProfessionAction(below) or nil
		a.quests = db.showQuests and DetectQuests(clean) or nil
		if db.showQuests then
			local protected = false
			for _, line in ipairs(a.lines) do if line.secret then protected = true end end
			a.quests = WithDrops(guid, RememberedQuests(guid, a.quests, protected))
		end
		a.role = db.showNPCRole and role or nil
		a.innkeeper = IsInnkeeper(clean)
		local classification = Clean(Safe(UnitClassification, UNIT))
		a.rank = classification and CLASSIFICATIONS[classification] or nil
		a.reputation = db.showReputation and World.Reputation(clean) or nil
		a.tameable = db.showTameable and World.IsTameable(clean) or nil
		if db.showLoot and guid and Clean(Safe(UnitIsDead, UNIT)) and CanLootUnit then
			a.loot = Clean(Safe(CanLootUnit, guid)) and true or nil
		end
		-- Only what can be done right now: a body is skinned (or gathered) once
		-- its loot is taken.
		if a.loot and a.action and a.action.corpse then a.action = nil end
		if db.showQuests and ns.GetQuestStatus then
			local pending = false
			for _, quest in ipairs(a.quests or {}) do if not quest.complete then pending = true end end
			a.questStatus = ns.GetQuestStatus(UNIT, guid, pending)
		end
	else
		a.relation = DetectRelation(isPlayer, guid)
	end
	return a
end

local function RenderActions(a)
	local parts = {}
	if a.innkeeper then parts[#parts + 1] = HearthLine() end
	local profession = FormatProfessionAction(a.action)
	if profession then parts[#parts + 1] = profession end
	if a.loot then parts[#parts + 1] = ("|T%s:14:14:0:0|t "):format(LOOT_ICON) .. Paint(L.ACTION_LOOT, "gold") end
	if a.interactable and not profession then
		parts[#parts + 1] = ("|T%s:16:16:0:0|t |cff8cd1ff%s|r"):format(INTERACT_ICON, L.ACTION_INTERACT)
	end
	actionText:SetText(table.concat(parts, "\n"))

	-- Quest status: badge on the top edge and a line in the quest color.
	local style = a.questStatus and QUEST_STYLES[a.questStatus]
	if style then
		skin:SetTopBadge(style.texture, style.atlas, false)
		questStatusText:SetText(style.role and Paint(L[style.text], style.role) or ("|c%s%s|r"):format(style.color, L[style.text]))
	end
	local quests = {}
	-- (what is still to do first, then the done ones; three lines, all while Shift is held)
	local order = {}
	for _, quest in ipairs(a.quests or {}) do if not quest.complete then order[#order + 1] = quest end end
	for _, quest in ipairs(a.quests or {}) do if quest.complete then order[#order + 1] = quest end end
	local most = U.PadShiftDown() and #order or MAX_QUEST_LINES
	-- In a group: each member named once, in their class's color, their objectives under them (in the order they
	-- first come); yours alone: one line each.
	local members, byMember = {}, {}
	for index, quest in ipairs(order) do
		if index > most then break end
		local who = quest.who or false
		if not byMember[who] then
			byMember[who] = {}
			members[#members + 1] = who
		end
		table.insert(byMember[who], quest)
	end
	local icon = IconMarkup(nil, QUEST_STYLES.objective.texture, 12)
	for _, who in ipairs(members) do
		if who then quests[#quests + 1] = ("%s |c%s%s|r"):format(icon, MemberColorCode(who), who) end
		for _, quest in ipairs(byMember[who]) do
			local color = quest.complete and U.ColorCode(ns.Skin.ScreenRGB("muted")) or U.ColorCode(ns.Skin.ScreenRGB("gold"))
			quests[#quests + 1] = ("%s%s%s|r"):format(who and "      " or (icon .. " "), color, quest.text)
		end
	end
	if #order > most then
		local more = U.UsingPad() and L.QUEST_MORE_SHIFT_PAD or L.QUEST_MORE_SHIFT
		quests[#quests + 1] = Paint(more:format(#order - most), "muted")
	end
	questText:SetText(table.concat(quests, "\n"))
end

-- Light refresh: everything that changes while hovering.
local function RefreshDynamic()
	local a = current
	a.threat = IsThreat(a.isPlayer)
	-- At the top: a player who can attack you, or a monster not yours yet.
	local untagged = not a.isPlayer and ns.IsUntaggedOnYou(UNIT)
	alertText:SetText(a.threat and Paint(L.THREAT_LINE, "bad")
		or untagged and Paint(L.UNTAGGED_STATUS, "warn") or "")
	detailText:SetText(BuildDetailLine(a))
	moreText:SetText(BuildMoreLines(a))
	targetText.forceShow = UpdateTargetLine()
	cast:Read(UNIT, Content().showCasts)
	if targetText.forceShow then targetCast:Read(TARGET, Content().showCasts) else targetCast.active = false end
	healthBar:SetShown(UpdateHealth(a.isPlayer))
	powerBar:SetShown(UpdatePower(healthBar:IsShown()))
	a.highlight = PickHighlight(a)
	if skin:GetHighlight() ~= a.highlight then skin:SetHighlight(a.highlight) end
	if a.threat then PlayAlertSound(a.guid) end
	Layout()
end

-- A player's name with the PvP rank the game puts before it (UnitPVPName), its realm kept; the name alone
-- when there is no rank, or when either is protected.
local function RankedName(name)
	if IsSecret(name) or type(name) ~= "string" then return name end
	local ranked = _G.UnitPVPName and Clean(Safe(_G.UnitPVPName, UNIT))
	local plain = Clean(Safe(UnitName, UNIT))
	if type(ranked) ~= "string" or type(plain) ~= "string" or plain == "" or ranked == plain then return name end
	local at = ranked:find(plain, 1, true)
	if not at then return name end
	local before, after = ranked:sub(1, at - 1), ranked:sub(at + #plain)
	-- (a name in two words, already whole: what follows it in the game's words is not added again)
	if after ~= "" and name:sub(#plain + 1, #plain + #after) == after then after = "" end
	if before ~= "" and name:sub(1, #before) == before then before = "" end
	return before .. name .. after
end

local function UpdateContent(full)
	local name = U.FullName(UNIT)
	if not IsSecret(name) and name == nil then return false end
	if full or not current or current.kind ~= "unit" then
		current = AnalyzeUnit()
		current.name = name
		ClearLines()
		-- Name: roleplay name from Total RP 3 when available, game name otherwise.
		local rp = current.rpPlayer
		local rpName = rp and ns.db.rp.useName and Clean(Safe(rp.GetCustomColoredRoleplayingNamePrefixedWithIcon, rp, 16))
		if rpName then
			nameText:SetText(rpName)
			nameText:SetTextColor(1, 1, 1)
		else
			-- SetText accepts secret values, so the name shows even when it is protected.
			if not pcall(nameText.SetText, nameText, current.isPlayer and RankedName(name) or name) then return false end
			nameText:SetTextColor(GetUnitColor(UNIT, current.isPlayer))
		end
		local title = rp and ns.db.rp.showTitle and Clean(Safe(rp.GetFullTitle, rp))
		if title then
			titleText:SetText(Paint(L.RP_TITLE_QUOTED:format(title), "gold"))
		elseif current.role then
			titleText:SetText(Paint(current.role, "label"))
		end
		identityText:SetText(BuildIdentityLine(current))
		if Content().showPortrait then
			ns.SetPortrait(unitPortrait, UNIT, "label")
			unitPortrait.wanted = true
		end
		local rank = Content().showClassification and current.rank
		if rank then
			if HasAtlas(rank.atlas) then rankIcon:SetAtlas(rank.atlas) else rankIcon:SetTexture(rank.texture) end
			rankIcon:Show()
		end
		RenderActions(current)
	end
	RefreshDynamic()
	return true
end

-- Whether the game itself offers this object to the interact key right now:
-- it is its soft interact target (in reach, usable). A tooltip alone proves
-- nothing: signs, statues and other decorations have one too.
local function IsInteractTarget(name, guid)
	if not Clean(Safe(UnitExists, "softinteract")) then return false end
	local softGuid = Clean(Safe(UnitGUID, "softinteract"))
	if guid and softGuid then return guid == softGuid end
	local softName = Clean(Safe(UnitName, "softinteract"))
	return softName ~= nil and softName == name
end

-- The bobber, while the line is in the water: what happens, the time left,
-- the catches of the session. Returns false when there is nothing to tell.
local function RenderFishing()
	local words = ns.FishingWords()
	if not words then return false end
	local status = ns.FishingStatus()
	cast.text:SetText(Paint(words, "gold"))
	cast.icon:SetTexture(FISH_ICON)
	cast.icon.wanted = true
	cast.bar:SetStatusBarColor(0.35, 0.7, 1)
	cast.bar:SetMinMaxValues(0, 1)
	cast.start, cast.finish, cast.channel, cast.timed = status.start, status.finish, true, true
	cast.active = true
	cast:Tick()
	local details = {}
	if status.catches > 0 then details[#details + 1] = L.FISH_COUNT:format(status.catches) end
	if status.noLure then details[#details + 1] = Paint(L.FISH_NO_LURE, "muted") end
	detailText:SetText(table.concat(details, SEPARATOR))
	return true
end

-- The line still in the water after the bobber was hovered.
local function FishingLocked()
	if not (fishLock and objectMode) then return false end
	local _, active = ns.FishingWords()
	return active and true or false
end

-- World objects: doors, chests, quest objects, herbs, but also decorations.
-- "Interact" is said only when the game offers the object to the interact
-- key; the other lines become the details.
local function UpdateObjectContent(data)
	local db = Content()
	local lines = U.TooltipLines(data and data.lines)
	if not lines[1] then lines = ReadGameTooltipLines() end
	if not lines[1] then current = nil return false end
	local action = db.showProfessions and DetectProfessionAction(lines) or nil
	local quests = db.showQuests and DetectQuests(lines) or nil
	local guid = data and Clean(data.guid)
	-- (read again without the game's data: the same object keeps the one it had)
	if not guid and not data and current and current.kind == "object" and current.name == lines[1].text then guid = current.guid end
	current = { kind = "object", name = lines[1].text, guid = guid, lines = lines, action = action, quests = quests,
		interactable = db.showObjects and IsInteractTarget(Clean(lines[1].text), guid) or nil }
	if not action and not db.showObjects then return false end
	for _, quest in ipairs(quests or {}) do
		if not quest.complete then current.questStatus = "objective" end
	end
	ClearLines()
	nameText:SetText(lines[1].text)
	nameText:SetTextColor(1, 1, 1)
	RenderActions(current)
	local details = {}
	for i = 2, #lines do
		local text = lines[i].text
		local used = (action and text == action.text) or text:match("%d+%s*/%s*%d+")
		if not used and #details < MAX_OBJECT_DETAILS then details[#details + 1] = text end
	end
	detailText:SetText(table.concat(details, SEPARATOR))
	current.highlight = PickHighlight(current)
	if RenderFishing() then
		fishLock = true
		current.highlight = "action"
	end
	skin:SetHighlight(current.highlight)
	Layout()
	return true
end

-- The game tooltip's level line of an enemy, in the color of its difficulty.
local function ColorLevelLine(tooltip, unit)
	if not Clean(Safe(UnitCanAttack, "player", unit)) then return end
	local level = Clean(Safe(UnitLevel, unit))
	if not level then return end
	local name = tooltip.GetName and tooltip:GetName()
	for index = 2, math.min(tooltip:NumLines(), 5) do
		local line = name and _G[name .. "TextLeft" .. index]
		local text = line and Clean(line:GetText())
		if text and text:find(LEVEL, 1, true) then
			line:SetTextColor(World.LevelColor(level, false, unit))
			return
		end
	end
end

function ns.GetHighlightMode() return skin and skin:GetHighlight() end -- (tests)

-- Debug --------------------------------------------------------------------------

local function DebugText(value)
	if value == nil then return "-" end
	if IsSecret(value) then return L.DEBUG_SECRET end
	return tostring(value)
end

local function DebugReport(anchor)
	if not ns.debug or not current then return end
	local a = current
	-- Where the label is, where it is asked to be, and what the game says of the nameplate.
	local _, plate = U.NameplateFor(UNIT)
	local plates = C_NamePlate and Safe(C_NamePlate.GetNamePlates) or {}
	ns.Print(("%s %s  (%s: %s [%s, %s, %d], %s: %s)"):format(
		Paint(a.kind == "object" and L.DEBUG_OBJECT or L.DEBUG_UNIT, "gold"), DebugText(a.name),
		L.DEBUG_ANCHOR, anchor or "-", ns.db.label.anchor, plate, type(plates) == "table" and #plates or 0,
		L.DEBUG_ZONE, DebugText(ns.zone)))
	local texts = {}
	for i, line in ipairs(a.lines or {}) do texts[#texts + 1] = i .. ") " .. (line.text or L.DEBUG_SECRET) end
	if #texts > 0 then ns.Print("  " .. L.DEBUG_LINES .. " " .. table.concat(texts, "  |  ")) end
	local action = a.action and ((a.action.prof and a.action.prof.name or a.action.text) .. (" (" .. (a.action.possible and L.DEBUG_YES or L.DEBUG_NO) .. ")"))
	local quests = {}
	for _, q in ipairs(a.quests or {}) do quests[#quests + 1] = q.text end
	ns.Print(("  %s %s | %s %s (%s) | %s %s | %s %s | %s %s"):format(
		L.DEBUG_PROFESSION, DebugText(action), L.DEBUG_QUESTS, DebugText(a.questStatus),
		#quests > 0 and table.concat(quests, ", ") or "-", L.DEBUG_LOOT, a.loot and L.DEBUG_YES or "-",
		L.DEBUG_ROLE, DebugText(a.role), L.DEBUG_RELATION, DebugText(a.relation)))
	if a.isPlayer then
		local entry = Inspect.cache[a.guid or ""]
		local trees = {}
		for _, tree in ipairs(entry and entry.talents or {}) do trees[#trees + 1] = tree.name .. " " .. tree.points end
		ns.Print(("  %s %s (%s) | %s %s"):format(L.DETAILS_TALENTS, #trees > 0 and table.concat(trees, ", ") or "-",
			DebugText(Safe(GetNumTalentTabs, true)), L.DETAILS_ITEM_LEVEL, DebugText(entry and entry.itemLevel)))
	end
	ns.Print(("  %s %s | %s %s"):format(L.DEBUG_THREAT, a.threat and L.DEBUG_YES or "-",
		L.DEBUG_HIGHLIGHT, DebugText(a.highlight)))
	-- Other tooltip windows on screen (a bubble that should not be there).
	local others = {}
	for _, other in ipairs(ns.VisibleTooltips()) do
		others[#others + 1] = (Clean(Safe(other.GetName, other)) or "?") .. (ns.IsTooltipHidden(other) and (" (" .. L.DEBUG_HIDDEN .. ")") or "")
	end
	ns.Print("  " .. L.DEBUG_OTHER_TOOLTIPS .. " " .. (#others > 0 and table.concat(others, ", ") or "-"))
end

function ns.DebugEnvironment()
	local function has(v) return v and Paint(L.DEBUG_YES, "good") or Paint(L.DEBUG_MISSING, "bad") end
	ns.Print(("%s %s | %s %s | %s %s"):format(L.DEBUG_ZONE, DebugText(ns.zone), L.DEBUG_COMBAT, ns.inCombat and L.DEBUG_YES or L.DEBUG_NO,
		L.DEBUG_PROFILE, DebugText(ns.profileName)))
	local names = {}
	for _, prof in ipairs(professions) do names[#names + 1] = ("%s %d (%s)"):format(prof.name, prof.rank, DebugText(prof.skillLine)) end
	ns.Print(L.DEBUG_PROFESSIONS .. " " .. (#names > 0 and table.concat(names, ", ") or "-"))
	ns.Print(("%s C_TooltipInfo %s, C_NamePlate %s, NotifyInspect %s, CanLootUnit %s, issecretvalue %s, Total RP 3 %s"):format(
		L.DEBUG_API, has(C_TooltipInfo and C_TooltipInfo.GetUnit), has(C_NamePlate and C_NamePlate.GetNamePlateForUnit), has(NotifyInspect),
		has(CanLootUnit), has(issecretvalue),
		has(AddOn_TotalRP3 and AddOn_TotalRP3.Player)))
	-- Style asked versus what each window really draws.
	local function drawn(owner)
		local report = owner and ns.Skin.Get(owner) and ns.Skin.Get(owner):Report()
		if not report then return "-" end
		if not report.active then return L.DEBUG_DRAWN_OFF end
		if report.wanderer and report.game then return Paint(L.DEBUG_DRAWN_BOTH, "bad") end
		return report.game and L.DEBUG_DRAWN_GAME or (report.wanderer and L.DEBUG_DRAWN_WANDERER or "?")
	end
	ns.Print(("%s %s | %s %s | %s %s"):format(L.DEBUG_STYLE, ns.db.label.style,
		L.DEBUG_LABEL, drawn(frame), L.DEBUG_TOOLTIP, drawn(GameTooltip)))
end

-- Display ------------------------------------------------------------------

-- Clicking or turning the camera makes the game forget what is hovered.
-- A click on a character (the game loses who is hovered for its length): a
-- button held with the mouse still. A button held while the camera turns (the
-- mouse moving, or the game turning the view) is no click: the game then hands
-- its nameplates over to others, the label must not stay.
local CLICK_SLACK = 6 -- pixels the mouse may move during a click
local pressX, pressY
local function IsClicking()
	local down = IsMouseButtonDown and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) or false
	if not down then
		pressX = nil
		return false
	end
	if IsMouselooking and IsMouselooking() then return false end
	local x, y = GetCursorPosition()
	if not pressX then pressX, pressY = x, y end
	return math.abs(x - pressX) + math.abs(y - pressY) <= CLICK_SLACK * (UIParent:GetEffectiveScale() or 1)
end

local lastClick -- time of the last click (never a camera turn)

-- Name of the object under the world cursor. Returns nil when there is none,
-- true when the name is protected, and supported = false when the game does
-- not provide this information (then the game tooltip is used instead).
local function WorldCursorObject()
	if not (C_TooltipInfo and C_TooltipInfo.GetWorldCursor) then return nil, false end
	local data = Safe(C_TooltipInfo.GetWorldCursor)
	local first = data and data.lines and data.lines[1]
	if not first then return nil, true end
	return Clean(first.leftText) or true, true
end

-- (asked several times a frame: the world cursor read once a frame)
local hoveredAt, hovered
local function IsObjectStillHovered()
	local now = GetTime()
	if hoveredAt == now then return hovered end
	hoveredAt = now
	if Clean(Safe(UnitExists, UNIT)) or not IsOverWorld() then
		hovered = false
	else
		local name, supported = WorldCursorObject()
		if supported then hovered = name ~= nil else hovered = GameTooltip:IsShown() end
	end
	return hovered
end

-- A hovered player with a Total RP 3 profile: TRP3's own card describes them (option).
-- (the profile asked once a second per player: this is read on every frame)
local rpGuid, rpAt, rpTakes = nil, 0, false
local function CardLeftToTRP3()
	local db = ns.db
	if not (db.rp.leaveCard and UNIT == "mouseover" and AddOn_TotalRP3) then return false end
	local guid = Clean(Safe(UnitGUID, UNIT))
	if not guid or not Clean(Safe(UnitIsPlayer, UNIT)) then return false end
	local now = GetTime()
	if guid ~= rpGuid or now - rpAt > 1 then rpGuid, rpAt, rpTakes = guid, now, GetRPPlayer() ~= nil end
	return rpTakes
end

-- The settings allow the label right now (enabled, not hidden in combat).
local function LabelAllowed()
	local db = ns.db
	if not (db and db.enabled and db.label.enabled) or ns.sceneActive then return false end
	if CardLeftToTRP3() then return false end
	return not (db.label.hideInCombat and ns.inCombat)
end

-- Your target stays described while nothing else is hovered (option).
-- In a fight the game loses and finds the hovered character again several
-- times a second (it moves under the mouse): such a blink is not leaving it.
local HOVER_GRACE = 0.25 -- seconds
local lastHover = 0 -- when something was hovered last

local function Hovering()
	if Clean(Safe(UnitExists, "mouseover")) then lastHover = GetTime() return true end
	return GetTime() - lastHover < HOVER_GRACE
end

-- In a fight the label never stays on your target: only what you hover.
local function StickyTarget()
	local db = ns.db
	return db and db.label.stickyTarget and not ns.inCombat and not objectMode and not Hovering()
		and Clean(Safe(UnitExists, "target")) and true or false
end

-- With a controller there is no mouse to hover with: the one the game points at (its soft target: an enemy,
-- a friend, someone to talk to) is the one you look at.
local SOFT_UNITS = { "softenemy", "softfriend", "softinteract" }
local function SoftUnit()
	if not ns.Pad.On() then return nil end
	for _, unit in ipairs(SOFT_UNITS) do
		if Clean(Safe(UnitExists, unit)) and not Clean(Safe(UnitIsGameObject, unit)) then return unit end
	end
	return nil
end
local function IsSoft(unit) return unit == "softenemy" or unit == "softfriend" or unit == "softinteract" end

local function SetUnit(unit)
	if unit == UNIT then return false end
	UNIT, TARGET = unit, unit .. "target"
	return true
end

function ns.LabelUnit() return UNIT end

-- Returns show, held: held means the hovered thing is momentarily missing
-- (click, camera) and the label keeps its content and place.
local function ShouldShow()
	local db = ns.db
	if not LabelAllowed() then return false end
	local clicking = IsClicking()
	if clicking then lastClick = GetTime() end
	local present
	if objectMode then
		present = IsObjectStillHovered() or FishingLocked()
	else
		-- Your target: only while it is on screen (its nameplate shown).
		local onScreen = UNIT ~= "target" or (U.NameplateFor(UNIT)) ~= nil
		present = Clean(Safe(UnitExists, UNIT)) and onScreen
			and (UNIT == "target" or IsSoft(UNIT) or not db.label.worldOnly or IsOverWorld() or clicking or OverOwnPortrait())
	end
	if present then
		if UNIT == "mouseover" and not objectMode then lastHover = GetTime() end
		return true, false
	end
	-- Missing only because of a click: keep it during the click and just after.
	-- (Never for your target: it is either on screen or gone.)
	if current and UNIT ~= "target" and (clicking or (lastClick and GetTime() - lastClick < HOLD_GRACE)) then return true, true end
	-- The hovered character blinked out a moment (a fight): it stays.
	if current and current.kind == "unit" and UNIT == "mouseover" and GetTime() - lastHover < HOVER_GRACE then return true, true end
	return false
end

local function GetNameplate()
	-- An object: on it only while the game offers it to the interact key (its own plate then). Its words may
	-- come from there with the mouse anywhere else: at the cursor, they would stand far from it.
	if objectMode then
		if not (current and current.name and IsInteractTarget(current.name, current.guid)) then return end
		return (U.NameplateFor("softinteract"))
	end
	return (U.NameplateFor(UNIT))
end

local anchoredPlate, anchoredLow -- nameplate the label is attached to, if any; low: on the head
local anchoredGUID -- the character that plate carried then
local plateSeen = 0 -- when the plate of the one described was there last
local PLATE_GRACE = 0.3 -- seconds a missing plate is waited for

-- The game hands its nameplates over to other characters (the camera turns,
-- someone leaves the screen): a plate still carrying the one described?
local function StillTheirs(plate)
	local token = plate and plate:IsShown() and U.PlateUnit(plate)
	local guid = token and Clean(Safe(UnitGUID, token))
	return guid ~= nil and guid == anchoredGUID
end

-- Gone at once: never above someone else.
local function Vanish()
	targetAlpha = 0
	frame:SetAlpha(0)
	anchoredPlate, anchoredGUID = nil, nil
end

-- Returns "head" or "cursor", the place actually used. An anchor to a
-- nameplate follows it by itself: it is only set again when the plate changes.
local function Position()
	if FishingLocked() and not IsObjectStillHovered() then
		-- The bobber's own plate when the game gives one (soft interact), else where it was.
		local plate = U.NameplateFor("softinteract")
		if plate and plate ~= anchoredPlate then
			frame:ClearAllPoints()
			frame:SetPoint("BOTTOM", plate, "TOP", 0, HEAD_OFFSET)
			anchoredPlate = plate
		end
		return "head"
	end
	local plate = ns.db.label.anchor == "head" and not OverOwnPortrait() and GetNameplate()
	if plate then plateSeen = GetTime() end
	if not plate and anchoredPlate then
		-- The game lost the plate an instant (a fight): the label stays where it is,
		-- never a jump to the cursor and back.
		if targetAlpha > 0 and GetTime() - plateSeen < PLATE_GRACE and StillTheirs(anchoredPlate) then return "head" end
		-- Fading away (the mouse left): above the head it came from, while it is theirs.
		if targetAlpha == 0 and StillTheirs(anchoredPlate) then return "head" end
		-- Your target gone from the screen, or the plate given to another: gone.
		if targetAlpha == 0 or UNIT == "target" then
			Vanish()
			return "head"
		end
	end
	-- Your target off the screen: never at the cursor.
	if not plate and UNIT == "target" then return "head" end
	if plate then
		-- An invisible plate takes no room: the label stands right on the head,
		-- unless the game writes the name there itself (then just over it).
		local low = ns.IsPlateQuiet(plate) and not ns.GameShowsName(UNIT) or false
		if plate ~= anchoredPlate or low ~= anchoredLow then
			frame:ClearAllPoints()
			-- (above an object's gathering icon and its stars)
			frame:SetPoint("BOTTOM", plate, low and "BOTTOM" or "TOP", 0, HEAD_OFFSET + (objectMode and 30 or 0))
			anchoredPlate, anchoredLow = plate, low
		end
		anchoredGUID = not objectMode and (Clean(Safe(UnitGUID, UNIT)) or anchoredGUID) or nil
		return "head"
	end
	anchoredPlate = nil
	frame:ClearAllPoints()
	local x, y = GetCursorPosition()
	local scale = frame:GetEffectiveScale()
	frame:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x / scale, y / scale + ns.db.label.offset)
	return "cursor"
end

-- Tooltips the label replaces in the world are made transparent (the game
-- keeps managing them). Those opened by a click (chat links) or comparing
-- equipment are never touched.
local KEPT_TOOLTIPS = {
	ItemRefTooltip = true, ItemRefShoppingTooltip1 = true, ItemRefShoppingTooltip2 = true,
	ShoppingTooltip1 = true, ShoppingTooltip2 = true,
}
local hiddenTooltips = {}

-- Parts the game draws apart from its tooltip (its health bar may not follow
-- the tooltip's opacity): hidden and given back with it.
local TOOLTIP_PARTS = { GameTooltip = { "GameTooltipStatusBar", "WandererTooltipPower" } }

local function SetTooltipHidden(tooltip, hide)
	local name = tooltip.GetName and Clean(Safe(tooltip.GetName, tooltip))
	local parts = name and TOOLTIP_PARTS[name] or {}
	if hide then
		if tooltip:GetAlpha() > 0 then tooltip:SetAlpha(0) end
		for _, part in ipairs(parts) do
			local piece = _G[part]
			if piece and piece:GetAlpha() > 0 then piece:SetAlpha(0) end
		end
		hiddenTooltips[tooltip] = true
	elseif hiddenTooltips[tooltip] then
		tooltip:SetAlpha(1)
		for _, part in ipairs(parts) do
			if _G[part] then _G[part]:SetAlpha(1) end
		end
		hiddenTooltips[tooltip] = nil
	end
end

function ns.IsTooltipHidden(tooltip)
	return hiddenTooltips[tooltip] == true
end

-- In the world, Wanderer's label takes the place of the game tooltip.
local function ReplacesGameTooltip()
	local db = ns.db
	return db and db.enabled and db.hideUnitTooltip and db.label.enabled and IsOverWorld()
end

-- Whether the label describes what is hovered in the world, decided from the
-- settings only (never from timing): characters always, objects when enabled.
local function LabelHandlesWorld()
	if not LabelAllowed() then return false end
	-- (not your kept target: it says nothing of what the mouse is on)
	if Clean(Safe(UnitExists, "mouseover")) or IsSoft(UNIT) and Clean(Safe(UnitExists, UNIT)) then return true end
	return ns.db.label.showObjects and true or false
end

-- Either the label or the game's tooltips, never one then the other.
-- Over a unit frame, the game's tooltip of the character (never of an aura).
local function UnitFrameTooltip(tooltip)
	local db = ns.db
	if not (db and db.enabled and tooltip == GameTooltip) then return false end
	local _, unit = Safe(tooltip.GetUnit, tooltip)
	if not Clean(unit) then return false end
	if OverOwnPortrait() and db.label.enabled then return true end
	return db.hideTargetTooltip and Over(TargetFrame) or false
end

local decided = setmetatable({}, { __mode = "k" }) -- tooltip -> hidden or not, as last decided

local function TooltipWanted(tooltip)
	-- (the button the controller has chosen: its tooltip, wherever the game believes the cursor is)
	local chosen = ns.Pad.Current()
	if chosen and tooltip.IsOwned and Clean(Safe(tooltip.IsOwned, tooltip, chosen)) == true then return false end
	local name = tooltip.GetName and Clean(Safe(tooltip.GetName, tooltip))
	-- A fight with the label hidden (option): no tooltip over characters either.
	local db = ns.db
	-- (Whatever the game says is hovered at that instant: it loses it now and then in a fight.)
	local quietFight = db and db.label.hideInCombat and ns.inCombat
	local hide = not KEPT_TOOLTIPS[name or ""]
		and (ReplacesGameTooltip() and (LabelHandlesWorld() or quietFight) or UnitFrameTooltip(tooltip))
	return hide and true or false
end

-- A tooltip Wanderer made clear, about to be seen again (a fight over): still wanted only while the mouse is on what
-- it describes. Its owner left meanwhile (a bag's item, a button), the game had it fading out and never closed it: closed
-- now, never back on screen alone.
local function Stale(tooltip)
	if not hiddenTooltips[tooltip] then return false end
	local owner = tooltip.GetOwner and Safe(tooltip.GetOwner, tooltip)
	if not owner or owner == UIParent or owner == WorldFrame then return false end
	local chosen = ns.Pad.Current()
	if chosen and owner == chosen then return false end
	if not (owner.IsVisible and Clean(Safe(owner.IsVisible, owner))) then return true end
	return owner.IsMouseOver and Clean(Safe(owner.IsMouseOver, owner)) == false or false
end

local function UpdateTooltipVisibility(tooltip)
	local hide = TooltipWanted(tooltip)
	if not hide and Stale(tooltip) then
		decided[tooltip] = nil
		tooltip:Hide()
		return
	end
	decided[tooltip] = hide
	SetTooltipHidden(tooltip, hide)
end

-- Any game tooltip (watched by Tooltips.lua): checked when it shows and on
-- every frame before drawing, so the game cannot bring it back.
function ns.WatchTooltip(tooltip)
	tooltip:HookScript("OnShow", UpdateTooltipVisibility)
	tooltip:HookScript("OnUpdate", UpdateTooltipVisibility)
	tooltip:HookScript("OnHide", function(self)
		decided[self] = nil
		SetTooltipHidden(self, false)
	end)
end

local function Show()
	targetAlpha = 1
	sinceRefresh, sinceScan = 0, 0
	frame:Show()
	local anchor = Position()
	-- The small name of a group member steps aside at once (only the label's plate looked at, when it has one).
	ns.RefreshPlates(anchoredPlate)
	DebugReport(anchor)
end

local ShowSticky

local function OnUpdate(self, elapsed)
	-- Nothing hovered any more: your target (option); hovered again: the mouse.
	if not objectMode then
		local wanted = (not Hovering() and SoftUnit()) or (StickyTarget() and "target") or "mouseover"
		if SetUnit(wanted) and Clean(Safe(UnitExists, UNIT)) then
			-- The same character under another name (hovered, then your target): nothing to redo.
			local same = current and current.guid and current.guid == Clean(Safe(UnitGUID, UNIT))
			if not same then UpdateContent(true) end
			targetAlpha = 1
		end
	end
	local show, held = ShouldShow()
	if targetAlpha > 0 and not show then targetAlpha = 0 end
	local alpha = ns.Skin.Fade(self, targetAlpha, elapsed, FADE_IN, FADE_OUT)
	if alpha == 0 and targetAlpha == 0 then
		if objectMode then SetTooltipHidden(GameTooltip, false) end
		objectMode, fishLock = false, false
		current = nil
		skin:SetHighlight(nil)
		self:Hide()
		-- Gone from an object or a character: back on your target if it stays.
		if ns.db.label.stickyTarget then C_Timer.After(0.1, ShowSticky) end
		return
	end
	skin:Animate()
	sinceRefresh = sinceRefresh + elapsed
	sinceScan = sinceScan + elapsed
	if held then
		-- Keep content and place while the click lasts; your target is followed
		-- still: the game hands its nameplates over to others as the camera turns.
		if UNIT == "target" then Position() end
		-- (the plate given to someone else meanwhile: gone at once)
		if UNIT ~= "target" and anchoredPlate and not StillTheirs(anchoredPlate) then Vanish() end
		return
	end
	-- Shift pressed or released over a character: the closer look at once.
	local shift = not objectMode and ns.db.label.shiftDetails and U.PadShiftDown() and true or false
	if shift ~= shiftDown then
		shiftDown = shift
		sinceRefresh = REFRESH_DELAY
	end
	cast:Tick()
	targetCast:Tick()
	if targetAlpha > 0 and sinceRefresh >= REFRESH_DELAY then
		sinceRefresh = 0
		if objectMode and not IsObjectStillHovered() and FishingLocked() then
			-- Away from the bobber: only the words change, the label stays where it is.
			RenderFishing()
			Layout()
		elseif objectMode then
			UpdateObjectContent()
		else
			local full = sinceScan >= SCAN_DELAY
			if full then sinceScan = 0 end
			UpdateContent(full)
		end
	end
	Position()
end

-- Called whenever the game tooltip shows something that is not a character.
-- data: the tooltip data when called while the game fills the tooltip.
local function OnWorldTooltip(data)
	if not LabelAllowed() or not (ns.db.label.showProfessions or ns.db.label.showObjects) then return end
	if Clean(Safe(UnitExists, "mouseover")) or not IsOverWorld() then return end
	if not data and not GameTooltip:IsShown() then return end
	-- (your kept target, or the one the game points at, gives way to the object: nothing of its place is kept)
	if not objectMode then anchoredPlate, anchoredGUID = nil, nil end
	SetUnit("mouseover")
	objectMode = true
	if UpdateObjectContent(data) then
		Show()
		return true
	end
	objectMode = false
	if ns.debug and current and current.name then DebugReport(nil) end
	return false
end

local function IsLabelActive()
	return frame:IsShown() and targetAlpha > 0
end
ns.IsLabelActive = IsLabelActive

-- The nameplate the label stands on right now, if any.
function ns.LabelPlate()
	return IsLabelActive() and anchoredPlate or nil
end

local function OnEvent(_, event, ...)
	if event == "MODIFIER_STATE_CHANGED" then
		-- Shift held or let go: every objective, or the first three again.
		local key = ...
		if (key == "LSHIFT" or key == "RSHIFT") and current and current.quests and #current.quests > MAX_QUEST_LINES
			and IsLabelActive() then
			RenderActions(current)
			Layout()
		end
		return
	end
	if event == "INSPECT_READY" then
		local guid = ...
		if not Inspect.OnReady(guid, UNIT) then return end
		if targetAlpha > 0 and not objectMode then UpdateContent(true) end
		return
	end
	if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
		-- A fight starts or ends: what is shown follows at once (its own lines in a fight).
		C_Timer.After(0.1, function()
			if targetAlpha > 0 and not objectMode then UpdateContent(true) end
			-- The fight over: back on your target.
			if event == "PLAYER_REGEN_ENABLED" then ShowSticky() end
		end)
		return
	end
	if event == "PLAYER_LOGIN" or event == "SKILL_LINES_CHANGED" then
		RefreshProfessions()
		return
	end
	if event == "NAME_PLATE_UNIT_ADDED" then
		-- Your target back on screen: the label comes back on it.
		local unit = ...
		if StickyTarget() and Clean(Safe(UnitIsUnit, unit, "target")) and not IsLabelActive() then ShowSticky() end
		return
	end
	-- (a controller: the game points at someone else; the label comes to them, even from hidden)
	if event == "PLAYER_SOFT_ENEMY_CHANGED" or event == "PLAYER_SOFT_FRIEND_CHANGED" or event == "PLAYER_SOFT_INTERACT_CHANGED" then
		local soft = not objectMode and not Hovering() and SoftUnit()
		if soft then
			SetUnit(soft)
			if ShouldShow() and UpdateContent(true) then Show() end
		end
		return
	end
	if event == "PLAYER_TARGET_CHANGED" then
		-- Your target let go (a click in the void, Escape), nobody hovered: the label leaves at once (that
		-- click is no click on a character, nothing to wait for).
		if not Clean(Safe(UnitExists, "target")) and not Clean(Safe(UnitExists, "mouseover")) and not objectMode
			and IsLabelActive() then
			lastClick = nil
			SetUnit("mouseover")
			Vanish()
			return
		end
		if StickyTarget() then
			-- Another target: described at once (and the label moves to it).
			SetUnit("mouseover")
			ShowSticky()
		end
		return
	end
	-- UPDATE_MOUSEOVER_UNIT. Without a unit (for example during a click), the
	-- update loop decides whether the label stays.
	if not Clean(Safe(UnitExists, "mouseover")) then return end
	SetUnit("mouseover")
	objectMode = false
	if ShouldShow() and UpdateContent(true) then
		Show()
	else
		targetAlpha = 0
	end
end

-- Your target, described while nothing is hovered (option).
ShowSticky = function()
	if not (frame and StickyTarget()) then return end
	SetUnit("target")
	if ShouldShow() and UpdateContent(true) then Show() end
end

function ns.RefreshLabel()
	if not frame then return end
	frame:SetScale(ns.Skin.Scale())
	ns.Skin.ApplyFont()
	skin:SetHighlight(nil)
	if not ns.db.label.enabled then
		targetAlpha = 0
	elseif targetAlpha > 0 then
		if objectMode then UpdateObjectContent() else UpdateContent(true) end
	end
end

local function CreateLine(template, r, g, b)
	return ns.Skin.CreateText(frame, template, r, g, b)
end

function ns.InitLabel()
	-- Background, border, badges and highlights: the shared engine.
	-- (a piece of the screen: over the world, the name plates and the unit frames, under every window)
	frame, skin = ns.Skin.CreateWindow("WandererLabel", "MEDIUM", nil, true)
	frame:SetFrameStrata("MEDIUM")
	frame:SetFrameLevel(1)
	skin.minOpacity = nil -- (the opacity chosen, as it is: the label's look)
	frame:SetAlpha(0)
	frame:EnableMouse(false)

	-- Rank icon, left of the name.
	rankIcon = frame:CreateTexture(nil, "OVERLAY")
	rankIcon:SetSize(RANK_ICON_SIZE, RANK_ICON_SIZE)
	rankIcon:Hide()

	nameText = CreateLine("GameTooltipHeaderText", ns.Skin.ScreenRGB("gold"))
	rankIcon:SetPoint("RIGHT", nameText, "LEFT", -4, 0)
	alertText = CreateLine("GameTooltipText")
	titleText = CreateLine("GameTooltipText")
	questStatusText = CreateLine("GameTooltipText")
	identityText = CreateLine("GameTooltipText", 1, 1, 1)
	actionText = CreateLine("GameTooltipText", 1, 1, 1)
	questText = CreateLine("GameTooltipText", 1, 1, 1)
	detailText = CreateLine("GameTooltipText", 0.8, 0.8, 0.8)
	moreText = CreateLine("GameTooltipText", 0.8, 0.8, 0.8)
	-- The quest objectives come right after the level and the status; the
	-- closer look (Shift) right under the level.
	LINES = { alertText, titleText, questStatusText, identityText, actionText, detailText, moreText, questText }
	-- One line each: cut at the frame's edge rather than folded under it.
	for _, line in ipairs({ nameText, alertText, titleText, questStatusText, identityText, detailText }) do
		if line.SetWordWrap then line:SetWordWrap(false) end
	end

	unitPortrait = ns.Skin.RoundPortrait(frame, PORTRAIT_SIZE)
	unitPortrait:Hide()
	unitPortrait.ring:Hide()

	-- The target block (laid out on its own, after the lines).
	target.line = frame:CreateTexture(nil, "ARTWORK")
	target.line:SetHeight(1)
	target.line:SetColorTexture(ns.Skin.ScreenRGB("gold", 0.25))
	target.portrait = ns.Skin.RoundPortrait(frame, TARGET_PORTRAIT)
	targetText = CreateLine("GameTooltipTextSmall", 0.8, 0.8, 0.8)
	target.info = CreateLine("GameTooltipTextSmall", 0.65, 0.65, 0.65)
	target.bar = U.NewBar(frame, TARGET_BAR_HEIGHT)
	target.power = U.NewBar(frame, TARGET_POWER_HEIGHT)
	for _, part in ipairs({ target.line, target.portrait, target.portrait.ring, targetText, target.info, target.bar }) do part:Hide() end

	cast, targetCast = ns.Casts.New(frame), ns.Casts.New(frame)

	healthBar = U.NewBar(frame, HEALTH_HEIGHT)
	powerBar = U.NewBar(frame, POWER_HEIGHT)

	frame:SetScript("OnUpdate", OnUpdate)
	frame:SetScript("OnEvent", OnEvent)
	frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
	frame:RegisterEvent("INSPECT_READY")
	frame:RegisterEvent("PLAYER_TARGET_CHANGED")
	for _, soft in ipairs({ "PLAYER_SOFT_ENEMY_CHANGED", "PLAYER_SOFT_FRIEND_CHANGED", "PLAYER_SOFT_INTERACT_CHANGED" }) do
		pcall(frame.RegisterEvent, frame, soft)
	end
	frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	frame:RegisterEvent("PLAYER_LOGIN")
	frame:RegisterEvent("MODIFIER_STATE_CHANGED")
	frame:RegisterEvent("SKILL_LINES_CHANGED")
	frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	frame:RegisterEvent("PLAYER_REGEN_DISABLED")
	ns.RefreshLabel()

	-- Gatherable objects (herbs, ore...) only exist as game tooltips: read the
	-- ones shown without data on the next frame. Visibility: ns.WatchTooltip.
	GameTooltip:HookScript("OnShow", function()
		C_Timer.After(0, function() if not IsLabelActive() or UNIT == "target" then OnWorldTooltip() end end)
	end)
	if TooltipDataProcessor then
		TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, function(tooltip, data)
			if tooltip ~= GameTooltip then return end
			-- Characters: the label follows the mouseover itself. Objects: read now.
			if not (data and Enum.TooltipDataType and data.type == Enum.TooltipDataType.Unit) then
				OnWorldTooltip(data)
			elseif ns.db and ns.db.enabled and not IsOverWorld() then
				local _, unit = Safe(tooltip.GetUnit, tooltip)
				unit = Clean(unit)
				-- Over a frame: an enemy's level in its difficulty color.
				if unit and ns.db.label.showDifficulty then ColorLevelLine(tooltip, unit) end
				-- Over a portrait or a group frame: what Wanderer knows of the player.
				local lines = unit and ns.db.label.shiftDetails and KnownDetails(unit)
				for _, line in ipairs(lines or {}) do tooltip:AddLine(line, 1, 1, 1) end
			end
			-- Decided before the tooltip is drawn: no flash of the game tooltip.
			UpdateTooltipVisibility(GameTooltip)
		end)
	end
end
