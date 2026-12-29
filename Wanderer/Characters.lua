local _, ns = ...

-- The characters of this account, as Wanderer met them: name, realm, class,
-- faction, level, gold, when last seen. Kept in the account's saved variables
-- and read by the modules (your gold on every character, what another
-- one carries, a letter's recipient). Nothing is guessed: a character is
-- known once it has logged in with Wanderer.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local function Ledger()
	local root = ns.root
	if not root then return nil end
	root.characters = type(root.characters) == "table" and root.characters or {}
	return root.characters
end

-- The account's overview: rested experience, professions, their cooldowns ----------------------------------
-- Read while a character plays and kept with its line; while it is away, its rested experience grows as the
-- game makes it grow (5 % of a level each 8 hours in an inn or a city, a quarter of that elsewhere, a level and
-- a half at most): an estimate until it logs in again.
local RESTED_RATE = 0.05 / (8 * 3600) -- of a level, each second resting
local RESTED_OUTSIDE = 0.25
local RESTED_MOST = 1.5
local CEILING_TOP = 300 -- the last rank of a profession: no trainer above it

-- The cooldowns of professions worth a look from another character: the transmutes (one cooldown for all),
-- the mooncloth, the salt shaker (an item's).
local COOLDOWNS = {
	{ spells = { 17187, 11479, 11480, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566 }, cut = true },
	{ spells = { 18560 } },
	{ item = 15846 },
}

-- When a cooldown ends (time()), from the game's start and duration (GetTime()); now when it is not running.
local function ReadyAt(start, duration)
	start, duration = Clean(start), Clean(duration)
	if not (start and duration) then return nil end
	if start <= 0 or duration <= 2 then return time() end -- (a global cooldown aside)
	return time() + math.max(0, math.floor(start + duration - GetTime()))
end

local function SpellReadyAt(id)
	local api = C_Spell and C_Spell.GetSpellCooldown
	if api then
		local info = Safe(api, id)
		if type(info) == "table" then return ReadyAt(info.startTime, info.duration) end
		return nil
	end
	return ReadyAt(Safe(GetSpellCooldown, id))
end

-- This character's cooldowns it can use: { { name, ready } } (ready: time()).
local function Cooldowns()
	local list = {}
	for _, cooldown in ipairs(COOLDOWNS) do
		if cooldown.item then
			if U.ItemCount(cooldown.item) > 0 then
				local api = C_Container and C_Container.GetItemCooldown or GetItemCooldown
				local ready = ReadyAt(Safe(api, cooldown.item))
				local name = U.ItemName(cooldown.item)
				if ready and name then list[#list + 1] = { name = name, ready = ready } end
			end
		else
			for _, id in ipairs(cooldown.spells) do
				if Clean(Safe(IsPlayerSpell, id)) then
					local name = U.SpellName(id)
					-- ("Transmute: Arcanite": the words before the colon name them all)
					if name and cooldown.cut then name = name:match("^(.-)%s*:") or name:match("^(.-)\239\188\154") or name end
					local ready = SpellReadyAt(id)
					if name and name ~= "" and ready then list[#list + 1] = { name = name, ready = ready } end
					break
				end
			end
		end
	end
	return list
end

-- This character's professions: { { name, rank, max } }.
local function Crafts()
	local list = {}
	for _, craft in ipairs(U.Professions()) do
		-- (a rank the game does not give: left out)
		if craft.rank > 0 or craft.max then list[#list + 1] = { name = craft.name, rank = craft.rank, max = craft.max or 0 } end
	end
	return list
end

-- A profession at its ceiling: a trainer teaches the next rank.
function ns.AtCeiling(craft)
	local rank, max = tonumber(craft.rank), tonumber(craft.max)
	return rank ~= nil and max ~= nil and max > 0 and max < CEILING_TOP and rank >= max
end

-- A character's rested experience, as a share of a level (1.5 at most), and whether it is estimated (away
-- since it was read); nil when unknown or at the last level.
function ns.RestedShare(entry, now)
	if type(entry) ~= "table" then return nil end
	local rested, most = tonumber(entry.rested), tonumber(entry.xpMax)
	if not (rested and most and most > 0) then return nil end
	now = now or time()
	local share = rested / most
	local since = now - (tonumber(entry.restedAt) or now)
	local estimated = since > 60
	if estimated then share = share + since * RESTED_RATE * (entry.resting and 1 or RESTED_OUTSIDE) end
	return math.min(RESTED_MOST, share), estimated
end

-- The modules' lines in a character's hover (W.CharacterLine): fn(character key) -> { text, r, g, b, chip } or
-- nil. key: one provider for that kind of line (a new one takes its place).
local providers = {}

function ns.CharacterLine(fn, key) U.Provide(providers, fn, key) end

-- The modules' lines of a character, in their order (one failing: left out).
function ns.CharacterLines(key)
	local lines = {}
	for _, provider in ipairs(providers) do
		local ok, line = pcall(provider.fn, key)
		if ok and type(line) == "table" and type(line.text) == "string" and line.text ~= "" then lines[#lines + 1] = line end
	end
	return lines
end

-- Where it stands, for its card's picture: the game's map of the zone or the dungeon, and the place's name. The game
-- says nothing while it loads or leaves: the last place known is kept.
local function Where(entry)
	local place = Clean(Safe(GetRealZoneText))
	if not place or place == "" then return end
	local map, zone
	if Clean(Safe(IsInInstance)) then
		local _, _, _, _, _, _, _, instance = Safe(GetInstanceInfo)
		map = Clean(instance)
	else
		zone = C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	end
	if not (map or zone) then return end
	entry.place, entry.map, entry.zone = place, map, zone
end

-- This character, as it is now (level: the new one, from PLAYER_LEVEL_UP; UnitLevel still says the old one).
local function Note(level, leaving)
	local ledger = Ledger()
	if not ledger then return end
	local key = ns.CharacterKey()
	local entry = type(ledger[key]) == "table" and ledger[key] or {}
	ledger[key] = entry
	-- (its whole name: WoW Forever's names may have several words)
	entry.name = Clean(U.FullName("player")) or Clean(Safe(UnitName, "player")) or entry.name
	entry.realm = Clean(Safe(GetRealmName)) or entry.realm
	local _, class = Safe(UnitClass, "player")
	entry.class = Clean(class) or entry.class
	entry.faction = Clean(Safe(UnitFactionGroup, "player")) or entry.faction
	local _, race = Safe(UnitRace, "player")
	entry.race, entry.sex = Clean(race) or entry.race, Clean(Safe(UnitSex, "player")) or entry.sex
	if not leaving then Where(entry) end
	entry.level = Clean(level) or Clean(Safe(UnitLevel, "player")) or entry.level
	-- (leaving the world, the game says 0: the last amount heard kept)
	if not leaving then entry.money = Clean(Safe(GetMoney)) or entry.money end
	entry.seen = time()
	-- Its rested experience now, and where it rests (an inn, a city: the faster way).
	local last = Clean(Safe(GetMaxPlayerLevel)) or 60
	local most = Clean(Safe(UnitXPMax, "player"))
	if (tonumber(entry.level) or 0) < last and most and most > 0 then
		entry.rested, entry.xpMax = Clean(Safe(GetXPExhaustion)) or 0, most
		entry.resting = Clean(Safe(IsResting)) and true or nil
		entry.restedAt = entry.seen
	else
		entry.rested, entry.xpMax, entry.resting, entry.restedAt = nil, nil, nil, nil
	end
	local crafts = Crafts()
	if crafts[1] or not entry.crafts then entry.crafts = crafts end
	entry.cooldowns = Cooldowns()
end

-- Every character known, the last seen first: { key, name, realm, class, faction, level, money, seen, me, main }.
-- `others`: without this one.
function ns.Characters(others)
	local list = {}
	local me = ns.CharacterKey()
	for key, entry in pairs(Ledger() or {}) do
		if type(entry) == "table" and entry.name and not (others and key == me) then
			list[#list + 1] = { key = key, name = entry.name, realm = entry.realm, class = entry.class, faction = entry.faction,
				level = entry.level, money = entry.money, seen = entry.seen, me = key == me, main = entry.main == true, entry = entry }
		end
	end
	table.sort(list, function(a, b) return (a.seen or 0) > (b.seen or 0) end)
	return list
end

-- The profile a character plays with outside the places' own: the one it chose, else its own (nil: none yet).
function ns.CharacterProfile(key)
	local root = ns.root
	if not (root and key and type(root.profiles) == "table") then return nil end
	local chosen = type(root.profileKeys) == "table" and root.profileKeys[key]
	if chosen and root.profiles[chosen] then return chosen end
	local own = type(root.ownProfile) == "table" and root.ownProfile[key]
	if own and root.profiles[own] then return own end
end

-- The other characters whose settings this one can copy (each has a profile), the last seen first.
function ns.CopyableCharacters()
	local list = {}
	for _, who in ipairs(ns.Characters(true)) do
		if ns.CharacterProfile(who.key) then list[#list + 1] = who end
	end
	return list
end

-- A character's place in the order of creation: the counter of its identity in the game (made earlier, lower).
local function Made(key)
	local counter = type(key) == "string" and key:match("^Player%-%d+%-(%x+)$")
	return counter and tonumber(counter, 16) or math.huge
end

-- The main character among a list (every one known by default): the one you marked, else the highest level,
-- then the oldest, then the last seen.
function ns.MainCharacter(list)
	list = list or ns.Characters()
	for _, who in ipairs(list) do
		if who.main then return who end
	end
	local best
	for _, who in ipairs(list) do
		if not best then
			best = who
		else
			local level, bestLevel = tonumber(who.level) or 0, tonumber(best.level) or 0
			if level > bestLevel or (level == bestLevel and Made(who.key) < Made(best.key)) then best = who end
		end
	end
	return best
end

-- Marked as your main character (on: true or false; nil: the other way round); one at a time.
function ns.SetMainCharacter(key, on)
	local ledger = Ledger()
	local entry = ledger and key and ledger[key]
	if type(entry) ~= "table" then return end
	if on == nil then on = not entry.main end
	for _, other in pairs(ledger) do
		if type(other) == "table" then other.main = nil end
	end
	entry.main = on and true or nil
end

-- A character let go (deleted, or not yours any more): its line gone, and all it kept with it.
-- (the modules told, to let go of what they keep for it: W.OnCharacterForgotten(fn(key)))
local forgotten = U.Signal()
function ns.OnCharacterForgotten(fn)
	if type(fn) == "function" then forgotten.On(fn) end
end

-- Its own profile and those of its places, named after it, gone unless someone else plays with them.
local function OwnProfiles(root, key)
	local own = type(root.ownProfile) == "table" and root.ownProfile[key]
	if not (own and type(root.profiles) == "table") then return {} end
	local mine, suffix = { [own] = true }, " (" .. own .. ")"
	for _, kind in ipairs({ "world", "city", "dungeon" }) do mine[ns.L["PLACE_PROFILE_" .. kind:upper()] .. suffix] = true end
	for _, name in pairs(type(root.placeProfiles) == "table" and root.placeProfiles[key] or {}) do
		if name:sub(-#suffix) == suffix then mine[name] = true end
	end
	return mine
end

local function DropUnused(root, names)
	for _, name in pairs(root.ownProfile or {}) do names[name] = nil end
	for _, name in pairs(root.profileKeys or {}) do names[name] = nil end
	for _, places in pairs(root.placeProfiles or {}) do
		for _, name in pairs(places) do names[name] = nil end
	end
	for name in pairs(names) do
		if name ~= ns.profileName then root.profiles[name] = nil end
	end
end

function ns.ForgetCharacter(key)
	local root = ns.root
	-- (never the one you play)
	if not (root and key) or key == ns.CharacterKey() then return end
	local profiles = OwnProfiles(root, key)
	for _, name in ipairs(ns.BY_CHARACTER) do
		if type(root[name]) == "table" then root[name][key] = nil end
	end
	DropUnused(root, profiles)
	forgotten.Fire(key)
end

-- The window: a card for each character, on the picture of the place where it rests. Those something waits for first
-- (a cooldown ready, a letter about to leave, a profession at its ceiling), said in gold on their card; then the
-- richest first. The rest under the mouse. A right click (or the card's "⋯") gives a small card: mark the main
-- character, the one a new character can copy (its chip gold when marked, grey when found by itself), or forget
-- another one (asked first).
local WIDTH, HEIGHT = 700, 470
local CARD_LEAST, GAP, PAD, FACE = 280, 8, 10, 44 -- (as many cards side by side as there is room for)
local window, area

local function Tall(text) return math.ceil(U.Measure(text, "GetStringHeight", 13)) end

-- What waits for a character: { { words, r, g, b } }, the most pressing first.
local function Waiting(who, now)
	local L, Skin, entry = ns.L, ns.Skin, who.entry or {}
	local list, ready, full = {}, {}, {}
	local gold = { Skin.RGB("gold") }
	for _, line in ipairs(ns.CharacterLines(who.key)) do
		if type(line.chip) == "string" and line.chip ~= "" then
			local r, g, b = tonumber(line.r), tonumber(line.g), tonumber(line.b)
			local whole = r and g and b
			list[#list + 1] = { line.chip, whole and r or gold[1], whole and g or gold[2], whole and b or gold[3] }
		end
	end
	for _, cooldown in ipairs(type(entry.cooldowns) == "table" and entry.cooldowns or {}) do
		if (tonumber(cooldown.ready) or now) <= now then ready[#ready + 1] = cooldown.name end
	end
	for _, craft in ipairs(type(entry.crafts) == "table" and entry.crafts or {}) do
		if ns.AtCeiling(craft) then full[#full + 1] = craft.name end
	end
	if ready[1] then list[#list + 1] = { L.CHARACTERS_COOLDOWN_READY:format(table.concat(ready, ", ")), gold[1], gold[2], gold[3] } end
	if full[1] then list[#list + 1] = { L.CHARACTERS_AT_CEILING:format(table.concat(full, ", ")), gold[1], gold[2], gold[3] } end
	return list
end

-- Every character: those waited for, then the others, the richest first in each.
local function Sorted()
	local all, now = ns.Characters(), time()
	for _, who in ipairs(all) do who.waits = Waiting(who, now) end
	table.sort(all, function(a, b)
		local first, second = a.waits[1] ~= nil, b.waits[1] ~= nil
		if first ~= second then return first end
		if (a.money or 0) ~= (b.money or 0) then return (a.money or 0) > (b.money or 0) end
		return a.key < b.key
	end)
	return all
end

-- A character's lines on hover: its realm, where it rests, its rested experience, professions (at their ceiling in
-- gold), cooldowns, the modules' lines (its letters leaving); then what a click does.
local function Overview(who)
	local L, Skin, entry, now = ns.L, ns.Skin, who.entry or {}, time()
	local tip = { who.realm or who.name }
	if type(entry.place) == "string" then tip[#tip + 1] = entry.place end
	local share, estimated = ns.RestedShare(entry, now)
	if share then
		tip[#tip + 1] = (estimated and L.CHARACTERS_RESTED_ABOUT or L.CHARACTERS_RESTED_TIP):format(math.floor(share * 100 + 0.5))
	end
	for _, craft in ipairs(type(entry.crafts) == "table" and entry.crafts or {}) do
		local line = L.CHARACTERS_CRAFT:format(craft.name, craft.rank, craft.max)
		if ns.AtCeiling(craft) then line = line .. "  " .. Skin.Colorize(L.CHARACTERS_CEILING, "gold") end
		tip[#tip + 1] = line
	end
	for _, cooldown in ipairs(type(entry.cooldowns) == "table" and entry.cooldowns or {}) do
		local ready = tonumber(cooldown.ready) or now
		if ready <= now then
			tip[#tip + 1] = Skin.Colorize(L.CHARACTERS_COOLDOWN_READY:format(cooldown.name), "gold")
		else
			tip[#tip + 1] = L.CHARACTERS_COOLDOWN_IN:format(cooldown.name, U.Ago(ready - now))
		end
	end
	for _, line in ipairs(ns.CharacterLines(who.key)) do
		local r, g, b = tonumber(line.r), tonumber(line.g), tonumber(line.b)
		tip[#tip + 1] = r and g and b and U.Colorize(line.text, r, g, b) or line.text
	end
	tip[#tip + 1] = Skin.Colorize(U.UsingPad() and L.CHARACTERS_MAIN_TIP_PAD or L.CHARACTERS_MAIN_TIP, "muted")
	return tip
end

local Draw

-- A character's choices (right click, "⋯"): main or not, forget (another one, asked first).
local function CharacterCard(card, who)
	local L, Skin = ns.L, ns.Skin
	local rows = {
		{ text = who.main and L.CHARACTERS_MAIN_UNMARK or L.CHARACTERS_MAIN_MARK, glyph = "star", onClick = function()
			ns.SetMainCharacter(who.key, not who.main)
			Draw()
		end },
	}
	if not who.me then
		rows[#rows + 1] = { text = L.FORGET, glyph = "close", role = "bad", onClick = function()
			Skin.Ask(L.CHARACTERS_FORGET_ASK:format(who.name), function()
				ns.ForgetCharacter(who.key)
				Draw()
			end)
		end }
	end
	Skin.ActionCard(card, { title = who.name, rows = rows, atCursor = true })
end

local function MakeCard()
	local Skin = ns.Skin
	local card = CreateFrame("Button", nil, area.canvas)
	card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	Skin.Picture(card)
	card.edges = Skin.Edges(card, 1, 1, 1, 0.1)
	card.hover = card:CreateTexture(nil, "HIGHLIGHT")
	card.hover:SetAllPoints()
	Skin.HoverTint(card.hover)
	card.face = Skin.RoundPortrait(card, FACE)
	card.face:SetPoint("TOPLEFT", card, "TOPLEFT", PAD, -PAD)
	card.crest = card:CreateTexture(nil, "OVERLAY")
	card.crest:SetSize(18, 18)
	card.crest:SetPoint("BOTTOMRIGHT", card.face, "BOTTOMRIGHT", 4, -3)
	card.chip = Skin.Chip(card)
	card.chip:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -8)
	local function Line(template, role)
		local text = Skin.Text(card, template, role)
		text:SetJustifyH("LEFT")
		return text
	end
	card.name = Line("GameFontNormal", "text")
	card.cells = { level = Line("GameTooltipTextSmall", "soft"), place = Line("GameTooltipTextSmall", "muted"),
		crafts = Line("GameTooltipTextSmall", "soft"), money = Line("GameTooltipText", "text"), seen = Line("GameTooltipTextSmall", "soft") }
	for _, text in ipairs({ card.name, card.cells.place, card.cells.money }) do text:SetWordWrap(false) end
	card.cells.seen:SetJustifyH("RIGHT")
	card.waits = {}
	card.more = Skin.RowMore(card, function(owner) CharacterCard(owner, owner.entry.who) end)
	card.more:ClearAllPoints()
	card.more:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -4, 26)
	-- (its right click: the character's choices, the pad's top button)
	card.padRight = true
	card:SetScript("OnClick", function(self, mouse)
		if mouse == "RightButton" then CharacterCard(self, self.entry.who) end
	end)
	Skin.Tooltip(card, function(self) return self.entry.tip end)
	return card
end

-- What a card says, laid down for its width; the height it needs.
local function FillCard(card, who, width, main)
	local L, Skin, entry = ns.L, ns.Skin, who.entry or {}
	local cells = card.cells
	card.entry = { key = who.key, who = who, name = who.name, tip = Overview(who), waits = who.waits }
	local isMain = main and main.key == who.key
	if isMain then card.chip:Set(L.CHARACTERS_MAIN, who.main and "gold" or "grey")
	else card.chip:Set(who.me and L.YOU or nil, "grey") end
	if who.me then card.edges.Color(Skin.RGB("gold", 0.6)) else card.edges.Color(1, 1, 1, 0.1) end
	-- (its race's portrait with the class's crest on it; the race not known, or without a portrait: the crest alone)
	card.face:SetTexCoord(0, 1, 0, 1)
	local face = ns.DrawRacePortrait(card.face, entry.race, entry.sex)
	card.crest:SetShown(face and Skin.ClassIcon(card.crest, who.class) or false)
	local shown = face or Skin.ClassIcon(card.face, who.class)
	card.face:SetShown(shown and true or false)
	card.face.ring:SetShown(shown and card.face.ringShown and true or false)
	local text = shown and PAD + FACE + 12 or PAD

	local y = PAD
	local function Put(words, x, gap, wide)
		words:ClearAllPoints()
		words:SetPoint("TOPLEFT", card, "TOPLEFT", x, -(y + gap))
		words:SetWidth(math.max(20, wide or width - x - PAD))
		y = y + gap + Tall(words)
	end
	local r, g, b = U.ClassColor(who.class)
	card.name:SetText(who.name)
	if r then card.name:SetTextColor(r, g, b) else card.name:SetTextColor(Skin.RGB("text")) end
	Put(card.name, text, 0, width - text - PAD - (card.chip:IsShown() and card.chip:GetWidth() + 4 or 0))
	local share, estimated = ns.RestedShare(entry)
	local words = tonumber(who.level) and L.JOURNEY_LEVEL:format(who.level) or ""
	if share then
		local rest = share >= 0.005 and (estimated and L.CHARACTERS_REST_ABOUT or L.CHARACTERS_REST):format(math.floor(share * 100 + 0.5))
		words = rest and (words ~= "" and words .. "   " or "") .. (share >= RESTED_MOST and Skin.Colorize(rest, "gold") or rest) or words
	end
	cells.level:SetText(words)
	cells.level:SetShown(words ~= "")
	if words ~= "" then Put(cells.level, text, 3) end
	local place = type(entry.place) == "string" and entry.place or ""
	cells.place:SetText(place)
	cells.place:SetShown(place ~= "")
	if place ~= "" then Put(cells.place, text, 2) end
	if shown then y = math.max(y, PAD + FACE + 2) end
	-- What waits for it.
	for index = 1, math.max(#who.waits, #card.waits) do
		local line, wait = card.waits[index], who.waits[index]
		if wait and not line then
			line = { sign = Skin.Glyph(card, "star", 12), text = Skin.Text(card, "GameTooltipText", "gold") }
			line.text:SetJustifyH("LEFT")
			card.waits[index] = line
		end
		line.sign:SetShown(wait ~= nil)
		line.text:SetShown(wait ~= nil)
		if wait then
			line.text:SetText(wait[1])
			line.text:SetTextColor(wait[2], wait[3], wait[4])
			line.sign:SetVertexColor(wait[2], wait[3], wait[4])
			Put(line.text, PAD + 18, index == 1 and 7 or 3)
			line.sign:ClearAllPoints()
			line.sign:SetPoint("TOPLEFT", line.text, "TOPLEFT", -17, -1)
		end
	end
	local crafts = {}
	for _, craft in ipairs(type(entry.crafts) == "table" and entry.crafts or {}) do
		local said = L.CHARACTERS_RANK:format(craft.name, craft.rank)
		crafts[#crafts + 1] = ns.AtCeiling(craft) and Skin.Colorize(said, "gold") or said
	end
	cells.crafts:SetText(table.concat(crafts, "   "))
	cells.crafts:SetShown(crafts[1] ~= nil)
	if crafts[1] then Put(cells.crafts, PAD, 7) end
	-- Its gold and when it was last seen, at the card's foot.
	cells.money:SetText(U.Coins(who.money or 0))
	cells.seen:SetText(who.seen and not who.me and U.AgoWords(time() - who.seen) or "")
	return y + 8 + math.max(Tall(cells.money), Tall(cells.seen)) + PAD
end

Draw = function()
	if not (window and window:IsShown()) then return end
	local L, Skin = ns.L, ns.Skin
	local all = Sorted()
	local total, waited = 0, 0
	for _, who in ipairs(all) do
		total = total + (who.money or 0)
		if who.waits[1] then waited = waited + 1 end
	end
	local main = #all > 1 and ns.MainCharacter(all)
	local room = math.max(120, area:GetWidth() - Skin.SCROLL_WIDTH - 4)
	local least = CARD_LEAST * (1 + (math.max(1, Skin.TextScale()) - 1) * 0.6)
	local across = math.max(1, math.floor((room + GAP) / (least + GAP)))
	local wide = math.floor((room - (across - 1) * GAP) / across)
	local y, at = 0, 1
	for index, head in ipairs(area.heads) do
		local first, last = index == 1 and 1 or waited + 1, index == 1 and waited or #all
		-- (nobody waited for: a single group, nothing to tell apart)
		local said = waited > 0 and first <= last
		head:SetShown(said)
		if said then
			if y > 0 then y = y + 10 end
			head:ClearAllPoints()
			head:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 2, -y)
			y = y + Tall(head) + 6
		end
		while at <= last do
			local tallest, row = 0, {}
			for column = 1, across do
				local who = at <= last and all[at]
				if not who then break end
				local card = area.cards[at] or MakeCard()
				area.cards[at] = card
				row[column] = card
				tallest = math.max(tallest, FillCard(card, who, wide, main))
				at = at + 1
			end
			for column, card in ipairs(row) do
				local entry = card.entry.who.entry or {}
				card:ClearAllPoints()
				card:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", (column - 1) * (wide + GAP), -y)
				card:SetSize(wide, tallest)
				card:Paint({ map = entry.map, zone = entry.zone }, wide * 0.62, tallest - 2)
				card.cells.money:ClearAllPoints()
				card.cells.money:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", PAD, PAD - 1)
				card.cells.seen:ClearAllPoints()
				card.cells.seen:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -PAD, PAD)
				card:Show()
			end
			y = y + tallest + GAP
		end
	end
	for index = #all + 1, #area.cards do
		area.cards[index]:Hide()
		area.cards[index].entry = nil
	end
	area.empty:SetShown(#all <= 1)
	if #all <= 1 then
		area.empty:ClearAllPoints()
		area.empty:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 4, -(y + 8))
		area.empty:SetWidth(room - 8)
		y = y + 8 + Tall(area.empty) + 4
	end
	area:SetTotal(y)
	window.total:SetText(#all > 1 and L.CHARACTERS_TOTAL:format(U.Coins(total)) or "")
end

local function Build(self)
	local Skin, L = ns.Skin, ns.L
	window = self
	area = Skin.Scroller(self, { inside = true })
	area:EnableMouse(true)
	area:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -12)
	area.cards = {}
	area.heads = { Skin.Caps(area.canvas, L.CHARACTERS_HEAD_WAITED, "gold"), Skin.Caps(area.canvas, L.CHARACTERS_HEAD_OTHERS, "kicker") }
	area.empty = Skin.Text(area.canvas, "GameTooltipText", "muted")
	area.empty:SetJustifyH("LEFT")
	area.empty:SetText(L.CHARACTERS_EMPTY)
	self.area = area
	self.total = Skin.Text(self, "GameTooltipText", "gold")
	self.total:SetJustifyH("RIGHT")
	-- (the heading's room: its kicker and title; in the game look they stand in the game's title bar, the
	-- invisible title's foot about 20 under the window's top)
	self.headRoom = Skin.GameWindows() and 20 or self.margin + 30
	self.footRoom = 8 + math.max(18, Skin.LineHeight(self.total) + 4) + self.margin
	self:HookScript("OnShow", function()
		Note()
		Draw()
	end)
end

-- The cards take the width and the height the window has.
local function Layout(self, width, height)
	area:SetSize(width - self.margin * 2, height - self.headRoom - 12 - self.footRoom)
	self.total:SetPoint("TOPRIGHT", area, "BOTTOMRIGHT", -ns.Skin.SCROLL_WIDTH - 4, -8)
	Draw()
end

local function Create()
	ns.Skin.Window({ name = "WandererCharacters", title = ns.L.YOUR_CHARACTERS, settings = "profiles", help = ns.L.CHARACTERS_HELP,
		point = { "CENTER", UIParent, "CENTER", 0, 40 }, save = "charactersPos", key = "characters",
		width = WIDTH, height = HEIGHT, minWidth = 440, maxWidth = 1300, minHeight = 300, maxHeight = 1100, Build = Build, Layout = Layout })
end

function ns.ToggleCharacters()
	if not ns.root then return end
	if not window then Create() end
	window:Toggle()
end

function ns.InitCharacters()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_MONEY", "PLAYER_LEVEL_UP", "PLAYER_LOGOUT", "PLAYER_UPDATE_RESTING",
		"SKILL_LINES_CHANGED", "ZONE_CHANGED_NEW_AREA" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event, level)
		Note(event == "PLAYER_LEVEL_UP" and level or nil, event == "PLAYER_LOGOUT")
		Draw()
	end)
end
