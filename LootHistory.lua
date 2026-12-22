local _, ns = ...
local L = ns.L

-- The loot history (2026-12-18), beside the loot and roll windows: every item rolled for in your dungeons and raids, as
-- the game's own loot history tells it (C_LootHistory: who chose need, greed, transmog or pass, their roll, who won),
-- kept for this character beyond the game's session. A drop chosen on the left: on the right each one who rolled, their
-- choice and roll, and the piece they wear where that item goes, with its level beside the item's: who it would help
-- most. Their piece: yours as you wear it; a member of your guild who shares their gear (Wanderer Guilds); else, while
-- they are in your group and in reach, the game's own inspection, asked one at a time and never in a fight.
-- Opened from the roll window (History), /wanderer loot, or its key.

local U = ns.Util
local Skin = ns.Skin
local Safe, Clean = U.Safe, U.Clean

local KEEP = 60 -- encounters kept
local LIST_SHARE = 0.45
local INSPECT_EVERY = 1.5 -- seconds between two inspections asked

local Rolls = {}
ns.LootHistory = Rolls

local window, area, dropList, rollList, head
local selected -- "encounterKey|dropKey"
local dropEntries, rollEntries = {}, {}

-- The game's choices, as words and roles (Enum.EncounterLootDropRollState).
local CHOICES = { [0] = { "LH_ROLL_NEED", "good" }, [1] = { "LH_ROLL_NEED_OFF", "good" }, [2] = { "LH_ROLL_TRANSMOG", "blue" }, [3] = { "LH_ROLL_GREED", "gold" },
	[4] = { "LH_ROLL_WAITING", "muted" }, [5] = { "LH_ROLL_PASS", "muted" } }

-- Where an item is worn: the slots it may take (rings, trinkets and one-handed weapons two).
local SLOTS = { INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 }, INVTYPE_CHEST = { 5 },
	INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
	INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
	INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
	INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 } }
function Rolls.SlotsOf(link) return SLOTS[U.ItemEquipKind(link) or ""] end

-- The history kept ------------------------------------------------------------------------------------------------------

local function Kept()
	local root = ns.root or {}
	root.lootHistory = type(root.lootHistory) == "table" and root.lootHistory or {}
	local key = ns.CharacterKey()
	root.lootHistory[key] = type(root.lootHistory[key]) == "table" and root.lootHistory[key] or {}
	return root.lootHistory[key]
end
Rolls.Kept = Kept

-- What the game's history says now, merged into the kept one (an encounter by its id and start; a drop by its key).
function Rolls.Read()
	local history = rawget(_G, "C_LootHistory")
	if not (history and history.GetAllEncounterInfos and history.GetSortedDropsForEncounter) then return end
	local kept = Kept()
	for _, info in ipairs(Safe(history.GetAllEncounterInfos) or {}) do
		local id, start = Clean(info.encounterID), Clean(info.startTime)
		if id then
			local key = id .. ":" .. tostring(start or 0)
			local encounter
			for _, known in ipairs(kept) do if known.key == key then encounter = known break end end
			if not encounter then
				encounter = { key = key, name = Clean(info.encounterName) or "?", t = time and time() or 0, drops = {} }
				table.insert(kept, 1, encounter)
			end
			for _, drop in ipairs(Safe(history.GetSortedDropsForEncounter, id) or {}) do
				local link, dropKey = Clean(drop.itemHyperlink), tostring(Clean(drop.lootListKey) or "")
				if link then
					local rolls = {}
					for _, roll in ipairs(type(drop.rollInfos) == "table" and drop.rollInfos or {}) do
						local name = Clean(roll.playerName)
						if name then
							rolls[#rolls + 1] = { name = name, class = Clean(roll.playerClass), state = tonumber(Clean(roll.state)), roll = tonumber(Clean(roll.roll)),
								win = Clean(roll.isWinner) and true or false, guid = Clean(roll.playerGUID) }
						end
					end
					local winner = type(drop.winner) == "table" and Clean(drop.winner.playerName) or nil
					encounter.drops[dropKey] = { key = dropKey, link = link, winner = winner, passed = Clean(drop.allPassed) and true or false, rolls = rolls }
				end
			end
		end
	end
	while #kept > KEEP do table.remove(kept) end
end

-- Their piece -----------------------------------------------------------------------------------------------------------

local seen = {} -- guid or name -> { slot -> link }, from the game's inspection this session

-- The unit of a player of your group, or nil.
local function UnitOf(name)
	local count = tonumber(Clean(Safe(GetNumGroupMembers))) or 0
	local raid = Clean(Safe(IsInRaid))
	for index = 1, raid and count or 4 do
		local unit = (raid and "raid" or "party") .. index
		local unitName, realm = Safe(UnitName, unit)
		unitName, realm = Clean(unitName), Clean(realm)
		if unitName and (unitName == name or (realm and unitName .. "-" .. realm == name) or name:match("^([^%-]+)") == unitName) then return unit end
	end
	return nil
end

-- The piece a player wears there (a link), and where it came from ("you", "guild", "seen"), or nil.
function Rolls.Worn(name, slot)
	local me = Clean(Safe(UnitName, "player"))
	if name == me or name:match("^([^%-]+)") == me then return Clean(Safe(GetInventoryItemLink, "player", slot)), "you" end
	local guild = rawget(_G, "WandererGuilds")
	local shared = type(guild) == "table" and type(guild.GearOf) == "function" and Safe(guild.GearOf, name, slot)
	if shared then return shared, "guild" end
	local known = seen[name]
	if known and known[slot] then return known[slot], "seen" end
	return nil
end

-- The players of a drop not known yet, inspected one at a time (in reach, out of a fight).
local waiting, inspecting = {}, nil
local function InspectNext()
	if inspecting or InCombatLockdown() then return end
	local name = table.remove(waiting, 1)
	if not name then return end
	local unit = UnitOf(name)
	if not (unit and Clean(Safe(CanInspect, unit)) and ns.Inspect and ns.Inspect.Gear) then return InspectNext() end
	inspecting = { name = name, unit = unit }
	-- (through the one inspection queue of Wanderer: never two asks over each other)
	local now = ns.Inspect.Gear(unit, function(gear)
		if not (inspecting and inspecting.name == name) then return end
		seen[name] = gear
		inspecting = nil
		if Rolls.Refresh then Rolls.Refresh() end
		C_Timer.After(INSPECT_EVERY, InspectNext)
	end)
	if now then
		seen[name], inspecting = now, nil
		return C_Timer.After(INSPECT_EVERY, InspectNext)
	end
	C_Timer.After(INSPECT_EVERY * 3, function() if inspecting and inspecting.name == name then inspecting = nil InspectNext() end end)
end
local function AskPieces(drop)
	for _, roll in ipairs(drop.rolls) do
		if not seen[roll.name] and not Rolls.Worn(roll.name, 1) and UnitOf(roll.name) then
			local queued = false
			for _, name in ipairs(waiting) do if name == roll.name then queued = true end end
			if not queued then waiting[#waiting + 1] = roll.name end
		end
	end
	InspectNext()
end

-- Drawing ------------------------------------------------------------------------------------------------------------------

local function ClassRGB(class)
	local r, g, b = U.ClassColor(class)
	return r and { r, g, b } or Skin.COLORS.text
end

local function Choice(state)
	local choice = CHOICES[state or 4] or CHOICES[4]
	return Skin.Colorize(L[choice[1]], choice[2])
end

local function Selected()
	if not selected then return nil end
	local encounterKey, dropKey = selected:match("^(.-)|(.*)$")
	for _, encounter in ipairs(Kept()) do
		if encounter.key == encounterKey then return encounter.drops[dropKey], encounter end
	end
	return nil
end

local function DrawDrops()
	wipe(dropEntries)
	for _, encounter in ipairs(Kept()) do
		local drops = {}
		for _, drop in pairs(encounter.drops) do drops[#drops + 1] = drop end
		if drops[1] then
			dropEntries[#dropEntries + 1] = { header = L.LH_ROLLS_ENCOUNTER:format(encounter.name, U.AgoWords(math.max(60, (time and time() or 0) - (encounter.t or 0)))) }
			table.sort(drops, function(a, b) return a.key < b.key end)
			for _, drop in ipairs(drops) do dropEntries[#dropEntries + 1] = { drop = drop, encounter = encounter } end
		end
	end
	local offset = dropList:Clamp(#dropEntries)
	for index, row in ipairs(dropList.rows) do
		local entry = dropEntries[offset + index]
		if entry and entry.header then
			row:Fill({ header = entry.header })
		elseif entry then
			local drop = entry.drop
			local id = U.ItemID(drop.link)
			local winner
			for _, roll in ipairs(drop.rolls) do if roll.win then winner = roll end end
			row:Fill({ name = U.LinkName(drop.link) or "?", icon = id and U.ItemIcon(id), quality = id and U.ItemQuality(id), link = drop.link,
				key = entry.encounter.key .. "|" .. drop.key }, selected == entry.encounter.key .. "|" .. drop.key,
				{ winner = winner and Skin.Colorize((winner.name:match("^([^%-]+)") or winner.name), "soft") or Skin.Colorize(drop.passed and L.LH_ROLL_ALL_PASSED or "", "muted") })
		else
			row:Fill(nil)
		end
	end
	dropList.empty:SetText(L.LH_ROLLS_EMPTY)
	dropList.empty:SetShown(dropEntries[1] == nil)
end

local function DrawRolls()
	local drop = Selected()
	wipe(rollEntries)
	head.icon:SetShown(drop ~= nil)
	if not drop then
		head.name:SetText(Skin.Colorize(L.LH_ROLLS_CHOOSE, "muted"))
		head.sub:SetText("")
		rollList:Clamp(0)
		for _, row in ipairs(rollList.rows) do row:Fill(nil) end
		return
	end
	local id = U.ItemID(drop.link)
	head.icon:Set(id and U.ItemIcon(id), id and U.ItemQuality(id))
	head.name:SetText(drop.link)
	local level = U.ItemLevel(drop.link)
	local slots = Rolls.SlotsOf(drop.link)
	head.sub:SetText(level and L.LH_ROLLS_ITEM_LEVEL:format(level) or "")
	for _, roll in ipairs(drop.rolls) do rollEntries[#rollEntries + 1] = roll end
	-- (need first, then greed, transmog, pass; the highest roll first in each)
	local order = { [0] = 1, [1] = 2, [3] = 3, [2] = 4, [4] = 5, [5] = 6 }
	table.sort(rollEntries, function(a, b)
		local x, y = order[a.state or 4] or 9, order[b.state or 4] or 9
		if x ~= y then return x < y end
		return (a.roll or 0) > (b.roll or 0)
	end)
	local offset = rollList:Clamp(#rollEntries)
	for index, row in ipairs(rollList.rows) do
		local roll = rollEntries[offset + index]
		if roll then
			-- Their piece there: the lower of two when it takes either (the one it would replace).
			local worn, from, wornLevel
			for _, slot in ipairs(slots or {}) do
				local link, source = Rolls.Worn(roll.name, slot)
				local itemLevel = link and U.ItemLevel(link) or nil
				if link and (not wornLevel or (itemLevel or 0) < wornLevel) then worn, from, wornLevel = link, source, itemLevel or 0 end
			end
			local compare = ""
			if worn and level and wornLevel then
				local diff = level - wornLevel
				compare = Skin.Colorize((diff > 0 and "+" or "") .. diff, diff > 0 and "good" or diff < 0 and "bad" or "muted")
			elseif slots and not worn then
				compare = Skin.Colorize(L.LH_ROLLS_UNKNOWN_PIECE, "muted")
			end
			local wornId = worn and U.ItemID(worn)
			row:Fill({ name = (roll.name:match("^([^%-]+)") or roll.name) .. (roll.win and ("  " .. Skin.Colorize(L.LH_ROLL_WON, "gold")) or ""),
				color = ClassRGB(roll.class), icon = wornId and U.ItemIcon(wornId) or nil, quality = wornId and U.ItemQuality(wornId) or nil,
				link = worn, tip = not worn and L.LH_ROLLS_UNKNOWN_TIP or nil }, false,
				{ choice = Choice(roll.state), roll = roll.roll and Skin.Colorize(tostring(roll.roll), "soft") or "", compare = compare },
				from == "guild" and L.LH_ROLLS_FROM_GUILD or nil, "grey")
		else
			row:Fill(nil)
		end
	end
	AskPieces(drop)
end

function Rolls.Draw()
	if not area then return end
	Rolls.Read()
	DrawDrops()
	DrawRolls()
end

function Rolls.Refresh()
	if area and area:IsVisible() then Rolls.Draw() end
end

local function Build(made, width, height)
	window = made
	area = CreateFrame("Frame", nil, window)
	area:SetPoint("TOPLEFT", window, "TOPLEFT", window.margin, -(window.bodyTop or 60))
	dropList = Skin.Table(area, {
		width = math.floor(width * LIST_SHARE), rows = 10, most = 40, nameTitle = L.LH_COL_ITEM,
		columns = { { key = "winner", title = L.LH_COL_WINNER, width = 100, justify = "LEFT", drop = 1 } },
		onClick = function(entry)
			if U.ItemClick(entry.link) then return end
			selected = entry.key
			Rolls.Draw()
		end,
		onDraw = DrawDrops,
	})
	dropList:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
	head = CreateFrame("Frame", nil, area)
	head:SetHeight(44)
	head.icon = Skin.Icon(head, 36)
	head.icon:SetPoint("LEFT", head, "LEFT", 0, 0)
	head.name = Skin.Text(head, "GameTooltipText", "text")
	head.name:SetJustifyH("LEFT")
	head.name:SetPoint("TOPLEFT", head.icon, "TOPRIGHT", 8, -2)
	head.name:SetPoint("RIGHT", head, "RIGHT", 0, 0)
	head.sub = Skin.Text(head, "GameTooltipTextSmall", "muted")
	head.sub:SetJustifyH("LEFT")
	head.sub:SetPoint("TOPLEFT", head.name, "BOTTOMLEFT", 0, -4)
	rollList = Skin.Table(area, {
		width = width - math.floor(width * LIST_SHARE) - 16, rows = 10, most = 40, nameTitle = L.LH_COL_WHO, nameMost = 150,
		columns = { { key = "choice", title = L.LH_COL_CHOICE, width = 90, justify = "LEFT", grow = 1 }, { key = "roll", title = L.LH_COL_ROLL, width = 40, drop = 2 },
			{ key = "compare", title = L.LH_COL_COMPARE, width = 70, drop = 1 } },
		onClick = function(entry) if entry.link then U.ItemClick(entry.link) end end,
		onDraw = DrawRolls,
	})
	area:SetSize(width, height)
end

-- Heard from the start (the window never opened, the history is kept all the same).
function Rolls.Init()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_UPDATE_ENCOUNTER", "PLAYER_REGEN_ENABLED" }) do
		pcall(events.RegisterEvent, events, event)
	end
	local readSoon = U.Debounce(0.5, function()
		Rolls.Read()
		Rolls.Refresh()
	end)
	events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_REGEN_ENABLED" then return InspectNext() end
		readSoon()
	end)
end

local function Layout(self, width, height)
	if not area then return end
	width, height = width - 2 * self.margin, height - (self.bodyTop or 60) - self.margin
	area:SetSize(width, height)
	local listWidth = math.floor(width * LIST_SHARE)
	dropList:Resize(listWidth, height)
	head:ClearAllPoints()
	head:SetPoint("TOPLEFT", area, "TOPLEFT", listWidth + 16, 0)
	head:SetPoint("RIGHT", area, "RIGHT", 0, 0)
	rollList:ClearAllPoints()
	rollList:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -8)
	rollList:Resize(width - listWidth - 16, height - 52)
end

local function Create()
	Skin.Window({ name = "WandererLootHistory", kicker = L.LOOT_HISTORY_KICKER, title = L.LOOT_HISTORY_TITLE, settings = "practical",
		point = { "CENTER", UIParent, "CENTER", 0, 40 }, save = "lootHistoryPos", key = "lootHistory",
		width = 900, height = 600, minWidth = 700, minHeight = 420, maxWidth = 1500, maxHeight = 1100,
		Build = function(self) Build(self, 860, 520) end,
		Layout = Layout,
		Refresh = function() Rolls.Draw() end,
	})
end

function Rolls.Toggle()
	if not window then Create() end
	window:Toggle()
end
function Rolls.Open()
	if not window then Create() end
	window:Open()
end
function Rolls.Window() return window end -- (tests)

-- (tests)
function Rolls.Select(key) selected = key Rolls.Draw() end
function Rolls.Area() return area end

Rolls.Init()
