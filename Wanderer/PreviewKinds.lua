local _, ns = ...
local L = ns.L

-- The live previews of the other pages (Preview.lua shows them in the settings window's column): an item's
-- tooltip, a few action buttons, a conversation's subtitles, the loot picked up. Each is drawn from the settings
-- of now, with the same pieces as the real thing; a setting under the mouse lights its part, and a line a
-- setting turned off would add is shown faded while that setting is under the mouse.

local U = ns.Util

local WIDTH = 250 -- the room of a sample
local FADED = 0.35 -- a part shown only while its setting, turned off, is under the mouse
local LIT = 0.16 -- the gold behind a lit part

local function Global(name, fallback)
	local value = rawget(_G, name)
	return type(value) == "string" and value or fallback
end

-- A gold ground behind a text or a piece, shown when lit.
local function Light(parent, piece)
	local light = parent:CreateTexture(nil, "ARTWORK", nil, -1)
	light:SetPoint("TOPLEFT", piece, "TOPLEFT", -3, 2)
	light:SetPoint("BOTTOMRIGHT", piece, "BOTTOMRIGHT", 3, -2)
	light:SetColorTexture(ns.Skin.RGB("gold", LIT))
	light:Hide()
	return light
end

-- A frame around a sample, in gold while one of its settings of the whole look is under the mouse.
local function Around(parent, piece)
	local around = CreateFrame("Frame", nil, parent)
	around:SetPoint("TOPLEFT", piece, "TOPLEFT", -4, 4)
	around:SetPoint("BOTTOMRIGHT", piece, "BOTTOMRIGHT", 4, -4)
	around:SetFrameLevel(piece:GetFrameLevel() + 6)
	return ns.Skin.Edges(around, 1, 1, 1, 0)
end

-- An item's tooltip ----------------------------------------------------------------------------------------------
-- A breastplate: its name in its quality's color, the game's lines, then what Wanderer adds (better than yours, to keep,
-- new in Forever, useful in a craft, its sell price), its icon above it and its quality's edge.

local TIP_LINES = {
	-- { part (what a setting shows, nil: always), words(), r, g, b }
	{ nil, function() return Global("ITEM_BIND_ON_EQUIP", "Binds when equipped") end, 1, 1, 1 },
	{ nil, function() return Global("INVTYPE_CHEST", "Chest") end, 1, 1, 1 },
	{ nil, function() return Global("ARMOR_TEMPLATE", "%d Armor"):format(412) end, 1, 1, 1 },
	{ nil, function()
		-- (the game's %c is the sign, given as its code)
		local form = Global("ITEM_MOD_STAMINA", "%c%s Stamina")
		local ok, words = false, nil
		if form:find("%c", 1, true) then ok, words = pcall(string.format, form, 43, "14") end
		return ok and words or "+14 " .. Global("ITEM_MOD_STAMINA_SHORT", "Stamina")
	end, 1, 1, 1 },
	{ "upgrade", function() return L.UPGRADE_BETTER:format(Global("INVTYPE_CHEST", "Chest"), "8") end, "good" },
	{ "verdict", function() return L.VERDICT_KEEP:format(L.PREVIEW_KEEP_WHY) end, "good" },
	{ "fresh", function() return L.VERDICT_FRESH end, 0.36, 0.62, 0.95 },
	{ "reagents", function() return L.REAGENT_USED_IN:format(L.PREVIEW_CRAFTS) end, ns.Skin.COLORS.blue[1], ns.Skin.COLORS.blue[2], ns.Skin.COLORS.blue[3] },
	{ "price", function() return Global("SELL_PRICE", "Sell Price") .. ": " .. U.Coins(23456) end, 1, 1, 1 },
}
-- Each line's setting in the profile (tooltips.<key>).
local TIP_SETTING = { upgrade = "upgrade", verdict = "verdict", fresh = "fresh", reagents = "reagents", price = "sellPrice" }

ns.RegisterPreview("tooltips", {
	Focus = {
		TOOLTIPS_ENABLED = "whole", TOOLTIPS_QUALITY = "whole", TOOLTIPS_ICON = "icon", TOOLTIPS_UPGRADE = "upgrade",
		TOOLTIPS_VERDICT = "verdict", TOOLTIPS_FRESH = "fresh", TOOLTIPS_REAGENTS = "reagents", TOOLTIPS_SELLPRICE = "price",
	},
	Make = function(parent)
		local frame = CreateFrame("Frame", nil, parent)
		frame.tip, frame.skin = ns.Skin.CreateWindow(nil, nil, frame)
		frame.skin.minOpacity = nil
		frame.tip:EnableMouse(false)
		frame.tip:Show()
		frame.name = ns.Skin.CreateText(frame.tip, "GameTooltipHeaderText")
		frame.name:SetText(L.PREVIEW_ITEM)
		frame.texts, frame.lights = {}, {}
		for index, line in ipairs(TIP_LINES) do
			local text = ns.Skin.CreateText(frame.tip, "GameTooltipText", tonumber(line[3]), line[4], line[5])
			if text.SetWordWrap then text:SetWordWrap(false) end
			if type(line[3]) == "string" then text:SetTextColor(ns.Skin.RGB(line[3])) end
			frame.texts[index] = text
			frame.lights[index] = Light(frame.tip, text)
		end
		frame.edges = Around(frame, frame.tip)
		return frame
	end,
	Signature = function()
		local t, l = ns.db.tooltips, ns.db.label
		return table.concat({ tostring(t.enabled), tostring(t.icon), tostring(t.quality), tostring(t.sellPrice),
			tostring(t.reagents), tostring(t.verdict), tostring(t.fresh), tostring(t.upgrade), tostring(l.style),
			tostring(l.font), tostring(l.bgOpacity), tostring(l.padding), tostring(l.scale) }, "|")
	end,
	Draw = function(frame, focus)
		local t, l = ns.db.tooltips, ns.db.label
		local styled = t.enabled and true or false
		local margin = ns.Skin.Margin()
		local font = ns.Skin.FontPath(l.font)
		local r, g, b = U.QualityColor(4)
		frame.name:SetTextColor(r, g, b)
		if font then frame.name:SetFont(font, 14, "") end
		-- (its icon above it: room kept for it)
		local icon = styled and t.icon
		local top = margin + ((icon or focus == "icon") and 14 or 0)
		frame.name:ClearAllPoints()
		frame.name:SetPoint("TOPLEFT", frame.tip, "TOPLEFT", margin, -top)
		local width, height, previous = U.Measure(frame.name, "GetStringWidth", 120), U.Measure(frame.name, "GetStringHeight", 14), frame.name
		for index, line in ipairs(TIP_LINES) do
			local text, part = frame.texts[index], line[1]
			local on = not part or (styled and t[TIP_SETTING[part]] and true or false)
			local shown = on or focus == part
			if font then text:SetFont(font, 12, "") end
			text:SetText(line[2]())
			text:SetShown(shown)
			text:SetAlpha(on and 1 or FADED)
			frame.lights[index]:SetShown(shown and part ~= nil and focus == part)
			if shown then
				text:ClearAllPoints()
				text:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
				width = math.max(width, U.Measure(text, "GetStringWidth", 100))
				height = height + 2 + U.Measure(text, "GetStringHeight", 12)
				previous = text
			end
		end
		width = math.min(width, WIDTH - margin * 2)
		frame.tip:SetSize(width + margin * 2, height + top + margin)
		frame.tip:ClearAllPoints()
		frame.tip:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -14)
		-- (not styled by Wanderer: the game's own look)
		frame.skin:SetFixedStyle(styled and l.style or "blizzard", styled and l.bgOpacity or 90)
		if icon or focus == "icon" then
			frame.skin:SetTopBadge("Interface\\Icons\\INV_Chest_Plate04", nil, true)
		else
			frame.skin:ClearTopBadge()
		end
		frame.skin:SetHighlight(styled and t.quality and "quality" or nil, r, g, b)
		frame.skin:Layout()
		frame.edges.Color(ns.Skin.RGB("gold", focus == "whole" and 0.9 or 0))
		frame:SetSize(frame.tip:GetWidth() + 8, frame.tip:GetHeight() + 18)
	end,
})

-- Action buttons ------------------------------------------------------------------------------------------------
-- A row of the game's action buttons, four with a spell, two empty: their border and their empty slot's ground
-- at the opacity chosen (BarSlots.lua draws the real ones the same way).

local SPELLS = { "Spell_Fire_Fireball02", "Spell_Frost_FrostBolt02", "Spell_Holy_Heal", "Ability_Warrior_Cleave", false, false }
local BUTTON = 36

-- The art of the game's first action button, read once: its frame and its empty slot (a texture or an atlas).
local function ButtonArt()
	local real = rawget(_G, "ActionButton1")
	local frame, slot = {}, {}
	local normal = real and real.GetNormalTexture and real:GetNormalTexture()
	if normal then frame.atlas, frame.file = normal.GetAtlas and normal:GetAtlas(), normal:GetTexture() end
	local ground = real and (real.SlotBackground or real.SlotArt)
	if ground then slot.atlas, slot.file = ground.GetAtlas and ground:GetAtlas(), ground:GetTexture() end
	frame.file = frame.file or "Interface\\Buttons\\UI-Quickslot2"
	slot.file = slot.file or "Interface\\Buttons\\UI-EmptySlot-Disabled"
	return frame, slot
end

local function Paint(texture, art)
	if art.atlas and U.HasAtlas(art.atlas) then texture:SetAtlas(art.atlas) else texture:SetTexture(art.file) end
end

ns.RegisterPreview("bars", {
	Focus = { BARS_BORDER = "border", BARS_BACKGROUND = "ground" },
	Make = function(parent)
		local frame = CreateFrame("Frame", nil, parent)
		local art, slotArt = ButtonArt()
		frame.buttons = {}
		for index, spell in ipairs(SPELLS) do
			local button = CreateFrame("Frame", nil, frame)
			button:SetSize(BUTTON, BUTTON)
			button:SetPoint("TOPLEFT", frame, "TOPLEFT", 4 + (index - 1) * (BUTTON + 6), -10)
			button.slot = button:CreateTexture(nil, "BACKGROUND")
			button.slot:SetAllPoints()
			Paint(button.slot, slotArt)
			if spell then
				button.icon = button:CreateTexture(nil, "ARTWORK")
				button.icon:SetAllPoints()
				button.icon:SetTexture("Interface\\Icons\\" .. spell)
				button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			end
			button.border = button:CreateTexture(nil, "OVERLAY")
			-- (the classic frame is larger than its button: as the game draws it)
			if art.atlas and U.HasAtlas(art.atlas) then button.border:SetAllPoints() else
				button.border:SetPoint("CENTER")
				button.border:SetSize(BUTTON * 1.8, BUTTON * 1.8)
			end
			Paint(button.border, art)
			button.light = Light(frame, button)
			frame.buttons[index] = button
		end
		return frame
	end,
	Signature = function() return tostring(ns.db.bars.border) .. "|" .. tostring(ns.db.bars.background) end,
	Draw = function(frame, focus)
		local border, ground = (ns.db.bars.border or 15) / 100, (ns.db.bars.background or 45) / 100
		for _, button in ipairs(frame.buttons) do
			button.border:SetAlpha(border)
			button.slot:SetAlpha(button.icon and 1 or ground)
			-- (the border lights every button, the ground the empty ones)
			button.light:SetShown(focus == "border" or (focus == "ground" and not button.icon))
		end
		frame:SetSize(4 + #SPELLS * (BUTTON + 6), BUTTON + 20)
	end,
})

-- A conversation's subtitles -------------------------------------------------------------------------------------
-- The scene's panel: the speaker's name and title, then what is said, at the size, opacity and paper chosen.

local scene = {
	Focus = { SCENE_ENABLED = "whole", SCENE_TEXT_SIZE = "words", SCENE_BG_OPACITY = "whole", SCENE_PARCHMENT = "whole" },
	Make = function(parent)
		local frame = CreateFrame("Frame", nil, parent)
		frame.panel, frame.skin = ns.Skin.CreateWindow(nil, nil, frame)
		frame.panel:EnableMouse(false)
		frame.panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -6)
		frame.panel:Show()
		frame.name = ns.Skin.CreateText(frame.panel, "GameTooltipHeaderText")
		frame.name:SetText(L.THEME_SAMPLE_NAME)
		frame.name:SetPoint("TOPLEFT", frame.panel, "TOPLEFT", 14, -12)
		frame.title = ns.Skin.CreateText(frame.panel, "GameTooltipText")
		frame.title:SetText(L.THEME_SAMPLE_ROLE)
		frame.title:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -2)
		frame.words = ns.Skin.CreateText(frame.panel, "GameTooltipText")
		frame.words:SetText(L.PREVIEW_DIALOGUE)
		frame.words:SetJustifyH("LEFT")
		frame.words:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -10)
		frame.light = Light(frame.panel, frame.words)
		frame.edges = Around(frame, frame.panel)
		return frame
	end,
	Signature = function()
		local s = ns.db.scene
		return table.concat({ tostring(s.enabled), tostring(s.textSize), tostring(s.bgOpacity), tostring(s.parchment),
			tostring(ns.db.label.font), tostring(ns.db.label.style) }, "|")
	end,
	Draw = function(frame, focus)
		local s = ns.db.scene
		local size = s.textSize or 16
		local paper = s.parchment and true or false
		local font = ns.Skin.FontPath(ns.db.label.font)
		local inks = paper and ns.Skin.INK or ns.Skin.COLORS
		local function Ink(text, role)
			local c = inks[role] or inks.text
			text:SetTextColor(c[1], c[2], c[3])
		end
		if font then
			frame.name:SetFont(font, size + 3, "")
			frame.title:SetFont(font, math.max(10, size - 2), "")
			frame.words:SetFont(font, size, "")
		end
		Ink(frame.name, "gold")
		Ink(frame.title, "kicker")
		Ink(frame.words, "text")
		frame.words:SetWidth(WIDTH - 28)
		local height = 12 + U.Measure(frame.name, "GetStringHeight", size) + 2 + U.Measure(frame.title, "GetStringHeight", size)
			+ 10 + U.Measure(frame.words, "GetStringHeight", size * 3) + 14
		frame.panel:SetSize(WIDTH, height)
		if frame.paper ~= paper then
			ns.Skin.Parchment(frame.panel, paper)
			frame.paper = paper
		end
		local opacity = s.bgOpacity or 90
		frame.skin.fixedOpacity, frame.skin.minOpacity = opacity, opacity / 100
		frame.skin:ApplyStyle()
		frame.skin:Layout()
		-- (no subtitles: the game's own talking windows, the sample faded)
		frame.panel:SetAlpha(s.enabled and 1 or FADED)
		frame.light:SetShown(focus == "words")
		frame.edges.Color(ns.Skin.RGB("gold", focus == "whole" and 0.9 or 0))
		frame:SetSize(WIDTH + 8, height + 12)
	end,
}
ns.RegisterPreview("scene", scene)

-- The Styles page ------------------------------------------------------------------------------------------------
-- What the look is made of, each under its name: the label (its frame, font, background, spacing), a window of
-- Wanderer's in the look chosen, and a conversation's panel.

local SCENE_ROOM = 290 -- what the conversation's panel and the preview's own words take

local function Kicker(frame, words)
	local caps = ns.Skin.Caps(frame, words)
	caps:SetWidth(WIDTH)
	caps:SetJustifyH("LEFT")
	return caps
end

ns.RegisterPreview("styles", {
	Focus = { LABEL_STYLE = "label", LABEL_FONT = "all", LABEL_SCALE = "all", LABEL_BG_OPACITY = "label", LABEL_PADDING = "label",
		WINDOW_LOOK = "window", LABEL_TEXT_SCALE = "window", LABEL_WINDOW_SCALE = "window", COLOR_MODE = "words", SCENE_PARCHMENT = "scene" },
	Make = function(parent)
		local frame = CreateFrame("Frame", nil, parent)
		frame.labelCaps, frame.windowCaps, frame.sceneCaps = Kicker(frame, L.STYLES_LABEL), Kicker(frame, L.SECTION_WINDOWS), Kicker(frame, L.STYLES_READING)
		frame.labelCaps:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, 0)
		frame.label, frame.skin = ns.Skin.CreateWindow(nil, nil, frame)
		frame.skin.minOpacity = nil -- (the opacity chosen, as it is)
		frame.label:SetPoint("TOPLEFT", frame.labelCaps, "BOTTOMLEFT", 0, -8)
		frame.label:EnableMouse(false)
		frame.label:Show()
		frame.lines = {}
		for index, line in ipairs(ns.Skin.SAMPLE_LINES) do
			frame.lines[index] = ns.Skin.CreateText(frame.label, "GameTooltipText", line[3], line[4], line[5])
			frame.lines[index]:SetText(L[line[1]])
			frame.lines[index]:SetJustifyH("LEFT")
		end
		-- (both looks of a window, the one chosen shown: the real windows take it at the next /reload)
		frame.windows = {}
		frame.windows.wanderer, frame.own = ns.Skin.CreateWindow(nil, nil, frame)
		frame.windows.wanderer:Show()
		if ns.Skin.HasTemplate("DefaultPanelTemplate") then
			local ok, panel = pcall(CreateFrame, "Frame", nil, frame, "DefaultPanelTemplate")
			frame.windows.game = ok and panel or nil
		end
		frame.words = CreateFrame("Frame", nil, frame)
		for _, key in ipairs({ "title", "friend", "enemy", "loot" }) do
			frame[key] = ns.Skin.CreateText(frame.words, "GameTooltipText")
			frame[key]:SetJustifyH("LEFT")
		end
		frame.title:SetText(L.ADDON_TITLE)
		frame.friend:SetText(L.PREVIEW_FRIEND)
		frame.enemy:SetText(L.PREVIEW_ENEMY)
		frame.loot:SetText(L.PREVIEW_LOOT_RARE)
		frame.friend:SetPoint("TOPLEFT", frame.words, "TOPLEFT", 14, -34)
		frame.enemy:SetPoint("LEFT", frame.friend, "RIGHT", 14, 0)
		frame.loot:SetPoint("TOPLEFT", frame.friend, "BOTTOMLEFT", 0, -6)
		frame.light = Light(frame.words, frame.friend)
		frame.lightEnemy = Light(frame.words, frame.enemy)
		frame.scene = scene.Make(frame)
		frame.labelEdges, frame.windowEdges = Around(frame, frame.label), Around(frame, frame.words)
		return frame
	end,
	Signature = function()
		local l, host = ns.db.label, ns.SettingsPreviewHost()
		return table.concat({ tostring(host and math.floor(host:GetHeight())), scene.Signature(), tostring(l.scale), tostring(l.bgOpacity), tostring(l.padding), tostring(l.windowLook),
			tostring(l.textScale), tostring(l.windowScale), tostring(ns.Skin.ColorMode()) }, "|")
	end,
	Draw = function(frame, focus)
		local l = ns.db.label
		local font, scale, margin = ns.Skin.FontPath(l.font), l.scale or 1, ns.Skin.Margin()
		-- The label.
		local height, width = margin, 0
		for index, line in ipairs(ns.Skin.SAMPLE_LINES) do
			local text = frame.lines[index]
			if font then text:SetFont(font, math.floor(line[2] * scale + 0.5), "") end
			if index == 1 then text:SetTextColor(ns.Skin.ScreenRGB("good")) end
			text:SetWidth(WIDTH - margin * 2)
			text:ClearAllPoints()
			text:SetPoint("TOPLEFT", frame.label, "TOPLEFT", margin, -height)
			height = height + U.Measure(text, "GetStringHeight", line[2]) + 2
			width = math.max(width, U.Measure(text, "GetStringWidth", 100))
		end
		height = height - 2 + margin
		frame.label:SetSize(math.min(WIDTH, width + margin * 2 + 2), height)
		frame.skin:SetFixedStyle(l.style, l.bgOpacity)
		frame.skin:Layout()
		local total = U.Measure(frame.labelCaps, "GetStringHeight", 12) + 8 + height + 16
		-- The window: its look, its words' size, its own size (never past the column).
		local game = l.windowLook == "game" and frame.windows.game ~= nil
		local size = 12 * (l.textScale or 1) * (l.windowScale or 1) * scale
		for _, key in ipairs({ "title", "friend", "enemy", "loot" }) do
			if font then frame[key]:SetFont(font, math.floor(size + (key == "title" and not game and 2 or 0) + 0.5), "") end
		end
		frame.title:SetTextColor(ns.Skin.ScreenRGB("gold"))
		frame.friend:SetTextColor(ns.Skin.ScreenRGB("good"))
		frame.enemy:SetTextColor(ns.Skin.ScreenRGB("bad"))
		frame.loot:SetTextColor(0, 0.44, 0.87)
		frame.title:ClearAllPoints()
		if game then frame.title:SetPoint("TOP", frame.words, "TOP", 0, -5) else frame.title:SetPoint("TOPLEFT", frame.words, "TOPLEFT", 14, -10) end
		local head = 10 + U.Measure(frame.title, "GetStringHeight", size) + 8
		frame.friend:SetPoint("TOPLEFT", frame.words, "TOPLEFT", 14, -head)
		frame.loot:SetWidth(WIDTH - 28)
		local tall = head + U.Measure(frame.friend, "GetStringHeight", size) + 6 + U.Measure(frame.loot, "GetStringHeight", size) + 14
		frame.windowCaps:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -total)
		total = total + U.Measure(frame.windowCaps, "GetStringHeight", 12) + 8
		for key, window in pairs(frame.windows) do
			window:SetShown((key == "game") == game)
			window:EnableMouse(false)
			window:ClearAllPoints()
			window:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -total)
			window:SetSize(WIDTH, tall)
		end
		frame.own:SetFixedStyle(l.style, math.max(l.bgOpacity or 0, 90))
		frame.own:Layout()
		frame.words:ClearAllPoints()
		frame.words:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -total)
		frame.words:SetSize(WIDTH, tall)
		frame.words:SetFrameLevel(frame:GetFrameLevel() + 8)
		frame.light:SetShown(focus == "words")
		frame.lightEnemy:SetShown(focus == "words")
		total = total + tall + 16
		frame.labelEdges.Color(ns.Skin.RGB("gold", (focus == "label" or focus == "all") and 0.9 or 0))
		frame.windowEdges.Color(ns.Skin.RGB("gold", (focus == "window" or focus == "all") and 0.9 or 0))
		-- The conversation's panel: under them where the window is tall enough, else in their place while its setting is under the mouse.
		local host = ns.SettingsPreviewHost()
		local short = host ~= nil and total + SCENE_ROOM > host:GetHeight()
		local alone = short and focus == "scene"
		for _, piece in ipairs({ frame.labelCaps, frame.label, frame.windowCaps, frame.words }) do piece:SetShown(not alone) end
		if alone then
			total = 0
			for _, window in pairs(frame.windows) do window:Hide() end
		end
		frame.sceneCaps:SetShown(alone or not short)
		frame.scene:SetShown(alone or not short)
		if short and not alone then return frame:SetSize(WIDTH + 8, total - 16) end
		frame.sceneCaps:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -total)
		total = total + U.Measure(frame.sceneCaps, "GetStringHeight", 12) + 2
		scene.Draw(frame.scene, (focus == "scene" or focus == "all") and "whole" or nil)
		frame.scene:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -total)
		frame:SetSize(WIDTH + 8, total + frame.scene:GetHeight())
	end,
})

-- The loot picked up -----------------------------------------------------------------------------------------------
-- The lines of LootFeed.lua: a fading ground, a tint of the quality at the left, the icon, the name in its quality's
-- color, how many. Those under the quality chosen are left out (shown faded while that setting is under the mouse).

local LOOT = {
	-- { quality (nil: money), icon, words key, count }
	{ nil, "INV_Misc_Coin_02", nil, 0 },
	{ 0, "INV_Misc_Bone_HumanSkull_01", "PREVIEW_LOOT_POOR", 3 },
	{ 1, "INV_Misc_Food_15", "PREVIEW_LOOT_COMMON", 5 },
	{ 2, "INV_Chest_Chain_05", "PREVIEW_LOOT_UNCOMMON", 1 },
	{ 3, "INV_Misc_Gem_Pearl_04", "PREVIEW_LOOT_RARE", 1 },
}
local ROW = 30

ns.RegisterPreview("loot", {
	Focus = { LOOT_FEED = "whole", LOOT_FEED_QUALITY = "quality", LOOT_FEEDMONEY = "money" },
	Make = function(parent)
		local frame = CreateFrame("Frame", nil, parent)
		frame.rows = {}
		for index, loot in ipairs(LOOT) do
			local row = CreateFrame("Frame", nil, frame)
			row:SetSize(WIDTH, ROW)
			row.ground = ns.Skin.FadingRule(row:CreateTexture(nil, "BACKGROUND"), 0.62, false, { 0, 0, 0 })
			row.ground:SetAllPoints()
			row.tint = row:CreateTexture(nil, "ARTWORK")
			row.tint:SetPoint("TOPLEFT")
			row.tint:SetPoint("BOTTOMLEFT")
			row.tint:SetWidth(2)
			row.icon = ns.Skin.Icon(row, ROW - 8)
			row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
			row.icon:Set("Interface\\Icons\\" .. loot[2])
			row.name = ns.Skin.ScreenText(row, "GameTooltipText", "text")
			row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
			row.name:SetPoint("RIGHT", row, "RIGHT", -8, 0)
			row.name:SetJustifyH("LEFT")
			if row.name.SetWordWrap then row.name:SetWordWrap(false) end
			row.light = Light(row, row)
			frame.rows[index] = row
		end
		return frame
	end,
	Signature = function()
		local l = ns.db.loot
		return table.concat({ tostring(l.feed), tostring(l.feedQuality), tostring(l.feedMoney) }, "|")
	end,
	Draw = function(frame, focus)
		local l = ns.db.loot
		local least = tonumber(l.feedQuality) or 1
		local y = 6
		for index, loot in ipairs(LOOT) do
			local row, quality = frame.rows[index], loot[1]
			local on, part
			if quality == nil then
				on, part = l.feedMoney and true or false, "money"
				row.name:SetText(U.Coins(4321))
				row.name:SetTextColor(ns.Skin.ScreenRGB("gold"))
				row.tint:SetColorTexture(ns.Skin.ScreenRGB("gold", 1))
			else
				on, part = quality >= least, "quality"
				local r, g, b = U.QualityColor(quality)
				row.name:SetText(L[loot[3]] .. (loot[4] > 1 and "  x" .. loot[4] or ""))
				row.name:SetTextColor(r, g, b)
				row.tint:SetColorTexture(r, g, b, 1)
			end
			local shown = on or focus == part
			row:SetShown(shown)
			if shown then
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -y)
				row:SetAlpha((on and l.feed) and 1 or FADED)
				row.light:SetShown(focus == part or focus == "whole")
				y = y + ROW + 4
			end
		end
		frame:SetSize(WIDTH + 8, y + 2)
	end,
})
