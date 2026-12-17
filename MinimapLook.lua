local _, ns = ...
local L = ns.L

-- The minimap in Wanderer's hand (option, offered at the welcome): its edge melts into the world (a soft round mask, no ring); the
-- group finder's eye, the day and night and the mail stand apart from it, smaller, quieter; under it, the
-- zone in small golden capitals over a fine golden rule, the time and where you stand on one line, on a dark
-- band fading at both ends. The game's own zone band, clock and coordinates step aside (their place is
-- taken, nothing is lost: a click on the time opens the game's clock). Nothing else changes; switched off,
-- every piece goes back exactly as the game drew it. The map moves up, as much room above it as on its
-- right. Never a protected frame during a fight.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local FADE_MASK = "Interface\\AddOns\\Wanderer\\Media\\MinimapFade"
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local SQUARE_MASK = "Interface\\ChatFrame\\ChatFrameBackground" -- a plain white square: the map keeps its whole square, sharp
local AGAIN = 2 -- seconds: the game places some pieces again (the eye, the mail): placed back (only if moved)
local SEARCH_AGAIN = 10 -- seconds between two looks for the game's coordinates, while not found
local REST, NEAR = 0.8, 1
-- The pieces around, placed outside the edge (angle in degrees from the right, counterclockwise; scale).
local AROUND = {
	eye = { angle = 225, scale = 0.6, out = 12 },
	time = { angle = 40, scale = 0.55, out = 8 },
	mail = { angle = 140, scale = 0.7, out = 8 },
}
local EYE_NAMES = { "LFGMinimapFrame", "MiniMapLFGFrame", "QueueStatusButton", "QueueStatusMinimapButton" }

local info, driver
local kept = {} -- frame -> how the game had it { points, scale, alpha, mouse }
local coords -- the game's coordinates text (found by what it says)
local since, sinceAgain = 0, 0
local searched, tries, began = 0, 0, 0 -- when the coordinates were looked for last, how many slow times (six at most), since when
local FAST_FOR, FAST_GAP = 20, 0.1 -- seconds: the game's coordinates are looked for ten times a second at first (its text fills in late)
local masked = false
local square = false -- the map is drawn square (world.squareMinimap, in Wanderer's style only)
local edge -- the thin line round the square map

-- How much of the minimap's radius the eye still sees under the fading mask (alpha a little above a half at that
-- radius, see Media/MinimapFade.tga); the round game mask shows all of it. Other addons' marks keep inside it.
local FADE_VISIBLE = 0.84
function U.MinimapVisible() return masked and not square and FADE_VISIBLE or 1 end
-- The shape drawn now, as the game's own GetMinimapShape tells it ("SQUARE" or "ROUND").
function U.MinimapShape() return square and "SQUARE" or "ROUND" end

-- The shape announced to the other addons (LibDBIcon, HereBeDragons, Wanderer Maps...) by the game's usual global
-- function; never over the one another addon already gave, taken back when the square goes.
local function OurShape() return "SQUARE" end
local function Announce(on)
	if on then
		if _G.GetMinimapShape == nil then _G.GetMinimapShape = OurShape end
	elseif _G.GetMinimapShape == OurShape then
		_G.GetMinimapShape = nil
	end
end

local function On()
	return ns.db and ns.db.enabled and ns.db.world.styledMinimap and Minimap and MinimapCluster and true or false
end

local function Free(frame)
	return frame and frame.ClearAllPoints and not (InCombatLockdown() and frame.IsProtected and frame:IsProtected())
end

-- How the game had a piece, kept once (to give it back).
local function Keep(frame)
	if kept[frame] then return end
	local points = {}
	for index = 1, (frame:GetNumPoints() or 0) do points[index] = { frame:GetPoint(index) } end
	kept[frame] = { points = points, scale = frame:GetScale(), alpha = frame:GetAlpha(),
		mouse = frame.IsMouseEnabled and frame:IsMouseEnabled() }
end

local function GiveBack(frame)
	local was = kept[frame]
	if not (was and Free(frame)) then return end
	frame:ClearAllPoints()
	for _, point in ipairs(was.points) do frame:SetPoint(unpack(point)) end
	frame:SetScale(was.scale or 1)
	frame:SetAlpha(was.alpha or 1)
	if frame.EnableMouse and was.mouse ~= nil then frame:EnableMouse(was.mouse) end
	kept[frame] = nil
end

-- A piece outside the edge, smaller.
local function Around(frame, spec)
	if not Free(frame) then return end
	Keep(frame)
	frame:SetScale(spec.scale)
	-- (on the screen: the map's edge, then the piece's own units)
	local angle = math.rad(spec.angle)
	-- (a square map: its edge is farther at the corners, along the angle)
	local reach = square and 1 / math.max(math.abs(math.cos(angle)), math.abs(math.sin(angle))) or 1
	local radius = (Minimap:GetWidth() / 2) * reach * Minimap:GetEffectiveScale() + spec.out * frame:GetEffectiveScale()
	radius = radius / frame:GetEffectiveScale()
	local x, y = math.cos(angle) * radius, math.sin(angle) * radius
	-- (already there: left alone)
	local point, anchor, _, nowX, nowY = frame:GetPoint(1)
	if point == "CENTER" and anchor == Minimap and math.abs((nowX or 0) - x) < 0.5 and math.abs((nowY or 0) - y) < 0.5 then return end
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- A piece stepping aside: unseen, not in the way of the mouse.
local function Aside(frame)
	if not (frame and frame.SetAlpha) or not Free(frame) then return end
	Keep(frame)
	frame:SetAlpha(0)
	if frame.EnableMouse then frame:EnableMouse(false) end
end

local Part = U.Part

-- The pieces, as the game names them (this game, and the others it was built from).
local function Eye()
	for _, name in ipairs(EYE_NAMES) do
		local frame = _G[name]
		if type(frame) == "table" and frame.GetObjectType then return frame end
	end
end

local function Mail()
	return Part(Part(MinimapCluster, "IndicatorFrame"), "MailFrame") or Part(_G, "MiniMapMailFrame")
end

local function ZoneBand()
	return { Part(MinimapCluster, "ZoneTextButton") or Part(_G, "MinimapZoneTextButton"), Part(MinimapCluster, "BorderTop"),
		Part(_G, "MinimapBorderTop") }
end

-- The game's coordinates: the text that reads "26.2, 41.8" around the minimap, wherever it is.
local COORDS = "^%s*%-?%d+[%.,]?%d*%s*[,;/]%s*%-?%d+[%.,]?%d*%s*$"
-- (the game's frames only: the buttons and pins other addons hang there (LibDBIcon, HereBeDragons, GatherMate,
-- HandyNotes...) are never searched, nor the unnamed pins of the map itself, nor a frame the game forbids)
local FOREIGN = { "^LibDBIcon10_", "^HereBeDragons", "^HBD", "^GatherMate", "^HandyNotes", "^Questie", "^TomTom", "^Wanderer" }
local function Foreign(frame)
	if frame.IsForbidden and frame:IsForbidden() then return true end
	local name = frame.GetName and Clean(Safe(frame.GetName, frame))
	if type(name) == "string" then
		for _, pattern in ipairs(FOREIGN) do
			if name:find(pattern) then return true end
		end
		return false
	end
	return _G.Minimap ~= nil and frame.GetParent ~= nil and Safe(frame.GetParent, frame) == _G.Minimap
end
local function FindCoords(frame, depth)
	if not frame or depth > 4 or (depth > 0 and Foreign(frame)) then return nil end
	for _, region in ipairs({ frame:GetRegions() }) do
		local text = region.GetText and Clean(Safe(region.GetText, region))
		if type(text) == "string" and text:match(COORDS) then return region end
	end
	for _, child in ipairs({ frame:GetChildren() }) do
		if child ~= info then
			local found = FindCoords(child, depth + 1)
			if found then return found end
		end
	end
end

-- Under the map ---------------------------------------------------------------------------------

local function Clock()
	if GameTime_GetTime then
		local text = Clean(Safe(GameTime_GetTime, true))
		if text then return text end
	end
	return date("%H:%M")
end

local function Position()
	local map = C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	local point = map and Safe(C_Map.GetPlayerMapPosition, map, "player")
	if not point then return nil end
	local x, y = Safe(point.GetXY, point)
	x, y = Clean(x), Clean(y)
	if not (x and y) or (x == 0 and y == 0) then return nil end
	return ("%.1f, %.1f"):format(x * 100, y * 100)
end

-- The zone's state of war, as the game's minimap tells it: its color, and its line in the tooltip (the game's
-- own words). Elsewhere (no state): golden, no line.
local PVP_COLORS = {
	sanctuary = { 0.41, 0.8, 0.94 }, arena = { 1, 0.1, 0.1 }, friendly = { 0.1, 1, 0.1 }, hostile = { 1, 0.1, 0.1 },
	contested = { 1, 0.7, 0 }, combat = { 1, 0.1, 0.1 },
}
local function PvPState()
	local kind, _, faction = Safe(_G.GetZonePVPInfo)
	kind, faction = Clean(kind), Clean(faction)
	local color = type(kind) == "string" and PVP_COLORS[kind]
	if not color then return nil end
	-- (your side's and the enemy's, in the colors the player's colour vision tells apart)
	if ns.Skin.ColorMode() ~= "normal" then
		if kind == "friendly" then color = { ns.Skin.BarRGB("good") }
		elseif kind == "hostile" or kind == "arena" or kind == "combat" then color = { ns.Skin.BarRGB("bad") } end
	end
	local text
	if kind == "sanctuary" then
		text = _G.SANCTUARY_TERRITORY
	elseif kind == "arena" then
		text = _G.FREE_FOR_ALL_TERRITORY
	elseif kind == "contested" then
		text = _G.CONTESTED_TERRITORY
	elseif kind == "combat" then
		text = _G.COMBAT_ZONE
	elseif type(faction) == "string" and faction ~= "" and _G.FACTION_CONTROLLED_TERRITORY then
		text = _G.FACTION_CONTROLLED_TERRITORY:format(faction)
	end
	return color, text
end

local function DrawInfo()
	local zone = Clean(Safe(GetMinimapZoneText)) or Clean(Safe(GetZoneText)) or ""
	info.zone:SetText(U.Upper(zone))
	local color = PvPState() or ns.Skin.SCREEN_COLORS.gold
	info.zone:SetTextColor(color[1], color[2], color[3])
	local where = Position()
	info.line:SetText(where and (Clock() .. U.SEPARATOR .. where) or Clock())
end

local function MakeInfo()
	local C = ns.Skin.SCREEN_COLORS
	info = CreateFrame("Button", "WandererMinimapInfo", MinimapCluster)
	info:SetSize(220, 44)
	info:RegisterForClicks("AnyUp")
	-- The band: dark in its middle, fading to nothing at both ends.
	for index, side in ipairs({ "LEFT", "RIGHT" }) do
		local half = info:CreateTexture(nil, "BACKGROUND")
		half:SetPoint("TOP")
		half:SetPoint("BOTTOM")
		half:SetPoint(side)
		half:SetPoint(index == 1 and "RIGHT" or "LEFT", info, "CENTER")
		ns.Skin.FadingRule(half, 0.62, index == 1, { 0.02, 0.02, 0.03 })
	end
	info.zone = info:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	info.zone:SetPoint("TOP", info, "TOP", 0, -7)
	info.zone:SetWidth(210)
	info.zone:SetWordWrap(false)
	info.zone:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
	-- The fine golden rule, fading at both ends.
	for index, side in ipairs({ "LEFT", "RIGHT" }) do
		local rule = info:CreateTexture(nil, "ARTWORK")
		rule:SetHeight(1)
		rule:SetPoint("TOP", info.zone, "BOTTOM", 0, -4)
		rule:SetPoint(index == 1 and "RIGHT" or "LEFT", info, "CENTER")
		rule:SetWidth(80)
		ns.Skin.FadingRule(rule, 0.55, index == 1)
		info["rule" .. side] = rule
	end
	info.line = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	info.line:SetPoint("TOP", info.ruleLEFT, "BOTTOM", 0, -5)
	info.line:SetPoint("LEFT", info, "LEFT", 0, 0)
	info.line:SetPoint("RIGHT", info, "RIGHT", 0, 0)
	info.line:SetTextColor(C.soft[1], C.soft[2], C.soft[3])
	info:SetAlpha(REST)
	info:SetScript("OnEnter", function(self)
		self:SetAlpha(NEAR)
		local color, state = PvPState()
		local lines = { color and { Clean(Safe(GetZoneText)) or "", color[1], color[2], color[3] } or Clean(Safe(GetZoneText)) or "" }
		local sub = Clean(Safe(GetSubZoneText))
		if sub and sub ~= "" then lines[#lines + 1] = sub end
		-- (sanctuary, contested, held by a faction: the game's own words, in its color)
		if state then lines[#lines + 1] = { state, color[1], color[2], color[3] } end
		-- (the layer's line, gathered with the others)
		ns.AddLayerLine({ AddLine = function(_, text) lines[#lines + 1] = { text, C.muted[1], C.muted[2], C.muted[3] } end })
		-- (the clock is the mouse's: opened from here with a controller, it would block the game's own keys)
		if not ns.Util.UsingPad() then lines[#lines + 1] = { L.MINIMAP_INFO_HINT, C.muted[1], C.muted[2], C.muted[3] } end
		ns.Skin.ShowTip(self, lines, "ANCHOR_BOTTOM")
	end)
	info:SetScript("OnLeave", function(self)
		self:SetAlpha(REST)
		ns.Skin.HideTip(self)
	end)
	-- (a click: the game's clock, as its own time button would)
	info:SetScript("OnClick", function()
		local clock = _G.TimeManagerClockButton
		if TimeManager_Toggle then Safe(TimeManager_Toggle) elseif clock and clock.Click then Safe(clock.Click, clock) end
	end)
	info.padClick = function() return true end
	ns.Skin.PadPiece(info)
	info:Hide()
end

-- The square map's thin line (a round one melts into the world: none).
local function ShowEdge(shown)
	if shown and not edge then
		edge = CreateFrame("Frame", nil, Minimap)
		edge:SetAllPoints(Minimap)
		edge.lines = ns.Skin.Edges(edge, ns.Skin.ScreenRGB("gold", 0.5))
	end
	if edge then edge:SetShown(shown) end
end

-- Applying ---------------------------------------------------------------------------------------

-- The map moved up: as much room above it as on its right, for a quiet balance; only up, from where the
-- game lays it out (its size, its distance from the right edge, the buttons of the game: theirs). Only the
-- map's own holder moves (the map with it); without one, nothing moves.
local function Top()
	local holder = Part(MinimapCluster, "MinimapContainer")
	if not holder or not Free(holder) or not (UIParent:GetTop() and UIParent:GetRight() and Minimap:GetTop()) then return end
	Keep(holder)
	-- (from where it stands now: the rest of the way, nothing when it is there already)
	local screen, map = UIParent:GetEffectiveScale(), Minimap:GetEffectiveScale()
	local right = math.max(0, UIParent:GetRight() * screen - Minimap:GetRight() * map)
	if right > UIParent:GetRight() * screen * 0.25 then return end
	local rise = (UIParent:GetTop() * screen - right - Minimap:GetTop() * map) / holder:GetEffectiveScale()
	if rise < 0.5 then return end
	local now = {}
	for index = 1, holder:GetNumPoints() do now[index] = { holder:GetPoint(index) } end
	holder:ClearAllPoints()
	for _, point in ipairs(now) do
		holder:SetPoint(point[1], point[2], point[3], point[4] or 0, (point[5] or 0) + rise)
	end
end

-- The game's coordinates line, looked for until found: its text is empty at the first image and filled a moment later, so
-- the search goes on often at first (put out within a tenth of a second), then slowly (six more looks).
local function Hunt()
	if coords then return end
	local now = GetTime()
	local fast = now - began < FAST_FOR
	if fast then
		if now - searched < FAST_GAP then return end
	elseif tries >= 6 or now - searched < SEARCH_AGAIN then
		return
	else
		tries = tries + 1
	end
	searched = now
	coords = FindCoords(MinimapCluster, 0)
	if coords and coords.SetAlpha then
		Keep(coords)
		coords:SetAlpha(0)
	end
end

local function Place()
	Top()
	Around(Eye(), AROUND.eye)
	Around(_G.GameTimeFrame, AROUND.time)
	Around(Mail(), AROUND.mail)
	for _, part in pairs(ZoneBand()) do Aside(part) end
	Aside(_G.TimeManagerClockButton)
	Hunt()
	if coords and coords.SetAlpha then
		Keep(coords)
		coords:SetAlpha(0)
	end
	-- (the ring and the borders of the game: gone, the edge melts)
	for _, part in pairs({ Part(_G, "MinimapCompassTexture"), Part(_G, "MinimapBorder"), Part(Part(_G, "MinimapBackdrop"), "MinimapBorder") }) do
		if part.SetAlpha then
			Keep(part)
			part:SetAlpha(0)
		end
	end
end

local function OnUpdate(_, elapsed)
	since, sinceAgain = since + elapsed, sinceAgain + elapsed
	if since >= 0.5 then
		since = 0
		DrawInfo()
	end
	Hunt()
	if sinceAgain >= AGAIN then
		sinceAgain = 0
		Place()
	end
end

function ns.RefreshMinimapLook()
	if not info then return end
	if On() then
		-- (the square: only in this style, when asked; the shape announced and the pieces around placed after it)
		local wantSquare = ns.db.world.squareMinimap and true or false
		if Minimap.SetMaskTexture and (not masked or wantSquare ~= square) then
			Safe(Minimap.SetMaskTexture, Minimap, wantSquare and SQUARE_MASK or FADE_MASK)
			masked = true
		end
		if masked and wantSquare ~= square then
			square = wantSquare
			Announce(square)
			if ns.RefreshMinimapButton then ns.RefreshMinimapButton() end
		end
		ShowEdge(square)
		info:ClearAllPoints()
		info:SetPoint("TOP", Minimap, "BOTTOM", 0, -6)
		info:Show()
		searched, tries, began = -SEARCH_AGAIN, 0, GetTime() -- (asked again: the coordinates looked for at once)
		Place()
		DrawInfo()
		driver:Show()
	else
		driver:Hide()
		info:Hide()
		local wasOn = masked or square or next(kept) ~= nil
		if masked and Minimap.SetMaskTexture then
			Safe(Minimap.SetMaskTexture, Minimap, ROUND_MASK)
			masked = false
		end
		if square then
			square = false
			Announce(false)
			if ns.RefreshMinimapButton then ns.RefreshMinimapButton() end
		end
		ShowEdge(false)
		for frame in pairs(kept) do GiveBack(frame) end
		coords, searched = nil, 0
		-- (the discreet minimap, when asked, hides the ring again; only after a look given back: this runs after every fight)
		if wasOn then ns.RefreshClean() end
	end
end

ns.MinimapLookStep = OnUpdate -- (for the tests: one tick of the look)

function ns.InitMinimapLook()
	if not (Minimap and MinimapCluster) then return end
	MakeInfo()
	driver = CreateFrame("Frame")
	driver:Hide()
	driver:SetScript("OnUpdate", OnUpdate)
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	events:SetScript("OnEvent", function() ns.RefreshMinimapLook() end)
	ns.RefreshMinimapLook()
end
