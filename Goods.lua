local _, ns = ...
local U = ns.Util

-- What the whole family knows of the world's people, kept once, here: what merchants sell and where they stand (MerchantData.lua), the
-- creatures' names (Names\). An extension reads them (Wanderer.MerchantGoods, Wanderer.CreatureName) and adds the merchants it alone knows.

-- Merchants -------------------------------------------------------------------------------------------------------------------

-- Every item they sell and every one of them placed, as MerchantData.lua says: goods[item], places[merchant] (for Util.Nearest).
function ns.MerchantGoods() return ns.MERCHANT_GOODS, ns.MERCHANT_PLACES end

-- Some more, in the same shape (a price of 0: the one known already). Never an item or a merchant twice; what one says of an item (its
-- price, what it is exchanged for) stays, "few" only when nobody sells it without end.
function ns.AddMerchants(goods, places)
	for npc, place in pairs(places) do ns.MERCHANT_PLACES[npc] = ns.MERCHANT_PLACES[npc] or place end
	for item, row in pairs(goods) do
		local known = ns.MERCHANT_GOODS[item]
		if not known and (row[1] > 0 or row.swap) then
			known = { row[1], few = row.few, bound = row.bound, swap = row.swap }
			ns.MERCHANT_GOODS[item] = known
		end
		if known then
			local there = {}
			for index = 2, #known do there[known[index]] = true end
			for index = 2, #row do if not there[row[index]] then known[#known + 1] = row[index] end end
			known.rep = known.rep or row.rep
			known.few = known.few and row.few
		end
	end
end

-- Names -----------------------------------------------------------------------------------------------------------------------

local names
-- A creature's name in the player's language, else in English; nil when nobody wrote it down.
function ns.CreatureName(id)
	if not names then
		names = U.ReadSource(ns.CREATURE_NAMES_BASE) or {}
		for one, name in pairs(U.ReadSource(ns.CREATURE_NAMES_YOURS) or {}) do names[one] = name end
		ns.CREATURE_NAMES_BASE, ns.CREATURE_NAMES_YOURS = nil, nil
	end
	return names[id]
end
