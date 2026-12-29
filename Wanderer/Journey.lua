local _, ns = ...

-- A page told as a journey, for every module (first made for the ways into the closed places, Adventures): places or subjects on
-- their pictures on the left, by what you can do now; on the right one of them: its banner (a word of its story, what waits at the
-- end), the one thing to do now with its button, then the road, a seal for each step on a line gilded as far as you are.
--   Skin.Picture(owner)            a picture fading into the dark on the owner's left (owner.art, owner:Paint(...))
--   Skin.PictureList(parent, spec) the tiles, under their headings
--   Skin.Story(area)               what is written down a scroller: words, banner, cards, stages, seals
-- They hold no text of their own: every word comes from the module, already in the client's language.

local Skin, U = ns.Skin, ns.Util

local DARK = Skin.Tint({ 0.05, 0.04, 0.03 }, { 0.027, 0.098, 0.106 })
local WHITE = "Interface\\Buttons\\WHITE8X8"
local TILE, SIGN, REWARD = 50, 16, 34
local ART = 0.62 -- (the picture's share of a banner, from its right)

local function Tall(text, least) return math.ceil(U.Measure(text, "GetStringHeight", least or 14)) end

-- A glyph as a sign: what a card's or a seal's "sign" takes, painted on its texture in a role's color.
function Skin.GlyphSign(name, role)
	return function(texture)
		Skin.SetGlyph(texture, name)
		texture:SetVertexColor(Skin.RGB(role))
	end
end

-- (a sign's texture as new before it is painted: the one before may have cut or tinted it)
local function PaintSign(texture, sign)
	texture:SetShown(sign ~= nil)
	if not sign then return end
	texture:SetTexCoord(0, 1, 0, 1)
	texture:SetVertexColor(1, 1, 1)
	texture:SetDesaturated(false)
	sign(texture)
end

-- owner:Paint(art, width, height, far): art: Skin.PlaceArt's place, or a function(texture, aspect) painting something else;
-- far: greyed, not for now. The picture is width wide, on the owner's right.
function Skin.Picture(owner)
	local ground = owner:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(DARK[1], DARK[2], DARK[3], 1)
	owner.art = owner:CreateTexture(nil, "BORDER")
	owner.art:SetPoint("TOPRIGHT", -1, -1)
	owner.art:SetPoint("BOTTOMRIGHT", -1, 1)
	local shade = owner:CreateTexture(nil, "ARTWORK")
	shade:SetAllPoints(owner.art)
	shade:SetColorTexture(1, 1, 1, 1)
	shade:SetGradient("HORIZONTAL", CreateColor(DARK[1], DARK[2], DARK[3], 1), CreateColor(DARK[1], DARK[2], DARK[3], 0.25))
	function owner:Paint(art, width, height, far)
		self.art:SetWidth(math.max(1, math.floor(width)))
		local aspect = width / math.max(1, height)
		self.art:SetTexCoord(0, 1, 0, 1)
		self.art:SetVertexColor(1, 1, 1)
		if type(art) == "function" then
			self.art:Show()
			art(self.art, aspect)
		else Skin.PlaceArt(self.art, art, aspect) end
		self.art:SetDesaturated(far and true or false)
		self.art:SetAlpha(far and 0.5 or 1)
	end
end

-- The tiles ---------------------------------------------------------------------------------------------------------

-- spec: { tile(entry) -> { name, pending (its name not known yet), word, role, art, far, sign (a glyph), signRole, share (0 to 1),
-- tip, right (the right button, or a controller's top one, has something to do here) }, onClick(entry, mouse, tile) }.
--   list:Draw(entries, chosen)  entries: { header = words } or anything of yours; the chosen one lit
--   list:Seek(entry)            moved just enough for it to be seen
-- The list is a Skin.Scroller, placed and sized by its owner.
function Skin.PictureList(parent, spec)
	local list = Skin.Scroller(parent, { inside = true })
	list:EnableMouse(true)
	list.tiles, list.heads, list.used = {}, {}, { tile = 0, head = 0 }
	local waiting = {}
	local function Make()
		local tile = CreateFrame("Button", nil, list.canvas)
		Skin.Picture(tile)
		tile.edges = Skin.Edges(tile, 1, 1, 1, 0.1)
		local hover = tile:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
		tile.name = Skin.Text(tile, "GameFontNormal", "text")
		tile.name:SetPoint("BOTTOMLEFT", tile, "LEFT", 10, 1)
		tile.name:SetPoint("RIGHT", tile, "RIGHT", -24, 0)
		tile.word = Skin.Text(tile, "GameTooltipTextSmall", "soft")
		tile.word:SetPoint("TOPLEFT", tile, "LEFT", 10, -3)
		tile.word:SetPoint("RIGHT", tile, "RIGHT", -8, 0)
		for _, text in ipairs({ tile.name, tile.word }) do
			text:SetJustifyH("LEFT")
			text:SetWordWrap(false)
		end
		tile.sign = Skin.Glyph(tile, "star", 13, "OVERLAY")
		tile.sign:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -7, -7)
		tile.line = Skin.ProgressLine(tile, 3)
		tile.line:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 1, 1)
		tile.line:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 1)
		tile:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		tile:SetScript("OnClick", function(self, mouse)
			if mouse == "RightButton" and not self.said.right then return end
			Skin.Play("mark")
			spec.onClick(self.entry, mouse, self)
		end)
		Skin.Tooltip(tile, function(self)
			local tip = { self.said.name, { self.said.word or "", Skin.RGB("text") } }
			if self.said.tip then tip[#tip + 1] = { self.said.tip, Skin.RGB("gold") } end
			return tip
		end)
		return tile
	end
	function list:Rest()
		for _, text in ipairs(waiting) do Skin.Waiting(text) end
		wipe(waiting)
	end
	function list:Draw(entries, chosen)
		self:Rest()
		local width = math.max(80, self:GetWidth() - Skin.SCROLL_WIDTH - 4)
		local tall = math.floor(TILE * (1 + (math.max(1, Skin.TextScale()) - 1) * 0.8) + 0.5)
		local top, tiles, heads = 0, 0, 0
		for _, entry in ipairs(entries) do
			if entry.header then
				heads = heads + 1
				local head = self.heads[heads] or Skin.Caps(self.canvas, "", "kicker")
				self.heads[heads] = head
				head:SetText(U.Upper(entry.header))
				head:Show()
				if top > 0 then top = top + 10 end
				head:ClearAllPoints()
				head:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 2, -top)
				top = top + Tall(head, 12) + 6
			else
				tiles = tiles + 1
				local tile = self.tiles[tiles] or Make()
				self.tiles[tiles] = tile
				local said, on = spec.tile(entry), entry == chosen
				tile.entry, tile.said, tile.top = entry, said, top
				tile.padFirst, tile.padRight = on or nil, said.right or nil
				tile:SetSize(width, tall)
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", 0, -top)
				tile:Paint(said.art, width * 0.66, tall - 2, said.far)
				tile.name:SetText(said.name)
				tile.name:SetTextColor(Skin.RGB(on and "gold" or said.far and "soft" or "text"))
				if said.pending then
					Skin.Waiting(tile.name, said.name)
					waiting[#waiting + 1] = tile.name
				end
				tile.word:SetText(said.word or "")
				tile.word:SetTextColor(Skin.RGB(said.role or "soft"))
				if on then tile.edges.Color(Skin.RGB("gold", 0.9)) else tile.edges.Color(1, 1, 1, 0.1) end
				tile.sign:SetShown(said.sign ~= nil)
				if said.sign then
					Skin.SetGlyph(tile.sign, said.sign)
					tile.sign:SetVertexColor(Skin.RGB(said.signRole or "gold"))
				end
				local share = said.share or 0
				tile.line:SetShown(share > 0)
				tile.line:Set(share)
				tile:Show()
				top = top + tall + 4
			end
		end
		for index = tiles + 1, #self.tiles do self.tiles[index]:Hide() end
		for index = heads + 1, #self.heads do self.heads[index]:Hide() end
		self.used.tile, self.used.head = tiles, heads
		self:SetTotal(top)
	end
	function list:Seek(entry)
		for index = 1, self.used.tile do
			local tile = self.tiles[index]
			if tile.entry == entry then return self:Reveal(tile.top, tile:GetHeight()) end
		end
	end
	return list
end

-- The story -----------------------------------------------------------------------------------------------------------

-- A seal's looks: { its ring's role and strength, its number's and words' role }.
local SEALS = { done = { "good", 0.55, "muted" }, now = { "gold", 1, "gold" }, open = { "gold", 0.45, "text" }, far = { "muted", 0.35, "muted" } }

-- Written from the top each time: story:Begin(), its pieces in order, story:End(). area: a Skin.Scroller of yours. opts: { seal (a
-- seal's size, 24) }. (story.pools, story.used, story.banner: tests)
--   story:Gap(height)
--   story:Words(words, template, role, gap, pending)
--   story:Head(words, gap)       a small heading in capitals
--   story:Banner(spec)           { art, far, over (a word above the name), name, pending, story, caption, rewards = { reward }, buttons (as
--                                Now's), note, noteRole (a word under the buttons), figure (a creature in 3D on its right: { display, npc,
--                                tip }) }; where the page has come to, or at its top
--     reward: { icon or paint(texture), item (its tooltip the game's), tip, quality, name, pending, words, role, done, run }
--   story:Now(spec)              { caption, name, where, sign(texture), bright, run, tip, buttons = { { words, run, tip } } } (the first in gold)
--   story:Road()                 a line begins at the next seal
--   story:Stage(words, role)     a heading across the road
--   story:Step(spec)             { name, state, number or sign(texture) or face(texture) (it fills the seal), kind (done, now, open, far),
--                                chosen (its details are open), run(self, mouse button), tip, link (an item's: its tooltip the game's) }
--   story:Fold(words, state, run) what is behind you, in one line
--   story:Line(spec)             a thing of a list: { sign(texture) or icon, quality, item (its tooltip the game's), role (its edge's), name, nameRole,
--                                pending, where, whereRole, state, stateRole, share (0 to 1: a line under the state), button = { words, run, tip },
--                                run(self, mouse), padRight, tip, rule (a thin line above it) }; nameRole "quality": in its item's quality
--   story:Path(spec)             a road seen whole, from left to right: { key, steps = { { name, state, stateRole, number, sign or face, kind (as a
--                                step's), chosen, run, tip, link } }, at (the one kept in sight), redraw() }; more than fit: an arrow at each end
--   story:Buttons(buttons, gap)  buttons on a line of their own, as a card's
--   story:Place(frame, gap)      a piece of yours (made on area.canvas) where the page has come to; it hides when a drawing leaves it out
--   story:Check(label, get, set, tip)  a box to tick
--   story:Columns(columns)       panels side by side, one under the other when there is no room: { { role (its edge's), title, titleRole, count
--                                (words at the right of the title), draw(story) } }; least (the narrowest column, 260)
--   story:Rest()                 the waiting dots stopped (the page put away)
function Skin.Story(area, opts)
	local SEAL = opts and opts.seal or 24
	local story = { pools = { text = {}, head = {}, now = {}, stage = {}, step = {}, line = {}, panel = {}, node = {}, arrow = {}, check = {}, row = {}, banner = {} }, placed = {}, used = {}, guests = {}, x = 0, y = 0, wide = 100 }
	local waiting, rails, rail, railCount = {}, {}, nil, 0

	local function Piece(kind, make)
		story.used[kind] = (story.used[kind] or 0) + 1
		local piece = story.pools[kind][story.used[kind]]
		if not piece then
			piece = make()
			story.pools[kind][story.used[kind]] = piece
		end
		piece:Show()
		return piece
	end
	local function Wait(text, words, pending)
		if not pending then return end
		Skin.Waiting(text, words)
		waiting[#waiting + 1] = text
	end
	local function LayRail()
		if not rail then return end
		for key, bottom in pairs({ pale = rail.last or false, gold = rail.gilded or false }) do
			local line = rail[key]
			local shown = bottom and bottom > rail.first
			line:SetShown(shown and true or false)
			if shown then
				line:ClearAllPoints()
				line:SetPoint("TOP", area.canvas, "TOPLEFT", rail.x + 2 + SEAL / 2, -rail.first)
				line:SetSize(2, bottom - rail.first)
			end
		end
		rail = nil
	end

	function story:Rest()
		for _, text in ipairs(waiting) do Skin.Waiting(text) end
		wipe(waiting)
	end
	function story:Begin()
		self:Rest()
		for kind in pairs(self.pools) do self.used[kind] = 0 end
		self.x, self.y, railCount, rail = 0, 0, 0, nil
		self.wide = math.max(120, area:GetWidth() - Skin.SCROLL_WIDTH - 6)
		for _, one in ipairs(rails) do
			one.pale:Hide()
			one.gold:Hide()
		end
		wipe(self.placed)
	end
	function story:End()
		LayRail()
		for kind, pool in pairs(self.pools) do
			for index = self.used[kind] + 1, #pool do pool[index]:Hide() end
		end
		for frame in pairs(self.guests) do if not self.placed[frame] then frame:Hide() end end
		area:SetTotal(self.y + 6)
	end
	function story:Gap(height) self.y = self.y + height end

	function story:Words(words, template, role, gap, pending)
		local text = Piece("text", function()
			local made = Skin.Text(area.canvas, "GameTooltipText", "text")
			made:SetJustifyH("LEFT")
			made:SetWordWrap(true)
			return made
		end)
		text:SetFontObject(Skin.FontFor(template or "GameTooltipText"))
		text:SetTextColor(Skin.RGB(role or "text"))
		self.y = self.y + (gap or 0)
		text:ClearAllPoints()
		text:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x, -self.y)
		text:SetWidth(self.wide)
		text:SetText(words)
		self.y = self.y + Tall(text)
		Wait(text, words, pending)
		return text
	end
	function story:Head(words, gap)
		local head = Piece("head", function() return Skin.Caps(area.canvas, "", "kicker") end)
		head:SetText(U.Upper(words))
		self.y = self.y + (gap or 14)
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x + 2, -self.y)
		self.y = self.y + Tall(head, 12) + 6
	end

	-- (a card's buttons: the first in gold, the others quiet beside it; the height they take)
	local function Other(card, index)
		local button = card.others[index]
		if not button then
			button = Skin.SmallButton(card, "", function(self) if self.run then self.run() end end, nil, card.go:GetHeight())
			Skin.Tooltip(button, function(self) return self.tip end)
			card.others[index] = button
		end
		return button
	end
	local function LayButtons(card, buttons, left, top, width)
		local main, pieces, count = buttons and buttons[1], { card.go }, 0
		card.go:SetShown(main and not main.quiet and true or false)
		for index, one in ipairs(buttons or {}) do
			local button = card.go
			if index > 1 or one.quiet then
				count = count + 1
				button = Other(card, count)
				button:Show()
				pieces[#pieces + 1] = button
			end
			button:SetText(one[1])
			button.run, button.tip = one[2], one[3]
			button:Fit()
		end
		for index = count + 1, #card.others do card.others[index]:Hide() end
		return Skin.Flow(card, pieces, left, top, width, 8, 6)
	end

	function story:Buttons(buttons, gap)
		LayRail()
		local row = Piece("row", function()
			local made = CreateFrame("Frame", nil, area.canvas)
			made.go = Skin.Button(made, "", function(button) if button.run then button.run() end end, "main", 150)
			Skin.Tooltip(made.go, function(button) return button.tip end)
			made.others = {}
			return made
		end)
		self.y = self.y + (gap or 8)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x, -self.y)
		row:SetSize(self.wide, math.max(1, LayButtons(row, buttons, 0, 0, self.wide)))
		self.y = self.y + row:GetHeight()
		return row
	end
	function story:Place(frame, gap)
		LayRail()
		self.y = self.y + (gap or 0)
		self.guests[frame], self.placed[frame] = true, true
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x, -self.y)
		frame:Show()
		self.y = self.y + frame:GetHeight()
	end

	-- The banner --------------------------------------------------------------------------------------------------
	local function MakeBanner()
		local banner = CreateFrame("Frame", nil, area.canvas)
		Skin.Picture(banner)
		Skin.Edges(banner, Skin.RGB("gold", 0.45))
		banner.name = Skin.Text(banner, "GameFontNormalHuge", "gold")
		banner.name:SetPoint("TOPLEFT", 16, -14)
		banner.story = Skin.Text(banner, "GameTooltipText", "text")
		banner.story:SetPoint("TOPLEFT", banner.name, "BOTTOMLEFT", 0, -6)
		banner.caption = Skin.Caps(banner, "", "kicker")
		banner.over = Skin.Caps(banner, "", "kicker")
		banner.over:SetPoint("TOPLEFT", 16, -12)
		banner.note = Skin.Text(banner, "GameTooltipText", "soft")
		banner.go = Skin.Button(banner, "", function(self) if self.run then self.run() end end, "main", 150)
		Skin.Tooltip(banner.go, function(self) return self.tip end)
		banner.others = {}
		for _, text in ipairs({ banner.name, banner.story, banner.note }) do
			text:SetJustifyH("LEFT")
			text:SetWordWrap(true)
		end
		banner.rewards = {}
		return banner
	end
	local function Reward(banner, index)
		local reward = banner.rewards[index]
		if reward then return reward end
		reward = Skin.Icon(banner, REWARD)
		reward:EnableMouse(true)
		reward.padTip = true
		reward.name = Skin.Text(reward, "GameFontNormal", "text")
		reward.name:SetPoint("BOTTOMLEFT", reward, "RIGHT", 9, 1)
		reward.name:SetJustifyH("LEFT")
		reward.name:SetWordWrap(false)
		reward.state = Skin.Text(reward, "GameTooltipTextSmall", "soft")
		reward.state:SetPoint("TOPLEFT", reward, "RIGHT", 9, -2)
		reward.state:SetJustifyH("LEFT")
		Skin.ItemTooltip(reward, function(self) return self.item end, "ANCHOR_RIGHT")
		Skin.Tooltip(reward, function(self) return not self.item and self.tip or nil end)
		reward:SetScript("OnMouseUp", function(self) if self.run then self.run() end end)
		banner.rewards[index] = reward
		return reward
	end
	-- (a creature in 3D on the picture, turned with the mouse; the wheel stays the page's)
	local function Figure(banner, spec, height)
		local figure = banner.figure
		if not spec then return figure and figure:Hide() end
		if not figure then
			figure = Skin.Model3D(banner, { rotate = true })
			figure:EnableMouseWheel(false)
			Skin.Tooltip(figure, function(self) return self.tip end)
			banner.figure = figure
		end
		figure.tip = spec.tip
		figure:SetSize(math.floor(height * 0.95), height - 4)
		figure:ClearAllPoints()
		figure:SetPoint("RIGHT", -10, 0)
		figure:Show()
		local shown = tostring(spec.display or "npc" .. tostring(spec.npc))
		if figure.shown == shown then return end
		figure.shown, figure.facing = shown, 0.35
		figure:Clear()
		if spec.display and figure.SetDisplayInfo then pcall(figure.SetDisplayInfo, figure, spec.display)
		elseif spec.npc and figure.SetCreature then pcall(figure.SetCreature, figure, spec.npc) end
		figure:Frame()
	end
	function story:Banner(spec)
		LayRail()
		local banner, wide = Piece("banner", MakeBanner), self.wide
		self.banner = self.used.banner == 1 and banner or self.banner -- (the page's first: tests)
		banner.over:SetShown(spec.over ~= nil)
		banner.over:SetText(spec.over and U.Upper(spec.over) or "")
		local over = spec.over and Tall(banner.over, 12) + 4 or 0
		banner.name:ClearAllPoints()
		banner.name:SetPoint("TOPLEFT", 16, -14 - over)
		banner.name:SetWidth(wide - 32)
		banner.name:SetText(spec.name)
		Wait(banner.name, spec.name, spec.pending)
		banner.story:SetWidth(math.floor(wide * 0.66))
		banner.story:SetText(spec.story or "")
		local top = 14 + over + Tall(banner.name, 26) + (spec.story and 6 + Tall(banner.story) or 0) + 14
		local rewards = spec.rewards or {}
		banner.caption:SetShown(rewards[1] ~= nil and spec.caption ~= nil)
		if banner.caption:IsShown() then
			banner.caption:SetText(U.Upper(spec.caption))
			banner.caption:ClearAllPoints()
			banner.caption:SetPoint("TOPLEFT", 16, -top)
			top = top + Tall(banner.caption, 12) + 6
		end
		for index, one in ipairs(rewards) do
			local reward = Reward(banner, index)
			reward.item, reward.tip, reward.run = one.item, one.tip, one.run
			reward:Set(one.icon or WHITE, one.quality)
			if one.paint then one.paint(reward.texture) end
			reward.texture:SetDesaturated(one.done == false)
			reward.name:SetWidth(math.max(60, wide - REWARD - 50))
			reward.name:SetText(one.name)
			Wait(reward.name, one.name, one.pending)
			reward.state:SetWidth(math.max(60, wide - REWARD - 50))
			reward.state:SetText(one.words or "")
			reward.state:SetTextColor(Skin.RGB(one.role or "soft"))
			reward:ClearAllPoints()
			reward:SetPoint("TOPLEFT", 16, -top)
			reward:Show()
			top = top + math.max(REWARD, Tall(reward.name) + Tall(reward.state, 12) + 4) + 8
		end
		for index = #rewards + 1, #banner.rewards do banner.rewards[index]:Hide() end
		local row = LayButtons(banner, spec.buttons, 16, top, spec.figure and math.floor(wide * 0.68) or wide - 32)
		if row > 0 then top = top + row + 14 end
		banner.note:SetShown(spec.note ~= nil)
		if spec.note then
			banner.note:SetWidth(wide - 32)
			banner.note:SetText(spec.note)
			banner.note:SetTextColor(Skin.RGB(spec.noteRole or "soft"))
			banner.note:ClearAllPoints()
			banner.note:SetPoint("TOPLEFT", 16, -(top - 6))
			top = top + Tall(banner.note) + 6
		end
		local height = top + (rewards[1] and row == 0 and 6 or 0)
		if spec.figure then height = math.max(height, 150) end
		banner:SetSize(wide, height)
		banner:ClearAllPoints()
		banner:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x, -self.y)
		banner:Paint(spec.art, wide * ART, height - 2, spec.far)
		Figure(banner, spec.figure, height)
		banner:Show()
		self.y = self.y + height
		return banner
	end

	-- What to do now -----------------------------------------------------------------------------------------------
	local function MakeNow()
		local card = CreateFrame("Button", nil, area.canvas)
		card.ground = card:CreateTexture(nil, "BACKGROUND")
		card.ground:SetAllPoints()
		card.edges = Skin.Edges(card, Skin.RGB("gold", 0.5))
		card.sign = card:CreateTexture(nil, "ARTWORK")
		card.sign:SetSize(28, 28)
		card.sign:SetPoint("TOPLEFT", 14, -16)
		card.caption = Skin.Caps(card, "", "kicker")
		card.caption:SetPoint("TOPLEFT", 56, -12)
		card.name = Skin.Text(card, "GameFontNormalLarge", "gold")
		card.name:SetPoint("TOPLEFT", card.caption, "BOTTOMLEFT", 0, -4)
		card.where = Skin.Text(card, "GameTooltipText", "soft")
		card.where:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
		for _, text in ipairs({ card.name, card.where }) do
			text:SetJustifyH("LEFT")
			text:SetWordWrap(true)
		end
		card.go = Skin.Button(card, "", function(self) if self.run then self.run() end end, "main", 150)
		Skin.Tooltip(card.go, function(self) return self.tip end)
		card.others = {}
		card:SetScript("OnClick", function(self)
			Skin.Play("click")
			if self.run then self.run() end
		end)
		Skin.Tooltip(card, function(self) return self.tip end)
		return card
	end
	function story:Now(spec)
		local card, bright, inner = Piece("now", MakeNow), spec.bright, self.wide - 56 - 14
		card.run, card.tip = spec.run, spec.tip
		card:SetEnabled(spec.run ~= nil)
		card.ground:SetColorTexture(Skin.RGB(bright and "gold" or "text", bright and 0.11 or 0.04))
		card.edges.Color(Skin.RGB(bright and "gold" or "text", bright and 0.55 or 0.15))
		card.caption:SetText(U.Upper(spec.caption))
		card.name:SetWidth(inner)
		card.name:SetText(spec.name)
		card.name:SetTextColor(Skin.RGB(bright and "gold" or "text"))
		card.where:SetWidth(inner)
		card.where:SetText(spec.where or "")
		PaintSign(card.sign, spec.sign)
		local top = 12 + Tall(card.caption, 12) + 4 + Tall(card.name, 16) + 3 + (spec.where and Tall(card.where) or 0) + 10
		local row = LayButtons(card, spec.buttons, 56, top, inner)
		self.y = self.y + 10
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x, -self.y)
		card:SetSize(self.wide, top + row + (row > 0 and 12 or 2))
		self.y = self.y + card:GetHeight()
		return card
	end

	-- The road -----------------------------------------------------------------------------------------------------
	function story:Road()
		LayRail()
		railCount = railCount + 1
		if not rails[railCount] then
			local made = { pale = area.canvas:CreateTexture(nil, "BACKGROUND", nil, 1), gold = area.canvas:CreateTexture(nil, "BACKGROUND", nil, 2) }
			made.pale:SetColorTexture(1, 1, 1, 0.14)
			made.gold:SetColorTexture(Skin.RGB("gold", 0.75))
			rails[railCount] = made
		end
		rail = rails[railCount]
		rail.first, rail.last, rail.gilded, rail.x = nil, nil, nil, self.x
		self.y = self.y + 12
	end
	function story:Stage(words, role)
		local head = Piece("stage", function()
			local made = CreateFrame("Frame", nil, area.canvas)
			made.text = Skin.Text(made, "GameFontNormal", "text")
			made.text:SetPoint("LEFT", SEAL + 18, 0)
			made.rule = made:CreateTexture(nil, "ARTWORK")
			made.rule:SetHeight(1)
			made.rule:SetPoint("LEFT", made.text, "RIGHT", 10, 0)
			made.rule:SetPoint("RIGHT")
			return made
		end)
		head.text:SetText(words)
		head.text:SetTextColor(Skin.RGB(role or "kicker"))
		head.rule:SetColorTexture(Skin.RGB(role or "kicker", 0.3))
		self.y = self.y + 8
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x, -self.y)
		head:SetSize(self.wide, Tall(head.text) + 6)
		self.y = self.y + head:GetHeight() + 2
	end
	local function MakeStep()
		local row = CreateFrame("Button", nil, area.canvas)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row.ground = row:CreateTexture(nil, "BACKGROUND")
		row.ground:SetPoint("TOPLEFT", SEAL + 10, 0)
		row.ground:SetPoint("BOTTOMRIGHT")
		local hover = row:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints(row.ground)
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
		-- (the one whose details are open: a mark on its left, a lighter ground)
		row.chosen = row:CreateTexture(nil, "BORDER")
		row.chosen:SetPoint("TOPLEFT", row.ground, "TOPLEFT")
		row.chosen:SetPoint("BOTTOMLEFT", row.ground, "BOTTOMLEFT")
		row.chosen:SetWidth(2)
		row.chosen:SetColorTexture(Skin.RGB("gold"))
		row.seal = Skin.RoundPortrait(row, SEAL)
		row.seal:SetPoint("LEFT", 2, 0)
		row.number = Skin.Text(row, "GameTooltipTextSmall", "text")
		row.number:SetDrawLayer("OVERLAY")
		row.number:SetPoint("CENTER", row.seal, "CENTER")
		row.sign = row:CreateTexture(nil, "OVERLAY")
		row.sign:SetSize(SIGN, SIGN)
		row.sign:SetPoint("CENTER", row.seal, "CENTER")
		row.name = Skin.Text(row, "GameTooltipText", "text")
		row.name:SetPoint("LEFT", row.ground, "LEFT", 8, 0)
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(true)
		row.state = Skin.Text(row, "GameTooltipTextSmall", "muted")
		row.state:SetPoint("RIGHT", -8, 0)
		row:SetScript("OnClick", function(self, button)
			if not self.run then return end
			Skin.Play("click")
			self.run(self, button)
		end)
		Skin.ItemTooltip(row, function(self) return self.link end, "ANCHOR_RIGHT")
		Skin.Tooltip(row, function(self) return not self.link and self.tip or nil end)
		return row
	end
	function story:Step(spec)
		if not rail then self:Road() end
		local row, look = Piece("step", MakeStep), SEALS[spec.kind]
		row.run, row.tip, row.link, row.kind = spec.run, spec.tip, spec.link, spec.kind
		row.current = spec.kind == "now"
		row.padFirst, row.padRight = row.current or nil, spec.padRight
		row.seal:SetTexCoord(0, 1, 0, 1)
		row.seal:SetDesaturated(false)
		if spec.face then
			row.seal:SetVertexColor(1, 1, 1)
			spec.face(row.seal)
			if spec.kind == "far" then
				row.seal:SetDesaturated(true)
				row.seal:SetVertexColor(0.65, 0.65, 0.65)
			end
		else
			row.seal:SetTexture(WHITE)
			row.seal:SetVertexColor(DARK[1], DARK[2], DARK[3])
		end
		row.seal.ring:SetVertexColor(Skin.RGB(look[1], look[2]))
		row.number:SetText(not (spec.sign or spec.face) and spec.number or "")
		row.number:SetTextColor(Skin.RGB(look[3]))
		PaintSign(row.sign, spec.sign)
		row.ground:SetColorTexture(Skin.RGB("gold", (row.current and 0.12 or 0) + (spec.chosen and 0.08 or 0)))
		row.chosen:SetShown(spec.chosen and true or false)
		row.state:SetText(spec.state or "")
		row.state:SetTextColor(Skin.RGB(spec.stateRole or row.current and "gold" or "muted"))
		local room = self.wide - SEAL - 26 - (spec.state and U.Measure(row.state, "GetStringWidth", 60) + 14 or 0)
		row.name:SetWidth(math.max(80, room))
		row.name:SetText(spec.name)
		row.name:SetTextColor(Skin.RGB(spec.role or look[3]))
		local height = math.max(SEAL + 6, Tall(row.name) + 10)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x, -self.y)
		row:SetSize(self.wide, height)
		row.top = self.y
		-- (the line from the first seal to the last, gilded as far as you are)
		rail.first = rail.first or self.y + height / 2
		rail.last = self.y + height / 2
		if spec.kind == "done" or spec.kind == "now" then rail.gilded = rail.last end
		self.y = self.y + height + 2
		return row
	end
	local CHECK = Skin.GlyphSign("check", "good")
	function story:Fold(words, state, run) return self:Step({ name = words, sign = CHECK, kind = "done", state = state, run = run }) end

	-- A thing of a list ---------------------------------------------------------------------------------------------
	local ICON = 34
	local function MakeLine()
		local row = CreateFrame("Button", nil, area.canvas)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		local hover = row:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, Skin.HOVER)
		row.above = row:CreateTexture(nil, "BORDER")
		row.above:SetPoint("TOPLEFT")
		row.above:SetPoint("TOPRIGHT")
		row.above:SetHeight(1)
		row.above:SetColorTexture(1, 1, 1, 0.08)
		row.icon = Skin.Icon(row, ICON)
		row.icon:SetPoint("LEFT", 4, 0)
		row.icon:EnableMouse(false)
		row.ring = Skin.RoundPortrait(row, ICON)
		row.ring:SetPoint("LEFT", 4, 0)
		row.ring:SetTexture(WHITE)
		row.ring:SetVertexColor(DARK[1], DARK[2], DARK[3])
		row.sign = row:CreateTexture(nil, "OVERLAY")
		row.sign:SetSize(18, 18)
		row.sign:SetPoint("CENTER", row.ring, "CENTER")
		row.name = Skin.Text(row, "GameFontNormal", "text")
		row.where = Skin.Text(row, "GameTooltipTextSmall", "soft")
		for _, text in ipairs({ row.name, row.where }) do
			text:SetJustifyH("LEFT")
			text:SetWordWrap(true)
		end
		row.where:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
		row.state = Skin.Text(row, "GameTooltipTextSmall", "muted")
		row.state:SetJustifyH("RIGHT")
		row.gauge = Skin.ProgressLine(row, 4)
		row.go = Skin.SmallButton(row, "", function(self) if self.run then self.run() end end)
		row.go:SetPoint("RIGHT", -4, 0)
		Skin.Tooltip(row.go, function(self) return self.tip end)
		row:SetScript("OnClick", function(self, mouse)
			if not self.run then return end
			Skin.Play("click")
			self.run(self, mouse)
		end)
		Skin.ItemTooltip(row, function(self) return self.item end, "ANCHOR_RIGHT")
		Skin.Tooltip(row, function(self) return not self.item and self.tip or nil end)
		return row
	end
	function story:Line(spec)
		LayRail()
		local row, wide = Piece("line", MakeLine), self.wide
		row.run, row.tip, row.item, row.padRight = spec.run, spec.tip, spec.item, spec.padRight
		row.above:SetShown(spec.rule and true or false)
		row.icon:SetShown(spec.icon ~= nil)
		row.ring:SetShown(spec.icon == nil)
		row.ring.ring:SetShown(spec.icon == nil)
		if spec.icon then row.icon:Set(spec.icon, spec.quality) end
		row.ring.ring:SetVertexColor(Skin.RGB(spec.role or "gold", 0.8))
		PaintSign(row.sign, not spec.icon and spec.sign or nil)
		local right = 4
		row.go:SetShown(spec.button ~= nil)
		if spec.button then
			row.go:SetText(spec.button[1])
			row.go.run, row.go.tip = spec.button[2], spec.button[3]
			row.go:Fit()
			right = right + row.go:GetWidth() + 10
		end
		row.state:SetText(spec.state or "")
		row.state:SetTextColor(Skin.RGB(spec.stateRole or "muted"))
		row.gauge:SetShown(spec.share ~= nil)
		row.state:ClearAllPoints()
		row.state:SetPoint("RIGHT", -right, spec.share and 5 or 0)
		if spec.state or spec.share then
			local room = math.max(spec.share and 84 or 0, spec.state and U.Measure(row.state, "GetStringWidth", 60) or 0)
			if spec.share then
				row.gauge:SetWidth(room)
				row.gauge:ClearAllPoints()
				row.gauge:SetPoint("RIGHT", -right, -8)
				row.gauge:Set(spec.share)
			end
			right = right + room + 12
		end
		local left = ICON + 14
		row.name:SetWidth(math.max(60, wide - left - right))
		row.name:SetText(spec.name)
		if spec.nameRole == "quality" then Skin.Quality(row.name, spec.quality or 1) else row.name:SetTextColor(Skin.RGB(spec.nameRole or "text")) end
		Wait(row.name, spec.name, spec.pending)
		row.where:SetWidth(math.max(60, wide - left - right))
		row.where:SetText(spec.where or "")
		row.where:SetTextColor(Skin.RGB(spec.whereRole or "soft"))
		local words = Tall(row.name) + (spec.where and 2 + Tall(row.where, 12) or 0)
		local height = math.max(ICON, words) + 12
		row.name:ClearAllPoints()
		row.name:SetPoint("TOPLEFT", left, -math.floor((height - words) / 2))
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x, -self.y)
		row:SetSize(wide, height)
		row.top = self.y
		self.y = self.y + height
		return row
	end

	-- A road seen whole ----------------------------------------------------------------------------------------------
	local NODE, NODE_WIDE = 38, 118
	local shifts = {} -- (a path's key -> how far its arrows moved it)
	local function MakeNode()
		local node = CreateFrame("Button", nil, area.canvas)
		node.rail = node:CreateTexture(nil, "BACKGROUND")
		node.rail:SetHeight(2)
		node.halo = node:CreateTexture(nil, "BACKGROUND", nil, 1)
		node.halo:SetSize(NODE + 14, NODE + 14)
		node.halo:SetTexture(WHITE)
		node.halo:SetVertexColor(Skin.RGB("gold", 0.35))
		Skin.RoundMask(node, node.halo)
		node.seal = Skin.RoundPortrait(node, NODE)
		node.seal:SetPoint("TOP", 0, -8)
		node.halo:SetPoint("CENTER", node.seal, "CENTER")
		node.number = Skin.Text(node, "GameTooltipText", "text")
		node.number:SetDrawLayer("OVERLAY")
		node.number:SetPoint("CENTER", node.seal, "CENTER")
		node.sign = node:CreateTexture(nil, "OVERLAY")
		node.sign:SetSize(18, 18)
		node.sign:SetPoint("CENTER", node.seal, "CENTER")
		node.name = Skin.Text(node, "GameTooltipTextSmall", "text")
		node.name:SetPoint("TOP", node.seal, "BOTTOM", 0, -8)
		node.state = Skin.Text(node, "GameTooltipTextSmall", "muted")
		node.state:SetPoint("TOP", node.name, "BOTTOM", 0, -2)
		for _, text in ipairs({ node.name, node.state }) do
			text:SetJustifyH("CENTER")
			text:SetWordWrap(true)
			text:SetMaxLines(2)
		end
		local hover = node:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, Skin.HOVER / 2)
		node:SetScript("OnClick", function(self, mouse)
			if not self.run then return end
			Skin.Play("click")
			self.run(self, mouse)
		end)
		Skin.ItemTooltip(node, function(self) return self.link end, "ANCHOR_RIGHT")
		Skin.Tooltip(node, function(self) return not self.link and self.tip or nil end)
		return node
	end
	local function MakeArrow()
		local arrow = Skin.GlyphButton(area.canvas, "chevron", 14, nil, function(self) self.run() end)
		return arrow
	end
	function story:Path(spec)
		LayRail()
		local steps, wide = spec.steps, self.wide
		if not steps[1] then return end
		local scale = 1 + (math.max(1, Skin.TextScale()) - 1) * 0.7
		local fit = math.max(1, math.floor(wide / (NODE_WIDE * scale)))
		local more = #steps > fit
		local side = more and 26 or 0
		if more then fit = math.max(1, math.floor((wide - 2 * side) / (NODE_WIDE * scale))) end
		local first = 1
		if more then
			local at = shifts[spec.key]
			if not at or at.around ~= spec.at then
				at = { around = spec.at, first = (spec.at or 1) - math.floor(fit / 2) }
				shifts[spec.key] = at
			end
			at.first = math.max(1, math.min(at.first, #steps - fit + 1))
			first = at.first
			for which = 1, 2 do
				local arrow = Piece("arrow", MakeArrow)
				local back = which == 1
				Skin.SetGlyph(arrow.glyph, back and "back" or "chevron")
				local can = back and first > 1 or not back and first + fit <= #steps
				arrow:SetEnabled(can)
				arrow:SetAlpha(can and 1 or 0.25)
				arrow.run = function()
					at.first = at.first + (back and -1 or 1) * math.max(1, fit - 1)
					spec.redraw()
				end
				arrow:ClearAllPoints()
				arrow:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x + (back and 0 or wide - 20), -(self.y + 8 + NODE / 2 - 10))
			end
		end
		local count = math.min(fit, #steps - first + 1)
		local each = math.floor((wide - 2 * side) / count)
		local nodes, tall = {}, 0
		for index = 1, count do
			local step = steps[first + index - 1]
			local node, look = Piece("node", MakeNode), SEALS[step.kind or "open"]
			nodes[index] = node
			node.run, node.tip, node.link, node.kind, node.padFirst = step.run, step.tip, step.link, step.kind, step.chosen or nil
			node:SetEnabled(step.run ~= nil)
			node.halo:SetShown(step.chosen and true or false)
			node.seal:SetTexCoord(0, 1, 0, 1)
			node.seal:SetDesaturated(false)
			if step.face then
				node.seal:SetVertexColor(1, 1, 1)
				step.face(node.seal)
			else
				node.seal:SetTexture(WHITE)
				node.seal:SetVertexColor(DARK[1], DARK[2], DARK[3])
			end
			node.seal.ring:SetVertexColor(Skin.RGB(step.chosen and "gold" or look[1], step.chosen and 1 or look[2]))
			node.number:SetText(not (step.sign or step.face) and step.number or "")
			node.number:SetTextColor(Skin.RGB(look[3]))
			PaintSign(node.sign, step.sign)
			-- (over a face: its sign small, at its foot)
			node.sign:ClearAllPoints()
			node.sign:SetPoint("CENTER", node.seal, step.face and "BOTTOMRIGHT" or "CENTER", step.face and -5 or 0, step.face and 5 or 0)
			node.name:SetWidth(each - 10)
			node.name:SetText(step.name)
			node.name:SetTextColor(Skin.RGB(step.chosen and "gold" or look[3]))
			node.state:SetWidth(each - 10)
			node.state:SetText(step.state or "")
			node.state:SetTextColor(Skin.RGB(step.stateRole or "muted"))
			node.rail:SetShown(index < count)
			node.rail:ClearAllPoints()
			node.rail:SetPoint("LEFT", node.seal, "RIGHT", 4, 0)
			node.rail:SetWidth(math.max(1, each - NODE - 8))
			if step.kind == "done" then node.rail:SetColorTexture(Skin.RGB("gold", 0.7)) else node.rail:SetColorTexture(1, 1, 1, 0.16) end
			tall = math.max(tall, 8 + NODE + 8 + Tall(node.name, 12) + 2 + (step.state and Tall(node.state, 12) or 0) + 6)
		end
		for index, node in ipairs(nodes) do
			node:SetSize(each, tall)
			node:ClearAllPoints()
			node:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x + side + (index - 1) * each, -self.y)
		end
		self.y = self.y + tall
		return nodes
	end

	function story:Check(label, get, set, tip)
		local check = Piece("check", function()
			local made
			made = Skin.Check(area.canvas, label, function() return made and made.get and made.get() end, function(on) made.set(on) end, function() return made.said end)
			return made
		end)
		check.get, check.set, check.said = get, set, tip
		check:SetLabel(label)
		check:Refresh()
		self.y = self.y + 6
		check:ClearAllPoints()
		check:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", self.x + 2, -self.y)
		self.y = self.y + math.max(18, check:GetHeight() or 18) + 6
		return check
	end

	-- Panels side by side -------------------------------------------------------------------------------------------
	local PAD, BETWEEN = 12, 10
	local function MakePanel()
		local panel = CreateFrame("Frame", nil, area.canvas)
		-- (under what is written on it)
		panel:SetFrameLevel(math.max(0, area.canvas:GetFrameLevel()))
		panel.ground = panel:CreateTexture(nil, "BACKGROUND", nil, -1)
		panel.ground:SetAllPoints()
		panel.ground:SetColorTexture(1, 1, 1, 0.035)
		panel.edges = Skin.Edges(panel, 1, 1, 1, 0.12)
		panel.title = Skin.Text(panel, "GameFontNormalLarge", "gold")
		panel.title:SetPoint("TOPLEFT", PAD, -PAD)
		panel.title:SetJustifyH("LEFT")
		panel.title:SetWordWrap(true)
		panel.count = Skin.Text(panel, "GameTooltipTextSmall", "muted")
		panel.count:SetPoint("TOPRIGHT", -PAD, -PAD - 3)
		return panel
	end
	function story:Columns(columns, least)
		LayRail()
		if self.y > 0 then self.y = self.y + BETWEEN end
		local x, wide, top = self.x, self.wide, self.y
		local side = #columns > 1 and (wide - BETWEEN * (#columns - 1)) / #columns >= (least or 260) * math.max(1, Skin.TextScale())
		local each = side and math.floor((wide - BETWEEN * (#columns - 1)) / #columns) or wide
		local panels, low = {}, top
		for index, column in ipairs(columns) do
			local panel = Piece("panel", MakePanel)
			panels[index] = panel
			if side then self.y = top end
			local left, first = x + (side and (index - 1) * (each + BETWEEN) or 0), self.y
			panel.edges.Color(Skin.RGB(column.role or "text", column.role and 0.5 or 0.12))
			panel.count:SetText(column.count or "")
			panel.title:SetWidth(math.max(60, each - PAD * 2 - (column.count and U.Measure(panel.count, "GetStringWidth", 40) + 10 or 0)))
			panel.title:SetText(column.title or "")
			panel.title:SetTextColor(Skin.RGB(column.titleRole or "gold"))
			self.x, self.wide = left + PAD, each - PAD * 2
			self.y = first + PAD + (column.title and Tall(panel.title, 16) + 6 or 0)
			column.draw(self)
			LayRail()
			self.y = self.y + PAD
			panel:ClearAllPoints()
			panel:SetPoint("TOPLEFT", area.canvas, "TOPLEFT", left, -first)
			panel:SetSize(each, self.y - first)
			low = math.max(low, self.y)
			if not side and index < #columns then self.y = self.y + BETWEEN end
		end
		if side then
			for _, panel in ipairs(panels) do panel:SetHeight(low - top) end
		end
		self.x, self.wide, self.y = x, wide, low
	end
	return story
end
