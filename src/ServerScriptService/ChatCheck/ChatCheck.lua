--[[
	ChatCheck (server): who may chat, and who may chat with whom.

	A small wrapper over two TextChatService calls:
	  TextChatService:CanUserChatAsync(userId)                -- may this player chat at all?
	  TextChatService:CanUsersChatAsync(userIdFrom, userIdTo) -- may messages go from one player to the other?
	Both yield, both can fail, both error when a user is not in this server, and CanUsersChatAsync works only in
	server Scripts. This module adds:
	  * pcall with retries. When Roblox can't answer, the answer is "no" (fail closed);
	  * a cache that keeps only "yes" answers, for a short time. A "no" is asked again every time: it can turn
	    into "yes" during the session, for example after the player completes an age check;
	  * a short wait right after a player joins: answers given while a player is still joining can be wrong;
	  * a reason code with every answer. ReplicatedStorage.ChatCheck.Reasons turns it into text for your UI.

	The API only answers yes or no. It never says WHY (no age check, account settings, parental controls, age
	groups or a block), so the reason codes say what was checked, never why Roblox said no.

	Usage (Script):
		local ChatCheck = require(game.ServerScriptService.ChatCheck.ChatCheck)
		local ok, reason = ChatCheck.canChat(player)             -- false, "chat_off" = chat is off for this account
		local ok2, reason2 = ChatCheck.canChatWith(alice, bob)   -- may Alice's text reach Bob?
		local shown, hidden = ChatCheck.filterViewers(author, Players:GetPlayers())
]]

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

export type Reason = "ok" | "chat_off" | "cannot_reach" | "not_in_server" | "bad_player" | "error"

local ChatCheck = {}

ChatCheck.Settings = {
	-- How long a "yes" is remembered. A "no" is never remembered.
	YesCacheSeconds = 60,
	-- Tries per question when the call errors (network, throttling). The pause grows: 0.5 s, 1 s, ...
	Attempts = 3,
	RetryDelay = 0.5,
	-- Questions about a player who joined less than this many seconds ago wait until then.
	JoinGraceSeconds = 5,
}

local robloxApi = {
	canUserChat = function(userId: number): boolean
		return TextChatService:CanUserChatAsync(userId)
	end,
	canUsersChat = function(fromId: number, toId: number): boolean
		return TextChatService:CanUsersChatAsync(fromId, toId)
	end,
}
local api = robloxApi

local clock = os.clock
local yesUntil: { [string]: number } = {} -- [cache key] = clock time the "yes" expires
local joinedAt: { [number]: number } = {} -- [userId] = clock time the player joined

local function userIdOf(player: any): number?
	if typeof(player) == "Instance" then
		return if player:IsA("Player") then player.UserId else nil
	elseif type(player) == "table" and type(player.UserId) == "number" then
		return player.UserId -- test doubles
	end
	return nil
end

local function isPlayerInServer(player: any): boolean
	return typeof(player) == "Instance" and player:IsA("Player") and player.Parent == Players
end
local inServer = isPlayerInServer

local function waitUntilJoined(userId: number)
	local t = joinedAt[userId]
	if t then
		local left = ChatCheck.Settings.JoinGraceSeconds - (clock() - t)
		if left > 0 then
			task.wait(left)
		end
	end
end

-- Calls fn(...) with retries. Returns answered, yes.
local function ask(fn, ...): (boolean, boolean)
	local settings = ChatCheck.Settings
	local attempts = math.max(1, settings.Attempts)
	local lastError
	for attempt = 1, attempts do
		local ok, answer = pcall(fn, ...)
		if ok and type(answer) == "boolean" then
			return true, answer
		end
		lastError = if ok then "unexpected answer " .. tostring(answer) else answer
		if attempt < attempts then
			task.wait(settings.RetryDelay * attempt)
		end
	end
	warn("[ChatCheck] Roblox did not answer:", lastError)
	return false, false
end

local function cachedYes(key: string): boolean
	local expires = yesUntil[key]
	if expires and clock() < expires then
		return true
	end
	yesUntil[key] = nil
	return false
end

local function rememberYes(key: string)
	yesUntil[key] = clock() + ChatCheck.Settings.YesCacheSeconds
end

-- May this player chat at all? Returns allowed, reason.
-- reason: "ok" | "chat_off" (chat is off for this account) | "not_in_server" | "bad_player" | "error"
function ChatCheck.canChat(player: any): (boolean, Reason)
	local userId = userIdOf(player)
	if not userId then
		return false, "bad_player"
	end
	if not inServer(player) then
		return false, "not_in_server"
	end
	local key = "u" .. userId
	if cachedYes(key) then
		return true, "ok"
	end
	waitUntilJoined(userId)
	local answered, yes = ask(api.canUserChat, userId)
	if not answered then
		return false, if inServer(player) then "error" else "not_in_server"
	end
	if yes then
		rememberYes(key)
		return true, "ok"
	end
	return false, "chat_off"
end

-- May text from `from` reach `to`? Same rule TextChannel uses to deliver chat messages.
-- Returns allowed, reason: "ok" | "cannot_reach" | "not_in_server" | "bad_player" | "error"
function ChatCheck.canChatWith(from: any, to: any): (boolean, Reason)
	local fromId, toId = userIdOf(from), userIdOf(to)
	if not fromId or not toId then
		return false, "bad_player"
	end
	if not inServer(from) or not inServer(to) then
		return false, "not_in_server"
	end
	local key = "p" .. fromId .. ">" .. toId
	if cachedYes(key) then
		return true, "ok"
	end
	waitUntilJoined(fromId)
	waitUntilJoined(toId)
	local answered, yes = ask(api.canUsersChat, fromId, toId)
	if not answered then
		return false, if inServer(from) and inServer(to) then "error" else "not_in_server"
	end
	if yes then
		rememberYes(key)
		return true, "ok"
	end
	return false, "cannot_reach"
end

-- Splits `viewers` into the players who may see text written by `author` and the ones who may not.
-- The author is always in `shown`. Checks run in parallel; the call yields until all are answered.
function ChatCheck.filterViewers(author: any, viewers: { any }): ({ any }, { any })
	local allowed = table.create(#viewers, false)
	local pending = 0
	local waiting = false
	local thread = coroutine.running()
	for i, viewer in viewers do
		if viewer == author then
			allowed[i] = true
		else
			pending += 1
			task.spawn(function()
				local ok, yes = pcall(ChatCheck.canChatWith, author, viewer)
				allowed[i] = ok and yes == true
				pending -= 1
				if pending == 0 and waiting then
					task.spawn(thread)
				end
			end)
		end
	end
	if pending > 0 then
		waiting = true
		coroutine.yield()
	end
	local shown, hidden = {}, {}
	for i, viewer in viewers do
		table.insert(if allowed[i] then shown else hidden, viewer)
	end
	return shown, hidden
end

local function forget(userId: number)
	joinedAt[userId] = nil
	for key in table.clone(yesUntil) do
		if key == "u" .. userId then
			yesUntil[key] = nil
		else
			local a, b = string.match(key, "^p(%-?%d+)>(%-?%d+)$")
			if tonumber(a) == userId or tonumber(b) == userId then
				yesUntil[key] = nil
			end
		end
	end
end

Players.PlayerAdded:Connect(function(player)
	joinedAt[player.UserId] = clock()
end)
Players.PlayerRemoving:Connect(function(player)
	forget(player.UserId)
end)
for _, player in Players:GetPlayers() do
	-- Join time unknown: count from now (at worst one short wait).
	joinedAt[player.UserId] = clock()
end

-- Test hooks (used by tests/ChatCheckTest). Do not call these in your game.
function ChatCheck._setApi(fake)
	api = fake or robloxApi
end
function ChatCheck._setClock(fn)
	clock = fn or os.clock
end
function ChatCheck._setInServer(fn)
	inServer = fn or isPlayerInServer
end
function ChatCheck._markJoined(player: any)
	local userId = userIdOf(player)
	if userId then
		joinedAt[userId] = clock()
	end
end
function ChatCheck._reset()
	table.clear(yesUntil)
	table.clear(joinedAt)
end

return ChatCheck
