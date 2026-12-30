local _, ns = ...

-- The quest tracker in Wanderer's hand (option, offered at the welcome): the same tracker of the game, in its place, with its clicks,
-- its quest items and its icons (to follow, to hand in), only dressed differently, on nothing (no band, no
-- ground: the world shows through). Its headers in small golden capitals over a fine golden rule fading out;
-- the quests in Wanderer's soft beige, their level in the quest log's color; the objectives paler, their
-- count brighter at the end, the dash before them a quiet golden mark, a done one faded; every word with a
-- soft shadow to stay readable on any ground; the fold buttons quiet until the mouse comes. Sizes stay the
-- game's (its layout counts on them). The game builds its tracker again at each change: dressed again each
-- time (its drawings and the quests' events heard, nothing on a timer). Switched off, the game draws it as before.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

-- The tracker's modules, by name (Clean.lua too).
local MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker", "ScenarioObjectiveTracker",
	"AchievementObjectiveTracker", "BonusObjectiveTracker", "WorldQuestObjectiveTracker",
	"ProfessionsRecipeTracker", "MonthlyActivitiesObjectiveTracker", "AdventureObjectiveTracker" }
ns.TRACKER_MODULES = MODULES
-- (a piece of the screen: Wanderer's own colors whatever the windows' look)
local SCREEN = ns.Skin.SCREEN_COLORS
local TITLE, OBJECTIVE, DONE = SCREEN.title, SCREEN.objective, SCREEN.done
local FOLD_REST = 0.45 -- the fold buttons, at rest

local rules = {} -- header -> its golden rule
local headerText = {} -- header text -> the game's words (given back)
local dressed = setmetatable({}, { __mode = "k" }) -- texts given a shadow (given back)
local folds = setmetatable({}, { __mode = "k" }) -- fold buttons made quiet
local dashes = setmetatable({}, { __mode = "k" }) -- objectives' dashes -> the game's color (given back)
local grounds = setmetatable({}, { __mode = "k" }) -- headers' bands made invisible (given back)
local ready = false

local function On()
	return ns.db and ns.db.enabled and ns.db.world.styledTracker and ObjectiveTrackerFrame and true or false
end

local Part = U.Part

-- Its color, and a soft shadow under it (readable on a bright ground, with nothing behind).
local function Ink(text, c)
	if not (text and text.SetTextColor) then return end
	text:SetTextColor(c[1], c[2], c[3])
	if text.SetShadowColor then
		text:SetShadowColor(0, 0, 0, 0.95)
		text:SetShadowOffset(1, -1)
		dressed[text] = true
	end
end

-- A fold button (the "-" and "+"): quiet at rest, clear under the mouse.
local function Fold(button)
	if not (button and button.SetAlpha) then return end
	if not folds[button] and button.HookScript then
		folds[button] = true
		button:HookScript("OnEnter", function(self) if On() then self:SetAlpha(1) end end)
		button:HookScript("OnLeave", function(self) if On() then self:SetAlpha(FOLD_REST) end end)
	end
	if not (button.IsMouseOver and button:IsMouseOver()) then button:SetAlpha(FOLD_REST) end
end

-- A header: its words in capitals and gold, the game's band gone, a fine golden rule under the words.
local function Header(header, main)
	local text = Part(header, "Text")
	if not text then return end
	local words = Clean(Safe(text.GetText, text))
	if words and words ~= "" then
		local upper = U.Upper(words)
		if words ~= upper then
			headerText[text] = words
			text:SetText(upper)
		end
	end
	Ink(text, main and SCREEN.label or SCREEN.gold)
	local ground = Part(header, "Background")
	if ground and ground.SetAlpha then
		ground:SetAlpha(0)
		grounds[ground] = true
	end
	Fold(Part(header, "MinimizeButton"))
	if main then return end
	local rule = rules[header]
	if not rule then
		rule = header:CreateTexture(nil, "ARTWORK")
		rule:SetHeight(1)
		rule:SetWidth(170)
		ns.Skin.FadingRule(rule, 0.55, nil, SCREEN.gold)
		rules[header] = rule
	end
	rule:ClearAllPoints()
	rule:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -3)
	rule:Show()
end


-- A quest's title: Wanderer's beige, its level ("[24]") in the quest log's color.
local function Title(text)
	local words = Clean(Safe(text.GetText, text))
	Ink(text, TITLE)
	if not words then return end
	local level, rest = words:match("^%[(%d+)%](.*)$")
	if level then
		local r, g, b = ns.World.LevelColor(tonumber(level), true)
		text:SetText(U.Colorize("[" .. level .. "]", r, g, b) .. rest)
	end
end

-- An objective: paler words, its count ("3/8") brighter at the end; done ("8/8"), faded whole.
local function Objective(text, dash)
	local words = Clean(Safe(text.GetText, text)) or ""
	-- (without the colour laid at the last look: its code ends with a figure, "|cffede6d4" before "0/8" reads 40/8)
	local have, need = words:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("(%d+)%s*/%s*(%d+)")
	local done = have and tonumber(have) >= tonumber(need)
	Ink(text, done and DONE or OBJECTIVE)
	if have and not done and not words:find("|c", 1, true) then
		text:SetText((words:gsub("(%d+%s*/%s*%d+)", function(count) return ns.Skin.ScreenColorize(count, "title") end, 1)))
	end
	-- (the dash before it: a quiet golden mark)
	if dash and dash.SetTextColor then
		if not dashes[dash] then dashes[dash] = { dash:GetTextColor() } end
		dash:SetTextColor(SCREEN.gold[1], SCREEN.gold[2], SCREEN.gold[3], done and 0.3 or 0.6)
	end
end

-- Every block of a module, however deep: a title (HeaderText), objective lines (a Text beside a Dash).
local function Dress(frame, depth)
	if depth > 6 or not (frame and frame.GetChildren) then return end
	local title = Part(frame, "HeaderText")
	if title and title.GetText then Title(title) end
	local text = Part(frame, "Text")
	local dash = Part(frame, "Dash")
	if text and text.GetText and (dash or Part(frame, "Icon") or frame.objectiveKey) then Objective(text, dash) end
	for _, child in ipairs({ frame:GetChildren() }) do Dress(child, depth + 1) end
end

local function DressAll()
	if not On() then return end
	Header(Part(ObjectiveTrackerFrame, "Header") or {}, true)
	for _, name in ipairs(MODULES) do
		local module = _G[name]
		if type(module) == "table" and module.IsShown and module:IsShown() then
			Header(Part(module, "Header") or {}, false)
			Dress(Part(module, "ContentsFrame") or module, 0)
		end
	end
end

function ns.RefreshTrackerLook()
	if not ready then return end
	if On() then
		DressAll()
		return
	end
	for _, rule in pairs(rules) do rule:Hide() end
	for text, words in pairs(headerText) do text:SetText(words) end
	wipe(headerText)
	-- (each text its font's own shadow again; the fold buttons as the game has them)
	for text in pairs(dressed) do
		local font = text.GetFontObject and text:GetFontObject()
		if font then text:SetFontObject(font) end
	end
	for button in pairs(folds) do button:SetAlpha(1) end
	for dash, color in pairs(dashes) do dash:SetTextColor(unpack(color)) end
	wipe(dashes)
	for ground in pairs(grounds) do ground:SetAlpha(1) end
	wipe(grounds)
	-- (the game draws its tracker again by itself at its next change: never asked from here, where the client
	-- would run it tainted and refuse its auras; the discreet tracker hides its bands again)
	ns.RefreshClean()
end

function ns.InitTrackerLook()
	local tracker = ObjectiveTrackerFrame
	if not tracker then return end
	-- Dressed again after the game's drawings: once, at the end of the frame, however many of its parts redrew.
	local dress = U.Debounce(0, DressAll)
	local function Again() if On() then dress() end end
	if tracker.Update then hooksecurefunc(tracker, "Update", Again) end
	for _, name in ipairs(MODULES) do
		local module = _G[name]
		if type(module) == "table" and type(module.Update) == "function" then hooksecurefunc(module, "Update", Again) end
	end
	-- (and when quests change or the world loads: heard, never looked at on a timer)
	local soon = U.Debounce(0.1, function() if On() then DressAll() end end)
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", soon)
	ready = true
	ns.RefreshTrackerLook()
end
