local ADDON, ns = ...
local L = ns.L

-- The bestiary's window: "Regions", a hunter's book place by place (RegionsPage.lua); "All", every creature in a list, each with its
-- portrait, its rank, its levels and how many you killed, those you never met in shadow ("???"), a search and a kind to narrow it;
-- "Records", what your hunt made (RecordsPage.lua). A click on a creature opens its card beside.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Clean = U and U.Clean

local WIDTH, HEIGHT, ROWS = 860, 620, 10
-- A row: its name and the chip under it.
local function RowHeight() return Skin.ROW.normal + 4 end
-- The search and the air under it, over the list: the other pages have none.
local function SearchRoom() return Skin.GameWindows() and 44 or 50 end
-- (larger words need a wider heading and longer lines)
local function Wider(width) return math.floor(width * Skin.LineHeight(Skin.FontFor("GameTooltipText")) / Skin.LineHeight("GameTooltipText")) end
-- (the game look: the summary's line from the window's top, its kills left of the "?" and the cog)
local GAME_LINE, GAME_STATS_RIGHT = 8, 52
-- The room the tabs take over their divider: the game's are taller (their art about 37).
local function TabsRoom() return Skin.GameWindows() and 42 or 30 end
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
-- (a first kill's notice: the hunter's mark, a skull for a boss; never the question mark of a creature not met)
local PREY_ICON, BOSS_ICON = "Interface\\Icons\\Ability_Hunter_SniperShot", "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"

local window, list, tabs, search, kindBox
local page = "here"
local query, kindChosen = "", 0
local sortBy, descending = "level", false
local entries = {}

local Settings, On, SayOff = ns.kit.Settings, ns.kit.On, ns.kit.SayOff

-- "Keep the surprise": a boss, a rare or an elite you never met tells neither its level nor where it lives.
function ns.Hidden(creature, met)
	local settings = Settings()
	return not met and creature.rank > 0 and settings ~= nil and settings.surprise and true or false
end

-- The list --------------------------------------------------------------------------------------------------------

-- (one pass over every creature at each drawing: a scroll, a letter typed, a kill while it is open)
local function Gather()
	wipe(entries)
	local db = ns.Journal()
	local folded = U.Fold(query)
	for _, creature in ipairs(ns.All()) do
		local met = db.seen[creature.id] ~= nil or db.kills[creature.id] ~= nil
		if (kindChosen == 0 or creature.kind == kindChosen) and (folded == "" or (met and U.Matches(creature.name, folded, true))) then
			entries[#entries + 1] = { creature = creature, met = met, kills = db.kills[creature.id] or 0 }
		end
	end
	table.sort(entries, function(a, b)
		local x, y = a, b
		if descending then x, y = b, a end
		if sortBy == "kills" and x.kills ~= y.kills then return x.kills < y.kills end
		if sortBy == "name" and x.met ~= y.met then return x.met end
		if sortBy == "name" and x.creature.name ~= y.creature.name then return x.creature.name < y.creature.name end
		if x.creature.low ~= y.creature.low then return x.creature.low < y.creature.low end
		return x.creature.id < y.creature.id
	end)
end

-- At the top: how much of the world you discovered (a golden line filling up), your kills and best series.
local function Summary()
	local records = ns.Records()
	local total = ns.Total()
	local share = total > 0 and records.discovered / total or 0
	window.summary:SetText(L.DISCOVERED:format(Skin.Colorize(U.Thousands(records.discovered), "gold"), U.Thousands(total),
		math.floor(share * 100 + 0.5)))
	window.progress:Set(share)
	window.stats:SetText(L.STATS_LINE:format(Skin.Colorize(U.Thousands(records.total), "gold"), Skin.Colorize(U.Thousands(records.best), "gold")))
end

-- A creature's face in a row (its rank's ring: ns.DrawFace), in the place of the row's own square.
local function Portrait(row, creature, met)
	if not row.round then
		local size = row.icon:GetWidth() - 2
		row.round = Skin.RoundPortrait(row.icon, size)
		row.round:SetPoint("CENTER", row.icon, "CENTER")
	end
	row.icon.ground:SetAlpha(0)
	row.icon.texture:SetAlpha(0)
	row.icon.edges.Color(1, 1, 1, 0)
	row.round:Show()
	ns.DrawFace(row.round, creature, met)
end

local function DrawCreatures()
	Gather()
	list:Clamp(#entries)
	local chosen = ns.CardShown()
	for index, row in ipairs(list.rows) do
		local entry = entries[list.offset + index]
		if entry then
			local creature = entry.creature
			local rank = ns.RANKS[creature.rank]
			local hidden = ns.Hidden(creature, entry.met)
			local tip = not entry.met and ns.ShadowTip(creature) or nil
			row:Fill({ name = entry.met and creature.name or L.UNKNOWN_NAME, id = creature.id, icon = UNKNOWN_ICON,
				color = not entry.met and Skin.COLORS.muted or nil, tip = tip },
				creature.id == chosen, { level = hidden and "?" or ns.Levels(creature),
					kills = entry.kills > 0 and Skin.Colorize(L.TIMES_SHORT:format(U.Thousands(entry.kills)), "gold") or "" },
				entry.met and rank and L[rank] or nil, ns.RANK_TONES[creature.rank])
			-- (its portrait once met; a question mark before)
			Portrait(row, creature, entry.met)
		else
			row:Fill(nil)
		end
	end
	-- (a search that finds nothing: said, and that it knows only the creatures you met)
	list.empty:SetText(query ~= "" and L.SEARCH_EMPTY or L.EMPTY)
	list.empty:SetShown(#entries == 0)
end

local function Draw()
	if not (window and window:IsShown()) then return end
	Summary()
	local all = page == "all"
	for _, piece in ipairs({ search, kindBox, list }) do piece:SetShown(all) end
	ns.RegionsPage.SetShown(page == "here")
	ns.RecordsPage.SetShown(page == "records")
	if all then DrawCreatures() elseif page == "records" then ns.RecordsPage.Draw() else ns.RegionsPage.Draw() end
end
ns.Redraw = Draw

-- (a page from its top)
local function Turn(key)
	page = key
	list.offset = 0
	ns.RecordsPage.Reset()
	Draw()
end

local function Create()
	local margin = Skin.Margin() + 8
	local game = Skin.GameWindows()
	-- (above the summary: the heading's room, or only the top line's in the game look)
	local head = game and GAME_LINE or margin + 36
	local row = RowHeight()
	-- (what the window holds besides its list: the list takes all the rest)
	local chrome = margin + head + 20 + TabsRoom() + SearchRoom() + 18
	-- (the heading's two texts side by side; the kit widens the least width with the words too, by half as much: once is enough)
	local least = Wider(640) / (1 + math.max(0, Skin.TextScale() - 1) / 2)
	window = Skin.Window({ name = "WandererBestiaryWindow", title = L.TITLE, settings = "module:bestiary", help = L.HELP_TIP, helpPad = L.HELP_TIP_PAD,
		point = { "CENTER", UIParent, "CENTER", -180, 40 }, save = "bestiaryPos",
		key = "bestiary", width = WIDTH, height = math.max(HEIGHT, chrome + 18 + ROWS * row), minWidth = least, minHeight = chrome + 18 + 7 * row,
		maxWidth = Wider(1160), maxHeight = chrome + 18 + 27 * row,
		Layout = function(self, width, height)
			if not list then return end
			list:Resize(width - self.margin * 2, height - chrome)
			local room = height - chrome + SearchRoom()
			ns.RegionsPage.Layout(width - self.margin * 2, room)
			ns.RecordsPage.Layout(width - self.margin * 2, room)
		end,
		Build = function(self)
			window = self
			local title = self.title
		-- How much of the world you discovered: its words, a golden line; your kills on the right.
		window.summary = Skin.Text(window, "GameTooltipTextSmall", "soft")
		-- (the game look: the heading in the game's bar; this line on the top one, level with the "?" and the cog)
		if game then
			window.summary:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -GAME_LINE)
		else
			window.summary:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
		end
		window.stats = Skin.Text(window, "GameTooltipTextSmall", "soft")
		window.stats:SetPoint("BOTTOMRIGHT", window.summary, "BOTTOMRIGHT", 0, 0)
		window.stats:SetPoint("RIGHT", window, "RIGHT", game and -GAME_STATS_RIGHT or -margin, 0)
		window.stats:SetJustifyH("RIGHT")
		window.progress = Skin.ProgressLine(window, 2)
		window.progress:SetPoint("TOPLEFT", window.summary, "BOTTOMLEFT", 0, -5)
		window.progress:SetPoint("RIGHT", window, "RIGHT", -margin, 0)
		-- The pages.
		local rule = Skin.Rule(window)
		-- (the game look: the game's own divider under its tabs)
		if game then Skin.GameAtlas(rule, "Options_HorizontalDivider") end
		rule:SetPoint("TOPLEFT", window.progress, "BOTTOMLEFT", 0, -TabsRoom())
		rule:SetPoint("RIGHT", window, "RIGHT", -margin, 0)
		tabs = Skin.Tabs(window, { { "here", L.TAB_HERE }, { "all", L.TAB_ALL }, { "records", L.TAB_RECORDS } }, Turn)
		tabs:SetPoint("BOTTOMLEFT", rule, "TOPLEFT", 0, 0)
		tabs:Select(page)
		-- A search, a kind.
		search = Skin.CreateInput(window, nil, 40, { hint = L.SEARCH_HINT, onChange = function(input)
			-- (the words written: the kit's second value only says whether they were typed)
			query = input:GetText() or ""
			list.offset = 0
			Draw()
		end })
		search:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -10)
		search:SetWidth(math.floor(240 * math.max(1, Skin.TextScale() / 1.3))) -- (its hint whole with very large words)
		-- (as tall as the list of kinds beside it; the game's field keeps its own frame)
		if not game then search:SetHeight(Skin.BUTTON.normal) end
		kindBox = Skin.Dropdown(window, function()
			local choices = { { id = 0, label = L.KIND_ANY } }
			for kind = 1, 10 do
				if rawget(ns.LOCALES.enUS, "KIND_" .. kind) then choices[#choices + 1] = { id = kind, label = L["KIND_" .. kind] } end
			end
			return choices
		end, function() return kindChosen end, function(id)
			kindChosen = id
			list.offset = 0
			Draw()
		end, L.KIND_ANY, 140, 200)
		kindBox:SetPoint("LEFT", search, "RIGHT", 10, 0)
		list = Skin.Table(window, {
			width = WIDTH - margin * 2, rows = ROWS, most = 40, rowHeight = RowHeight(), nameLeast = 185, nameTitle = L.COL_CREATURE, nameSort = "name",
			columns = { { key = "level", title = L.COL_LEVEL, width = 56, sort = "level", drop = 2 }, { key = "kills", title = L.COL_KILLS, width = 70, sort = "kills", drop = 1 } },
			onSort = function(sort)
				if sortBy == sort then descending = not descending else sortBy, descending = sort, sort == "kills" end
				list:SetSort(sortBy, not descending)
				Draw()
			end,
			onClick = function(entry) ns.ToggleCard(entry.id, window) end,
			onDraw = function() if page == "all" then Draw() end end,
		})
		list:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -20)
		ns.RegionsPage.Build(window, rule)
		ns.RecordsPage.Build(window, rule)
		list:SetSort(sortBy, true)
			self:HookScript("OnShow", function() Draw() end)
			self:HookScript("OnHide", function()
				if ns.CardOwner() == self then ns.HideCard() end
				ns.RegionsPage.Forget()
			end)
		end })
end

function ns.Toggle()
	if not On() then return SayOff() end
	if not window then Create() end
	if not window:IsShown() then ns.ImportGame() end
	window:SetShown(not window:IsShown())
end

function ns.Open(id)
	if not On() then return SayOff() end
	ns.ImportGame()
	if not window then Create() end
	window:Show()
	if id then ns.ShowCard(id, window) end
	Draw()
end
function ns.CardClosed() Draw() end -- (Card.lua: its line in the list no longer chosen)
ns.Window = function() return window end -- (tests)
function ns.ShowPage(key)
	if not window then return end
	tabs:Select(key)
	Turn(key)
end
-- (a region's page, from your records)
function ns.ShowRegion(region)
	ns.RegionsPage.Pick(region)
	ns.ShowPage("here")
end

-- A first kill of an elite, a rare or a boss: a notice (a click opens its card).
function ns.NewEntry(id)
	local settings = Settings()
	local creature = ns.Creature(id)
	if not (settings and settings.notify and creature and ns.RANKS[creature.rank]) then return end
	W.Toast(L.NEW_TITLE, L.NEW_TEXT:format(creature.name, L[ns.RANKS[creature.rank]]), { kicker = W.ModuleName("bestiary"), corner = true, duration = 6,
		icon = creature.rank == 3 and BOSS_ICON or PREY_ICON, tone = "gold", kind = "bestiaryNew", kindName = L.NEW_KIND, hint = L.OPEN_CARD,
		onClick = function() ns.Open(id) end })
end

-- The import asked first: what it brings (how many creatures raised, the biggest changes), nothing written before
-- yes; taken back from Records after.
function ns.AskImport()
	local preview = ns.ImportPreview()
	if not preview then return end
	if not preview.changes[1] then return W.Print(L.IMPORT_NOTHING:format(preview.source)) end
	local lines = { L.IMPORT_ASK:format(preview.source, U.Thousands(#preview.changes), U.Thousands(preview.creatures), U.Thousands(preview.unknown)) }
	for at = 1, math.min(5, #preview.changes) do
		local change = preview.changes[at]
		lines[#lines + 1] = L.IMPORT_LINE:format(ns.Creature(change.id).name, U.Thousands(change.from), U.Thousands(change.to))
	end
	if #preview.changes > 5 then lines[#lines + 1] = L.IMPORT_MORE:format(U.Thousands(#preview.changes - 5)) end
	Skin.Ask(table.concat(lines, "\n"), function()
		local done = ns.ImportApply(preview)
		W.Print(done > 0 and L.IMPORT_DONE:format(U.Thousands(done), preview.source) or L.IMPORT_NOTHING:format(preview.source))
	end)
end

-- A milestone: a creature killed 25, 100, 500 or 1000 times, or your kills in all (id nil). Quiet, and asked for.
function ns.Milestone(id, count)
	local settings = Settings()
	if not (settings and settings.milestones) then return end
	local creature = id and ns.Creature(id)
	local text = creature and L.MILESTONE_ONE:format(creature.name, U.Thousands(count)) or L.MILESTONE_ALL:format(U.Thousands(count))
	W.Toast(L.MILESTONE_TITLE, text, { kicker = W.ModuleName("bestiary"), corner = true, duration = 5, tone = "gold", kind = "bestiaryMilestone",
		kindName = L.MILESTONE_KIND, hint = id and L.OPEN_CARD or nil, onClick = function() ns.Open(id) end })
end

-- A line under a creature's name (Wanderer's label, the game's tooltip): killed ×12, or never met. Never in a
-- dungeon or a raid (the game hides who they are there), and asked for.
function ns.NoteFor(guid)
	local settings = Settings()
	if not (settings and settings.enabled and settings.tooltip) then return nil end
	if Clean(U.Safe(IsInInstance)) then return nil end
	local id = U.NpcID(guid)
	if not (id and ns.Known(id)) then return nil end
	local db = ns.Journal()
	local kills = db.kills[id]
	if kills then return Skin.Colorize(L.NOTE_KILLED:format(U.Thousands(kills)), "kicker") end
	if not db.seen[id] then return Skin.Colorize(L.NOTE_NEW, "gold") end
	return Skin.Colorize(L.NOTE_MET, "muted")
end

local function GameTooltipNote()
	if not (TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit) then return end
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip, data)
		if tooltip ~= GameTooltip then return end
		local line = ns.NoteFor(type(data) == "table" and Clean(data.guid) or nil)
		if line then tooltip:AddLine(line) end
	end)
end

-- Init ---------------------------------------------------------------------------------------------------------

BINDING_HEADER_WANDERERBESTIARY = "Wanderer: " .. W.ModuleName("bestiary")
BINDING_NAME_WANDERERBESTIARY_TOGGLE = L.TITLE
-- (the key does nothing before Init has passed Wanderer's API check)
function WandererBestiary_Toggle() if ns.ready then ns.Toggle() end end

function ns.Init()
	if not (W and W.RegisterModule) then return end
	W.RegisterModule({
		key = "bestiary",
		addon = ADDON,
		slash = "/wbestiary",
		title = W.ModuleName("bestiary"),
		news = L.NEWS_LINES,
		defaults = { enabled = true, track = true, notify = true, milestones = true, surprise = true, tooltip = true },
		launcher = { label = L.TITLE, open = function() ns.Toggle() end },
		refresh = function()
			ns.ListenAsSet()
			if not On() then
				if window then window:Hide() end
				ns.HideCard()
			end
			Draw()
		end,
		options = function(o)
			local enabled = o.Checkbox("bestiary", "enabled", L.MODULE_SWITCH:format(W.ModuleName("bestiary")), L.ENABLE_DESC, function() ns.ListenAsSet() end)
			local on = o.IsOn("bestiary", "enabled")
			o.Under(o.Button(L.TITLE, L.OPEN, L.OPEN_DESC, function()
				o.CloseSettings()
				ns.Open()
			end), enabled, on)
			o.Under(o.Checkbox("bestiary", "track", L.TRACK, L.TRACK_DESC, function() ns.ListenAsSet() end), enabled, on)
			o.Under(o.Checkbox("bestiary", "notify", L.NOTIFY, L.NOTIFY_DESC), enabled, on)
			o.Under(o.Checkbox("bestiary", "milestones", L.MILESTONES, L.MILESTONES_DESC), enabled, on)
			o.Under(o.Checkbox("bestiary", "tooltip", L.TOOLTIP, L.TOOLTIP_DESC), enabled, on)
			o.Under(o.Checkbox("bestiary", "surprise", L.SURPRISE, L.SURPRISE_DESC, function() Draw() end), enabled, on)
		end,
	})
	SLASH_WANDERERBESTIARY1 = "/wbestiary"
	SlashCmdList.WANDERERBESTIARY = function() ns.Toggle() end
	ns.ListenAsSet()
	ns.OnChanged(Draw)
	-- (its line under a creature's name: Wanderer's label, the game's tooltip)
	W.UnitNote(ns.NoteFor)
	GameTooltipNote()
	-- For the other addons (the Quests module's sheet, the Maps module's atlas): a creature's card beside their window.
	-- (Bestiary off: nothing known, no habitat, no name, no portrait; Show says it is off)
	WandererBestiary = {
		IsOn = function() return On() end,
		Known = function(id) return On() and ns.Known(id) or false end,
		-- (where it lives, point by point, for the Maps module's atlas: { { map, points = { { x, y } } } }; the surprise kept)
		Habitat = function(id)
			if not On() then return {} end
			local creature = ns.Creature(id)
			if not creature then return {} end
			local db = ns.Journal()
			if ns.Hidden(creature, (db.seen[id] or db.kills[id]) and true or false) then return {} end
			return ns.Habitat(id)
		end,
		-- (the rares of a map, for the atlas: { { id, name, level, met, points } }; those the surprise keeps left out)
		Rares = function(map)
			local rares = {}
			if not (On() and map) then return rares end
			local db = ns.Journal()
			for _, rare in ipairs(ns.RaresOf(map)) do
				local creature = rare.creature
				local met = (db.seen[creature.id] or db.kills[creature.id]) and true or false
				if not ns.Hidden(creature, met) then
					rares[#rares + 1] = { id = creature.id, name = met and creature.name or L.UNKNOWN_NAME, level = ns.Levels(creature),
						met = met, points = rare.points }
				end
			end
			return rares
		end,
		-- (its name once met, "???" before; its portrait on a texture: false when it cannot be drawn)
		Name = function(id)
			if not On() then return nil end
			local creature = ns.Creature(id)
			if not creature then return nil end
			local db = ns.Journal()
			return (db.seen[id] or db.kills[id]) and creature.name or L.UNKNOWN_NAME
		end,
		Portrait = function(texture, id)
			if not On() then return false end
			local db = ns.Journal()
			return (db.seen[id] or db.kills[id]) and ns.Portrait(texture, ns.Creature(id)) or false
		end,
		Show = function(id, beside)
			if not On() then
				SayOff()
				return false
			end
			return ns.ShowCard(id, beside) or false
		end,
		Hide = function(beside) if ns.CardOwner() == beside then ns.HideCard() end end,
		Shown = function(beside) return ns.CardOwner() == beside and ns.CardShown() or nil end,
		Toggle = function() ns.Toggle() end,
	}
	ns.ready = true
end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
