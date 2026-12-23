local _, ns = ...
local L = ns.L

-- The Lua errors (2026-12-24): every error of every addon, and of the game's own interface, kept to be read, copied
-- and sent, without a window over your game. The game writes them down itself (ScriptErrorsFrame.errorData: the message,
-- where it came from, the values at that moment), even those from before Wanderer is loaded: they are read there every
-- other second. Its error handler is never replaced: nothing of ours runs inside another addon's error, nothing is
-- tainted. With BugGrabber loaded, which takes the handler for itself, its own list is read instead.
-- What the game refuses to an addon (ADDON_ACTION_BLOCKED, ADDON_ACTION_FORBIDDEN) is heard here, with its stack.
-- Kept in WandererDB.errors, for the whole account: the last KEEP different ones, each once, with its count.
-- Options: errors.on (they are kept), errors.notice (a small notice for a new one, out of a fight, and the game's own error
-- window kept away meanwhile). The window: /wanderer errors, the settings (Practical), Wanderer's card.

local U = ns.Util
local Skin = ns.Skin
local Safe, Clean = U.Safe, U.Clean

local KEEP = 60
local EVERY = 2 -- seconds between two looks at the game's list
local MOST_STACK, MOST_LOCALS = 6000, 6000 -- letters kept of each
local MOST_TOGETHER = 60000 -- letters of all of them in one text (more slows the box down): what is left out is said
local LIST_SHARE = 0.42

local Errors = {}
ns.Errors = Errors

local session -- this one's number
local heard = {} -- refusals heard before the saved data is there
local fresh = {} -- new ones not told yet
local told = {} -- key -> true: told this session

local function Settings() return ns.db and ns.db.errors or {} end

local function Store()
	local root = ns.root or {}
	local store = U.Sub(root, "errors")
	store.list = type(store.list) == "table" and store.list or {}
	return store
end

-- Whose error -------------------------------------------------------------------------------------------------------------

-- The files every addon of the family goes through: the one that called them is the one to name.
local SHARED = { ["Wanderer/Util.lua"] = true, ["Wanderer/Kit.lua"] = true, ["Wanderer/Skin.lua"] = true, ["Wanderer/Window.lua"] = true }
-- (a long path is cut at its start by the game: "...face/AddOns/Name/", "...dOns/Name/")
local PATH = "[Oo]ns[/\\]([^/\\%]:]+)[/\\]([^:%]\n]*)"

function Errors.Owner(message, stack)
	local named = message:match("tainted by '([^']+)'") or message:match("Lua Taint: ([^%s]+)") or message:match("^%[ADDON_ACTION_%u+%] ([^%s:]+)")
	if named then return named end
	local shared, game
	for _, text in ipairs({ message, stack or "" }) do
		for addon, file in text:gmatch(PATH) do
			if addon:find("^Blizzard_") then game = game or addon
			elseif SHARED[addon .. "/" .. file:gsub("\\", "/")] then shared = shared or addon
			else return addon end
		end
	end
	return shared or game or "?"
end

-- Kept ----------------------------------------------------------------------------------------------------------------------

local function Cut(text, most)
	text = Clean(text)
	if type(text) ~= "string" or text == "" or text == "<none>" then return nil end
	text = U.PlainText(text)
	if #text <= most then return text end
	-- (never in the middle of a letter)
	return text:sub(1, most):gsub("[\192-\255][\128-\191]*$", "") .. "\n[...]"
end

-- One error written down: once by its message, counted again after. count: how many times more.
function Errors.Keep(message, stack, locals, kind, count, owner)
	message = Cut(message, 2000) or "(the message is kept secret by the game)"
	local store = Store()
	local entry
	for index, known in ipairs(store.list) do
		if known.m == message then entry = table.remove(store.list, index) break end
	end
	if not entry then entry = { m = message, first = time(), n = 0, all = 0 } end
	if entry.session ~= session then
		entry.session, entry.n = session, 0
		entry.s, entry.l = Cut(stack, MOST_STACK) or entry.s, Cut(locals, MOST_LOCALS) or entry.l
		entry.addon = owner or Errors.Owner(message, entry.s)
		entry.v, entry.kind = U.AddonMeta(entry.addon, "Version"), kind
		if not told[message] then
			told[message] = true
			fresh[#fresh + 1] = entry
		end
	end
	count = math.max(1, count or 1)
	entry.n, entry.all, entry.t = entry.n + count, (entry.all or 0) + count, time()
	table.insert(store.list, 1, entry)
	while #store.list > KEEP do table.remove(store.list) end
	return entry
end

-- Read from the game's list, or BugGrabber's ------------------------------------------------------------------------------------

local seen = {} -- the game's entry, or BugGrabber's -> the times counted so far

local function Take(source, message, stack, locals, kind, times)
	times = tonumber(Clean(times)) or 1
	local before = seen[source] or 0
	if times <= before then return false end
	seen[source] = times
	Errors.Keep(message, stack, locals, kind, times - before)
	return true
end

function Errors.Read()
	if not (session and Settings().on) then return end
	local changed = false
	for _, refusal in ipairs(heard) do
		Errors.Keep(refusal.message, refusal.stack, nil, "blocked", 1, refusal.addon)
		changed = true
	end
	wipe(heard)
	local grabber = rawget(_G, "BugGrabber")
	if type(grabber) == "table" and type(grabber.GetDB) == "function" then
		local now = Safe(grabber.GetSessionId, grabber)
		for _, error in ipairs(Safe(grabber.GetDB, grabber) or {}) do
			-- (a refusal is heard here already)
			if type(error) == "table" and error.session == now and not tostring(Clean(error.message)):find("^%[ADDON_ACTION_") then
				changed = Take(error, error.message, error.stack, error.locals, "error", error.counter) or changed
			end
		end
	else
		local frame = rawget(_G, "ScriptErrorsFrame")
		for _, error in ipairs(type(frame) == "table" and type(frame.errorData) == "table" and frame.errorData or {}) do
			changed = Take(error, error.message, error.stack, error.locals, Clean(error.messageType) == 1 and "warning" or "error", error.count) or changed
		end
	end
	if changed then Errors.Refresh() end
	Errors.Tell()
end

-- Something the game refused an addon: what, and from where (asked as it happens, the stack is still there).
local function Refused(event, addon, call)
	if not Settings().on and ns.db then return end
	addon, call = Clean(addon) or "?", Clean(call) or "?"
	if #heard >= 20 then return end
	heard[#heard + 1] = { message = ("[%s] %s: %s"):format(event, addon, call), addon = addon, stack = Safe(rawget(_G, "debugstack"), 3) }
end

-- How many different ones this session (all, or Wanderer's own).
function Errors.Count(ours)
	local count = 0
	for _, entry in ipairs(Store().list) do
		if entry.session == session and (not ours or entry.addon:find("^Wanderer")) then count = count + 1 end
	end
	return count
end

-- Told -----------------------------------------------------------------------------------------------------------------------

function Errors.Tell()
	if not fresh[1] or InCombatLockdown() then return end
	if not Settings().notice then return wipe(fresh) end
	local entry, count = fresh[#fresh], #fresh
	wipe(fresh)
	local text = count > 1 and L.ERRORS_NEW_MANY:format(count) or (entry.addon .. U.SEPARATOR .. (Errors.Short(entry)))
	ns.Toast(L.ERRORS_NEW, text, { kind = "errors", kindName = L.ERRORS_TITLE, latest = true, tone = "warn", wait = 60,
		onClick = function() Errors.Open(entry) end, hint = L.ERRORS_NOTICE_HINT })
end

-- The words -------------------------------------------------------------------------------------------------------------------

-- The message without its path: "Buy.lua:12: attempt to...".
function Errors.Short(entry)
	return (entry.m:gsub("^LUA_WARNING: ", ""):match("([^/\\]+%.lua:%d+: .-)\n") or entry.m:match("([^/\\]+%.lua:%d+: .+)$")
		or entry.m:match("^%[ADDON_ACTION_%u+%] [^%s:]+: (.+)$") or entry.m:match("^[^\n]+")) or entry.m
end

-- The text to send: always in English, it is read by an addon's author.
function Errors.Report(entry)
	local version, build = Safe(_G.GetBuildInfo)
	local lines = { ("Addon: %s %s"):format(entry.addon, entry.v or ""), ("Game: %s.%s, %s. Wanderer %s"):format(tostring(version), tostring(build),
		tostring(Safe(GetLocale)), U.AddonMeta("Wanderer", "Version") or "?"),
		("Last: %s. This session: %d. In all: %d"):format(date("%Y-%m-%d %H:%M:%S", entry.t), entry.session == session and entry.n or 0, entry.all),
		"", "Message: " .. entry.m }
	if entry.s then lines[#lines + 1] = "\nStack:\n" .. entry.s end
	if entry.l then lines[#lines + 1] = "\nLocals:\n" .. entry.l end
	return table.concat(lines, "\n")
end

-- Several in one text, the newest first; those left out for want of room are counted.
function Errors.Together(list)
	local parts, size, left = {}, 0, 0
	for _, entry in ipairs(list) do
		local text = Errors.Report(entry)
		if parts[1] and size + #text > MOST_TOGETHER then left = left + 1
		else parts[#parts + 1], size = text, size + #text end
	end
	if left > 0 then parts[#parts + 1] = ("(%d more not in this text)"):format(left) end
	return table.concat(parts, "\n\n----------------------------------------\n\n")
end

-- The window -------------------------------------------------------------------------------------------------------------------

local window, choices, list, scroll, box, hint, together, clear
local filter, chosen, all = "session", nil, false
local shown = {}

local function Listed()
	wipe(shown)
	for _, entry in ipairs(Store().list) do
		if filter == "all" or (filter == "session" and entry.session == session) or (filter == "ours" and entry.addon:find("^Wanderer")) then
			shown[#shown + 1] = entry
		end
	end
	return shown
end

local function DrawList()
	local offset = list:Clamp(#shown)
	for index, row in ipairs(list.rows) do
		local entry = shown[offset + index]
		if entry then
			row:Fill({ name = entry.addon, color = { Skin.RGB(entry.kind == "blocked" and "gold" or "text") }, entry = entry, tip = entry.m }, not all and entry == chosen,
				{ what = Errors.Short(entry), n = tostring(entry.session == session and entry.n or entry.all), when = U.ShortDate(entry.t) .. " " .. U.Hour(entry.t) })
		else
			row:Fill(nil)
		end
	end
	list.empty:SetText(Settings().on and L.ERRORS_NONE or L.ERRORS_OFF)
	list.empty:SetShown(shown[1] == nil)
end

-- The chosen one's text, selected at once: Ctrl+C is all there is to do.
local function DrawText()
	local text = all and Errors.Together(shown) or chosen and Errors.Report(chosen) or ""
	hint:SetShown(text ~= "")
	hint:SetText(U.UsingPad() and L.ERRORS_COPY_PAD or L.ERRORS_COPY)
	together:SetEnabled(#shown > 1)
	clear:SetEnabled(shown[1] ~= nil)
	-- (the same text: what you were selecting in it stays)
	if box.words == text then return end
	box.words = text
	box:SetText(text)
	scroll:ScrollTo(0)
	if text ~= "" and not U.UsingPad() then box:SetFocus() end
	box:HighlightText()
end

function Errors.Draw()
	if not window then return end
	Listed()
	local there = false
	for _, entry in ipairs(shown) do there = there or entry == chosen end
	if not there then chosen = shown[1] end
	DrawList()
	DrawText()
end
function Errors.Refresh()
	-- (reading one: new ones join the list, the text read stays)
	if window and window:IsShown() then Errors.Draw() end
end

local function Build(self)
	window = self
	choices = Skin.Choices(self, { { "session", L.ERRORS_SESSION }, { "all", L.ERRORS_ALL }, { "ours", "Wanderer" } }, function(key)
		filter, all = key, false
		choices:Select(key)
		Errors.Draw()
	end, 24)
	choices:Select(filter)
	list = Skin.Table(self, { width = 360, rows = 12, most = 40, icon = false, nameTitle = L.ERRORS_COL_ADDON, nameLeast = 110, nameMost = 150,
		columns = { { key = "what", title = L.ERRORS_COL_WHAT, width = 90, justify = "LEFT", grow = 1, drop = 1 }, { key = "n", title = L.ERRORS_COL_TIMES, width = 40 },
			{ key = "when", title = L.ERRORS_COL_WHEN, width = 96, drop = 2 } },
		onDraw = DrawList,
		onClick = function(entry)
			chosen, all = entry.entry, false
			Errors.Draw()
		end })
	hint = Skin.Text(self, "GameTooltipTextSmall", "muted")
	hint:SetJustifyH("LEFT")
	scroll, box = ns.CopyArea(self, "WandererErrors")
	-- (a text to read and copy: a key typed in it by mistake changes nothing)
	box:SetScript("OnTextChanged", function(edit, typed)
		if typed and edit.words then
			edit:SetText(edit.words)
			edit:HighlightText()
		end
	end)
	together = Skin.SmallButton(self, L.ERRORS_TOGETHER, function() all = true Errors.Draw() end, L.ERRORS_TOGETHER_DESC)
	clear = Skin.SmallButton(self, L.ERRORS_CLEAR, function()
		Skin.Ask(L.ERRORS_CLEAR_ASK, function()
			wipe(Store().list)
			chosen, all = nil, false
			Errors.Draw()
		end)
	end)
end

local function Layout(self, width, height)
	local m, top = self.margin, self.bodyTop
	local listWidth = math.floor((width - 2 * m) * LIST_SHARE)
	choices:ClearAllPoints()
	choices:SetPoint("TOPLEFT", self, "TOPLEFT", m, -top)
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", self, "TOPLEFT", m, -(top + 34))
	list:Resize(listWidth, height - top - 34 - m - 32)
	together:ClearAllPoints()
	together:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", m, m)
	clear:ClearAllPoints()
	clear:SetPoint("LEFT", together, "RIGHT", 10, 0)
	local x = m + listWidth + 16
	hint:ClearAllPoints()
	hint:SetPoint("TOPLEFT", self, "TOPLEFT", x, -(top + 6))
	hint:SetPoint("RIGHT", self, "RIGHT", -m, 0)
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", self, "TOPLEFT", x, -(top + 34))
	scroll:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -m - Skin.SCROLL_WIDTH - 4, m)
	box:SetWidth(math.max(80, width - x - m - Skin.SCROLL_WIDTH - 4))
	scroll:ScrollTo(scroll.offset)
end

local function Create()
	return Skin.Window({ name = "WandererErrors", title = L.ERRORS_TITLE, settings = { "practical#ERRORS_ON", "ERRORS_ON", "ERRORS_NOTICE" }, save = "errorsPos", key = "errors",
		point = { "CENTER", UIParent, "CENTER", 0, 20 }, width = 940, height = 560, minWidth = 720, minHeight = 380, maxWidth = 1600, maxHeight = 1100,
		Build = Build, Layout = Layout, Refresh = function() Errors.Draw() end })
end

function Errors.Open(entry)
	Errors.Read()
	if not window then Create() end
	if entry then
		chosen, all = entry, false
		if entry.session ~= session then filter = "all" else filter = "session" end
		choices:Select(filter)
	end
	box.words = nil
	window:Open()
end
function Errors.Toggle() if window and window:IsShown() then window:Close() else Errors.Open() end end
function Errors.Window() return window, list, box end -- (tests)

-- Started ----------------------------------------------------------------------------------------------------------------------

-- The game's window asking whether to turn an addon off, at each thing it refuses: put away while the notices tell it (it
-- comes back at the next /reload without them).
local quiet = false
function Errors.Apply()
	if quiet or not (Settings().on and Settings().notice) then return end
	quiet = true
	local events = rawget(_G, "GameEvent")
	if type(events) == "table" and events.UnregisterInternalEvent then
		pcall(events.UnregisterInternalEvent, "ADDON_ACTION_FORBIDDEN")
	else
		pcall(UIParent.UnregisterEvent, UIParent, "ADDON_ACTION_FORBIDDEN")
	end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do pcall(events.RegisterEvent, events, event) end
events:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_REGEN_ENABLED" then return Errors.Tell() end
	Refused(event, ...)
end)

function ns.InitErrors()
	local store = Store()
	store.session = (tonumber(store.session) or 0) + 1
	session = store.session
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	-- (you had the game show its errors: the notices take over, once for each character; unticked, they stay so)
	local mine = ns.Mine()
	if not mine.errorsAsked then
		mine.errorsAsked = true
		if Clean(ns.HeldOriginal("scriptErrors")) == "1" then ns.ChangeEverywhere(function() ns.db.errors.notice = true end) end
	end
	Errors.Apply()
	C_Timer.NewTicker(EVERY, Errors.Read)
end
