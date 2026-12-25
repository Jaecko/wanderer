local _, ns = ...
local L = ns.L

-- The arrow: a small frame of your own place on the screen, pointing to the
-- step followed (or to the game's own pin on the map, an option), with what
-- to do there, the distance in yards and the step's number. Gold while you
-- head for it, warm amber when it is behind you; an option lets it fade
-- while you walk straight to it. Near enough: a check, the step is reached,
-- the next one is followed, the last one ends the route. Nothing when nothing
-- is followed; a faded arrow and the zone to open on the map where the game
-- keeps your position to itself (an instance, another continent). Its right
-- click: a small card (next step, plan again, clear, the route's window).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Safe, Clean = U and U.Safe, U and U.Clean

local STEP = 0.1 -- seconds between two looks
local ARRIVE = 12 -- yards: reached
local FAR_REACH = 70 -- yards: landed from a flight, a crossing, the stone
local PASS_REACH = 30 -- yards: a crossing between two zones, learned (the point is a mean of where you crossed)
local WIDTH, HEIGHT, ARROW_SIZE = 240, 110, 40 -- (240: the step line whole at 130 % text, every language)
local TOP_ROOM, LINE_ROOM, ARROW_UP = 39, 15, 51 -- pixels: over the arrow (two lines), under it (the distance), its center from the foot
local NEAR_ALPHA = 0.9
local ON_COURSE, OFF_COURSE = math.rad(20), math.rad(90) -- heading off by less: gold; by more: amber
local QUIET_AFTER, QUIET_ALPHA, QUIET_FADE = 3, 0.35, 0.4 -- seconds on course, its faded alpha, seconds to fade
local ARRIVED_FOR = 0.8 -- seconds the check is shown, a step reached
local END_CHECK, END_FADE = 1.2, 0.4 -- the last one reached: the check, then the arrow fades away
local SAME_PLACE = 5 -- yards: the game's pin and ours are one
local ENDED_NEAR = 30 -- yards: a pin left there is the place you have just reached

local arrow, since, reachedAt, arrivedUntil = nil, 0, 0, 0
local ending -- the end of the way, shown a moment: { title, at }
local ended -- where the last way ended: { map, x, y } (a pin still there is not followed again)
local quietSince, quietAlpha = nil, 1
local placed -- the game's pin set by the Maps module on the point followed: { map, x, y } (kept for the next session)
local restored = false
local driver -- the look, every moment a route is followed, the arrow shown or not

-- A step in words (what to do there), else its name.
local function Words(step) return ns.StepWords and ns.StepWords(step) or step.title end

-- The arrow's two lines: what is followed (a quest's or a place's name after its sign, a leg of the way, the
-- game's pin) in gold, and under it, quieter, who or where (the NPC, the step a leg leads to, the zone).
local function Lines(followed)
	local step = followed.goal
	if followed.leg then return followed.title, step and (step.label or step.title) or "" end
	if step then
		local sign = step.kind and ns.STEP_SIGNS[step.kind]
		local head = (sign and ("|T" .. sign .. ":14:14|t ") or "") .. (step.label or step.title)
		return head, step.label and step.title or U.MapName(step.map) or ""
	end
	return followed.title, followed.map and U.MapName(followed.map) or ""
end

-- The game's own marker in the world (its floating pin, with the distance) on the point followed (an
-- option): moved leg by leg, taken away when nothing of yours is followed any more. The game has one pin
-- only: one set by you or by another addon (a guide's waypoint) is never moved nor taken away; the Maps module
-- puts its own back only once that one is gone.
-- (the game keeps its pin's place in single precision: compared within a hair)
-- Two places of maps one (within yards): by the world when the game knows it (the game may keep its pin on
-- another map than the one it was set on), else on the same map within a hair.
local function Near(a, map, x, y, yards)
	if not (a and map and x and y) then return false end
	if a.map == map and math.abs(a.x - x) < 0.001 and math.abs(a.y - y) < 0.001 then return true end
	local ax, ay, aInstance = U.MapToWorld(a.map, a.x, a.y)
	local bx, by, bInstance = U.MapToWorld(map, x, y)
	if not (ax and bx) or aInstance ~= bInstance then return false end
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) <= yards
end
local function SamePoint(map, x, y) return Near(placed, map, x, y, SAME_PLACE) end

-- Ours remembered (the game keeps its pin from one session to the next).
local function SetPlaced(point)
	placed = point
	ns.DB().gamePin = point
end
local function Restore()
	if restored then return end
	restored = true
	local saved = ns.DB().gamePin
	if type(saved) == "table" and tonumber(saved.map) and tonumber(saved.x) and tonumber(saved.y) then placed = saved end
end

-- The game's pin now: map, x, y (nil: none).
local function GamePin()
	local point = C_Map and C_Map.GetUserWaypoint and Safe(C_Map.GetUserWaypoint)
	if type(point) ~= "table" or type(point.position) ~= "table" then return nil end
	local map, x, y = Clean(point.uiMapID), Clean(point.position.x), Clean(point.position.y)
	if not (map and x and y) then return nil end
	return map, x, y
end

-- A pin someone else set (you, another addon), not the Maps module's.
function ns.ForeignPin()
	Restore()
	local map, x, y = GamePin()
	return map ~= nil and not SamePoint(map, x, y)
end

-- Your corpse after a death (an option): while you are a ghost, the arrow points to it before anything followed;
-- gone at resurrection, the route followed again. Never with ours off.
-- The game says where it lies on a map: the zone where you stand, else the maps around it.
local CORPSE_REACH = 10
local function CorpseOn(map)
	local death = _G.C_DeathInfo
	if not (death and death.GetCorpseMapPosition) then return nil end
	local point = Safe(death.GetCorpseMapPosition, map)
	if type(point) ~= "table" then return nil end
	local x, y = Clean(point.x), Clean(point.y)
	if not (x and y) or (x == 0 and y == 0) then return nil end
	return x, y
end

function ns.Corpse()
	local settings = ns.Settings()
	if not (settings and settings.enabled and settings.arrow and settings.corpse) then return nil end
	if not Clean(Safe(UnitIsGhost, "player")) then return nil end
	local map = U.HereOnMap()
	for _ = 1, 4 do
		if not map or map == 0 then return nil end
		local x, y = CorpseOn(map)
		if x then return { title = L.CORPSE, map = map, x = x, y = y, corpse = true, reach = CORPSE_REACH } end
		map = select(2, U.MapKind(map))
	end
	return nil
end

local function PlaceGamePin(followed)
	local settings = ns.Settings()
	local wanted = settings and settings.enabled and settings.gamePin and followed and followed.step
	-- (another's pin: left as it is, and no longer ours to take away)
	if ns.ForeignPin() then
		if placed then SetPlaced(nil) end
		return
	end
	if wanted then
		-- (one of the game's maps open: U.Pin would wait for it to close, and ours, still on the old point, would read as
		-- another's meanwhile; it is moved at the first look after)
		if not SamePoint(followed.map, followed.x, followed.y) and not (placed and U.MapShown()) and U.Pin(followed.map, followed.x, followed.y) then
			SetPlaced({ map = followed.map, x = followed.x, y = followed.y })
		end
	elseif placed then
		-- (still ours, or waiting for the game's map to close to be put: taken away)
		SetPlaced(nil)
		U.ClearPin()
	end
end

-- The game's pin taken away (the way's end reached there). The game's own focus is never written (its map would
-- rebuild its marks under our name and be refused): the arrow in the world is ours.
local function ClearGamePin()
	SetPlaced(nil)
	U.ClearPin()
end

-- What is followed: a step of the route, else the game's own pin (an option). { title, map, x, y, step }.
function ns.Followed()
	local settings = ns.Settings()
	if not (settings and settings.enabled) then return nil end
	-- (a companion followed: before the route, which waits underneath and goes on when it is over)
	local member = ns.FollowedMember and ns.FollowedMember()
	if member then return member end
	local step = ns.CurrentStep()
	if step then
		-- (a new way: the last end forgotten)
		ended = nil
		local leg = ns.CurrentLeg()
		if leg then
			return { title = ns.LegWords(leg), map = leg.map, x = leg.x, y = leg.y, step = true, leg = leg, goal = step,
				reach = (leg.kind == "walk" and (leg.target == "goal" and ARRIVE or leg.target == "pass" and PASS_REACH or ARRIVE * 2)) or FAR_REACH }
		end
		return { title = Words(step), map = step.map, x = step.x, y = step.y, step = true, goal = step, reach = ARRIVE }
	end
	-- (the game's pin is followed for the arrow only: with ours off or another shown, it is never taken away on arrival)
	if settings.followGame and settings.arrow then
		local map, x, y = GamePin()
		-- (a pin left where the way has just ended is not followed again)
		if map and not Near(ended, map, x, y, ENDED_NEAR) then return { title = L.GAME_PIN, map = map, x = x, y = y } end
	end
	return nil
end

local function Reached(followed)
	if GetTime() - reachedAt < 2 or Clean(Safe(UnitOnTaxi, "player")) then return end
	reachedAt = GetTime()
	-- A leg of the way reached (not the last): the next one, a quiet sound.
	local route = ns.Route()
	if followed.leg and route.legs and (route.leg or 1) < #route.legs then
		Skin.Play("mark")
		ns.NextLeg()
		return
	end
	if followed.step then
		local nextStep = ns.NextOpenStep and ns.NextOpenStep() or nil
		local step = ns.CurrentStep()
		-- (a step of a quest: a click on the notice opens its sheet)
		local quest = step and step.quest and ns.CanOpenQuest() and step.quest or nil
		W.Toast(nextStep and L.STEP_REACHED:format(step and Words(step) or followed.title) or L.ROUTE_DONE,
			nextStep and L.NEXT_IS:format(Words(nextStep)) or "",
			{ icon = ns.QUEST_ARROW, tone = "good", kicker = W.ModuleName("maps"), kind = "mapsStep", kindName = L.STEP_REACHED_KIND, latest = true,
				onClick = quest and function() ns.OpenQuest(quest) end or nil })
		Skin.Play("confirm")
		-- (the last one: the way ends here, the arrow says so a moment and goes; the game's pin with it, when it is
		-- ours: one you or another addon placed stays)
		if not nextStep then
			ending = { title = followed.title, at = GetTime() }
			ended = { map = followed.map, x = followed.x, y = followed.y }
			if placed and not ns.ForeignPin() then ClearGamePin() else SetPlaced(nil) end
		else
			arrivedUntil = GetTime() + ARRIVED_FOR
		end
		ns.NextStep()
	end
end

-- The game's own pin followed (no route), reached: the way ends there the same, its pin taken away.
local function ReachedPin(followed)
	if Clean(Safe(UnitOnTaxi, "player")) then return end
	Skin.Play("confirm")
	ending = { title = followed.title, at = GetTime() }
	ended = { map = followed.map, x = followed.x, y = followed.y }
	-- (one Wanderer put there goes; yours, or another addon's, stays on the map, no longer followed)
	if placed and not ns.ForeignPin() then ClearGamePin() end
end

-- From you to the point followed: the angle to turn (the arrow's rotation), the distance, in flight or not.
function ns.Bearing(followed)
	local tx, ty, instance
	if followed.leg then
		tx, ty, instance = followed.leg.wx, followed.leg.wy, followed.leg.instance
	else
		tx, ty, instance = ns.WorldOf(followed.map, followed.x, followed.y)
	end
	if not tx then return nil end
	local angle, distance = ns.Vector(tx, ty, instance)
	if not angle then return nil end
	local facing = Clean(Safe(GetPlayerFacing)) or 0
	-- (on a taxi, whatever is followed: nothing is reached, nothing ticked, the landing is waited for)
	local flying = Clean(Safe(UnitOnTaxi, "player")) and true or false
	return angle - facing, distance, flying
end

-- How far, in words: reached, so many yards, or in the air (a flight taken: the landing waited for).
function ns.DistanceWords(followed, distance, flying)
	if flying then return L.LEG_FLYING end
	if distance < (followed.reach or ARRIVE) then return L.ARRIVED end
	return L.DISTANCE_SHORT:format(math.floor(distance + 0.5))
end

-- The time of arrival after the distance ("412 yd · ~2 min"), from what the guided route counts (none: reached,
-- a corpse, the game's pin far away).
local function EtaPart(followed, distance)
	if not (followed.step and ns.StepSeconds) or distance < (followed.reach or ARRIVE) then return "" end
	local seconds = ns.StepSeconds(distance)
	return seconds and (U.SEPARATOR .. ns.EtaWords(seconds)) or ""
end

-- The step's number under it, quieter, with the whole route's time ("step 2 of 5 · ~9 min in all"), with
-- several steps.
local function StepPart(followed, distance)
	if not followed.step then return "" end
	local route = ns.Route()
	if #route.steps < 2 then return "" end
	local total = distance and ns.RouteSeconds and ns.RouteSeconds(distance)
	return L.STEP_SHORT:format(route.current, #route.steps) .. (total and (U.SEPARATOR .. L.ETA_ALL:format(ns.EtaWords(total))) or "")
end

-- What is too strong for you on the line, under the distance (Danger.lua): its level and how far, then the calmer side.
local function DangerPart(danger)
	if not danger then return "" end
	local words, side = ns.DangerWords(danger)
	return "\n" .. Skin.ScreenColorize(words, "bad") .. (side and "\n" .. Skin.ScreenColorize(side, "muted") or "")
end

-- Quiet when on course (an option): walking straight to it for a few seconds, the arrow fades; at once back
-- when you turn away, stop, or come near.
local function Quiet(onCourse)
	local settings = ns.Settings()
	local moving = (Clean(Safe(GetUnitSpeed, "player")) or 0) > 0
	if not (settings and settings.arrowQuiet and onCourse and moving) then
		quietSince, quietAlpha = nil, 1
	else
		quietSince = quietSince or GetTime()
		if GetTime() - quietSince >= QUIET_AFTER then
			quietAlpha = math.max(QUIET_ALPHA, quietAlpha - (1 - QUIET_ALPHA) * STEP / QUIET_FADE)
		end
	end
	arrow:SetAlpha(quietAlpha)
end

-- The arrow's color by how far off your heading is: the accent on course, soft a little off, the warning yellow behind you.
local function Heading(rotation)
	local off = math.abs((rotation + math.pi) % (2 * math.pi) - math.pi)
	local role, alpha = "gold", 1
	if off > OFF_COURSE then role = "warn" elseif off > ON_COURSE then role, alpha = "soft", 0.9 end
	arrow.texture:SetVertexColor(Skin.ScreenRGB(role))
	return off <= ON_COURSE, alpha
end

-- Shown (or not) at the height its words ask: the name, who or where and the distance may each take a second line,
-- the arrow between them.
local function Present(shown)
	local above = U.Measure(arrow.title, "GetStringHeight", 0) + U.Measure(arrow.sub, "GetStringHeight", 0) + 5
	local up = math.max(0, math.ceil(above - TOP_ROOM))
	local down = math.max(0, math.ceil(U.Measure(arrow.distance, "GetStringHeight", 0) - LINE_ROOM))
	if arrow.up ~= up or arrow.down ~= down then
		arrow.up, arrow.down = up, down
		arrow:SetHeight(HEIGHT + up + down)
		arrow:SetHitRectInsets((WIDTH - 80) / 2, (WIDTH - 80) / 2, 0, HEIGHT - 82 + down)
		arrow.texture:SetPoint("CENTER", arrow, "BOTTOM", 0, ARROW_UP + down)
		arrow.check:SetPoint("CENTER", arrow, "BOTTOM", 0, ARROW_UP + down)
	end
	arrow:SetShown(shown)
end

-- The way's end: the check a moment, then the arrow fades away and hides (nothing comes back until a new
-- step is followed). False when it is over.
local function End(shown)
	if not ending then return false end
	local spent = GetTime() - ending.at
	if spent >= END_CHECK + END_FADE then
		ending = nil
		arrow:SetAlpha(1)
		arrow:Hide()
		return false
	end
	arrow.title:SetText(ending.title)
	arrow.sub:SetText("")
	arrow.distance:SetText(L.ARRIVED)
	arrow.steps:SetText("")
	arrow.check:Show()
	arrow.texture:Hide()
	arrow.elsewhere = nil
	quietSince, quietAlpha = nil, 1
	arrow:SetAlpha(spent <= END_CHECK and 1 or math.max(0, 1 - (spent - END_CHECK) / END_FADE))
	Present(shown)
	return true
end

local function Look()
	local route = ns.Followed()
	PlaceGamePin(route)
	local settings = ns.Settings()
	local shown = settings and settings.arrow and true or false
	-- (a ghost: the corpse first, the route left as it is underneath)
	local corpse = ns.Corpse()
	local followed = corpse or route
	if not followed then
		if End(shown) then return end
		if driver then driver:Hide() end
		return arrow:Hide()
	end
	-- (a new way followed: an end still shown is let go)
	if ending then
		ending = nil
		arrow:SetAlpha(1)
	end
	-- (the arrow itself is a choice; the look goes on for the steps reached and the pin)
	local head, sub = Lines(followed)
	arrow.title:SetText(head)
	arrow.sub:SetText(sub)
	arrow.steps:SetText(StepPart(followed))
	arrow.danger = nil
	-- (a step just reached: a check, a moment)
	local arrived = not corpse and GetTime() < arrivedUntil
	arrow.check:SetShown(arrived)
	arrow.texture:SetShown(not arrived)
	if arrived then
		Quiet(false)
		return Present(shown)
	end
	local angle, distance, flying = ns.Bearing(followed)
	if not angle then
		-- (where the game keeps your place to itself: the zone of the point, a click opens its map)
		arrow.texture:SetAlpha(0.65)
		arrow.texture:SetVertexColor(Skin.ScreenRGB("soft"))
		local zone = followed.map and U.MapName(followed.map)
		arrow.elsewhere = zone and followed.map or nil
		arrow.distance:SetText(zone and L.ELSEWHERE_IN:format(zone) or L.UNKNOWN_HERE)
		Quiet(false)
		return Present(shown)
	end
	arrow.elsewhere = nil
	local reach = followed.reach or ARRIVE
	arrow.texture:SetRotation(angle)
	local onCourse, alpha = Heading(angle)
	local near = distance < reach * 3
	arrow.texture:SetAlpha(near and NEAR_ALPHA or alpha)
	-- (the careful way: what waits on the line, before you are in it; the arrow stays plain to see meanwhile)
	local danger = not (near or flying) and ns.DangerAhead(followed) or nil
	arrow.danger = danger
	arrow.distance:SetText(ns.DistanceWords(followed, distance, flying) .. EtaPart(followed, distance) .. DangerPart(danger))
	arrow.steps:SetText(StepPart(followed, distance))
	Quiet(onCourse and not near and not flying and not danger)
	Present(shown)
	-- (the corpse reached: nothing to tick, the arrow waits for the resurrection)
	-- (a companion followed is never reached; a crossing is reached once you stand in the zone it leads to)
	local crossed = followed.leg and followed.leg.cross and ns.InZone and ns.InZone(followed.leg.cross)
	if (distance < reach or crossed) and not flying and not corpse and not followed.member then
		if followed.step then Reached(followed) else ReachedPin(followed) end
	end
end

-- What the arrow follows and why it is reached or not, said in the chat and kept in the saved variables
-- (WandererMapsDB.routeDump): /wmaps route. Read only, nothing changes.
function ns.RouteDump()
	local route = ns.Route()
	local out = { time = date("%Y-%m-%d %H:%M:%S"), current = route.current, leg = route.leg, steps = {}, legs = {} }
	local here = C_Map and U.Clean(U.Safe(C_Map.GetBestMapForUnit, "player"))
	local px, py, instance = ns.Here()
	out.here = { map = here, zone = ns.ZoneOf and here and ns.ZoneOf(here) or nil, wx = px, wy = py, instance = instance,
		taxi = U.Clean(U.Safe(UnitOnTaxi, "player")) and true or false }
	for index, step in ipairs(route.steps) do
		out.steps[index] = ("%d %s map=%s x=%.3f y=%.3f done=%s"):format(index, tostring(step.title), tostring(step.map), step.x or -1, step.y or -1, tostring(step.done))
	end
	for index, leg in ipairs(route.legs or {}) do
		out.legs[index] = ("%d %s target=%s map=%s x=%.3f y=%.3f cross=%s %s"):format(index, tostring(leg.kind), tostring(leg.target), tostring(leg.map),
			leg.x or -1, leg.y or -1, tostring(leg.cross), tostring(leg.name))
	end
	local followed = ns.Followed()
	if followed then
		local angle, distance, flying = ns.Bearing(followed)
		out.followed = { title = followed.title, map = followed.map, x = followed.x, y = followed.y, step = followed.step, member = followed.member,
			reach = followed.reach, distance = distance, angle = angle, flying = flying, legTarget = followed.leg and followed.leg.target,
			crossed = followed.leg and followed.leg.cross and ns.InZone and ns.InZone(followed.leg.cross) or false,
			planned = route.planned, sinceReached = GetTime() - reachedAt }
	end
	WandererMapsDB.routeDump = out
	W.Print(("route: step %s/%d, leg %s/%d"):format(tostring(route.current), #route.steps, tostring(route.leg), #(route.legs or {})))
	if followed then
		local f = out.followed
		W.Print(("follows: %s | distance %s | reached under %s | flying %s | crossed %s"):format(tostring(f.title),
			f.distance and ("%.0f"):format(f.distance) or "?", tostring(f.reach), tostring(f.flying), tostring(f.crossed)))
	else
		W.Print("follows: nothing")
	end
	W.Print(("here: map %s, zone %s, world %s"):format(tostring(out.here.map), tostring(out.here.zone), px and ("%.0f, %.0f"):format(px, py) or "?"))
	for _, line in ipairs(out.legs) do W.Print("  " .. line) end
	W.Print(L.ATLAS_DUMP_DONE)
end

-- The map of the point followed, in the atlas (a click on the arrow when you are elsewhere).
local function OpenMap(map)
	if map then ns.AtlasShow(map) end
end

local function Create()
	arrow = CreateFrame("Frame", "WandererMapsArrow", UIParent)
	arrow:SetSize(WIDTH, HEIGHT)
	arrow:SetFrameStrata("MEDIUM")
	arrow:SetClampedToScreen(true)
	arrow:EnableMouse(true)
	-- (the mouse caught only on the glyph and the name over it: a camera turn begun beside it stays the camera's)
	arrow:SetHitRectInsets((WIDTH - 80) / 2, (WIDTH - 80) / 2, 0, HEIGHT - 82)
	arrow.up, arrow.down = 0, 0
	arrow:SetMovable(true)
	arrow:RegisterForDrag("LeftButton")
	arrow:SetScript("OnMouseDown", function(self) self.dragged = false end)
	arrow:SetScript("OnDragStart", function(self)
		-- (never moved in a fight)
		if InCombatLockdown() then return end
		self.dragged = true
		self:StartMoving()
	end)
	arrow:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, _, x, y = self:GetPoint(1)
		ns.DB().arrow = { point, x, y }
	end)
	arrow:SetScript("OnMouseUp", function(self, button)
		if button == "RightButton" then return ns.ArrowCard() end
		if button == "LeftButton" and not self.dragged and self.elsewhere then OpenMap(self.elsewhere) end
	end)
	-- Moved with every other piece in Wanderer's placing mode too, its place kept here as before.
	W.Placeable({ key = "mapsArrow", label = function() return L.ARROW_PLACE end, frame = arrow,
		load = function() return ns.DB().arrow end, save = function(spot) ns.DB().arrow = spot end,
		enabled = function() return ns.On() and ns.Settings().arrow and true or false end,
		default = { "TOP", "TOP", 0, -140 } })
	W.PlaceApply("mapsArrow", arrow)
	if arrow.SetIgnoreParentAlpha then arrow:SetIgnoreParentAlpha(true) end
	arrow.title = Skin.ScreenText(arrow, "GameFontNormal", "gold")
	arrow.title:SetPoint("TOP", arrow, "TOP", 0, -2)
	arrow.title:SetWidth(WIDTH - 8)
	arrow.title:SetJustifyH("CENTER")
	arrow.title:SetWordWrap(true)
	arrow.title:SetMaxLines(2)
	arrow.sub = Skin.ScreenText(arrow, "GameFontHighlightSmall", "muted")
	arrow.sub:SetPoint("TOP", arrow.title, "BOTTOM", 0, -2)
	arrow.sub:SetWidth(WIDTH - 8)
	arrow.sub:SetJustifyH("CENTER")
	arrow.sub:SetWordWrap(true)
	arrow.sub:SetMaxLines(2)
	arrow.texture = arrow:CreateTexture(nil, "ARTWORK")
	arrow.texture:SetSize(ARROW_SIZE, ARROW_SIZE)
	arrow.texture:SetPoint("CENTER", arrow, "BOTTOM", 0, ARROW_UP)
	arrow.texture:SetTexture(ns.QUEST_ARROW)
	arrow.texture:SetVertexColor(Skin.ScreenRGB("gold"))
	arrow.check = Skin.Glyph(arrow, "check", 26)
	arrow.check:SetPoint("CENTER", arrow, "BOTTOM", 0, ARROW_UP)
	arrow.check:SetVertexColor(Skin.ScreenRGB("good"))
	arrow.check:Hide()
	arrow.distance = Skin.ScreenText(arrow, "GameFontHighlightSmall", "text")
	arrow.distance:SetPoint("BOTTOM", arrow, "BOTTOM", 0, math.max(16, Skin.LineHeight(Skin.FontFor("GameFontHighlightSmall")))) -- (clear of the line under it)
	arrow.distance:SetWidth(WIDTH - 8)
	arrow.distance:SetJustifyH("CENTER")
	arrow.distance:SetWordWrap(true)
	arrow.distance:SetMaxLines(4)
	-- (the step's number and the whole route's time, quieter, under the distance)
	arrow.steps = Skin.ScreenText(arrow, "GameFontHighlightSmall", "muted")
	arrow.steps:SetPoint("BOTTOM", arrow, "BOTTOM", 0, 2)
	arrow.steps:SetWidth(WIDTH - 8)
	arrow.steps:SetJustifyH("CENTER")
	if arrow.steps.SetWordWrap then arrow.steps:SetWordWrap(false) end
	-- (it says it points as the crow flies: the roads and passes are yours to find, a choice and not a fault)
	-- (a name longer than its two lines: said whole first)
	Skin.Tooltip(arrow, function(self)
		local danger = self.danger and ns.DangerTip(self.danger) .. "\n" or ""
		return Skin.WholeTip(self.title, danger .. (self.elsewhere and (L.ARROW_TIP .. "\n" .. L.ARROW_MAP_TIP) or L.ARROW_TIP) .. "\n" .. L.ARROW_CROW)
	end, "ANCHOR_BOTTOM")
	driver = CreateFrame("Frame")
	driver:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since < STEP then return end
		since = 0
		Look()
	end)
	arrow:Hide()
end

-- The route emptied by you (cleared, its last step taken away): the way is over at once. The game's pin it had put
-- goes with it; a pin that is someone else's stays on the map, without the arrow following it now.
local hadStep = false
local function ForgetWay()
	local map, x, y = GamePin()
	if not map then return end
	ended = { map = map, x = x, y = y }
	if placed and not ns.ForeignPin() then ClearGamePin() end
end

-- Shown or hidden as what is followed asks (the look runs while it is shown).
function ns.RefreshArrow()
	if not arrow then Create() end
	local hasStep = ns.CurrentStep() ~= nil
	if hadStep and not hasStep and not ending then ForgetWay() end
	hadStep = hasStep
	if ns.Followed() or ending or ns.Corpse() then
		-- (the way's end goes on a moment: the look runs until the arrow is gone)
		driver:Show()
		since = STEP
		Look()
	else
		PlaceGamePin(nil)
		driver:Hide()
		arrow:Hide()
	end
end

function ns.InitArrow()
	ns.RefreshArrow()
	ns.OnChanged(ns.RefreshArrow)
	local events = CreateFrame("Frame")
	-- (a death, a release, a resurrection: the corpse's arrow comes and goes)
	for _, event in ipairs({ "USER_WAYPOINT_UPDATED", "SUPER_TRACKING_CHANGED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
		"PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
		pcall(events.RegisterEvent, events, event)
	end
	-- (back in the world: the way planned again from where you stand; the Maps module off: nothing to plan)
	events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_ENTERING_WORLD" and ns.On() then return ns.Replan() end
		ns.RefreshArrow()
	end)
end
