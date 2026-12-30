local _, ns = ...
local L = ns.L

-- Another player inspected, on Wanderer's sheet in place of the game's inspection window: the same page as your own
-- sheet (Sheet.lua builds both), their name in their class's colour, their guild, level, race and class, their item
-- level, honor rank and achievement points when the game tells them; their character large in the middle (the player
-- itself while in sight, else rebuilt from their race and pieces); their pieces around it, read only (under the mouse:
-- the game's tooltip, compared with yours; Shift+click: linked in the chat; nothing taken, worn or tried). Beside, the
-- pages your sheet has (Profile.lua): the characteristics of their pieces, their talents, their wealth, their
-- statistics, each beside yours. A blue line says how fresh the reading is; the sheet stays open when they walk away,
-- with what was read. Nothing is kept once it closes. The game asks for the inspection itself (its InspectUnit); the
-- game's window stays open out of sight (Skin.Swap) and a button brings it back for this time. Setting outfits.inspect.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean
local API = ns.API

local WIDTH, HEIGHT = 1120, 700 -- (at first; then as you leave it)
local MIN_WIDTH, MAX_WIDTH, MIN_HEIGHT, MAX_HEIGHT = 940, 1700, 640, 1000
local BAND = 30 -- the inspection's line, between the heading and the pieces
local TICK = 1 -- seconds between two words of freshness

local window, swap, ticker, drawSoon
local who -- the player read: { unit, guid, name, class, gear, talents, stats, state, points, readAt... }; nil once closed

local function On() return ns.On() and ns.Settings().inspect ~= false end

-- In sight: their unit still them; else found again by their GUID (target, mouse, group, nameplates), the unit kept.
local function Here()
	if not (who and who.guid) then return false end
	if who.unit and Clean(Safe(UnitGUID, who.unit)) == who.guid then return true end
	local unit = U.UnitOf(who.guid)
	if unit then who.unit = unit return true end
	return false
end

-- What the inspection did, kept in the saved data (WandererDB.outfitsInspectTrace): read outside the game when a sheet
-- stays empty.
local Log = U.TraceTo and U.TraceTo("outfitsInspectTrace")

local function InReach()
	if not Here() then return false end
	-- (the game forbids the question to addons in a fight)
	if InCombatLockdown() then return not who.away end
	who.away = Clean(Safe(API("CheckInteractDistance"), who.unit, 1)) == false
	return not who.away
end

-- Reading -----------------------------------------------------------------------------------------------------------

-- What anyone in sight shows: name, class, race, level, guild.
local function Basics(entry, unit)
	local name, realm = Safe(UnitName, unit)
	entry.name, entry.realm = Clean(name) or "?", Clean(realm)
	local className, class = Safe(UnitClass, unit)
	entry.className, entry.class = Clean(className), Clean(class)
	local race, _, raceID = Safe(UnitRace, unit)
	entry.race, entry.raceID = Clean(race), Clean(raceID)
	entry.sex = Clean(Safe(UnitSex, unit))
	entry.level = Clean(Safe(UnitLevel, unit))
	entry.guild = Clean((Safe(GetGuildInfo, unit)))
	entry.facts = ns.ProfileFacts(unit, entry.points)
end

-- Their specialization's name: the game's, else the branch holding the most points.
local function Spec(entry)
	local id = Here() and Clean(Safe(API("GetInspectSpecialization"), entry.unit))
	if type(id) == "number" and id > 0 then
		local _, name = Safe(API("GetSpecializationInfoByID"), id)
		if Clean(name) then return Clean(name) end
	end
	local best
	for _, branch in ipairs(entry.talents or {}) do
		if branch.points > 0 and (not best or branch.points > best.points) then best = branch end
	end
	return best and best.name or nil
end

-- What the game's inspection answered (complete: INSPECT_READY told), read while they are in sight.
local function Read(complete)
	if not Here() then return end
	Basics(who, who.unit)
	local gear = U.WornLinks(who.unit)
	-- (before the answer the game may know none of their pieces: what was read stays)
	if complete or next(gear) then who.gear = gear end
	if complete then
		who.talents = W.UnitTalents(who.unit) or who.talents
		-- (none yet: read again a few times, the page waiting meanwhile)
		who.talentsPending = not who.talents or nil
		-- (their whole tree, drawn on the Talents page; read now, while the game's answer is theirs)
		who.tree = W.UnitTalentTree(who.unit) or who.tree
		who.readAt = GetTime()
	end
	-- (before the answer, a part of their gear only: its average would be too low)
	if complete or who.readAt then who.itemLevel = (W.UnitItemLevel(who.unit, who.gear)) end
	who.spec = Spec(who)
end

-- What the game says of an inspected player's talents, as facts (WandererOutfitsDB.talentsTrace, when none could be
-- read: what to look at, never guessed twice).
local function TalentFacts(unit)
	local Kind = U.Word
	local facts = { unit = tostring(unit), here = Here(), time = GetTime() }
	local frame = rawget(_G, "InspectFrame")
	facts.gameShown = frame and frame:IsShown() or false
	facts.gameUnit = frame and tostring(frame.unit) or "none"
	facts.canInspect = Kind(Safe(API("CanInspect"), unit))
	facts.spec = Kind(Safe(API("GetInspectSpecialization"), unit))
	local consts = Constants and Constants.TraitConsts
	local configID = consts and consts.INSPECT_TRAIT_CONFIG_ID
	facts.configID = Kind(configID)
	local traits = C_Traits
	if not (traits and configID) then return facts end
	local ok, config = pcall(traits.GetConfigInfo, configID)
	facts.config = ok and Kind(config) or "error"
	local treeID = type(config) == "table" and type(config.treeIDs) == "table" and config.treeIDs[1]
	facts.trees = type(config) == "table" and type(config.treeIDs) == "table" and #config.treeIDs or -1
	facts.tree = Kind(treeID)
	if traits.GenerateInspectImportString then
		local okText, text = pcall(traits.GenerateInspectImportString, unit)
		facts.importString = not okText and "error" or (type(text) == "string" and #text) or Kind(text)
	end
	if type(treeID) ~= "number" then return facts end
	local okNodes, nodes = pcall(traits.GetTreeNodes, treeID)
	nodes = okNodes and type(nodes) == "table" and nodes or {}
	facts.nodes, facts.visible, facts.ranks, facts.samples = #nodes, 0, 0, {}
	for _, nodeID in ipairs(nodes) do
		local okNode, node = pcall(traits.GetNodeInfo, configID, nodeID)
		if okNode and type(node) == "table" then
			if node.isVisible ~= false then facts.visible = facts.visible + 1 end
			local ranks = Clean(node.ranksPurchased) or Clean(node.currentRank)
			if type(ranks) == "number" then facts.ranks = facts.ranks + ranks end
			if #facts.samples < 4 and node.isVisible ~= false then
				facts.samples[#facts.samples + 1] = ("%s posX=%s purchased=%s current=%s max=%s"):format(tostring(nodeID),
					Kind(node.posX), Kind(node.ranksPurchased), Kind(node.currentRank), Kind(node.maxRanks))
			end
		end
	end
	return facts
end
local function Trace(entry)
	if type(WandererOutfitsDB) ~= "table" then return end
	local list = type(WandererOutfitsDB.talentsTrace) == "table" and WandererOutfitsDB.talentsTrace or {}
	table.insert(list, 1, entry)
	while #list > 5 do table.remove(list) end
	WandererOutfitsDB.talentsTrace = list
end

-- Their talents may come a moment after the game's answer: read again a few times while they are in sight; none at
-- all: the facts kept (WandererOutfitsDB.talentsTrace).
local TALENT_TRIES = { 0.5, 1, 2, 4 }
local function ReadTalentsLater(mine, try, first)
	try = try or 1
	first = first or TalentFacts(mine.unit)
	C_Timer.After(TALENT_TRIES[try], function()
		if who ~= mine or mine.talents or not Here() then
			if who == mine then mine.talentsPending = nil if drawSoon then drawSoon() end end
			return
		end
		mine.talents = W.UnitTalents(mine.unit)
		if mine.talents then
			mine.tree, mine.talentsPending = W.UnitTalentTree(mine.unit), nil
			if drawSoon then drawSoon() end
		elseif TALENT_TRIES[try + 1] then
			ReadTalentsLater(mine, try + 1, first)
		else
			Trace({ when = date and date("%Y-%m-%d %H:%M:%S") or "", class = mine.class, level = mine.level,
				atReady = first, atEnd = TalentFacts(mine.unit) })
			-- (none after all: the page says so now)
			mine.talentsPending = nil
			if drawSoon then drawSoon() end
		end
	end)
end

-- Their statistics, through the game's comparison (Wanderer's one question at a time): asked once per sheet, again after
-- a fight or when they come back in reach.
local function Ask()
	if not who or who.stats or who.asking then return end
	if not Here() then
		who.state = "far"
		return
	end
	local mine = who
	mine.asking, mine.state = true, "waiting"
	W.CompareStats(mine.unit, ns.PROFILE_IDS, function(values, why, points)
		mine.asking = nil
		if values then
			mine.stats, mine.points, mine.state = values, points, "ready"
			mine.facts = ns.ProfileFacts(mine.unit, points)
		else
			mine.state = why == "busy" and "waiting" or why
			-- (another question first: this one a moment later)
			if why == "busy" then C_Timer.After(3, function() if who == mine and window and window:IsShown() then Ask() end end) end
		end
		if who == mine and drawSoon then drawSoon() end
	end)
end

-- Drawing -----------------------------------------------------------------------------------------------------------

local function Since(seconds)
	seconds = math.max(0, math.floor(seconds))
	if seconds < 60 then return L.INSPECT_SECONDS:format(seconds) end
	return U.Ago(seconds)
end

local function DrawBand()
	if not (window and who) then return end
	local words
	if not who.readAt then words = (who.noAnswer and L.INSPECT_BAND_NONE or L.INSPECT_BAND_WAIT):format(who.name)
	elseif InReach() then words = L.INSPECT_BAND_NEAR:format(who.name, Since(GetTime() - who.readAt))
	else words = L.INSPECT_BAND_FAR:format(who.name, Since(GetTime() - who.readAt)) end
	window.band.text:SetText(words)
	-- (the game's own window to come back to, during its visit only)
	window.game:SetShown(swap ~= nil and swap.visiting and true or false)
end

-- Their character: the player itself while in sight, else rebuilt from their race and pieces.
local function DrawModel()
	local model = window.model
	if Here() and Clean(Safe(UnitIsVisible, who.unit)) then
		if model.shownGuid ~= who.guid or model.dressed then
			model:ShowUnit(who.unit)
			model.shownGuid, model.dressed = who.guid, false
		end
	elseif not model.dressed and who.raceID then
		local items = {}
		for _, link in pairs(who.gear or {}) do items[#items + 1] = link end
		model:ShowDressed(who.raceID, who.sex or 2, items)
		model.shownGuid, model.dressed = who.guid, true
	end
end

local function DrawHeading()
	window.title:SetText(U.ClassName(who.name, who.class))
	window.kicker:SetText(U.Upper(who.guild or "Wanderer"))
	local parts = {}
	if who.level then parts[#parts + 1] = L.LEVEL_SOME:format(who.level > 0 and tostring(who.level) or "??") end
	if who.race then parts[#parts + 1] = who.race end
	if who.className then
		local class = who.className
		if who.spec then class = ("%s (%s)"):format(class, who.spec) end
		parts[#parts + 1] = class
	end
	window.who:SetText(table.concat(parts, U.SEPARATOR))
	window.itemLevel:SetShown(who.itemLevel ~= nil)
	if who.itemLevel then window.itemLevel.number:SetText(tostring(who.itemLevel)) end
	ns.SheetFacts(window, who.facts or {})
end

local function Draw()
	if not (window and window:IsShown() and who) then return end
	-- (their pieces known later than the game's answer, or changed: read again, once for a burst of events)
	if who.stale then
		who.stale = nil
		Read(false)
	end
	DrawHeading()
	DrawBand()
	for _, row in ipairs(window.slotRows) do ns.SheetFillPiece(row, who.gear and who.gear[row.slot], Here() and who.unit or "none") end
	DrawModel()
	ns.ProfileDraw(window)
end

-- The page chosen (kept for this character, apart from your own sheet's).
local function ShowPage(key)
	if not window.sidePages[key] then key = "stats" end
	ns.DB().inspectPage = key
	for name, page in pairs(window.sidePages) do page:SetShown(name == key) end
	window.tabs:Select(key)
	if window.Adapt then window.Adapt() end
	ns.ProfileDraw(window)
end
ns.InspectPage = function(key) if window then ShowPage(key) end end -- (tests)

-- The window ----------------------------------------------------------------------------------------------------------

local EVENTS = { "INSPECT_READY", "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "UNIT_MODEL_CHANGED",
	"UNIT_INVENTORY_CHANGED" }

local function OnEvent(_, event, arg)
	if not who then return end
	if event == "INSPECT_READY" then
		local guid = Clean(arg)
		Log("ready %s (ours %s, read %s)", tostring(guid or (arg ~= nil and "secret" or "nil")), tostring(who.guid), tostring(who.readAt ~= nil))
		-- (the game hiding whose answer it is: ours when we asked and they are in sight)
		-- (the game hiding whose answer it is: ours only while our own question waits in Wanderer's queue)
		if guid ~= who.guid and not (guid == nil and Here() and W.InspectTake(who.guid)) then return end
		Read(true)
		if not who.talents then ReadTalentsLater(who) end
		Ask()
	elseif event == "PLAYER_REGEN_ENABLED" then
		if who.state == "fight" then Ask() end
	elseif event == "UNIT_MODEL_CHANGED" or event == "UNIT_INVENTORY_CHANGED" then
		if Clean(Safe(UnitGUID, arg)) ~= who.guid then return end
		who.stale = who.readAt ~= nil
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		who.stale = who.readAt ~= nil
	end
	drawSoon()
end

-- Each second: how fresh the reading is; their statistics asked again once they are back in reach, or the fight over.
local ASK_AGAIN, ASK_MOST = 3, 3 -- seconds without the game's answer before asking again; how many times
local GIVE_UP_MORE = 4 -- seconds after the last retry before the pages stop waiting
local function Tick()
	if not (window and window:IsShown() and who) then return end
	-- (no answer from the game yet, they in reach: asked again, a few times)
	if not who.readAt and GetTime() - (who.askedAt or who.openedAt or GetTime()) >= ASK_AGAIN and (who.asks or 0) < ASK_MOST
		and Here() and W.InspectAsk(who.unit) then
		who.asks, who.askedAt = (who.asks or 0) + 1, GetTime()
		Log("asked again (%d) %s as %s", who.asks, tostring(who.guid), tostring(who.unit))
	end
	-- (no answer after the last retry and a few seconds more: the pages stop waiting and say there is none)
	if not who.readAt and not who.noAnswer and GetTime() - (who.openedAt or GetTime()) >= ASK_AGAIN * (ASK_MOST + 1) + GIVE_UP_MORE then
		who.noAnswer = true
		Log("no answer for %s", tostring(who.guid))
		if drawSoon then drawSoon() end
	end
	if (who.state == "far" or who.state == "gone") and InReach() and not InCombatLockdown() then Ask() end
	if not Here() and not window.model.dressed then DrawModel() end
	DrawBand()
end

local function Build(frame)
	window = frame
	window.inspect, window.sidePages = true, {}
	window.topMore = BAND
	ns.SheetBuildStage(window, { readOnly = true, onGame = function() if swap then swap:UseGame(false) end end,
		gameDesc = L.INSPECT_GAME_DESC, modelTip = L.INSPECT_MODEL_TIP })
	-- The line of the inspection, between the heading's rule and the pieces, in the blue of what is read.
	local band = CreateFrame("Frame", nil, window)
	band:SetPoint("TOPLEFT", window, "TOPLEFT", window.margin, -(window.margin + window.top - BAND + 2))
	band:SetPoint("TOPRIGHT", window, "TOPRIGHT", -window.margin, -(window.margin + window.top - BAND + 2))
	band:SetHeight(BAND - 8)
	band.ground = band:CreateTexture(nil, "BACKGROUND")
	band.ground:SetAllPoints()
	local blue = Skin.COLORS.blue
	band.ground:SetColorTexture(blue[1], blue[2], blue[3], 0.1)
	band.text = Skin.Text(band, "GameTooltipTextSmall", "blue")
	band.text:SetPoint("LEFT", band, "LEFT", 8, 0)
	band.text:SetPoint("RIGHT", band, "RIGHT", -8, 0)
	band.text:SetJustifyH("LEFT")
	band.text:SetWordWrap(false)
	window.band = band
	window.tabs = Skin.Tabs(window, ns.ProfileTabs(), ShowPage)
	window.tabs:SetPoint("BOTTOMLEFT", window.tabRule, "TOPLEFT", 0, 0)
	ns.ProfilePages(window)
end

-- The sheet laid out as yours, then the inspection band kept over the equipment only: it stops before the pages'
-- column, never over their tabs.
local function Place(self, width, height)
	ns.PlaceSheet(self, width, height)
	local band, side = self.band, self.side
	if not (band and side) then return end
	band:ClearAllPoints()
	band:SetPoint("TOPLEFT", self, "TOPLEFT", self.margin, -(self.margin + self.top - BAND + 2))
	band:SetPoint("TOPRIGHT", self, "TOPRIGHT", -(self.margin + (side:GetWidth() or 0) + 20), -(self.margin + self.top - BAND + 2))
end

-- The game's window, open out of sight, closed with ours; out of a fight only: the game's panels are its own then.
local function CloseGame()
	local game = rawget(_G, "InspectFrame")
	if window:IsShown() or not (swap and swap:Wanderer() and game and game:IsShown()) then return end
	if InCombatLockdown() then return U.AfterFight("outfitsInspectClose", CloseGame) end
	Safe(API("HideUIPanel"), game)
end

local function Create()
	if window then return window end
	local first = HEIGHT + ns.SheetMore()
	Skin.Window({ name = "WandererOutfitsInspect", title = "", titleFont = "GameFontNormalHuge", settings = "module:outfits",
		point = { "CENTER", UIParent, "CENTER", 0, 30 }, save = "outfitsInspectPos", key = "outfitsInspect",
		width = WIDTH, height = first, minWidth = MIN_WIDTH, minHeight = MIN_HEIGHT + first - HEIGHT, maxWidth = MAX_WIDTH,
		maxHeight = math.max(first, math.min(MAX_HEIGHT, (UIParent:GetHeight() or MAX_HEIGHT) - 48)),
		Build = Build, Layout = Place })
	drawSoon = U.Debounce(0.1, Draw)
	window.events = CreateFrame("Frame", nil, window)
	window.events:SetScript("OnEvent", OnEvent)
	window:HookScript("OnShow", function(self)
		for _, event in ipairs(EVENTS) do pcall(self.events.RegisterEvent, self.events, event) end
		if not ticker then ticker = C_Timer.NewTicker(TICK, Tick) end
		ShowPage(ns.DB().inspectPage or "stats")
		Draw()
	end)
	window:HookScript("OnHide", function(self)
		self.events:UnregisterAllEvents()
		if ticker then ticker:Cancel() ticker = nil end
		-- Nothing kept once closed.
		who, self.other = nil, nil
		self.model.shownGuid, self.model.dressed = nil, nil
		if not self.keepGame then CloseGame() end
	end)
	return window
end
ns.InspectSheet = function() return window end -- (tests)

-- The sheet opened on a player (the game's inspection of them asked by the game itself).
local function Open(unit)
	local guid = unit and Clean(Safe(UnitGUID, unit))
	if not guid then return end
	if not window then Create() end
	if not who or who.guid ~= guid then
		who = { unit = unit, guid = guid, state = "waiting", openedAt = GetTime(), askedAt = GetTime() }
		Log("open %s as %s", tostring(guid), tostring(unit))
	else
		who.unit = unit
	end
	window.other = who
	Read(false)
	-- (the same player again, already read: their statistics asked if they were not)
	if who.readAt then Ask() end
	if window:IsShown() then return Draw() end
	-- (the game's window plays its own sound as it opens)
	window.quiet = true
	window:Show()
	window.quiet = nil
end
ns.OpenInspect = Open -- (tests)

-- (Init only, once Wanderer's check has passed)
function ns.InitInspect()
	ns.DB().inspectTrace = nil -- (an older version's, kept in WandererDB now)
	swap = Skin.Swap({
		frame = function() return rawget(_G, "InspectFrame") end,
		wanted = On,
		link = L.SHEET_LINK, linkTip = L.INSPECT_LINK_DESC, linkWanted = On,
		-- (the game's window kept open: ours closed without closing it)
		onGame = function()
			if window and window:IsShown() then
				window.quiet, window.keepGame = true, true
				window:Hide()
				window.quiet, window.keepGame = nil, nil
			end
		end,
		onWanderer = function()
			local frame = rawget(_G, "InspectFrame")
			if On() and frame and frame.unit then Open(frame.unit) end
		end,
	})
	local function Hook()
		local frame = rawget(_G, "InspectFrame")
		if not frame or frame.wandererInspect then return end
		frame.wandererInspect = true
		swap:Hook()
		frame:HookScript("OnShow", function(self)
			swap:Start()
			if swap:Wanderer() then Open(self.unit) end
		end)
		frame:HookScript("OnHide", function()
			swap:End()
			if window and window:IsShown() then DrawBand() end
		end)
	end
	W.WhenLoaded("Blizzard_InspectUI", Hook)
	-- (a setting changed during a visit: the window wanted now is the one shown)
	ns.OnChanged(function()
		if not swap.visiting then return end
		if On() then swap:Place() else swap:GameOnce() end
	end)
end
