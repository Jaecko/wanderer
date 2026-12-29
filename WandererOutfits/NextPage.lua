local _, ns = ...
local L = ns.L

-- The window of your next piece (Next.lua): at the top how many places can be better, what you play, now or in a few levels; then the
-- one piece that brings the most, on the picture of where it is, with the way to it; your characteristics now and with the
-- best piece of each place (one line when the window lacks height);
-- the kinds of sources as chips; two tabs, by where they are worn or by where they are (zones, dungeons, raids, the rest); on the left your places with the best gain of each (or the places of the world, with their pieces), on the right what is better for the one
-- chosen, the best first, each with where it is, what it takes and the way there; at the foot the outings that bring the most.
-- The third tab is your plan (Plan.lua): the piece you aim at for each place, from every level, and what the whole gives.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Clean, Safe = U and U.Clean, U and U.Safe
local Next = ns.Next

local WIDTH, HEIGHT, LEAST_W, LEAST_H = 900, 760, 720, 540
local GAP, PAD = 12, 14
local LIST_LEAST, LIST_MOST = 220, 300
local OUTINGS = 3
local HERO_MIDDLE = 170 -- (the same, before the piece put forward leaves)
local LEAST_MIDDLE = 250 -- (the height the lists keep before the outings leave)
local RAID_ICON = "Interface\\Icons\\INV_Misc_Head_Dragon_01"

local window, head, hero, block, chips, tabs, list, panel, area, loading, foot
local outings = {}
local view = { places = {}, counts = {}, better = 0, outings = {}, coming = {}, sites = {}, site = {} }
local plan -- the plan's view, in its tab (nil in the others)
local inner = 400

-- Words -----------------------------------------------------------------------------------------------------------------------

local function PlaceName(place) return U.SlotName(place[2][1]) end

local function GainWords(judged)
	if judged.state == "better" then return L.NEXT_GAIN:format(W.UpgradePercent(judged.percent or 0)) end
	return judged.state == "new" and L.NEXT_EMPTY or L.NEXT_USEFUL
end

local function ChosenPlace()
	local prefs = Next.Prefs()
	if prefs.plan then return Next.PlaceByKey(Next.PlanPlace()) end
	for _, place in ipairs(Next.PLACES) do if place[1] == prefs.place then return place end end
	-- (never chosen: the first one with something better)
	for _, place in ipairs(Next.PLACES) do if view.places[place[1]] then return place end end
	return Next.PLACES[1]
end

local PlaceByKey = Next.PlaceByKey

-- The place of the world shown (nil: none has anything): the one chosen, else the one that brings the most.
local function ChosenSite()
	local site, best = view.site[Next.Prefs().site or ""], nil
	if site then return site end
	for _, one in ipairs(view.sites) do if not best or one.sum > best.sum then best = one end end
	return best
end

local function Wear(place)
	local names, icon = {}, nil
	for _, slot in ipairs(place[2]) do
		local link = Clean(Safe(GetInventoryItemLink, "player", slot))
		if link then
			names[#names + 1] = Skin.Colorize(U.LinkName(link) or "?", "soft")
			icon = icon or { U.ItemIcon(link), (select(3, U.ItemInfo(link))) }
		end
	end
	return names, icon
end

-- The cards -------------------------------------------------------------------------------------------------------------------

local Draw
-- An offer in words (Skin.Offers' cards).
local function Words(offer)
	local judged, note = offer.judged, offer.note or ""
	if offer.need > (Clean(Safe(UnitLevel, "player")) or 1) then note = L.NEXT_AT_LEVEL:format(offer.need) .. (note ~= "" and " · " .. note or "") end
	local state = ns.Plan.Has(judged.id)
	local gain = state and (U.ItemCount(judged.id, true) > 0 and L.PLAN_GOT or state == "goal" and L.PLAN_GOAL or L.PLAN_WISH) or GainWords(judged)
	return { icon = judged.icon, quality = judged.quality, name = judged.name, link = judged.link, gain = gain, role = state and "gold" or nil, note = note,
		from = (Next.Prefs().sites and PlaceName(PlaceByKey(offer.place)) .. " · " or "") .. (offer.from or "") }
end

-- The piece put forward: what brings the most of all you could get, where it is, the one thing to do for it. A click shows it among
-- the others for its place.
local HERO_ICON = 44
local function MakeHero(parent)
	local card = CreateFrame("Button", nil, parent)
	Skin.Picture(card)
	Skin.Edges(card, Skin.RGB("gold", 0.5))
	local hover = card:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints()
	Skin.HoverTint(hover)
	card.icon = Skin.Icon(card, HERO_ICON)
	card.icon:SetPoint("LEFT", card, "LEFT", 14, 0)
	card.caption = Skin.Caps(card, "", "kicker")
	card.name = Skin.Text(card, "GameFontNormalLarge", "text")
	card.gain = Skin.Text(card, "GameFontNormal", "good")
	card.from = Skin.Text(card, "GameTooltipText", "soft")
	for _, text in ipairs({ card.caption, card.name, card.gain, card.from }) do
		text:SetJustifyH("LEFT")
		text:SetWordWrap(false)
	end
	card.name:SetPoint("TOPLEFT", card.caption, "BOTTOMLEFT", 0, -4)
	card.from:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
	card.go = Skin.Button(card, "", function(self) self.act.run() end, "main", 130)
	card.go:SetPoint("RIGHT", card, "RIGHT", -14, 0)
	Skin.Tooltip(card.go, function(self) return self.act and self.act.tip and { self.act.text, self.act.tip } or nil end)
	card.door = Skin.DoorButton(card)
	card.door:SetPoint("RIGHT", card.go, "LEFT", -8, 0)
	Skin.ItemTooltip(card, function(self) return self.words and self.words.link end, "ANCHOR_BOTTOM")
	card:SetScript("OnClick", function(self)
		if self.words.link and U.ItemClick(self.words.link) then return end
		Skin.Play("click")
		local prefs = Next.Prefs()
		prefs.sites, prefs.plan, prefs.place = nil, nil, self.offer.place
		area:Reset()
		Draw()
	end)
	function card:Tell(offer)
		self.offer = offer
		if not offer then return end
		local words = Words(offer)
		self.words = words
		self.icon:Set(words.icon, words.quality)
		self.caption:SetText(U.Upper(L.NEXT_BEST:format(PlaceName(PlaceByKey(offer.place)))))
		self.name:SetText(words.name or "")
		Skin.Quality(self.name, words.quality)
		self.gain:SetText(words.gain or "")
		local where = offer.from or ""
		self.from:SetText(where .. (words.note ~= "" and (where ~= "" and " · " or "") .. words.note or ""))
		self.go.act = offer.actions and offer.actions(offer)[1] or nil
		self.go:SetShown(self.go.act ~= nil)
		if self.go.act then
			self.go:SetText(self.go.act.text)
			self.go:Fit()
		end
		self.door:For(Next.Area(offer.site or offer.outing))
	end
	function card:Lay(width)
		local tall = U.Measure(self.caption, "GetStringHeight", 12) + 4 + U.Measure(self.name, "GetStringHeight", 16) + 4 + U.Measure(self.from, "GetStringHeight", 14)
		local height = math.ceil(math.max(tall, HERO_ICON) + 24)
		self:SetSize(width, height)
		self.caption:ClearAllPoints()
		self.caption:SetPoint("TOPLEFT", self, "TOPLEFT", 14 + HERO_ICON + 14, -math.floor((height - tall) / 2))
		local room = width - HERO_ICON - 42 - (self.go:IsShown() and self.go:GetWidth() + 14 or 0) - (self.door:IsShown() and self.door:GetWidth() + 8 or 0)
		self.caption:SetWidth(room)
		self.from:SetWidth(room)
		-- (its gain right after its name)
		local gain = math.ceil(U.Measure(self.gain, "GetStringWidth", 40))
		self.name:SetWidth(0)
		local wide = math.min(math.ceil(U.Measure(self.name, "GetStringWidth", 80)), math.max(60, room - gain - 12))
		self.name:SetWidth(wide)
		self.gain:ClearAllPoints()
		self.gain:SetPoint("LEFT", self.name, "LEFT", wide + 12, 0)
		local place = Next.Area(self.offer.outing or self.offer.site)
		self:Paint(place and { area = place } or nil, width * 0.6, height - 2)
		return height
	end
	return card
end

-- Your characteristics, now and with the best pieces (Next.Stats): a line each, or all in one when folded (the whole then
-- under the mouse).
local function Change(one)
	local change = one.with - one.now
	if change == 0 then return "" end
	return Skin.Colorize((change > 0 and "+" or "") .. change, change > 0 and "good" or "bad")
end

local function MakeStats(parent)
	local box = CreateFrame("Button", nil, parent)
	box.title = Skin.Caps(box, "", "kicker")
	box.title:SetPoint("TOPLEFT")
	box.title:SetJustifyH("LEFT")
	box.title:SetWordWrap(true)
	box.short = Skin.Text(box, "GameTooltipText", "soft")
	box.short:SetPoint("TOPLEFT")
	box.short:SetJustifyH("LEFT")
	box.short:SetWordWrap(false)
	box.cells = {}
	for index = 1, 6 do box.cells[index] = Skin.Text(box, "GameTooltipText", "soft") end
	local function Said(one)
		local value = one.with == one.now and tostring(one.now) or one.now .. " → " .. one.with
		local change = Change(one)
		return L.GEAR_STAT:format(one.name, value) .. (change ~= "" and "  " .. change or "")
	end
	function box:Tell(values)
		self.values = values
		self:SetShown(values ~= nil)
		if not values then return end
		local title = L.NEXT_STATS .. " · " .. L.NEXT_STATS_SUB
		self.title:SetText(Skin.GameWindows() and title or U.Upper(title))
		local gains = {}
		for index, one in ipairs(values) do
			self.cells[index]:SetText(Said(one))
			if one.with ~= one.now then gains[#gains + 1] = Change(one) .. " " .. one.name end
		end
		self.short:SetText(L.GEAR_STAT:format(L.NEXT_STATS, table.concat(gains, ", ")))
	end
	function box:Lay(width, folded)
		self.folded = folded
		self.title:SetShown(not folded)
		self.short:SetShown(folded)
		for _, cell in ipairs(self.cells) do cell:SetShown(not folded) end
		local height
		if folded then
			self.short:SetWidth(width)
			height = math.ceil(U.Measure(self.short, "GetStringHeight", 14))
		else
			self.title:SetWidth(width)
			local top = math.ceil(U.Measure(self.title, "GetStringHeight", 12)) + 5
			height = top + math.ceil(Skin.Flow(self, self.cells, 0, top, width, 22, 4))
		end
		self:SetSize(width, height)
		return height
	end
	Skin.Tooltip(box, function(self)
		if not (self.folded and self.values) then return nil end
		local lines = { L.NEXT_STATS .. " · " .. L.NEXT_STATS_SUB }
		for _, one in ipairs(self.values) do lines[#lines + 1] = { Said(one), Skin.RGB("soft") } end
		return lines
	end)
	return box
end

-- Drawn -----------------------------------------------------------------------------------------------------------------------

local function DrawHead()
	local prefs = Next.Prefs()
	local known, compared = Next.Known(Next.PlanPlace()), W.ComparisonOn()
	if plan then
		local chosen, got = ns.Plan.Count()
		head.title:SetText(chosen == 0 and L.PLAN_START or L.PLAN_COUNT:format(chosen, got))
	elseif not compared then head.title:SetText(L.NEXT_TITLE)
	elseif not known then head.title:SetText(L.NEXT_LOADING)
	elseif view.better == 0 then head.title:SetText(prefs.later and L.NEXT_NONE_LATER or L.NEXT_NONE)
	else head.title:SetText(U.Plural(view.better, L.NEXT_PLACE_ONE, L.NEXT_PLACES)) end
	head.sub:SetText(L.NEXT_LEVEL:format(Clean(Safe(UnitLevel, "player")) or 1) .. (known and Next.Busy() and " · " .. L.NEXT_BUSY or ""))
	head.play:Refresh()
	head.when:Select(prefs.later and "later" or "now")
	head.when:SetShown(not plan)
	hero:Tell(not plan and compared and known and view.best or nil)
	-- (the plan says its own changes at its foot)
	block:Tell(not plan and Next.Stats(view) or nil)
	tabs:Select(prefs.plan and "plan" or prefs.sites and "sites" or "worn")
	local off, counts = plan and U.Sub(prefs, "planOff") or prefs.off, plan and plan.counts or view.counts
	for _, chip in ipairs(chips) do
		local source, count = Next.Source(chip.kind.key), counts[chip.kind.key] or 0
		chip.absent = known and not (source and source.on)
		local on = not off[chip.kind.key] and not chip.absent
		chip:Set(chip.absent and chip.kind.words or chip.kind.words .. " " .. count, on and "gold" or "grey")
		chip:SetHeight(24)
		chip:SetWidth(chip:GetWidth() + 8)
		chip:SetAlpha(on and 1 or 0.6)
	end
end

-- The places of the world by group, each group's title over them; the raids left aside: said, a click brings them.
local function DrawSites()
	local lines = {}
	local aside = Next.Prefs().off.raid and view.counts.raid or 0
	for _, one in ipairs(Next.GROUPS) do
		local group, first = one[1], true
		for _, site in ipairs(view.sites) do
			if site.group == group then
				if first then lines[#lines + 1] = { header = one[2] } end
				first = false
				lines[#lines + 1] = { name = site.name, icon = site.offers[1].judged.icon, quality = site.offers[1].judged.quality, site = site, color = { Skin.RGB("text") } }
			end
		end
		if group == "raid" and aside > 0 then
			if first then lines[#lines + 1] = { header = one[2] } end
			lines[#lines + 1] = { name = L.NEXT_SHOW_RAIDS, raids = true, icon = RAID_ICON, color = { Skin.RGB("muted") }, tip = L.NEXT_SHOW_RAIDS_DESC, n = aside }
		end
	end
	local chosen, offset = ChosenSite(), list:Clamp(#lines)
	for index, row in ipairs(list.rows) do
		local line = index <= list.count and lines[index + offset] or nil
		row:Fill(line, line and line.site and line.site == chosen, line and not line.header
			and { gain = Skin.Colorize(U.Plural(line.n or line.site.pieces, L.NEXT_COUNT_ONE, L.NEXT_COUNT), line.site and "good" or "muted") } or nil)
	end
end

-- Your places with the piece you aim at (two for the rings), or still to choose.
local function DrawPlan()
	local chosen, offset = ChosenPlace(), list:Clamp(#Next.PLACES)
	for index, row in ipairs(list.rows) do
		local place = index <= list.count and Next.PLACES[index + offset] or nil
		if place then
			local goals = ns.Plan.List(place[1])
			local most, got = math.min(#goals, #place[2]), 0
			for rank = 1, most do if ns.Plan.Got(goals[rank]) then got = got + 1 end end
			local words = most == 0 and Skin.Colorize(L.PLAN_TO_CHOOSE, "muted") or got == most and Skin.Colorize(L.PLAN_GOT, "good") or Skin.Colorize(L.PLAN_GOAL, "gold")
			local first = goals[1] and (goals[1].item or goals[1].id)
			row:Fill({ name = PlaceName(place), icon = first and U.ItemIcon(first) or ns.EmptyIcon(place[2][1]), quality = first and select(3, U.ItemInfo(first)) or 0, place = place,
				color = { Skin.RGB(first and "text" or "muted") } }, place == chosen, { gain = words })
		else
			row:Fill(nil)
		end
	end
end

local function DrawList()
	if Next.Prefs().sites then return DrawSites() end
	if plan then return DrawPlan() end
	local chosen = ChosenPlace()
	local offset = list:Clamp(#Next.PLACES)
	for index, row in ipairs(list.rows) do
		local place = index <= list.count and Next.PLACES[index + offset] or nil
		if place then
			local offers = view.places[place[1]]
			local names, icon = Wear(place)
			local words = offers and Skin.Colorize(offers[1].judged.state == "new" and L.NEXT_SHORT_EMPTY or GainWords(offers[1].judged), "good")
				or Skin.Colorize(names[1] and L.NEXT_FINE or L.NEXT_SHORT_EMPTY, "muted")
			row:Fill({ name = PlaceName(place), icon = icon and icon[1] or ns.EmptyIcon(place[2][1]), quality = icon and icon[2] or 0, place = place,
				color = offers and { Skin.RGB("text") } or { Skin.RGB("muted") } }, place == chosen, { gain = Next.Known() and words or "" })
		else
			row:Fill(nil)
		end
	end
end

-- The level of the next known piece, wherever it goes.
local function Soonest()
	local least
	for _, level in pairs(view.coming) do least = math.min(least or level, level) end
	return least
end

local function DrawCards()
	local bySite = Next.Prefs().sites
	local place, site = not bySite and ChosenPlace() or nil, bySite and ChosenSite() or nil
	local offers = plan and plan.offers or site and site.offers or place and view.places[place[1]] or {}
	if bySite then
		panel.title:SetText(site and site.name or L.NEXT_BY_SITE)
		panel.worn:SetText(site and L.NEXT_SITE_LINE:format(U.Plural(site.pieces, L.NEXT_PIECE_ONE, L.NEXT_PIECES), U.Plural(site.places, L.NEXT_WHERE_ONE, L.NEXT_WHERE))
			.. (site.note and " · " .. site.note or "") or "")
	else
		local names = Wear(place)
		panel.title:SetText(PlaceName(place))
		panel.worn:SetText(names[1] and L.NEXT_WORN:format(table.concat(names, ", ")) or L.NEXT_WORN_NONE)
	end
	panel.open.site = site
	panel.open:SetShown(site ~= nil and site.open ~= nil)
	panel.door:For(Next.Area(site))
	panel.door:ClearAllPoints()
	if panel.open:IsShown() then panel.door:SetPoint("RIGHT", panel.open, "LEFT", -6, 0)
	else panel.door:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -9) end
	local compared = W.ComparisonOn()
	-- (nothing to show yet: said so, never "nothing better" before every source has answered)
	local waiting = compared and not offers[1] and (Next.Busy() or not Next.Known(Next.PlanPlace()))
	if waiting then loading:Start(L.NEXT_LOADING) else loading:Stop() end
	local none
	if not compared then none = L.COMPARE_OFF
	elseif plan and not offers[1] and not waiting then none = L.PLAN_NOTHING
	elseif not offers[1] and not waiting then
		local coming = not Next.Prefs().later and (place and view.coming[place[1]] or not place and Soonest())
		none = coming and L.NEXT_COMING:format(coming) or Next.Prefs().later and L.NEXT_NOTHING_LATER or L.NEXT_NOTHING
	end
	panel.none:SetShown(none ~= nil)
	panel.none:SetText(none or "")
	area:Deal(compared and offers or {}, inner)
end

-- The foot of the plan: its sets, what it changes, where to go for it.
local function PlanBoxes()
	local boxes, sets = {}, ns.Plan.Sets()
	if sets[1] then
		local set, last, more = sets[1], nil, {}
		for _, bonus in ipairs(set.bonuses) do if bonus.on then last = bonus end end
		for index = 2, #sets do more[#more + 1] = L.PLAN_SET:format(sets[index].name, sets[index].count, sets[index].total) end
		boxes[1] = { set.name, L.PLAN_SET_COUNT:format(set.count, set.total), last and last.text or table.concat(more, ", "), "gold", sets = sets }
	end
	if ns.Plan.Count() > 0 then
		local stats = ns.Plan.Stats()
		boxes[#boxes + 1] = { L.PLAN_CHANGES, stats and (stats[1] and ns.Plan.StatWords(stats) or L.PLAN_SAME) or L.PLAN_READING, L.PLAN_CHANGES_LINE, "text", stats = stats }
	end
	local to = Next.PlanOuting()
	if to then boxes[#boxes + 1] = { to.name, U.Plural(to.count, L.PLAN_THERE_ONE, L.PLAN_THERE), L.PLAN_GO, "good", open = to.open } end
	return boxes
end
local function BoxTip(box)
	local one = box.planned
	if not one then return nil end
	local lines = { one[1] }
	for _, set in ipairs(one.sets or {}) do
		lines[#lines + 1] = { L.PLAN_SET:format(set.name, set.count, set.total), Skin.RGB("gold") }
		for _, bonus in ipairs(set.bonuses) do lines[#lines + 1] = { L.PLAN_BONUS:format(bonus.at, bonus.text), Skin.RGB(bonus.on and "good" or "muted") } end
	end
	for _, stat in ipairs(one.stats or {}) do
		lines[#lines + 1] = { ("%s%d %s"):format(stat.change > 0 and "+" or "", math.floor(stat.change + 0.5), stat.name), Skin.RGB(stat.change > 0 and "good" or "bad") }
	end
	return lines[2] and lines or nil
end

local function DrawOutings()
	foot.count = 0
	foot:SetText(Skin.GameWindows() and (plan and L.PLAN_WHOLE or L.NEXT_OUTINGS) or U.Upper(plan and L.PLAN_WHOLE or L.NEXT_OUTINGS))
	if plan then
		local boxes = PlanBoxes()
		for index, box in ipairs(outings) do
			local one = boxes[index]
			box.outing, box.planned = one and one.open and one or nil, one
			if one then
				foot.count = index
				box:Set(one[1], one[2], one[3], one[4])
			end
		end
		return
	end
	for index, box in ipairs(outings) do
		local one = view.outings[index]
		box.outing, box.planned = one, nil
		if one then
			foot.count = index
			local value, note
			if one.say then value, note = one.say(one.offers) end
			value = value or U.Plural(one.pieces, L.NEXT_PIECE_ONE, L.NEXT_PIECES)
			if not one.say and one.tasks > 0 then value = value .. ", " .. U.Plural(one.tasks, L.NEXT_TASK_ONE, L.NEXT_TASKS) end
			box:Set(one.name, value, note or one.note or "", "good")
		end
	end
end

local function Place()
	if not (window and window.laidW) then return end
	local width, height, margin = window.laidW, window.laidH, Skin.Margin() + 8
	local room, y = width - 2 * margin, Skin.GameWindows() and 34 or math.max(60, window.bodyTop or 0)
	-- The heading: its words on the left, what you play and when on the right (under them when they do not fit side by side).
	head.title:SetWidth(room)
	head.title:ClearAllPoints()
	head.title:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
	y = y + math.ceil(U.Measure(head.title, "GetStringHeight", 20)) + 8
	y = y + math.ceil(Skin.Flow(window, { head.play, head.sub }, margin, y, room - (plan and 0 or head.when:GetWidth() + GAP), 10, 6)) + 10
	head.when:ClearAllPoints()
	head.when:SetPoint("BOTTOMRIGHT", window, "TOPLEFT", width - margin, -(y - 8))
	local heroH = hero.offer and hero:Lay(room) or 0
	-- (what the chips and the tabs under it take, about: their own height is not known before they are laid)
	-- (what comes under: the chips, the tabs, the foot's margin)
	local rest = 24 + GAP + tabs:GetHeight() + 6 + margin
	local on = heroH > 0 and height - y - heroH - GAP - rest >= HERO_MIDDLE
	hero:SetShown(on)
	if on then
		hero:ClearAllPoints()
		hero:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
		y = y + heroH + GAP
	end
	-- The outings' height, when there are some.
	local footH, boxH = 0, 0
	local shown = {}
	for index = 1, foot.count or 0 do shown[index] = outings[index] end
	if shown[1] then
		boxH = Skin.StatRow(shown, math.floor((room - (OUTINGS - 1) * GAP) / OUTINGS))
		footH = math.ceil(U.Measure(foot, "GetStringHeight", 14)) + 6 + boxH + GAP
		-- (by places: the list already says it, what brings the most first)
		if Next.Prefs().sites then footH = 0 end
	end
	-- Your characteristics under the piece put forward: whole when the lists and the outings keep their room, else one line,
	-- else left to the lists.
	if block.values then
		local tall = block:Lay(room, false)
		if height - y - tall - GAP - rest - footH < LEAST_MIDDLE then
			tall = block:Lay(room, true)
			if height - y - tall - GAP - rest < HERO_MIDDLE then tall = 0 end
		end
		block:SetShown(tall > 0)
		if tall > 0 then
			block:ClearAllPoints()
			block:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
			y = y + tall + GAP
		end
	end
	y = y + math.ceil(Skin.Flow(window, chips, margin, y, room, 6, 6)) + GAP
	tabs:ClearAllPoints()
	tabs:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
	y = y + math.ceil(tabs:GetHeight()) + (Skin.GameWindows() and 0 or 6)
	-- The outings, when the lists keep their room.
	if height - y - footH - margin < LEAST_MIDDLE then footH = 0 end
	local bottom = height - margin - footH
	foot:SetShown(footH > 0)
	foot:ClearAllPoints()
	foot:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -(bottom + GAP))
	for index, box in ipairs(outings) do
		box:SetShown(footH > 0 and shown[index] ~= nil)
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", window, "TOPLEFT", margin + (index - 1) * (math.floor((room - (OUTINGS - 1) * GAP) / OUTINGS) + GAP), -(height - margin - boxH))
	end
	-- The places, the pieces.
	-- (a place of the world has a longer name than one of yours)
	local more = (Next.Prefs().sites and 50 or 0) + math.floor(80 * math.max(0, Skin.TextScale() - 1.3) + 0.5) -- (very large words)
	local left = math.max(LIST_LEAST + more, math.min(LIST_MOST + more, math.floor(room * 0.35) + more))
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", window, "TOPLEFT", margin, -y)
	list:Resize(left, bottom - y)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", window, "TOPLEFT", margin + left + GAP, -y)
	panel:SetSize(room - left - GAP, bottom - y)
	inner = room - left - GAP - 2 * PAD
	panel.worn:SetWidth(inner)
	panel.title:SetWidth(math.max(80, inner - (panel.open:IsShown() and panel.open:GetWidth() + 10 or 0) - (panel.door:IsShown() and panel.door:GetWidth() + 6 or 0)))
	local under = math.ceil(12 + U.Measure(panel.title, "GetStringHeight", 16) + 5 + U.Measure(panel.worn, "GetStringHeight", 12) + 10)
	panel.rule:ClearAllPoints()
	panel.rule:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -under)
	panel.rule:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
	area:ClearAllPoints()
	area:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -(under + 10))
	area:SetSize(inner, math.max(40, bottom - y - under - 20))
	panel.none:SetWidth(math.max(80, inner - 40))
	loading:SetWidth(math.max(80, inner - 40))
end

local drawing
function Draw()
	if drawing or not (window and window:IsShown() and window.laidW) then return end
	drawing = true
	-- (the plan's place gathered when it is shown, the rest when its tabs come back)
	local wantedPlace = Next.PlanPlace()
	Next.Want()
	view = Next.View()
	plan = wantedPlace and Next.PlanView(wantedPlace) or nil
	DrawHead()
	DrawCards()
	DrawOutings()
	Place()
	-- (the cards again, at the room they have now)
	DrawCards()
	DrawList()
	drawing = false
end

-- Built -----------------------------------------------------------------------------------------------------------------------

local function ChipTip(chip)
	local kind, source = chip.kind, Next.Source(chip.kind.key)
	if chip.absent then return { kind.words, L.NEXT_WITH:format(kind.addon or W.ModuleName("outfits")) } end
	return { kind.words, source and source.say or L["NEXT_TIP_" .. kind.key:upper()], L.NEXT_CHIP_CLICK }
end

local function Build(self)
	window = self
	head = { title = Skin.Text(self, "GameFontNormalLarge", "gold"), sub = Skin.Text(self, "GameTooltipText", "soft") }
	head.title:SetJustifyH("LEFT")
	head.play = Skin.Dropdown(self, W.PlayChoices, function() return (W.PlayChoice()) end, function(id) W.PlayChoice(id) end, L.NEXT_PLAY, 150, 260, L.NEXT_PLAY_DESC)
	head.when = Skin.Choices(self, { { "now", L.NEXT_NOW }, { "later", L.NEXT_LATER } }, function(key)
		Next.Prefs().later = key == "later"
		area:Reset()
		Draw()
	end)
	hero = MakeHero(self)
	block = MakeStats(self)
	block:Hide()
	chips = {}
	for index, kind in ipairs(Next.KINDS) do
		local chip = Skin.Chip(self, ChipTip, function(chip)
			if chip.absent then return end
			local off = plan and U.Sub(Next.Prefs(), "planOff") or Next.Prefs().off
			off[kind.key] = not off[kind.key] or nil
			Draw()
		end)
		chip.kind = kind
		chips[index] = chip
	end
	tabs = Skin.Choices(self, { { "worn", L.NEXT_BY_SLOT }, { "sites", L.NEXT_BY_SITE }, { "plan", L.PLAN_TAB } }, function(key)
		Next.Prefs().sites, Next.Prefs().plan = key == "sites" or nil, key == "plan" or nil
		list.offset = 0
		area:Reset()
		Draw()
	end, 26, { tabs = true })
	list = Skin.Table(self, { width = LIST_LEAST, rows = 8, most = 30, rowHeight = Skin.ROW.normal, titles = false, nameLeast = 70,
		columns = { { key = "gain", width = 74 } },
		onClick = function(entry)
			local prefs = Next.Prefs()
			if entry.raids then prefs.off.raid = nil
			elseif entry.site then prefs.site = entry.site.key
			else prefs.place = entry.place[1] end
			area:Reset()
			Draw()
		end,
		onDraw = function() if area then DrawList() end end })
	panel = Skin.Panel(self)
	panel.title = Skin.Text(panel, "GameTooltipHeaderText", "gold")
	panel.title:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -12)
	panel.title:SetJustifyH("LEFT")
	panel.title:SetWordWrap(true)
	panel.open = Skin.SmallButton(panel, L.NEXT_SEE_PLACE, function(button) button.site.open() end, L.NEXT_SEE_PLACE_DESC)
	panel.open:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -9)
	panel.door = Skin.DoorButton(panel)
	panel.worn = Skin.Text(panel, "GameTooltipTextSmall", "muted")
	panel.worn:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -5)
	panel.worn:SetJustifyH("LEFT")
	panel.worn:SetWordWrap(true)
	panel.rule = Skin.Rule(panel, false, 0.14)
	area = Skin.Offers(panel, { words = Words, more = L.NEXT_MORE, onDraw = function() Draw() end })
	panel.none = Skin.Text(area, "GameTooltipText", "muted")
	panel.none:SetPoint("TOP", area, "TOP", 0, -30)
	panel.none:SetJustifyH("CENTER")
	panel.none:SetWordWrap(true)
	loading = Skin.Loading(area)
	loading:SetPoint("TOP", area, "TOP", 0, -36)
	foot = Skin.Caps(self, L.NEXT_OUTINGS, "kicker")
	for index = 1, OUTINGS do
		local box = Skin.StatBox(self, function(one) if one.outing and one.outing.open then one.outing.open() end end)
		-- (its value is words here, not a figure: on two lines when the box is narrow)
		box.value:SetPoint("RIGHT", box, "RIGHT", -8, 0)
		box.value:SetWordWrap(true)
		box.button:SetScript("OnEnter", function(button)
			local lines = BoxTip(box)
			if lines then Skin.ShowTip(button, lines, "ANCHOR_TOP") end
		end)
		box.button:SetScript("OnLeave", function(button) Skin.HideTip(button) end)
		outings[index] = box
	end
end

function ns.OpenNext()
	if not ns.On() then return ns.SayOff() end
	if not window then
		Skin.Window({ name = "WandererOutfitsNext", title = L.NEXT_TITLE, settings = "module:outfits", help = L.NEXT_HELP, helpPad = L.NEXT_HELP_PAD,
			point = { "CENTER", UIParent, "CENTER", 0, 20 }, save = "outfitsNextPos", key = "outfitsNext", width = WIDTH, height = HEIGHT,
			minWidth = LEAST_W, minHeight = LEAST_H, maxWidth = 1400, maxHeight = 1100, Build = Build,
			Layout = function(self, width, height)
				self.laidW, self.laidH = width, height
				Draw()
			end, Refresh = function() Draw() end })
		window:HookScript("OnShow", function() Next.Watch(true) Draw() end)
		window:HookScript("OnHide", function() Next.Watch(false) end)
		Next.OnChanged(function() Draw() end)
		ns.OnChanged(function() if not ns.On() then window:Hide() end end)
	end
	window:Open()
end
function ns.OpenPlan()
	local prefs = Next.Prefs()
	prefs.plan, prefs.sites = true, nil
	ns.OpenNext()
end
function ns.ToggleNext() if window and window:IsShown() then window:Hide() else ns.OpenNext() end end

-- (tests)
ns.NextWindow = function() return window, { head = head, hero = hero, stats = block, chips = chips, tabs = tabs, list = list, panel = panel, area = area, loading = loading, cards = area and area.cards, outings = outings, foot = foot } end
ns.NextDraw = function() Draw() end
