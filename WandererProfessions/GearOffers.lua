local _, ns = ...
local L = ns.L

-- What your professions can make you wear, for the family's gear sources (Wanderer's GearSources.lua): the recipes you know,
-- those within reach of your skill, what is missing, the workbench and the shopping list. Judged by who asks.

local W = Wanderer
local U = W and W.Util

local AHEAD = 25 -- (points of skill: a recipe within reach soon)

-- What is missing for one: "6 Heavy Leather, +2", or nil when nothing is (or the game has not told what it takes).
local function Missing(recipe)
	local words, more
	for _, reagent in ipairs(recipe.reagents) do
		local short = reagent.need - ns.Owned(reagent.id)
		if short > 0 then
			if words then more = (more or 0) + 1 else words = short .. " " .. (U.ItemName(reagent.id) or "...") end
		end
	end
	return words and more and words .. ", +" .. more or words
end

local function Note(recipe, rank)
	if not recipe.learned then
		if (recipe.orange or 0) > rank then return L.NEXT_SKILL:format(recipe.orange, rank) end
		return L.NEXT_LEARN:format(ns.SourceWords(recipe))
	end
	local missing = Missing(recipe)
	if missing then return L.NEXT_MISSING:format(missing) end
	return recipe.reagents[1] and L.NEXT_CAN or L.SOURCE_KNOWN
end

local function Actions(recipe)
	local list = { { text = L.NEXT_OPEN, tip = L.NEXT_OPEN_DESC, run = function() ns.OpenRecipe(recipe.line, recipe.id) end } }
	if recipe.learned and ns.Auction() and Missing(recipe) then
		list[2] = { text = L.TO_SHOPPING, tip = L.TO_SHOPPING_DESC, run = function() ns.ToShopping(recipe, 1) end }
	end
	return list
end

local function Offers()
	if not ns.On() then return nil end
	local list, unread = {}, nil
	for _, known in ipairs(ns.Professions()) do
		local recipes = ns.Recipes(known.line)
		if not recipes then unread = unread and unread .. ", " .. known.name or known.name end
		for _, recipe in ipairs(recipes or {}) do
			local rank = known.rank or 0
			local soon = not recipe.learned and (recipe.orange or 0) > rank
			-- (not learned: only where its skill is known and near, and its specialization yours)
			local reach = recipe.learned or (recipe.kind and recipe.orange and recipe.orange <= rank + AHEAD
				and not (recipe.spec and not U.SpellKnown(recipe.spec)))
			if recipe.item and reach then
				list[#list + 1] = { item = recipe.item, from = known.name, note = Note(recipe, rank), later = soon,
					actions = function() return Actions(recipe) end }
			end
		end
	end
	return list, unread and L.NEXT_UNREAD:format(unread) or nil
end

function ns.InitGearOffers()
	W.RegisterGearSource("craft", { addon = W.ModuleName("professions"), offers = Offers })
	ns.OnChanged(U.Debounce(1, function() W.GearSourceChanged("craft") end))
end
