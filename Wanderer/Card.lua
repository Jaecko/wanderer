local _, ns = ...
local L = ns.L
local U = ns.Util

-- Wanderer's card, opened from the minimap crest or the bar's first word (in the place of a plain menu): who
-- you are in Wanderer (the profile, the names, what you changed) and its switch; "what are you in the mood for?",
-- a tile for every window a player can open, grouped by wish under a picture of the world, with what waits there
-- (when its module says) and one sentence about it under the mouse; then the quiet tools (placing, photos, other
-- addons, recent notices, welcome, news, reload). Keys 1 to 9 open the first tiles, Escape closes it, as does a
-- click elsewhere or a second click on the crest. Plain frames only: nothing protected, any time (the reload's
-- secure button belongs to the screen).

local WIDTH = 316
local MARGIN = 12
local TILE_W, TILE_MOST, TILE_H, TILE_GAP, COLUMNS = 190, 240, 38, 4, 3 -- (a group a column, as wide as the longest name)
local GROUP_GAP, BANNER_H, ICON_SIZE = 10, 34, 26
local CREST = 36
ns.ICON = "Interface\\Icons\\INV_Misc_Spyglass_03" -- Wanderer's own, and a module's without one
local HOVER_LINES = 2

-- The groups in order, and their tiles' keys (a tile not listed here goes to the last one); art: Skin.PlaceArt's place.
local GROUPS = {
	{ word = "CARD_GROUP_ADVENTURE", art = { map = 36 }, "adventures", "find", "module:bestiary", "module:maps", "atlas" },
	{ word = "CARD_GROUP_GEAR", art = { map = 229 }, "module:outfits:next", "module:outfits", "module:training", "talents", "pets", "weights" },
	{ word = "CARD_GROUP_GOLD", art = { map = 43 }, "gold", "module:auction", "bags" },
	{ word = "CARD_GROUP_TRADES", art = { map = 349 }, "module:professions", "fish", "rare" },
	{ word = "CARD_GROUP_OTHERS", art = { map = 429 }, "module:guild", "module:chat", "loot" },
	{ word = "CARD_GROUP_MINE", art = { map = 289 }, "characters", "todo", "settings", "errors" },
}

local card
local tiles, banners, rows, recentRows = {}, {}, {}, {}
local recentOpen = false
local Fill -- (the card drawn again)

-- Its colors, read once it is made (Kit.lua's).
local C

-- The reminders' first lines left to do (their hover).
local function TodoLines()
	local lines = ns.TodoLines()
	if not lines[1] then lines[1] = { text = L.TODO_EMPTY_SHORT, role = "muted" } end
	return lines
end

local function Shown(name)
	return function() return _G[name] and _G[name]:IsShown() end
end

local function About(text)
	return function() return { { text = text } } end
end

-- A module's tile: its launcher's word on what waits there, under its name when it says one.
local function FromLauncher(entry, launcher)
	entry.count, entry.waits = ns.LauncherCount(launcher), U.Safe(launcher.attention) == true
	if launcher.summary then
		entry.summary = function() return ns.LauncherSummary(launcher) end
		entry.state = ns.LauncherSummary(launcher)[1]
	end
	return entry
end

-- Every tile, as things stand, by key: { label, icon, count, state (a line { text, role }), summary() (lines),
-- open, isOpen() }. A module's other windows are reached through its public functions, only while it is on.
local function Tiles()
	local list, order = {}, {}
	local function Add(key, entry)
		entry.key = key
		list[key], order[#order + 1] = entry, key
	end
	local on, launchers = {}, {}
	for _, module in ipairs(ns.LOADED or {}) do
		local settings = ns.db[module.key]
		on[module.key] = not (type(settings) == "table" and settings.enabled == false) and module or nil
		launchers[module.key] = ns.LauncherOf(module)
	end
	local function Icon(key, default)
		return on[key] and U.ModuleIcon(on[key].addon) or default or ns.ICON
	end
	local pending = ns.TodoPending()
	Add("todo", { label = L.TODO_TITLE, icon = "Interface\\Icons\\INV_Misc_Note_01", count = pending, summary = TodoLines,
		state = TodoLines()[1], open = function() ns.ToggleTodo() end, isOpen = Shown("WandererTodo") })
	if ns.db.tooltips.upgrade then
		Add("weights", { label = L.WEIGHTS_BUTTON, icon = "Interface\\Icons\\INV_Sword_04", summary = About(L.WEIGHTS_OPEN_DESC),
			open = function() ns.ToggleWeights() end, isOpen = Shown("WandererWeights") })
	end
	if #ns.Characters() > 1 then
		Add("characters", { label = L.YOUR_CHARACTERS, icon = "Interface\\Icons\\INV_Misc_GroupNeedMore", summary = About(L.CHARACTERS_DESC),
			open = function() ns.ToggleCharacters() end, isOpen = Shown("WandererCharacters") })
	end
	-- (only for who asked to be told of them: another addon's error is not Wanderer's to show to everyone)
	if ns.db.errors.on and ns.db.errors.notice then
		Add("errors", { label = L.ERRORS_SHORT, icon = "Interface\\Icons\\INV_Misc_Wrench_01", count = ns.Errors.Count(),
			summary = About(L.ERRORS_DESC), open = function() ns.Errors.Toggle() end, isOpen = Shown("WandererErrors") })
	end
	Add("settings", { label = L.SETTINGS, icon = "Interface\\Icons\\Trade_Engineering", open = function() ns.OpenOptions() end,
		isOpen = Shown("WandererSettings") })
	if ns.LootHistory then
		Add("loot", { label = L.LOOT_HISTORY_TITLE, icon = "Interface\\Icons\\INV_Misc_Dice_01",
			open = function() ns.LootHistory.Toggle() end, isOpen = Shown("WandererLootHistory") })
	end
	-- Each module's own window (Quests and Adventures' own go to the two tiles below).
	for _, module in ipairs(ns.LOADED or {}) do
		local launcher = launchers[module.key]
		if launcher then
			local key = "module:" .. tostring(module.key)
			if module.key ~= "quests" and module.key ~= "adventures" then
				Add(key, FromLauncher({ label = launcher.label, icon = U.ModuleIcon(module.addon) or ns.ICON,
					open = function() launcher.open() end }, launcher))
			end
			for _, other in ipairs(launcher.more or {}) do
				Add(key .. ":" .. tostring(other.key), { label = other.label, icon = other.icon or ns.ICON, summary = About(other.desc),
					open = function() other.open() end, isOpen = other.isOpen })
			end
		end
	end
	-- "Adventures": the book (the Adventures module's door to it, else the Quests module's window). "Find a group": the
	-- Adventures module's search, while it is on. Either folder alone gives its own.
	local quests, adventures = launchers.quests, launchers.adventures
	local api = rawget(_G, "WandererAdventures")
	local book = adventures and type(api) == "table" and type(api.OpenBook) == "function" and api.OpenBook
	if quests then
		Add("adventures", FromLauncher({ label = ns.ModuleName("adventures") or quests.label, icon = Icon(book and "adventures" or "quests"),
			open = function() if book then book() else quests.open() end end }, quests))
	end
	if adventures and not (ns.db.adventures and ns.db.adventures.finder == false) then
		Add("find", FromLauncher({ label = L.CARD_FIND, icon = "Interface\\Icons\\INV_Misc_GroupLooking",
			open = function() adventures.open() end }, adventures))
	end
	local maps = rawget(_G, "WandererMaps")
	if on.maps and type(maps) == "table" and maps.AtlasOn and U.Safe(maps.AtlasOn) and rawget(_G, "WandererMaps_Atlas") then
		Add("atlas", { label = L.CARD_ATLAS, icon = "Interface\\Icons\\INV_Misc_Map_01", open = function() _G.WandererMaps_Atlas() end,
			isOpen = Shown("WandererMapsAtlas") })
	end
	if on.auction and rawget(_G, "WandererAuction_ToggleGold") then
		Add("gold", { label = L.CARD_GOLD, icon = "Interface\\Icons\\INV_Misc_Coin_01", open = function() _G.WandererAuction_ToggleGold() end,
			isOpen = Shown("WandererAuctionGold") })
	end
	local function Slash(name) return SlashCmdList and SlashCmdList[name] end
	if on.bags and Slash("WANDERERBAGS") then
		Add("bags", { label = ns.ModuleName("bags"), icon = Icon("bags", "Interface\\Icons\\INV_Misc_Bag_08"),
			open = function() Slash("WANDERERBAGS")("") end })
	end
	if on.professions then
		for _, page in ipairs({ { "fish", L.CARD_FISH, "Trade_Fishing", "WandererProfessions_ToggleFish" },
			{ "rare", L.CARD_RARE, "INV_Scroll_03", "WandererProfessions_ToggleRare" } }) do
			if rawget(_G, page[4]) then
				Add(page[1], { label = page[2], icon = "Interface\\Icons\\" .. page[3], open = function() _G[page[4]]() end })
			end
		end
	end
	if on.training and Slash("WANDERERTRAINING") then
		Add("talents", { label = L.CARD_TALENTS, icon = "Interface\\Icons\\Ability_Marksmanship",
			open = function() Slash("WANDERERTRAINING")("talents") end, isOpen = Shown("WandererTrainingTalents") })
		-- (a hunter's window: to others it only says so)
		if select(2, UnitClass("player")) == "HUNTER" then
			Add("pets", { label = L.CARD_PETS, icon = "Interface\\Icons\\Ability_Hunter_BeastTaming",
				open = function() Slash("WANDERERTRAINING")("pets") end, isOpen = Shown("WandererTrainingPets") })
		end
	end
	return list, order
end

-- The tiles in the order shown, each with its group's number: the groups' own order, then what no group names.
function ns.CardTiles()
	local all, order = Tiles()
	local list, placed = {}, {}
	for number, group in ipairs(GROUPS) do
		local function Put(key)
			local entry = all[key]
			if not entry or placed[key] then return end
			placed[key], entry.group = true, number
			list[#list + 1] = entry
		end
		for _, key in ipairs(group) do Put(key) end
		if number == #GROUPS then
			for _, key in ipairs(order) do
				local named = false
				for _, other in ipairs(GROUPS) do
					for _, known in ipairs(other) do named = named or known == key end
				end
				if not named then Put(key) end
			end
		end
	end
	return list
end

-- A tile chosen (a click, its key): the card closes, its window opens.
function ns.OpenCardTile(tile)
	if not (tile and tile.entry) then return end
	ns.Skin.Play("confirm")
	card:Hide()
	tile.entry.open()
end

-- A tile: its icon, its name, what waits there under it, a count on its right, a gold edge while its window is open.
local function Tile(index)
	local tile = tiles[index]
	if tile then return tile end
	tile = CreateFrame("Button", nil, card)
	tile:SetSize(TILE_W, TILE_H)
	tile.icon = tile:CreateTexture(nil, "ARTWORK")
	tile.icon:SetSize(ICON_SIZE, ICON_SIZE)
	tile.icon:SetPoint("LEFT", tile, "LEFT", 6, 0)
	tile.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	tile.word = ns.Skin.Text(tile, "GameFontNormalSmall", "soft")
	tile.word:SetJustifyH("LEFT")
	if tile.word.SetWordWrap then tile.word:SetWordWrap(false) end
	tile.state = ns.Skin.Text(tile, "GameTooltipTextSmall", "muted")
	tile.state:SetJustifyH("LEFT")
	if tile.state.SetWordWrap then tile.state:SetWordWrap(false) end
	tile.count = ns.Skin.Chip(tile)
	tile.count:SetHeight(15)
	tile.count:SetPoint("RIGHT", tile, "RIGHT", -5, -3)
	tile.dot = tile:CreateTexture(nil, "OVERLAY")
	tile.dot:SetSize(9, 9)
	tile.dot:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
	tile.dot:SetPoint("RIGHT", tile, "RIGHT", -8, -3)
	tile.key = ns.Skin.Text(tile, "GameTooltipTextSmall", "muted")
	tile.key:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -5, -3)
	local function Paint(self, hovered)
		-- (gold while open; the kit's light under the mouse)
		self:Choose(self.entry and self.entry.isOpen and self.entry.isOpen())
		local c = hovered and C.gold or C.soft
		self.word:SetTextColor(c[1], c[2], c[3])
	end
	tile.Paint = Paint
	tile:SetScript("OnEnter", function(self)
		Paint(self, true)
		card.ShowSummary(self.entry, self.word.IsTruncated and self.word:IsTruncated())
	end)
	tile:SetScript("OnLeave", function(self)
		Paint(self, false)
		card.ShowSummary(nil)
	end)
	tile:SetScript("OnClick", function(self) ns.OpenCardTile(self) end)
	ns.Skin.ChoiceCard(tile)
	tiles[index] = tile
	return tile
end

-- What a tile says, laid in its size: the name alone in its middle, or over its state.
local function SetTile(tile, entry, index, width, height)
	tile.entry = entry
	tile:SetSize(width, height)
	tile.icon:SetTexture(entry.icon)
	tile.word:SetText(entry.label or "")
	tile.count:Set((entry.count or 0) > 0 and tostring(entry.count) or nil, "gold")
	tile.dot:SetShown(entry.waits and (entry.count or 0) <= 0 or false)
	tile.key:SetText(index <= 9 and tostring(index) or "")
	-- (no number keys under the controller)
	tile.key:SetShown(not U.UsingPad())
	local state = entry.state
	local said = state and type(state.text) == "string" and state.text ~= ""
	local left, right = ICON_SIZE + 13, ((entry.count or 0) > 0 or entry.waits) and 30 or 16
	tile.word:ClearAllPoints()
	tile.word:SetPoint(said and "TOPLEFT" or "LEFT", tile, said and "TOPLEFT" or "LEFT", left, said and -6 or 0)
	tile.word:SetWidth(width - left - 14)
	tile.state:SetShown(said and true or false)
	if said then
		tile.state:ClearAllPoints()
		tile.state:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", left, 5)
		tile.state:SetWidth(width - left - right)
		tile.state:SetText(state.text)
		tile.state:SetTextColor(ns.Skin.RGB(state.role or (entry.waits and "good" or "muted")))
	end
	tile:Paint(false)
	tile:Show()
end

-- A group's head: its wish over a picture of the world.
local function Banner(index)
	local banner = banners[index]
	if banner then return banner end
	banner = CreateFrame("Frame", nil, card)
	ns.Skin.Picture(banner)
	-- (its words above the picture's shade)
	banner.words = CreateFrame("Frame", nil, banner)
	banner.words:SetAllPoints()
	banner.title = ns.Skin.Text(banner.words, "GameFontNormalLarge", "text")
	banner.title:SetPoint("LEFT", banner, "LEFT", 9, 0)
	banner.title:SetPoint("RIGHT", banner, "RIGHT", -6, 0)
	banner.title:SetJustifyH("LEFT")
	if banner.title.SetWordWrap then banner.title:SetWordWrap(false) end
	banners[index] = banner
	return banner
end

-- The groups that have a tile, and their tiles.
local function Grouped(list)
	local groups, last = {}, nil
	for index, entry in ipairs(list) do
		if entry.group ~= last then
			last = entry.group
			groups[#groups + 1] = { spec = GROUPS[last] }
		end
		local group = groups[#groups]
		group[#group + 1] = { entry = entry, index = index }
	end
	return groups
end

-- How high the groups stand on so many columns: rows of groups, each as high as its fullest.
local function GroupsHeight(groups, columns, banner, tall)
	local total = 0
	for first = 1, #groups, columns do
		local most = 0
		for at = first, math.min(#groups, first + columns - 1) do most = math.max(most, #groups[at]) end
		total = total + banner + most * (tall + TILE_GAP) + GROUP_GAP
	end
	return total
end

-- Reload ------------------------------------------------------------------------------------------------------
-- A change that only takes effect after a reload marks the card's Reload, with what it is for.

local reloadReasons = {} -- what waits for a reload, in order

-- (over: it no longer waits for one, what was changed is back as it was)
local asked = {} -- reason -> true once a question named it
function ns.NeedReload(reason, over)
	if type(reason) ~= "string" or reason == "" then return end
	for index, known in ipairs(reloadReasons) do
		if known == reason then
			if over then
				table.remove(reloadReasons, index)
				asked[reason] = nil
			end
			return
		end
	end
	if over then return end
	reloadReasons[#reloadReasons + 1] = reason
end

-- How Wanderer's windows are drawn (its own look or the game's): built once, seen after a reload.
function ns.WindowLook() return ns.db.label.windowLook or "wanderer" end
function ns.SetWindowLook(value)
	if ns.WindowLook() == value then return end
	local label = ns.db.label
	label.windowLook = value
	-- (the tooltips and the hover label go with it: the game's own frame, or Wanderer's; another style chosen stays)
	if value == "game" and label.style == "wanderer" then label.style = "blizzard"
	elseif value == "wanderer" and label.style == "blizzard" then label.style = "wanderer" end
	ns.NeedReload(ns.L.RELOAD_FOR_WINDOW_LOOK)
	ns.RefreshAll()
end
-- The style changed: its frames follow at once, its words' colors (Wanderer's own or the older gold) after a reload.
function ns.StyleChosen()
	local classic = ns.db.label.style ~= "wanderer"
	if classic ~= ns.Skin.classicPalette then ns.NeedReload(ns.L.RELOAD_FOR_WINDOW_LOOK) end
end

function ns.ReloadReasons() return reloadReasons end

-- The game's reload, at once (the slash command).
function ns.Reload()
	ReloadUI()
end

-- The game lets only its own secure buttons reload from a window of an addon. A secure button running the game's
-- /reload lies over the Reload line, out of a fight only. It belongs to the screen, never to the card (a card
-- holding a secure button could not close in a fight): placed where the line is once the card is shown, put away
-- as a fight begins and when the card closes. In a fight the line is greyed, "after the fight".
-- (the game locks only after PLAYER_REGEN_DISABLED: inside it, and for the rest of that frame, InCombatLockdown()
-- still says no, so the card keeps its own word for "a fight has begun" until the lock takes over)
local reloadCover
local fightingAt -- GetTime() of the frame a fight began in
local function Locked() return InCombatLockdown() or (fightingAt ~= nil and fightingAt == GetTime()) end

local function UncoverReloadRow()
	if reloadCover and not InCombatLockdown() then reloadCover:Hide() end
end

local OfferWaiting -- (the question kept for the end of a fight, further down)

-- (a fight begins: the cover away, while it still may be; the card drawn again, its line greyed; after it, back,
-- and a reload question kept for that moment asked)
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
watcher:SetScript("OnEvent", function(_, event)
	local fighting = event == "PLAYER_REGEN_DISABLED"
	fightingAt = fighting and GetTime() or nil
	if fighting then UncoverReloadRow() end
	if card and card:IsShown() then
		if ns.RefreshCard then ns.RefreshCard() end
	else
		UncoverReloadRow()
	end
	if not fighting and OfferWaiting then OfferWaiting() end
end)

-- The secure /reload over a button (the card's line, the question's yes): placed where it is on the screen, a
-- layer over its owner. still(): while it may stay (the card shown, the question open); else it goes by itself.
local function CoverReload(target, owner, still)
	if Locked() then return end
	if not reloadCover then
		local ok, made = pcall(CreateFrame, "Button", "WandererCardReload", UIParent, "SecureActionButtonTemplate")
		if not ok or not made then return end
		reloadCover = made
		reloadCover:SetFrameStrata("DIALOG")
		reloadCover:RegisterForClicks("AnyUp", "AnyDown")
		reloadCover:SetAttribute("type", "macro")
		reloadCover:SetAttribute("macrotext", "/reload")
		reloadCover:SetScript("OnEnter", function(self)
			local enter = self.row and self.row:GetScript("OnEnter")
			if enter then enter(self.row) end
		end)
		reloadCover:SetScript("OnLeave", function(self)
			local leave = self.row and self.row:GetScript("OnLeave")
			if leave then leave(self.row) end
		end)
		-- (its button hidden, its owner closed: put away by itself, out of a fight)
		reloadCover:SetScript("OnUpdate", function(self)
			if InCombatLockdown() then return end
			local row = self.row
			if not (row and row:IsVisible() and (not self.still or self.still())) then
				self.row, self.still = nil, nil
				self:Hide()
			end
		end)
	end
	reloadCover.row, reloadCover.still = target, still
	-- (where the button is on the screen, in the screen's own units)
	local left, top = target:GetLeft(), target:GetTop()
	local ratio = (target:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	if type(left) ~= "number" or type(top) ~= "number" then return reloadCover:Hide() end
	reloadCover:ClearAllPoints()
	reloadCover:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * ratio, top * ratio)
	reloadCover:SetSize((target:GetWidth() or 0) * ratio, (target:GetHeight() or 0) * ratio)
	reloadCover:SetFrameStrata(owner:GetFrameStrata() or "DIALOG")
	reloadCover:SetFrameLevel(owner:GetFrameLevel() + 20)
	reloadCover:Show()
end

local function CoverReloadRow(row)
	CoverReload(row, card, function() return card:IsShown() end)
end

-- (the controller's key on the Reload line: the secure cover clicked by its name, while it lies there)
local function ReloadBinding()
	if reloadCover and reloadCover:IsShown() and reloadCover:GetName() then return "CLICK " .. reloadCover:GetName() .. ":LeftButton" end
end

-- Asking for the reload -------------------------------------------------------------------------------------------
-- Like an installer's last step: once the settings are made (their window closed, the welcome ended), a question
-- offers the reload, its yes under the secure /reload. From the settings only when a change waits for it, once
-- for what waits (a new change asks again); at the welcome's end always. In a fight, or while another question
-- is open: asked after.

local reloadQuestion -- the question open (Skin.Ask's)
local keptAlways -- a question kept for later: nil none, false for the changes, true always

function ns.OfferReload(always)
	local reasons = reloadReasons
	local new = false
	for _, reason in ipairs(reasons) do
		if not asked[reason] then new = true end
	end
	if not always and not new then return false end
	local Skin = ns.Skin
	if Skin.IsAsking(reloadQuestion) then return false end
	if Locked() or Skin.Asking() then
		keptAlways = keptAlways or (always and true or false)
		-- (another question open, out of a fight: looked at again in a moment)
		if not Locked() and C_Timer and C_Timer.After then C_Timer.After(0.5, OfferWaiting) end
		return false
	end
	keptAlways = nil
	for _, reason in ipairs(reasons) do asked[reason] = true end
	local text = reasons[1] and L.RELOAD_OFFER_FOR:format(table.concat(reasons, ", ")) or L.RELOAD_OFFER
	local yes -- (the question's yes, kept: it is gone from Skin.AskYes once answered)
	local function Put()
		if yes then yes.padBinding = nil end
		if OfferWaiting then OfferWaiting() end
	end
	-- (yes itself, when no secure button could lie over it: the game's own reload, tried inside the click)
	local question
	question = Skin.Ask(text, function() Put(); ns.Reload() end, Put,
		{ yesText = L.RELOAD_NOW, noText = L.RELOAD_LATER, inClick = true })
	reloadQuestion = question
	yes = Skin.AskYes()
	local function Lay()
		if not (yes and Skin.IsAsking(question)) then return end
		-- (with a controller: the secure button clicked by the yes key, while this question is the one open)
		yes.padBinding = function() if Skin.IsAsking(question) then return ReloadBinding() end end
		CoverReload(yes, yes:GetParent(), function() return Skin.IsAsking(question) end)
	end
	Lay()
	-- (laid again once the window stands where it is shown, its size settled)
	if C_Timer and C_Timer.After then C_Timer.After(0, Lay) end
	return true
end

-- (the question kept for the fight's end or for the other question's answer)
OfferWaiting = function()
	if keptAlways == nil then return end
	local always = keptAlways
	keptAlways = nil
	if C_Timer and C_Timer.After then C_Timer.After(0, function() ns.OfferReload(always) end) else ns.OfferReload(always) end
end

-- The tools under the tiles: { text, glyph, right, role, hint, onClick } (onClick: the card closes first, unless
-- keep).
local function Tools()
	local list = {}
	local function Close(fn) return function() card:Hide() fn() end end
	list[#list + 1] = { text = L.MENU_PLACE, glyph = "move", onClick = Close(function() ns.PlaceMode() end) }
	-- (with a controller: what a mouse does on the world or on a title bar)
	if U.UsingPad() and not InCombatLockdown() then
		local window = ns.Pad.GameWindow()
		if window and ns.CanMoveGameWindow(window) then
			list[#list + 1] = { text = L.PAD_GAME_WINDOW, glyph = "move", onClick = Close(function() ns.PadMoveGame(window) end) }
		end
		local chat = rawget(_G, "WandererChat")
		-- (the Chat module switched off: nothing would open)
		if type(chat) == "table" and type(chat.OpenLines) == "function" and U.Safe(chat.Active) ~= false then
			list[#list + 1] = { text = L.PAD_CHAT, glyph = "pencil", onClick = Close(function() chat.OpenLines() end) }
		end
		if ns.CanMark and ns.CanMark() then
			list[#list + 1] = { text = L.PAD_MARKERS, glyph = "star", onClick = Close(function() ns.PadMarkers() end) }
		end
	end
	-- (Wanderer switched off: no photo mode)
	if ns.db.enabled then list[#list + 1] = { text = L.MENU_PHOTO, glyph = "camera", onClick = Close(function() ns.TogglePhotoMode() end) } end
	if ns.IconsGathered() then
		ns.GatherIcons()
		local owner = card.owner
		local fromBar = owner and owner ~= _G.WandererMinimapButton and owner ~= UIParent
		list[#list + 1] = { text = L.MENU_ICONS:format(ns.CountIcons()), glyph = "grid", rightGlyph = "chevron",
			onClick = Close(function() ns.ToggleIconDrawer(fromBar and owner or _G.WandererMinimapButton, fromBar) end) }
	end
	local recent = ns.RecentNotices()
	if recent[1] then
		list[#list + 1] = { text = L.TOAST_RECENT_COUNT:format(#recent), glyph = "bell", rightGlyph = recentOpen and "up" or "down", keep = true,
			onClick = function()
				recentOpen = not recentOpen
				Fill()
			end }
	end
	list[#list + 1] = { text = L.WELCOME_SHOW, glyph = "home", onClick = Close(function() ns.ShowWelcome() end) }
	local unread = ns.NewsSections(true)[1] ~= nil
	list[#list + 1] = { text = L.NEWS_SHOW, glyph = "star", right = unread and L.MENU_MORE_NEW or nil, role = unread and "gold" or nil,
		onClick = Close(function() ns.OpenOptions("news") end) }
	-- (a change waiting for it: in the warning color, and said what for; in a fight: greyed, after it)
	local reasons = ns.ReloadReasons()
	local waiting = reasons[1] ~= nil
	if Locked() then
		list[#list + 1] = { key = "reload", text = L.MENU_RELOAD, glyph = "reload", role = "muted", hint = L.RELOAD_AFTER_FIGHT,
			onClick = function() ns.Skin.Play("refuse") end }
	else
		list[#list + 1] = { key = "reload", text = waiting and (L.MENU_RELOAD .. " *") or L.MENU_RELOAD, glyph = "reload",
			role = waiting and "warn" or nil, hint = waiting and L.RELOAD_NEEDED_FOR:format(table.concat(reasons, ", ")) or nil,
			onClick = Close(function() ns.Reload() end) }
	end
	return list
end

-- The last notices, under their line while it is unfolded: a click repeats their action.
local function RecentEntries()
	local list = {}
	for _, notice in ipairs(ns.RecentNotices()) do
		local action
		for _, line in ipairs(notice.lines or {}) do
			if line.onClick and not action then action = line.onClick end
		end
		list[#list + 1] = { text = date("%H:%M", notice.at or time()) .. "  " .. tostring(notice.title or ""), glyph = false,
			hint = type(notice.text) == "string" and notice.text ~= "" and notice.text or nil,
			onClick = function()
				card:Hide()
				if action and not notice.onClick then action() else ns.ReplayNotice(notice) end
			end }
	end
	return list
end

-- Beside what opened it: under it near the top of the screen (over it near the bottom), toward the middle.
local function Anchor(owner)
	card:ClearAllPoints()
	if not owner or owner == UIParent then
		card:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
		return
	end
	local x, y = owner:GetCenter()
	local width, height = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
	local ratio = (owner:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	local right = type(x) == "number" and width > 0 and x * ratio > width / 2
	local low = type(y) == "number" and height > 0 and y * ratio < height / 2
	local vertical = low and "BOTTOM" or "TOP"
	local side = right and "RIGHT" or "LEFT"
	card:SetPoint(vertical .. side, owner, (low and "TOP" or "BOTTOM") .. side, 0, low and 8 or -8)
end

-- The card drawn as things stand.
Fill = function()
	if not card then return end
	local Skin = ns.Skin
	card.state:SetText(L.CARD_STATE:format(ns.profileName or "", L["PRESET_" .. tostring(ns.db.preset):upper()] or ns.db.preset))
	local changed = #ns.ChangedSettings()
	card.changed:SetText(changed > 0 and U.Plural(changed, L.CARD_CHANGED_ONE, L.CARD_CHANGED) or L.CARD_CHANGED_NONE)
	card.switch:Set(ns.db.enabled)
	local list = ns.CardTiles()
	card.entries = list
	local groups = Grouped(list)
	-- (very large words: everything that holds them grows)
	local text = math.max(1, Skin.TextScale())
	local tall, banner = math.floor(TILE_H * text), math.floor(BANNER_H * text)
	local head = MARGIN + math.max(CREST, math.floor(62 * text)) + 8
	local tileWidth, most = math.floor(TILE_W * text), math.floor(TILE_MOST * text)
	local probe = Tile(1)
	local function Widen(piece, words)
		if type(words) ~= "string" then return end
		piece:SetWidth(0)
		piece:SetText(words)
		tileWidth = math.max(tileWidth, math.min(most, math.ceil(U.Measure(piece, "GetStringWidth", 0)) + ICON_SIZE + 29))
	end
	for _, entry in ipairs(list) do
		Widen(probe.word, entry.label)
		Widen(probe.state, entry.state and entry.state.text)
	end
	-- (the screen's room in the card's own units: more columns while it is too high, fewer while too wide)
	local scale = Skin.Scale()
	local roomWide = (U.Clean(UIParent:GetWidth()) or 0) / scale - 20
	local roomHigh = (U.Clean(UIParent:GetHeight()) or 0) / scale - 20
	local function Wide(columns) return math.max(WIDTH, MARGIN * 2 + columns * tileWidth + (columns - 1) * GROUP_GAP) end
	local tools = Tools()
	local function High(columns)
		return head + GroupsHeight(groups, columns, banner, tall) + math.ceil(#tools / columns) * Skin.CARD_ROW + math.floor(75 * text)
	end
	-- (three, unless another number shows the card larger on this screen)
	local function Fit(columns)
		if roomWide <= 0 or roomHigh <= 0 then return 1 end
		return math.min(1, roomWide / Wide(columns), roomHigh / High(columns))
	end
	local columns = math.max(1, math.min(COLUMNS, #groups))
	local best = Fit(columns)
	for other = 1, #groups do
		local fit = Fit(other)
		if fit > best + 0.01 then columns, best = other, fit end
	end
	local width = Wide(columns)
	local column = math.floor((width - MARGIN * 2 - (columns - 1) * GROUP_GAP) / columns)
	-- The groups, row by row, each under its picture.
	local y = head
	for first = 1, #groups, columns do
		local fullest = 0
		for at = first, math.min(#groups, first + columns - 1) do
			local group, band = groups[at], Banner(at)
			local x = MARGIN + (at - first) * (column + GROUP_GAP)
			band:ClearAllPoints()
			band:SetPoint("TOPLEFT", card, "TOPLEFT", x, -y)
			band:SetSize(column, banner)
			band:Paint(group.spec.art, column * 0.7, banner)
			band.title:SetText(L[group.spec.word])
			band:Show()
			for line, one in ipairs(group) do
				local tile = Tile(one.index)
				SetTile(tile, one.entry, one.index, column, tall)
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", card, "TOPLEFT", x, -(y + banner + TILE_GAP + (line - 1) * (tall + TILE_GAP)))
			end
			fullest = math.max(fullest, #group)
		end
		y = y + banner + fullest * (tall + TILE_GAP) + GROUP_GAP
	end
	for index = #list + 1, #tiles do tiles[index]:Hide() end
	for index = #groups + 1, #banners do banners[index]:Hide() end
	card.hover:ClearAllPoints()
	card.hover:SetPoint("TOPLEFT", card, "TOPLEFT", MARGIN, -y)
	card.hover:SetWidth(width - MARGIN * 2)
	card.ShowSummary(nil)
	-- (its room follows the size of the words: Wanderer's windows' text size)
	local _, size = card.hover:GetFont()
	local room = HOVER_LINES * math.ceil((tonumber(size) or 11) + 3)
	card.hover:SetHeight(room)
	y = y + room + 8
	card.rule:ClearAllPoints()
	card.rule:SetPoint("TOPLEFT", card, "TOPLEFT", MARGIN, -y)
	card.rule:SetPoint("RIGHT", card, "RIGHT", -MARGIN, 0)
	y = y + 6
	-- The tools on as many columns, then the recent notices unfolded under them.
	local used, usedRecent, recentAsked = 0, 0, false
	card.reloadRow = nil
	for _, entry in ipairs(tools) do
		used = used + 1
		local row = rows[used] or Skin.CardRow(card)
		rows[used] = row
		row:Set(entry)
		-- (a controller's bottom button on the Reload line: the secure cover's click, the only one that may reload)
		row.padBinding = entry.key == "reload" and ReloadBinding or nil
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", card, "TOPLEFT", MARGIN - 6 + ((used - 1) % columns) * (column + GROUP_GAP),
			-(y + math.floor((used - 1) / columns) * Skin.CARD_ROW))
		row:SetWidth(column + (columns == 1 and 12 or GROUP_GAP))
		if entry.key == "reload" then card.reloadRow = row end
		recentAsked = recentAsked or (entry.keep and recentOpen) or false
	end
	y = y + math.ceil(used / columns) * Skin.CARD_ROW
	if recentAsked then
		for _, notice in ipairs(RecentEntries()) do
			usedRecent = usedRecent + 1
			local sub = recentRows[usedRecent] or Skin.CardRow(card)
			recentRows[usedRecent] = sub
			sub:Set(notice)
			sub:ClearAllPoints()
			sub:SetPoint("TOPLEFT", card, "TOPLEFT", MARGIN + 16, -y)
			sub:SetPoint("RIGHT", card, "RIGHT", -(MARGIN - 6), 0)
			y = y + Skin.CARD_ROW
		end
	end
	for index = used + 1, #rows do rows[index]:Set(nil) end
	for index = usedRecent + 1, #recentRows do recentRows[index]:Set(nil) end
	card.foot:SetText(U.UsingPad() and L.CARD_FOOT_PAD or L.CARD_FOOT:format(math.min(9, #list)))
	card.foot:ClearAllPoints()
	card.foot:SetPoint("TOPLEFT", card, "TOPLEFT", MARGIN, -(y + 6))
	card.foot:SetWidth(width - MARGIN * 2)
	y = y + 6 + U.Measure(card.foot, "GetStringHeight", 12)
	card:SetSize(width, y + MARGIN)
	-- (still larger than the screen: the whole card smaller)
	local fit = 1
	if roomHigh > 0 and roomWide > 0 then fit = math.min(1, roomWide / width, roomHigh / (y + MARGIN)) end
	card:SetScale(scale * fit)
	Skin.Get(card):Layout()
	-- (the reload's secure button over its line, once the card stands where it is shown)
	if card:IsShown() and card.reloadRow then CoverReloadRow(card.reloadRow) else UncoverReloadRow() end
end

-- Keys while it is open, out of a fight: 1 to 9 open the tiles, Escape closes it; every other key goes on to
-- the game.
local function Keys(on) ns.Skin.CardKeys(card, on) end

local function OnKey(self, key)
	if InCombatLockdown() then return end
	local index = tonumber(type(key) == "string" and (key:match("^NUMPAD(%d)$") or key:match("^(%d)$")) or "")
	local tile = index and index > 0 and tiles[index]
	local take = key == "ESCAPE" or (tile and tile:IsShown() and tile.entry ~= nil)
	if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, not take) end
	if key == "ESCAPE" then
		self:Hide()
	elseif take then
		ns.OpenCardTile(tile)
	end
end

local function Create()
	local Skin = ns.Skin
	C = Skin.COLORS
	card = Skin.CreateWindow("WandererCard", "DIALOG")
	-- (the pieces of the screen read from here too: Wanderer's bar may be turned off)
	Skin.PadWindow(card, { outside = Skin.PadPieces })
	Skin.Closable(card, "WandererCard")
	-- (open and close heard like every window, however it closes)
	Skin.Sounds(card, Skin.SOUNDS.open, Skin.SOUNDS.close)
	local look = Skin.Get(card)
	if look then look.minOpacity = 0.97 end
	card:SetWidth(WIDTH)
	-- The heading: the crest, Wanderer, who you are in it; its switch; the cross.
	card.crest = card:CreateTexture(nil, "ARTWORK")
	card.crest:SetSize(CREST, CREST)
	card.crest:SetPoint("TOPLEFT", card, "TOPLEFT", MARGIN, -MARGIN)
	card.crest:SetTexture(ns.ICON)
	if not Skin.RoundMask(card, card.crest) then card.crest:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	card.kicker = Skin.Caps(card, L.ADDON_TITLE, "kicker")
	card.kicker:SetPoint("TOPLEFT", card.crest, "TOPRIGHT", 10, 0)
	card.wish = Skin.Text(card, "GameFontNormalLarge", "gold")
	card.wish:SetPoint("TOPLEFT", card.kicker, "BOTTOMLEFT", 0, -3)
	card.wish:SetPoint("RIGHT", card, "RIGHT", -MARGIN, 0)
	card.wish:SetJustifyH("LEFT")
	if card.wish.SetWordWrap then card.wish:SetWordWrap(false) end
	card.wish:SetText(L.CARD_WISH)
	card.state = Skin.Text(card, "GameTooltipTextSmall", "soft")
	card.state:SetPoint("TOPLEFT", card.wish, "BOTTOMLEFT", 0, -4)
	card.state:SetPoint("RIGHT", card, "RIGHT", -MARGIN, 0)
	if card.state.SetWordWrap then card.state:SetWordWrap(false) end
	card.changed = Skin.Text(card, "GameTooltipTextSmall", "muted")
	card.changed:SetPoint("TOPLEFT", card.state, "BOTTOMLEFT", 0, -2)
	Skin.CloseButton(card)
	-- (turning Wanderer off is rare: a small switch at the heading, never among the daily actions)
	-- (the kit's switch, small, its word left of it)
	card.switch = Skin.Switch(card, function()
		Skin.Play("mark")
		ns.SetEnabled(not ns.db.enabled)
		Fill()
	end, "small")
	-- (well apart from the cross, in both looks: a click beside it must not turn Wanderer off)
	card.switch:SetPoint("RIGHT", card.closeButton, "LEFT", -8, 0)
	card.switch.word = Skin.Text(card, "GameTooltipTextSmall", "muted")
	card.switch.word:SetPoint("RIGHT", card.switch, "LEFT", -6, 0)
	local paint = card.switch.Set
	function card.switch:Set(on)
		paint(self, on)
		self.word:SetText(on and L.CARD_ON or L.CARD_OFF)
	end
	Skin.Tooltip(card.switch, L.MENU_ENABLED, "ANCHOR_BOTTOM")
	-- One sentence about the tile under the mouse, in a room of two lines.
	card.hover = Skin.Text(card, "GameTooltipTextSmall", "soft")
	card.hover:SetJustifyH("LEFT")
	card.hover:SetJustifyV("TOP")
	-- (a name cut in its tile: written whole as the first line)
	function card.ShowSummary(entry, cut)
		if not entry then
			card.hover:SetText(Skin.Colorize(U.UsingPad() and L.CARD_HOVER_HINT_PAD or L.CARD_HOVER_HINT, "muted"))
			return
		end
		local words = {}
		if cut and type(entry.label) == "string" then words[1] = Skin.Colorize(entry.label, "gold") end
		local ok, lines = pcall(entry.summary or function() return {} end)
		for _, line in ipairs(ok and type(lines) == "table" and lines or {}) do
			if #words < HOVER_LINES and type(line.text) == "string" then words[#words + 1] = Skin.Colorize(line.text, line.role or "text") end
		end
		card.hover:SetText(words[1] and table.concat(words, "\n") or Skin.Colorize(L.BAR_CLICK_OPEN, "muted"))
	end
	card.rule = Skin.Rule(card, false, 0.14)
	-- (the game look: the game's settings divider)
	if Skin.GameWindows() then Skin.GameAtlas(card.rule, "Options_HorizontalDivider", true) end
	card.foot = Skin.Text(card, "GameTooltipTextSmall", "muted")
	card:SetScript("OnKeyDown", OnKey)
	card:HookScript("OnShow", function() Keys(true) end)
	card:HookScript("OnHide", function()
		Keys(false)
		UncoverReloadRow()
		recentOpen = false
	end)
end

-- Opens the card beside its owner (a second click on it: closed).
function ns.MenuShown() return card ~= nil and card:IsShown() end
function ns.HideMenu() if card then card:Hide() end end

function ns.ShowMenu(owner)
	if not ns.db then return end
	ns.Skin.HideTip(owner)
	if not card then Create() end
	if card:IsShown() and card.owner == owner then return card:Hide() end
	-- (one list of the bar open at a time: the others close)
	if ns.HideBarMore then ns.HideBarMore() end
	if ns.HideIconDrawer then ns.HideIconDrawer() end
	card.owner = owner
	Fill()
	Anchor(owner)
	card:Show()
	if card.reloadRow then CoverReloadRow(card.reloadRow) end
	return card
end

-- The card drawn again while it is open (a count changed).
function ns.RefreshCard()
	if card and card:IsShown() then
		Fill()
		-- (the tile under a still mouse shows its words again, not the hint)
		ns.Skin.RefreshHover(card)
	end
end
