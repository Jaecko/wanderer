local _, ns = ...

-- Sparkles: the herb or the vein you come near (of your own gathering trades) shows the game's own gathering icon over it (grey when
-- your skill is too low), and quest objects too when asked; never the chairs, the mailboxes and the rest.
-- The herb or the vein also glints the way quest objects sparkle (asked for: the game keeps its own sparkle
-- for quest objects): a few small stars twinkling in turn over it. The icon is the game's, the one its interact key gives world objects. The
-- game shows it on every object or none; Wanderer opens it only over the ones asked for, and lets the game
-- look a little farther ahead. Needs the game's interact key, turned on while asked for. The player's own
-- values are kept and given back when it is off, at logout, or when another addon does this job.
-- Out of a fight only: the game locks these settings in one.
-- 2026-12-20 (asked for, after a look at Lueur): chests too, a choice of effects (stars, halo, ring, beam,
-- rising sparks, or the icon alone), a colour by kind, a size, three states (in reach: full and a flash when
-- it comes in reach; too far: dimmed; too hard for your skill: grey), objects ignored by name, off in instances.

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
-- false: says nothing of the kind, only "out of reach" when its name starts with Unable.
local CURSORS = { GatherHerbs = "herb", Mine = "ore", UnableGatherHerbs = "herb", UnableMine = "ore",
	PickLock = "chest", UnablePickLock = "chest", UnableInteract = false, UnablePickup = false, UnableLootAll = false,
	UnableOpenHand = false, UnableQuest = false }
local UNABLE = { UnableGatherHerbs = true, UnableMine = true, UnablePickLock = true, UnableInteract = true,
	UnablePickup = true, UnableLootAll = true, UnableOpenHand = true, UnableQuest = true } -- (out of reach or too hard)
-- A chest by its name, in every language of the game (the cursor of an open chest is any object's).
local CHEST_WORDS = { "chest", "coffer", "strongbox", "footlocker", "lockbox", "coffre", "malle", "cassette", "truhe",
	"kiste", "schatulle", "cofre", "baúl", "arcón", "baú", "forziere", "scrigno", "сундук", "Сундук", "ларец", "Ларец",
	"상자", "궤짝", "箱" }
local WORDS = { { "herb", "herb" }, { "gather", "herb" }, { "mine", "ore" }, { "mining", "ore" }, { "picklock", "chest" } }

local cursorIds -- file id -> kind, read once
local probe -- a hidden texture the object's cursor is written on
local gate -- true or false as last written, nil: not known
local pending = false -- a change waiting for the end of the fight
local lastGuid, poller
local glints -- the stars, made the first time they are wanted
local glintWanted = false -- an object asked for in front of you
local glintState, glintSort = "near", nil -- "near", "far" or "hard"; "herb", "ore", "quest", "chest"
local lastState, stateGuid -- the state at the last look of this object (a flash when it turns "near")
local keyRefused = false -- the interact key turned off by you since Wanderer turned it on

ns.SPARKLE_STYLES = { "stars", "halo", "ring", "beam", "sparks", "icon" }

-- What this character asked for (nil settings: off).
local function Settings()
	local db = ns.db
	local own = db and db.sparkles
	if not (db and db.enabled and type(own) == "table") then return nil end
	if not (own.nodes or own.questObjects or own.chests) then return nil end
	return own
end

local function Active() return Settings() ~= nil end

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
	local unable = false
	for _, text in ipairs({ texture, name }) do
		if type(text) == "string" and text:lower():find("unable", 1, true) then unable = true end
	end
	return kind, unable
end

-- Too hard for your skill: the game writes the trade it needs in red in the object's tooltip (out of reach
-- only, the same "unable" cursor, has no red line).
local function TooHard(unit)
	if not (C_TooltipInfo and C_TooltipInfo.GetUnit) then return false end
	local data = Clean(Safe(C_TooltipInfo.GetUnit, unit))
	for i, line in ipairs(type(data) == "table" and type(data.lines) == "table" and data.lines or {}) do
		local color = i > 1 and type(line) == "table" and Clean(line.leftColor)
		local r, g, b
		if type(color) == "table" and type(color.GetRGB) == "function" then
			r, g, b = Safe(color.GetRGB, color)
			r, g, b = Clean(r), Clean(g), Clean(b)
		elseif type(color) == "table" then
			r, g, b = Clean(color.r), Clean(color.g), Clean(color.b)
		end
		if type(r) == "number" and type(g) == "number" and type(b) == "number" and r > 0.9 and g < 0.35 and b < 0.35 then
			return true
		end
	end
	return false
end

local function IsChest(name)
	if type(name) ~= "string" then return false end
	local lower = name:lower()
	for _, word in ipairs(CHEST_WORDS) do
		if lower:find(word, 1, true) or name:find(word, 1, true) then return true end
	end
	return false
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

-- What the interaction target is: "node" (an herb, a vein of your trades), "quest", "chest", or nil (anything
-- else, a node of a trade you don't have too). Then: true when out of reach or too hard; the state ("near",
-- "far", "hard"); the sort for its colour ("herb", "ore", "quest", "chest").
function ns.SparkleKind(unit)
	unit = unit or SOFT
	if Clean(Safe(UnitIsGameObject, unit)) ~= true then return nil end
	local kind, unable = CursorKind(unit)
	unable = unable == true
	local function State() return not unable and "near" or TooHard(unit) and "hard" or "far" end
	if kind == "herb" or kind == "ore" then
		if YourTrades()[kind] then return "node", unable, State(), kind end
		return nil
	end
	if ForQuest(unit) then return "quest", unable, State(), "quest" end
	if kind == "chest" or IsChest(Clean(Safe(UnitName, unit))) then return "chest", unable, State(), "chest" end
	return nil
end

-- The name of the object in front of you, ignored from now on (or no longer); nil: nothing in front of you.
function ns.SparkleIgnore()
	local name = Clean(Safe(UnitName, SOFT))
	local own = ns.db and ns.db.sparkles
	if type(name) ~= "string" or name == "" or type(own) ~= "table" then return nil end
	local now = not (type(own.ignore) == "table" and own.ignore[name]) or nil
	ns.ChangeEverywhere(function()
		ns.db.sparkles.ignore = type(ns.db.sparkles.ignore) == "table" and ns.db.sparkles.ignore or {}
		ns.db.sparkles.ignore[name] = now
	end)
	lastGuid = nil
	if ns.RefreshSparkles then ns.RefreshSparkles() end
	return name, now == true
end

-- The key of the game's bindings (and the pad's): the same as /wanderer ignore.
function Wanderer_SparkleIgnore()
	local name, ignored = ns.SparkleIgnore()
	if not name then ns.Tell(ns.L.SPARKLE_IGNORE_NONE)
	else ns.Tell((ignored and ns.L.SPARKLE_IGNORE_ON or ns.L.SPARKLE_IGNORE_OFF):format(name)) end
end

function ns.SparkleIgnoredCount()
	local list = ns.db and type(ns.db.sparkles) == "table" and ns.db.sparkles.ignore
	local count = 0
	for _ in pairs(type(list) == "table" and list or {}) do count = count + 1 end
	return count
end

-- The looks, chosen in the options (sparkles.style), all made of a few textures tinted by the object's kind:
-- stars (four-point stars like the game's sparkle on quest objects, each lighting up in turn), a breathing
-- halo, rings going out like a sonar, a column of light, sparks rising, or nothing but the game's icon.
local STAR = "Interface\\Cooldown\\star4"
local MEDIA = "Interface\\AddOns\\Wanderer\\Media\\"
local SPOTS = { -- x, y, delay, size
	{ -28, 8, 0, 30 }, { 20, 26, 0.3, 26 }, { 30, -8, 0.6, 32 }, { -10, -22, 0.9, 28 }, { 4, 38, 1.2, 24 },
	{ -34, -14, 1.5, 22 }, { 14, 2, 0.15, 36 }, { 36, 14, 1.05, 22 }, { -18, 30, 0.75, 24 }, { 22, -26, 1.35, 26 },
}
local RISE = { { -18, 0 }, { 10, 0.45 }, { -4, 0.9 }, { 20, 1.2 }, { -26, 0.3 }, { 2, 1.5 }, { 26, 0.7 } } -- x, delay
local GOLD = { 1, 0.72, 0.22 }
local COLORS = { herb = { 0.45, 0.95, 0.35 }, ore = { 1, 0.58, 0.22 }, quest = GOLD, chest = { 0.4, 0.7, 1 } }
local GREY = { 0.62, 0.62, 0.62 }
local ALPHA = { near = 1, far = 0.45, hard = 0.6 }
local GLINT_DROP = -22 -- below the plate the game gives the object: on the object itself

local function Anim(group, kind, order, duration, delay)
	local anim = group:CreateAnimation(kind)
	anim:SetDuration(duration)
	if delay and delay > 0 then anim:SetStartDelay(delay) end
	anim:SetOrder(order)
	return anim
end

local function Fade(group, from, to, order, duration, delay)
	local anim = Anim(group, "Alpha", order, duration, delay)
	anim:SetFromAlpha(from)
	anim:SetToAlpha(to)
	return anim
end

local function Grow(group, from, to, order, duration, delay)
	local anim = Anim(group, "Scale", order, duration, delay)
	anim:SetScaleFrom(from, from)
	anim:SetScaleTo(to, to)
	return anim
end

-- A texture of a look, tinted with the others; starting at alpha (0: shown only by its animation).
local function Part(look, file, width, height, alpha)
	local tex = look.frame:CreateTexture(nil, "ARTWORK")
	tex:SetTexture(file)
	if tex.SetBlendMode then tex:SetBlendMode("ADD") end
	tex:SetSize(width, height)
	tex:SetAlpha(alpha or 0)
	look.parts[#look.parts + 1] = tex
	return tex
end

local function Group(look, tex, looping)
	local group = tex:CreateAnimationGroup()
	group:SetLooping(looping or "REPEAT")
	look.groups[#look.groups + 1] = group
	return group
end

local BUILD = {
	stars = function(look)
		for _, spot in ipairs(SPOTS) do
			local star = Part(look, STAR, spot[4], spot[4])
			star:SetPoint("CENTER", look.frame, "CENTER", spot[1], spot[2])
			local group = Group(look, star)
			Fade(group, 0, 1, 1, 0.35, spot[3])
			Grow(group, 0.4, 1.2, 1, 0.35, spot[3])
			Fade(group, 1, 0, 2, 0.5)
		end
	end,
	halo = function(look)
		local glow = Part(look, MEDIA .. "SparkleGlow", 110, 110, 0.7)
		glow:SetPoint("CENTER", look.frame, "CENTER", 0, 0)
		local group = Group(look, glow, "BOUNCE")
		Fade(group, 0.45, 1, 1, 1.1)
		Grow(group, 0.85, 1.1, 1, 1.1)
	end,
	ring = function(look)
		local core = Part(look, MEDIA .. "SparkleGlow", 44, 44, 0.6)
		core:SetPoint("CENTER", look.frame, "CENTER", 0, 0)
		for _, delay in ipairs({ 0, 0.8 }) do
			local ring = Part(look, MEDIA .. "SparkleRing", 48, 48)
			ring:SetPoint("CENTER", look.frame, "CENTER", 0, 0)
			local group = Group(look, ring)
			Fade(group, 1, 0, 1, 1.6, delay)
			Grow(group, 0.5, 2.2, 1, 1.6, delay)
		end
	end,
	beam = function(look)
		local foot = Part(look, MEDIA .. "SparkleGlow", 70, 70, 0.7)
		foot:SetPoint("CENTER", look.frame, "CENTER", 0, -10)
		local beam = Part(look, MEDIA .. "SparkleBeam", 44, 170, 0.8)
		beam:SetPoint("BOTTOM", look.frame, "CENTER", 0, -14)
		local group = Group(look, beam, "BOUNCE")
		Fade(group, 0.55, 1, 1, 1.4)
	end,
	sparks = function(look)
		for _, spot in ipairs(RISE) do
			local spark = Part(look, MEDIA .. "SparkleGlow", 16, 16)
			spark:SetPoint("CENTER", look.frame, "CENTER", spot[1], -14)
			local group = Group(look, spark)
			Fade(group, 0, 1, 1, 0.3, spot[2])
			local rise = Anim(group, "Translation", 1, 1.6, spot[2])
			rise:SetOffset(0, 64)
			Fade(group, 1, 0, 2, 1.3)
		end
	end,
}

local function MakeGlints()
	if glints then return glints end
	glints = CreateFrame("Frame", nil, UIParent)
	glints:SetSize(100, 100)
	glints:SetFrameStrata("BACKGROUND")
	glints:EnableMouse(false)
	glints:Hide()
	glints.looks = {}
	-- The flash when the object comes in your reach.
	local flash = glints:CreateTexture(nil, "OVERLAY")
	flash:SetTexture(MEDIA .. "SparkleGlow")
	if flash.SetBlendMode then flash:SetBlendMode("ADD") end
	flash:SetSize(90, 90)
	flash:SetPoint("CENTER", glints, "CENTER", 0, 0)
	flash:SetAlpha(0)
	local group = flash:CreateAnimationGroup()
	Fade(group, 0, 1, 1, 0.12)
	Grow(group, 0.6, 1.6, 1, 0.45)
	Fade(group, 1, 0, 2, 0.33)
	glints.flash, glints.flashGroup = flash, group
	return glints
end

-- A look made the first time it is chosen (nil: the icon alone).
local function Look(style)
	if not BUILD[style] then return nil end
	local frame = MakeGlints()
	if frame.looks[style] then return frame.looks[style] end
	local look = { frame = CreateFrame("Frame", nil, frame), parts = {}, groups = {} }
	look.frame:SetAllPoints(frame)
	look.frame:Hide()
	BUILD[style](look)
	frame.looks[style] = look
	return look
end

-- (for the tests: the glints' frame, nil until wanted once)
function ns.SparkleGlints() return glints end

-- The plate the game gives the interaction target (the look sits under it).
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
	for _, look in pairs(glints.looks) do
		for _, group in ipairs(look.groups) do group:Stop() end
		look.frame:Hide()
	end
	glints.flashGroup:Stop()
	glints.flash:SetAlpha(0)
	glints.style = nil
	glints:Hide()
end

-- Put on the object in front of you, followed every look (the game hands plates around).
local function PlaceGlints()
	local own = Settings()
	local style = own and own.style or "stars"
	local plate = glintWanted and BUILD[style] and SoftPlate()
	if not plate or (plate.IsForbidden and plate:IsForbidden()) then return HideGlints() end
	local frame, look = MakeGlints(), Look(style)
	local scale = math.max(0.6, math.min(1.6, (tonumber(own.size) or 100) / 100))
	frame:SetScale(scale)
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", plate, "BOTTOM", 0, GLINT_DROP / scale)
	frame:SetAlpha(ALPHA[glintState] or 1)
	local color = glintState == "hard" and GREY or own.colorByKind == false and GOLD or COLORS[glintSort] or GOLD
	for _, tex in ipairs(look.parts) do tex:SetVertexColor(color[1], color[2], color[3], 1) end
	frame.flash:SetVertexColor(color[1], color[2], color[3], 1)
	if frame.style ~= style then
		for key, other in pairs(frame.looks) do
			if key ~= style then
				for _, group in ipairs(other.groups) do group:Stop() end
				other.frame:Hide()
			end
		end
		frame.style = style
		look.frame:Show()
		for _, group in ipairs(look.groups) do group:Play() end
	end
	frame:Show()
end

local function StopGlints()
	glintWanted, lastState = false, nil
	HideGlints()
end

local function Ignored(own)
	local list = type(own.ignore) == "table" and own.ignore
	local name = list and Clean(Safe(UnitName, SOFT))
	return type(name) == "string" and list[name] and true or false
end

-- The interaction target looked at: the icon opened over a chosen object, the look on it.
local function Evaluate()
	if InCombatLockdown() then return end
	local own = Active() and Settings()
	if not own then return StopGlints() end
	local guid = Clean(Safe(UnitGUID, SOFT)) or false
	if guid ~= stateGuid then lastState, stateGuid = nil, guid end
	local kind, _, state, sort = ns.SparkleKind(SOFT)
	if kind and (Ignored(own) or own.hideInInstance and Clean(Safe(IsInInstance)) == true) then kind = nil end
	local wanted = kind == "node" and own.nodes or kind == "quest" and own.questObjects or kind == "chest" and own.chests
	wanted = wanted and true or false
	SetGate(wanted)
	local came = wanted and state == "near" and lastState ~= nil and lastState ~= "near"
	glintWanted, glintState, glintSort = wanted, state or "near", sort
	lastState = wanted and glintState or nil
	PlaceGlints()
	if came and glints and glints:IsShown() then glints.flashGroup:Play() end
end

local function Poll(_, elapsed)
	poller.wait = (poller.wait or 0) - elapsed
	if poller.wait > 0 then return end
	poller.wait = POLL
	if glintWanted then PlaceGlints() end
	local guid = Clean(Safe(UnitGUID, SOFT)) or false
	if guid == lastGuid then
		-- (the same object: its reach looked at again, walking closer changes no target)
		if glintWanted then Evaluate() end
		return
	end
	lastGuid = guid
	Evaluate()
end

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

