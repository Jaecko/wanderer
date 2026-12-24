local _, ns = ...

-- The speech bubbles the game draws over heads in the world (say, yell, what an NPC says, your group), dressed as
-- Wanderer's tooltips (the kit's own tooltip skin, whatever the chat's look or the colors chosen in it), the words
-- in the tooltips' font at the size of the chat's lines, in the color the chat gives that kind of line (say white,
-- yell red, your group blue..., your own colors when you changed them in the game). The game's own bubble option stays the
-- player's: no bubble is made here, only the ones the game shows are dressed.
-- Safe by construction: the game forbids touching bubbles in an instance (C_ChatBubbles hands none out there, and
-- nothing is tried): they stay the game's own, silently. Looked for only after a chat line that makes a bubble (the
-- next frame, then a moment later), never each frame. Each bubble is dressed once, then kept dressed (looked at
-- again when the game gives it a new line). Off: every piece back as it was.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Clean = U and U.Clean

local WORDS = { 0.95, 0.93, 0.88 } -- the words of a bubble whose line is not known, in the tooltips' light
local HEARD_FOR, HEARD_MOST = 15, 20 -- the lines heard, kept a moment to know each bubble's kind (seconds, lines)
local INSET = 6 -- the tooltip's edge inside the game's bubble (whose own room around the words is wider)

-- The events that make a bubble: said near you (the world), a creature, your group (when the game shows them).
local EVENTS = { CHAT_MSG_SAY = true, CHAT_MSG_YELL = true, CHAT_MSG_MONSTER_SAY = true, CHAT_MSG_MONSTER_YELL = true,
	CHAT_MSG_MONSTER_PARTY = true, CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true, CHAT_MSG_RAID = true,
	CHAT_MSG_RAID_LEADER = true }

-- The lines just heard: { key (the words, plain; nil when the game hides them), kind (SAY, YELL...), at, taken }.
local heard = {}

-- (a bubble writes the line as it reads: no color code, no link, one space between words)
local function Key(text)
	text = Clean(text)
	if type(text) ~= "string" then return nil end
	return strtrim((U.PlainText(text):gsub("%s+", " ")))
end

local function Hear(event, text)
	local now = GetTime()
	while heard[1] and (#heard >= HEARD_MOST or now - heard[1].at > HEARD_FOR) do table.remove(heard, 1) end
	heard[#heard + 1] = { key = Key(text), kind = event:gsub("^CHAT_MSG_", ""), at = now }
end

-- The line a bubble holds: the same words, the latest first; else the only line heard no bubble has taken yet.
local function LineOf(text)
	local key, now = Key(text), GetTime()
	local alone, many
	for at = #heard, 1, -1 do
		local line = heard[at]
		if now - line.at <= HEARD_FOR then
			if key and line.key == key then return line end
			if not line.taken and (not key or not line.key) then
				many = alone ~= nil
				alone = alone or line
			end
		end
	end
	return not many and alone or nil
end

-- The chat's color of a kind of line (yours, when you changed it).
local function ColorOf(kind)
	local r, g, b = ns.ChatColor(kind)
	if r then return r, g, b end
	return WORDS[1], WORDS[2], WORDS[3]
end

local dressed = setmetatable({}, { __mode = "k" }) -- holder -> what it was, and what is drawn on it
local scheduled = false

local function Wanted()
	local settings = ns.Settings()
	return ns.On() and settings and settings.worldBubbles
		and C_ChatBubbles ~= nil and C_ChatBubbles.GetAllChatBubbles ~= nil and true or false
end

-- The game keeps its bubbles in an instance: nothing is touched there.
local function Forbidden()
	return Clean(U.Safe(IsInInstance)) and true or false
end

-- Dressing -------------------------------------------------------------------------------------------------------

-- The tooltips' font (its size: the chat's lines', below).
local function Font()
	local object = Skin.FontFor("GameTooltipText")
	return type(object) == "table" and object.GetFont and object or nil
end

-- A bubble belongs to the world, not to the interface: the interface's scale does not reach it, so its words and
-- edges would look bigger than the same ones in the chat or a tooltip. This brings them to the interface's size.
local function Ratio(holder)
	local ui = Clean(U.Safe(UIParent.GetEffectiveScale, UIParent))
	local own = Clean(U.Safe(holder.GetEffectiveScale, holder))
	if type(ui) == "number" and type(own) == "number" and ui > 0 and own > 0 then return ui / own end
	return 1
end

-- The game's art of the bubble (its nine pieces), told apart from its words and its tail.
local function Pieces(holder)
	local list = {}
	for _, region in ipairs({ holder:GetRegions() }) do
		if region ~= holder.String and region ~= holder.Tail and region.GetObjectType and region:GetObjectType() == "Texture"
			and not region.wandererBubble then
			list[#list + 1] = region
		end
	end
	if holder.NineSlice and holder.NineSlice.SetAlpha then list[#list + 1] = holder.NineSlice end
	return list
end

local function Make(holder)
	local state = {}
	-- The ground, a tooltip of the kit under the bubble's words (a frame of the bubble itself, one level below it).
	local parent = holder:GetParent() or holder
	local ok, plate = pcall(CreateFrame, "Frame", nil, parent, "TooltipBackdropTemplate")
	if not (ok and plate) then plate = CreateFrame("Frame", nil, parent) end
	plate.wandererBubble = true
	plate:SetFrameStrata(holder:GetFrameStrata())
	plate:SetFrameLevel(math.max(0, holder:GetFrameLevel() - 1))
	-- (the bubble's own points are never touched: the game lays its bubbles out again each frame)
	plate:SetPoint("TOPLEFT", holder, "TOPLEFT", INSET, -INSET)
	plate:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -INSET, INSET)
	state.skin = Skin.Attach(plate)
	if state.skin then state.skin.minOpacity = Skin.TOOLTIP_MIN_OPACITY end
	state.plate = plate
	-- (what the game had: to give back)
	local string = holder.String
	state.fontObject = string.GetFontObject and string:GetFontObject() or nil
	state.font, state.size, state.flags = string:GetFont()
	state.r, state.g, state.b, state.a = string:GetTextColor()
	if holder.Tail then state.tailAlpha = holder.Tail:GetAlpha() end
	state.pieces = {}
	for _, region in ipairs(Pieces(holder)) do
		state.pieces[#state.pieces + 1] = { region, region:GetAlpha() }
	end
	return state
end

-- The words, looked at again when the bubble holds other words (the game may have set its art and colors for them).
local function Fill(holder, state)
	local string = holder.String
	local raw = string:GetText()
	local text = Clean(raw)
	-- (the same words said again, yelled this time: its color again)
	local line = LineOf(raw)
	if state.text == text and state.filled and (not line or line == state.line) then return end
	if state.text ~= text then state.line = nil elseif not state.filled then state.line = state.again end
	state.again = nil
	if line then line.taken, state.line = true, line end
	state.text, state.filled = text, true
	for _, each in ipairs(state.pieces) do each[1]:SetAlpha(0) end
	if holder.Tail then holder.Tail:SetAlpha(0) end
	local font = Font()
	local path, size, flags
	if font then path, size, flags = font:GetFont() end
	-- (the words at the size of the chat's own lines, as they read in the chat window)
	local chat = _G.ChatFrame1
	local chatSize = chat and chat.GetFont and select(2, U.Safe(chat.GetFont, chat))
	if type(Clean(chatSize)) == "number" then size = Clean(chatSize) end
	if path and size then
		string:SetFont(path, math.max(6, size * Ratio(holder)), flags or "")
	elseif font and string.SetFontObject then
		string:SetFontObject(font)
	end
	local r, g, b = ColorOf(state.line and state.line.kind)
	string:SetTextColor(r, g, b, 1)
end

local function Dress(holder)
	local state = dressed[holder]
	if not state then
		state = Make(holder)
		dressed[holder] = state
	end
	state.on = true
	state.plate:SetScale(Ratio(holder))
	state.plate:Show()
	-- (the tooltips' look as it is now: their style may have changed since)
	if state.skin and state.skin.ApplyStyle then pcall(state.skin.ApplyStyle, state.skin) end
	Fill(holder, state)
end

local function Undress(holder, state)
	state.plate:Hide()
	for _, each in ipairs(state.pieces) do each[1]:SetAlpha(each[2] or 1) end
	if holder.Tail then holder.Tail:SetAlpha(state.tailAlpha or 1) end
	local string = holder.String
	if state.fontObject and string.SetFontObject then
		string:SetFontObject(state.fontObject)
	elseif state.font then
		string:SetFont(state.font, state.size or 12, state.flags or "")
	end
	string:SetTextColor(state.r or 1, state.g or 1, state.b or 1, state.a or 1)
	state.on, state.filled, state.text, state.line = false, false, nil, nil
end

-- A look at the bubbles standing now ---------------------------------------------------------------------------------

function ns.ScanBubbles()
	if not Wanted() or Forbidden() then return 0 end
	local ok, bubbles = pcall(C_ChatBubbles.GetAllChatBubbles)
	if not ok or type(bubbles) ~= "table" then return 0 end
	local count = 0
	for _, frame in pairs(bubbles) do
		-- (the one child holds the bubble; another addon's own dressing is left to it)
		local holder = not rawget(frame, "IsSkinnedElvUI") and frame.GetChildren and (frame:GetChildren())
		if type(holder) == "table" and holder.String and holder.GetRegions and not holder:IsForbidden() then
			Dress(holder)
			count = count + 1
		end
	end
	return count
end

-- Every bubble given back to the game.
-- (the game recycles its bubbles: one we dressed may be shown again in an instance, so our own ground goes first,
-- whatever the rest does)
local function UndressAll()
	for holder, state in pairs(dressed) do
		pcall(state.plate.Hide, state.plate)
		pcall(Undress, holder, state)
	end
end

function ns.RefreshBubbles()
	if Wanted() and not Forbidden() then
		-- (the size of words or the tooltips' look may have changed: each bubble looked at again)
		-- (its kind stays known: the line it holds may have left the list since)
		for _, state in pairs(dressed) do state.filled, state.again = false, state.line end
		ns.ScanBubbles()
	else
		UndressAll()
	end
end

-- (tests) how many bubbles hold the tooltip's look now
function ns.BubblesDressed()
	local count = 0
	for _, state in pairs(dressed) do
		if state.filled then count = count + 1 end
	end
	return count
end

function ns.InitBubbles()
	if not Skin then return end
	local events = CreateFrame("Frame")
	for event in pairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:SetScript("OnEvent", function(_, event, text)
		if event == "PLAYER_ENTERING_WORLD" then
			-- (a new place; in an instance, the game's own bubbles)
			if not Wanted() or Forbidden() then UndressAll() end
			return
		end
		if not Wanted() then return end
		Hear(event, text)
		if scheduled then return end
		-- (the bubble is made after the line: the next frame, then once more when the game has laid it out)
		scheduled = true
		C_Timer.After(0, ns.ScanBubbles)
		C_Timer.After(0.3, function()
			scheduled = false
			ns.ScanBubbles()
		end)
	end)
	ns.RefreshBubbles()
end
