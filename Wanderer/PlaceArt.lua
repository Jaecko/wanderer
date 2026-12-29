local _, ns = ...

-- The pictures of the places, for every module: each dungeon's and raid's own loading screen, the one the game shows on the way in
-- (Map.db2 LoadingScreenID, then LoadingScreens.db2, Forever 1.60.1); a zone's, a piece of its painted map; a place without a picture of
-- its own (a continent's plain screen, a place added later) takes the game's picture of its category, the one its group window shows
-- (LFGLISTING_CATEGORY_TEXTURES), else a quiet ground. A picture the game does not load is never left as a square of color.

local Skin, U = ns.Skin, ns.Util
local Safe, Clean = U.Safe, U.Clean

local OLD, WIDE = 4 / 3, 16 / 9 -- (the old screens; the newer, wider ones)

-- map -> { file, width / height }
local SCREENS = {
	[33] = { 131869, OLD }, [34] = { 131870, OLD }, [36] = { 131833, OLD }, [43] = { 131882, OLD }, [47] = { 131865, OLD },
	[48] = { 131823, OLD }, [70] = { 131876, OLD }, [90] = { 131841, OLD }, [109] = { 131872, OLD }, [129] = { 131864, OLD },
	[189] = { 131852, OLD }, [209] = { 131885, OLD }, [229] = { 131825, OLD }, [230] = { 131824, OLD }, [249] = { 131863, OLD },
	[289] = { 131868, OLD }, [309] = { 131886, OLD }, [329] = { 131871, OLD }, [349] = { 131850, OLD }, [389] = { 131862, OLD },
	[409] = { 131851, OLD }, [429] = { 131835, OLD }, [469] = { 131827, OLD }, [509] = { 131818, OLD }, [531] = { 131819, OLD },
	[533] = { 131854, OLD }, [2921] = { 131854, OLD }, [2807] = { 131866, OLD },
	[2784] = { 6213069, OLD }, [2789] = { 6213071, OLD }, [2791] = { 6213070, OLD }, [2804] = { 6650900, OLD },
	[2832] = { 6730949, OLD }, [2856] = { 6422642, OLD }, [2875] = { 6514589, OLD },
	[2959] = { 7963775, WIDE }, [2998] = { 7963777, WIDE }, [2999] = { 7963782, WIDE }, [3065] = { 7963781, WIDE },
	[2970] = { 7963741, WIDE }, [2974] = { 7963784, WIDE }, [2981] = { 7963778, WIDE }, [2994] = { 7963734, WIDE }, [3001] = { 7963783, WIDE },
	[3039] = { 7963780, WIDE }, [3052] = { 7963774, WIDE },
}

-- The game's own pictures of its categories (its window's), when it does not say them itself.
local CATEGORY_ART = { [2] = "groupfinder-button-dungeons", [114] = "groupfinder-button-raids-warlords", [116] = "groupfinder-button-questing" }

-- A dungeon's or raid's area -> its instance (LootData.lua of the Adventures module names both).
local INSTANCES = {
	[209] = 33, [717] = 34, [1581] = 36, [718] = 43, [1717] = 47, [719] = 48, [1517] = 70, [133] = 90, [1417] = 109,
	[722] = 129, [796] = 189, [978] = 209, [1583] = 229, [1584] = 230, [2159] = 249, [2057] = 289, [1977] = 309, [2017] = 329,
	[2100] = 349, [2437] = 389, [2717] = 409, [2557] = 429, [2677] = 469, [3429] = 509, [3428] = 531, [3456] = 533, [16919] = 2959,
	[16550] = 2970, [16554] = 2974, [16597] = 2981, [16620] = 2994, [16732] = 2998, [16611] = 2999, [16667] = 3001, [16842] = 3039, [16871] = 3052,
	[16544] = 3065,
}
-- (a zone's map: squares of 256, four across, three down)
local SQUARE, MIDDLE = 256, 6

-- A loading screen's part kept, top to bottom: the game's logo (top) and the loading bar's ground (bottom) out.
local CUT_TOP, CUT_BOTTOM = 0.22, 0.92

-- That part cut to the frame's shape (aspect: width / height), from its middle, never stretched.
local function Crop(texture, art, aspect)
	local part = CUT_BOTTOM - CUT_TOP
	art = art / part
	if art > aspect then
		local keep = aspect / art
		texture:SetTexCoord((1 - keep) / 2, (1 + keep) / 2, CUT_TOP, CUT_BOTTOM)
	else
		local keep = part * art / aspect
		local middle = (CUT_TOP + CUT_BOTTOM) / 2
		texture:SetTexCoord(0, 1, middle - keep / 2, middle + keep / 2)
	end
end

-- A zone's own painting: of what you explored of its map, the largest piece; nothing explored: the middle of the
-- map as the game draws it unexplored. (a piece found is kept until you leave the game: the picture does not change under your eyes)
local painted = {}
local function ZonePainting(area, zone)
	local key = area or "map" .. zone
	if painted[key] then return painted[key] end
	local map = zone or U.MapOfArea(area)
	if not map then return nil end
	local best, most = nil, 0
	local pieces = Safe(rawget(_G, "C_MapExplorationInfo") and C_MapExplorationInfo.GetExploredMapTextures, map)
	for _, piece in ipairs(type(pieces) == "table" and not U.IsSecret(pieces) and pieces or {}) do
		local width, height = tonumber(Clean(piece.textureWidth)) or 0, tonumber(Clean(piece.textureHeight)) or 0
		-- (its whole square nearest the middle: the edges fade into the map)
		local across, down = math.floor(width / SQUARE), math.floor(height / SQUARE)
		local at = math.floor((down - 1) / 2) * math.ceil(width / SQUARE) + math.floor((across - 1) / 2) + 1
		local file = across > 0 and down > 0 and type(piece.fileDataIDs) == "table" and Clean(piece.fileDataIDs[at])
		if file and width * height > most then best, most = file, width * height end
	end
	painted[key] = best
	if best then return best end
	local squares = Safe(C_Map.GetMapArtLayerTextures, map, 1)
	return type(squares) == "table" and not U.IsSecret(squares) and Clean(squares[MIDDLE]) or nil
end

-- A place's picture on a texture (aspect: the frame's width / height): "screen", "zone", "category" or false (none: the
-- caller's quiet ground shows). place: { map (a dungeon's or raid's instance), area (it, or a zone, as the data write them),
-- zone (or a zone's own map, as the game gives it for where you stand), category (the group finder's, for a place without a picture) }.
function Skin.PlaceArt(texture, place, aspect)
	texture:SetDesaturated(false)
	local area = place and place.area
	local screen = place and SCREENS[place.map or INSTANCES[area] or false]
	if screen then
		-- (a file the game cannot load answers false: its category's picture then)
		local ok, loaded = pcall(texture.SetTexture, texture, screen[1])
		if ok and loaded ~= false then
			Crop(texture, screen[2], aspect or 1.6)
			texture:Show()
			return "screen"
		end
	end
	local zone = place and place.zone
	local painting = (zone or area and not INSTANCES[area]) and ZonePainting(not zone and area or nil, zone)
	if painting then
		local ok, loaded = pcall(texture.SetTexture, texture, painting)
		if ok and loaded ~= false then
			local keep = 0.5 / math.max(1, aspect or 1.6)
			texture:SetTexCoord(0.04, 0.96, 0.5 - keep * 0.92, 0.5 + keep * 0.92)
			texture:Show()
			return "zone"
		end
	end
	local category = place and (place.category or INSTANCES[area] and 2)
	local fromGame = rawget(_G, "LFGLISTING_CATEGORY_TEXTURES")
	local atlas = type(fromGame) == "table" and category and Clean(fromGame[category]) or nil
	if type(atlas) ~= "string" or not U.HasAtlas(atlas) then atlas = CATEGORY_ART[category] end
	if U.HasAtlas(atlas) then
		-- (the category's picture is a wide band: its middle cut to the frame, never stretched)
		local info = Safe(C_Texture.GetAtlasInfo, atlas)
		if type(info) ~= "table" or U.IsSecret(info) then info = {} end
		local file = Clean(info.file) or Clean(info.filename)
		local left, right = tonumber(Clean(info.leftTexCoord)), tonumber(Clean(info.rightTexCoord))
		local top, bottom = tonumber(Clean(info.topTexCoord)), tonumber(Clean(info.bottomTexCoord))
		local width, height = tonumber(Clean(info.width)), tonumber(Clean(info.height))
		if file and left and right and top and bottom and width and height and width > 0 and height > 0 then
			texture:SetTexture(file)
			local art, frame = width / height, aspect or 1.6
			if art > frame then
				local keep = (right - left) * frame / art
				local middle = (left + right) / 2
				texture:SetTexCoord(middle - keep / 2, middle + keep / 2, top, bottom)
			else
				local keep = (bottom - top) * art / frame
				local middle = (top + bottom) / 2
				texture:SetTexCoord(left, right, middle - keep / 2, middle + keep / 2)
			end
		else
			texture:SetTexCoord(0, 1, 0, 1)
			texture:SetAtlas(atlas)
		end
		texture:Show()
		return "category"
	end
	texture:Hide()
	return false
end

-- A place's word of story (STORY_<area> in the texts), nil when it has none: no line then, never a missing word. map: its instance,
-- for who knows only that.
local areas
function Skin.PlaceStory(area, map)
	if not area and map then
		if not areas then
			areas = {}
			for one, instance in pairs(INSTANCES) do areas[instance] = one end
		end
		area = areas[map]
	end
	local key = "STORY_" .. tostring(area)
	local words = ns.L[key]
	return words ~= key and words or nil
end
