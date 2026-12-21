--[[
	PlayerText (server): an example of text other players see, such as a sign or a pet name, built on ChatCheck.

	PlayerText.submit(author, key, text, maxLength) does, in this order:
	  1. input checks: a string, not empty, not longer than maxLength characters;
	  2. the author must be allowed to chat (CanUserChatAsync). If not, nobody sees the text;
	  3. one change per player every Settings.CooldownSeconds (60), on the server, shared by every key: a pet name
	     right after a sign waits too. Roblox asks for at least one minute between submissions; a timer in the
	     client UI doesn't count. Refused input (steps 1-2) doesn't start the timer; a failed filter does;
	     leaving and rejoining doesn't reset it;
	  4. TextService:FilterStringAsync + TextFilterResult:GetNonChatStringForBroadcastAsync;
	  5. the filtered text is sent only to players the author may chat with (CanUsersChatAsync).
	     Everyone else keeps seeing your default text (their client gets nil).
	`key` says WHICH sign or pet ("Sign_12", "Pet_" .. userId). Clients get (key, text or nil) on
	ReplicatedStorage.ChatCheckText and draw it (see StarterPlayerScripts.ChatCheckDemo).

	Players who join later, and players who could not see the text before (a "no" can turn into a "yes", for
	example after an age check), are checked again every RecheckSeconds. When the author leaves, their texts
	are cleared for everyone.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local ChatCheck = require(script.Parent.ChatCheck)

local PlayerText = {}

PlayerText.Settings = {
	DefaultMaxLength = 60,
	-- One change of text other players see, per player, per this many seconds, shared by every key.
	-- Roblox asks for at least 60.
	CooldownSeconds = 60,
	-- How often players who can't see a text yet are checked again.
	RecheckSeconds = 30,
}

type Entry = { author: any, text: string, seen: { [any]: boolean } }
local current: { [string]: Entry } = {}
local lastChange: { [number]: number } = {} -- [userId] = clock time of the last change that passed the checks
local clock = os.clock

local remote = ReplicatedStorage:FindFirstChild("ChatCheckText")
if not remote then
	remote = Instance.new("RemoteEvent")
	remote.Name = "ChatCheckText"
	remote.Parent = ReplicatedStorage
end
PlayerText.Remote = remote

-- Default filter: returns the filtered text, or nil if filtering failed.
local function robloxFilter(text: string, userId: number): string?
	local ok, result = pcall(function()
		return TextService:FilterStringAsync(text, userId, Enum.TextFilterContext.PublicChat)
	end)
	if not ok then
		return nil
	end
	local ok2, broadcast = pcall(function()
		return result:GetNonChatStringForBroadcastAsync()
	end)
	return if ok2 and type(broadcast) == "string" then broadcast else nil
end
local filter = robloxFilter

local function robloxSend(viewer: Player, key: string, text: string?)
	remote:FireClient(viewer, key, text)
end
local send = robloxSend

local function robloxPlayers(): { any }
	return Players:GetPlayers()
end
local listPlayers = robloxPlayers

-- Control characters become spaces; spaces at both ends are trimmed. Emoji and other UTF-8 text stay.
local function clean(text: string): string
	text = text:gsub("%c", " ")
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	return text
end

-- Seconds `player` still has to wait before the next change (0 = can change now). For your UI.
function PlayerText.waitFor(player: any): number
	local last = player and lastChange[player.UserId]
	if not last then
		return 0
	end
	local left = PlayerText.Settings.CooldownSeconds - (clock() - last)
	return if left > 0 then math.ceil(left) else 0
end

-- Returns { ok = true, text = filtered, shownTo = n, hiddenFrom = n }
--      or { ok = false, reason = "cooldown", wait = seconds }
--      or { ok = false, reason = "bad_type" | "empty" | "too_long" | "chat_off" | "filter_failed" | ... }
function PlayerText.submit(author: any, key: string, text: any, maxLength: number?)
	if type(key) ~= "string" or key == "" then
		return { ok = false, reason = "unknown_target" }
	end
	if type(text) ~= "string" then
		return { ok = false, reason = "bad_type" }
	end
	if #text > 1000 then -- refuse huge payloads before doing any work on them
		return { ok = false, reason = "too_long" }
	end
	text = clean(text)
	if text == "" then
		return { ok = false, reason = "empty" }
	end
	local max = maxLength or PlayerText.Settings.DefaultMaxLength
	local length = utf8.len(text)
	if not length or length > max then
		return { ok = false, reason = "too_long", max = max }
	end

	-- Roblox: if a player can't chat, they can't write text other players see either.
	local canChat, reason = ChatCheck.canChat(author)
	if not canChat then
		return { ok = false, reason = reason }
	end

	-- One change per player per minute. Checked right here, after the last yield, so two requests sent at the
	-- same time can't both pass.
	local cooldown = PlayerText.Settings.CooldownSeconds
	local now = clock()
	local last = lastChange[author.UserId]
	if last and now - last < cooldown then
		return { ok = false, reason = "cooldown", wait = math.ceil(cooldown - (now - last)) }
	end
	-- The timer starts now, even if filtering fails: a failed attempt must not allow instant retries.
	lastChange[author.UserId] = now

	local filtered = filter(text, author.UserId)
	if type(filtered) ~= "string" then
		return { ok = false, reason = "filter_failed" }
	end

	local entry: Entry = { author = author, text = filtered, seen = {} }
	current[key] = entry
	local shown, hidden = ChatCheck.filterViewers(author, listPlayers())
	if current[key] ~= entry then
		-- A newer text for the same key arrived while we were checking: that one wins.
		return { ok = true, text = filtered, shownTo = 0, hiddenFrom = 0, replaced = true }
	end
	for _, viewer in shown do
		entry.seen[viewer] = true
		send(viewer, key, filtered)
	end
	for _, viewer in hidden do
		send(viewer, key, nil) -- they may still see an older text on this key
	end
	return { ok = true, text = filtered, shownTo = #shown, hiddenFrom = #hidden }
end

-- Sends texts to players who couldn't see them before, if Roblox now allows it. Runs every RecheckSeconds and
-- when a player joins.
function PlayerText.recheck()
	for key, entry in table.clone(current) do
		local unseen = {}
		for _, viewer in listPlayers() do
			if not entry.seen[viewer] then
				table.insert(unseen, viewer)
			end
		end
		if #unseen > 0 then
			local shown = ChatCheck.filterViewers(entry.author, unseen)
			if current[key] == entry then
				for _, viewer in shown do
					entry.seen[viewer] = true
					send(viewer, key, entry.text)
				end
			end
		end
	end
end

-- Removes the text on `key` for everyone (they see your default text again).
function PlayerText.clear(key: string)
	if current[key] then
		current[key] = nil
		for _, viewer in listPlayers() do
			send(viewer, key, nil)
		end
	end
end

-- The filtered text currently on `key` and its author, or nil.
function PlayerText.get(key: string): (string?, any)
	local entry = current[key]
	if entry then
		return entry.text, entry.author
	end
	return nil, nil
end

function PlayerText.removeAuthor(player: any)
	for key, entry in table.clone(current) do
		if entry.author == player then
			PlayerText.clear(key)
		end
	end
	for _, entry in current do
		entry.seen[player] = nil
	end
end

Players.PlayerAdded:Connect(function()
	task.spawn(PlayerText.recheck) -- ChatCheck waits out the join by itself
end)
Players.PlayerRemoving:Connect(PlayerText.removeAuthor)

-- Forgets timers that ran out. They are kept while running even after the player leaves, so leaving and
-- rejoining doesn't reset the limit.
local function prune()
	local now = clock()
	for userId, t in table.clone(lastChange) do
		if now - t >= PlayerText.Settings.CooldownSeconds then
			lastChange[userId] = nil
		end
	end
end

task.spawn(function()
	while true do
		task.wait(PlayerText.Settings.RecheckSeconds)
		prune()
		PlayerText.recheck()
	end
end)

-- Test hooks (used by tests/ChatCheckTest). Do not call these in your game.
function PlayerText._setClock(fn)
	clock = fn or os.clock
end
function PlayerText._setFilter(fn)
	filter = fn or robloxFilter
end
function PlayerText._setSend(fn)
	send = fn or robloxSend
end
function PlayerText._setPlayers(fn)
	listPlayers = fn or robloxPlayers
end
function PlayerText._reset()
	table.clear(current)
	table.clear(lastChange)
end

return PlayerText
