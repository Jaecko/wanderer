local _, ns = ...
local L = ns.L

-- What can be known of a player beyond the label's first look: the branch
-- they play and its role, their talents, their item level. Other players
-- need an inspection: asked out of combat, within reach, throttled, kept a
-- few minutes per character. Used by the label (Label.lua).

local U = ns.Util
local Safe, Clean, IsSecret = U.Safe, U.Clean, U.IsSecret
local HasAtlas = U.HasAtlas
local SEPARATOR = U.SEPARATOR

local INSPECT_DELAY = 1.5
local INSPECT_KEEP = 300 -- seconds an inspection is trusted before asking again
local INSPECT_KEEP_EMPTY = 60 -- seconds one without talents is (their talents may come later, or a low level has none)
local INSPECT_MOST = 200 -- inspections kept at most (a crowded city)
-- Equipment counted in the average item level (no shirt, no tabard).
local GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17 }

-- Inspection of other players ------------------------------------------------

local inspected = {} -- GUID -> { time, spec, talents, itemLevel }
local waiters = {} -- GUID -> { done }: told when the game answers (Gear)
local pendingGUID, pendingUnit, lastInspect = nil, nil, 0
local lastReadGUID -- whose answer the game gave last (INSPECT_READY); nil when never told or hidden by the game

-- Whether the game's last inspection may be this unit's: false only when it is known to be another player's.
local function LastIsOf(unit)
	if lastReadGUID == nil then return true end
	return lastReadGUID == Clean(Safe(UnitGUID, unit))
end
-- (listening first of the family: the modules' own listeners are made after this one)
local readListener = CreateFrame("Frame")
readListener:RegisterEvent("INSPECT_READY")
readListener:SetScript("OnEvent", function(_, _, guid) lastReadGUID = Clean(guid) end)

local function SpecName(specID)
	specID = Clean(specID)
	if not specID or specID <= 0 then return end
	local _, name = Safe(GetSpecializationInfoByID, specID)
	return Clean(name)
end

-- WoW Forever keeps the three branches of old in one tree of today's talent
-- system, side by side: each node belongs to the branch of its column. The
-- columns are found from where the nodes stand (the two widest gaps between
-- them), the names from Wanderer's knowledge of every class (or the game's).
local BRANCHES = 3

-- What Wanderer knows of the classes: their three branches in the game's
-- order (left to right in the talent window) and the role each one plays.
-- The names: Wanderer's (L.BRANCH_*), the game's only for a class it does not know.
local CLASS_BRANCHES = {
	WARRIOR = { { "ARMS", "DAMAGER" }, { "FURY", "DAMAGER" }, { "PROTECTION", "TANK" } },
	PALADIN = { { "HOLY", "HEALER" }, { "PROTECTION", "TANK" }, { "RETRIBUTION", "DAMAGER" } },
	HUNTER = { { "BEAST_MASTERY", "DAMAGER" }, { "MARKSMANSHIP", "DAMAGER" }, { "SURVIVAL", "DAMAGER" } },
	ROGUE = { { "ASSASSINATION", "DAMAGER" }, { "COMBAT", "DAMAGER" }, { "SUBTLETY", "DAMAGER" } },
	PRIEST = { { "DISCIPLINE", "HEALER" }, { "HOLY", "HEALER" }, { "SHADOW", "DAMAGER" } },
	SHAMAN = { { "ELEMENTAL", "DAMAGER" }, { "ENHANCEMENT", "DAMAGER" }, { "RESTORATION", "HEALER" } },
	MAGE = { { "ARCANE", "DAMAGER" }, { "FIRE", "DAMAGER" }, { "FROST", "DAMAGER" } },
	WARLOCK = { { "AFFLICTION", "DAMAGER" }, { "DEMONOLOGY", "DAMAGER" }, { "DESTRUCTION", "DAMAGER" } },
	-- Feral: a bear tanks, a cat strikes; the points alone cannot tell.
	DRUID = { { "BALANCE", "DAMAGER" }, { "FERAL", "FERAL" }, { "RESTORATION", "HEALER" } },
}

local function ClassBranches(unit)
	local _, classFile = Safe(UnitClass, unit)
	return Clean(classFile) and CLASS_BRANCHES[classFile]
end

local function BranchNames(unit)
	local known = ClassBranches(unit) or {}
	local names = {}
	for index, branch in ipairs(known) do names[index] = L["BRANCH_" .. branch[1]] end
	local _, _, classID = Safe(UnitClass, unit)
	classID = Clean(classID)
	-- A class Wanderer knows: its own names (the game's may come out garbled).
	if not classID or known[1] then return names end
	local count = Clean(Safe(GetNumSpecializationsForClassID, classID)) or 0
	if count == BRANCHES then
		for index = 1, BRANCHES do
			local _, name = Safe(GetSpecializationInfoForClassID, classID, index)
			names[index] = names[index] or Clean(name)
		end
	end
	return names
end

-- A talent tree: its nodes, each in its branch, its tier (its row within the branch, from 1) and its
-- column; what it gives (the spell of its first entry), its ranks (bought, at most) and the nodes it opens
-- (the arrows). nil when the game says nothing.
local function ReadTree(configID)
	if not (C_Traits and C_Traits.GetConfigInfo and configID) then return nil end
	local config = Safe(C_Traits.GetConfigInfo, configID)
	local treeID = type(config) == "table" and config.treeIDs and config.treeIDs[1]
	if not treeID then return nil end
	local nodes, xs = {}, {}
	for _, nodeID in ipairs(Safe(C_Traits.GetTreeNodes, treeID) or {}) do
		local node = Safe(C_Traits.GetNodeInfo, configID, nodeID)
		local x = type(node) == "table" and Clean(node.posX)
		if x and node.isVisible ~= false then
			local y = Clean(node.posY) or 0
			local opens = {}
			for _, edge in ipairs(type(node.visibleEdges) == "table" and node.visibleEdges or {}) do
				local target = Clean(edge.targetNode)
				if target then opens[#opens + 1] = target end
			end
			local entry = node.entryIDs and Clean(node.entryIDs[1])
			nodes[#nodes + 1] = { id = nodeID, x = x, y = y, entry = entry, opens = opens,
				ranks = Clean(node.ranksPurchased) or Clean(node.currentRank) or 0, most = Clean(node.maxRanks) or 1 }
			xs[#xs + 1] = x
		end
	end
	if #nodes < BRANCHES then return nil end
	-- The two widest gaps between the columns split the three branches.
	table.sort(xs)
	local gaps = {}
	for index = 2, #xs do gaps[#gaps + 1] = { size = xs[index] - xs[index - 1], at = (xs[index] + xs[index - 1]) / 2 } end
	table.sort(gaps, function(a, b) return a.size > b.size end)
	if not (gaps[2] and gaps[2].size > 0) then return nil end
	local first, second = math.min(gaps[1].at, gaps[2].at), math.max(gaps[1].at, gaps[2].at)
	-- Each node in its branch, its row and its column there.
	local rowsOf, columnsOf = { {}, {}, {} }, { {}, {}, {} }
	for _, node in ipairs(nodes) do
		node.branch = node.x < first and 1 or (node.x < second and 2 or 3)
		rowsOf[node.branch][node.y], columnsOf[node.branch][node.x] = true, true
	end
	local function Order(set)
		local list, place = {}, {}
		for value in pairs(set) do list[#list + 1] = value end
		table.sort(list)
		for index, value in ipairs(list) do place[value] = index end
		return place
	end
	for branch = 1, BRANCHES do rowsOf[branch], columnsOf[branch] = Order(rowsOf[branch]), Order(columnsOf[branch]) end
	for _, node in ipairs(nodes) do
		node.tier, node.column = rowsOf[node.branch][node.y], columnsOf[node.branch][node.x]
		local entryInfo = node.entry and Safe(C_Traits.GetEntryInfo, configID, node.entry)
		local definition = type(entryInfo) == "table" and Clean(entryInfo.definitionID)
		local info = definition and Safe(C_Traits.GetDefinitionInfo, definition)
		node.spell = type(info) == "table" and Clean(info.spellID) or nil
	end
	return nodes
end

-- Where the game keeps a player's talents: yours, or the last inspection's (nil when it is another player's).
local function Config(unit)
	if Clean(Safe(UnitIsUnit, unit, "player")) then return C_ClassTalents and Clean(Safe(C_ClassTalents.GetActiveConfigID)) end
	if not LastIsOf(unit) then return nil end
	return Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID
end

-- The points spent in each branch; nil when none is (or no tree).
local function Points(nodes)
	if not nodes then return nil end
	local points, total = { 0, 0, 0 }, 0
	for _, node in ipairs(nodes) do
		points[node.branch] = points[node.branch] + node.ranks
		total = total + node.ranks
	end
	return total > 0 and points or nil
end

local function ReadTraits(unit)
	local points = Points(ReadTree(Config(unit)))
	if not points then return end
	local names = BranchNames(unit)
	local trees = {}
	for index = 1, BRANCHES do trees[index] = { name = names[index] or tostring(index), points = points[index] } end
	return trees
end

-- Each class's branches as their classic icons (when the game gives none of its own).
local BRANCH_ICONS = {
	WARRIOR = { "Ability_Warrior_SavageBlow", "Ability_Warrior_InnerRage", "Ability_Warrior_DefensiveStance" },
	PALADIN = { "Spell_Holy_HolyBolt", "Spell_Holy_DevotionAura", "Spell_Holy_AuraOfLight" },
	HUNTER = { "Ability_Hunter_BeastTaming", "Ability_Marksmanship", "Ability_Hunter_SwiftStrike" },
	ROGUE = { "Ability_Rogue_Eviscerate", "Ability_BackStab", "Ability_Stealth" },
	PRIEST = { "Spell_Holy_WordFortitude", "Spell_Holy_HolyBolt", "Spell_Shadow_ShadowWordPain" },
	SHAMAN = { "Spell_Nature_Lightning", "Spell_Nature_LightningShield", "Spell_Nature_MagicImmunity" },
	MAGE = { "Spell_Holy_MagicalSentry", "Spell_Fire_FireBolt02", "Spell_Frost_FrostBolt02" },
	WARLOCK = { "Spell_Shadow_DeathCoil", "Spell_Shadow_Metamorphosis", "Spell_Shadow_RainOfFire" },
	DRUID = { "Spell_Nature_StarFall", "Ability_Racial_BearForm", "Spell_Nature_HealingTouch" },
}
local function BranchIcons(unit)
	local _, classFile, classID = Safe(UnitClass, unit)
	classFile, classID = Clean(classFile), Clean(classID)
	local icons, known = {}, classFile and BRANCH_ICONS[classFile] or {}
	for index = 1, BRANCHES do
		local icon = classID and select(4, Safe(GetSpecializationInfoForClassID, classID, index))
		icons[index] = Clean(icon) or (known[index] and "Interface\\Icons\\" .. known[index]) or 134400
	end
	return icons
end

-- A player's whole tree, as the game's talent window draws it: { nodes (each with its branch, tier, column, spell,
-- ranks taken, most), names, icons (the branches'), points (by branch), main (the branch with most points) }. You read
-- live; another player from the game's last inspection (INSPECT_READY told, read right then). Nil when unknown.
function ns.UnitTalentTree(unit)
	if not unit then return nil end
	local nodes = ReadTree(Config(unit))
	local points, main = Points(nodes), nil
	if not points then return nil end
	for index = 1, BRANCHES do if not main or points[index] > points[main] then main = index end end
	return { nodes = nodes, names = BranchNames(unit), icons = BranchIcons(unit), points = points, main = main }
end

-- Your own tree (for the modules: a talents' plan): { nodes, the branches' names }.
function ns.TalentTree()
	local nodes = ReadTree(Config("player"))
	if not nodes then return nil end
	return { nodes = nodes, names = BranchNames("player") }
end

-- Average item level of what the unit wears (a two-handed weapon counts
-- twice). links: what it wears, already read (slot -> link). Returns nil, true while some items are still unknown to the client.
function ns.UnitItemLevel(unit, links)
	local api = unit and C_PaperDollInfo and Clean(Safe(C_PaperDollInfo.GetInspectItemLevel, unit))
	if type(api) == "number" and api > 0 then return math.floor(api + 0.5) end
	links = links or U.WornLinks(unit)
	local sum, worn = 0, 0
	for _, slot in ipairs(GEAR_SLOTS) do
		local link = links[slot]
		if link then
			local level = U.ItemLevel(link)
			if not level then return nil, true end
			sum, worn = sum + level, worn + 1
			if slot == 16 and U.ItemEquipKind(link) == "INVTYPE_2HWEAPON" and not links[17] then sum = sum + level end
		end
	end
	if worn > 0 then return math.floor(sum / 16 + 0.5) end
end

-- Whether a fresh inspection can be asked now (nothing is asked in a fight).
local asked = {} -- guid -> when it was asked and did not answer yet
local INSPECT_RETRY = 30
local function CanAsk(unit)
	if not NotifyInspect or InCombatLockdown() then return false end
	if InspectFrame and InspectFrame:IsShown() then return false end
	if not Clean(Safe(CanInspect, unit)) then return false end
	local guid = Clean(Safe(UnitGUID, unit))
	if guid and asked[guid] and GetTime() - asked[guid] < INSPECT_RETRY then return false end
	return true
end

-- Close enough to be inspected (unknown counts as close).
local function InReach(unit)
	-- (the game forbids the question to addons in a fight)
	if not CheckInteractDistance or InCombatLockdown() then return true end
	local close = Safe(CheckInteractDistance, unit, 1)
	return IsSecret(close) or close ~= false
end

-- The inspection of the hovered player, asked for when missing or old.
local function Inspection(unit)
	local guid = Clean(Safe(UnitGUID, unit))
	if not guid then return end
	local entry = inspected[guid]
	if entry and GetTime() - entry.time < INSPECT_KEEP then return entry end
	if not CanAsk(unit) or not InReach(unit) or GetTime() - lastInspect < INSPECT_DELAY then return entry end
	lastInspect = GetTime()
	pendingGUID, pendingUnit = guid, unit
	-- (those who never answered, long ago: let go, a crowded city would keep them all)
	for known, at in pairs(asked) do
		if lastInspect - at >= INSPECT_RETRY then asked[known], waiters[known] = nil, nil end
	end
	asked[guid] = GetTime()
	NotifyInspect(unit)
	return entry
end

-- Reads the inspection just received; items unknown yet are read again a
-- moment later, while the same player is hovered.
local function ReadInspection(guid, unit, tries)
	if Clean(Safe(UnitGUID, unit)) ~= guid then return end
	-- (read again later: another player inspected meanwhile, the game would give their talents)
	if tries > 0 and not LastIsOf(unit) then return end
	-- The old inspections leave (they would be asked again anyway).
	local now = GetTime()
	local count, oldest, oldestAt = 0, nil, math.huge
	for known, old in pairs(inspected) do
		if old.time and now - old.time >= INSPECT_KEEP then
			inspected[known] = nil
		else
			count = count + 1
			if known ~= guid and (old.time or 0) < oldestAt then oldest, oldestAt = known, old.time or 0 end
		end
	end
	if count >= INSPECT_MOST and oldest then inspected[oldest] = nil end
	local entry = inspected[guid] or {}
	inspected[guid] = entry
	entry.spec = SpecName(Safe(GetInspectSpecialization, unit))
	entry.talents = ReadTraits(unit) or (tries > 0 and entry.talents) or nil
	entry.gear = ns.Util.WornLinks(unit)
	local level, missing = ns.UnitItemLevel(unit, entry.gear)
	entry.itemLevel = level or entry.itemLevel
	-- (no talents read, or their items not known in time: trusted a minute only, then asked again)
	entry.time = entry.talents and (entry.itemLevel or not missing) and now or now - INSPECT_KEEP + INSPECT_KEEP_EMPTY
	-- (items not known yet, or talents not there yet: read again a moment later, the talents only right after the
	-- answer, before another inspection takes their place)
	if (missing and tries < 3) or (not entry.talents and tries < 2) then
		C_Timer.After(0.5, function() ReadInspection(guid, unit, tries + 1) end)
	end
end

local function GetSpec(unit)
	if Clean(Safe(UnitIsUnit, unit, "player")) then
		local index = Clean(Safe(GetSpecialization))
		if index then
			local _, name = Safe(GetSpecializationInfo, index)
			return Clean(name)
		end
		return
	end
	local entry = Inspection(unit)
	return entry and entry.spec
end

local ROLE_ICONS = { TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer", DAMAGER = "roleicon-tiny-dps" }

-- The role as the game's small icons (both for a feral druid), its name
-- when the game has no icon.
local function RoleIcons(role)
	if role == "FERAL" then return RoleIcons("TANK") .. RoleIcons("DAMAGER") end
	local atlas = ROLE_ICONS[role]
	if atlas and HasAtlas(atlas) then return ("|A:%s:14:14|a"):format(atlas) end
	return ns.Skin.Colorize(_G[role] or role, "soft") .. " "
end

-- The role the main branch gives, by class and branch order: the branch holding the most points decides
-- (none on a tie). A feral druid may tank or strike.
local function Role(talents, unit)
	if not talents then return end
	local best, most, tie = nil, -1, false
	for index, tree in ipairs(talents) do
		if tree.points > most then best, most, tie = index, tree.points, false
		elseif tree.points == most then tie = true end
	end
	if tie or not best then return end
	local branches = ClassBranches(unit)
	return branches and branches[best] and branches[best][2]
end

-- "[role] Fire 31 · Frost 5": the main branch first, the others with points
-- after it, a little greyed; none without points. Nothing without talents.
local function TalentLine(talents, unit)
	if not talents then return end
	local spent = {}
	for _, tree in ipairs(talents) do
		if tree.points > 0 then spent[#spent + 1] = tree end
	end
	if not spent[1] then return end
	table.sort(spent, function(a, b) return a.points > b.points end)
	local role = Role(talents, unit)
	local parts = {}
	for index, tree in ipairs(spent) do
		parts[#parts + 1] = ns.Skin.Colorize(("%s %d"):format(tree.name, tree.points), index == 1 and "text" or "muted")
	end
	return ns.Skin.Colorize(L.TALENTS, "label") .. "  " .. (role and (RoleIcons(role) .. " ") or "") .. table.concat(parts, SEPARATOR)
end

-- Talents and item level of a player: you, read live; the others from their
-- inspection (asked for when ask is true, else only what is already known).
local function Known(unit, ask)
	if Clean(Safe(UnitIsUnit, unit, "player")) then
		local _, equipped = Safe(GetAverageItemLevel)
		return ReadTraits("player"), Clean(equipped) and math.floor(equipped + 0.5) or nil, true
	end
	local entry
	if ask then
		entry = Inspection(unit)
	else
		local guid = Clean(Safe(UnitGUID, unit))
		entry = guid and inspected[guid]
	end
	if entry then return entry.talents, entry.itemLevel end
end

local function ItemLevelText(itemLevel)
	return ns.Skin.Colorize(L.DETAILS_ITEM_LEVEL, "label") .. "  " .. ns.Skin.Colorize(tostring(itemLevel), "text")
end

-- What a player of your group or in sight wears, from the one inspection queue of the family (one asked at a
-- time, never in a fight, kept a while): { slot -> link } now when known, else asked and given to done(gear) when the
-- game answers (nothing when it cannot be asked: out of reach, in a fight).
local function Gear(unit, done)
	if Clean(Safe(UnitIsUnit, unit, "player")) then return ns.Util.WornLinks("player") end
	local guid = Clean(Safe(UnitGUID, unit))
	if not guid then return nil end
	local entry = inspected[guid]
	if entry and entry.gear and GetTime() - entry.time < INSPECT_KEEP then return entry.gear end
	Inspection(unit)
	-- (only a question really asked is waited for: a refused one would leave its caller told much later, or never)
	if done and asked[guid] then
		-- (the same function asked again while waiting: told once)
		local list = waiters[guid] or {}
		waiters[guid] = list
		local there = false
		for _, fn in ipairs(list) do if fn == done then there = true break end end
		if not there then list[#list + 1] = done end
	end
	return entry and entry.gear or nil
end

-- The question asked again for this unit (a module's retry), through the same queue: refused in a fight, out of
-- reach, or while another player's answer is awaited. (The game's own window may be open: the sheet keeps it out of
-- sight and asks through here.) True when asked.
local function Ask(unit)
	local guid = Clean(Safe(UnitGUID, unit))
	if not guid or not NotifyInspect or InCombatLockdown() then return false end
	if not Clean(Safe(CanInspect, unit)) or not InReach(unit) then return false end
	if pendingGUID and pendingGUID ~= guid and GetTime() - lastInspect < INSPECT_RETRY then return false end
	lastInspect = GetTime()
	pendingGUID, pendingUnit = guid, unit
	asked[guid] = lastInspect
	NotifyInspect(unit)
	return true
end

-- Whether the answer awaited is this player's (the game hiding whose answer it is): true once, the wait then over.
local function Take(guid)
	if not guid or pendingGUID ~= guid then return false end
	pendingGUID, pendingUnit = nil, nil
	asked[guid], waiters[guid] = nil, nil
	return true
end

-- INSPECT_READY: the answer for this unit, if it was the one asked.
local function OnReady(guid, unit)
	if not pendingGUID or not Clean(guid) or guid ~= pendingGUID then return false end
	-- (the unit asked for first: the event comes with no unit, the one passed may be another)
	local first = pendingUnit
	pendingGUID, pendingUnit = nil, nil
	asked[guid] = nil
	if first and Clean(Safe(UnitGUID, first)) == guid then unit = first end
	if not unit or Clean(Safe(UnitGUID, unit)) ~= guid then return false end
	ReadInspection(guid, unit, 0)
	local done = waiters[guid]
	waiters[guid] = nil
	for _, fn in ipairs(done or {}) do pcall(fn, inspected[guid] and inspected[guid].gear) end
	return true
end

ns.Inspect = {
	Spec = GetSpec, Known = Known, InReach = InReach, Own = function() return ReadTraits("player") end,
	TalentLine = TalentLine, ItemLevelText = ItemLevelText, OnReady = OnReady, Ask = Ask, Take = Take, LastIsOf = LastIsOf, cache = inspected, Gear = Gear,
}
