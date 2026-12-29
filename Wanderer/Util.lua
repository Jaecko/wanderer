local _, ns = ...

-- Helpers shared by every module. Since Midnight, some game values can be
-- "secret": they may be displayed but never compared or combined, so every
-- read goes through Clean before being used.

local Util = {}
ns.Util = Util

local issecretvalue = issecretvalue

function Util.IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

-- The game's grammar codes, as its own frames render them: "|2 Name" is the
-- French "de Name" ("d'Name" before a vowel), as in "Familier |2 Vixi".
local function StartsWithVowel(word)
	if word:find("^[AEIOUYaeiouy]") then return true end
	-- An accented capital or small vowel (UTF-8 À to Ü, à to ü).
	local first, second = word:byte(1, 2)
	return first == 195 and second ~= nil and ((second >= 128 and second <= 156) or (second >= 160 and second <= 188))
		and second ~= 135 and second ~= 167 -- never Ç or ç
end

function Util.Grammar(text)
	if type(text) ~= "string" or Util.IsSecret(text) or not text:find("|2", 1, true) then return text end
	return (text:gsub("|2%s*(%S+)", function(word)
		return (StartsWithVowel(word) and "d'" or "de ") .. word
	end))
end

-- The value when it is usable (present, not empty and not secret), nil otherwise.
function Util.Clean(value)
	if Util.IsSecret(value) or value == nil or value == "" then return nil end
	return value
end

local function Results(ok, ...)
	if ok then return ... end
end

-- Calls fn without letting an error escape; returns all its results.
function Util.Safe(fn, ...)
	if not fn then return end
	return Results(pcall(fn, ...))
end

-- The instance ids of a unit's auras (the game tells them in the clear even in a fight, when the auras
-- themselves are hidden): a plain list, nil when absent or hidden. An empty list is a sure "none".
function Util.AuraIDs(unit, filter)
	local get = C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs
	local list = get and Util.Safe(get, unit, filter)
	if type(list) ~= "table" or Util.IsSecret(list) then return nil end
	return list
end

-- A value copied all the way down (a table's tables too, never shared with the original).
function Util.Copy(value)
	if type(value) ~= "table" then return value end
	local copy = {}
	for key, inner in pairs(value) do copy[key] = Util.Copy(inner) end
	return copy
end

-- The game's own window kept from some events while Wanderer shows them its way (the scenes, the reader), and
-- given them back: events (a list), owner(event) (the window that listens when nothing else is found),
-- isPart(frame) (a frame of that window: depending on the version of the game, a part listens instead).
-- taker:Take(true/false); taker:Relay(event, ...) shows one in the game's window after all (taker.relaying
-- meanwhile); taker.taken; taker.frames[event] (the frames that stopped listening).
function Util.EventTaker(events, owner, isPart)
	local taker = { taken = false, relaying = false, frames = {} }
	local function Listeners(event)
		local list = {}
		if GetFramesRegisteredForEvent then
			for _, frame in ipairs({ GetFramesRegisteredForEvent(event) }) do
				if type(frame) == "table" and isPart(frame) then list[#list + 1] = frame end
			end
		end
		local window = owner(event)
		if window and not list[1] and (not window.IsEventRegistered or window:IsEventRegistered(event)) then list[1] = window end
		return list
	end
	function taker:Take(take)
		take = take and true or false
		if take == self.taken then return end
		for _, event in ipairs(events) do
			if take then
				self.frames[event] = Listeners(event)
				for _, frame in ipairs(self.frames[event]) do frame:UnregisterEvent(event) end
			else
				for _, frame in ipairs(self.frames[event] or {}) do frame:RegisterEvent(event) end
				self.frames[event] = nil
			end
		end
		self.taken = take
	end
	function taker:Relay(event, ...)
		local frames = self.frames[event]
		if not (frames and frames[1]) then frames = { owner(event) } end
		self.relaying = true
		for _, frame in ipairs(frames) do
			local handler = frame and frame.GetScript and frame:GetScript("OnEvent")
			if handler then pcall(handler, frame, event, ...) end
		end
		self.relaying = false
	end
	return taker
end

-- An error caught so the rest goes on, still shown as the game shows any
-- (outside the game, where no handler exists, raised again).
function Util.Report(err)
	local handler = geterrorhandler and geterrorhandler()
	if handler then return handler(err) end
	error(err, 0)
end

-- fn(...) run so an error in it lets the rest go on: true and its results, or false. The game's handler is
-- called right at the error, so what BugSack or the error frame shows keeps where it came from (its stack);
-- outside the game, where no handler exists, the error goes on up.
function Util.Try(fn, ...)
	local handler = geterrorhandler and geterrorhandler()
	if not handler then return true, fn(...) end
	return xpcall(fn, handler, ...)
end

-- Width or height of a font string, with a fallback when it is unknown or
-- protected (the size of a secret text can itself be secret).
function Util.Measure(fontString, method, fallback)
	-- The whole line, even when the game has already laid it out narrower.
	if method == "GetStringWidth" and fontString.GetUnboundedStringWidth then method = "GetUnboundedStringWidth" end
	local value = Util.Clean(Util.Safe(fontString[method], fontString))
	if not value or value <= 0 then return fallback end
	return value
end

-- The unit a nameplate shows: some games leave the plate's own token empty
-- and keep it only on the frame drawn inside.
function Util.PlateUnit(plate)
	return plate and (plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)) or nil
end

-- The nameplate standing over a unit, or nil; the second value says why
-- ("ok", "none", "forbidden", "hidden", "no-api") for /wanderer debug. Some
-- games give the plate only through its own unit name: then every plate is
-- looked at. Several modules ask on every frame: each unit's answer is kept for
-- the frame (GetTime does not change within one), forgotten when a plate comes or goes, or a unit changes.
local plateTime, plateFound, plateWhy = nil, {}, {}
local LookForPlate
function Util.NameplateFor(unit)
	local now = GetTime()
	if now ~= plateTime then
		plateTime = now
		wipe(plateFound)
		wipe(plateWhy)
	end
	if type(unit) ~= "string" then return LookForPlate(unit) end
	if plateWhy[unit] == nil then plateFound[unit], plateWhy[unit] = LookForPlate(unit) end
	return plateFound[unit] or nil, plateWhy[unit]
end
local platesChanged = CreateFrame("Frame")
for _, event in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED",
	"PLAYER_SOFT_INTERACT_CHANGED", "PLAYER_FOCUS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
	pcall(platesChanged.RegisterEvent, platesChanged, event)
end
-- The nameplates shown: token -> true (one list for the trackers and the bars that draw on them).
Util.ShownPlates = {}
platesChanged:SetScript("OnEvent", function(_, event, unit)
	plateTime = nil
	if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
		unit = Util.Clean(unit)
		if unit then Util.ShownPlates[unit] = event == "NAME_PLATE_UNIT_ADDED" or nil end
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- (after a reload or a loading screen: the plates already shown, announced again or not)
		wipe(Util.ShownPlates)
		for _, plate in ipairs(C_NamePlate and Util.Safe(C_NamePlate.GetNamePlates) or {}) do
			if not (plate.IsForbidden and plate:IsForbidden()) then
				local token = Util.Clean(Util.PlateUnit(plate))
				if token then Util.ShownPlates[token] = true end
			end
		end
	end
end)

function LookForPlate(unit)
	local plates = C_NamePlate
	if not plates then return nil, "no-api" end
	local plate = plates.GetNamePlateForUnit and Util.Safe(plates.GetNamePlateForUnit, unit)
	if type(plate) ~= "table" then
		plate = nil
		for _, candidate in ipairs(Util.Safe(plates.GetNamePlates) or {}) do
			if not (candidate.IsForbidden and candidate:IsForbidden()) then
				local token = Util.PlateUnit(candidate)
				if token and Util.Clean(Util.Safe(UnitIsUnit, token, unit)) then
					plate = candidate
					break
				end
			end
		end
	end
	if not plate then return nil, "none" end
	if plate.IsForbidden and plate:IsForbidden() then return nil, "forbidden" end
	if not plate:IsShown() then return nil, "hidden" end
	return plate, "ok"
end

-- Whether the game has this picture (an atlas's name): true or false, a hidden answer being no.
function Util.HasAtlas(atlas)
	local info = atlas and C_Texture and Util.Safe(C_Texture.GetAtlasInfo, atlas)
	return not Util.IsSecret(info) and info ~= nil and info ~= false
end

-- True when the mouse is over a frame (the game's own method; the old global
-- MouseIsOver is gone from some clients).
function Util.IsMouseOver(frame)
	if not frame then return false end
	if frame.IsMouseOver then
		local ok, over = pcall(frame.IsMouseOver, frame)
		-- (a hidden answer, a frame of hidden size in a fight: never tested as it is)
		return ok and Util.Clean(over) and true or false
	end
	return MouseIsOver ~= nil and MouseIsOver(frame) and true or false
end

-- Frame under the mouse. Several modules ask on every frame: it is looked up
-- once per frame (GetTime does not change within a frame).
local focusTime, focus
function Util.MouseFocus()
	local now = GetTime()
	if now ~= focusTime then
		focusTime = now
		if GetMouseFoci then
			local foci = Util.Safe(GetMouseFoci)
			focus = foci and foci[1] or nil
		else
			focus = GetMouseFocus and Util.Safe(GetMouseFocus) or nil
		end
	end
	return focus
end

-- Climbs from a frame through its parents (depth of them at most, 30 unless said) to the first one wanted: that frame,
-- or nil. test: the frame looked for, or a function (true for the one wanted). A protected window of the game stops it:
-- it lets no addon look into it.
function Util.Above(frame, test, depth)
	for _ = 1, depth or 30 do
		if not frame or (frame.IsForbidden and Util.Safe(frame.IsForbidden, frame) ~= false) then return nil end
		if frame == test or (type(test) == "function" and test(frame)) then return frame end
		frame = Util.Safe(frame.GetParent, frame)
	end
	return nil
end

-- A thin status bar on a dark ground (health, power). Each one known (bar -> its ground): they take the unit
-- frames' look while Wanderer's own bars follow it (UnitFrames.lua).
Util.ownBars = setmetatable({}, { __mode = "k" })
function Util.NewBar(parent, height, name)
	local bar = CreateFrame("StatusBar", name, parent)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetHeight(height)
	local ground = bar:CreateTexture(nil, "BACKGROUND")
	ground:SetAllPoints()
	ground:SetColorTexture(0, 0, 0, 0.6)
	Util.ownBars[bar] = ground
	bar:Hide()
	return bar
end

-- A unit's power (mana, rage, energy, focus) in a bar, in the game's colors.
-- Status bars take protected values; false when the unit has none.
local POWER_FALLBACK = { r = 0, g = 0.55, b = 1 }
function Util.FillPowerBar(bar, unit)
	local maximum = Util.Safe(UnitPowerMax, unit)
	if not Util.IsSecret(maximum) and (maximum == nil or maximum <= 0) then return false end
	local power = Util.Safe(UnitPower, unit)
	if not Util.IsSecret(power) and power == nil then return false end
	if not (pcall(bar.SetMinMaxValues, bar, 0, maximum) and pcall(bar.SetValue, bar, power)) then return false end
	local kind, token = Util.Safe(UnitPowerType, unit)
	-- (the unit frames' colours while Wanderer's own bars follow their look)
	local r, g, b
	if Util.OwnPowerColor then r, g, b = Util.OwnPowerColor(Util.Clean(token)) end
	if r then
		bar:SetStatusBarColor(r, g, b)
		return true
	end
	local colors = PowerBarColor or {}
	local color = colors[Util.Clean(token) or ""] or colors[Util.Clean(kind) or -1] or POWER_FALLBACK
	bar:SetStatusBarColor(color.r or 0, color.g or 0.55, color.b or 1)
	return true
end

-- Between the parts of a line ("Mage  ·  Level 30").
-- (plain here: Kit.lua colors it from the palette as soon as it loads)
Util.SEPARATOR = "  \194\183  "

-- A chat line as plain text: links keep their visible words, colors, icons and atlases go.
function Util.PlainText(text)
	text = text:gsub("|H.-|h(.-)|h", "%1")
	text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
	text = text:gsub("|cn.-:", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return text
end

-- A text by its letters (an accented or a Cyrillic one is several bytes, never cut in two): the list of them; the
-- first one in capitals ("?" without one, a portrait's sign); at most `most` of them, then tail ("..." unless said).
local LETTER = "[%z\1-\127\194-\244][\128-\191]*"
function Util.Letters(text)
	local list = {}
	for letter in tostring(text or ""):gmatch(LETTER) do list[#list + 1] = letter end
	return list
end
function Util.Initial(name)
	local first = type(name) == "string" and not Util.IsSecret(name) and name:match("^" .. LETTER)
	return first and Util.Upper(first) or "?"
end
function Util.Short(text, most, tail)
	if type(text) ~= "string" or Util.IsSecret(text) then return "" end
	if #text <= most then return text end
	local count = 0
	for at in text:gmatch("()" .. LETTER) do
		count = count + 1
		if count > most then return text:sub(1, at - 1) .. (tail or "...") end
	end
	return text
end

-- A number (rounded) with its thousands apart, as the game groups them ("12,345"), else by a space.
function Util.Thousands(number)
	number = math.floor((tonumber(number) or 0) + 0.5)
	local grouped = Util.Clean(Util.Safe(_G.BreakUpLargeNumbers, number))
	if type(grouped) == "string" then return grouped end
	local text, done = tostring(number), 1
	while done > 0 do text, done = text:gsub("^(-?%d+)(%d%d%d)", "%1 %2") end
	return text
end

-- What a merchant pays for an item (nil while the game has not loaded it).
function Util.SellPrice(link)
	if not link then return end
	return Util.Clean((select(11, Util.Safe(C_Item and C_Item.GetItemInfo or GetItemInfo, link))))
end

-- A sound of the game, by its SOUNDKIT name or number; silent when missing.
function Util.PlaySound(sound, channel)
	if type(sound) == "string" then sound = SOUNDKIT and SOUNDKIT[sound] end
	if sound and PlaySound then pcall(PlaySound, sound, channel) end
end

-- "label.scale" -> "label", "scale" (nil for a setting at the top).
function Util.SplitPath(path)
	return path:match("^(%w+)%.(%w+)$")
end

-- A message of the game ("%s dies, you gain %d experience.") as a pattern that
-- reads its values back, in their order (kinds: "s" or "d" for each). Open: it
-- may go on after (else the whole message).
local SLOT = string.char(1)
function Util.FormatPattern(format, open)
	if type(format) ~= "string" then return end
	local kinds = {}
	local text = format:gsub("%%%d?%$?([sd])", function(kind)
		kinds[#kinds + 1] = kind
		return SLOT
	end)
	text = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
	local index = 0
	text = text:gsub(SLOT, function()
		index = index + 1
		return kinds[index] == "d" and "(%d+)" or "(.-)"
	end)
	return "^" .. text .. (open and "" or "$"), kinds
end

-- True when the mouse is over the 3D world rather than the interface.
function Util.IsOverWorld()
	if not (GetMouseFoci or GetMouseFocus) then return false end
	local current = Util.MouseFocus()
	return current == nil or current == WorldFrame
end

-- NPC id from a GUID: Creature-0-1234-0-12-NPCID-0000ABCDEF.
function Util.NpcID(guid)
	guid = Util.Clean(guid)
	return guid and tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end

-- Color escape code for text: |cffRRGGBB.
function Util.ColorCode(r, g, b)
	local function byte(v) return math.floor(v * 255 + 0.5) end
	return ("|cff%02x%02x%02x"):format(byte(r), byte(g), byte(b))
end
-- The other way: "RRGGBB" as numbers, r, g, b.
function Util.HexRGB(hex)
	return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

-- Tooltip data lines as { text, r, g, b, type }. With keepSecret, protected
-- lines are kept as { secret = true } so the line numbers stay right.
function Util.TooltipLines(dataLines, keepSecret)
	local lines = {}
	for _, line in ipairs(dataLines or {}) do
		local text = Util.Clean(line.leftText)
		if text then
			local color = line.leftColor
			local r, g, b
			if color and color.GetRGB then r, g, b = color:GetRGB() end
			lines[#lines + 1] = { text = text, r = r, g = g, b = b, type = line.type }
		elseif keepSecret then
			lines[#lines + 1] = { secret = true }
		end
	end
	return lines
end

-- The controller's button the game lends as a key held (its own settings): "SHIFT", "CTRL" or "ALT"; nil when none.
local LENT = { SHIFT = "GamePadEmulateShift", CTRL = "GamePadEmulateCtrl", ALT = "GamePadEmulateAlt" }
function Util.PadLent(modifier)
	local button = LENT[modifier] and Util.Clean(Util.Safe(GetCVar, LENT[modifier]))
	return type(button) == "string" and button ~= "" and button ~= "NONE" and button or nil
end

-- One of an addon's words (its table, the word's key), or its controller's version (KEY_PAD) while one is used.
function Util.PadWords(words, key)
	return key and (Util.UsingPad() and words[key .. "_PAD"] or words[key]) or nil
end

-- Shift held, on the keyboard or as the gamepad's own Shift (the button the game lends it).
function Util.PadShiftDown()
	if IsShiftKeyDown and Util.Safe(IsShiftKeyDown) then return true end
	local isDown, button = _G.IsGamePadButtonDown, Util.PadLent("SHIFT")
	return isDown and button and Util.Safe(isDown, button) and true or false
end

-- Holding Shift keeps the hand: no automatic action this time (merchants,
-- quests, dialogues...).
function Util.IsSkipping()
	return Util.PadShiftDown()
end

-- Soft transitions: a value goes from where it is to where it is asked,
-- slowly at the start and at the end (smoothstep), so the eye catches the
-- change without being pulled by it. upTime and downTime are the seconds of a
-- full change (0 to 1); shorter changes take a share of it.
local TweenMixin = {}

function Util.Tween(value)
	return setmetatable({ value = value or 0 }, { __index = TweenMixin })
end

-- Moves toward target; returns the value now.
function TweenMixin:Step(target, elapsed, upTime, downTime)
	if self.to ~= target then
		self.from, self.to, self.t = self.value, target, 0
		local full = target > self.value and upTime or downTime
		self.duration = math.max(full * math.abs(target - self.value), 0.001)
	end
	if self.value == target then return target end
	self.t = math.min(self.duration, self.t + elapsed)
	local k = self.t / self.duration
	k = k * k * (3 - 2 * k)
	self.value = self.t >= self.duration and target or (self.from + (target - self.from) * k)
	return self.value
end

-- Jumps there at once (a value set from outside).
function TweenMixin:Set(value)
	self.value, self.to = value, nil
end

-- A character's whole name. WoW Forever lets a character have several names
-- ("Jæcko Druidæ"): UnitName then gives the first name, and the family name
-- where the realm usually is. The game is in that mode when this character's
-- own name has a second value (elsewhere, a player of your own realm has
-- none); then every player's second value is part of the name. The longest
-- form the game gives is kept (its record of the player included). A
-- protected name is returned as it is, never looked into.
local function IsOwnRealm(text)
	local realm = Util.Clean(Util.Safe(GetRealmName))
	local normalized = GetNormalizedRealmName and Util.Clean(Util.Safe(GetNormalizedRealmName))
	return text == realm or text == normalized
end

local multiNames -- nil: not known yet

local function MultiNames()
	if multiNames == nil then
		local _, second = Util.Safe(UnitName, "player")
		second = Util.Clean(second)
		if second ~= nil then multiNames = not IsOwnRealm(second) end
	end
	return multiNames
end

function Util.FullName(unit)
	local first, second = Util.Safe(UnitName, unit)
	if Util.IsSecret(first) then return first end
	if not first then return nil end
	local best = first
	if Util.Clean(Util.Safe(UnitIsPlayer, unit)) and GetPlayerInfoByGUID then
		local guid = Util.Clean(Util.Safe(UnitGUID, unit))
		local recorded = guid and Util.Clean(select(6, Util.Safe(GetPlayerInfoByGUID, guid)))
		if recorded and #recorded > #best then best = recorded end
	end
	second = Util.Clean(second)
	local isPlayer = unit == "player" or Util.Clean(Util.Safe(UnitIsPlayer, unit))
	if isPlayer and MultiNames() and second and not IsOwnRealm(second) then
		local joined = first .. " " .. second
		if #joined > #best then best = joined end
	end
	return best
end

-- Every name the game gives for this character, for /wanderer debug.
function Util.DebugNames()
	local values = { Util.Safe(UnitName, "player") }
	local guid = Util.Clean(Util.Safe(UnitGUID, "player"))
	local recorded = guid and GetPlayerInfoByGUID and select(6, Util.Safe(GetPlayerInfoByGUID, guid))
	local full = UnitFullName and { Util.Safe(UnitFullName, "player") } or {}
	local function list(t)
		local out = {}
		for i = 1, 4 do out[i] = tostring(Util.Clean(t[i])) end
		return table.concat(out, " | ")
	end
	return ("UnitName: %s  ·  record: %s  ·  UnitFullName: %s  ·  kept: %s"):format(
		list(values), tostring(recorded), list(full), tostring(Util.FullName("player")))
end

-- What you carry, in copper.
function Util.Money() return Util.Clean(Util.Safe(GetMoney)) or 0 end

-- Money as the game writes it, with coin icons ("-" for a loss), to the nearest copper.
-- (color: { r, g, b } for the figures, beside the coins' own icons: a page's ink)
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:0:0:2:0|t"
function Util.Coins(copper, color)
	copper = tonumber(copper) or 0
	local sign = copper < 0 and "-" or ""
	copper = math.floor(math.abs(copper) + 0.5)
	if color then
		local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
		local parts = {}
		local function Part(value, coin) parts[#parts + 1] = Util.Colorize(value, color[1], color[2], color[3]) .. COIN:format(coin) end
		if gold > 0 then Part(gold, "Gold") end
		if silver > 0 then Part(silver, "Silver") end
		if rest > 0 or not parts[1] then Part(rest, "Copper") end
		return sign .. table.concat(parts, " ")
	end
	return sign .. (Util.Safe(C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString, copper)
		or Util.Safe(GetCoinTextureString, copper) or tostring(copper))
end

-- Your bags' container ids: the backpack, the bags, the reagent bag where the game has one.
function Util.BagIDs()
	local list = {}
	local last = NUM_BAG_SLOTS or 4
	for bag = 0, last do list[#list + 1] = bag end
	local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
	local slots = reagent and C_Container and Util.Clean(Util.Safe(C_Container.GetContainerNumSlots, reagent)) or 0
	if reagent and reagent > last and slots > 0 then list[#list + 1] = reagent end
	return list
end

-- The game says one of your bags is open (all together, or one of them).
function Util.GameBagsOpen()
	local combined = _G.ContainerFrameCombinedBags
	if combined and combined:IsShown() then return true end
	for _, bag in ipairs(Util.BagIDs()) do
		if Util.Safe(_G.IsBagOpen, bag) then return true end
	end
	return false
end

-- Closed one by one, never by CloseAllBags: called by an addon, it leaves its name in what the game reads at the banker.
function Util.CloseGameBags()
	Util.Safe(_G.CloseBackpack)
	for _, bag in ipairs(Util.BagIDs()) do
		if bag > 0 then Util.Safe(_G.CloseBag, bag) end
	end
end

-- The text box of one of the game's dialogs (its name changed across versions).
function Util.EditBoxOf(dialog)
	return dialog.EditBox or dialog.editBox
end

-- Capitals in every language: the game's upper() changes only a to z, so the
-- accented letters (é, ê, ç...) and the Cyrillic ones stay small without this.
local UPPER = { ["\197\147"] = "\197\146", ["\209\145"] = "\208\129" } -- œ, ё
for byte = 0xA0, 0xBE do
	if byte ~= 0xB7 then UPPER["\195" .. string.char(byte)] = "\195" .. string.char(byte - 0x20) end -- à..þ (not ÷)
end
for byte = 0xB0, 0xBF do UPPER["\208" .. string.char(byte)] = "\208" .. string.char(byte - 0x20) end -- а..п
for byte = 0x80, 0x8F do UPPER["\209" .. string.char(byte)] = "\208" .. string.char(byte + 0x20) end -- р..я
function Util.Upper(text)
	return (tostring(text):upper():gsub("[\195\197\208\209][\128-\191]", UPPER))
end

-- Searches: a text folded to small letters without accents, so "foret" finds "Forêt" and "ETE" finds "été".
-- Latin letters lose their marks (œ: oe, ß: ss), Cyrillic is made small (ё: е); other scripts stay as they are.
-- (one base per letter, from U+00C0 and from U+0100; "=": kept)
local LATIN1 = "a a a a a a ae c e e e e i i i i d n o o o o o = o u u u u y th ss "
	.. "a a a a a a ae c e e e e i i i i d n o o o o o = o u u u u y th y"
local LATIN_A = "a a a a a a c c c c c c c c d d d d e e e e e e e e e e g g g g g g g g h h h h i i i i i i i i i i "
	.. "ij ij j j k k k l l l l l l l l l l n n n n n n n n n o o o o o o oe oe r r r r r r s s s s s s s s "
	.. "t t t t t t u u u u u u u u u u u u w w y y y z z z z z z s"
local FOLD = { ["\208\129"] = "\208\181", ["\209\145"] = "\208\181" } -- Ё, ё: е
do
	local index = 0
	for base in LATIN1:gmatch("%S+") do
		if base ~= "=" then FOLD["\195" .. string.char(0x80 + index)] = base end
		index = index + 1
	end
	index = 0
	for base in LATIN_A:gmatch("%S+") do
		FOLD[string.char(0xC4 + math.floor(index / 64), 0x80 + index % 64)] = base
		index = index + 1
	end
	for byte = 0x90, 0x9F do FOLD["\208" .. string.char(byte)] = "\208" .. string.char(byte + 0x20) end -- А..П
	for byte = 0xA0, 0xAF do FOLD["\208" .. string.char(byte)] = "\209" .. string.char(byte - 0x20) end -- Р..Я
end
function Util.Fold(text)
	if text == nil then return "" end
	return (tostring(text):lower():gsub("[\195\196\197\208\209][\128-\191]", FOLD))
end

-- A search's words found in a text (accents and capitals aside; an empty search finds everything). folded:
-- the query is folded already (a list searched with one query: fold it once).
function Util.Matches(text, query, folded)
	if query == nil or query == "" then return true end
	if text == nil then return false end
	return Util.Fold(text):find(folded and query or Util.Fold(query), 1, true) ~= nil
end

-- Items ------------------------------------------------------------------------------------------------
-- What the game knows of an item (by its id): nil until it has it (Util.LoadItem asks for it; the game
-- then sends GET_ITEM_INFO_RECEIVED).

local function ItemAPI(name) return C_Item and C_Item[name] or _G[name] end

function Util.ItemName(id) return Util.Clean(Util.Safe(ItemAPI("GetItemNameByID") or ItemAPI("GetItemInfo"), id)) end
function Util.ItemIcon(id) return Util.Clean(Util.Safe(ItemAPI("GetItemIconByID"), id)) end
function Util.ItemQuality(id) return Util.Clean(Util.Safe(ItemAPI("GetItemQualityByID"), id)) end
-- How many you carry (bank: the bank's too).
function Util.ItemCount(id, bank) return Util.Clean(Util.Safe(ItemAPI("GetItemCount"), id, bank and true or nil)) or 0 end
-- A trainer's service: name, rank (nil for none), state ("header", "available", "unavailable", "used") and
-- whether a header is open. Clients differ on the order of the rank and the state: the state is found by its
-- word, the rank is the other string.
local TRAINER_STATES = { header = true, available = true, unavailable = true, used = true }
function Util.TrainerService(index)
	local a, b, c, d = Util.Safe(GetTrainerServiceInfo, index)
	local name = Util.Clean(a)
	b, c = Util.Clean(b), Util.Clean(c)
	if type(b) == "string" and TRAINER_STATES[b] then
		local sub = type(c) == "string" and not TRAINER_STATES[c] and c ~= "" and c or nil
		return name, sub, b, type(c) == "boolean" and c or Util.Clean(d)
	end
	if type(c) == "string" and TRAINER_STATES[c] then
		return name, (type(b) == "string" and b ~= "") and b or nil, c, Util.Clean(d)
	end
	return name, nil, nil, nil
end

-- A hunter's pet trainer: his prices are the pet's training points, not gold.
function Util.IsPetTrainer()
	local kinds = Enum and Enum.TrainerType
	local get = _G.C_Trainer and _G.C_Trainer.GetTrainerType
	return kinds ~= nil and kinds.Pet ~= nil and Util.Clean(Util.Safe(get)) == kinds.Pet
end

-- What to learn of services ({ { index, cost } }): the cheapest first while your gold lasts. The chosen ones,
-- what they cost, what all of them would cost.
function Util.TrainerPlan(services)
	local wanted = {}
	for _, service in ipairs(services) do wanted[#wanted + 1] = service end
	table.sort(wanted, function(a, b) return a.cost < b.cost end)
	local money, chosen, spent, total = Util.Money(), {}, 0, 0
	for _, service in ipairs(wanted) do
		total = total + service.cost
		if spent + service.cost <= money then
			chosen[#chosen + 1] = service
			spent = spent + service.cost
		end
	end
	return chosen, spent, total
end

-- The trainer's services chosen ({ index, cost, name, sub }) bought one a moment after the other, from the highest
-- index down (the indices of the others stay right): each one first found again (still there and still to learn,
-- by its name and rank when it moved), while the gold lasts (counted here: the game takes it only with the
-- trainer's answer) and still() says go on (the trainer still open). done(bought) once the last one is asked:
-- how many were. Returns how many will be tried.
local LEARN_SPACING = 0.15 -- seconds between two purchases (the trainer answers each one)
Util.LEARN_SPACING = LEARN_SPACING
local function StillToLearn(service)
	local function Same(index)
		local name, sub, state = Util.TrainerService(index)
		return state == "available" and (service.name == nil or (name == service.name and sub == service.sub))
	end
	if Same(service.index) then return service.index end
	if service.name == nil then return nil end
	for index = 1, (Util.Clean(Util.Safe(GetNumTrainerServices)) or 0) do
		if Same(index) then return index end
	end
end
function Util.LearnServices(chosen, done, still)
	local order = {}
	for _, service in ipairs(chosen) do order[#order + 1] = service end
	table.sort(order, function(a, b) return a.index > b.index end)
	local left, bought = Util.Money(), 0
	local function Next(at)
		local service = order[at]
		if not service or (still and not still()) then
			if done then done(bought) end
			return
		end
		local index = StillToLearn(service)
		local cost = tonumber(service.cost) or 0
		if index and cost <= math.min(left, Util.Money()) then
			left = left - cost
			bought = bought + 1
			Util.Safe(BuyTrainerService, index)
		end
		if order[at + 1] then C_Timer.After(LEARN_SPACING, function() Next(at + 1) end) else Next(at + 1) end
	end
	Next(1)
	return #order
end

-- A merchant's item (by its place in his list) as the game tells it: { name (nil: none there, or not told yet), icon,
-- price (of a lot, in copper; nil: unknown), lot (how many in one), available (-1 or nil: no end), purchasable, usable,
-- extended (asks more than gold), quest (begins one), currency }. The game's table where it has one, its older answers
-- elsewhere.
function Util.MerchantInfo(index)
	local C = Util.Clean
	local info = Util.Safe(C_MerchantFrame and C_MerchantFrame.GetItemInfo, index)
	if type(info) ~= "table" then
		local name, icon, price, lot, available, purchasable, usable, extended = Util.Safe(GetMerchantItemInfo, index)
		info = { name = name, texture = icon, price = price, stackCount = lot, numAvailable = available, isPurchasable = purchasable,
			isUsable = usable, hasExtendedCost = extended }
	end
	return { name = C(info.name), icon = C(info.texture), price = C(info.price), lot = math.max(1, C(info.stackCount) or 1),
		available = C(info.numAvailable), purchasable = C(info.isPurchasable) ~= false, usable = C(info.isUsable) ~= false,
		extended = C(info.hasExtendedCost) and true or false, quest = C(info.isQuestStartItem) and true or false,
		currency = C(info.currencyID) }
end

-- The same in short: its price, how many in a lot, how many he has left, whether it is sold for gold alone.
function Util.MerchantOffer(index)
	local info = Util.MerchantInfo(index)
	return info.price, info.lot, info.available,
		info.purchasable and not info.extended and not info.currency and (info.price or 0) > 0
end

-- How many of it the merchant can still sell (math.huge: no end).
function Util.MerchantMost(index)
	local _, lot, available = Util.MerchantOffer(index)
	if available and available >= 0 then return available * lot end
	return math.huge
end

-- What count of it costs, in whole lots (as the merchant's window buys them) and no more than he has; nil when
-- not for gold alone.
function Util.MerchantCost(index, count)
	local price, lot, _, forGold = Util.MerchantOffer(index)
	if not forGold then return nil end
	return price * math.ceil(math.min(count, Util.MerchantMost(index)) / lot)
end

-- count of the merchant's item index bought, in whole lots and stacks, a moment apart (as the server expects).
-- Each purchase first checks it is still item id at that place (another merchant meanwhile: nothing bought).
-- done() once the last one is asked (or nothing could be). How many purchases it makes.
local BUY_DELAY = 0.25
function Util.BuyFromMerchant(index, count, id, done)
	local function Still()
		return MerchantFrame and MerchantFrame:IsShown() and Util.Clean(Util.Safe(GetMerchantItemID, index)) == id
	end
	local _, lot, _, forGold = Util.MerchantOffer(index)
	if not (id and count and count > 0 and forGold and Still()) then
		if done then done() end
		return 0
	end
	local stack = Util.Clean(Util.Safe(GetMerchantItemMaxStack, index)) or lot
	local most = math.max(lot, math.floor(stack / lot) * lot)
	local steps, left = {}, math.ceil(math.min(count, Util.MerchantMost(index)) / lot) * lot
	while left > 0 do
		local take = math.min(left, most)
		steps[#steps + 1] = take
		left = left - take
	end
	-- (he has none left: nothing asked, whoever waits for the end told all the same)
	if not steps[1] and done then done() end
	for step, quantity in ipairs(steps) do
		C_Timer.After((step - 1) * BUY_DELAY, function()
			if Still() then Util.Safe(BuyMerchantItem, index, quantity) end
			if step == #steps and done then done() end
		end)
	end
	return #steps
end

-- Several of the merchant's items bought one after the other ({ { index, count, id } }), each once the last
-- one's purchases are asked, a moment apart; done() at the end.
function Util.BuyQueue(items, done)
	local step = 0
	local function Next()
		step = step + 1
		local item = items[step]
		if not item then
			if done then done() end
			return
		end
		Util.BuyFromMerchant(item.index, item.count, item.id, function() C_Timer.After(BUY_DELAY, Next) end)
	end
	Next()
end

-- Its item level and the level it asks (nil until the game has it).
function Util.ItemLevels(id)
	local _, _, _, level, minimum = Util.Safe(ItemAPI("GetItemInfo"), id)
	return Util.Clean(level), Util.Clean(minimum)
end
-- The item level of this very item (its upgrades counted when the game tells them), else its kind's.
function Util.ItemLevel(link)
	local level = C_Item and C_Item.GetDetailedItemLevelInfo and Util.Clean(Util.Safe(C_Item.GetDetailedItemLevelInfo, link))
	return level or (Util.ItemLevels(link))
end
-- Its kind of gear (INVTYPE_HEAD...; nil or "": not gear).
function Util.ItemEquipKind(item)
	local _, _, _, kind = Util.ItemInstant(item)
	kind = Util.Clean(kind)
	if kind and kind ~= "" then return kind end
	return Util.Clean((select(9, Util.Safe(ItemAPI("GetItemInfo"), item))))
end
-- The places an item goes, by its kind (rings and trinkets: either of two).
Util.EQUIP_SLOTS = {
	INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
	INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
	INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
	INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
	INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
	INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
-- What the game knows at once of an item (id, link or name), without asking the server: the values of
-- GetItemInfoInstant (id, type, subtype, equip slot, icon, class id, subclass id).
function Util.ItemInstant(item)
	if item == nil then return nil end
	return Util.Safe(ItemAPI("GetItemInfoInstant"), item)
end

-- An item's stats (the game's names: ITEM_MOD_STRENGTH_SHORT...): a table, empty when the game has none yet.
function Util.ItemStats(link)
	local stats = link and Util.Safe(ItemAPI("GetItemStats"), link)
	return type(stats) == "table" and stats or {}
end

-- How many make a stack of it (1: it does not stack).
function Util.ItemMaxStack(id) return Util.Clean(Util.Safe(ItemAPI("GetItemMaxStackSizeByID"), id)) or 1 end

-- Its name, link and quality at once.
function Util.ItemInfo(id)
	local name, link, quality = Util.Safe(ItemAPI("GetItemInfo"), id)
	return Util.Clean(name), Util.Clean(link), Util.Clean(quality)
end

-- While you aim an item meant for some pieces only (an armor kit, a sharpening stone, an enchanting scroll): whether
-- the piece at this place takes it, by the game's own judgment (true, false); nil when nothing such is aimed, or the
-- game cannot say. location: an ItemLocation (a bag square, or a worn piece).
function Util.TargetFits(location)
	if not location then return nil end
	local aiming = rawget(_G, "SpellIsTargeting")
	if not (aiming and Util.Clean(Util.Safe(aiming))) then return nil end
	local spell, item = rawget(_G, "C_Spell"), rawget(_G, "C_Item")
	if spell and spell.TargetSpellIsEnchanting and not Util.Clean(Util.Safe(spell.TargetSpellIsEnchanting)) then return nil end
	local match = item and item.DoesItemMatchTargetEnchantingSpell
	if not match then return nil end
	local ok, fits = pcall(match, location)
	if not ok then return nil end
	return Util.Clean(fits) and true or false
end

function Util.LoadItem(id)
	if C_Item and C_Item.RequestLoadItemDataByID then Util.Safe(C_Item.RequestLoadItemDataByID, id) end
end

-- An area's name in your language (a zone, a dungeon), without what the game adds in parentheses.
function Util.AreaName(area)
	local name = area and Util.Clean(Util.Safe(C_Map and C_Map.GetAreaInfo, area))
	return name and (name:gsub("%s*%b()", "")) or nil
end

-- A place's name made comparable: lower case, trimmed, without what the game adds in parentheses ("Les Paluns
-- (Wetlands)" is "les paluns").
function Util.PlainName(name)
	if type(name) ~= "string" then return nil end
	return (name:gsub("%s*%b()", ""):gsub("^%s+", ""):gsub("%s+$", ""):lower())
end

-- The game's map of an area (a zone of the old world's data, by its area id): found by its name among the
-- zones of the continents (the same name, else the closest one inside the other), once; nil when none.
local zoneMaps
local mapOfArea = {}
function Util.MapOfArea(area)
	if not area then return nil end
	if mapOfArea[area] ~= nil then return mapOfArea[area] or nil end
	if not zoneMaps then
		zoneMaps = {}
		local zone = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
		local seen = {}
		for _, root in ipairs({ 947, 1414, 1415 }) do
			local children = C_Map and Util.Safe(C_Map.GetMapChildrenInfo, root, nil, true)
			for _, info in ipairs(type(children) == "table" and children or {}) do
				local name, id = Util.Clean(info.name), Util.Clean(info.mapID)
				if name and id and not seen[id] and (Util.Clean(info.mapType) or zone) <= zone then
					seen[id] = true
					zoneMaps[#zoneMaps + 1] = { Util.PlainName(name), id }
				end
			end
		end
	end
	local name = Util.PlainName(Util.AreaName(area))
	local found
	if name then
		local best
		for _, map in ipairs(zoneMaps) do
			if map[1] == name then found = map[2] break end
			if map[1] ~= "" and (name:find(map[1], 1, true) or map[1]:find(name, 1, true)) and (not best or #map[1] > #best[1]) then
				best = map
			end
		end
		found = found or (best and best[2])
	end
	mapOfArea[area] = found or false
	return found
end

-- How an item binds (the game's number: 1 when picked up, 2 when worn, 4 a quest's), nil while the game has not loaded it.
function Util.ItemBind(item)
	return item and Util.Clean((select(14, Util.Safe(ItemAPI("GetItemInfo"), item)))) or nil
end

-- The level asked to wear an item, nil while the game has not loaded it.
function Util.ItemNeeds(item)
	return item and Util.Clean((select(5, Util.Safe(ItemAPI("GetItemInfo"), item)))) or nil
end

-- The fields of an item's link, as text: 1 its id, 2 its enchant, 3 to 6 its gems, 7 its suffix ("of the Bear"); nil
-- when it is no such link. Two links of the same piece: the same id and the same suffix, whatever the rest says.
function Util.ItemFields(link)
	local body = type(link) == "string" and link:match("item:([%-%d:]+)")
	if not body then return nil end
	local fields = {}
	for field in (body .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
	return fields
end
function Util.SamePiece(a, b)
	a, b = Util.ItemFields(a), Util.ItemFields(b)
	return a ~= nil and b ~= nil and a[1] == b[1] and (tonumber(a[7]) or 0) == (tonumber(b[7]) or 0)
end

-- From a link: the item's id, its name.
function Util.ItemID(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end
function Util.LinkName(link) return type(link) == "string" and link:match("%[(.-)%]") or nil end

-- A class's color (r, g, b) from its file name ("WARRIOR"), nil when unknown.
function Util.ClassColor(class)
	if not class then return nil end
	local colors = (C_ClassColor and C_ClassColor.GetClassColor and Util.Safe(C_ClassColor.GetClassColor, class))
		or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
	if type(colors) == "table" and colors.r then return colors.r, colors.g, colors.b end
	return nil
end

-- Money in letters, briefly: "1 g 20 s" (the game's own letters; nothing for a part at zero).
function Util.CoinsWords(copper)
	copper = math.max(0, math.floor(tonumber(copper) or 0))
	local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local parts = {}
	if gold > 0 then parts[#parts + 1] = gold .. " " .. (GOLD_AMOUNT_SYMBOL or "g") end
	if silver > 0 then parts[#parts + 1] = silver .. " " .. (SILVER_AMOUNT_SYMBOL or "s") end
	if rest > 0 or #parts == 0 then parts[#parts + 1] = rest .. " " .. (COPPER_AMOUNT_SYMBOL or "c") end
	return table.concat(parts, " ")
end

-- A signal: On(fn) listens, Fire(...) calls every listener (an error of one is shown as the game shows any, the others still called).
function Util.Signal()
	local listeners = {}
	return {
		On = function(fn) listeners[#listeners + 1] = fn end,
		Fire = function(...) for _, fn in ipairs(listeners) do Util.Try(fn, ...) end end,
	}
end

-- A provider added to a list ({ fn, key }): one given with a key takes the place of the one before it with
-- that key.
function Util.Provide(list, fn, key)
	if type(fn) ~= "function" then return end
	if key then
		for _, known in ipairs(list) do
			if known.key == key then
				known.fn = fn
				return
			end
		end
	end
	list[#list + 1] = { fn = fn, key = key }
end

-- Two values of a game setting the same (numbers within a rounding: "1" and "1.0").
function Util.SameValue(a, b)
	if a == b then return true end
	local x, y = tonumber(a), tonumber(b)
	return x ~= nil and y ~= nil and math.abs(x - y) < 0.001
end

-- A quality's color (r, g, b).
function Util.QualityColor(quality)
	if C_Item and C_Item.GetItemQualityColor then
		local r, g, b = Util.Safe(C_Item.GetItemQualityColor, quality)
		if r then return r, g, b end
	end
	local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
	if color then return color.r, color.g, color.b end
	return 1, 1, 1
end

-- Words in a color.
function Util.Colorize(text, r, g, b) return Util.ColorCode(r, g, b) .. tostring(text) .. "|r" end

-- How many you carry of how many are needed: "3/8", green once enough.
function Util.HaveNeed(have, need)
	return ns.Skin.Colorize(math.min(have, need) .. "/" .. need, have >= need and "good" or "label")
end

-- Each item of your bags: fn(bag, slot, info) (info: the game's, its values cleaned when read).
function Util.EachBagItem(fn)
	local container = C_Container or {}
	for _, bag in ipairs(Util.BagIDs()) do
		for slot = 1, Util.Clean(Util.Safe(container.GetContainerNumSlots, bag)) or 0 do
			local info = Util.Safe(container.GetContainerItemInfo, bag, slot)
			if type(info) == "table" and (Util.Clean(info.itemID) or Util.Clean(info.hyperlink)) then fn(bag, slot, info) end
		end
	end
end

-- Time -------------------------------------------------------------------------------------------------

-- "3 hours": how long ago (seconds), in the game's words (a minute at least). parts: how many of them ("3 days 4 hours": 2).
function Util.Ago(seconds, parts)
	seconds = math.max(60, tonumber(seconds) or 0)
	if SecondsToTime then return SecondsToTime(seconds, true, true, parts or 1) end
	return ("%d min"):format(math.floor(seconds / 60))
end

-- "2 hours ago", in the game's words for the time and Wanderer's for "ago".
function Util.AgoWords(seconds)
	return ns.L.AGO:format(Util.Ago(seconds))
end

-- Reminders kept until their moment, said once: spec = { store() (the saved table: key -> { at = time() of it, what you
-- want }), on() (optional: false, they wait), tell(key, reminder) }. :Set(key, reminder), :Has(key), :Drop(key), :Watch() (at the
-- start). One missed by more than half a day (you were away) is dropped.
local REMIND_EVERY, REMIND_MISSED = 30, 12 * 3600
function Util.Reminders(spec)
	local reminders, ticker = {}, nil
	local function Check()
		if spec.on and not spec.on() then return end
		local store, now, due = spec.store(), time(), {}
		for key, one in pairs(store) do
			if type(one) ~= "table" or type(one.at) ~= "number" or now > one.at + REMIND_MISSED then store[key] = nil
			elseif now >= one.at then
				store[key] = nil
				due[#due + 1] = { key, one }
			end
		end
		if not next(store) and ticker then
			ticker:Cancel()
			ticker = nil
		end
		-- (said last: what is told may set another one)
		for _, one in ipairs(due) do spec.tell(one[1], one[2]) end
	end
	function reminders:Watch()
		if ticker or not next(spec.store()) or not C_Timer then return end
		ticker = C_Timer.NewTicker(REMIND_EVERY, Check)
	end
	function reminders:Set(key, one)
		spec.store()[key] = one
		self:Watch()
	end
	function reminders:Has(key) return spec.store()[key] ~= nil end
	function reminders:Drop(key) spec.store()[key] = nil end
	return reminders
end

-- A moment (time()) in the game's own words: its hour (12 or 24 hours, as chosen), its day (the client's order).
function Util.Hour(at)
	local text = Util.Clean(Util.Safe(_G.GameTime_GetFormattedTime, tonumber(date("%H", at)), tonumber(date("%M", at)), true))
	return type(text) == "string" and text or date("%H:%M", at)
end
function Util.ShortDate(at)
	local text = Util.Clean(Util.Safe(_G.FormatShortDate, tonumber(date("%d", at)), tonumber(date("%m", at))))
	return type(text) == "string" and text or date("%d/%m", at)
end

-- How long something lasts: "12 min", "1 h 05" (a minute at least), the one way the family writes it.
function Util.Duration(seconds)
	local minutes = math.max(1, math.floor((tonumber(seconds) or 0) / 60 + 0.5))
	if minutes < 60 then return ns.L.DURATION_MINUTES:format(minutes) end
	return ns.L.DURATION_HOURS:format(math.floor(minutes / 60), minutes % 60)
end

-- The number of the day of a moment (days only differ by one: a calendar's count, no clock in it).
local function DayNumber(at)
	local d = date("*t", at)
	local year, month = d.year, d.month
	if month <= 2 then year, month = year - 1, month + 12 end
	return 365 * year + math.floor(year / 4) - math.floor(year / 100) + math.floor(year / 400) + math.floor((153 * (month - 3) + 2) / 5) + d.day
end
-- "Today" or "Yesterday", by the calendar; nil for an older day. now: the present moment, unless told.
function Util.DayWord(at, now)
	local days = DayNumber(now or time()) - DayNumber(at)
	return days <= 0 and ns.L.TODAY or days == 1 and ns.L.YESTERDAY or nil
end

-- What a letter of the auction house is: "sold" (your gold), "won" (your purchase), "pending" (a sale not paid yet), "outbid"
-- (your gold back) or "back" (your item: true after it when you canceled); nil for any other letter. Told by the game's invoice,
-- else by the subject the game writes for each.
local LETTERS = { { "back", "AUCTION_EXPIRED_MAIL_SUBJECT" }, { "back", "AUCTION_REMOVED_MAIL_SUBJECT", true },
	{ "outbid", "AUCTION_OUTBID_MAIL_SUBJECT" }, { "sold", "AUCTION_SOLD_MAIL_SUBJECT" }, { "won", "AUCTION_WON_MAIL_SUBJECT" } }
local INVOICES = { seller = "sold", buyer = "won", seller_temp_invoice = "pending" }
local subjects = {} -- (the game's words -> their pattern, made once)
-- What a subject the game wrote says: the letter's kind, whether you canceled, the item it names; nil: none of them.
function Util.AuctionSubject(subject)
	subject = Util.Clean(subject)
	if type(subject) ~= "string" then return nil end
	for _, letter in ipairs(LETTERS) do
		local words = rawget(_G, letter[2])
		if type(words) == "string" then
			subjects[words] = subjects[words] or Util.FormatPattern(words)
			local item = subject:match(subjects[words])
			if item then return letter[1], letter[3], item ~= "" and item or nil end
		end
	end
end
function Util.AuctionLetter(index)
	local invoice = Util.Clean(Util.Safe(rawget(_G, "GetInboxInvoiceInfo"), index))
	if INVOICES[invoice] then return INVOICES[invoice] end
	local _, _, _, subject, _, _, _, _, _, _, _, canReply = Util.Safe(GetInboxHeaderInfo, index)
	-- (one that can be answered and sent back is a player's, whatever its subject copies)
	if Util.Clean(canReply) and not Util.Clean(Util.Safe(InboxItemCanDelete, index)) then return nil end
	local kind, canceled = Util.AuctionSubject(subject)
	return kind, canceled
end

-- One of two forms by a count ("%d item" / "%d items"), the count put in.
function Util.Plural(count, one, many)
	count = tonumber(count) or 0
	return (count == 1 and one or many):format(count)
end

-- A function that runs fn once, a moment after the last time it was called (many calls at once: one run).
function Util.Debounce(delay, fn)
	local waiting = false
	return function()
		if waiting then return end
		waiting = true
		C_Timer.After(delay, function()
			waiting = false
			fn()
		end)
	end
end

-- An OnUpdate script that runs fn every so many seconds.
function Util.Throttled(every, fn)
	local since = 0
	return function(_, elapsed)
		since = since + elapsed
		if since < every then return end
		since = 0
		fn()
	end
end

-- You and your world ------------------------------------------------------------------------------------

-- Your professions (the primary ones, fishing, cooking, first aid): { { name, icon, rank, most (the rank when the game
-- gives no ceiling), max (that ceiling, nil when not given), line, primary, bonus (what your gear and the moment add) } }.
-- (the game's list has holes, a trade not learned: read by position; the first two are your two trades)
function Util.Professions()
	local list = {}
	local indexes = { Util.Safe(GetProfessions) }
	for position = 1, 6 do
		local index = indexes[position]
		local name, icon, rank, most, line, bonus
		if index then name, icon, rank, most, _, _, line, bonus = Util.Safe(GetProfessionInfo, index) end
		name = Util.Clean(name)
		if name then
			list[#list + 1] = { name = name, icon = Util.Clean(icon), rank = tonumber(Util.Clean(rank)) or 0,
				most = tonumber(Util.Clean(most)) or tonumber(Util.Clean(rank)) or 0, max = tonumber(Util.Clean(most)),
				line = Util.Clean(line), primary = position <= 2, bonus = tonumber(Util.Clean(bonus)) or 0 }
		end
	end
	return list
end

-- A rank's ceiling with another rank after it: the skill and the level its trainer asks for that next one.
Util.CRAFT_RANKS = { [75] = { skill = 50, level = 10 }, [150] = { skill = 125, level = 20 }, [225] = { skill = 200, level = 35 } }

-- The lines of your skills, as the game's list shows them (a folded heading hides its own): { { name, header, rank,
-- most } }; the rank of the one of that name (nil: not in it).
function Util.Skills()
	local list, C, api = {}, Util.Clean, C_SkillInfo or {}
	local count, read = api.GetNumSkillLines or _G.GetNumSkillLines, api.GetSkillLineInfo or _G.GetSkillLineInfo
	for index = 1, tonumber(C(Util.Safe(count))) or 0 do
		local name, header, _, rank, _, _, most = Util.Safe(read, index)
		if type(name) == "table" then name, header, rank, most = name.name, name.isHeader, name.rank, name.maxRank end
		name = C(name)
		if name then
			list[#list + 1] = { name = name, header = C(header) and true or false, rank = tonumber(C(rank)), most = tonumber(C(most)) }
		end
	end
	return list
end
function Util.SkillRank(name)
	for _, skill in ipairs(Util.Skills()) do
		if not skill.header and skill.name == name then return skill.rank or 0 end
	end
	return nil
end

-- A faction: its name and your standing with it (1 hated ... 4 neutral, 5 friendly, 6 honored, 7 revered, 8
-- exalted).
function Util.Faction(id)
	local api = C_Reputation and C_Reputation.GetFactionDataByID
	local data = api and Util.Safe(api, id)
	if type(data) == "table" then return Util.Clean(data.name), Util.Clean(data.reaction) end
	local name, _, standing = Util.Safe(GetFactionInfoByID, id)
	return Util.Clean(name), Util.Clean(standing)
end

-- The highest level of a creature that gives nothing any more to a character of this level (the classic game's rule: grey).
function Util.GreyLevel(player)
	if player <= 5 then return 0 end
	if player <= 39 then return player - math.floor(player / 10) - 5 end
	if player <= 59 then return player - math.floor(player / 5) - 1 end
	return player - 9
end

-- Whether an item (its id) is a fishing pole.
local FISHING_POLE = (Enum and Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole) or 20
local WEAPON = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
-- The spells of fishing of WoW Forever (its ranks: Apprentice to Artisan; checked against its own tables).
Util.FISHING_SPELLS = { 7620, 7731, 7732, 18248 }
local FISHING = {}
for _, id in ipairs(Util.FISHING_SPELLS) do FISHING[id] = true end
function Util.IsFishingSpell(spell) return FISHING[Util.Clean(spell)] == true end

-- A fishing pole in your main hand.
function Util.HasFishingPole()
	return Util.IsFishingPole(Util.Clean(Util.Safe(GetInventoryItemID, "player", INVSLOT_MAINHAND or 16)))
end

-- fn run once the fight is over, once for each key however often asked meanwhile: what the game keeps out of
-- reach in a fight (protected frames, the map's pins, the settings written back). Asked in a fight.
local afterFight, fightFrame = {}, nil
function Util.AfterFight(key, fn)
	afterFight[key] = fn
	if fightFrame then return end
	fightFrame = CreateFrame("Frame")
	fightFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	fightFrame:SetScript("OnEvent", function()
		local waiting = afterFight
		afterFight = {}
		for _, run in pairs(waiting) do Util.Try(run) end
	end)
end

function Util.IsFishingPole(id)
	if not id then return false end
	local _, _, _, _, _, class, subclass = Util.ItemInstant(id)
	return Util.Clean(class) == WEAPON and Util.Clean(subclass) == FISHING_POLE
end

-- The bank ----------------------------------------------------------------------------------------------

-- The tabs bought of a bank (kind: Enum.BankType.Character or .Account): { { id (its container), name } }.
function Util.BankTabs(kind)
	local tabs = kind and C_Bank and C_Bank.FetchPurchasedBankTabData and Util.Safe(C_Bank.FetchPurchasedBankTabData, kind)
	local list = {}
	for _, tab in ipairs(type(tabs) == "table" and tabs or {}) do
		local id = Util.Clean(tab.ID)
		if id then list[#list + 1] = { id = id, name = Util.Clean(tab.name) } end
	end
	return list
end

-- Every container of the bank: your character's tabs then the account's; a bank of the older kind: its main
-- container and its bags.
function Util.BankIDs()
	local list = {}
	local types = Enum and Enum.BankType or {}
	for _, kind in ipairs({ types.Character, types.Account }) do
		for _, tab in ipairs(Util.BankTabs(kind)) do list[#list + 1] = tab.id end
	end
	if not list[1] then
		list[1] = BANK_CONTAINER or -1
		local first = Enum and Enum.BagIndex and Enum.BagIndex.BankBag_1 or (NUM_BAG_SLOTS or 4) + 1
		for bag = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do list[#list + 1] = bag end
	end
	return list
end

-- Item tooltips ------------------------------------------------------------------------------------------

-- The comparison tooltips beside one (what you wear): nothing of Wanderer's added there.
function Util.IsComparisonTooltip(tooltip)
	local name = tooltip and tooltip.GetName and Util.Clean(Util.Safe(tooltip.GetName, tooltip)) or ""
	return name:find("^ShoppingTooltip") ~= nil or name:find("^ItemRefShoppingTooltip") ~= nil
end

-- A tooltip shown again so the lines added fit, unless it holds coins: the game's coins measure their words on
-- each showing, and a showing asked by an addon makes those widths hidden (an error in the game's money frame).
-- The game shows such a tooltip itself (a merchant's item, a sell price): the lines fit then.
function Util.ShowTooltipAgain(tooltip)
	if not (tooltip and tooltip.Show) then return end
	if (tonumber(Util.Clean(tooltip.shownMoneyFrames)) or 0) > 0 then return end
	tooltip:Show()
end

-- A block of Wanderer's own in a tooltip, called just before its first line: a blank line before it (the game's text,
-- then each block apart, read at a glance), and its title in small gold capitals when given.
function Util.TooltipBlock(tooltip, title)
	if not (tooltip and tooltip.AddLine) then return end
	tooltip:AddLine(" ")
	if type(title) == "string" and title ~= "" then
		tooltip:AddLine(Util.Upper(title), ns.Skin.RGB("gold"))
	end
end

-- add(tooltip, item id, data) called for every item tooltip but the comparison ones (and, unless inFight, out of a
-- fight); it returns true when it added lines. Every one asked in one pass, in the order they came: the tooltip
-- is then shown again once, whoever added (never once for each).
local adders
function Util.OnItemTooltip(add, inFight)
	if not (TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then return false end
	if not adders then
		adders = {}
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if Util.IsComparisonTooltip(tooltip) then return end
			local fight, id, added = InCombatLockdown(), type(data) == "table" and Util.Clean(data.id) or nil, false
			for _, entry in ipairs(adders) do
				if entry.inFight or not fight then
					local ok, did = Util.Try(entry.add, tooltip, id, data)
					if ok and did then added = true end
				end
			end
			if added then Util.ShowTooltipAgain(tooltip) end
		end)
	end
	adders[#adders + 1] = { add = add, inFight = inFight and true or false }
	return true
end

-- The world and its maps --------------------------------------------------------------------------------
-- World positions as the game counts them (UnitPosition's first two values, the servers' x and y) and its
-- continent; map positions from 0 to 1. The game converts between them, its redrawn maps (Forever's
-- Stormwind...) included.

-- A map point in the world: x, y, continent (nil: unknown).
function Util.MapToWorld(map, x, y)
	if not (map and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
	local instance, point = Util.Safe(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
	if type(point) ~= "table" then return nil end
	local wx, wy = Util.Clean(point.x), Util.Clean(point.y)
	if not (wx and wy) then return nil end
	return wx, wy, Util.Clean(instance)
end

-- A world point on a map: map, x, y (0 to 1). On the map asked (nil when it lies outside it), else on the
-- closest map the game has for it (the zone under it).
function Util.WorldToMap(continent, wx, wy, map)
	if not (wx and wy and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
	local function At(target)
		local found, point = Util.Safe(C_Map.GetMapPosFromWorldPos, continent, CreateVector2D(wx, wy), target)
		if type(point) ~= "table" then return nil end
		local x, y = Util.Clean(point.x), Util.Clean(point.y)
		if not (x and y) then return nil end
		return Util.Clean(found) or target, x, y
	end
	if map then
		local _, x, y = At(map)
		if not (x and x >= 0 and x <= 1 and y >= 0 and y <= 1) then return nil end
		return map, x, y
	end
	local found, x, y = At(nil)
	if not found then return nil end
	local info = C_Map.GetMapInfoAtPosition and Util.Safe(C_Map.GetMapInfoAtPosition, found, x, y)
	local zone = type(info) == "table" and Util.Clean(info.mapID)
	if zone and zone ~= found then
		local _, zx, zy = At(zone)
		if zx then return zone, zx, zy end
	end
	return found, x, y
end

-- Where you stand in the world: x, y, continent (nil inside an instance, where the game keeps it to itself).
function Util.Here()
	local a, b, _, instance = Util.Safe(UnitPosition, "player")
	a, b = Util.Clean(a), Util.Clean(b)
	if not (a and b) then return nil end
	return a, b, Util.Clean(instance)
end

-- Where you stand on the map you are on: map, x, y (0 to 1), or nil.
function Util.HereOnMap()
	local map = C_Map and Util.Clean(Util.Safe(C_Map.GetBestMapForUnit, "player"))
	local point = map and Util.Safe(C_Map.GetPlayerMapPosition, map, "player")
	if type(point) ~= "table" then return nil end
	local x, y = Util.Clean(point.x), Util.Clean(point.y)
	if not (x and y) or (x == 0 and y == 0) then return nil end
	return map, x, y
end

-- The name of a map, or of the zone under a point of it.
function Util.MapName(map, x, y)
	if not (map and C_Map) then return nil end
	if x and y and C_Map.GetMapInfoAtPosition then
		local info = Util.Safe(C_Map.GetMapInfoAtPosition, map, x, y)
		if type(info) == "table" and Util.Clean(info.name) then return Util.Clean(info.name) end
	end
	local info = C_Map.GetMapInfo and Util.Safe(C_Map.GetMapInfo, map)
	return type(info) == "table" and Util.Clean(info.name) or nil
end

-- What a map is (Util.MAP_TYPES' numbers) and the one it belongs to; nil when the game does not know it.
local MAP_TYPES = Enum and Enum.UIMapType or {}
Util.MAP_TYPES = { continent = MAP_TYPES.Continent or 2, zone = MAP_TYPES.Zone or 3, dungeon = MAP_TYPES.Dungeon or 4, micro = MAP_TYPES.Micro or 5 }
function Util.MapKind(map)
	local info = map and C_Map and Util.Safe(C_Map.GetMapInfo, map)
	if type(info) ~= "table" then return nil end
	return Util.Clean(info.mapType), Util.Clean(info.parentMapID)
end
-- The map of a zone or of a town, never a continent's.
function Util.ZoneOrTown(map)
	local kind = Util.MapKind(map)
	return kind == Util.MAP_TYPES.zone or kind == Util.MAP_TYPES.micro
end

-- What an addon writes into the game's own state (its quest watch list, its pin, the quest chosen in its log) makes
-- the game answer at once, inside the addon's call, and that answer then runs under the addon's name. The game's
-- map (Blizzard_MapCanvas) rebuilds its quest and pin marks in that answer, and the game refuses it ("action
-- blocked": SetPassThroughButtons is protected). Its quest marks are rebuilt by "Supertracking.OnChanged" at every
-- change of the game's focus, the map shown or not: so the game's focus (C_SuperTrack) is written in two places only, as
-- Questie does (the quest in front: the Quests module, Maps' atlas without it), out of a fight, the player having accepted
-- the quiet refusals that may follow in a fight (2026-12-21); Wanderer
-- writes the rest only while none of the game's maps is open (their marks listen only then), else once it closes.
local MAP_FRAMES = { "WorldMapFrame", "FlightMapFrame" }
function Util.MapShown()
	for _, name in ipairs(MAP_FRAMES) do
		local frame = _G[name]
		if type(frame) == "table" and frame.IsShown and Util.Clean(Util.Safe(frame.IsShown, frame)) then return true end
	end
	return false
end

local mapWaiting = {} -- { key, fn } in the order asked, one per key (the last asked wins)
local mapHooked = setmetatable({}, { __mode = "k" })
local function FlushMapWaiting()
	if Util.MapShown() or not mapWaiting[1] then return end
	local waiting = mapWaiting
	mapWaiting = {}
	for _, item in ipairs(waiting) do Util.Safe(item.fn) end
end

-- fn now when none of the game's maps is open, else once they are all closed. A key replaces the earlier ask with
-- the same key. Whether it ran now.
function Util.WhenMapClosed(key, fn)
	if type(fn) ~= "function" then return false end
	if not Util.MapShown() then
		Util.Safe(fn)
		return true
	end
	for i = #mapWaiting, 1, -1 do
		if key ~= nil and mapWaiting[i].key == key then table.remove(mapWaiting, i) end
	end
	mapWaiting[#mapWaiting + 1] = { key = key, fn = fn }
	for _, name in ipairs(MAP_FRAMES) do
		local frame = _G[name]
		if type(frame) == "table" and frame.HookScript and not mapHooked[frame] then
			mapHooked[frame] = true
			frame:HookScript("OnHide", function() C_Timer.After(0, FlushMapWaiting) end)
		end
	end
	return false
end

-- The pin the player follows in the game's own tracking is theirs: never moved nor taken away.
local function PinFollowed()
	local super = _G.C_SuperTrack
	return super and super.IsSuperTrackingUserWaypoint and Util.Clean(Util.Safe(super.IsSuperTrackingUserWaypoint)) and true or false
end

-- The game's own pin on a map (x, y: 0 to 1); false when it cannot. A pin on its map only: the game's focus is
-- never set from here, the arrow in the world is the Maps module's.
function Util.Pin(map, x, y)
	if not (map and x and y and UiMapPoint and C_Map and C_Map.SetUserWaypoint) then return false end
	local point = Util.Safe(UiMapPoint.CreateFromCoordinates, map, x, y)
	if not point then return false end
	Util.WhenMapClosed("pin", function()
		if not PinFollowed() then Util.Safe(C_Map.SetUserWaypoint, point) end
	end)
	return true
end

-- The game's own pin taken away.
function Util.ClearPin()
	if not (C_Map and C_Map.ClearUserWaypoint) then return false end
	Util.WhenMapClosed("pin", function()
		if not PinFollowed() then Util.Safe(C_Map.ClearUserWaypoint) end
	end)
	return true
end

-- Where you stand, for Util.Nearest: x, y, continent, the map, your side (1 Alliance, 2 Horde).
function Util.Stand()
	local x, y, continent = Util.Here()
	local side = Util.Clean(Util.Safe(UnitFactionGroup, "player"))
	return { x = x, y = y, continent = continent, map = (Util.HereOnMap()), side = side == "Alliance" and 1 or side == "Horde" and 2 or nil }
end

-- The nearest of some people: ids from their first index, places[id] = { map, x, y, side (none: both) }. Those of the other
-- side never; on your map first, on another continent last. Its place, its id and how far (to compare only), or nil.
local spots = setmetatable({}, { __mode = "k" }) -- place -> { x, y, continent } in the world, or false
function Util.Nearest(ids, first, places, stand)
	local best, who, least
	for index = first, #ids do
		local place = places[ids[index]]
		if place and (not place[4] or place[4] == stand.side) then
			if spots[place] == nil then
				local x, y, continent = Util.MapToWorld(place[1], place[2], place[3])
				spots[place] = x and { x, y, continent } or false
			end
			local spot, far = spots[place], 1e9
			if place[1] == stand.map then far = 0
			elseif spot and stand.x and spot[3] == stand.continent then far = math.sqrt((spot[1] - stand.x) ^ 2 + (spot[2] - stand.y) ^ 2) end
			if not least or far < least then best, who, least = place, ids[index], far end
		end
	end
	return best, who, least
end

-- The way to a place (map, x, y from 0 to 1): followed by the Maps module's arrow when it is there, else the
-- game's own pin. Whether it could.
function Util.Go(map, x, y, title, info)
	local maps = Util.Sister("WandererMaps")
	if maps and maps.Go then return maps.Go(map, x, y, title, info) and true or false end
	return Util.Pin(map, x, y)
end

-- A dungeon's or a raid's entrance, by its area: { map, x, y (from 0 to 1), name }, as the Quests module knows it; nil when unknown
-- (or that module off). Util.DoorGo(area): what shows the way there, nil when no door is known.
function Util.Door(area)
	local quests = area and Util.Sister("WandererQuests")
	for _, door in ipairs(quests and quests.Entrances and quests.Entrances() or {}) do
		if door.area == area and door.map and door.x and door.y then return { map = door.map, x = door.x / 100, y = door.y / 100, name = door.name } end
	end
end
function Util.DoorGo(area)
	local door = Util.Door(area)
	return door and function()
		if not Util.Go(door.map, door.x, door.y, door.name) then ns.Print(ns.L.PIN_FAILED) end
	end or nil
end

-- The game's windows -----------------------------------------------------------------------------------

-- One of the game's windows out of sight (still open: the game's own window under Wanderer's), then back
-- where the game had placed it (none of the game's placing called from here). No place is ever compared to the
-- far point exactly (a scaled interface, ElvUI's pixel perfect, reads it back a little different): what counts is
-- what Wanderer decided (away) and the last place on the screen (home).
local OFF_SCREEN = -10000
local FAR = 5000 -- (an offset beyond is never a place on the screen)
local away = setmetatable({}, { __mode = "k" }) -- (sent away by Wanderer, not given back yet)
local home = setmetatable({}, { __mode = "k" }) -- (its last valid places)
local ours = setmetatable({}, { __mode = "k" }) -- (true while Wanderer itself places it)
local offWatched = setmetatable({}, { __mode = "k" })
local offPending = setmetatable({}, { __mode = "k" })
-- (what was last asked for a window during a fight, done as it ends: never undone by the game placing it meanwhile)
local offAsked = setmetatable({}, { __mode = "k" })

-- Some points, none of them far from the screen: a place worth keeping.
function Util.ValidPoints(points)
	if type(points) ~= "table" or not points[1] then return false end
	for _, point in ipairs(points) do
		local x, y = point[4], point[5]
		if (type(x) == "number" and math.abs(x) > FAR) or (type(y) == "number" and math.abs(y) > FAR) then return false end
	end
	return true
end

-- Where a frame is held (its points), and a frame held so again, dx and dy further when given.
function Util.Points(frame)
	local points = {}
	for index = 1, frame:GetNumPoints() or 0 do points[index] = { frame:GetPoint(index) } end
	return points
end
function Util.PutPoints(frame, points, dx, dy)
	frame:ClearAllPoints()
	for _, point in ipairs(points) do
		local x, y = point[4], point[5]
		if dx or dy then x, y = (x or 0) + (dx or 0), (y or 0) + (dy or 0) end
		frame:SetPoint(point[1], point[2], point[3], x, y)
	end
end

-- Diagnostic (/wanderer fiche dump): where the game's character sheet stands at each step, into the saved data
-- (WandererDB.sheetDump, the last 60 lines, read after a /reload). A rescue is noted even when it is off.
local SHEET_LOG = 60
function Util.SheetLog(step, forced)
	local root = rawget(_G, "WandererDB")
	if type(root) ~= "table" or not (forced or root.sheetDumpOn) then return end
	pcall(function()
		local frame = rawget(_G, "CharacterFrame")
		if not frame then return end
		local function N(value) return type(value) == "number" and ("%.5f"):format(value) or tostring(value) end
		local parts = { tostring(step) }
		for index = 1, frame:GetNumPoints() do
			local point, relative, relativePoint, x, y = frame:GetPoint(index)
			parts[#parts + 1] = ("pt%d=%s/%s/%s/%s/%s"):format(index, tostring(point), relative and relative.GetName and tostring((relative:GetName())) or "-",
				tostring(relativePoint), N(x), N(y))
		end
		parts[#parts + 1] = "left=" .. N(frame:GetLeft()) .. " top=" .. N(frame:GetTop())
		parts[#parts + 1] = "alpha=" .. N(frame:GetAlpha()) .. " shown=" .. tostring((frame:IsShown()))
		parts[#parts + 1] = "clamped=" .. tostring((frame:IsClampedToScreen())) .. " userPlaced=" .. tostring((frame:IsUserPlaced()))
		parts[#parts + 1] = "protected=" .. tostring((frame:IsProtected())) .. " uiScale=" .. N(UIParent:GetScale())
		parts[#parts + 1] = "away=" .. tostring(away[frame] == true) .. " home=" .. (home[frame] and ("%d pts"):format(#home[frame]) or "none")
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded or rawget(_G, "IsAddOnLoaded"))
		parts[#parts + 1] = "elvui=" .. tostring(loaded and select(2, pcall(loaded, "ElvUI")) and true or false)
		parts[#parts + 1] = "panel=" .. tostring(type(_G.UIPanelWindows) == "table" and _G.UIPanelWindows.CharacterFrame ~= nil)
		if type(root.sheetDump) ~= "table" then root.sheetDump = {} end
		local list = root.sheetDump
		list[#list + 1] = table.concat(parts, " ")
		while #list > SHEET_LOG do table.remove(list, 1) end
	end)
end

-- The place for a window that has none of its own: the game's own for a window of its left side, else the
-- middle of the screen.
local function PutDefault(frame)
	local panel = type(_G.UIPanelWindows) == "table" and frame.GetName and _G.UIPanelWindows[frame:GetName() or ""]
	frame:ClearAllPoints()
	if type(panel) == "table" and panel.area == "left" then
		local scale = frame.GetScale and frame:GetScale() or 1
		if type(scale) ~= "number" or scale <= 0 then scale = 1 end
		local layout = _G.GetUIPanelLayoutAttribute
		local left = layout and select(2, pcall(layout, "LEFT_OFFSET"))
		local top = layout and select(2, pcall(layout, "TOP_OFFSET"))
		if type(left) ~= "number" then left = 16 end
		if type(top) ~= "number" then top = -116 end
		frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left / scale, top / scale)
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
end

-- The last net: a window given back that does not stand on the screen (no place, or the middle of it outside) goes
-- to the middle, and it is noted.
local function Rescue(frame)
	C_Timer.After(0, function()
		if away[frame] or not frame:IsShown() then return end
		if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then return end
		local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
		local lost
		if type(left) == "number" and type(right) == "number" and type(top) == "number" then
			local scale = frame:GetEffectiveScale() or 1
			local uiScale = UIParent:GetEffectiveScale() or 1
			local width = (UIParent:GetRight() or UIParent:GetWidth() or 0) * uiScale
			local height = (UIParent:GetTop() or UIParent:GetHeight() or 0) * uiScale
			local x, y = (left + right) / 2 * scale, (top + (type(bottom) == "number" and bottom or top)) / 2 * scale
			lost = width > 0 and height > 0 and (x < 0 or x > width or y < 0 or y > height)
		else
			lost = not Util.ValidPoints(Util.Points(frame))
		end
		if not lost then return end
		frame:ClearAllPoints()
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		if frame == rawget(_G, "CharacterFrame") then Util.SheetLog("rescue", true) end
	end)
end

-- The window out of sight, its last good place kept.
local function SendAway(frame)
	local points = Util.Points(frame)
	if Util.ValidPoints(points) then home[frame] = points end
	ours[frame] = true
	frame:SetAlpha(0)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", OFF_SCREEN, 0)
	ours[frame] = nil
end

-- Out of sight again when the game places it back on the screen (another window opened: the game's panels
-- are lined up again, this one with them, still clear but under your clicks). Next frame, never inside the
-- game's own placing, and once only (one timer waiting at most): the place the game has just given it is kept
-- for its return.
local function KeepOff(frame)
	if offWatched[frame] or not hooksecurefunc then return end
	offWatched[frame] = true
	local function Away(self)
		if not away[self] then return end
		-- (a protected window cannot be moved in a fight: done as it ends)
		if InCombatLockdown() and self.IsProtected and self:IsProtected() then
			return Util.AfterFight("off-screen " .. tostring(self), function() if offAsked[self] == nil then Away(self) end end)
		end
		SendAway(self)
	end
	hooksecurefunc(frame, "SetPoint", function(self)
		if ours[self] or not away[self] or offPending[self] then return end
		offPending[self] = true
		C_Timer.After(0, function()
			offPending[self] = nil
			Away(self)
		end)
	end)
end

function Util.HideOffScreen(frame, hidden)
	if not frame then return end
	-- (a protected window cannot be moved in a fight: done as it ends, as last asked)
	if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
		offAsked[frame] = hidden and true or false
		return Util.AfterFight(frame, function()
			offAsked[frame] = nil
			Util.HideOffScreen(frame, hidden)
		end)
	end
	offAsked[frame] = nil
	if hidden then
		KeepOff(frame)
		away[frame] = true
		SendAway(frame)
		Util.SheetLog("away")
	else
		-- (only a window Wanderer sent away: one another addon hides by its opacity, a bank under Bagnon, is left)
		local x = select(4, frame:GetPoint(1))
		if not (away[frame] or (type(x) == "number" and math.abs(x) > FAR)) then return end
		local kept = home[frame]
		away[frame], home[frame] = nil, nil
		frame:SetAlpha(1)
		-- (a place the game has just given it, not sent away yet: that one; else the last good one; else the game's own)
		if not Util.ValidPoints(Util.Points(frame)) then
			if Util.ValidPoints(kept) then
				ours[frame] = true
				frame:ClearAllPoints()
				for _, point in ipairs(kept) do frame:SetPoint(point[1], point[2], point[3], point[4], point[5]) end
				ours[frame] = nil
			else
				ours[frame] = true
				PutDefault(frame)
				ours[frame] = nil
			end
		end
		Util.SheetLog("back")
		Rescue(frame)
	end
end

-- A frame put out of sight by HideOffScreen or tucked away by GameWindowAway (still shown for the game, not for you).
local tucked = setmetatable({}, { __mode = "k" }) -- (frame -> its own parent, while it is kept under the shelf)
function Util.IsOffScreen(frame) return away[frame] == true or tucked[frame] ~= nil end

-- The game's window kept aside while Wanderer's own takes its place. The game opens its windows by itself and
-- tests them as it goes (IsShown, now and then IsVisible), so each way keeps it "open" for the game:
--   "tuck": under a hidden shelf BEFORE it opens: IsShown is true, IsVisible false, nothing drawn, no click,
--     no OnShow (so no game set-up), no OnHide when it closes (opts.close is called then). A window already
--     visible cannot be tucked (its OnHide would end the visit): it goes off-screen (HideOffScreen) until the
--     visit is over, then is tucked once it is hidden.
--   "event": the game's window never opens: opts.events are unregistered from it; given back, they are
--     registered again and opts.reopen(frame) opens what is waiting (if anything).
--   "offscreen" (default): HideOffScreen, the window open under our eyes but out of sight.
-- opts.method may be a function(frame) giving one of them (asked each time a window is put away), opts.close the
-- function that closes the game's side (CloseMerchant...), run when the game hides a tucked window. opts.plain: a
-- frame the game places and opens itself (the bags), tucked even while it is shown, never moved in a fight, never
-- put back on the screen by us.
-- Returns { Set(away), Away() }, one for each frame. NEVER writes a field of the game's frame (taint).
local shelf
local awayObjects = setmetatable({}, { __mode = "k" })
function Util.GameWindowAway(frame, opts)
	if type(frame) ~= "table" or not frame.IsShown then return nil end
	local known = awayObjects[frame]
	if known then
		for key, value in pairs(opts or {}) do
			if known.opts[key] == nil then known.opts[key] = value end
		end
		return known
	end
	local object = { opts = opts or {} }
	local how -- (how it is kept now: "tuck", "event", "offscreen" or nil)
	local wanted, closing = false, false
	awayObjects[frame] = object

	local function Locked()
		return InCombatLockdown() and (object.opts.plain or (frame.IsProtected and frame:IsProtected())) and true or false
	end

	local function Method()
		local method = object.opts.method
		if type(method) == "function" then method = Util.Safe(method, frame) end
		if method == "tuck" or method == "event" then return method end
		return "offscreen"
	end

	local function Visible() return frame.IsVisible and frame:IsVisible() and true or false end

	local function Tuck()
		if not shelf then
			shelf = CreateFrame("Frame", nil, UIParent)
			shelf:Hide()
		end
		tucked[frame] = frame:GetParent() or UIParent
		if not pcall(frame.SetParent, frame, shelf) then
			tucked[frame] = nil
			return false
		end
		how = "tuck"
		return true
	end

	local function Untuck()
		-- (a protected window cannot be moved to another parent in a fight: done as it ends)
		if Locked() then
			return Util.AfterFight(frame, function() if not wanted and how == "tuck" then Untuck() end end)
		end
		local parent = tucked[frame] or UIParent
		tucked[frame] = nil
		how = nil
		-- (its OnShow comes now, if it is open: the game sets it up as it would at its own opening)
		pcall(frame.SetParent, frame, parent)
		if not object.opts.plain then Rescue(frame) end
	end

	function object.Set(on)
		on = on and true or false
		wanted = on
		if not on then
			if how == "tuck" then
				Untuck()
			elseif how == "event" then
				how = nil
				-- (one open when it was put away: brought back, if it is Wanderer who sent it away)
				Util.HideOffScreen(frame, false)
				for _, event in ipairs(object.opts.events or {}) do pcall(frame.RegisterEvent, frame, event) end
				if object.opts.reopen then Util.Safe(object.opts.reopen, frame) end
			else
				how = nil
				Util.HideOffScreen(frame, false)
			end
			return
		end
		if how == "tuck" or how == "event" then return end
		local method = Method()
		if method == "event" then
			for _, event in ipairs(object.opts.events or {}) do pcall(frame.UnregisterEvent, frame, event) end
			how = "event"
			-- (already open: out of sight, never hidden, which would close the loot itself)
			if Visible() then Util.HideOffScreen(frame, true) end
			return
		end
		-- (kept off-screen while it was open, hidden since: the shelf now)
		if method == "tuck" and how == "offscreen" and not Visible() then
			Util.HideOffScreen(frame, false)
			how = nil
		end
		-- (open under our eyes, tucking it would end the game's side: off-screen until it is hidden)
		if method == "tuck" and how == nil and (object.opts.plain or not Visible()) then
			if Locked() then
				return Util.AfterFight(frame, function() if wanted and how == nil then object.Set(true) end end)
			end
			if Tuck() then return end
		end
		Util.HideOffScreen(frame, true)
		how = "offscreen"
	end

	function object.Away() return how ~= nil end
	function object.Tucked() return how == "tuck" end

	-- (hidden by the game while tucked: its OnHide never comes, the game's side is closed here; Escape is this)
	if hooksecurefunc then
		hooksecurefunc(frame, "Hide", function()
			if how ~= "tuck" or closing or not object.opts.close then return end
			closing = true
			Util.Safe(object.opts.close)
			closing = false
		end)
	end
	-- (the visit over, the window hidden after being kept off-screen: tucked from now on)
	if frame.HookScript then
		frame:HookScript("OnHide", function()
			if how ~= "offscreen" or not wanted or Method() ~= "tuck" then return end
			C_Timer.After(0, function() if wanted and how == "offscreen" then object.Set(true) end end)
		end)
	end
	return object
end

-- A piece of a frame by its key (nil when it has none, or not a frame's table).
function Util.Part(frame, key)
	local part = type(frame) == "table" and frame[key]
	return type(part) == "table" and part or nil
end

-- A link in the chat's box (never sent: the player sends it or not); false when no box opens.
function Util.ChatInsert(link)
	if type(link) ~= "string" or link == "" then return false end
	-- (the Chat module's answer line first, when it is the one being written in: the link lands once)
	local chat = rawget(_G, "WandererChat")
	if type(chat) == "table" and type(chat.Insert) == "function" and chat.Insert(link) then return true end
	-- (a controller writes in no chat line of the game's: who hears it is chosen on a card, PadHands.lua)
	if Util.UsingPad and Util.UsingPad() and ns.PadSay then return ns.PadSay(link) end
	local util = _G.ChatFrameUtil
	local insert = _G.ChatEdit_InsertLink or (util and util.InsertLink)
	if insert and insert(link) then return true end
	local open = _G.ChatFrame_OpenChat or (util and util.OpenChat)
	if not open then return false end
	open(link)
	return true
end

-- A private message begun to someone (their name, with their realm when they have one): the game's own way, or words
-- ready in the chat's line. Never sent: the player's own Enter does. False when no line opens.
function Util.Whisper(name, words)
	if type(name) ~= "string" or name == "" then return false end
	local util = _G.ChatFrameUtil or {}
	local tell = not words and (_G.ChatFrame_SendTell or util.SendTell)
	if tell then return (pcall(tell, name)) end
	local open = _G.ChatFrame_OpenChat or util.OpenChat
	if not open then return false end
	return (pcall(open, "/w " .. name .. " " .. (words or ""), _G.SELECTED_DOCK_FRAME or DEFAULT_CHAT_FRAME))
end

-- The last lines of a chat window (most of them), the oldest first: { { text, r, g, b } }, the hidden ones left out.
function Util.ChatLines(frame, most)
	local lines = {}
	if not (frame and frame.GetMessageInfo) then return lines end
	local count = Util.Clean(Util.Safe(frame.GetNumMessages, frame)) or 0
	for index = math.max(1, count - most + 1), count do
		local text, r, g, b = Util.Safe(frame.GetMessageInfo, frame, index)
		if type(text) == "string" and not Util.IsSecret(text) then
			lines[#lines + 1] = { text = text, r = Util.Clean(r), g = Util.Clean(g), b = Util.Clean(b) }
		end
	end
	return lines
end

-- A modified click on an item, a battle pet or a spell (link: its link, or an item's id), the game's way: Shift
-- links it in the chat, Ctrl tries it on (the game's own keys for both). True when such a click was handled: the
-- square or row it came from then does nothing else with it.
function Util.ItemClick(link)
	if not (IsModifiedClick and Util.Clean(Util.Safe(IsModifiedClick))) then return false end
	if type(link) == "number" then
		local _, made = Util.ItemInfo(link)
		link = made
	end
	if type(link) ~= "string" or link == "" then return false end
	-- (a spell: only linked, Shift; nothing to try on)
	if link:find("spell:", 1, true) or link:find("enchant:", 1, true) then
		if not Util.Clean(Util.Safe(IsModifiedClick, "CHATLINK")) then return false end
		Util.ChatInsert(link)
		return true
	end
	if not HandleModifiedItemClick then return false end
	-- (the game says whether it did something with it: else the click goes on to the row)
	return Util.Clean(Util.Safe(HandleModifiedItemClick, link)) == true
end

-- The quest log ------------------------------------------------------------------------------------------

-- Each quest of your log (the zones' headings left out): fn(id, info, index), info the game's table (its values cleaned
-- when read). The first answer of fn that is not nil nor false stops it, and is returned.
function Util.EachLogQuest(fn)
	local log = C_QuestLog
	if not log then return nil end
	for index = 1, tonumber(Util.Clean(Util.Safe(log.GetNumQuestLogEntries))) or 0 do
		local info = Util.Safe(log.GetInfo, index)
		local id = type(info) == "table" and not Util.Clean(info.isHeader) and Util.Clean(info.questID)
		local found = id and fn(id, info, index)
		if found then return found end
	end
	return nil
end

-- What a quest asks, as the game tells it: its kind ("raid", "dungeon", "pvp" or nil), whether it is elite (or for a
-- group), the players advised (nil: not told).
function Util.QuestTag(id)
	local Safe, Clean, log = Util.Safe, Util.Clean, C_QuestLog
	if not (id and log) then return nil, false, nil end
	local tagID, elite
	local info = Safe(log.GetQuestTagInfo, id)
	if type(info) == "table" then
		tagID, elite = Clean(info.tagID), Clean(info.isElite)
	elseif not log.GetQuestTagInfo then
		tagID = Clean((Safe(_G.GetQuestTagInfo, id)))
	end
	local consts = _G.Constants and _G.Constants.QuestConsts or {}
	local tags = _G.Enum and _G.Enum.QuestTag or {}
	local kind
	if tagID then
		if tagID == (consts.QUEST_INFO_RAID_ID or tags.Raid or 62) then kind = "raid"
		elseif tagID == (consts.QUEST_INFO_DUNGEON_ID or tags.Dungeon or 81) then kind = "dungeon"
		elseif tagID == (consts.QUEST_INFO_PVP_ID or tags.PvP or 41) then kind = "pvp"
		elseif tagID == (consts.QUEST_INFO_ELITE_ID or tags.Group or 1) then elite = true end
	end
	if Clean(Safe(log.IsEliteQuest, id)) then elite = true end
	return kind, elite and true or false, tonumber(Clean(Safe(log.GetSuggestedGroupSize, id)))
end

-- The same, short after its level, as Classic writes it: "+" elite or for a group ("[30+]"), "d" a dungeon ("[30d]"),
-- "r" a raid ("[60r]"); "" for none. group: the players advised, when known already.
function Util.TagMark(id, group)
	local kind, elite, advised = Util.QuestTag(id)
	if kind == "raid" then return "r" end
	if kind == "dungeon" then return "d" end
	return (elite or (tonumber(group) or advised or 0) > 1) and "+" or ""
end

-- A quest's link: the game's own when it gives one, else one made its way (title, level: when known).
function Util.QuestLink(id, title, level)
	local link = Util.Clean(Util.Safe(_G.GetQuestLink, id)) or Util.Clean(Util.Safe(C_QuestLog and C_QuestLog.GetQuestLink, id))
	if type(link) == "string" and link ~= "" then return link end
	return ("|cffffff00|Hquest:%d:%d|h[%s]|h|r"):format(id, tonumber(level) or -1, title or "?")
end

-- The game answers and acts for the quest selected in its log: this one selected for a moment, the one you had put
-- back after. act(log): what is asked meanwhile, its two answers returned; nil when it could not be selected.
function Util.WithSelectedQuest(id, act)
	local Safe, Clean, log = Util.Safe, Util.Clean, C_QuestLog
	if not (log and log.SetSelectedQuest) then return nil end
	-- (a game that cannot say which one was selected: this one selected, nothing to put back)
	local before = log.GetSelectedQuest and Clean(Safe(log.GetSelectedQuest))
	-- (the game's map open: its log's choice is left as it is, it would redraw the map's marks under our name)
	if before ~= id and Util.MapShown() then return nil end
	if before ~= id then Safe(log.SetSelectedQuest, id) end
	local one, two = act(log)
	if before ~= id and log.GetSelectedQuest then Safe(log.SetSelectedQuest, before or 0) end
	return one, two
end

-- What can be done with a quest of your log, wherever it is offered (the question before: Skin.AskAbandon): the items that go with it once abandoned (their names, or nil), it abandoned
-- (whether it was asked of the game).
function Util.AbandonItems(id)
	local items = Util.WithSelectedQuest(id, function(log)
		Util.Safe(log.SetAbandonQuest)
		return Util.Safe(log.GetAbandonQuestItems)
	end)
	local names = {}
	for _, item in ipairs(type(items) == "table" and items or {}) do
		item = Util.Clean(item)
		if item then names[#names + 1] = (Util.ItemLabel(item)) end
	end
	return names[1] and table.concat(names, ", ") or nil
end
function Util.AbandonQuest(id)
	return Util.WithSelectedQuest(id, function(log)
		return pcall(function()
			log.SetAbandonQuest()
			log.AbandonQuest()
		end)
	end) == true
end
-- (sharing one is the game's own log's alone on Forever: QuestLogPushQuest is refused to every addon, even on a click)

-- The game's own pieces -------------------------------------------------------------------------------------

-- Whether the game's Edit Mode is open.
function Util.EditModeOpen()
	local manager = _G.EditModeManagerFrame
	return type(manager) == "table" and Util.Clean(Util.Safe(manager.IsShown, manager)) and true or false
end

-- Its opening and its closing told (each its own function).
function Util.OnEditMode(opened, closed)
	local manager = _G.EditModeManagerFrame
	if type(manager) ~= "table" or not manager.HookScript then return end
	manager:HookScript("OnShow", function() opened() end)
	manager:HookScript("OnHide", function() (closed or opened)() end)
end

-- One physical pixel at this frame's scale.
function Util.Pixel(frame)
	local pixel = _G.PixelUtil
	local scale = Util.Clean(Util.Safe(frame.GetEffectiveScale, frame))
	if pixel and pixel.GetNearestPixelSize and type(scale) == "number" and scale > 0 then
		local size = Util.Clean(Util.Safe(pixel.GetNearestPixelSize, 1, scale, 1))
		if type(size) == "number" and size > 0 then return size end
	end
	return 1
end

-- The chat window of this name, shown or docked (its index).
function Util.ChatWindowIndex(name)
	if not GetChatWindowInfo then return end
	for index = 1, NUM_CHAT_WINDOWS or 10 do
		local existing, _, _, _, _, _, shown, _, docked = GetChatWindowInfo(index)
		if Util.Clean(existing) == name and (shown or docked) then return index end
	end
end

-- The game's messages (its texts' names, the counted ones first: the plain one would take the count) as patterns for
-- Util.ReadLoot.
function Util.LootPatterns(...)
	local list = {}
	for index = 1, select("#", ...) do
		local format = _G[(select(index, ...))]
		local pattern = Util.FormatPattern(format)
		if pattern then list[#list + 1] = { pattern = pattern, counted = format:find("%%d") ~= nil } end
	end
	return list
end

-- What a message says: the link it carries and its count, or nil (not one of these messages).
function Util.ReadLoot(text, patterns)
	for _, known in ipairs(patterns) do
		local link, count = text:match(known.pattern)
		if link then return link, known.counted and tonumber(count) or 1 end
	end
end

-- The amount the game's words say ("You loot 1 Gold, 2 Silver, 3 Copper", "Your share of the loot is..."), in
-- copper; nil when they name no coin (words of another client).
function Util.SaidMoney(text)
	text = Util.Clean(text)
	if type(text) ~= "string" then return nil end
	local total, found = 0, false
	for _, coin in ipairs({ { "GOLD_AMOUNT", 10000 }, { "SILVER_AMOUNT", 100 }, { "COPPER_AMOUNT", 1 } }) do
		local pattern = Util.FormatPattern(_G[coin[1]])
		local count = pattern and tonumber(text:match(pattern:sub(2, -2)))
		if count then total, found = total + count * coin[2], true end
	end
	return found and total > 0 and total or nil
end

-- A talent tree's size in squares: the columns of each branch and the rows of the tallest.
function Util.TreeSpan(nodes)
	local columns, tiers = { 0, 0, 0 }, 0
	for _, node in ipairs(nodes) do
		columns[node.branch] = math.max(columns[node.branch], node.column)
		tiers = math.max(tiers, node.tier)
	end
	return columns, tiers
end

-- Another Wanderer addon's public table by its global ("WandererMaps"), when it is there and switched on; else nil.
function Util.Sister(name)
	local found = rawget(_G, name)
	if type(found) ~= "table" or type(found.IsOn) == "function" and not found.IsOn() then return nil end
	return found
end

-- Data written as text (nothing to read at login), made into its table; nil when it cannot be.
function Util.ReadSource(source)
	local compile = loadstring or load
	local made = type(source) == "string" and compile and compile(source)
	if not made then return nil end
	local ok, value = pcall(made)
	return ok and type(value) == "table" and value or nil
end

-- Traces and readings ---------------------------------------------------------------------------------------

-- What a value is, in words, for a reading written down: a hidden one is said "<secret>".
function Util.Word(value)
	if Util.IsSecret(value) then return "<secret>" end
	if value == nil then return "nil" end
	if type(value) == "number" then return (("%.3f"):format(value):gsub("%.?0+$", "")) end
	if type(value) == "table" then return "<table>" end
	return tostring(value)
end
function Util.Words(...)
	local out = {}
	for index = 1, select("#", ...) do out[#out + 1] = Util.Word((select(index, ...))) end
	return table.concat(out, ", ")
end

-- A function writing its lines in the saved data (WandererDB[key], the last 150), to be read outside the game.
function Util.TraceTo(key)
	return function(text, ...)
		if type(WandererDB) ~= "table" then return end
		local trace = WandererDB[key]
		if type(trace) ~= "table" then trace = {} WandererDB[key] = trace end
		local ok, line = pcall(string.format, text, ...)
		trace[#trace + 1] = string.format("%s %.1f %s", date and date("%H:%M:%S") or "", GetTime(), ok and line or text)
		while #trace > 150 do table.remove(trace, 1) end
	end
end

-- A menu of the game's (MenuUtil) at a frame; false when the game has none. With a controller, a card of ours (Pad.lua).
-- followOwner: closed with its owner (a list whose window closes under its open menu; the controller's card always
-- is); without it, the menu stays when its owner goes (a toast's, a pin's).
local openMenu = {} -- the last menu opened here to follow its owner: menu, owner
local menuHooked = setmetatable({}, { __mode = "k" }) -- owner -> true once its OnHide is watched
local function CloseWithOwner(owner)
	if openMenu.owner ~= owner then return end
	local menu = openMenu.menu
	openMenu.menu, openMenu.owner = nil, nil
	if type(menu) ~= "table" or Util.IsSecret(menu) then return end
	if not (menu.IsShown and Util.Clean(Util.Safe(menu.IsShown, menu))) then return end
	-- (the game's frame given to another menu meanwhile: never closed for ours)
	local region = menu.GetOwnerRegion and Util.Safe(menu.GetOwnerRegion, menu)
	if region ~= nil and region ~= owner then return end
	if menu.Close then pcall(menu.Close, menu) else pcall(menu.Hide, menu) end
end
function Util.Menu(owner, build, followOwner)
	if ns.Pad and ns.Pad.On() then return ns.Pad.Menu(owner, build) end
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return false end
	local menu = MenuUtil.CreateContextMenu(owner, build)
	openMenu.menu, openMenu.owner = nil, nil
	if followOwner and type(owner) == "table" and type(menu) == "table" then
		openMenu.menu, openMenu.owner = menu, owner
		if not menuHooked[owner] and owner.HookScript then
			menuHooked[owner] = true
			owner:HookScript("OnHide", CloseWithOwner)
		end
	end
	return true
end

-- Pieces shared by the family: one of each, never a copy in an addon --------------------------------------

-- The half of a key press the game acts on (its setting ActionButtonUseKeyDown): true for the press, false the release.
function Util.UseKeyDown()
	local value = Util.Safe(GetCVar, "ActionButtonUseKeyDown")
	return value == true or value == 1 or value == "1"
end

-- The places of a character's gear, named as the game names them (0 ammo to 19 tabard).
Util.SLOT_WORDS = { [0] = "AMMOSLOT", [1] = "HEADSLOT", [2] = "NECKSLOT", [3] = "SHOULDERSLOT", [4] = "SHIRTSLOT", [5] = "CHESTSLOT",
	[6] = "WAISTSLOT", [7] = "LEGSSLOT", [8] = "FEETSLOT", [9] = "WRISTSLOT", [10] = "HANDSSLOT", [11] = "FINGER0SLOT", [12] = "FINGER1SLOT",
	[13] = "TRINKET0SLOT", [14] = "TRINKET1SLOT", [15] = "BACKSLOT", [16] = "MAINHANDSLOT", [17] = "SECONDARYHANDSLOT", [18] = "RANGEDSLOT",
	[19] = "TABARDSLOT" }
-- (only: nil when the game has no word for it, else its number)
function Util.SlotName(slot, only)
	local word = Util.SLOT_WORDS[slot] and _G[Util.SLOT_WORDS[slot]]
	if type(word) == "string" and word ~= "" then return word end
	return not only and tostring(slot) or nil
end

-- What a unit wears: { slot -> link } (yourself at once; another player only once the game inspected them).
function Util.WornLinks(unit)
	local out = {}
	for slot = 1, 19 do out[slot] = Util.Clean(Util.Safe(GetInventoryItemLink, unit or "player", slot)) end
	return out
end

-- The unit the game sees for a player, by name ("Name" or "Name-Realm") or guid: yourself, your target, focus, mouse,
-- your group, a nameplate (opts.group: your group alone). nil when the game does not see them.
local seenAt, seenGuids -- (guid -> unit, read once a frame: a long list asks for many)
local function UnitOfGuid(guid)
	local now = GetTime()
	if seenAt ~= now then
		seenAt, seenGuids = now, {}
		local function Note(unit, visible)
			local found = Util.Clean(Util.Safe(UnitIsPlayer, unit)) and Util.Clean(Util.Safe(UnitGUID, unit))
			if found and not seenGuids[found] and (not visible or Util.Clean(Util.Safe(UnitIsVisible, unit))) then seenGuids[found] = unit end
		end
		Note("player")
		local raid = Util.Clean(Util.Safe(IsInRaid))
		local count = tonumber(Util.Clean(Util.Safe(GetNumGroupMembers))) or 0
		for index = 1, raid and count or 4 do Note((raid and "raid" or "party") .. index) end
		for _, unit in ipairs({ "target", "focus", "mouseover" }) do Note(unit, true) end
		for index = 1, 40 do Note("nameplate" .. index) end
	end
	local unit = seenGuids[guid]
	if unit and Util.Clean(Util.Safe(UnitGUID, unit)) == guid then return unit end
	-- (the target, focus and mouse change within a frame: those three asked again, never the whole list)
	for _, live in ipairs({ "target", "focus", "mouseover" }) do
		if Util.Clean(Util.Safe(UnitGUID, live)) == guid and Util.Clean(Util.Safe(UnitIsPlayer, live))
			and Util.Clean(Util.Safe(UnitIsVisible, live)) then return live end
	end
	return nil
end

function Util.UnitOf(who, opts)
	if type(who) ~= "string" or who == "" then return nil end
	opts = opts or {}
	if who:find("^Player%-") and not opts.group then return UnitOfGuid(who) end
	local short = who:match("^([^%-]+)") or who
	local isGuid = who:find("^Player%-") ~= nil
	local function Same(unit)
		if not Util.Clean(Util.Safe(UnitIsPlayer, unit)) then return false end
		if isGuid then return Util.Clean(Util.Safe(UnitGUID, unit)) == who end
		local name, realm = Util.Safe(UnitName, unit)
		name, realm = Util.Clean(name), Util.Clean(realm)
		return name ~= nil and (name == who or name == short or (realm and realm ~= "" and (name .. "-" .. realm) == who))
	end
	if Same("player") then return "player" end
	local raid = Util.Clean(Util.Safe(IsInRaid))
	local count = tonumber(Util.Clean(Util.Safe(GetNumGroupMembers))) or 0
	for index = 1, raid and count or 4 do
		local unit = (raid and "raid" or "party") .. index
		if Same(unit) then return unit end
	end
	if opts.group then return nil end
	for _, unit in ipairs({ "target", "focus", "mouseover" }) do
		if Same(unit) and Util.Clean(Util.Safe(UnitIsVisible, unit)) then return unit end
	end
	for index = 1, 40 do
		local unit = "nameplate" .. index
		if Same(unit) then return unit end
	end
	return nil
end

-- A player in your group (by name or guid): the game's own answer for a name (a raid gives an index), else the units.
function Util.InGroup(who)
	if type(who) == "string" and not who:find("^Player%-") then
		if Util.Clean(Util.Safe(rawget(_G, "UnitInParty"), who)) or Util.Clean(Util.Safe(rawget(_G, "UnitInRaid"), who)) then return true end
	end
	return Util.UnitOf(who, { group = true }) ~= nil
end

-- A player's class from their guid (the game's word, "MAGE"), or nil.
function Util.ClassOfGuid(guid)
	if type(guid) ~= "string" then return nil end
	local _, class = Util.Safe(rawget(_G, "GetPlayerInfoByGUID"), guid)
	class = Util.Clean(class)
	return type(class) == "string" and class or nil
end

-- A class's colour (r, g, b), else the role given (fallback, "text" unless said) from the kit's colours.
function Util.ClassRGB(class, fallback)
	local r, g, b = Util.ClassColor(class)
	if r then return r, g, b end
	return ns.Skin.RGB(fallback or "text")
end

-- A player's name without their realm ("Name-Realm": "Name"), nil when it is no name.
function Util.ShortName(full)
	full = Util.Clean(full)
	return type(full) == "string" and (full:match("^([^%-]+)") or full) or nil
end

-- A name in its class's colour ("Name-Realm": the name alone, unless whole: a player of another realm said with it),
-- as every window of the family writes it.
function Util.ClassName(name, class, whole)
	name = whole and type(name) == "string" and name or Util.ShortName(name) or "?"
	local r, g, b = Util.ClassColor(class)
	return r and Util.Colorize(name, r, g, b) or name
end

-- Your guild as the game tells it: one table per member { index, full, name, guid, rank, rankIndex, level, className,
-- class, zone, note, officerNote, online, mobile, status, hours (since last seen: 0 online, nil unknown) }, and whether
-- the read is complete (no secret value on the way).
function Util.GuildRoster()
	local out, complete = {}, true
	if not Util.Clean(Util.Safe(IsInGuild)) then return out, false end
	local function Text(value) value = Util.Clean(value) return type(value) == "string" and value or "" end
	local total = tonumber(Util.Clean(Util.Safe(GetNumGuildMembers))) or 0
	for index = 1, total do
		local full, rank, rankAt, level, className, zone, note, officerNote, online, status, class, _, _, mobile, _, _, guid =
			Util.Safe(GetGuildRosterInfo, index)
		full = Util.Clean(full)
		if type(full) == "string" and full ~= "" then
			local here = Util.Clean(online) and true or false
			local member = { index = index, full = full, name = Util.ShortName(full), guid = Util.Clean(guid), rank = Text(rank),
				rankIndex = tonumber(Util.Clean(rankAt)), level = tonumber(Util.Clean(level)), className = Text(className), class = Util.Clean(class),
				zone = Text(zone), note = Text(note), officerNote = Text(officerNote), online = here, mobile = Util.Clean(mobile) and true or false,
				status = tonumber(Util.Clean(status)) or 0 }
			if not (member.rankIndex and member.level and member.class) then complete = false end
			member.rankIndex, member.level = member.rankIndex or 99, member.level or 0
			if here then member.hours = 0
			else
				local years, months, days, hours = Util.Safe(GetGuildRosterLastOnline, index)
				years, months, days, hours = tonumber(Util.Clean(years)), tonumber(Util.Clean(months)), tonumber(Util.Clean(days)), tonumber(Util.Clean(hours))
				if years or months or days or hours then member.hours = (((years or 0) * 365 + (months or 0) * 30 + (days or 0)) * 24) + (hours or 0) end
			end
			out[#out + 1] = member
		else
			complete = false
		end
	end
	return out, complete and total > 0
end

-- The roster asked again of the server (the game answers with GUILD_ROSTER_UPDATE): the whole family through here, at
-- most once in five seconds; asked again sooner: asked once when the five seconds are over (nothing lost).
local ROSTER_GAP, rosterAt, rosterLater = 5, -math.huge, false
function Util.AskGuildRoster()
	local now = GetTime()
	if now - rosterAt < ROSTER_GAP then
		if not rosterLater and C_Timer then
			rosterLater = true
			C_Timer.After(ROSTER_GAP - (now - rosterAt), function()
				rosterLater = false
				Util.AskGuildRoster()
			end)
		end
		return
	end
	rosterAt = now
	if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) elseif rawget(_G, "GuildRoster") then pcall(_G.GuildRoster) end
end

-- A spell's name and icon (the newer calls, else the old one).
function Util.SpellName(id)
	if not id then return nil end
	local name = C_Spell and C_Spell.GetSpellName and Util.Clean(Util.Safe(C_Spell.GetSpellName, id))
	return name or Util.Clean((Util.Safe(rawget(_G, "GetSpellInfo"), id)))
end
function Util.SpellIcon(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellTexture then return Util.Clean(Util.Safe(C_Spell.GetSpellTexture, id)) end
	return Util.Clean((select(3, Util.Safe(rawget(_G, "GetSpellInfo"), id))))
end

-- Whether you know a spell (that rank of it). (the three checks named, no list made per call: some ask for every rank
-- every second)
function Util.SpellKnown(id)
	if not id then return false end
	if Util.Clean(Util.Safe(_G.IsPlayerSpell, id)) or Util.Clean(Util.Safe(_G.IsSpellKnown, id)) then return true end
	return Util.Clean(Util.Safe(C_SpellBook and C_SpellBook.IsSpellKnown, id)) and true or false
end

-- The web addresses of a text (https://..., www...., discord.gg/...), in order.
local ADDRESS_PATTERNS = { "https?://[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+", "www%.[%w%-%.]+[%w%-%._~:/%?#%%=&]*", "discord%.gg/[%w%-]+",
	"discord%.com/invite/[%w%-]+" }
function Util.FindAddresses(text)
	local found = {}
	if type(text) ~= "string" then return found end
	for _, pattern in ipairs(ADDRESS_PATTERNS) do
		for at, address in text:gmatch("()(" .. pattern .. ")") do
			address = address:gsub("[%.,;:!%?%)'\"]+$", "")
			local taken = false
			for _, known in ipairs(found) do if known.at <= at and at < known.at + #known.address then taken = true end end
			if not taken then found[#found + 1] = { at = at, address = address } end
		end
	end
	table.sort(found, function(a, b) return a.at < b.at end)
	local out = {}
	for _, item in ipairs(found) do out[#out + 1] = item.address end
	return out
end

-- Seconds as a clock: "1:02:03", "2:03".
function Util.Clock(seconds)
	seconds = math.max(0, math.floor(tonumber(seconds) or 0))
	local hours, minutes, rest = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
	if hours > 0 then return ("%d:%02d:%02d"):format(hours, minutes, rest) end
	return ("%d:%02d"):format(minutes, rest)
end

-- A table kept inside another (made when missing or not a table): Util.Sub(db, "notes").
function Util.Sub(parent, key)
	if type(parent[key]) ~= "table" then parent[key] = {} end
	return parent[key]
end

-- A frame that listens to a list of events, or no longer (on false): one the client does not know is passed over.
function Util.Hear(frame, events, on)
	local call = on == false and frame.UnregisterEvent or frame.RegisterEvent
	for _, event in ipairs(events) do pcall(call, frame, event) end
end

-- Other addons ---------------------------------------------------------------------------------------------

-- What an addon says of itself (its .toc: "Version", "Title", "IconTexture"...), nil when it is not there.
function Util.AddonMeta(addon, field)
	local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
	return addon and Util.Clean(Util.Safe(get, addon, field)) or nil
end
-- A module's icon: its own, else the one of its module (turned off), else nil.
function Util.ModuleIcon(addon)
	local icon = Util.AddonMeta(addon, "IconTexture")
	for _, offer in ipairs(not icon and ns.MODULES or {}) do
		if offer.addon == addon then return offer.icon end
	end
	return icon
end

-- A library other addons brought (LibStub's), nil when it is not there: check the methods you call.
function Util.Library(name)
	local stub = _G.LibStub
	if type(stub) ~= "table" and type(stub) ~= "function" then return nil end
	local ok, lib = pcall(stub, name, true)
	return ok and type(lib) == "table" and lib or nil
end

-- Addon messages on one prefix (nothing in any chat): channel:Send(text, "GUILD" | "WHISPER" | "PARTY" | "RAID", target)
-- cuts long texts in pieces, sends them slowly (a few at once, then one every opts.every seconds; opts.pause(): waits,
-- in a fight or an instance unless said), and channel:On(fn(sender, text, chatType)) hears whole texts put together
-- again. A sender is the game's own word for who sent it (nobody can send in another's name). A text already waiting
-- for the same place is not queued twice; with a key (channel:Send(text, chatType, target, key)), a newer text takes the
-- place of an older one of the same key not begun yet (a fight or an instance long: one hello, not twenty).
function Util.AddonChannel(prefix, opts)
	opts = opts or {}
	local CHUNK, EVERY, BURST = opts.chunk or 230, opts.every or 1.2, opts.burst or 3
	local queue, listeners, pieces = {}, {}, {}
	local sent, waited = 0, 0
	local channel = { queue = queue }
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then Util.Safe(C_ChatInfo.RegisterAddonMessagePrefix, prefix) end
	local function Paused()
		if opts.pause then return opts.pause() end
		if InCombatLockdown() then return true end
		return Util.Clean(Util.Safe(IsInInstance)) and true or false
	end
	local frame = CreateFrame("Frame")
	function channel:Send(text, chatType, target, key)
		if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or type(text) ~= "string" then return end
		local place = tostring(chatType) .. "|" .. tostring(target)
		-- (whole texts waiting, not begun: their first piece still in the queue)
		local waiting = {}
		for _, item in ipairs(queue) do if item.first then waiting[item.id] = true end end
		for _, item in ipairs(queue) do
			if item.first and item.place == place and item.text == text then return end
		end
		if key then
			for index = #queue, 1, -1 do
				local item = queue[index]
				if item.key == key and item.place == place and waiting[item.id] then table.remove(queue, index) end
			end
		end
		local id = tostring(math.random(100, 999))
		local count = math.max(1, math.ceil(#text / CHUNK))
		for index = 1, count do
			queue[#queue + 1] = { id .. "|" .. index .. "/" .. count .. "|" .. text:sub((index - 1) * CHUNK + 1, index * CHUNK), chatType, target,
				id = id, first = index == 1 or nil, place = place, text = index == 1 and text or nil, key = key }
		end
		-- (the sending wakes; asleep, it sends at once)
		if not frame:IsShown() then waited, sent = EVERY, 0 frame:Show() end
	end
	function channel:On(fn) listeners[#listeners + 1] = fn end
	frame:SetScript("OnUpdate", function(self, elapsed)
		waited = waited + elapsed
		-- (nothing to send: asleep until the next text)
		if not queue[1] then self:Hide() return end
		if Paused() then return end
		if sent >= BURST and waited < EVERY then return end
		if waited >= EVERY then sent = 0 end
		waited, sent = 0, sent + 1
		local item = table.remove(queue, 1)
		Util.Safe(C_ChatInfo.SendAddonMessage, prefix, item[1], item[2], item[3])
	end)
	pcall(frame.RegisterEvent, frame, "CHAT_MSG_ADDON")
	frame:SetScript("OnEvent", function(_, _, got, text, chatType, sender)
		got, text, chatType, sender = Util.Clean(got), Util.Clean(text), Util.Clean(chatType), Util.Clean(sender)
		if got ~= prefix or type(text) ~= "string" or type(sender) ~= "string" then return end
		local id, index, count, body = text:match("^(%d+)|(%d+)/(%d+)|(.*)$")
		index, count = tonumber(index), tonumber(count)
		if not (id and index and count) or #id > 8 or count > 60 or index < 1 or index > count then return end
		-- (what one sender left unfinished: let go after a minute, and never more than a few messages waiting)
		local now, mine = GetTime(), pieces[sender] or {}
		pieces[sender] = mine
		local waiting = 0
		for key, old in pairs(mine) do
			if now - old.at > 60 then mine[key] = nil else waiting = waiting + 1 end
		end
		if not mine[id] and waiting >= 8 then return end
		local parts = mine[id] or { got = 0, at = now }
		mine[id] = parts
		if not parts[index] then parts[index], parts.got = body, parts.got + 1 end
		if parts.got < count then return end
		pieces[sender][id] = nil
		local whole = table.concat(parts, "", 1, count)
		for _, fn in ipairs(listeners) do pcall(fn, sender, whole, chatType) end
	end)
	return channel
end
