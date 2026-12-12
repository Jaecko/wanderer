local _, ns = ...

-- Sparkles: the herb or the vein you come near (of your own gathering trades) shows the game's own gathering icon over it (grey when
-- your skill is too low), and quest objects too when asked; never the chairs, the mailboxes and the rest.
-- The herb or the vein also glints the way quest objects sparkle (asked for: the game keeps its own sparkle
-- for quest objects): a few small stars twinkling in turn over it. The icon is the game's, the one its interact key gives world objects. The
-- game shows it on every object or none; Wanderer opens it only over the ones asked for, and lets the game
-- look a little farther ahead. Needs the game's interact key, turned on while asked for. The player's own
-- values are kept and given back when it is off, at logout, or when another addon does this job.
-- Out of a fight only: the game locks these settings in one.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local SOFT = "softinteract"
local POLL = 0.25 -- seconds between two looks at the interaction target (some games never say it changed)

-- Held while on, with the value wanted: the game looks for objects as far as it allows, not only within
-- your reach. The range asks for more than the game may keep: whatever it keeps is its farthest.
-- The arc: anywhere on the screen, not only straight ahead (the game then takes the best placed: near the middle
-- and near you), so a far herb is found without aiming at it.
local HELD = { SoftTargetInteractRange = "100", SoftTargetInteractOnlyInRange = "0", SoftTargetInteractArc = "2" }
local RANGE_FALLBACK = "40" -- (a game refusing the farthest asked outright keeps this one)
-- The icon over world objects, and their nameplate that carries it: open only over a chosen object.
local GATES = { "SoftTargetIconGameObject", "SoftTargetNameplateInteract" }

-- The cursor the game gives an object tells what it is (a file, a path or an atlas name).
local CURSORS = { GatherHerbs = "herb", Mine = "ore", UnableGatherHerbs = "herb", UnableMine = "ore" }
local UNABLE = { UnableGatherHerbs = true, UnableMine = true } -- (grey: your skill too low)
local WORDS = { { "herb", "herb" }, { "gather", "herb" }, { "mine", "ore" }, { "mining", "ore" } }

local cursorIds -- file id -> kind, read once
local probe -- a hidden texture the object's cursor is written on
local gate -- true or false as last written, nil: not known
local pending = false -- a change waiting for the end of the fight
local lastGuid, poller
local glints -- the stars, made the first time they are wanted
local glintWanted, glintUnable = false, false -- an herb or a vein in front of you, and too hard for you
local keyRefused = false -- the interact key turned off by you since Wanderer turned it on

-- What this character asked for (nil settings: off).
local function Settings()
	local db = ns.db
	local own = db and db.sparkles
	if not (db and db.enabled and type(own) == "table") then return nil end
	if not (own.nodes or own.questObjects) then return nil end
	return own
end

-- Another addon doing it (their own sparkles over the same settings, Compat.lua): left to it.
local function LeftToOthers()
	return ns.Yields ~= nil and ns.Yields("nodeSparkle") ~= nil
end

local function Active()
	return Settings() ~= nil and not LeftToOthers()
end

local function Read(name) return Clean(Safe(GetCVar, name)) end

-- Written only when it changes (every write wakes the game's own watchers).
local function Write(name, value)
	local current = Read(name)
	if current == nil or current == value then return end
	ns.WriteCVar(name, value)
end

-- The player's own values, kept for the whole account (the settings are the game's, not a character's);
-- still there after a crash: given back at the next login.
local function Originals()
	ns.root.sparkleCvars = type(ns.root.sparkleCvars) == "table" and ns.root.sparkleCvars or {}
	return ns.root.sparkleCvars
end

local Same = U.SameValue

-- A held setting changed by you since Wanderer wrote it (the game's options): your value is the one given back.
local function Adopt(name)
	local written, originals = ns.root.sparkleWritten, ns.root.sparkleCvars
	if type(written) ~= "table" or type(originals) ~= "table" or written[name] == nil then return end
	local now = Read(name)
	if now ~= nil and not Same(now, written[name]) then
		originals[name] = now
		written[name] = nil
	end
end

-- Written by Wanderer, remembered (to know a change of yours from its own).
local function HoldWrite(name, value)
	Adopt(name)
	Write(name, value)
	ns.root.sparkleWritten = type(ns.root.sparkleWritten) == "table" and ns.root.sparkleWritten or {}
	ns.root.sparkleWritten[name] = Read(name)
end

-- The interact key, without which there is no interaction target: 0 off, 1 gamepad only (the game's
-- default, nothing for a keyboard), 2 keyboard, 3 both. Turned off by you meanwhile: left so.
local KEY = "SoftTargetInteract"
local function HoldKey(originals)
	local now = tonumber(Read(KEY))
	if not now or now >= 2 then return end
	local written = ns.root.sparkleWritten
	if type(written) == "table" and written[KEY] ~= nil then
		keyRefused = true
		originals[KEY], written[KEY] = nil, nil
	end
	if keyRefused then return end
	if originals[KEY] == nil then originals[KEY] = Read(KEY) end
	HoldWrite(KEY, "3")
end

local function Hold()
	local originals = Originals()
	HoldKey(originals)
	for name, value in pairs(HELD) do
		local own = Read(name)
		if own ~= nil then
			if originals[name] == nil then originals[name] = own end
			HoldWrite(name, value)
			if name == "SoftTargetInteractRange" and (tonumber(Read(name)) or 0) < tonumber(RANGE_FALLBACK) then
				HoldWrite(name, RANGE_FALLBACK)
			end
		end
	end
	for _, name in ipairs(GATES) do
		if originals[name] == nil then originals[name] = Read(name) or false end
		Adopt(name)
	end
end

local function Release()
	gate = nil
	-- (locked in a fight: kept, given back at the next chance)
	if InCombatLockdown() then return end
	local originals = ns.root and ns.root.sparkleCvars
	if type(originals) ~= "table" then return end
	for name in pairs(originals) do
		Adopt(name)
		local value = originals[name]
		if value ~= false then Write(name, value) end
	end
	ns.root.sparkleCvars, ns.root.sparkleWritten = nil, nil
end

-- The icon over the interaction target, or not. A player who has them on everywhere keeps them so.
local function SetGate(open)
	if open == gate or InCombatLockdown() then return end
	local originals = ns.root and ns.root.sparkleCvars
	if type(originals) ~= "table" then return end
	gate = open
	for _, name in ipairs(GATES) do
		Adopt(name)
		local own = originals[name]
		if own and own ~= "0" then
			HoldWrite(name, own)
		elseif own ~= false then
			HoldWrite(name, open and "1" or "0")
		end
	end
end

-- Kind of the object from its cursor ("herb", "ore", or nil).
local function KnownCursors()
	if cursorIds then return cursorIds end
	cursorIds = {}
	if GetFileIDFromPath then
		for file, kind in pairs(CURSORS) do
			local id = Clean(Safe(GetFileIDFromPath, "Interface\\Cursor\\" .. file))
			if type(id) == "number" then cursorIds[id] = { kind = kind, unable = UNABLE[file] or false } end
		end
	end
	return cursorIds
end

local function KindOfWords(text)
	if type(text) ~= "string" then return nil end
	text = text:lower()
	for _, pair in ipairs(WORDS) do
		if text:find(pair[1], 1, true) then return pair[2] end
	end
	return nil
end

local function CursorKind(unit)
	if not SetUnitCursorTexture then return nil end
	if not probe then
		probe = UIParent:CreateTexture(nil, "BACKGROUND")
		probe:Hide()
	end
	if not Safe(SetUnitCursorTexture, probe, unit, nil, true) then return nil end
	local texture = Clean(Safe(probe.GetTexture, probe))
	local known = type(texture) == "number" and KnownCursors()[texture]
	if known then return known.kind, known.unable end
	local name = type(texture) == "string" and texture or probe.GetAtlas and Clean(Safe(probe.GetAtlas, probe))
	local kind = KindOfWords(texture) or KindOfWords(name)
	return kind, kind ~= nil and type(name) == "string" and name:lower():find("unable", 1, true) ~= nil
end

local QUEST_LINE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.QuestObjective

-- An object one of your quests asks for.
local function ForQuest(unit)
	if C_QuestLog and Clean(Safe(C_QuestLog.UnitIsRelatedToActiveQuest, unit)) == true then return true end
	if not (QUEST_LINE and C_TooltipInfo and C_TooltipInfo.GetUnit) then return false end
	local data = Clean(Safe(C_TooltipInfo.GetUnit, unit))
	for _, line in ipairs(type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
		if Clean(line.type) == QUEST_LINE then return true end
	end
	return false
end

-- The gathering trades you have: an herb is yours with Herbalism, a vein with Mining (never the others').
local TRADES = { [182] = "herb", [186] = "ore" }
local function YourTrades()
	local yours = {}
	for _, trade in ipairs(U.Professions and U.Professions() or {}) do
		local kind = TRADES[tonumber(trade.line)]
		if kind then yours[kind] = true end
	end
	return yours
end

-- What the interaction target is: "node" (an herb, a vein of your trades; true after it: out of reach or too
-- hard for your skill), "quest", or nil (anything else, a node of a trade you don't have too).
function ns.SparkleKind(unit)
	unit = unit or SOFT
	if Clean(Safe(UnitIsGameObject, unit)) ~= true then return nil end
	local kind, unable = CursorKind(unit)
	if kind then
		if YourTrades()[kind] then return "node", unable == true end
		return nil
	end
	if ForQuest(unit) then return "quest" end
	return nil
end

-- The glints: four-point stars like the game's sparkle on quest objects,
-- each lighting up and fading in turn, never all at once.
local STAR = "Interface\\Cooldown\\star4"
local SPOTS = { -- x, y, delay, size
	{ -28, 8, 0, 30 }, { 20, 26, 0.3, 26 }, { 30, -8, 0.6, 32 }, { -10, -22, 0.9, 28 }, { 4, 38, 1.2, 24 },
	{ -34, -14, 1.5, 22 }, { 14, 2, 0.15, 36 }, { 36, 14, 1.05, 22 }, { -18, 30, 0.75, 24 }, { 22, -26, 1.35, 26 },
}
-- Gold-orange like the game's quest sparkle, always: the game gives an object out of your reach the same
-- "unable" cursor as one beyond your skill, so the glints only dim a little then (the game's icon says which).
local GOLD, FAR = { 1, 0.72, 0.22 }, 0.7
local GLINT_DROP = -22 -- below the plate the game gives the object: on the object itself

local function MakeGlints()
	if glints then return glints end
	glints = CreateFrame("Frame", nil, UIParent)
	glints:SetSize(100, 100)
	glints:SetFrameStrata("BACKGROUND")
	glints:EnableMouse(false)
	glints:Hide()
	glints.stars = {}
	for _, spot in ipairs(SPOTS) do
		local star = glints:CreateTexture(nil, "ARTWORK")
		star:SetTexture(STAR)
		if star.SetBlendMode then star:SetBlendMode("ADD") end
		star:SetSize(spot[4], spot[4])
		star:SetPoint("CENTER", glints, "CENTER", spot[1], spot[2])
		star:SetAlpha(0)
		local twinkle = star:CreateAnimationGroup()
		twinkle:SetLooping("REPEAT")
		local light = twinkle:CreateAnimation("Alpha")
		light:SetFromAlpha(0)
		light:SetToAlpha(1)
		light:SetDuration(0.35)
		light:SetStartDelay(spot[3])
		light:SetOrder(1)
		local grow = twinkle:CreateAnimation("Scale")
		grow:SetScaleFrom(0.4, 0.4)
		grow:SetScaleTo(1.2, 1.2)
		grow:SetDuration(0.35)
		grow:SetStartDelay(spot[3])
		grow:SetOrder(1)
		local fade = twinkle:CreateAnimation("Alpha")
		fade:SetFromAlpha(1)
		fade:SetToAlpha(0)
		fade:SetDuration(0.5)
		fade:SetOrder(2)
		star.twinkle = twinkle
		glints.stars[#glints.stars + 1] = star
	end
	return glints
end

-- The plate the game gives the interaction target (the icon sits on it).
local function SoftPlate()
	if not C_NamePlate then return nil end
	local plate = Safe(C_NamePlate.GetNamePlateForUnit, SOFT)
	if plate then return plate end
	for _, candidate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
		local token = type(candidate) == "table" and candidate.namePlateUnitToken
		if token and Clean(Safe(UnitIsUnit, token, SOFT)) == true then return candidate end
	end
	return nil
end

local function HideGlints()
	if not (glints and glints:IsShown()) then return end
	for _, star in ipairs(glints.stars) do star.twinkle:Stop() star:SetAlpha(0) end
	glints:Hide()
end

-- Put on the herb or the vein in front of you, followed every look (the game hands plates around).
local function PlaceGlints()
	local plate = glintWanted and SoftPlate()
	if not plate or (plate.IsForbidden and plate:IsForbidden()) then return HideGlints() end
	local frame = MakeGlints()
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", plate, "BOTTOM", 0, GLINT_DROP)
	frame:SetAlpha(glintUnable and FAR or 1)
	for _, star in ipairs(frame.stars) do star:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1) end
	if not frame:IsShown() then
		frame:Show()
		for _, star in ipairs(frame.stars) do star.twinkle:Play() end
	end
end

local function StopGlints()
	glintWanted = false
	HideGlints()
end

-- The interaction target looked at: the icon opened over a chosen object, the glints on an herb or a vein.
local function Evaluate()
	if InCombatLockdown() then return end
	local own = Active() and Settings()
	if not own then return StopGlints() end
	local kind, unable = ns.SparkleKind(SOFT)
	SetGate((kind == "node" and own.nodes or kind == "quest" and own.questObjects) and true or false)
	glintWanted, glintUnable = kind == "node" and own.nodes and true or false, unable == true
	PlaceGlints()
end

local function Poll(_, elapsed)
	poller.wait = (poller.wait or 0) - elapsed
	if poller.wait > 0 then return end
	poller.wait = POLL
	if glintWanted then PlaceGlints() end
	local guid = Clean(Safe(UnitGUID, SOFT)) or false
	if guid == lastGuid then return end
	lastGuid = guid
	Evaluate()
end

-- (for the tests: the glints' frame, nil until wanted once)
function ns.SparkleGlints() return glints end

function ns.RefreshSparkles()
	if not ns.root then return end
	if InCombatLockdown() then
		pending = true
		return
	end
	pending = false
	if Active() then
		Hold()
		gate = nil
		lastGuid = nil
		Evaluate()
	else
		keyRefused = false
		StopGlints()
		Release()
	end
	if poller then poller:SetScript("OnUpdate", Active() and Poll or nil) end
end

local initialized = false
function ns.InitSparkles()
	if initialized then return end
	initialized = true
	poller = CreateFrame("Frame")
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_SOFT_INTERACT_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
		"PLAYER_LOGOUT", "PLAYER_ENTERING_WORLD" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_SOFT_INTERACT_CHANGED" then
			Evaluate()
		elseif event == "PLAYER_REGEN_DISABLED" then
			-- Closed just before the game locks it: no icon left open through the fight.
			StopGlints()
			if ns.root and ns.root.sparkleCvars then SetGate(false) end
		elseif event == "PLAYER_REGEN_ENABLED" then
			if pending then ns.RefreshSparkles() else Evaluate() end
		elseif event == "PLAYER_LOGOUT" then
			-- The game left as it was found, should Wanderer be gone at the next start.
			Release()
		else
			ns.RefreshSparkles()
		end
	end)
	-- Settings changed, profile switched: brought in line.
	if ns.RefreshAll then hooksecurefunc(ns, "RefreshAll", ns.RefreshSparkles) end
	ns.RefreshSparkles()
end

