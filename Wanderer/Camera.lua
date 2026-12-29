local _, ns = ...

-- The camera comes closer to the character you talk to: conversations and
-- quests (merchants, trainers, bankers, flight masters and auction houses too
-- when asked). It frames the character when asked (a hidden setting of the
-- game, which warns about it) and goes back to your own distance once every
-- window of that character is closed. Going from a
-- conversation to its merchant keeps it close: no back and forth.
--
-- The motion is slow and never hurried: a window must stay open a moment
-- before the camera moves (opened and closed at once, nothing happens), and
-- it waits a little after the last one closes. The camera is always sent to
-- a distance (yours, or the close one), counted from where it really is, and
-- put right once it stands still (the game stops it on its way when a
-- conversation opens): a window opened again in the middle of a move never
-- sends it too far (first person) nor back and forth. Your camera settings
-- are given back only once it is at your distance: the game stops the
-- camera where it is when one is written.
--
-- The player's values are kept in the saved variables while the camera is
-- borrowed: they come back even after a crash.
--
-- Never inside a dungeon or a raid (a group waits). The calm movements
-- (world.calmMotion) are about Wanderer's pieces: the camera has its own options.
-- The first time it moves (a conversation, a flight), one notice says so,
-- with a way to leave the camera where it is.

local L = ns.L
local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

-- Calm movements: Wanderer's pieces only fade, without sliding.
function ns.CalmMotion()
	local db = ns.db
	return db and db.enabled and db.world and db.world.calmMotion and true or false
end

-- The first camera move of Wanderer on this character: told once, a line to leave the camera where it is
-- (the scenes' and the travels' camera settings off).
function ns.CameraNotice()
	if not (ns.root and ns.Toast) then return end
	local mine = ns.Mine()
	if mine.cameraNoticed then return end
	-- Seen only once really shown: one dropped from the queue (a long fight, too many notices) comes back the
	-- next time; meanwhile one waiting is not asked for again.
	if ns.ToastWaiting and ns.ToastWaiting(L.CAMERA_NOTICE) then return end
	ns.Toast(L.CAMERA_NOTICE, L.CAMERA_NOTICE_TEXT, { duration = 12, wait = 60, kicker = L.ADDON_TITLE,
		onShow = function() mine.cameraNoticed = true end,
		lines = { { text = L.CAMERA_NOTICE_KEEP, onClick = function()
			if not ns.db then return end
			-- (as any setting you change: in every profile of this character, its places' too)
			ns.ChangeEverywhere(function() ns.db.scene.camera, ns.db.travel.camera = false, false end)
			ns.Tell(L.CAMERA_NOTICE_DONE)
		end } } })
end

-- One axis of the camera's turning moves (yaw: right/left), counted: the game gives no reading of
-- them, so the degrees really turned are followed (rate times the time until the stop) to be undone later.
-- Shared by the away ambiance and the cinematic flight. Right is positive.
local AXES = {
	yaw = { plus = "MoveViewRightStart", minus = "MoveViewLeftStart", plusStop = "MoveViewRightStop",
		minusStop = "MoveViewLeftStop", cvar = "cameraYawMoveSpeed", default = 180, flip = "FlipCameraYaw" },
}

function ns.CameraAxis(kind)
	local def = AXES[kind]
	local axis = {}
	local applied = 0 -- degrees turned, moves ended
	local run -- the move going on: direction, degrees a second, start

	local function Turned()
		if not run then return 0 end
		-- (until the stop really comes: a stop timer late, the game went on turning)
		return run.dir * run.rate * math.max(0, GetTime() - run.start)
	end

	-- Degrees a second at a speed (a share of the game's own).
	function axis.Rate(speed)
		return (tonumber(Clean(Safe(GetCVar, def.cvar)) or "") or def.default) * speed
	end

	function axis.Stop()
		if not run then return end
		applied = applied + Turned()
		Safe(_G[run.dir > 0 and def.plusStop or def.minusStop])
		run = nil
	end

	-- A move (dir 1 or -1) for some degrees, or until stopped. Without the game's moves: one exact cut where the game
	-- has one (the yaw).
	function axis.Move(dir, speed, degrees)
		axis.Stop()
		local start = _G[dir > 0 and def.plus or def.minus]
		local stop = _G[dir > 0 and def.plusStop or def.minusStop]
		if not (start and stop) then
			local flip = def.flip and _G[def.flip]
			if degrees and flip then
				Safe(flip, dir * degrees)
				applied = applied + dir * degrees
			end
			return
		end
		local rate = axis.Rate(speed)
		Safe(start, speed)
		run = { dir = dir, rate = rate, start = GetTime() }
		if degrees then
			local this = run
			C_Timer.After(degrees / rate, function() if run == this then axis.Stop() end end)
		end
	end

	-- A cut: the angle at once where the game can (the yaw), else a fast move. Returns the seconds it takes.
	function axis.Cut(dir, degrees)
		local flip = def.flip and _G[def.flip]
		if flip then
			axis.Stop()
			Safe(flip, dir * degrees)
			applied = applied + dir * degrees
			return 0
		end
		axis.Move(dir, 1, degrees)
		return degrees / axis.Rate(1)
	end

	function axis.Total() return applied + Turned() end
	function axis.Reset() applied = 0 end
	return axis
end

local DISTANCE = 3.5 -- yards, over the shoulder; closer than this, the camera is left where it is
local SPEED = "6" -- slower zoom than the game's, for a soft movement
local SETTINGS = { -- set while the camera is borrowed only
	cameraZoomSpeed = SPEED,
}
-- Framing the character: a hidden setting, only when asked (scene.cameraFrame).
local FRAME_SETTING, FRAME_VALUE = "test_cameraTargetFocusInteractEnable", "1"
local HOLD_DELAY = 0.4 -- a window must stay open this long before the camera moves
local RELEASE_DELAY = 0.4 -- a window may open right after another one

-- Windows of a character: the event that opens one, the one that closes it.
local HOLDS = {
	GOSSIP_SHOW = "gossip", QUEST_GREETING = "quest", QUEST_DETAIL = "quest", QUEST_PROGRESS = "quest",
	QUEST_COMPLETE = "quest", MERCHANT_SHOW = "merchant", TRAINER_SHOW = "trainer", BANKFRAME_OPENED = "bank",
	TAXIMAP_OPENED = "taxi", AUCTION_HOUSE_SHOW = "auction",
}
-- The windows of a conversation; the others (shops, services) only when asked (scene.cameraShops).
local TALKS = { gossip = true, quest = true }
local RELEASES = {
	GOSSIP_CLOSED = "gossip", QUEST_FINISHED = "quest", MERCHANT_CLOSED = "merchant", TRAINER_CLOSED = "trainer",
	BANKFRAME_CLOSED = "bank", TAXIMAP_CLOSED = "taxi", AUCTION_HOUSE_CLOSED = "auction",
}

local holders = {} -- windows open, kind -> true
local holdToken, releaseToken = 0, 0

local function Saved() return ns.Kept("sceneCamera") end

-- Your settings given back; kept until every one is written (in a fight: once it is over).
local function GiveBack(saved)
	if InCombatLockdown() then
		return ns.Util.AfterFight("sceneCamera", function() if Saved() == saved then GiveBack(saved) end end)
	end
	local all = true
	for cvar, value in pairs(saved.cvars or {}) do
		if not ns.WriteCVar(cvar, value) then all = false end
	end
	if all and Saved() == saved then ns.Keep("sceneCamera", nil) end
end

-- A move: from where the camera really is (the game stops it where it is
-- when a conversation opens, or when a camera setting is written), then
-- looked at four times a second; once it stands still, put right if it is
-- not where it was sent (twice at most), then what comes next is done.
local LOOK_EVERY = 0.25 -- seconds
local LOOK_LONGEST = 10 -- seconds: it never waits longer than this
local CORRECTIONS = 2
local move -- the move under way
local ours -- (a zoom asked by Wanderer, not by you)

-- You zoom yourself: your distance is yours, nothing is put right.
if hooksecurefunc and CameraZoomIn and CameraZoomOut then
	local function Yours()
		if not ours and move then move.yours = true end
	end
	hooksecurefunc("CameraZoomIn", Yours)
	hooksecurefunc("CameraZoomOut", Yours)
end

local function Send(distance)
	local seen = Clean(Safe(GetCameraZoom))
	if not (seen and distance) then return end
	ours = true
	if seen > distance + 0.1 and CameraZoomIn then
		Safe(CameraZoomIn, seen - distance)
	elseif seen < distance - 0.1 and CameraZoomOut then
		Safe(CameraZoomOut, distance - seen)
	end
	ours = nil
end

local function Look(this)
	if move ~= this then return end
	-- (one reading per moment: the camera is seen still only after time went by)
	local now = GetTime()
	if this.at and now - this.at < LOOK_EVERY / 2 then return C_Timer.After(LOOK_EVERY, function() Look(this) end) end
	this.at = now
	local seen = Clean(Safe(GetCameraZoom))
	local still = seen and this.last and math.abs(seen - this.last) < 0.02
	this.last = seen
	if not still and GetTime() < this.giveUp then return C_Timer.After(LOOK_EVERY, function() Look(this) end) end
	-- Standing still: not where it was sent (the game stopped it on its way), put right.
	if still and not this.yours and this.tries < CORRECTIONS and math.abs(seen - this.distance) > 0.3
		and GetTime() < this.giveUp then
		this.tries, this.last = this.tries + 1, nil
		Send(this.distance)
		return C_Timer.After(LOOK_EVERY, function() Look(this) end)
	end
	move = nil
	if this.done then this.done() end
end

-- The camera sent to a distance; done (optional) once it is there and still.
local function ZoomTo(distance, done)
	local this = { distance = distance, done = done, tries = 0, giveUp = GetTime() + LOOK_LONGEST }
	move = this
	Send(distance)
	C_Timer.After(LOOK_EVERY, function() Look(this) end)
end

-- Your character aside, then the camera closer: one after the other, a setting written stops the camera on its way.
local function Closer(saved)
	local function Go()
		if Saved() ~= saved or saved.leaving then return end
		saved.aim = DISTANCE
		ZoomTo(DISTANCE)
	end
	move = nil
	if ns.db.scene.cameraSide then ns.SlideFrame("talk", true, Go) else Go() end
end

-- saved.zoom: the player's distance; saved.aim: where Wanderer sent the camera.
local function ZoomIn()
	if not (GetCameraZoom and CameraZoomIn) then return end
	local saved = Saved()
	if saved then
		-- Still going back: it comes close again, from where it is now.
		if saved.leaving then
			saved.leaving = false
			if saved.zoom and saved.zoom > DISTANCE then Closer(saved) end
		end
		return
	end
	saved = { zoom = Clean(Safe(GetCameraZoom)), cvars = {} }
	saved.aim = saved.zoom
	local settings = {}
	for cvar, value in pairs(SETTINGS) do settings[cvar] = value end
	if ns.db.scene.cameraFrame then settings[FRAME_SETTING] = FRAME_VALUE end
	for cvar, value in pairs(settings) do
		local current = Clean(Safe(GetCVar, cvar))
		if current then
			saved.cvars[cvar] = current
			ns.WriteCVar(cvar, value, true)
		end
	end
	ns.Keep("sceneCamera", saved)
	-- (already close, nothing moves)
	if saved.zoom and saved.zoom > DISTANCE then
		Closer(saved)
		ns.CameraNotice()
	end
end

-- Back to the player's distance; the slow speed stays until the camera is there. At once (a fight begins, its
-- settings locked from the next moment on): your character at its place without sliding.
local function ZoomOut(atOnce)
	local saved = Saved()
	if not saved or saved.leaving then return end
	saved.leaving = true
	move = nil
	if atOnce then ns.Frame("talk", false) end
	-- Your character slides back to its place first, then the camera leaves: nothing is left to jump once it is there.
	ns.SlideFrame("talk", false, function()
		if Saved() ~= saved or not saved.leaving then return end
		saved.aim = saved.zoom
		-- Your settings given back only once the camera is there: a camera setting
		-- written stops it where it is (it would stay half way).
		ZoomTo(saved.zoom, function()
			-- Borrowed again meanwhile: it will be given back later.
			local now = Saved()
			if now and not now.leaving then return end
			if now == saved then GiveBack(saved) end
		end)
	end)
end

-- A window of a character opens: the camera comes closer (only for a
-- character, never for a mailbox or another object).
local function Hold(kind)
	local db = ns.db
	if not (db and db.enabled and db.scene.camera) or InCombatLockdown() then return end
	if not TALKS[kind] and not db.scene.cameraShops then return end
	-- In a dungeon or a raid the camera stays still: a group waits.
	local _, inside = Safe(IsInInstance)
	if inside == "party" or inside == "raid" then return end
	if not (Clean(Safe(UnitExists, "npc")) or Clean(Safe(UnitExists, "questnpc"))) then return end
	holders[kind] = true
	releaseToken = releaseToken + 1
	-- Already close (or going back): it stays, or comes back, at once.
	if Saved() then return ZoomIn() end
	holdToken = holdToken + 1
	local token = holdToken
	C_Timer.After(HOLD_DELAY, function()
		if token == holdToken and next(holders) and not InCombatLockdown() then ZoomIn() end
	end)
end

local function Release(kind)
	if not holders[kind] then return end
	holders[kind] = nil
	if next(holders) then return end
	holdToken = holdToken + 1 -- closed before the camera moved: it won't
	releaseToken = releaseToken + 1
	local token = releaseToken
	C_Timer.After(RELEASE_DELAY, function()
		if token == releaseToken and not next(holders) then ZoomOut() end
	end)
end

-- A camera left by a crash comes back.
local function RestoreAfterCrash()
	local saved = Saved()
	if not saved then return end
	GiveBack(saved)
	-- Still where Wanderer sent it (a /reload): back to your distance.
	local now = Clean(Safe(GetCameraZoom))
	local aim = saved.aim or saved.zoom
	if now and aim and saved.zoom and saved.zoom > aim and math.abs(now - aim) < 1 and CameraZoomOut then
		Safe(CameraZoomOut, saved.zoom - aim)
	end
end

-- Leaving the game: the settings borrowed go back now (the addon may be off
-- next time); the distance is set again after a /reload.
local function GiveBackSettings()
	local saved = Saved()
	if not saved then return end
	for cvar, value in pairs(saved.cvars or {}) do ns.WriteCVar(cvar, value) end
	saved.cvars = {}
end

function ns.InitCamera()
	local frame = CreateFrame("Frame")
	for event in pairs(HOLDS) do frame:RegisterEvent(event) end
	for event in pairs(RELEASES) do frame:RegisterEvent(event) end
	frame:RegisterEvent("PLAYER_REGEN_DISABLED")
	frame:RegisterEvent("PLAYER_LOGIN")
	frame:RegisterEvent("PLAYER_LOGOUT")
	frame:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_LOGOUT" then
			GiveBackSettings()
		elseif HOLDS[event] then
			Hold(HOLDS[event])
		elseif RELEASES[event] then
			Release(RELEASES[event])
		elseif event == "PLAYER_REGEN_DISABLED" then
			-- A fight: the camera is the player's again at once.
			wipe(holders)
			ZoomOut(true)
		else
			RestoreAfterCrash()
		end
	end)
	-- Loaded after the login (/reload): a camera left by a crash comes back now.
	if IsLoggedIn and IsLoggedIn() then RestoreAfterCrash() end
end
