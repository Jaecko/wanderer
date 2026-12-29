local ADDON, ns = ...
local L = ns.L

-- The groups' window, laid as the family's other great windows (Mail): in the heading, how many groups want you; four pages
-- (dungeons, raids, quests and zones, the run book). On top, your role: three great tiles, the one chosen in gold,
-- each with how many groups have a place for it. On the left the places, each a line over its loading screen (those at your
-- level, or coming soon when there is none; the rest, greyed above you, behind "All dungeons") under their search. On the right the place
-- chosen: its banner (its loading screen, cut, never stretched, fading into the dark, its name in gold, its levels, its groups
-- and how many want you), then its views: its groups, its bosses and their loot, its quests (Place.lua). The groups: a card
-- each, five round places (a member: the class's crest ringed in its color, the role in a medallion, the name under it, the
-- leader crowned; free: dotted, the role missing; free for your role: ringed in gold, "You?"), the leader, the comment and
-- language, the bosses already down, and Join (a private message ready to send, sent by you; then written, answered). Then the
-- players alone, a line each, unfolded for their comment, with Invite. At the foot: the languages, Refresh and how old the
-- results are, your listing. Nothing moves but the banner's picture, fading in when the place changes.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local FIRST_W, FIRST_H = 1100, 760 -- (its size at first, the family's; the size you give it is kept for this character)
local LEAST_W, GREATEST_W, GREATEST_H = 940, 1700, 1100
local LEAST_LIST = 160 -- (the least height of the list: a title and a card)
local ROLE_SIZE = 40
local GAP = 12 -- (between the window's great pieces)
local BANNER_ART = 0.72 -- (the share of the banner's width the picture takes, on the right)
local TILE_GAP, TILE_LEAST, SEARCH_H, VIEWS_H = 6, 52, 24, 30 -- (a place's line: a name over its counts)
local CARD_GAP, CARD_LEAST = 8, 600 -- (a card's least width: more width, more cards a line)
-- A card's height: a little more for larger words.
local function CardHeight() return 118 + math.floor(40 * (math.max(1, Skin.TextScale()) - 1) + 0.5) end
local FACE, SLOT_W, DOTS = 46, 76, 16 -- (a member's round face; a place's column, its name under it; a free place's dots)
local SOLO_H, SOLO_MORE, HEAD_H, NOTE_H = 30, 28, 36, 28
local TALK_H = 46 -- (an ad of the chat, a candidate: two lines)
local AGE_W, AGE_LEAST, FOOT_H = 260, 150, (Skin.BUTTON or { main = 36 }).main -- (the age's room beside your listing; its least; a line of the foot, as tall as "Sign up")
local DARK = Skin.Tint({ 0.05, 0.04, 0.03 }, { 0.027, 0.098, 0.106 })
local DISC = Skin.Tint({ 0.06, 0.05, 0.04 }, { 0.027, 0.098, 0.106 }) -- (a face's round ground)
-- (the leader's crown: the game's sign, else its old one)
local CROWN, CROWN_FILE = "groupfinder-icon-leader", "Interface\\GroupFrame\\UI-Group-LeaderIcon"
-- (the first two: Wanderer's shared words; the carnet is the run book's page, Carnet.lua, access the ways in, AccessPage.lua:
-- no group search runs on either)
local PAGES = { { "dungeons", "DUNGEONS" }, { "raids", "RAIDS" }, { "quests", "TAB_QUESTS" }, { "carnet", "TAB_BOOK" }, { "access", "TAB_ACCESS" } }
-- The pages with an area of their own (the run book, the ways in), in the place of the search's pieces.
local function Areas() return { carnet = ns.Carnet, access = ns.AccessPage } end
local function OwnArea(key) return Areas()[key] end
local ICON = { TANK = "groupfinder-icon-role-large-tank", HEALER = "groupfinder-icon-role-large-heal", DAMAGER = "groupfinder-icon-role-large-dps" }
local MICRO = { TANK = "groupfinder-icon-role-micro-tank", HEALER = "groupfinder-icon-role-micro-heal", DAMAGER = "groupfinder-icon-role-micro-dps" }
-- (a game without the group finder's signs: the old icons of the same roles)
local ROLE_FALLBACK = { TANK = "Interface\\Icons\\Ability_Defend", HEALER = "Interface\\Icons\\Spell_Holy_Heal", DAMAGER = "Interface\\Icons\\INV_Sword_04" }
local WHITE = "Interface\\Buttons\\WHITE8X8"

local window, tabs, roleButtons, placeList, placeBar, banner, views, tiles, list, bar, ageText, refreshButton, languageButton, mineText, signUp, languageCard, empty
local guildButton -- (with the Guilds module: the members online at the chosen place's levels)
local filterButton, showAllButton, filterCard, gameWindow, footRule
local searchParts, searchStates = {}, {} -- what the group search pages show and the carnet page hides (always there / drawn by their page)
local tileW, tileH, listW, listH, bannerH = 240, TILE_LEAST, 100, 256, 124
local tileCount, perLine, footLines, drawnSig = 6, 1, 1, nil -- (the places' lines, the cards a line, the foot's lines; what the last drawing was made for)
local inLayout = false
local filter
local query = "" -- (what is searched among the places, folded: see Util.Fold)
local page = "dungeons"
local chosen = {} -- page -> the place shown
local picked = {} -- page -> the place the player clicked
local tileStart = {} -- page -> the first place shown among the lines
local tileEntries, listEntries = {}, {}
local unfolded = {} -- a player alone's listing -> its line unfolded
local listOffset = 0
local view = "groups" -- (what is shown of the place chosen: "groups", "bosses" or "quests", see Views)
local cards, solos, heads, talks = {}, {}, {}, {}

local function Category() return ns.CATEGORIES[page] end
function ns.RoleWord(role) return L["ROLE_" .. (role or "DAMAGER")] end

-- Pieces ----------------------------------------------------------------------------------------------------------

-- A role's sign on a texture: the game's group finder one, else the old icon cut round.
local function RoleIcon(texture, role)
	if ns.SetAtlas(texture, ICON[role]) then return end
	texture:SetTexture(ROLE_FALLBACK[role])
	texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

-- A role's sign inside words.
local function RoleMarkup(role, size)
	local atlas = (U.HasAtlas(MICRO[role]) and MICRO[role]) or (U.HasAtlas(ICON[role]) and ICON[role])
	if atlas then return ("|A:%s:%d:%d|a"):format(atlas, size, size) end
	return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t"):format(ROLE_FALLBACK[role], size, size)
end

-- A round ground (a ring when something smaller lies on it).
local function Disc(owner, size, layer, sublevel)
	local disc = owner:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel)
	disc:SetSize(size, size)
	disc:SetTexture(WHITE)
	Skin.RoundMask(owner, disc)
	return disc
end

-- A frame of two pixels around owner (its pieces shown together).
local function Frame2(owner)
	local lines = {}
	for index, points in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
		local line = owner:CreateTexture(nil, "OVERLAY")
		line:SetPoint(points[1])
		line:SetPoint(points[2])
		if index <= 2 then line:SetHeight(2) else line:SetWidth(2) end
		line:SetColorTexture(Skin.RGB("gold", 1))
		lines[index] = line
	end
	function lines.Show(on) for _, line in ipairs(lines) do line:SetShown(on and true or false) end end
	return lines
end

-- A name in its class's color (the kit's), or the word for a name the game does not give.
local function ClassName(name, class) return name and U.ClassName(name, class) or L.UNKNOWN_NAME end

-- A class's name in its color (a member whose name the game does not give).
local function ClassWord(class)
	local names = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
	local word = type(names) == "table" and class and names[class]
	if type(word) ~= "string" then return nil end
	local r, g, b = U.ClassColor(class)
	return r and U.Colorize(word, r, g, b) or word
end

-- A row's class sign, small (hidden when the class is not known).
local function RowClass(texture, class)
	texture:SetShown(class ~= nil and ns.SetAtlas(texture, "groupfinder-icon-class-" .. class:lower()))
end

-- "Invite" or "Invited", as wide as the longer of the two: what stands beside the button never moves.
local function InviteLabel(button, invited)
	button:SetLabel(invited and L.INVITE or L.INVITED)
	local other = button:GetWidth()
	button:SetLabel(invited and L.INVITED or L.INVITE)
	button:SetWidth(math.max(other, button:GetWidth()))
end

-- A button greyed for a reason still tells it (under the mouse, and where a controller can stop).
local function SaysWhy(button)
	button:SetMotionScriptsWhileDisabled(true)
	button.padTip = true
end

-- "3 groups, 1 player alone".
local function CountLine(bucket)
	return L.COUNT_LINE:format(U.Plural(bucket and #bucket.groups or 0, L.GROUPS_COUNT_ONE, L.GROUPS_COUNT),
		U.Plural(bucket and #bucket.solos or 0, L.SOLOS_COUNT_ONE, L.SOLOS_COUNT))
end

-- "Where?": a small button that asks the game (a /who on the name) when clicked, the answer said in words beside the name.
local function WhereButton(parent)
	return Skin.SmallButton(parent, L.WHERE, function(self)
		if not (self.who and ns.Locate(self.who)) then Skin.Play("refuse") end
	end, L.WHERE_TIP, 22)
end

-- The button shown while a question can be asked of this name (hidden once answered, or while it is asked); the
-- answer's words, or nil. short: without the level, said beside them.
local function FillWhere(button, name, short)
	local found, asking = nil, false
	if name then found, asking = ns.Located(name) end
	button.who = name
	button:SetShown(name ~= nil and ns.CanLocate() and not asking and not (found and not found.miss))
	button:SetEnabled(not ns.Locating())
	return name and ns.WhereWords(name, short) or nil
end

-- Each role's places, briefly: a raid's (too many to draw one by one), a player alone's roles.
local function Places(entry)
	local parts = {}
	local size = entry.solo and 18 or 26
	if entry.solo then
		for _, role in ipairs(ns.ROLES) do
			if entry.offers and entry.offers[role] then parts[#parts + 1] = RoleMarkup(role, size) end
		end
		return table.concat(parts, " ")
	end
	if not entry.taken then return Skin.Colorize("?", "muted") end
	for _, role in ipairs(ns.ROLES) do
		local taken, free = entry.taken[role] or 0, entry.free[role]
		local words = free and (taken .. "/" .. (taken + free)) or tostring(taken)
		parts[#parts + 1] = RoleMarkup(role, size) .. " " .. Skin.Colorize(words, free and free > 0 and "good" or "muted")
	end
	if (entry.unknown or 0) > 0 then parts[#parts + 1] = Skin.Colorize("?" .. entry.unknown, "warn") end
	return table.concat(parts, "   ")
end

local function PlacesTip(entry)
	if entry.solo then
		local words = {}
		for _, role in ipairs(ns.ROLES) do
			if entry.offers and entry.offers[role] then words[#words + 1] = ns.RoleWord(role) end
		end
		return #words > 0 and L.OFFERS:format(table.concat(words, ", ")) or L.OFFERS_UNKNOWN
	end
	if not entry.taken then return L.PLACES_UNKNOWN end
	local lines = {}
	for _, role in ipairs(ns.ROLES) do
		local free = entry.free[role]
		lines[#lines + 1] = free and L.PLACES_LINE:format(ns.RoleWord(role), entry.taken[role] or 0, free)
			or L.PLACES_LINE_TAKEN:format(ns.RoleWord(role), entry.taken[role] or 0)
	end
	if (entry.unknown or 0) > 0 then lines[#lines + 1] = L.PLACES_NO_ROLE:format(entry.unknown) end
	return table.concat(lines, "\n")
end

-- The groups of a place with a free place for a role.
function ns.Needing(bucket, role)
	local count = 0
	for _, entry in ipairs(bucket and bucket.groups or {}) do
		if entry.free and (entry.free[role] or 0) > 0 then count = count + 1 end
	end
	return count
end

-- A small group's places one by one (nil: a raid's, or places the game does not give): the members by role, in
-- their class's color when known, those whose role is not said, then the free places (yours first).
local function Slots(entry, role, size)
	if not entry.taken then return nil end
	local roster, used, places = entry.roster or {}, {}, {}
	local function Member(kind, wanted)
		for index, member in ipairs(roster) do
			if not used[index] and member.role == wanted then
				used[index] = true
				return { kind = kind, role = kind == "taken" and wanted or nil, class = member.class, name = member.name, leader = member.leader }
			end
		end
		return { kind = kind, role = kind == "taken" and wanted or nil }
	end
	for _, each in ipairs(ns.ROLES) do
		for _ = 1, entry.taken[each] or 0 do places[#places + 1] = Member("taken", each) end
	end
	for _ = 1, entry.unknown or 0 do places[#places + 1] = Member("unknown", "NONE") end
	if (entry.free[role] or 0) > 0 then
		for _ = 1, entry.free[role] do places[#places + 1] = { kind = "mine", role = role } end
	end
	for _, each in ipairs(ns.ROLES) do
		if each ~= role then
			for _ = 1, entry.free[each] or 0 do places[#places + 1] = { kind = "free", role = each } end
		end
	end
	if (size or 0) > 5 then return nil end
	-- (a member whose role is not said fills one of the places the game still counts free: the last ones go)
	while #places > 5 and places[#places].kind == "free" do table.remove(places) end
	if #places > 5 then return nil end
	-- (a place the game counts for no role: empty all the same)
	while #places < math.max(size or 0, entry.members or 0) do places[#places + 1] = { kind = "free" } end
	return places
end
ns.Slots = Slots -- (tests)

-- The role ----------------------------------------------------------------------------------------------------------

-- A great tile: the role's sign in a round, its name, how many groups have a free place for it.
local function RoleButton(parent, role)
	local box = Skin.StatBox(parent, function()
		ns.Role(role)
		ns.Draw()
	end)
	box.role = role
	box.caps:Hide()
	local function Round(size, layer, sublevel)
		local disc = Disc(box, size, layer, sublevel)
		disc:SetPoint("CENTER", box, "LEFT", 14 + ROLE_SIZE / 2, 0)
		return disc
	end
	box.ring = Round(ROLE_SIZE + 6, "BORDER", 1)
	box.hole = Round(ROLE_SIZE + 2, "BORDER", 2)
	box.hole:SetVertexColor(DISC[1], DISC[2], DISC[3], 1)
	box.icon = Round(ROLE_SIZE, "ARTWORK")
	RoleIcon(box.icon, role)
	-- (chosen: a small gold disc with the kit's check, at the sign's lower right, as the game's role buttons)
	box.tick = Disc(box, 16, "OVERLAY", 1)
	box.tick:SetPoint("CENTER", box.icon, "CENTER", ROLE_SIZE * 0.38, -ROLE_SIZE * 0.38)
	box.tick:SetVertexColor(Skin.RGB("gold", 1))
	box.check = Skin.Glyph(box, "check", 11, "OVERLAY")
	box.check:SetDrawLayer("OVERLAY", 2)
	box.check:SetPoint("CENTER", box.tick, "CENTER")
	box.check:SetVertexColor(0.1, 0.07, 0)
	box.value:ClearAllPoints()
	box.value:SetPoint("BOTTOMLEFT", box, "LEFT", ROLE_SIZE + 28, 0)
	box.value:SetPoint("RIGHT", box, "RIGHT", -10, 0)
	box.value:SetWordWrap(false)
	box.line:ClearAllPoints()
	box.line:SetPoint("TOPLEFT", box, "LEFT", ROLE_SIZE + 28, -3)
	box.line:SetPoint("RIGHT", box, "RIGHT", -10, 0)
	box.line:SetWordWrap(false)
	function box:Draw(on, words, some)
		self:Set("", ns.RoleWord(self.role), words, on and "gold" or "text")
		self.line:SetTextColor(Skin.RGB(some and "good" or "muted"))
		self:SetChosen(on)
		if on then self.ring:SetVertexColor(Skin.RGB("gold", 1)) else self.ring:SetVertexColor(1, 1, 1, 0.14) end
		self.icon:SetDesaturated(not on)
		self.icon:SetAlpha(on and 1 or 0.7)
		self.tick:SetShown(on)
		self.check:SetShown(on)
	end
	Skin.Tooltip(box.button, function() return { ns.RoleWord(role), L.MY_ROLE_DESC } end)
	return box
end

local function RoleHeight()
	local box = roleButtons.TANK
	return math.max(ROLE_SIZE + 20, Skin.LineHeight(box.value) + Skin.LineHeight(box.line) + 22)
end

-- The groups of this page's places of yours (ns.Yours) with a free place for a role, each once (a group may be listed for
-- several places); nil when nothing was searched, or when no place here is of your level: nothing is said then.
local function PageNeeding(role)
	local snapshot = ns.Snapshot(Category())
	local mine = ns.Yours(Category())
	if not snapshot or not mine[1] or ns.Where(mine[1]) == "other" then return nil end
	local seen, count = {}, 0
	for _, activity in ipairs(mine) do
		local bucket = snapshot.byActivity[activity.id]
		for _, entry in ipairs(bucket and bucket.groups or {}) do
			if not seen[entry.id] and entry.free and (entry.free[role] or 0) > 0 then seen[entry.id], count = true, count + 1 end
		end
	end
	return count
end

local function DrawRoles()
	local role = ns.Role()
	for key, box in pairs(roleButtons) do
		local count = PageNeeding(key)
		box:Draw(key == role, count == nil and "" or count == 0 and L.ROLE_WANTED_NONE or U.Plural(count, L.ROLE_WANTED_ONE, L.ROLE_WANTED), (count or 0) > 0)
	end
end

-- The heading: how many groups want you; a page with an area of its own, its name.
local function DrawHeading()
	if OwnArea(page) then return window.title:SetText(page == "carnet" and L.TAB_BOOK or L.TAB_ACCESS) end
	local count = PageNeeding(ns.Role()) or 0
	window.title:SetText(count > 0 and U.Plural(count, L.BANNER_WANT_ONE, L.BANNER_WANT) or L.HEAD_FIND)
end

-- The places, a line each over its picture ---------------------------------------------------------------------------------------------

local function Tile(index)
	if tiles[index] then return tiles[index] end
	local tile = CreateFrame("Button", nil, placeList)
	tile:SetSize(tileW, tileH)
	tile.ground = tile:CreateTexture(nil, "BACKGROUND")
	tile.ground:SetAllPoints()
	tile.ground:SetColorTexture(DARK[1], DARK[2], DARK[3], 1)
	-- (its picture on the right, fading into the dark under the words)
	tile.art = tile:CreateTexture(nil, "BORDER")
	tile.art:SetPoint("TOPRIGHT", -1, -1)
	tile.art:SetPoint("BOTTOMRIGHT", -1, 1)
	tile.shade = tile:CreateTexture(nil, "ARTWORK")
	tile.shade:SetAllPoints(tile.art)
	tile.shade:SetColorTexture(1, 1, 1, 1)
	tile.shade:SetGradient("HORIZONTAL", CreateColor(DARK[1], DARK[2], DARK[3], 1), CreateColor(DARK[1], DARK[2], DARK[3], 0.25))
	tile.edges = Skin.Edges(tile, 1, 1, 1, 0.1)
	tile.gold = Frame2(tile)
	local hover = tile:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	-- (its name; under it who wants you, and at the right "Soon" and its levels)
	tile.name = Skin.Text(tile, "GameFontNormal", "text")
	tile.name:SetPoint("BOTTOMLEFT", tile, "LEFT", 10, 1)
	tile.name:SetPoint("RIGHT", tile, "RIGHT", -8, 0)
	tile.name:SetJustifyH("LEFT")
	tile.name:SetWordWrap(false)
	tile.levels = Skin.Chip(tile)
	tile.levels:SetPoint("RIGHT", tile, "BOTTOMRIGHT", -6, 14)
	tile.chip = Skin.Chip(tile)
	tile.chip:SetPoint("RIGHT", tile.levels, "LEFT", -4, 0)
	tile.want = Skin.Text(tile, "GameTooltipTextSmall", "good")
	tile.want:SetPoint("TOPLEFT", tile, "LEFT", 10, -4)
	tile.want:SetJustifyH("LEFT")
	tile.want:SetWordWrap(false)
	-- (the "All" line: its words in the middle)
	tile.middle = Skin.Text(tile, "GameFontNormal", "gold")
	tile.middle:SetPoint("LEFT", tile, "LEFT", 8, 0)
	tile.middle:SetPoint("RIGHT", tile, "RIGHT", -8, 0)
	tile.middle:SetJustifyH("CENTER")
	tile:SetScript("OnClick", function(self)
		Skin.Play("mark")
		if self.run then self.run() end
	end)
	Skin.Tooltip(tile, function(self) return self.tip end)
	tiles[index] = tile
	return tile
end

-- The lines one under the other, each as wide as the column (laid again as the window is).
local function PlaceTiles()
	for index = 1, tileCount do
		local tile = Tile(index)
		tile:SetSize(tileW, tileH)
		tile.art:SetWidth(math.floor(tileW * 0.66))
		tile:ClearAllPoints()
		tile:SetPoint("TOPLEFT", placeList, "TOPLEFT", 0, -(index - 1) * (tileH + TILE_GAP))
	end
end

-- A place found by the search: its name; for quests and zones, what its listings say too.
local function Found(activity)
	if U.Matches(activity.name, query, true) then return true end
	if page ~= "quests" then return false end
	local snapshot = ns.Snapshot(Category())
	local bucket = snapshot and snapshot.byActivity[activity.id]
	for _, entries in ipairs(bucket and { bucket.groups, bucket.solos } or {}) do
		for _, entry in ipairs(entries) do
			if U.Matches(entry.comment, query, true) then return true end
		end
	end
	return false
end

-- The places of this page for the lines: yours (ns.Yours), or all of them; while searching, those found among all of them.
local function BuildTiles()
	wipe(tileEntries)
	local level = ns.Level()
	local mine, all = ns.Yours(Category())
	-- The place clicked; before any click, at your level the one with the most groups, else the first one offered.
	chosen[page] = picked[page] and ns.Activity(picked[page]) and picked[page] or nil
	if not chosen[page] then
		local snapshot = ns.Snapshot(Category())
		local best, most = nil, -1
		for _, activity in ipairs(mine) do
			local bucket = snapshot and snapshot.byActivity[activity.id]
			local count = bucket and #bucket.groups or 0
			if count > most then best, most = activity, count end
		end
		chosen[page] = best and best.id or nil
	end
	local searching = query ~= ""
	local showAll = ns.DB().unfolded and true or #mine == #all
	local places = {}
	if searching then
		for _, activity in ipairs(all) do
			if Found(activity) then places[#places + 1] = activity end
		end
		-- (only one place found: it is the one shown)
		if #places == 1 then chosen[page] = places[1].id end
	else
		for _, activity in ipairs(showAll and all or mine) do places[#places + 1] = activity end
		-- (a place chosen among all of them stays in sight, first, once back to yours)
		local inside = false
		for _, activity in ipairs(places) do inside = inside or activity.id == chosen[page] end
		if not inside and chosen[page] and ns.Activity(chosen[page]) then table.insert(places, 1, ns.Activity(chosen[page])) end
	end
	local toggle = not searching and #all > #mine
	local per = toggle and tileCount - 1 or tileCount
	local first = math.max(1, math.min(tileStart[page] or 1, #places - per + 1))
	tileStart[page] = first
	for index = first, math.min(#places, first + per - 1) do
		tileEntries[#tileEntries + 1] = { activity = places[index], where = ns.Where(places[index], level) }
	end
	if toggle then tileEntries[#tileEntries + 1] = { toggle = true, all = not showAll, count = #all } end
	return #places, first, per, #all
end

local function DrawTiles()
	local count, first, per, total = BuildTiles()
	local snapshot = ns.Snapshot(Category())
	local role = ns.Role()
	for index = tileCount + 1, #tiles do tiles[index]:Hide() end
	for index = 1, tileCount do
		local entry, tile = tileEntries[index], Tile(index)
		tile:SetShown(entry ~= nil)
		if entry and entry.toggle then
			Skin.PlaceArt(tile.art, { category = Category() }, tileW * 0.66 / (tileH - 2))
			tile.art:SetDesaturated(true)
			tile.art:SetAlpha(0.2)
			tile.name:SetText("")
			tile.levels:Set(nil)
			tile.want:SetText("")
			tile.chip:Set(nil)
			tile.gold.Show(false)
			tile.middle:SetText(entry.all and L["ALL_" .. page:upper()]:format(entry.count) or L.AT_LEVEL)
			tile.tip = entry.all and L.UNFOLD_DESC or L.FOLD_DESC
			tile.run = function()
				ns.DB().unfolded = entry.all or nil
				tileStart[page] = 1
				ns.Draw()
			end
		elseif entry then
			local activity = entry.activity
			local bucket = snapshot and snapshot.byActivity[activity.id]
			local groups = bucket and #bucket.groups or 0
			local need = snapshot and ns.Needing(bucket, role) or 0
			local above = activity.low > ns.Level()
			Skin.PlaceArt(tile.art, activity, tileW * 0.66 / (tileH - 2))
			tile.art:SetDesaturated(above)
			tile.art:SetAlpha(above and 0.45 or 1)
			tile.middle:SetText("")
			tile.name:SetText(activity.name)
			local isChosen = activity.id == chosen[page]
			tile.name:SetTextColor(Skin.RGB(isChosen and "gold" or above and "muted" or "text"))
			tile.levels:Set(ns.Levels(activity), "grey")
			if need > 0 then tile.want:SetText(Skin.Colorize(U.Plural(need, L.WANT_YOU_ONE, L.WANT_YOU), "good"))
			elseif groups > 0 then tile.want:SetText(Skin.Colorize(U.Plural(groups, L.GROUPS_COUNT_ONE, L.GROUPS_COUNT), "soft"))
			else tile.want:SetText("") end
			tile.chip:Set(entry.where == "soon" and L.SOON or nil, "grey")
			tile.want:SetWidth(math.max(40, tileW - 24 - tile.levels:GetWidth() - (tile.chip:IsShown() and tile.chip:GetWidth() + 4 or 0)))
			tile.gold.Show(isChosen)
			local tip = { activity.name, L.LEVELS_LINE:format(ns.Levels(activity)) }
			if ns.Age(snapshot, activity.id) then
				tip[#tip + 1] = CountLine(bucket)
				if need > 0 then tip[#tip + 1] = (need == 1 and L.NEED_LINE_ONE or L.NEED_LINE):format(need, ns.RoleWord(role)) end
			else
				tip[#tip + 1] = L.NOT_SEARCHED
			end
			tile.tip = tip
			tile.run = function()
				picked[page], chosen[page] = activity.id, activity.id
				listOffset = 0
				ns.Draw()
			end
		end
	end
	placeBar:Set(count, per, first - 1)
	empty.noPlaces:SetText(total == 0 and L.NO_PLACES or L.NOTHING_FOUND)
	empty.noPlaces:SetShown(count == 0)
end

local function ScrollTiles(first)
	if first == (tileStart[page] or 1) then return end
	tileStart[page] = math.max(1, first)
	DrawTiles()
end

-- The place chosen, as a banner ---------------------------------------------------------------------------------------

-- Its loading screen on the right (in a frame of its own, faded in when the place changes), fading into a dark
-- ground on the left and at its foot, where its words lie. Banner:Fit(width, height) lays it for a size.
local function Banner()
	local frame = CreateFrame("Frame", nil, window)
	frame:SetSize(100, 124)
	frame.ground = frame:CreateTexture(nil, "BACKGROUND")
	frame.ground:SetAllPoints()
	frame.ground:SetColorTexture(DARK[1], DARK[2], DARK[3], 1)
	frame.stone = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	frame.stone:SetAllPoints()
	ns.Stone(frame.stone, 0.25)
	frame.scene = CreateFrame("Frame", nil, frame)
	frame.scene:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
	frame.scene:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
	frame.scene:SetWidth(100)
	frame.art = frame.scene:CreateTexture(nil, "ARTWORK")
	frame.art:SetAllPoints()
	-- (the words and the fades above the picture, whatever its fading)
	local front = CreateFrame("Frame", nil, frame)
	front:SetAllPoints()
	front:SetFrameLevel(frame.scene:GetFrameLevel() + 2)
	frame.front = front
	local left = front:CreateTexture(nil, "BACKGROUND")
	left:SetPoint("TOPLEFT", frame.scene, "TOPLEFT")
	left:SetPoint("BOTTOMLEFT", frame.scene, "BOTTOMLEFT")
	frame.fadeLeft = left
	left:SetColorTexture(1, 1, 1, 1)
	left:SetGradient("HORIZONTAL", CreateColor(DARK[1], DARK[2], DARK[3], 1), CreateColor(DARK[1], DARK[2], DARK[3], 0))
	local foot = front:CreateTexture(nil, "BACKGROUND", nil, 1)
	foot:SetPoint("BOTTOMLEFT", frame.scene, "BOTTOMLEFT")
	foot:SetPoint("BOTTOMRIGHT", frame.scene, "BOTTOMRIGHT")
	frame.fadeFoot = foot
	foot:SetColorTexture(1, 1, 1, 1)
	foot:SetGradient("VERTICAL", CreateColor(DARK[1], DARK[2], DARK[3], 0.9), CreateColor(DARK[1], DARK[2], DARK[3], 0))
	Skin.Edges(front, Skin.RGB("gold", 0.45))
	frame.name = Skin.Text(front, "GameFontNormalHuge", "gold")
	frame.name:SetPoint("TOPLEFT", front, "TOPLEFT", 20, -14)
	if frame.name.SetWordWrap then frame.name:SetWordWrap(false) end
	frame.levels = Skin.Text(front, "GameFontNormal", "text")
	frame.levels:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -5)
	frame.count = Skin.Text(front, "GameTooltipText", "soft")
	frame.count:SetPoint("TOPLEFT", frame.levels, "BOTTOMLEFT", 0, -3)
	frame.want = Skin.Text(front, "GameFontNormalLarge", "good")
	frame.want:SetPoint("BOTTOMLEFT", front, "BOTTOMLEFT", 20, 10)
	frame.chip = Skin.Chip(front)
	frame.chip:SetPoint("TOPRIGHT", front, "TOPRIGHT", -12, -12)
	frame.access = ns.Access.Build(front)
	-- (the way to its entrance, whether you join a group or not)
	frame.door = Skin.DoorButton(front, 24)
	frame.door:SetPoint("BOTTOMRIGHT", front, "BOTTOMRIGHT", -12, 9)
	-- (the height its words need: never one over another, whatever the size of the words)
	function frame:Need()
		local function Line(words, least) return math.max(least, words:GetHeight() or 0) end
		return 14 + Line(self.name, 26) + 5 + Line(self.levels, 14) + 3 + Line(self.count, 14) + 6 + Line(self.want, 20) + 10
	end
	function frame:Fit(width, height)
		self:SetSize(width, height)
		self.artW = math.floor(width * BANNER_ART)
		self.scene:SetWidth(self.artW)
		self.fadeLeft:SetWidth(math.floor(self.artW * 0.4))
		self.fadeFoot:SetHeight(math.floor(height * 0.45))
		-- (as far as the "Soon" at its right)
		self.name:SetWidth(width - 40 - 90)
	end
	return frame
end

local function DrawBanner()
	local activity = chosen[page] and ns.Activity(chosen[page])
	local snapshot = ns.Snapshot(Category())
	local key = activity and activity.id or page
	if banner.key ~= key then
		banner.key = key
		Skin.FadeIn(banner.scene)
	end
	banner.access:Draw(activity)
	banner.door:For(activity and ns.Loot.Area(activity.map))
	Skin.PlaceArt(banner.art, activity or { category = Category() }, banner.artW / (bannerH - 2))
	if not activity then
		banner.art:SetAlpha(0.5)
		banner.name:SetText("")
		banner.levels:SetText("")
		banner.count:SetText("")
		banner.want:SetText("")
		banner.chip:Set(nil)
		return
	end
	local above = activity.low > ns.Level()
	banner.art:SetDesaturated(above)
	banner.art:SetAlpha(above and 0.6 or 1)
	-- (a long name in smaller words rather than cut)
	banner.name:SetFontObject(Skin.FontFor("GameFontNormalHuge"))
	banner.name:SetText(activity.name)
	if banner.name:IsTruncated() then banner.name:SetFontObject(Skin.FontFor("GameFontNormalLarge")) end
	local levels = L.LEVELS_LINE:format(ns.Levels(activity))
	if (activity.size or 0) > 0 then levels = levels .. "      " .. L.SIZE_LINE:format(activity.size) end
	banner.levels:SetText(levels)
	local bucket = snapshot and snapshot.byActivity[activity.id]
	banner.count:SetText(ns.Age(snapshot, activity.id) and CountLine(bucket) or "")
	local role = ns.Role()
	local need = snapshot and ns.Needing(bucket, role) or 0
	banner.want:SetText(need > 0 and (RoleMarkup(role, 20) .. " " .. U.Plural(need, L.BANNER_WANT_ONE, L.BANNER_WANT)) or "")
	banner.chip:Set(ns.Where(activity) == "soon" and L.SOON or nil, "grey")
end

-- The groups and the players alone ----------------------------------------------------------------------------------

-- What a group's leader is told when you join: your role and level, for this place (yours to change before Enter).
local function Words(activity)
	return L.WHISPER_WORDS:format(ns.RoleWord(ns.Role()), ns.Level(), activity and activity.name or "")
end

local TALK = { write = "JOIN", written = "WRITTEN", answered = "ANSWERED" }

local function SortGroups(entries, role)
	table.sort(entries, function(a, b)
		local x, y = a.free and (a.free[role] or 0) > 0 or false, b.free and (b.free[role] or 0) > 0 or false
		if x ~= y then return x end
		if a.members ~= b.members then return (a.members or 0) > (b.members or 0) end
		if (a.age or 0) ~= (b.age or 0) then return (a.age or 0) > (b.age or 0) end
		return a.id < b.id
	end)
end

local function SortSolos(entries)
	local level = ns.Level()
	table.sort(entries, function(a, b)
		local x, y = math.abs((a.level or 999) - level), math.abs((b.level or 999) - level)
		if x ~= y then return x < y end
		return a.id < b.id
	end)
end

-- The list under the pictures: your candidates first (when your group is listed), then the groups two cards a line, the players
-- alone, and the ads of the chat for this place. What your filters hide is counted in one line, never cut silently. False
-- before any search (the candidates and the ads are told all the same).
local function BuildList()
	wipe(listEntries)
	local cands = ns.Candidates()
	if #cands > 0 then
		listEntries[#listEntries + 1] = { header = L.CANDIDATES_HEADER:format(#cands) }
		for _, candidate in ipairs(cands) do listEntries[#listEntries + 1] = { talk = { cand = candidate } } end
	end
	local snapshot = ns.Snapshot(Category())
	local searched = ns.Age(snapshot, chosen[page]) ~= nil
	local bucket = searched and chosen[page] and snapshot.byActivity[chosen[page]]
	local groups, alone, shown = {}, {}, {}
	local hidden, count = { group = 0, solo = 0, ad = 0 }, 0
	-- (quests and zones, a place found by a comment only: the listings that say it)
	local activity = chosen[page] and ns.Activity(chosen[page])
	local only = page == "quests" and query ~= "" and activity and not U.Matches(activity.name, query, true) and Found(activity)
	local function Keep(entry, kind, into)
		if only and not U.Matches(entry.comment, query, true) then return end
		if not ns.Hidden(entry, kind) then into[#into + 1] = entry return end
		hidden[kind], count = hidden[kind] + 1, count + 1
	end
	for _, entry in ipairs(bucket and bucket.groups or {}) do Keep(entry, "group", groups) end
	for _, entry in ipairs(bucket and bucket.solos or {}) do Keep(entry, "solo", alone) end
	for _, ad in ipairs(ns.AdsFor(activity)) do Keep(ad, "ad", shown) end
	if count > 0 then listEntries[#listEntries + 1] = { note = L.HIDDEN_BY_FILTERS:format(count), role = "warn" } end
	if searched then
		SortGroups(groups, ns.Role())
		SortSolos(alone)
		listEntries[#listEntries + 1] = { header = L.GROUPS_HEADER:format(#groups) }
		-- (more width, more cards a line)
		for index, group in ipairs(groups) do
			if (index - 1) % perLine == 0 then listEntries[#listEntries + 1] = { cards = {} } end
			local line = listEntries[#listEntries].cards
			line[#line + 1] = group
		end
		if #groups == 0 then listEntries[#listEntries + 1] = { note = hidden.group > 0 and L.GROUPS_FILTERED:format(hidden.group) or L.NO_GROUPS } end
		listEntries[#listEntries + 1] = { header = L.SOLOS_HEADER:format(#alone) }
		for index, entry in ipairs(alone) do
			if (index - 1) % perLine == 0 then listEntries[#listEntries + 1] = { solo = entry } else listEntries[#listEntries].also = entry end
		end
		if #alone == 0 then listEntries[#listEntries + 1] = { note = hidden.solo > 0 and L.SOLOS_FILTERED:format(hidden.solo) or L.NO_SOLOS } end
	elseif #cands + #shown > 0 then
		listEntries[#listEntries + 1] = { note = L.NOT_SEARCHED }
	end
	if #shown > 0 then
		listEntries[#listEntries + 1] = { header = L.ADS_HEADER:format(#shown) }
		for _, ad in ipairs(shown) do listEntries[#listEntries + 1] = { talk = { ad = ad } } end
	end
	return searched
end

local function Height(entry)
	if entry.cards then return CardHeight() + CARD_GAP end
	if entry.solo then return SOLO_H + 4 + ((unfolded[entry.solo.id] or entry.also and unfolded[entry.also.id]) and SOLO_MORE or 0) end
	if entry.talk then return TALK_H + 4 end
	return entry.header and HEAD_H or NOTE_H
end

-- A title of the list: small capitals and a rule fading out after them; a note in quiet words alone.
local function Head(index)
	if heads[index] then return heads[index] end
	local head = CreateFrame("Frame", nil, list)
	head:SetSize(listW, HEAD_H)
	head.title = Skin.Caps(head, "")
	head.title:SetPoint("LEFT", head, "LEFT", 2, -2)
	head.text = Skin.Text(head, "GameTooltipTextSmall", "muted")
	head.text:SetPoint("LEFT", head, "LEFT", 4, 0)
	head.text:SetPoint("RIGHT", head, "RIGHT", -4, 0)
	head.text:SetWordWrap(false)
	head.ornament = head:CreateTexture(nil, "ARTWORK")
	head.ornament:SetPoint("LEFT", head.title, "RIGHT", 12, 0)
	head.ornament:SetPoint("RIGHT", head, "RIGHT", 0, 0)
	head.ornament:SetHeight(1)
	Skin.FadingRule(head.ornament, 0.4)
	function head:Set(words, note, role)
		self:SetWidth(listW)
		self.title:SetText(note and "" or Skin.GameWindows() and words or U.Upper(words))
		self.text:SetText(note and words or "")
		self.text:SetTextColor(Skin.RGB(role or "muted"))
		self.ornament:SetShown(not note)
	end
	heads[index] = head
	return head
end

local function Slot(card, index)
	local slot = CreateFrame("Frame", nil, card)
	slot:SetSize(SLOT_W, FACE + 28)
	slot:SetPoint("TOPLEFT", card, "TOPLEFT", 10 + (index - 1) * SLOT_W, -12)
	-- (its column as wide as the card gives it)
	function slot:Place(width)
		self:SetWidth(width)
		self:SetPoint("TOPLEFT", card, "TOPLEFT", 10 + (index - 1) * width, -12)
		self.name:SetWidth(width - 4)
	end
	local middle = -(FACE / 2 + 6) -- (the face's middle, under the slot's top)
	local function Round(size, layer, sublevel)
		local disc = Disc(slot, size, layer, sublevel)
		disc:SetPoint("CENTER", slot, "TOP", 0, middle)
		return disc
	end
	slot.glow = Round(FACE + 14, "BACKGROUND", 2)
	slot.ring = Round(FACE + 6, "BORDER", 1)
	slot.hole = Round(FACE + 2, "BORDER", 2)
	slot.hole:SetVertexColor(DISC[1], DISC[2], DISC[3], 1)
	slot.face = slot:CreateTexture(nil, "ARTWORK")
	slot.face:SetSize(FACE, FACE)
	slot.face:SetPoint("CENTER", slot, "TOP", 0, middle)
	Skin.RoundMask(slot, slot.face)
	-- (a free place: a ring of dots)
	slot.dots = {}
	for dot = 1, DOTS do
		local piece = slot:CreateTexture(nil, "BORDER", nil, 3)
		piece:SetSize(3, 3)
		piece:SetColorTexture(1, 1, 1, 0.5)
		local angle, radius = (dot - 1) * 2 * math.pi / DOTS, FACE / 2 + 3
		piece:SetPoint("CENTER", slot, "TOP", math.cos(angle) * radius, middle + math.sin(angle) * radius)
		slot.dots[dot] = piece
	end
	-- (a member's role: a small medallion at the face's lower right; the leader: the game's crown at its upper left)
	slot.medal = Disc(slot, 22, "OVERLAY", 1)
	slot.medal:SetPoint("CENTER", slot.face, "CENTER", FACE * 0.36, -FACE * 0.36)
	slot.medal:SetVertexColor(DISC[1], DISC[2], DISC[3], 1)
	slot.role = slot:CreateTexture(nil, "OVERLAY", nil, 2)
	slot.role:SetSize(18, 18)
	slot.role:SetPoint("CENTER", slot.medal, "CENTER")
	Skin.RoundMask(slot, slot.role)
	slot.crown = slot:CreateTexture(nil, "OVERLAY", nil, 3)
	slot.crown:SetSize(20, 20)
	slot.crown:SetPoint("CENTER", slot.face, "TOPLEFT", 5, -3)
	if not ns.SetAtlas(slot.crown, CROWN) then slot.crown:SetTexture(CROWN_FILE) end
	slot.mark = Skin.Text(slot, "GameFontNormalLarge", "muted")
	slot.mark:SetPoint("CENTER", slot.face, "CENTER")
	slot.name = Skin.Text(slot, "GameTooltipTextSmall", "text")
	slot.name:SetPoint("TOP", slot, "TOP", 0, -(FACE + 15))
	slot.name:SetWidth(SLOT_W - 4)
	slot.name:SetJustifyH("CENTER")
	if slot.name.SetWordWrap then slot.name:SetWordWrap(false) end
	function slot:Fill(spec)
		self:SetShown(spec ~= nil)
		if not spec then return end
		local kind = spec.kind
		local member = kind == "taken" or kind == "unknown"
		-- The face: a member's class crest; else the role's sign (a member whose class is not said, a free place).
		local crest = member and ns.ClassArt(self.face, spec.class)
		local face = crest
		if not face and spec.role then
			RoleIcon(self.face, spec.role)
			face = true
		end
		self.face:SetShown(face and true or false)
		self.face:SetDesaturated(kind == "free")
		self.face:SetAlpha(kind == "free" and 0.35 or kind == "mine" and 0.85 or 1)
		self.mark:SetText(face and "" or (kind == "unknown" and "?" or ""))
		-- The ring: the class's color, gold for you, dots when free.
		self.ring:SetShown(kind ~= "free")
		local r, g, b = U.ClassColor(spec.class)
		if kind == "mine" then self.ring:SetVertexColor(Skin.RGB("gold", 1))
		elseif r then self.ring:SetVertexColor(r, g, b, 1)
		else self.ring:SetVertexColor(Skin.RGB("muted", 0.7)) end
		self.glow:SetVertexColor(Skin.RGB("gold", kind == "mine" and 0.3 or 0))
		for _, dot in ipairs(self.dots) do dot:SetShown(kind == "free") end
		local medal = crest and spec.role ~= nil
		self.medal:SetShown(medal)
		self.role:SetShown(medal)
		if medal then RoleIcon(self.role, spec.role) end
		self.crown:SetShown(spec.leader and true or false)
		-- Under it: the name (else the class, else the role); "You?" on your place.
		local words
		if kind == "mine" then words = Skin.Colorize(L.YOU_MAYBE, "gold")
		elseif member then
			words = spec.name and ClassName(spec.name, spec.class) or ClassWord(spec.class)
				or Skin.Colorize(spec.role and ns.RoleWord(spec.role) or L.UNKNOWN_NAME, "muted")
		else words = spec.role and Skin.Colorize(ns.RoleWord(spec.role), "muted") or "" end
		self.name:SetText(words)
	end
	return slot
end

local function Card(index)
	if cards[index] then return cards[index] end
	local card = Skin.Panel(list)
	card:SetSize(100, CardHeight())
	card:EnableMouse(true)
	-- (your place: a gold light from the left)
	card.light = card:CreateTexture(nil, "BACKGROUND", nil, 3)
	card.light:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
	card.light:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
	card.light:SetWidth(10 + 5 * SLOT_W + 60)
	Skin.FadingRule(card.light, 0.14)
	card.slots = {}
	for slot = 1, 5 do card.slots[slot] = Slot(card, slot) end
	local after = 10 + 5 * SLOT_W + 18
	card.split = Skin.Rule(card, true, 0.14)
	card.name = Skin.Text(card, "GameFontNormalLarge", "text")
	card.name:SetPoint("TOPLEFT", card, "TOPLEFT", after, -14)
	if card.name.SetWordWrap then card.name:SetWordWrap(false) end
	card.level = Skin.Text(card, "GameTooltipText", "soft")
	card.level:SetPoint("LEFT", card.name, "RIGHT", 8, 0)
	card.whereText = Skin.Text(card, "GameTooltipText", "soft")
	card.whereText:SetPoint("LEFT", card.level, "RIGHT", 12, 0)
	if card.whereText.SetWordWrap then card.whereText:SetWordWrap(false) end
	card.where = WhereButton(card)
	card.where:SetPoint("LEFT", card.whereText, "RIGHT", 8, 0)
	card.language = Skin.Chip(card)
	card.language:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -12)
	card.comment = Skin.Text(card, "GameTooltipText", "text")
	card.comment:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -6)
	card.comment:SetPoint("RIGHT", card, "RIGHT", -14, 0)
	if card.comment.SetWordWrap then card.comment:SetWordWrap(true) end
	if card.comment.SetMaxLines then card.comment:SetMaxLines(2) end
	-- (a raid's places: told in words, too many to draw)
	card.places = Skin.Text(card, "GameFontNormalLarge", "soft")
	card.places:SetPoint("LEFT", card, "LEFT", 16, 0)
	card.places:SetJustifyH("CENTER")
	card.places:SetWidth(after - 36)
	card.join = Skin.Button(card, L.JOIN, function(self)
		local result = self:GetParent().result
		if not (result and result.leader) then return end
		ns.Write(result.leader, Words(chosen[page] and ns.Activity(chosen[page])))
	end, "main", 150)
	card.join:SetHeight(Skin.BUTTON.main)
	card.join:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 12)
	-- (the bosses this group has already defeated, as the game says them)
	card.down = Skin.Text(card, "GameTooltipTextSmall", "soft")
	card.down:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", after, 16)
	card.down:SetPoint("RIGHT", card.join, "LEFT", -12, 0)
	card.down:SetJustifyH("LEFT")
	if card.down.SetWordWrap then card.down:SetWordWrap(true) end
	if card.down.SetMaxLines then card.down:SetMaxLines(2) end
	-- (a controller stops on this button, greyed too, never on the card: the card's words are told there)
	card.join.padTip = true
	Skin.Tooltip(card.join, function() return U.UsingPad() and card.tip or L.ROW_GROUP_DESC end)
	Skin.Tooltip(card, function(self) return self.tip end)
	card.plainEdge = Skin.GameWindows() and 0 or 0.07
	-- As wide as the list gives it: the five places' columns narrower when it is short of room, the words beside them follow.
	function card:Fit(width)
		local fitted = width * 100 + Skin.TextScale()
		if self.fitted == fitted then return end
		self.fitted = fitted
		self:SetSize(width, CardHeight())
		local slotW = math.max(52, math.min(math.floor(SLOT_W * math.max(1, Skin.TextScale()) + 0.5), math.floor((width - 285 * math.max(1, Skin.TextScale() / 1.45)) / 5)))
		for _, slot in ipairs(self.slots) do slot:Place(slotW) end
		local start = 10 + 5 * slotW + 18
		self.after = start
		self.light:SetWidth(10 + 5 * slotW + 60)
		self.split:ClearAllPoints()
		self.split:SetPoint("TOPLEFT", self, "TOPLEFT", start - 10, -14)
		self.split:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", start - 10, 14)
		self.name:SetPoint("TOPLEFT", self, "TOPLEFT", start, -14)
		self.places:SetWidth(start - 36)
		self.down:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", start, 16)
	end
	card.after = after
	cards[index] = card
	return card
end

-- No place left: as many members as the place takes (its size not given: no free place for any role).
local function Full(entry, size)
	if (size or 0) > 0 and entry.members then return entry.members >= size end
	if not entry.free then return false end
	for _, role in ipairs(ns.ROLES) do
		if entry.free[role] ~= 0 then return false end
	end
	return true
end

-- The first line of a card (its leader, level, where), kept out from under the language: place words too long for it
-- take a line of their own under the name. True then (the comment has one line left).
local function FitTopLine(card)
	local chip = card.language:IsShown() and card.language:GetWidth() + 10 or 0
	local room = card:GetWidth() - card.after - 12 - chip - U.Measure(card.name, "GetStringWidth", 60) - U.Measure(card.level, "GetStringWidth", 40) - 20
	local button = card.where:IsShown() and card.where:GetWidth() + 8 or 0
	card.whereText:SetWidth(0)
	local words = math.ceil(U.Measure(card.whereText, "GetStringWidth", 0))
	local below = words > room - button
	card.whereText:ClearAllPoints()
	card.where:ClearAllPoints()
	if below then
		card.whereText:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
		-- (the button beside the level; no room there either, it follows the words on their line)
		local beside = button <= room
		card.whereText:SetWidth(math.max(1, math.min(words, card:GetWidth() - card.after - 14 - (beside and 0 or button))))
		if beside then card.where:SetPoint("LEFT", card.level, "RIGHT", 12, 0) else card.where:SetPoint("LEFT", card.whereText, "RIGHT", words > 0 and 8 or 0, 0) end
	else
		card.whereText:SetPoint("LEFT", card.level, "RIGHT", 12, 0)
		card.whereText:SetWidth(math.max(1, words))
		card.where:SetPoint("LEFT", card.whereText, "RIGHT", 8, 0)
	end
	card.comment:SetPoint("TOPLEFT", below and card.whereText or card.name, "BOTTOMLEFT", 0, below and -4 or -6)
	-- (under them, beside the Join button once the words are too large to end above it)
	local foot = 14 + Skin.LineHeight(card.name) + Skin.LineHeight(card.whereText) + Skin.LineHeight(card.comment)
	if below and foot > card:GetHeight() - 44 then card.comment:SetPoint("RIGHT", card.join, "LEFT", -12, 0)
	else card.comment:SetPoint("RIGHT", card, "RIGHT", -14, 0) end
	return below
end

local function FillCard(card, result, role, activity)
	card.result = result
	local slots = Slots(result, role, activity and activity.size)
	local mine = false
	for index, slot in ipairs(card.slots) do
		local spec = slots and slots[index]
		slot:Fill(spec)
		mine = mine or (spec ~= nil and spec.kind == "mine")
	end
	card.places:SetText(slots and "" or Places(result))
	card.name:SetText(ClassName(result.leader, result.class or ns.LocatedClass(result.leader)))
	card.level:SetText(L.LEVEL_SHORT:format(result.level and tostring(result.level) or "?"))
	local where = FillWhere(card.where, result.leader, true)
	card.whereText:SetText(where or "")
	local language = result.language and W.LanguageName(result.language)
	card.language:Set(language, "grey")
	card.comment:SetText(result.comment or "")
	local down = result.down and L.BOSSES_DOWN:format(table.concat(result.down, ", ")) or nil
	card.down:SetText(down and Skin.Colorize(down, "bad") or "")
	if mine then card.edges.Color(Skin.RGB("gold", 0.55)) else card.edges.Color(1, 1, 1, card.plainEdge) end
	local below = FitTopLine(card)
	-- (two lines while they fit above the Join button, one when the words are large)
	card.comment:SetMaxLines(below and 1 or math.max(1, math.min(2, math.floor((card:GetHeight() - 38 - 12 - 32 - 4) / Skin.LineHeight(card.comment)))))
	card.down:SetMaxLines(below and 1 or 2)
	card.light:SetShown(mine)
	local talk = ns.Talk(result.leader)
	local full = Full(result, activity and activity.size)
	card.join:SetText(full and L.FULL or L[TALK[talk]])
	card.join:Fit()
	card.join:SetEnabled(not full and result.leader ~= nil)
	local tip = { L.LEADER_TIP:format(result.leader or L.UNKNOWN_NAME), PlacesTip(result) }
	if mine then tip[#tip + 1] = { L.YOUR_PLACE_LINE, Skin.RGB("gold") } end
	-- (the members' names: cut under their faces when the card is narrow)
	local names = {}
	for _, spec in ipairs(slots or {}) do if spec.name then names[#names + 1] = ClassName(spec.name, spec.class) end end
	if names[2] then tip[#tip + 1] = table.concat(names, ", ") end
	if where then tip[#tip + 1] = ns.WhereWords(result.leader) end
	if result.comment then tip[#tip + 1] = result.comment end
	if down then tip[#tip + 1] = { down, Skin.RGB("bad") } end
	card.tip = tip
end

local function Solo(index)
	if solos[index] then return solos[index] end
	local row = CreateFrame("Button", nil, list)
	row:SetSize(listW, SOLO_H)
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	row.ground:SetColorTexture(1, 1, 1, 0.03)
	local hover = row:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	row.fold = Skin.Glyph(row, "chevron", 10)
	row.fold:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -(SOLO_H - 10) / 2)
	row.class = row:CreateTexture(nil, "ARTWORK")
	row.class:SetSize(18, 18)
	row.class:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -(SOLO_H - 18) / 2)
	row.name = Skin.Text(row, "GameTooltipText", "text")
	row.name:SetPoint("LEFT", row.class, "RIGHT", 8, 0)
	row.info = Skin.Text(row, "GameTooltipText", "soft")
	row.info:SetPoint("LEFT", row.name, "RIGHT", 12, 0)
	if row.info.SetWordWrap then row.info:SetWordWrap(false) end
	row.invite = Skin.SmallButton(row, L.INVITE, function(self)
		local result = self:GetParent().result
		if result then ns.Invite(result.leader) end
	end, nil, 22)
	row.invite:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -4)
	row.where = WhereButton(row)
	row.where:SetPoint("RIGHT", row.invite, "LEFT", -6, 0)
	row.info:SetPoint("RIGHT", row.where, "LEFT", -8, 0)
	Skin.Tooltip(row.invite, function(self) return self.tip end)
	SaysWhy(row.invite)
	row.comment = Skin.Text(row, "GameTooltipText", "soft")
	row.comment:SetPoint("TOPLEFT", row, "TOPLEFT", 52, -(SOLO_H + 6))
	row.comment:SetPoint("RIGHT", row, "RIGHT", -120, 0)
	if row.comment.SetWordWrap then row.comment:SetWordWrap(false) end
	row.write = Skin.SmallButton(row, L.WRITE, function(self)
		local result = self:GetParent().result
		if result and result.leader then ns.Write(result.leader, Words(chosen[page] and ns.Activity(chosen[page]))) end
	end, L.ROW_SOLO_WRITE_DESC, 22)
	row.write:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -(SOLO_H + 2))
	row:SetScript("OnClick", function(self)
		Skin.Play("click")
		if self.result then unfolded[self.result.id] = not unfolded[self.result.id] or nil end
		ns.Draw()
	end)
	Skin.Tooltip(row, function(self) return self.tip end)
	solos[index] = row
	return row
end

local function FillSolo(row, result, canInvite, width)
	row.result = result
	row:SetWidth(width)
	local open = unfolded[result.id] and true or false
	row:SetHeight(SOLO_H + (open and SOLO_MORE or 0))
	Skin.SetGlyph(row.fold, open and "down" or "chevron")
	local class = result.class or ns.LocatedClass(result.leader)
	RowClass(row.class, class)
	row.name:SetText(ClassName(result.leader, class))
	local parts = { L.LEVEL_SHORT:format(result.level and tostring(result.level) or "?") }
	local roles = Places(result)
	if roles ~= "" then parts[#parts + 1] = roles end
	if result.language then parts[#parts + 1] = W.LanguageName(result.language) end
	local where = FillWhere(row.where, result.leader)
	if where then parts[#parts + 1] = where end
	row.info:SetText(table.concat(parts, "   "))
	local invited = ns.Invited(result.leader)
	InviteLabel(row.invite, invited)
	row.invite:SetEnabled(canInvite and not invited and result.leader ~= nil)
	row.invite.tip = canInvite and L.INVITE_DESC or L.CANT_INVITE
	row.comment:SetShown(open)
	row.comment:SetText(result.comment or Skin.Colorize(L.NO_COMMENT, "muted"))
	row.write:SetShown(open)
	row.write:SetEnabled(result.leader ~= nil)
	-- (the answer to "Where?" and the comment whole: both cut on the line when it is short)
	row.tip = { result.leader or L.UNKNOWN_NAME, PlacesTip(result) }
	if where then row.tip[#row.tip + 1] = where end
	if result.comment then row.tip[#row.tip + 1] = result.comment end
	row.tip[#row.tip + 1] = L.ROW_SOLO_DESC
end

-- An ad of the chat or a candidate: two lines (who, the role and where and how old; the words said) and the buttons at the right.
local function Talk(index)
	if talks[index] then return talks[index] end
	local row = CreateFrame("Frame", nil, list)
	row:SetSize(listW, TALK_H)
	row.ground = row:CreateTexture(nil, "BACKGROUND")
	row.ground:SetAllPoints()
	row.ground:SetColorTexture(1, 1, 1, 0.03)
	row.class = row:CreateTexture(nil, "ARTWORK")
	row.class:SetSize(18, 18)
	row.class:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -7)
	row.name = Skin.Text(row, "GameTooltipText", "text")
	row.name:SetPoint("LEFT", row.class, "RIGHT", 8, 0)
	row.info = Skin.Text(row, "GameTooltipText", "soft")
	row.info:SetPoint("LEFT", row.name, "RIGHT", 12, 0)
	row.text = Skin.Text(row, "GameTooltipTextSmall", "soft")
	row.text:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -28)
	row.text:SetPoint("RIGHT", row, "RIGHT", -8, 0)
	for _, words in ipairs({ row.name, row.info, row.text }) do
		if words.SetWordWrap then words:SetWordWrap(false) end
	end
	-- (its words whole: one line of them here)
	row:EnableMouse(true)
	row.padTip = true
	Skin.Tooltip(row, function(self) return self.tip end)
	row.where = WhereButton(row)
	row.reply = Skin.SmallButton(row, L.WRITE, function(self)
		local parent = self:GetParent()
		local who = parent.who
		if who then ns.Write(who.name, parent.candidate and "" or Words(parent.activity)) end
	end, nil, 22)
	row.invite = Skin.SmallButton(row, L.INVITE, function(self)
		local who = self:GetParent().who
		if who then ns.Invite(who.name) end
	end, nil, 22)
	Skin.Tooltip(row.invite, function(self) return self.tip end)
	SaysWhy(row.invite)
	row.dismiss = Skin.GlyphButton(row, "close", 9, L.DISMISS_TIP, function(self)
		local who = self:GetParent().who
		if who then ns.Dismiss(who.key) end
	end)
	talks[index] = row
	return row
end

local function FillTalk(row, entry, activity, canInvite)
	row:SetWidth(listW)
	local candidate = entry.cand
	local who = candidate or entry.ad
	row.who, row.candidate, row.activity = who, candidate ~= nil, activity
	local class = who.class or ns.LocatedClass(who.name)
	RowClass(row.class, class)
	row.name:SetText(ClassName(who.name, class))
	row.text:SetText(who.text or "")
	-- The buttons from the right, each to the left of the one before; the words between end where they begin.
	local last
	local function Put(button, shown)
		button:SetShown(shown)
		if not shown then return end
		button:ClearAllPoints()
		if last then button:SetPoint("RIGHT", last, "LEFT", -6, 0) else button:SetPoint("RIGHT", row, "TOPRIGHT", -8, -17) end
		last = button
	end
	Put(row.dismiss, candidate ~= nil)
	Put(row.invite, candidate ~= nil)
	Put(row.reply, true)
	local where = FillWhere(row.where, who.name)
	Put(row.where, row.where:IsShown())
	row.tip = { who.name or L.UNKNOWN_NAME, who.text or "" }
	if where then row.tip[3] = where end
	row.info:ClearAllPoints()
	row.info:SetPoint("LEFT", row.name, "RIGHT", 12, 0)
	row.info:SetPoint("RIGHT", last, "LEFT", -8, 0)
	local parts = {}
	if candidate and candidate.role then parts[#parts + 1] = RoleMarkup(candidate.role, 16) end
	if where then parts[#parts + 1] = where end
	parts[#parts + 1] = Skin.Colorize(ns.Since(who.at), "muted")
	row.info:SetText(table.concat(parts, "   "))
	row.reply:SetLabel(candidate and L.REPLY or L.WRITE)
	row.reply:SetEnabled(who.name ~= nil)
	if candidate then
		local invited = ns.Invited(who.name)
		InviteLabel(row.invite, invited)
		row.invite:SetEnabled(canInvite and not invited)
		row.invite.tip = canInvite and L.INVITE_DESC or L.CANT_INVITE
	end
end

-- The first lines that can be scrolled to: the last one leaves the end of the list at the bottom.
local function MaxOffset()
	local room, last = listH + CARD_GAP, #listEntries
	for index = #listEntries, 1, -1 do
		room = room - Height(listEntries[index])
		if room < 0 then break end
		last = index
	end
	return math.max(0, last - 1)
end

local function DrawList()
	local searched = BuildList()
	local most = MaxOffset()
	listOffset = math.max(0, math.min(listOffset, most))
	for _, card in ipairs(cards) do card:Hide() end
	for _, row in ipairs(solos) do row:Hide() end
	for _, row in ipairs(talks) do row:Hide() end
	for _, head in ipairs(heads) do head:Hide() end
	local role, activity, canInvite = ns.Role(), chosen[page] and ns.Activity(chosen[page]), ns.CanInvite()
	local y, usedCards, usedSolos, usedTalks, usedHeads = 0, 0, 0, 0, 0
	for index = listOffset + 1, #listEntries do
		local entry = listEntries[index]
		local height = Height(entry)
		if y >= listH then break end
		if entry.cards then
			local cardW = math.floor((listW - (perLine - 1) * CARD_GAP) / perLine)
			for which, result in ipairs(entry.cards) do
				usedCards = usedCards + 1
				local card = Card(usedCards)
				card:Fit(cardW)
				card:ClearAllPoints()
				card:SetPoint("TOPLEFT", list, "TOPLEFT", (which - 1) * (cardW + CARD_GAP), -y)
				FillCard(card, result, role, activity)
				card:Show()
			end
		elseif entry.talk then
			usedTalks = usedTalks + 1
			local row = Talk(usedTalks)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
			FillTalk(row, entry.talk, activity, canInvite)
			row:Show()
		elseif entry.solo then
			local soloW = math.floor((listW - (perLine - 1) * CARD_GAP) / perLine)
			for which, result in ipairs({ entry.solo, entry.also }) do
				usedSolos = usedSolos + 1
				local row = Solo(usedSolos)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", list, "TOPLEFT", (which - 1) * (soloW + CARD_GAP), -y)
				FillSolo(row, result, canInvite, soloW)
				row:Show()
			end
		else
			usedHeads = usedHeads + 1
			local head = Head(usedHeads)
			head:ClearAllPoints()
			head:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
			head:SetHeight(height)
			head:Set(entry.header or entry.note, entry.note ~= nil, entry.role)
			head:Show()
		end
		y = y + height
		-- (the last one cut by the list's foot: there is more under it)
		if y > listH + CARD_GAP then break end
	end
	bar:Set(#listEntries, #listEntries - most, listOffset)
	-- Before any search: one big button, what the page waits for.
	empty:SetShown(not searched and chosen[page] ~= nil and #listEntries == 0)
end

-- The foot ------------------------------------------------------------------------------------------------------------

local function LanguageLabel()
	local choice = ns.LanguageChoice()
	local _, count = ns.LanguageSet()
	local word = L.LANG_SHORT_GAME
	if count then word = choice.mode == "all" and L.LANG_SHORT_ALL or tostring(count) end
	return L.LANG_BUTTON:format(word)
end

-- How old the results are, or why Refresh waits.
local waitingOn = false -- the search's dots are running on the two status texts
local function StopWaiting()
	Skin.Waiting(ageText)
	Skin.Waiting(empty.status)
	waitingOn = false
end

local function DrawAge()
	if not window or OwnArea(page) then return end
	local can, why, wait = ns.CanSearch(Category())
	refreshButton:SetEnabled(can and true or false)
	empty.search:SetEnabled(can and true or false)
	local snapshot = ns.Snapshot(Category())
	local age = ns.Age(snapshot, chosen[page])
	local words
	if ns.refused then words = Skin.Colorize(L.REFUSED_SHORT, "bad")
	elseif why == "SEARCHING" then words = L.SEARCHING_WAIT
	elseif ns.hidden then words = Skin.Colorize(L.HIDDEN_HERE, "warn")
	elseif why == "AFTER_FIGHT" or why == "HIDDEN_HERE" or why == "CANT_SEARCH" or why == "NO_PLACES" then words = Skin.Colorize(L[why], "warn")
	elseif ns.failed then words = Skin.Colorize(L.FAILED, "warn")
	elseif age then words = L.RESULTS_AGE:format(age)
	else words = "" end -- (nothing searched: the list says it)
	local left = why == "WAIT" and Skin.Colorize(L.WAIT:format(wait), "muted") or ""
	-- (under the big button: only what its own words do not say already)
	local under = words == "" and left or words .. "  " .. left
	if left ~= "" then words = words == "" and left or words .. "  " .. left end
	-- (the search on its way: the words with their dots coming and going, till the game answers or refuses)
	local searching = not ns.refused and why == "SEARCHING"
	if searching then
		if not waitingOn then
			Skin.Waiting(ageText, words)
			Skin.Waiting(empty.status, words)
		end
	else
		StopWaiting()
		ageText:SetText(words)
		empty.status:SetText(under)
	end
	waitingOn = searching
end

-- What "Sign up" does now: "post" (a new listing), "add" (the chosen place joins yours), "remove" (yours taken
-- down), or nil (nothing it can do: no place chosen, or not the group's leader); and the place.
local function SignUpAction()
	local mine, activity = ns.MyListing(), chosen[page] and ns.Activity(chosen[page])
	if ns.CannotPost() then return nil, activity, mine end
	if mine then
		if activity and not (mine.ids and mine.ids[chosen[page]]) then return "add", activity, mine end
		return "remove", activity, mine
	end
	return activity and "post" or nil, activity, mine
end

local function SignUpClick()
	local action = SignUpAction()
	local done
	if action == "post" or action == "add" then done = ns.Post(chosen[page])
	elseif action == "remove" then done = ns.Unpost() end
	if not done then Skin.Play("refuse") end
end

local function SignUpTip()
	local action = SignUpAction()
	local why = ns.CannotPost()
	if why then return L[why] end
	if action == "add" then return L.ADD_PLACE_DESC end
	if action == "remove" then return L.REMOVE_LISTING_DESC end
	return action and L.SIGN_UP_DESC or L.SIGN_UP_CHOOSE
end

local function DrawFoot()
	local action, activity, mine = SignUpAction()
	if mine then
		local names = #mine.names > 0 and table.concat(mine.names, ", ") or L.UNKNOWN_PLACE
		mineText:SetText(L.MY_LISTING:format(Skin.Colorize(names, "gold")))
	else
		mineText:SetText("")
	end
	if action == "add" then signUp:SetText(L.ADD_PLACE:format(activity.name))
	elseif action == "remove" then signUp:SetText(L.REMOVE_LISTING)
	else signUp:SetText(activity and not mine and L.SIGN_UP:format(activity.name) or L.SIGN_UP_ANY) end
	signUp:Fit()
	signUp:SetEnabled(action ~= nil)
	languageButton:SetLabel(LanguageLabel())
	-- With the Guilds module: how many of your guild online are at this place's levels; a click shows them there.
	local guild = rawget(_G, "WandererGuilds")
	local count = activity and activity.low and activity.low > 0 and type(guild) == "table" and guild.CountBetween
		and guild.CountBetween(activity.low, activity.high > 0 and activity.high or activity.low) or nil
	-- (and how many of them share a quest to do there)
	local quests = activity and type(guild) == "table" and guild.QuestCountByName and guild.QuestCountByName(activity.name) or 0
	guildButton.place = activity
	guildButton:SetShown(((count or 0) > 0 or quests > 0) and window.searchShown ~= false)
	if (count or 0) > 0 or quests > 0 then
		guildButton:SetLabel(quests > 0 and L.IN_GUILD_QUESTS:format(count or 0, quests) or L.IN_GUILD:format(count))
	end
end

-- The height of a foot of this many lines.
local function FootHeight(lines) return lines * FOOT_H + (lines - 1) * 6 end

-- The foot's pieces in one line when the room is there, else in two (the age and the left buttons, then your listing and
-- "Sign up"), else in three (your listing alone between): nothing runs under another, nothing is cut. Returns how
-- many lines.
local function LayoutFoot(inner)
	local mine = (mineText:GetText() or "") ~= ""
	local mineW = mine and U.Measure(mineText, "GetStringWidth", 0) or 0
	local left = languageButton:GetWidth() + 8 + refreshButton:GetWidth() + 10 + (guildButton:IsShown() and guildButton:GetWidth() + 8 or 0)
	local right = signUp:GetWidth()
	local ageW = mine and AGE_W or math.max(AGE_LEAST, math.min(U.Measure(ageText, "GetStringWidth", 0), 330))
	local lines = 3
	if left + ageW + 12 + right + (mine and 16 + mineW or 0) <= inner then lines = 1
	elseif right + (mine and 12 + mineW or 0) <= inner then lines = 2 end
	local function Line(index) return -(10 + (index - 1) * (FOOT_H + 6)) end
	languageButton:ClearAllPoints()
	languageButton:SetPoint("TOPLEFT", footRule, "BOTTOMLEFT", 0, Line(1))
	refreshButton:ClearAllPoints()
	refreshButton:SetPoint("LEFT", languageButton, "RIGHT", 8, 0)
	guildButton:ClearAllPoints()
	guildButton:SetPoint("LEFT", refreshButton, "RIGHT", 8, 0)
	ageText:ClearAllPoints()
	ageText:SetPoint("LEFT", guildButton:IsShown() and guildButton or refreshButton, "RIGHT", 10, 0)
	signUp:ClearAllPoints()
	signUp:SetPoint("TOPRIGHT", footRule, "BOTTOMRIGHT", 0, Line(lines))
	mineText:ClearAllPoints()
	if lines == 1 then
		-- (the age never runs under the right buttons: bounded by "Sign up", which grows with a place's name)
		ageText:SetWidth(mine and AGE_W or math.max(40, inner - left - 12 - right))
		mineText:SetPoint("RIGHT", signUp, "LEFT", -12, 0)
		mineText:SetPoint("LEFT", ageText, "RIGHT", 16, 0)
	else
		ageText:SetWidth(math.max(40, inner - left))
		mineText:SetPoint("LEFT", footRule, "BOTTOMLEFT", 0, Line(2) - FOOT_H / 2)
		if lines == 2 then mineText:SetPoint("RIGHT", signUp, "LEFT", -12, 0) else mineText:SetPoint("RIGHT", footRule, "BOTTOMRIGHT", 0, Line(2) - FOOT_H / 2) end
	end
	return lines
end

-- What the place chosen has to show: its groups always, its bosses, its quests when there are some. The view chosen stays from a
-- place to the next one that has it.
local function Views()
	local activity = chosen[page] and ns.Activity(chosen[page])
	local quests = ns.Place.Quests(activity)
	return { groups = true, bosses = ns.Place.HasBosses(activity), quests = quests ~= nil }, quests and #quests or 0, activity
end

local viewsSig
local function DrawViews()
	local has, quests, activity = Views()
	local shown = has[view] and view or "groups"
	local signature = tostring(has.bosses) .. tostring(has.quests)
	if signature ~= viewsSig then
		viewsSig = signature
		local choices = { { "groups", L.VIEW_GROUPS } }
		if has.bosses then choices[#choices + 1] = { "bosses", L.VIEW_BOSSES } end
		if has.quests then choices[#choices + 1] = { "quests", L.QUESTS } end
		views:SetList(choices)
	end
	local snapshot = ns.Snapshot(Category())
	local bucket = ns.Age(snapshot, chosen[page]) and snapshot.byActivity[chosen[page]]
	views:SetBadge("groups", bucket and #bucket.groups or nil, "gold")
	views:SetBadge("quests", quests, "gold")
	views:Select(shown)
	local groups = shown == "groups"
	list:SetShown(groups)
	filterButton:SetShown(groups)
	if not groups then
		bar:Hide()
		empty:Hide()
	end
	ns.Place.SetShown(not groups)
	return shown, activity
end

-- A page with its own area lays it over the search's: those pieces put away, and back with the other pages.
local function ShowSearch(shown)
	for _, part in ipairs(searchParts) do part:SetShown(shown) end
	window.searchShown = shown
	if not shown then
		ns.Place.SetShown(false)
		StopWaiting()
		guildButton:Hide()
		for _, part in ipairs(searchStates) do part:Hide() end
	end
end

-- The Filters button carries how many are on; "Show everything" only while some are.
local function DrawFilters()
	local count = ns.FilterCount()
	filterButton:SetLabel(count > 0 and (L.FILTERS .. " · " .. count) or L.FILTERS)
	-- (where the views leave it the room: the filters' card drops them all too)
	local room = banner:GetWidth() - views:GetWidth() - filterButton:GetWidth() - 20
	showAllButton:SetShown(count > 0 and filterButton:IsShown() and showAllButton:GetWidth() <= room)
end

local function Draw()
	if not (window and window:IsShown()) then return end
	tabs:Select(page)
	DrawHeading()
	local own = OwnArea(page)
	ShowSearch(not own)
	for key, module in pairs(Areas()) do module.SetShown(key == page) end
	if own then
		return own.Draw()
	end
	if filter.hint then filter.hint:SetText(page == "quests" and L.FILTER_HINT_QUESTS or L.FILTER_HINT) end
	filter.clear:SetShown((filter:GetText() or "") ~= "")
	DrawRoles()
	DrawTiles()
	DrawBanner()
	local shown, activity = DrawViews()
	DrawFilters()
	if shown == "groups" then DrawList() else ns.Place.Draw(activity, shown) end
	DrawAge()
	DrawFoot()
	-- (a new label or words: the foot in one line or two, and the list the height left)
	if not inLayout and LayoutFoot(window:GetWidth() - 2 * window.margin) ~= footLines then window.Adapt() end
end
ns.Draw = Draw

-- Redrawn when something changes (a burst of updates: once).
local drawSoon -- (made with the window)
function ns.Changed()
	if window and window:IsShown() then drawSoon() end
end

-- The languages' card: the three ways, then each language when it is your selection.
local function FillLanguages()
	local choice, languages = ns.LanguageChoice(), W.Languages()
	local rows = {}
	local function Choose(change)
		change(choice)
		ns.LanguagesChanged()
		languageButton:SetLabel(LanguageLabel())
		FillLanguages()
		DrawAge()
	end
	for _, mode in ipairs({ "game", "all", "mine" }) do
		rows[#rows + 1] = { text = L["LANG_ROW_" .. mode:upper()], checked = choice.mode == mode,
			onClick = function() Choose(function(c) c.mode = mode end) end }
	end
	if choice.mode == "mine" then
		for _, language in ipairs(languages) do
			local code = language.code
			rows[#rows + 1] = { text = "     " .. language.name, checked = choice.chosen[code] == true,
				onClick = function() Choose(function(c) c.chosen[code] = not c.chosen[code] or nil end) end }
		end
	end
	local note = L.LANG_NOTE
	if #languages <= 1 then note = L.LANG_NONE_OFFERED
	elseif choice.mode == "mine" and not ns.LanguageSet() then note = L.GROUPLANG_NONE end
	languageCard:Fill({ title = L.LANG_TITLE, now = LanguageLabel(), rows = rows, note = note, minWidth = 240 })
end

local function ToggleLanguages(button)
	languageCard = languageCard or Skin.Card("WandererAdventuresLanguagesCard")
	if languageCard:IsShown() then return languageCard:Hide() end
	FillLanguages()
	languageCard:Present(button)
end

-- The filters' card: for the groups a place for your role; for the players alone the role they look for; the level; the
-- classes (ticked: those you want to see, none ticked: all). Each change is drawn at once.
local function FillFilters()
	local filters = ns.Filters()
	local rows = {}
	local function Row(text, on, change, hint)
		rows[#rows + 1] = { text = text, checked = on and true or false, hint = hint, onClick = function()
			change()
			FillFilters()
			Draw()
		end }
	end
	Row(L.FILTER_ROOM, filters.room, function() filters.room = not filters.room or nil end, L.FILTER_ROOM_DESC)
	Row(L.FILTER_LEVEL:format(ns.LEVEL_GAP), filters.level, function() filters.level = not filters.level or nil end)
	rows[#rows + 1] = { text = L.FILTER_ROLES, role = "muted" }
	for _, role in ipairs(ns.ROLES) do
		Row("     " .. ns.RoleWord(role), filters.roles[role], function() filters.roles[role] = not filters.roles[role] or nil end)
	end
	rows[#rows + 1] = { text = L.FILTER_CLASSES, role = "muted" }
	for _, class in ipairs(ns.CLASSES) do
		Row("     " .. (ClassWord(class) or class), filters.classes[class], function() filters.classes[class] = not filters.classes[class] or nil end)
	end
	if ns.FilterCount() > 0 then
		rows[#rows + 1] = { text = L.FILTERS_CLEAR, sign = "close", onClick = function()
			ns.FilterClear()
			FillFilters()
			Draw()
		end }
	end
	filterCard:Fill({ title = L.FILTERS_TITLE, now = ns.FilterCount() > 0 and L.FILTERS_ON:format(ns.FilterCount()) or L.FILTERS_NONE, rows = rows,
		note = L.FILTERS_NOTE, minWidth = math.floor(260 * math.max(1, Skin.TextScale() / 1.3)) })
end

local function ToggleFilters(button)
	filterCard = filterCard or Skin.Card("WandererAdventuresFiltersCard")
	if filterCard:IsShown() then return filterCard:Hide() end
	FillFilters()
	filterCard:Present(button)
end

local function Refresh()
	if OwnArea(page) then return end
	if not ns.Search(Category()) then return DrawAge() end
	ns.failed, ns.refused = false, false
	DrawAge()
end

-- The window ---------------------------------------------------------------------------------------------------------

-- (the rule under the pages, clear of the title whatever the size of the words)
local function RuleTop(margin)
	return Skin.GameWindows() and 44 or margin + 10 + math.floor(34 * math.max(1, Skin.TextScale()) + 0.5) + 26
end
local BANNER_LEAST = 119 -- (the banner's least height, what its words need)

local function Build(owner)
	window = owner
	local margin = owner.margin
	local game = Skin.GameWindows()
	drawSoon = U.Debounce(0.1, Draw)
	-- The pages.
	local rule = Skin.Rule(window)
	rule:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -RuleTop(margin))
	rule:SetPoint("RIGHT", window, "RIGHT", -margin, 0)
	window.rule = rule
	local pageList = {}
	for _, entry in ipairs(PAGES) do
		if ns.CATEGORIES[entry[1]] or OwnArea(entry[1]) then pageList[#pageList + 1] = { entry[1], L[entry[2]] } end
	end
	tabs = Skin.Tabs(window, pageList, function(key)
		page = key
		listOffset = 0
		Draw()
	end)
	tabs:SetPoint("BOTTOMLEFT", rule, "TOPLEFT", 0, 0)
	-- Your role: three great tiles across the window.
	roleButtons = {}
	for _, role in ipairs(ns.ROLES) do roleButtons[role] = RoleButton(window, role) end
	-- On the left, the places under their search (the keyboard only on a click), the wheel scrolls them.
	local function Empty(self)
		self:SetText("")
		self:ClearFocus()
	end
	filter = Skin.CreateInput(window, "WandererAdventuresSearch", 40, { hint = L.FILTER_HINT, onEscape = Empty,
		onChange = function(self)
			local typed = U.Fold((self:GetText() or ""):match("^%s*(.-)%s*$"))
			self.clear:SetShown((self:GetText() or "") ~= "")
			if typed == query then return end
			query, listOffset = typed, 0
			wipe(tileStart)
			Draw()
		end })
	filter:SetHeight(SEARCH_H)
	filter:SetTextInsets(8, 22, 0, 0)
	filter.clear = Skin.GlyphButton(filter, "close", 9, L.FILTER_CLEAR, function() Empty(filter) end)
	filter.clear:SetPoint("RIGHT", filter, "RIGHT", -3, 0)
	filter.clear:Hide()
	placeList = CreateFrame("Frame", nil, window)
	placeBar = Skin.RowScroller(placeList, function(offset) ScrollTiles(offset + 1) end, { step = 1 })
	placeBar:SetPoint("TOPRIGHT", placeList, "TOPRIGHT", 0, 0)
	placeBar:SetPoint("BOTTOMRIGHT", placeList, "BOTTOMRIGHT", 0, 0)
	tiles = {}
	-- On the right, the place chosen: its banner, its views, and the groups' filters beside them.
	banner = Banner()
	views = Skin.Tabs(window, { { "groups", L.VIEW_GROUPS } }, function(key)
		view, listOffset = key, 0
		Draw()
	end)
	views:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -4)
	filterButton = Skin.SmallButton(window, L.FILTERS, function(self) ToggleFilters(self) end, L.FILTERS_TIP)
	filterButton:SetPoint("TOPRIGHT", banner, "BOTTOMRIGHT", 0, -7)
	showAllButton = Skin.SmallButton(window, L.FILTERS_CLEAR, function()
		ns.FilterClear()
		if filterCard and filterCard:IsShown() then FillFilters() end
		Draw()
	end, L.FILTERS_CLEAR_DESC)
	showAllButton:SetPoint("RIGHT", filterButton, "LEFT", -6, 0)
	window.place = ns.Place.Build(window)
	-- The list: the groups' cards, then the players alone (the wheel, or the controller's stick, scrolls it).
	list = CreateFrame("Frame", nil, window)
	list:SetClipsChildren(true) -- (its last entry cut at its foot)
	bar = Skin.RowScroller(list, function(offset)
		listOffset = offset
		DrawList()
	end, { parent = window, step = 1 })
	bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 6, 0)
	bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 6, 0)
	-- (before any search: what the page waits for, and the button that asks)
	empty = CreateFrame("Frame", nil, list)
	empty:SetAllPoints()
	empty.words = Skin.Text(empty, "GameFontNormal", "soft")
	empty.words:SetPoint("CENTER", empty, "CENTER", 0, 40)
	empty.words:SetWidth(400)
	empty.words:SetJustifyH("CENTER")
	empty.words:SetText(L.NOT_SEARCHED_LONG)
	empty.search = Skin.Button(empty, L.SEARCH, Refresh, "main", 200)
	empty.search:SetHeight(Skin.BUTTON.main)
	empty.search:SetPoint("CENTER", empty, "CENTER", 0, 0)
	Skin.Tooltip(empty.search, L.REFRESH_DESC)
	empty.status = Skin.Text(empty, "GameTooltipText", "soft")
	empty.status:SetPoint("TOP", empty.search, "BOTTOM", 0, -10)
	empty.noPlaces = Skin.Text(placeList, "GameFontNormal", "muted")
	empty.noPlaces:SetPoint("TOP", placeList, "TOP", 0, -40)
	empty.noPlaces:SetJustifyH("CENTER")
	empty.noPlaces:SetWordWrap(true)
	empty.noPlaces:SetText(L.NO_PLACES)
	-- The foot, quiet: the languages, Refresh and the age on the left; your listing on the right
	-- (laid by LayoutFoot: one line or two).
	footRule = Skin.Rule(window, false, 0.1)
	languageButton = Skin.SmallButton(window, LanguageLabel(), function(self) ToggleLanguages(self) end, L.GROUPLANG_TIP, FOOT_H)
	refreshButton = Skin.SmallButton(window, L.REFRESH, Refresh, L.REFRESH_DESC, FOOT_H)
	guildButton = Skin.SmallButton(window, "", function(self)
		local guild, place = rawget(_G, "WandererGuilds"), self.place
		if type(guild) == "table" and guild.ShowLevels and place then guild.ShowLevels(place.low, place.high > 0 and place.high or place.low) end
	end, L.IN_GUILD_DESC, FOOT_H)
	guildButton:Hide()
	ageText = Skin.Text(window, "GameTooltipText", "soft")
	ageText:SetJustifyH("LEFT")
	if ageText.SetWordWrap then ageText:SetWordWrap(false) end
	-- (the page's great action, as the family's other windows have theirs)
	signUp = Skin.Button(window, L.SIGN_UP_ANY, SignUpClick, "main")
	signUp:SetHeight(FOOT_H)
	Skin.Tooltip(signUp, SignUpTip)
	SaysWhy(signUp)
	mineText = Skin.Text(window, "GameTooltipTextSmall", "soft")
	mineText:SetJustifyH("RIGHT")
	if mineText.SetWordWrap then mineText:SetWordWrap(false) end
	-- The game's own window, in the heading of every page.
	gameWindow = Skin.SmallButton(window, Skin.GlyphText("move", "label") .. " " .. L.GAME_WINDOW, ns.OpenGameSaid, L.GAME_WINDOW_DESC)
	if game and (window.help or window.cog) then gameWindow:SetPoint("RIGHT", window.help or window.cog, "LEFT", -6, 0)
	else gameWindow:SetPoint("TOPRIGHT", window, "TOPRIGHT", -(margin + 54), -margin + 2) end
	ns.GameOpener(gameWindow, "WandererAdventuresGameWindow", window)
	-- The pages' own areas, in the place of the search's pieces (which they hide).
	for _, module in pairs(Areas()) do module.Build(window, rule, FIRST_W - 2 * margin, FIRST_H - RuleTop(margin) - 26 - margin) end
	searchParts = { placeList, banner, views, filter, list, signUp, languageButton, refreshButton, ageText, mineText, footRule, filterButton }
	for _, button in pairs(roleButtons) do searchParts[#searchParts + 1] = button end
	searchStates = { bar, showAllButton }
	-- (how old the results are, and Refresh's wait: told every second while the window is open)
	local clock = 0
	window:HookScript("OnUpdate", function(_, elapsed)
		clock = clock + elapsed
		if clock < 1 then return end
		clock = 0
		DrawAge()
	end)
	window:HookScript("OnHide", function()
		drawnSig = nil
		StopWaiting()
		if languageCard then languageCard:Hide() end
		if filterCard then filterCard:Hide() end
		filter:SetText("")
		filter:ClearFocus()
	end)
end

-- Every piece where it goes for this size: the places a quarter of the width, as many lines as the height gives; the banner taller
-- as the window is, the list as high as the window leaves it, the foot in one line or two. What is drawn from the size (the
-- places, the cards, the list's lines) is drawn again when it changed.
local function Layout(self, w, h)
	local margin = self.margin
	local inner = w - 2 * margin
	local ruleTop = RuleTop(margin)
	self.rule:SetPoint("TOPLEFT", self, "TOPLEFT", margin, -ruleTop)
	-- (the title up to the game's window button)
	self.title:SetWidth(math.max(160, inner - 68 - gameWindow:GetWidth() - 16))
	-- (in the game's look the pages share the bar with the game's window button)
	tabs.fit = Skin.GameWindows() and inner - gameWindow:GetWidth() - 90 or inner
	tabs:Layout()
	local roleH, roleW = RoleHeight(), math.floor((inner - 2 * GAP) / 3)
	for index, role in ipairs(ns.ROLES) do
		local box = roleButtons[role]
		box:SetSize(roleW, roleH)
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", self.rule, "BOTTOMLEFT", (index - 1) * (roleW + GAP), -GAP)
	end
	inLayout = true
	if self:IsShown() and not OwnArea(page) then
		DrawAge()
		DrawFoot()
	end
	footLines = LayoutFoot(inner)
	inLayout = false
	-- What is left between the roles and the foot: the places on the left, the place chosen on the right.
	local top = GAP + roleH + GAP
	local body = h - ruleTop - top - (12 + 10 + FootHeight(footLines) + margin + 6)
	local leftW = math.max(240, math.min(340, math.floor(inner * 0.28)))
	filter:SetWidth(leftW)
	filter:ClearAllPoints()
	filter:SetPoint("TOPLEFT", self.rule, "BOTTOMLEFT", 0, -top)
	placeList:ClearAllPoints()
	placeList:SetPoint("TOPLEFT", self.rule, "BOTTOMLEFT", 0, -(top + SEARCH_H + 8))
	placeList:SetSize(leftW, body - SEARCH_H - 8)
	empty.noPlaces:SetWidth(leftW - 30)
	local probe = Tile(1)
	tileW, tileH = leftW - 14, math.max(TILE_LEAST, Skin.LineHeight(probe.name) + math.max(17, Skin.LineHeight(probe.want)) + 18)
	tileCount = math.max(3, math.floor((body - SEARCH_H - 8 + TILE_GAP) / (tileH + TILE_GAP)))
	PlaceTiles()
	local rightW = inner - leftW - GAP
	bannerH = math.max(banner:Need(), math.min(170, math.floor(body * 0.24), body - 8 - VIEWS_H - LEAST_LIST))
	banner:ClearAllPoints()
	banner:SetPoint("TOPLEFT", self.rule, "BOTTOMLEFT", leftW + GAP, -top)
	banner:Fit(rightW, bannerH)
	local listTop = top + bannerH + 4 + VIEWS_H + 8
	listW, listH = rightW - 14, math.max(60, body - (listTop - top))
	perLine = math.max(1, math.min(2, math.floor((listW + CARD_GAP) / (CARD_LEAST * math.max(1, Skin.TextScale()) + CARD_GAP))))
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", self.rule, "BOTTOMLEFT", leftW + GAP, -listTop)
	list:SetSize(listW, listH)
	self.place:ClearAllPoints()
	self.place:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
	ns.Place.Layout(rightW, listH)
	footRule:ClearAllPoints()
	footRule:SetPoint("TOPLEFT", self.rule, "BOTTOMLEFT", 0, -(top + body + 12))
	footRule:SetPoint("RIGHT", self, "RIGHT", -margin, 0)
	empty.words:SetWidth(math.min(400, listW - 40))
	for _, module in pairs(Areas()) do module.Layout(inner, h - ruleTop - 10 - 16 - margin) end
	if not self:IsShown() then return end
	local signature = table.concat({ tileCount, tileW, bannerH, listW, listH, perLine }, ":")
	if signature == drawnSig then return end
	drawnSig = signature
	inLayout = true
	Draw()
	inLayout = false
end

local function Create()
	local margin = Skin.Margin() + 8
	local least = RuleTop(margin) + 3 * GAP + ROLE_SIZE + 20 + BANNER_LEAST + 12 + VIEWS_H + LEAST_LIST + 22 + FootHeight(2) + margin + 6
	Skin.Window({ name = "WandererAdventuresWindow", kicker = L.TITLE, title = L.HEAD_FIND, titleFont = "GameFontNormalLarge", settings = "module:adventures",
		help = L.HELP_TIP, helpPad = L.HELP_TIP_PAD, point = { "CENTER", UIParent, "CENTER", 0, 40 }, save = "adventuresPos", key = "adventures",
		width = FIRST_W, height = FIRST_H, minWidth = LEAST_W, minHeight = least, maxWidth = GREATEST_W, maxHeight = GREATEST_H,
		Build = Build, Layout = Layout, Refresh = function() Draw() end })
end

local function SayOff() ns.SayOff() end

function ns.Toggle()
	if not ns.On() then return SayOff() end
	ns.AdsAttach()
	if not window then Create() end
	window:Toggle()
end

function ns.Open(pageKey)
	if not ns.On() then return SayOff() end
	ns.AdsAttach()
	if not window then Create() end
	if pageKey and (ns.CATEGORIES[pageKey] or OwnArea(pageKey)) then page = pageKey end
	window:Open()
end
-- The place shown, on a boss of its own (from its banner: the one who has the key).
function ns.ShowBoss(activity, boss)
	view = "bosses"
	ns.Place.Pick(activity, boss)
	Draw()
end

-- A place of a page opened on what it shows ("groups", "bosses", "quests"), a boss chosen (from the Outfits module).
function ns.OpenPlace(pageKey, id, what, boss)
	if not ns.On() then return SayOff() end
	page = pageKey
	picked[pageKey], view, query = id, what or view, ""
	if filter then filter:SetText("") end
	if boss then ns.Place.Pick(ns.Activity(id), boss) end
	ns.Open(pageKey)
end
ns.Window = function() return window end -- (tests)
ns.Filter = function() return filter end -- (tests)
ns.Rows = function() return tileEntries, listEntries end -- (tests)
ns.Choose = function(id) picked[page], chosen[page] = id, id Draw() end -- (tests)
ns.Refresh = Refresh -- (tests)
ns.Tiles = function() return tiles end -- (tests)
ns.Cards = function() return cards, solos, talks end -- (tests)
ns.Banner = function() return banner end -- (tests)
ns.View = function(key) if key then view = key Draw() end return views end -- (tests)

-- Init ---------------------------------------------------------------------------------------------------------------

BINDING_HEADER_WANDERERADVENTURES = "Wanderer: " .. W.ModuleName("adventures")
BINDING_NAME_WANDERERADVENTURES_TOGGLE = L.TITLE
-- (the key does nothing before Init has passed Wanderer's API check)
function WandererAdventures_Toggle() if ns.ready then ns.Toggle() end end

function ns.Init()
	if not (W and W.RegisterModule) then return end
	-- Everything brought in line with the settings: this one turned on or off, another profile.
	local function Apply()
		ns.Listen(ns.On())
		ns.Loot.Listen(ns.On())
		ns.Access.Listen(ns.On())
		if not ns.On() and window then window:Hide() end
		ns.CandidatesCheck()
		ns.RefreshGameButton()
		ns.PlaceKey()
		ns.BookListen()
		ns.AdsChanged()
		Draw()
	end
	W.RegisterModule({
		key = "adventures",
		addon = ADDON,
		slash = "/wadventures",
		title = W.ModuleName("adventures"),
		news = L.NEWS_LINES,
		newSettings = { "ADVENTURES_SESSIONS" }, -- (what the version published before did not have)
		defaults = { enabled = true, gameButton = true, takeKey = true, book = true, sessions = true, runLine = true, runCard = true, ads = true },
		launcher = {
			label = L.TITLE,
			open = function() ns.Toggle() end,
			attention = function() return ns.CandidateCount() > 0 end,
			count = function() return ns.CandidateCount() end,
		},
		refresh = Apply,
		options = function(o)
			local enabled = o.Checkbox("adventures", "enabled", L.MODULE_SWITCH:format(W.ModuleName("adventures")), L.ENABLE_DESC, Apply)
			local on = o.IsOn("adventures", "enabled")
			o.Under(o.Button(L.TITLE, L.OPEN, L.OPEN_DESC, function()
				o.CloseSettings()
				ns.Open()
			end), enabled, on)
			o.Under(o.Checkbox("adventures", "takeKey", L.TAKE_KEY, L.TAKE_KEY_DESC, function() ns.PlaceKey() end), enabled, on)
			o.Under(o.Checkbox("adventures", "gameButton", L.GAME_BUTTON, L.GAME_BUTTON_DESC, function() ns.RefreshGameButton() end), enabled, on)
			local ads = o.Checkbox("adventures", "ads", L.ADS, L.ADS_DESC, function() ns.AdsChanged() end)
			o.Under(o.Needs(ads, function() ns.AdsAttach() return ns.Fed() end, L.MODULE_NEEDED:format(W.ModuleName("chat"))), enabled, on)
			local book = o.Checkbox("adventures", "book", L.BOOK, L.BOOK_DESC, function() ns.BookListen() end)
			o.Under(book, enabled, on)
			local bookOn = o.IsOn("adventures", "book")
			o.Under(o.Checkbox("adventures", "sessions", L.SESSIONS, L.SESSIONS_DESC, function() ns.Sessions.Listen() end), book, bookOn)
			o.Under(o.Checkbox("adventures", "runLine", L.RUN_LINE, L.RUN_LINE_DESC, function() ns.RunLineRefresh() end), book, bookOn)
			o.Under(o.Checkbox("adventures", "runCard", L.RUN_CARD, L.RUN_CARD_DESC, function() ns.RunLineRefresh() end), book, bookOn)
		end,
	})
	SLASH_WANDERERADVENTURES1 = "/wadventures"
	SlashCmdList.WANDERERADVENTURES = function(message) if not ns.BookSlash(message) then ns.Toggle() end end
	ns.Listen(ns.On())
	ns.Loot.Init()
	ns.InitGearOffers()
	ns.Loot.Listen(ns.On())
	ns.Access.Listen(ns.On())
	ns.BookListen()
	ns.HookSearch()
	ns.AdsAttach()
	ns.WatchGameWindow()
	ns.ready = true
	ns.WatchKeys()
end

if W and W.WhenLoaded then W.WhenLoaded(ADDON, ns.Init) end
