local _, ns = ...
local U = ns.Util
local Clean = U.Clean

-- Where gear can come from, for the whole family (2026-12-22): an item judged for you once, by its id or its link (its name,
-- icon, level and what it is worth to you, kept until your gear or your way of playing changes), and the sources of gear the
-- extensions know (the quests of Wanderer Quests, the bosses of Wanderer Adventures...), each answering for itself. Wanderer
-- Outfits gathers them on its page of the next piece; nothing here is drawn.

local BETTER = { better = true, new = true, useful = true }
local judged, asked, missing = {}, {}, {} -- item -> its verdict; asked of the game; the game says it does not exist
local waiting = false -- an item was asked for since the last answer told
local came, moved = U.Signal(), U.Signal()

-- An item (id or link) judged for you: { id, name, link, quality, icon, level (asked to wear it), state, percent, better }; nil while
-- the game fetches it (asked once, then OnItemJudged), false when the game does not have it.
function ns.JudgeItem(item)
	if judged[item] then return judged[item] end
	local id = tonumber(item) or U.ItemID(item)
	if not id or missing[id] then return false end
	local name, link, quality = U.ItemInfo(item)
	local state, percent
	if link then state, percent = ns.UpgradeVerdict(link) end
	if not (name and link) or state == "unknown" then
		waiting = true
		if not asked[id] then
			asked[id] = true
			U.LoadItem(id)
		end
		if not (name and link) then return nil end
	end
	local one = { id = id, name = name, link = link, quality = quality or 1, icon = U.ItemIcon(item), level = U.ItemNeeds(item) or 0,
		state = state, percent = percent, better = BETTER[state] or false }
	if state ~= "unknown" then judged[item] = one end
	return one
end
-- fn() when an item waited for has come (or is said not to exist).
ns.OnItemJudged = came.On

-- The sources: key -> { addon (whose it is), offers(most) }. offers(most) answers the pieces it knows, asked for at most the
-- level "most": a list of { item (id or link), level (asked of you), from, note, later (not yours to have now, whatever your
-- level), actions = function() -> { { text, run, tip } } (what to do of it, the first one first), outing = { key, name, note, open,
-- say(offers) -> its value, its note, instead of the usual words }, chance, price }, or nil when it is off; then a sentence said of the source (when it was read, what to do to have it), if any.
local sources = {}
function ns.RegisterGearSource(key, source)
	if type(key) == "string" and type(source) == "table" and type(source.offers) == "function" then
		sources[key] = source
		moved.Fire(key)
	end
end
function ns.GearSource(key) return sources[key] end
-- fn(key) when what a source knows has changed (told by its owner: GearSourceChanged).
ns.OnGearSource = moved.On
ns.GearSourceChanged = moved.Fire

-- The gear plan (API 46): the pieces this character wants, kept by one addon (Wanderer Outfits), asked by all of them.
local plan
local planned = U.Signal()
function ns.OwnGearPlan(owner)
	plan = type(owner) == "table" and owner or nil
	planned.Fire()
end
function ns.GearPlan() return plan and plan.on() and plan or nil end
ns.OnGearPlan, ns.GearPlanChanged = planned.On, planned.Fire
-- What an item (id or link) is in it: "goal", "wish" or nil.
function ns.InGearPlan(item)
	local id = item and (tonumber(item) or U.ItemID(item))
	return id and plan and plan.on() and plan.has(id) or nil
end

-- Another gear, another way to compare: every verdict asked again.
ns.OnComparisonChanged(function() wipe(judged) end)
-- (tests: what was asked and found missing too)
function ns.ForgetJudged()
	wipe(judged)
	wipe(asked)
	wipe(missing)
	waiting = false
end

local frame = CreateFrame("Frame")
U.Hear(frame, { "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" })
frame:SetScript("OnEvent", function(_, _, item, success)
	item = Clean(item)
	if not (item and asked[item]) then return end
	if Clean(success) == false then missing[item] = true end
	if waiting then
		waiting = false
		came.Fire()
	end
end)
