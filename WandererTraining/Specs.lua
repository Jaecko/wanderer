local _, ns = ...
local L = ns.L

-- What you play, to count what is worth buying: one or more ways of your class (a branch of its talents; the
-- feral druid's bear and cat apart), chosen by you and kept for this character. Never a wall: a spell of another
-- way is shown apart, can be bought, and counted if you say so. Most spells serve every way (healing, utility,
-- the spells every level asks for): Data/Useful.lua says which serve what. A spell nobody named (some of
-- Forever's own) is for everyone.

local W = Wanderer
local U = W and W.Util

-- The ways of each class: its icon (its talent tree's), its key, its tree, and the words that name it (Wanderer's
-- branch names).
ns.WAYS = {
	WARRIOR = { { icon = "Ability_Rogue_Eviscerate", key = "arms", tree = 1, branch = "ARMS" }, { icon = "Ability_Warrior_InnerRage", key = "fury", tree = 2, branch = "FURY" },
		{ icon = "INV_Shield_06", key = "protection", tree = 3, branch = "PROTECTION" } },
	PALADIN = { { icon = "Spell_Holy_HolyBolt", key = "holy", tree = 1, branch = "HOLY" }, { icon = "Spell_Holy_DevotionAura", key = "protection", tree = 2, branch = "PROTECTION" },
		{ icon = "Spell_Holy_AuraOfLight", key = "retribution", tree = 3, branch = "RETRIBUTION" } },
	HUNTER = { { icon = "Ability_Hunter_BeastTaming", key = "beast", tree = 1, branch = "BEAST_MASTERY" }, { icon = "Ability_Marksmanship", key = "marks", tree = 2, branch = "MARKSMANSHIP" },
		{ icon = "Ability_Hunter_SwiftStrike", key = "survival", tree = 3, branch = "SURVIVAL" } },
	ROGUE = { { icon = "Ability_Rogue_Eviscerate", key = "assassination", tree = 1, branch = "ASSASSINATION" }, { icon = "Ability_BackStab", key = "combat", tree = 2, branch = "COMBAT" },
		{ icon = "Ability_Stealth", key = "subtlety", tree = 3, branch = "SUBTLETY" } },
	PRIEST = { { icon = "Spell_Holy_WordFortitude", key = "discipline", tree = 1, branch = "DISCIPLINE" }, { icon = "Spell_Holy_HolyBolt", key = "holy", tree = 2, branch = "HOLY" },
		{ icon = "Spell_Shadow_ShadowWordPain", key = "shadow", tree = 3, branch = "SHADOW" } },
	SHAMAN = { { icon = "Spell_Nature_Lightning", key = "elemental", tree = 1, branch = "ELEMENTAL" }, { icon = "Spell_Nature_LightningShield", key = "enhancement", tree = 2, branch = "ENHANCEMENT" },
		{ icon = "Spell_Nature_MagicImmunity", key = "restoration", tree = 3, branch = "RESTORATION" } },
	MAGE = { { icon = "Spell_Holy_MagicalSentry", key = "arcane", tree = 1, branch = "ARCANE" }, { icon = "Spell_Fire_FireBolt02", key = "fire", tree = 2, branch = "FIRE" },
		{ icon = "Spell_Frost_FrostBolt02", key = "frost", tree = 3, branch = "FROST" } },
	WARLOCK = { { icon = "Spell_Shadow_DeathCoil", key = "affliction", tree = 1, branch = "AFFLICTION" }, { icon = "Spell_Shadow_Metamorphosis", key = "demonology", tree = 2, branch = "DEMONOLOGY" },
		{ icon = "Spell_Shadow_RainOfFire", key = "destruction", tree = 3, branch = "DESTRUCTION" } },
	DRUID = { { icon = "Spell_Nature_StarFall", key = "balance", tree = 1, branch = "BALANCE" }, { icon = "Ability_Racial_BearForm", key = "bear", tree = 2, branch = "FERAL", scale = "BEAR" },
		{ icon = "Ability_Druid_CatForm", key = "cat", tree = 2, branch = "FERAL", scale = "CAT" }, { icon = "Spell_Nature_HealingTouch", key = "restoration", tree = 3, branch = "RESTORATION" } },
}

function ns.Ways() return ns.WAYS[ns.class] or {} end

-- A way's name in your language (Wanderer's words: "Fire", "Feral Combat (bear)").
function ns.WayName(way)
	local name = L["BRANCH_" .. way.branch]
	if way.scale then name = L.UPGRADE_SCALE_IN:format(name, L["UPGRADE_SCALE_" .. way.scale]) end
	return name
end

-- The ways chosen for this character ({ key = true }), or nil: not chosen yet (everything counts meanwhile).
function ns.Chosen()
	local db = ns.DB()
	if db.ways and next(db.ways) then return db.ways end
	return nil
end

-- A way taken or left (none left: everything counts again).
function ns.ToggleWay(key)
	local db = ns.DB()
	db.ways = db.ways or {}
	if db.ways[key] then
		db.ways[key] = nil
	else
		db.ways[key] = true
	end
	ns.Changed()
end

-- What Wanderer already knows of what you play (your choice there, never a guess): its ways, when it names
-- one branch (or the bear, the cat); nil when it names several at once or nothing.
function ns.FromPlayChoice()
	local id = W.PlayChoice()
	if not id then return nil end
	for _, choice in ipairs(W.PlayChoices()) do
		if choice.id == id and choice.label:find(" / ", 1, true) then return nil end
	end
	local branch, scale = tostring(id):match("^(%d+):?(%a*)$")
	branch = tonumber(branch)
	if not branch then return nil end
	local ways = {}
	for _, way in ipairs(ns.Ways()) do
		if way.tree == branch and (scale == "" or way.scale == scale) then ways[way.key] = true end
	end
	return next(ways) and ways or nil
end

-- (a first look: Wanderer's choice, when it names your way)
function ns.SeedWays()
	local db = ns.DB()
	if db.ways or db.waysSeeded then return end
	db.waysSeeded = true
	db.ways = ns.FromPlayChoice()
end

-- The first rank of a spell: the earliest spell of your class bearing its name (every rank, those taught by a
-- quest included, under one key). Kept once every name is read; read again until then (once a moment).
local byName, complete, readAt
function ns.ForgetRoots() byName, complete, readAt = nil, false, nil end

-- A spell's family name: its rank taken off when the name carries it (a Roman numeral, a word in brackets).
local function Family(name)
	name = name:gsub("%s*%b()$", ""):gsub("%s*（.-）$", "")
	return (name:gsub("%s+[IVX]+$", ""))
end

local function Roots()
	local now = GetTime and GetTime() or 0
	if complete or (byName and readAt == now) then return byName end
	local map, missing = {}, false
	for id, spell in pairs(ns.byId) do
		local name = U.SpellName(id)
		if name then
			name = Family(name)
			local best = map[name]
			if not best or spell.level < best.level or (spell.level == best.level and id < best.id) then map[name] = spell end
		else
			missing = true
		end
	end
	byName, complete, readAt = map, not missing, now
	return map
end

function ns.Root(spell)
	-- (the name not loaded yet: the spell itself for now)
	local name = U.SpellName(spell.id)
	if not name then return spell.id end
	local first = Roots()[Family(name)]
	return first and first.id or spell.id
end

-- What a spell is worth to each way of your class (Data/Useful.lua): { "way"..., first = { "way"... }, all = true },
-- nil when the table does not know it (a spell of Forever's own: worth it for everyone); then its first rank.
local function Rule(spell)
	local useful, root = ns.USEFUL[ns.class] or {}, ns.Root(spell)
	-- (a talent's ranks: the rule may stand under the talent)
	return useful[root] or useful[spell.id] or useful[spell.requiredTalentId or 0], root
end

-- Whether a spell is of what you play (everything, before any choice).
function ns.InMyWays(spell)
	local chosen = ns.Chosen()
	if not chosen then return true end
	-- The table of what each way needs: every rank for some ways, only the first for others, nothing for the rest.
	local rule, root = Rule(spell)
	if not rule or rule.all then return true end
	for _, key in ipairs(rule) do if chosen[key] then return true end end
	if root == spell.id then
		for _, key in ipairs(rule.first or {}) do if chosen[key] then return true end end
	end
	return false
end

-- Why a spell is outside what you play, in one line (nil: it is of what you play, counted anyway, or nothing
-- chosen yet): one rank enough for your ways, or the ways it serves.
function ns.Reason(id)
	local spell = ns.byId[id]
	local chosen = ns.Chosen()
	if not (spell and chosen) or ns.InMyWays(spell) or ns.DB().counted[ns.Root(spell)] then return nil end
	local rule, root = Rule(spell)
	local serving = {}
	for _, key in ipairs(rule.first or {}) do
		if chosen[key] and root ~= spell.id then return L.REASON_FIRST end
	end
	for _, key in ipairs(rule) do serving[key] = true end
	if root == spell.id then for _, key in ipairs(rule.first or {}) do serving[key] = true end end
	local names = {}
	for _, way in ipairs(ns.Ways()) do
		if serving[way.key] then names[#names + 1] = ns.WayName(way) end
	end
	if not names[1] then return L.REASON_NONE end
	return L.REASON_OTHER:format(table.concat(names, ", "))
end
