local _, ns = ...

-- The bestiary's first page, a hunter's book by region: the places on the left over their pictures, by what you can do now; on the right
-- the chosen one: its banner, the next creature to hunt, then all its creatures as round faces, those you met first, the others in shadow.
-- What it tells is Regions.lua's; the pieces are the core's (Journey.lua).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local L = ns.L

local Page = {}
ns.RegionsPage = Page

local GAP, PAD = 12, 14
local LIST_LEAST, LIST_MOST = 215, 320
local FACE, CELL, SHADE = 34, 226, 44 -- (a face; a met creature's room, a shadow's)
local EVENTS = { "ZONE_CHANGED_NEW_AREA", "PLAYER_LEVEL_UP" }
local HEADS = { here = "GROUP_HERE", level = "AT_LEVEL", later = "JOURNEY_LATER", easy = "GROUP_EASY", whole = "GROUP_WHOLE" }
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local window, page, list, panel, area, story, line
local entries, picked, shown = {}, nil, nil -- (the list's lines; the region clicked; the region drawn)
local cells, shades = {}, {}
local laid = false

-- A creature's face: in a ring the colour of its rank (gold elite, blue rare, red boss); a question mark, faint, before you met it.
local RING = { [1] = { "gold", 0.85 }, [2] = { "blue", 0.9 }, [3] = { "bad", 0.9 }, [4] = { "blue", 0.9 } } -- (a role, its alpha)
function ns.DrawFace(round, creature, met)
	if not (met and ns.Portrait(round, creature)) then round:SetTexture(UNKNOWN_ICON) end
	round:SetAlpha(met and 1 or 0.45)
	if round.ringShown == false then return end
	local ring = met and RING[creature.rank]
	round.ring:Show()
	if ring then round.ring:SetVertexColor(Skin.RGB(ring[1], ring[2])) else round.ring:SetVertexColor(1, 1, 1, met and 0.3 or 0.15) end
end

-- What the mouse says of a creature you never met: where it lives, unless the surprise keeps it.
function ns.ShadowTip(creature)
	if ns.Hidden(creature, false) then return { L.NOT_MET, L.SURPRISE_KEPT } end
	local where = {}
	for _, zone in ipairs(creature.zones) do where[#where + 1] = U.AreaName(zone) or "?" end
	return { L.NOT_MET, L.LIVES_IN:format(table.concat(where, ", ")) }
end

-- (its card beside the window; the same click puts it away)
function ns.ToggleCard(id, beside)
	if ns.CardShown() == id and ns.CardOwner() == beside then return ns.HideCard() end
	ns.ShowCard(id, beside)
	ns.Redraw()
end

-- (words as large as chosen ask for more room)
local function Grown(size) return math.floor(size * math.max(1, Skin.TextScale()) + 0.5) end
local function Span(region) return region.low == region.high and tostring(region.low) or region.low .. "-" .. region.high end
local function Count(region) return L.PLACE_COUNT:format(U.Thousands(region.met), U.Thousands(region.of), U.Thousands(region.killed)) end

local function Tile(region)
	return { name = region.name, word = Span(region) .. U.SEPARATOR .. L.JOURNEY_COUNT:format(region.met, region.of), art = { area = region.area }, far = region.far,
		sign = region.whole and "check" or nil, signRole = "good", share = region.met / region.of, tip = Count(region) }
end

-- The next hunt -----------------------------------------------------------------------------------------------------

local function DrawNext(region)
	local what, found, met = ns.NextHunt(region)
	if what == "hunt" then
		local kind = ns.KindName(found)
		local name = met and found.name or L.HUNT_UNKNOWN
		local where = L.LEVEL_SOME:format(ns.Levels(found)) .. (kind and U.SEPARATOR .. kind or "") .. (met and U.SEPARATOR .. L.STRIP_NONE or "")
		local function Card() ns.ToggleCard(found.id, window) end
		local map, x, y
		if region.areas[found.place[3] or false] then map, x, y = ns.PlaceOnMap(found) end
		local card = { L.OPEN_CARD, Card, quiet = true }
		return story:Now({ caption = L.HUNT_NEXT, name = name, where = where, bright = true, run = Card, tip = { name, L.OPEN_CARD },
			sign = function(texture)
				if not (met and ns.Portrait(texture, found)) then texture:SetTexture(UNKNOWN_ICON) end
			end,
			buttons = map and x and { { L.GO_THERE, function() ns.GoTo(map, x, y, met and found.name or L.UNKNOWN_NAME) end, ns.PlaceTip() }, card } or { card } })
	elseif what == "later" then
		return story:Now({ caption = L.HUNT_NEXT, name = L.JOURNEY_BACK_AT:format(found), where = L.HUNT_LATER, sign = Skin.GlyphSign("dot", "muted") })
	elseif what == "secret" then
		return story:Now({ caption = L.HUNT_NEXT, name = L.HUNT_SECRET:format(found), where = L.HUNT_SECRET_DESC, sign = Skin.GlyphSign("star", "gold") })
	end
	story:Now({ caption = L.DONE, name = L.HUNT_DONE, where = L.HUNT_DONE_DESC, sign = Skin.GlyphSign("check", "good") })
end

-- The faces ---------------------------------------------------------------------------------------------------------

local function Cell(named)
	local cell = CreateFrame("Button", nil, area.canvas)
	cell.ground = cell:CreateTexture(nil, "BACKGROUND")
	cell.ground:SetAllPoints()
	cell.ground:SetColorTexture(Skin.RGB("gold", 0.14))
	local hover = cell:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	hover:SetColorTexture(1, 1, 1, Skin.HOVER)
	cell.face = Skin.RoundPortrait(cell, FACE)
	cell.words = Skin.Text(cell, "GameTooltipTextSmall", named and "soft" or "muted")
	cell.words:SetWordWrap(false)
	if named then
		cell.face:SetPoint("LEFT", 4, 0)
		cell.name = Skin.Text(cell, "GameTooltipText", "text")
		cell.name:SetPoint("BOTTOMLEFT", cell.face, "RIGHT", 9, 1)
		cell.name:SetPoint("RIGHT", -4, 0)
		cell.name:SetJustifyH("LEFT")
		cell.name:SetWordWrap(false)
		cell.words:SetPoint("TOPLEFT", cell.face, "RIGHT", 9, -2)
		cell.words:SetPoint("RIGHT", -4, 0)
		cell.words:SetJustifyH("LEFT")
	else
		cell.face:SetPoint("TOP", 0, -3)
		cell.words:SetPoint("TOP", cell.face, "BOTTOM", 0, -3)
	end
	cell:SetScript("OnClick", function(self)
		Skin.Play("click")
		ns.ToggleCard(self.entry.id, window)
	end)
	Skin.Tooltip(cell, function(self)
		local one = self.entry
		if not one.met then return ns.ShadowTip(one.creature) end
		return { one.creature.name, { self.words:GetText() or "", Skin.RGB("text") }, { L.OPEN_CARD, Skin.RGB("gold") } }
	end)
	return cell
end

local function DrawFaces(pool, found, named)
	local wide, open = story.wide, ns.CardShown()
	local across = math.max(1, math.floor(wide / Grown(named and CELL or SHADE)))
	local width, tall = math.floor(wide / across), named and math.max(FACE + 8, Grown(FACE)) or FACE + 6 + Grown(14)
	for index, one in ipairs(found) do
		local cell = pool[index] or Cell(named)
		pool[index] = cell
		cell.entry = one
		cell:SetSize(width - 4, tall)
		cell:ClearAllPoints()
		cell:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", (index - 1) % across * width, -(story.y + math.floor((index - 1) / across) * (tall + 4)))
		cell.ground:SetShown(one.id == open)
		ns.DrawFace(cell.face, one.creature, one.met)
		local levels = one.hidden and "?" or ns.Levels(one.creature)
		if named then
			local rank = ns.RANKS[one.creature.rank]
			cell.name:SetText(one.creature.name)
			cell.words:SetText(levels .. (rank and U.SEPARATOR .. L[rank] or "") .. U.SEPARATOR
				.. (one.kills > 0 and Skin.Colorize(L.TIMES_SHORT:format(U.Thousands(one.kills)), "gold") or L.STRIP_NONE))
		else cell.words:SetText(levels) end
		cell:Show()
	end
	for index = #found + 1, #pool do pool[index]:Hide() end
	story:Gap(math.ceil(#found / across) * (tall + 4))
end

local function DrawRegion(region)
	story:Begin()
	line:SetShown(region ~= nil)
	local met, shadow = {}, {}
	if region then
		met, shadow = ns.RegionCreatures(region)
		local tale, kinds = "STORY_" .. region.area, ns.RegionKinds(region)
		local words = L.LEVEL_SOME:format(Span(region)) .. (kinds ~= "" and U.SEPARATOR .. L.PLACE_KINDS:format(kinds) or "")
		-- (a tale the core tells of this place; a missing text answers its own name)
		if L[tale] and L[tale] ~= tale then words = L[tale] .. "\n" .. words end
		story:Banner({ art = { area = region.area }, far = region.far, name = region.name, story = words })
		story:Words(Count(region), "GameTooltipTextSmall", "soft", 8)
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", 0, -(story.y + 5))
		line:SetWidth(story.wide)
		line:Set(region.met / region.of)
		story:Gap(8)
		DrawNext(region)
	end
	if not region then story:Words(L.EMPTY, "GameTooltipText", "soft") end
	if met[1] then story:Head(L.MET_HEAD .. "  " .. #met, 16) end
	DrawFaces(cells, met, true)
	if shadow[1] then story:Head(L.SHADOW_HEAD .. "  " .. #shadow, 16) end
	DrawFaces(shades, shadow, false)
	story:End()
end

-- The page ------------------------------------------------------------------------------------------------------------

function Page.Draw()
	if not (laid and page:IsShown()) then return end
	wipe(entries)
	local chosen, first
	for _, group in ipairs(ns.RegionGroups()) do
		entries[#entries + 1] = { header = L[HEADS[group.key]] }
		for _, region in ipairs(group.regions) do
			entries[#entries + 1] = region
			first = first or region
			if region == picked then chosen = region end
		end
	end
	-- (the one clicked, else where you are, else the first at your level)
	chosen = chosen or first
	list:Draw(entries, chosen)
	if chosen ~= shown then
		shown = chosen
		area:ScrollTo(0)
		if chosen then list:Seek(chosen) end
	end
	DrawRegion(chosen)
end

function Page.Build(owner, anchor)
	window = owner
	page = CreateFrame("Frame", nil, owner)
	page:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	page:SetScript("OnEvent", function() ns.Redraw() end)
	list = Skin.PictureList(page, { tile = Tile, onClick = function(region)
		picked = region
		Page.Draw()
	end })
	panel = Skin.Panel(page)
	area = Skin.Scroller(panel, { inside = true })
	area:EnableMouse(true)
	area.padTip = true
	story = Skin.Story(area)
	line = Skin.ProgressLine(area.canvas, 3)
	page:SetScript("OnShow", function() U.Hear(page, EVENTS, true) end)
	page:SetScript("OnHide", function() U.Hear(page, EVENTS, false) end)
	U.Hear(page, EVENTS, true)
end

function Page.Layout(width, height)
	width, height = math.floor(width), math.floor(height)
	page:SetSize(width, height)
	local left = math.max(LIST_LEAST, math.min(LIST_MOST, math.floor(width * 0.3)))
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	list:SetSize(left, height)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", page, "TOPLEFT", left + GAP, 0)
	panel:SetSize(width - left - GAP, height)
	area:ClearAllPoints()
	area:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
	area:SetSize(width - left - GAP - 2 * PAD, height - 2 * PAD)
	laid = true
	Page.Draw()
end

function Page.SetShown(on) page:SetShown(on) end
function Page.Pick(region) picked = region end
-- (the window opened again: where you are now, no longer the region clicked before)
function Page.Forget() picked, shown = nil, nil end

-- (tests)
function Page.Frames() return { page = page, list = list, area = area, story = story, cells = cells, shades = shades, entries = entries, shown = shown } end
