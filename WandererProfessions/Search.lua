local _, ns = ...

-- The search of a window of cards (the merchants' rare stock, the fishing book): a word typed keeps the cards whose item, place or
-- merchant holds it; items the game has not named yet are asked for, and the window drawn again once they are there.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

local LOADS = 20 -- (redraws spent waiting for names, a quarter of a second each)

-- page(): the window (Skin.OffersWindow); hint: the field's words; others(offer): what else is searched, words or nil each.
-- search:Tool(panel) (the field), search:Keep(list) -> the cards kept, true once they are to be shown; search.active(): something typed.
function ns.CardSearch(page, hint, others)
	local search = {}
	local query, folded, loads = "", "", 0
	search.redraw = U.Debounce(0.25, function() if page() then page():Draw() end end)
	function search.active() return folded ~= "" end
	function search.Tool(_, panel)
		local field = Skin.CreateInput(panel, nil, 40, { hint = hint, onChange = function(self)
			local typed = (self:GetText() or ""):match("^%s*(.-)%s*$")
			if typed == query then return end
			query, folded, loads = typed, U.Fold(typed), 0
			page():Reset()
			page():Draw()
		end })
		field:SetWidth(210)
		return field
	end
	function search.Keep(_, list)
		if folded == "" then return list, true end
		local kept, unknown = {}, 0
		for _, offer in ipairs(list) do
			local name = U.ItemName(offer.id)
			if not name then
				unknown = unknown + 1
				name = U.ItemLabel(offer.id, search.redraw) -- (asked: drawn again once it is there)
			end
			local found = U.Matches(name, folded, true)
			for _, words in ipairs(others(offer)) do found = found or U.Matches(words, folded, true) end
			if found then kept[#kept + 1] = offer end
		end
		-- (nothing yet, and names still on their way: a moment more)
		local ready = kept[1] ~= nil or unknown == 0 or loads >= LOADS
		if not ready then
			loads = loads + 1
			search.redraw()
		end
		return kept, ready
	end
	return search
end
