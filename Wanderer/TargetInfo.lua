local _, ns = ...
local L = ns.L

-- One quiet line over the game's target frame, in Wanderer's look, for what
-- the target frame does not say: a monster on you that nobody has hit yet
-- ("Not yours yet"); nothing to say, nothing shown. (Its threat is a bar along
-- the health bar's top, Threat.lua.)
--
-- Over the frame, not under it: below, the game shows the target's buffs,
-- debuffs and its own target. Fades in and out softly; checked a few times a
-- second during a fight only.

local U = ns.Util

local FADE_IN, FADE_OUT = 0.35, 0.8
local CHECK_EVERY = 0.25
local SEPARATOR = U.SEPARATOR
local UNTAGGED_ICON = "|T" .. ns.UNTAGGED_ICON .. ":12:12:0:0:64:64:5:59:5:59|t "

local frame, skin, text, driver
local wanted, since = 0, 0

-- Whether a monster can be "not yours yet" here: the option on, and not in a dungeon or a raid (every monster is your
-- group's there).
function ns.UntaggedOn()
	local db = ns.db
	return db and db.enabled and db.label.untagged and ns.zone ~= "dungeon" and ns.zone ~= "raid" and true or false
end

-- The pieces of the line, in order of importance.
local function Pieces()
	local pieces = {}
	if ns.IsUntaggedOnYou("target") then
		pieces[#pieces + 1] = UNTAGGED_ICON .. ns.Skin.Colorize(L.UNTAGGED_MARK, "warn")
	end
	return pieces
end

-- The frame of a unit shown: the game's, or the one of a unit frames addon that hides it (ElvUI, Shadowed Unit
-- Frames, PitBull); the game's portrait on the right asks a piece centered over it a little to the left. Shared
-- with Threat.lua. nil: none shown.
local UNIT_FRAMES = {
	target = { "TargetFrame", { "ElvUF_Target", "SUFUnittarget", "PitBull4_Frames_Target" } },
	focus = { "FocusFrame", { "ElvUF_Focus", "SUFUnitfocus", "PitBull4_Frames_Focus" } },
}
function ns.UnitFrameAnchor(unit)
	local known = UNIT_FRAMES[unit]
	if not known then return nil end
	local game = _G[known[1]]
	-- (seen, not only shown: unit frames addons hide the game's by giving it a hidden parent)
	if game and game:IsVisible() then return game, -24 end
	for _, name in ipairs(known[2]) do
		local other = _G[name]
		if type(other) == "table" and other.IsVisible and other:IsVisible() then return other, 0 end
	end
end
local function TargetAnchor() return ns.UnitFrameAnchor("target") end

local function Update()
	local target, offset = TargetAnchor()
	-- A conversation scene: the target frame steps aside, this line with it.
	local pieces = (target and not ns.sceneActive) and Pieces() or {}
	if not pieces[1] then
		wanted = 0
		return
	end
	text:SetText(table.concat(pieces, SEPARATOR))
	local margin = ns.Skin.Padding() + 4
	frame:SetSize(U.Measure(text, "GetStringWidth", 120) + margin * 2, U.Measure(text, "GetStringHeight", 12) + margin * 2)
	frame:ClearAllPoints()
	-- Centered over the name and the bars (the portrait is on the right).
	frame:SetPoint("BOTTOM", target, "TOP", offset, -2)
	frame:SetScale(ns.Skin.Scale())
	skin:Layout()
	wanted = 1
	if not frame:IsShown() then
		frame:SetAlpha(0)
		frame:Show()
	end
end

local function OnUpdate(_, elapsed)
	since = since + elapsed
	if since >= CHECK_EVERY then
		since = 0
		Update()
	end
	if ns.Skin.Fade(frame, wanted, elapsed, FADE_IN, FADE_OUT) <= 0 and wanted == 0 then
		frame:Hide()
		-- Out of a fight, or never anything to say here: asleep until the next event.
		if not InCombatLockdown() or not ns.UntaggedOn() then driver:Hide() end
	end
end

function ns.RefreshTargetInfo()
	if not frame then return end
	Update()
	-- (a line still shown fades out before the rest)
	if ns.UntaggedOn() or frame:IsShown() then driver:Show() end
end

function ns.InitTargetInfo()
	frame, skin = ns.Skin.CreateWindow("WandererTargetInfo", "MEDIUM", nil, true)
	frame:EnableMouse(false)
	text = ns.Skin.CreateText(frame, "GameTooltipText", ns.Skin.RGB("text"))
	text:SetPoint("CENTER")
	text:SetJustifyH("CENTER")
	if text.SetWordWrap then text:SetWordWrap(false) end
	driver = CreateFrame("Frame")
	driver:Hide()
	driver:SetScript("OnUpdate", OnUpdate)
	for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
		driver:RegisterEvent(event)
	end
	driver:SetScript("OnEvent", ns.RefreshTargetInfo)
end
