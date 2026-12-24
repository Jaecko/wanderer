local _, ns = ...

-- The game's middle-of-the-screen pieces in Wanderer's look (option, on by default): the mirror timers (breath,
-- fatigue, feigned death) like Wanderer's own cast bars (the game's fill kept, its colors are in its atlas per kind of timer, on a dark ground with a fine ink line, the
-- game's metal border gone, the words in Wanderer's font with a soft shadow), and the raid warning and the boss
-- emotes (RaidWarningFrame, which carries both) in the same font, with a soft shadow in place of a thick outline.
-- Nothing is moved, resized or written: each piece stays where the game puts it, with its words, its colors and
-- its values. Everything given back as the game had it when this is turned off. Plain frames of the game, never
-- protected: dressed at any time.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean
local Part = U.Part

local WARNING_FRAMES = { "RaidWarningFrame" }
local TEXT_SIZE = 11 -- a timer's words, as the cast bars' name

local SLOT_FONT = "GameFontNormalHuge" -- the font object of the game's notice pool (RaidWarning.lua)

local timers = setmetatable({}, { __mode = "k" }) -- timer frame -> what it had before { art, text }
local marks = setmetatable({}, { __mode = "k" }) -- timer frame -> our own { ground, edge }, made once, reused
local slots = setmetatable({}, { __mode = "k" }) -- notice lines we dressed: slot -> true
local ready = false

local NIGHT = ns.Skin.Tint({ 0.05, 0.045, 0.04 }, { 0.027, 0.098, 0.106 }) -- (the ground: the style's own)

local function On()
	return ns.db and ns.db.enabled and ns.db.world.noticeLook and true or false
end

local function Plain(frame)
	return type(frame) == "table" and not U.IsSecret(frame) and type(frame.GetObjectType) == "function" and frame or nil
end

-- The mirror timers the game has made (its container keeps them in `mirrorTimers`, three frames made once).
local function Timers()
	local list, seen = {}, {}
	local function Add(frame)
		if Plain(frame) and not seen[frame] then
			seen[frame] = true
			list[#list + 1] = frame
		end
	end
	local container = Plain(_G.MirrorTimerContainer)
	if container then
		for _, frame in ipairs(Part(container, "mirrorTimers") or {}) do Add(frame) end
		for _, frame in ipairs({ Safe(container.GetChildren, container) }) do
			if Part(frame, "StatusBar") then Add(frame) end
		end
	end
	return list
end

-- The bar of a timer (a child of it, else itself) and its words.
local function BarOf(timer)
	local bar = Plain(Part(timer, "StatusBar"))
	if bar and bar.SetStatusBarTexture then return bar end
	return timer.SetStatusBarTexture and timer or nil
end

local function TextOf(timer, bar)
	local text = Part(timer, "Text") or Part(bar, "Text")
	return type(text) == "table" and text.SetFont and text or nil
end

-- The game's drawings around the bar (its metal border and ground): by their keys, and any picture named a border.
local function ArtOf(timer, bar)
	local list, seen = {}, {}
	local function Add(region)
		if type(region) == "table" and region.SetAlpha and not seen[region] and region ~= bar then
			seen[region] = true
			list[#list + 1] = region
		end
	end
	for _, key in ipairs({ "Border", "TextBorder", "Background", "Backdrop" }) do Add(Part(timer, key)) end
	for _, region in ipairs({ Safe(timer.GetRegions, timer) }) do
		if region.GetObjectType and Safe(region.GetObjectType, region) == "Texture" then
			-- (the game's drawings are atlases: ui-castingbar-frame, -background, -textbox)
			local atlas = region.GetAtlas and Clean(Safe(region.GetAtlas, region))
			if type(atlas) == "string" and atlas:lower():find("castingbar") then Add(region) end
		end
	end
	return list
end

local function FontPath()
	return ns.Skin.FontPath(ns.db.label.font)
end

local function DressTimer(timer)
	local bar = BarOf(timer)
	if not bar then return end
	local before = timers[timer]
	if not before then
		before = { art = {} }
		timers[timer] = before
	end
	for _, region in ipairs(ArtOf(timer, bar)) do
		if before.art[region] == nil then before.art[region] = Clean(Safe(region.GetAlpha, region)) or 1 end
		region:SetAlpha(0)
	end
	-- (a dark ground and a fine ink line, as the cast bars of the unit frames)
	local mine = marks[timer]
	if not mine then
		mine = { ground = timer:CreateTexture(nil, "BACKGROUND", nil, -3), edge = timer:CreateTexture(nil, "BACKGROUND", nil, -4) }
		marks[timer] = mine
	end
	mine.ground:ClearAllPoints()
	mine.ground:SetAllPoints(bar)
	mine.ground:SetColorTexture(NIGHT[1], NIGHT[2], NIGHT[3], 0.85)
	mine.edge:ClearAllPoints()
	mine.edge:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 1)
	mine.edge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
	mine.edge:SetColorTexture(0, 0, 0, 0.9)
	mine.ground:Show()
	mine.edge:Show()
	local text = TextOf(timer, bar)
	if text then
		if not before.font then
			local path, size, flags = Safe(text.GetFont, text)
			before.text, before.font = text, { path, size, flags }
		end
		local path = FontPath()
		if path then pcall(text.SetFont, text, path, TEXT_SIZE, "") end
		if text.SetShadowColor then
			text:SetShadowColor(0, 0, 0, 0.95)
			text:SetShadowOffset(1, -1)
		end
	end
end

local function GiveTimerBack(timer, before)
	for region, alpha in pairs(before.art) do pcall(region.SetAlpha, region, alpha) end
	wipe(before.art)
	local mine = marks[timer]
	if mine then
		mine.ground:Hide()
		mine.edge:Hide()
	end
	if before.text and before.font and before.font[1] then
		pcall(before.text.SetFont, before.text, before.font[1], before.font[2] or TEXT_SIZE, before.font[3] or "")
	end
	before.font = nil
	timers[timer] = nil
end

-- The lines of a notice frame: its pool of font strings (RaidWarningFrame.fontStringPool, made as messages come).
local function SlotsOf(name)
	local frame, list = _G[name], {}
	local pool = Part(frame, "fontStringPool")
	if not pool then return list end
	local function Add(slot)
		if type(slot) == "table" and slot.SetFont and slot.GetFont then list[#list + 1] = slot end
	end
	for slot in pairs(Part(pool, "activeObjects") or {}) do Add(slot) end
	for _, slot in ipairs(Part(pool, "inactiveObjects") or {}) do Add(slot) end
	return list
end

local function DressSlot(slot)
	local path, size, flags = Safe(slot.GetFont, slot)
	if not path then return end
	local mine = FontPath()
	-- (the game sets the height itself while a line grows: its size kept, only the face and the outline change;
	-- a line already ours is left alone, and what to give back is the pool's font object, not a size read mid-growth)
	slots[slot] = true
	if mine and (path ~= mine or (flags or "") ~= "") then pcall(slot.SetFont, slot, mine, size, "") end
	if slot.SetShadowColor then
		slot:SetShadowColor(0, 0, 0, 0.9)
		slot:SetShadowOffset(1, -1)
	end
end

local function Dress()
	if not ready or not On() then return end
	for _, timer in ipairs(Timers()) do DressTimer(timer) end
	for _, name in ipairs(WARNING_FRAMES) do
		for _, slot in ipairs(SlotsOf(name)) do DressSlot(slot) end
	end
end

local function GiveBack()
	for timer, before in pairs(timers) do GiveTimerBack(timer, before) end
	local object = _G[SLOT_FONT]
	for slot in pairs(slots) do
		if object and slot.SetFontObject then
			pcall(slot.SetFontObject, slot, object)
			if slot.SetShadowColor and object.GetShadowColor then
				pcall(slot.SetShadowColor, slot, object:GetShadowColor())
				pcall(slot.SetShadowOffset, slot, object:GetShadowOffset())
			end
		end
		slots[slot] = nil
	end
end

function ns.RefreshNotices()
	if not ready then return end
	if On() then Dress() else GiveBack() end
end

function ns.InitNotices()
	local soon = U.Debounce(0.05, Dress)
	local container = Plain(_G.MirrorTimerContainer)
	if container then
		for _, method in ipairs({ "SetupTimer" }) do
			if type(container[method]) == "function" then pcall(hooksecurefunc, container, method, Dress) end
		end
	end
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "MIRROR_TIMER_START", "MIRROR_TIMER_PAUSE", "PLAYER_ENTERING_WORLD" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", soon)
	-- (a notice's slots are made with the game's frame: dressed when it first shows)
	for _, name in ipairs(WARNING_FRAMES) do
		local frame = Plain(_G[name])
		if frame and frame.HookScript then pcall(frame.HookScript, frame, "OnShow", soon) end
		-- (AddMessage takes a line from the pool, perhaps a new one: dressed once it is filled)
		if frame and type(frame.AddMessage) == "function" then pcall(hooksecurefunc, frame, "AddMessage", Dress) end
	end
	ready = true
	ns.RefreshNotices()
end
