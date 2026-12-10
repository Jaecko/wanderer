local _, ns = ...
local L = ns.L
local Skin = ns.Skin

-- Spoken's voice for a quest, from a small speaker: Skin.SpokenButton(parent, getQuestID, size), the same one in the
-- scenes, the quest sheet and the atlas. It shows only when Spoken is loaded, has a voice for quests and has this
-- quest's (Spoken:HasStory); a click reads the quest, or stops it while it is read. One quest speaks at a time: reading
-- another stops the first. Closing a window leaves the voice alone (Spoken has its own player to stop it); the button
-- of any window shows it again as it was. Only Spoken's public calls are used, each one caught: a Spoken missing, old
-- or broken leaves no button and breaks nothing.

local KIND = "quest"
local buttons = setmetatable({}, { __mode = "k" })
local state = { handles = {} } -- state.spoken: the Spoken our callbacks are on; state.current: the quest told last
local EVENTS = { "AUDIO_CHANGED", "CLIP_STARTED", "CLIP_STOPPED", "VOICE_PACKS_LOADED" }

local function Spoken()
	local spoken = rawget(_G, "Spoken")
	return type(spoken) == "table" and spoken or nil
end

-- One of Spoken's calls, whatever it does: its answer, or nil.
local function Call(spoken, name, ...)
	if type(spoken[name]) ~= "function" then return nil end
	local ok, answer = pcall(spoken[name], spoken, ...)
	if ok then return answer end
end

local function Told(spoken, id)
	return type(id) == "number" and type(spoken.PlayStory) == "function" and Call(spoken, "Supports", "story:" .. KIND) == true
		and Call(spoken, "HasStory", KIND, id) == true
end

local function QuestOf(button)
	local ok, id = pcall(button.getQuestID)
	return ok and type(id) == "number" and id or nil
end

-- The button as it is now: shown when this quest has a voice, its look following the reading.
local function Paint(button)
	local spoken = Spoken()
	local id = spoken and QuestOf(button)
	local shown = id ~= nil and Told(spoken, id)
	button:SetShown(shown)
	button.questID = shown and id or nil
	if not shown then return false end
	local playing = Call(spoken, "IsPlayingStory", KIND, id) == true
	if playing then state.current = id end
	button.playing = playing
	button.role = playing and "gold" or nil
	Skin.SetGlyph(button.glyph, playing and "speakerstop" or "speaker")
	button:Tint(button.role or "label")
	return true
end

local function RefreshAll()
	for button in pairs(buttons) do Paint(button) end
end

-- Our callbacks on Spoken, once for each Spoken there is (and handed back if it goes).
local function Unhook()
	local old = state.spoken
	for _, handle in ipairs(state.handles) do
		if old then Call(old, "UnregisterCallback", handle) end
	end
	state.handles, state.spoken = {}, nil
end
local function Hook(spoken)
	if state.spoken == spoken then return end
	Unhook()
	state.spoken = spoken
	for _, event in ipairs(EVENTS) do
		local ok, handle = pcall(function() return spoken:RegisterCallback(event, RefreshAll) end)
		if ok and handle then state.handles[#state.handles + 1] = handle end
	end
end

-- Every button seen again (Spoken's queue changed, a quest taken or handed in).
function Skin.SpokenRefresh()
	local spoken = Spoken()
	if spoken then Hook(spoken) else Unhook() end
	RefreshAll()
end

local function Click(button)
	local spoken = Spoken()
	local id = spoken and QuestOf(button)
	if not (id and Told(spoken, id)) then return Paint(button) end
	if button.playing then
		Call(spoken, "StopStory", KIND, id)
	else
		-- (one voice at a time: the quest read before is stopped, as it would wait behind this one)
		if state.current and state.current ~= id then Call(spoken, "StopStory", KIND, state.current) end
		state.current = id
		Call(spoken, "PlayStory", KIND, id)
	end
	RefreshAll()
end

-- getQuestID gives the quest's number (nil: none now). The button hides itself when it can read nothing: call
-- button:Refresh() (true when shown) after each drawing of its window, and lay it out only if shown.
function Skin.SpokenButton(parent, getQuestID, size)
	local button = Skin.GlyphButton(parent, "speaker", size or 16, function(self)
		return self.playing and L.SPOKEN_STOP or L.SPOKEN_LISTEN
	end, Click)
	button.getQuestID = getQuestID
	function button:Refresh()
		local spoken = Spoken()
		if spoken then Hook(spoken) end
		return Paint(self)
	end
	buttons[button] = true
	button:Hide()
	return button
end

-- A quest taken or handed in may give the voice its story: the buttons look again.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("QUEST_ACCEPTED")
watcher:RegisterEvent("QUEST_TURNED_IN")
watcher:SetScript("OnEvent", function() if next(buttons) then Skin.SpokenRefresh() end end)
