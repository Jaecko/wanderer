local _, ns = ...
local L = ns.L

-- Who in the guild can make this: optional and off unless you ask for it. A question leaves only from your click,
-- and only members who switched this on themselves answer (an addon message to you, nothing in any chat). The messages
-- go through the kit's channel (U.AddonChannel: cut in pieces, slow, put together again).

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local PREFIX = "WProf2" -- (2: the kit's pieces on the wire, not understood by the first)
local channel -- (the kit's addon channel, made in InitGuild)
local ASK_EVERY = 10 -- seconds between two questions
local MOST_WAIT = 2 -- seconds at most before an answer (not everyone at once)
local LISTEN = 8 -- seconds the answers are waited for (that delay, and the channel's own pace)

local answers, asked, lastAsk = {}, {}, 0

local function Live() return ns.On() and ns.Settings().guild and channel ~= nil end

function ns.GuildAnswers(spell) return answers[spell] or {} end
function ns.GuildAnswersAll() return answers end -- (the Guilds module: the crafters found this session)

-- Where your question about a recipe stands: "asking" while the answers may still come, "none" when nobody answered;
-- nil when it was not asked, or was answered.
function ns.GuildState(spell)
	if not (asked[spell] and Live()) or next(answers[spell]) then return nil end
	return time() - asked[spell] < LISTEN and "asking" or "none"
end

function ns.GuildAsk(spell)
	if not Live() then return false end
	if not Clean(Safe(IsInGuild)) then
		W.Print(L.GUILD_NONE)
		return false
	end
	local wait = ASK_EVERY - (time() - lastAsk)
	if wait > 0 then
		W.Print(L.GUILD_SOON:format(wait))
		return false
	end
	lastAsk = time()
	answers[spell], asked[spell] = {}, lastAsk
	channel:Send("?" .. spell, "GUILD")
	C_Timer.After(LISTEN + 1, ns.Changed) -- (nobody answered: said then)
	ns.Changed()
	return true
end

-- (as the game showed your books: a recipe of this world the data does not have counts too)
local function Knows(spell)
	for _, book in pairs(ns.DB().seen) do
		local row = type(book) == "table" and book.recipes and book.recipes[spell]
		if row and row.l then return true end
	end
	return false
end

local function OnMessage(sender, text, chatType)
	if not Live() then return end
	local kind, number = text:match("^([?!])(%d+)$")
	local spell = tonumber(number)
	-- (a question comes from the guild, an answer to you alone: anything else is not one of ours)
	if not spell or chatType ~= (kind == "?" and "GUILD" or "WHISPER") then return end
	local short = Ambiguate and Ambiguate(sender, "short") or sender
	if kind == "!" then
		-- (only for a question you asked: an answer nobody asked for is let go)
		if not answers[spell] then return end
		answers[spell][short] = true
		return ns.Changed()
	end
	if short == Clean(Safe(UnitName, "player")) or not Knows(spell) then return end
	C_Timer.After(math.random() * MOST_WAIT, function()
		channel:Send("!" .. spell, "WHISPER", sender)
	end)
end

function ns.InitGuild()
	channel = U.AddonChannel(PREFIX)
	channel:On(OnMessage)
end
