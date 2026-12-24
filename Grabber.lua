local _, ns = ...

-- Wanderer's grabber (2026-12-24), loaded before every other file and in need of none of them: what goes wrong is caught
-- even when it is one of our own files that does not load. Errors.lua keeps, tells and shows it.
-- * Lua errors: the game's error handler writes each one down with its stack and its values (Blizzard_ScriptErrors, then
--   ScriptErrorsFrame.errorData), from before the first addon, whether or not it shows its window. They are read there:
--   nothing is replaced, nothing of ours runs inside another addon's error, nothing is tainted, no other addon is needed.
-- * What the game refuses to an addon (ADDON_ACTION_BLOCKED, ADDON_ACTION_FORBIDDEN) is heard here, as it happens.
-- * BugGrabber still there: it takes the handler for itself and the game's list stays empty, so its own is read.

local MOST_HEARD = 20 -- refusals waiting to be kept
local RESCUE_AFTER = 5 -- seconds after the login: Errors.lua not started by then never will be

local Grabber = { heard = {} }
ns.Grabber = Grabber

local function Plain(value)
	if value == nil or (issecretvalue and issecretvalue(value)) then return nil end
	return value
end

function Grabber.Foreign()
	local other = rawget(_G, "BugGrabber")
	return type(other) == "table" and type(other.GetDB) == "function" and other or nil
end

-- fn(source, message, stack, locals, kind, times) for each error of this session; source: the same table each time.
function Grabber.Each(fn)
	local other = Grabber.Foreign()
	if other then
		local fine, now = pcall(other.GetSessionId, other)
		local read, list = pcall(other.GetDB, other)
		for _, error in ipairs(fine and read and type(list) == "table" and list or {}) do
			-- (a refusal is heard here already)
			if type(error) == "table" and error.session == now and not tostring(Plain(error.message)):find("^%[ADDON_ACTION_") then
				fn(error, error.message, error.stack, error.locals, "error", error.counter)
			end
		end
		return
	end
	local frame = rawget(_G, "ScriptErrorsFrame")
	for _, error in ipairs(type(frame) == "table" and type(frame.errorData) == "table" and frame.errorData or {}) do
		fn(error, error.message, error.stack, error.locals, Plain(error.messageType) == 1 and "warning" or "error", error.count)
	end
end

-- Wanderer did not start whole: its window is not there, the game's own shows what was caught.
function Grabber.Rescue()
	local frame = rawget(_G, "ScriptErrorsFrame")
	if type(frame) ~= "table" or not frame.errorData or not frame.errorData[1] then return end
	pcall(frame.SetDisplayedIndex, frame, 1)
	pcall(frame.Show, frame)
end

local function Check()
	if ns.errorsStarted then return end
	if SlashCmdList and not SlashCmdList.WANDERER then
		SLASH_WANDERER1 = "/wanderer"
		SlashCmdList.WANDERER = Grabber.Rescue
	end
	print("|cffd9b45bWanderer|r: " .. (ns.L and rawget(ns.L, "ERRORS_RESCUE") or "a part of Wanderer did not load. /wanderer errors shows why."))
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "PLAYER_LOGIN" }) do pcall(events.RegisterEvent, events, event) end
events:SetScript("OnEvent", function(_, event, addon, call)
	if event == "PLAYER_LOGIN" then return C_Timer.After(RESCUE_AFTER, Check) end
	-- (the stack asked for now: it is gone a moment later)
	local heard = Grabber.heard
	if #heard >= MOST_HEARD then return end
	addon, call = Plain(addon) or "?", Plain(call) or "?"
	heard[#heard + 1] = { message = ("[%s] %s: %s"):format(event, addon, call), addon = addon, stack = _G.debugstack and _G.debugstack(2) or nil }
end)
