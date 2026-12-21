-- Chat Check Starter self-test (server). Prints "[ChatCheckTest] PASS/FAIL ..." lines and
-- "[ChatCheckTest] done: N failure(s)". Runs in a Studio Play session with one player.
-- Parts 1-3 use a stand-in for the Roblox API (Studio has only one player); part 4 uses the real API.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local TextChatService = game:GetService("TextChatService")

local function log(...)
	print("[ChatCheckTest]", ...)
end
local failures = 0
local function check(name, condition, detail)
	if condition then
		log("PASS", name, detail or "")
	else
		failures += 1
		log("FAIL", name, detail or "")
	end
end

local folder = ServerScriptService:WaitForChild("ChatCheck")
local ChatCheck = require(folder:WaitForChild("ChatCheck"))
local PlayerText = require(folder:WaitForChild("PlayerText"))
local Reasons = require(ReplicatedStorage:WaitForChild("ChatCheck"):WaitForChild("Reasons"))

local report = Instance.new("RemoteEvent")
report.Name = "ChatCheckTestReport"
report.Parent = ReplicatedStorage
local clientReports = {}
report.OnServerEvent:Connect(function(_, key, value)
	if type(key) == "string" then
		clientReports[key] = value
		log("client:", key, "=", tostring(value))
	end
end)

local function waitForReport(key, seconds)
	local deadline = os.clock() + seconds
	while clientReports[key] == nil and os.clock() < deadline do
		task.wait(0.1)
	end
	return clientReports[key]
end

local player = Players:GetPlayers()[1] or Players.PlayerAdded:Wait()

-- Stand-in API -----------------------------------------------------------------------------------------------
local fake = { users = {}, pairs = {}, calls = 0, failNext = 0, delay = 0 }
local function fakeAsk(answer)
	fake.calls += 1
	if fake.delay > 0 then
		task.wait(fake.delay)
	end
	if fake.failNext > 0 then
		fake.failNext -= 1
		error("HTTP 500 (test error, expected)")
	end
	if answer == "error" then
		error("HTTP 500 (test error, expected)")
	end
	return answer == true
end
local fakeApi = {
	canUserChat = function(userId)
		return fakeAsk(fake.users[userId])
	end,
	canUsersChat = function(from, to)
		return fakeAsk(fake.pairs[from .. ">" .. to])
	end,
}
local fakeNow = 0
local function useFakes()
	ChatCheck._reset()
	ChatCheck._setApi(fakeApi)
	ChatCheck._setClock(function()
		return fakeNow
	end)
	ChatCheck._setInServer(function(p)
		return type(p) == "table" and p.InServer ~= false
	end)
	PlayerText._reset()
	PlayerText._setClock(function()
		return fakeNow
	end)
	ChatCheck.Settings.RetryDelay = 0
	ChatCheck.Settings.JoinGraceSeconds = 0
	table.clear(fake.users)
	table.clear(fake.pairs)
	fake.calls, fake.failNext, fake.delay = 0, 0, 0
end
local function useRoblox()
	ChatCheck._reset()
	ChatCheck._setApi(nil)
	ChatCheck._setClock(nil)
	ChatCheck._setInServer(nil)
	ChatCheck.Settings.RetryDelay = 0.5
	ChatCheck.Settings.JoinGraceSeconds = 5
	PlayerText._reset()
	PlayerText._setClock(nil)
	PlayerText._setFilter(nil)
	PlayerText._setSend(nil)
	PlayerText._setPlayers(nil)
end

local A, B, C, D = { UserId = 101 }, { UserId = 102 }, { UserId = 103 }, { UserId = 104 }

-- 1. canChat: cache, retries, fail closed ------------------------------------------------------------------
useFakes()
do
	fake.users[101] = true
	local ok1 = ChatCheck.canChat(A)
	local ok2 = ChatCheck.canChat(A)
	check("yes answer", ok1 == true and ok2 == true)
	check("yes is cached", fake.calls == 1, fake.calls .. " call(s) for 2 questions")

	fake.calls = 0
	fake.users[102] = false
	local okB, reasonB = ChatCheck.canChat(B)
	ChatCheck.canChat(B)
	check("no answer gives chat_off", okB == false and reasonB == "chat_off", tostring(reasonB))
	check("no is never cached", fake.calls == 2, fake.calls .. " call(s) for 2 questions")

	fake.users[102] = true -- for example, the player completed an age check
	check("no turns into yes during the session", (ChatCheck.canChat(B)) == true)

	fakeNow += ChatCheck.Settings.YesCacheSeconds + 1
	fake.users[101] = false
	local okA = ChatCheck.canChat(A)
	check("cached yes expires", okA == false)

	fake.calls, fake.failNext = 0, 2
	fake.users[103] = true
	local okC, reasonC = ChatCheck.canChat(C)
	check("retries after errors", okC == true and fake.calls == 3, reasonC .. ", " .. fake.calls .. " calls")

	fake.calls, fake.failNext = 0, 99
	ChatCheck._reset()
	local okE, reasonE = ChatCheck.canChat(C)
	check("Roblox can't answer: fail closed", okE == false and reasonE == "error" and fake.calls == 3,
		reasonE .. ", " .. fake.calls .. " calls")
	fake.failNext = 0
	check("a failed answer is not cached", (ChatCheck.canChat(C)) == true)

	fake.calls = 0
	local gone = { UserId = 105, InServer = false }
	local okG, reasonG = ChatCheck.canChat(gone)
	check("player not in server: no API call", okG == false and reasonG == "not_in_server" and fake.calls == 0, reasonG)
	local okN, reasonN = ChatCheck.canChat(nil)
	check("bad player", okN == false and reasonN == "bad_player", reasonN)
end

-- 2. canChatWith and filterViewers -------------------------------------------------------------------------
useFakes()
do
	fake.pairs["101>102"] = true
	fake.pairs["102>101"] = false
	local ab, reasonAB = ChatCheck.canChatWith(A, B)
	local ba, reasonBA = ChatCheck.canChatWith(B, A)
	check("pair A->B allowed", ab == true, reasonAB)
	check("pair B->A refused (direction matters)", ba == false and reasonBA == "cannot_reach", reasonBA)

	fake.pairs["101>103"] = false
	fake.pairs["101>104"] = "error"
	local shown, hidden = ChatCheck.filterViewers(A, { A, B, C, D })
	local names = {}
	for _, p in shown do
		table.insert(names, tostring(p.UserId))
	end
	check("filterViewers: author + allowed only", #shown == 2 and shown[1] == A and shown[2] == B and #hidden == 2,
		"shown " .. table.concat(names, ","))

	ChatCheck._reset()
	fake.delay = 0.2
	local many = {}
	for i = 1, 20 do
		local p = { UserId = 200 + i }
		fake.pairs["101>" .. p.UserId] = i % 2 == 0
		table.insert(many, p)
	end
	local t0 = os.clock()
	local shownMany = ChatCheck.filterViewers(A, many)
	local took = os.clock() - t0
	check("20 viewers checked in parallel", #shownMany == 10 and took < 1.5,
		string.format("%d shown, %.2f s (one call takes 0.2 s)", #shownMany, took))
	fake.delay = 0

	-- right after a join, questions wait (answers during the join can be wrong)
	ChatCheck._setClock(nil)
	ChatCheck.Settings.JoinGraceSeconds = 0.5
	local newcomer = { UserId = 300 }
	fake.users[300] = true
	ChatCheck._markJoined(newcomer)
	local t1 = os.clock()
	ChatCheck.canChat(newcomer)
	local waited = os.clock() - t1
	check("waits out the join", waited >= 0.4, string.format("waited %.2f s of 0.5", waited))
	ChatCheck.Settings.JoinGraceSeconds = 0
end

-- 3. PlayerText (sign / pet name example) with a stand-in filter ------------------------------------------
useFakes()
do
	local sent = {}
	local filterCalls = 0
	PlayerText._reset()
	PlayerText._setFilter(function(text)
		filterCalls += 1
		return "[f]" .. text
	end)
	PlayerText._setSend(function(viewer, key, text)
		table.insert(sent, { viewer = viewer, key = key, text = text })
	end)
	local everyone = { A, B, C, D }
	PlayerText._setPlayers(function()
		return everyone
	end)
	fake.users[101], fake.users[103] = true, false
	fake.pairs["101>102"] = true
	fake.pairs["101>103"] = false
	fake.pairs["101>104"] = false

	check("bad type", PlayerText.submit(A, "Sign", 12345).reason == "bad_type")
	check("empty", PlayerText.submit(A, "Sign", "   \n ").reason == "empty")
	check("too long", PlayerText.submit(A, "Sign", string.rep("a", 21), 20).reason == "too_long")
	check("huge payload", PlayerText.submit(A, "Sign", string.rep("a", 200000)).reason == "too_long")
	check("no key", PlayerText.submit(A, nil, "hi").reason == "unknown_target")

	local refused = PlayerText.submit(C, "Sign", "hello")
	check("author who can't chat: refused before the filter", refused.reason == "chat_off" and filterCalls == 0,
		tostring(refused.reason))
	check("chat_off has UI text", Reasons.describe(refused.reason):find("Chat is off", 1, true) ~= nil,
		Reasons.describe(refused.reason))

	table.clear(sent)
	local r = PlayerText.submit(A, "Sign", "  hello  ")
	local got = {}
	for _, s in sent do
		got[s.viewer.UserId] = s.text == nil and "default" or s.text
	end
	check("filtered text goes to allowed players only",
		r.ok and r.text == "[f]hello" and got[101] == "[f]hello" and got[102] == "[f]hello"
			and got[103] == "default" and got[104] == "default",
		string.format("shownTo=%s hiddenFrom=%s", tostring(r.shownTo), tostring(r.hiddenFrom)))

	-- D can now chat with A (a "no" turned into "yes"): the recheck sends the text
	table.clear(sent)
	fake.pairs["101>104"] = true
	PlayerText.recheck()
	check("recheck: text reaches a player who is now allowed", #sent == 1 and sent[1].viewer == D
		and sent[1].text == "[f]hello", #sent .. " sent")

	-- B writes on the same sign; C, who saw nothing, and A (B->A refused) get the default
	fake.users[102] = true
	fake.pairs["102>101"] = false
	fake.pairs["102>103"] = true
	fake.pairs["102>104"] = false
	table.clear(sent)
	local r2 = PlayerText.submit(B, "Sign", "mine now")
	got = {}
	for _, s in sent do
		got[s.viewer.UserId] = s.text == nil and "default" or s.text
	end
	check("new text replaces the old one; hidden players get the default",
		r2.ok and got[101] == "default" and got[102] == "[f]mine now" and got[103] == "[f]mine now" and got[104] == "default")

	table.clear(sent)
	PlayerText.removeAuthor(B)
	check("author leaves: text cleared for everyone", #sent == 4 and sent[1].text == nil and PlayerText.get("Sign") == nil,
		#sent .. " sent")

	for code in Reasons.Text do
		if Reasons.describe(code) == "" then
			check("UI text for " .. code, false)
		end
	end
	check("unknown reason has a fallback text", Reasons.describe("something_new") ~= "")
end

-- 3c. One change per player per minute (server-side limit), with a stand-in clock -------------------------
useFakes()
do
	PlayerText._setFilter(function(text)
		return if text == "fail" then nil else text
	end)
	PlayerText._setSend(function() end)
	local everyone = { A, B }
	PlayerText._setPlayers(function()
		return everyone
	end)
	fake.users[101], fake.users[102] = true, true
	fake.pairs["101>102"], fake.pairs["102>101"] = true, true
	check("limit is 60 s", PlayerText.Settings.CooldownSeconds == 60)

	-- two players talk through a sign: one message every 3 s for 57 s
	local shown = 0
	for i = 0, 19 do
		fakeNow = 1000 + i * 3
		if PlayerText.submit(i % 2 == 0 and A or B, "Sign", "message " .. i).ok then
			shown += 1
		end
	end
	check("conversation through a sign: 20 messages in 57 s", shown == 2, shown .. " of 20 shown")

	-- a client that skips the UI timer and calls the server 20 times in 1 s
	PlayerText._reset()
	local accepted = 0
	for i = 0, 19 do
		fakeNow = 2000 + i * 0.05
		if PlayerText.submit(A, "Sign", "spam " .. i).ok then
			accepted += 1
		end
	end
	check("20 calls in 1 s: 1 accepted", accepted == 1, accepted .. " of 20")

	PlayerText._reset()
	fakeNow = 3000
	check("first change", PlayerText.submit(A, "Sign", "one").ok == true)
	fakeNow = 3030
	local r = PlayerText.submit(A, "Sign", "two")
	check("second change after 30 s refused", r.reason == "cooldown" and r.wait == 30,
		tostring(r.reason) .. " wait=" .. tostring(r.wait))
	check("cooldown UI text", Reasons.describe(r.reason, r.wait) == "One change per minute. Try again in 30 s.",
		Reasons.describe(r.reason, r.wait))
	check("waitFor for the UI", PlayerText.waitFor(A) == 30, tostring(PlayerText.waitFor(A)))
	fakeNow = 3035
	local rPet = PlayerText.submit(A, "Pet", "Rex")
	check("shared by every key: pet name right after the sign", rPet.reason == "cooldown" and rPet.wait == 25,
		tostring(rPet.reason) .. " wait=" .. tostring(rPet.wait))
	check("another player is not limited", PlayerText.submit(B, "Pet", "Rex").ok == true)
	PlayerText.removeAuthor(A)
	fakeNow = 3040
	check("leaving and rejoining doesn't reset it", PlayerText.submit(A, "Sign", "back").reason == "cooldown")
	fakeNow = 3060
	check("after 60 s: allowed again", PlayerText.submit(A, "Pet", "Rex").ok == true)

	PlayerText._reset()
	fakeNow = 4000
	PlayerText.submit(A, "Sign", 12345)
	PlayerText.submit(A, "Sign", "   ")
	PlayerText.submit(A, "Sign", string.rep("a", 61))
	fake.users[103] = false
	PlayerText.submit(C, "Sign", "hi")
	fake.users[103] = true
	check("refused input doesn't start the limit", PlayerText.submit(A, "Sign", "ok").ok == true
		and PlayerText.submit(C, "Sign", "hi").ok == true)

	PlayerText._reset()
	fakeNow = 5000
	local failed = PlayerText.submit(B, "Sign", "fail")
	local after = PlayerText.submit(B, "Sign", "fine")
	check("a failed filter still starts the limit", failed.reason == "filter_failed" and after.reason == "cooldown",
		tostring(failed.reason) .. ", then " .. tostring(after.reason))
end

-- 3b. filterViewers yields inside a RemoteFunction call (the real use) -------------------------------------
local invoke = Instance.new("RemoteFunction")
invoke.Name = "ChatCheckTestInvoke"
invoke.OnServerInvoke = function()
	local viewers = {}
	for i = 1, 6 do
		local p = { UserId = 400 + i }
		fake.pairs["101>" .. p.UserId] = i <= 3
		table.insert(viewers, p)
	end
	fake.delay = 0.2
	local shown = ChatCheck.filterViewers(A, viewers)
	fake.delay = 0
	return #shown
end
invoke.Parent = ReplicatedStorage
useFakes()
player:SetAttribute("ChatCheckTestPhase", "invoke")
local invoked = waitForReport("invokeResult", 10)
check("filterViewers inside OnServerInvoke", invoked == 3, tostring(invoked))

-- 4. The real Roblox API in this Studio session -------------------------------------------------------------
useRoblox()
log("Studio session: player", player.Name, "UserId", player.UserId, "ChatVersion", tostring(TextChatService.ChatVersion))
do
	local okRaw, raw = pcall(function()
		return TextChatService:CanUserChatAsync(player.UserId)
	end)
	log("raw CanUserChatAsync(you) ->", okRaw, tostring(raw))
	local okSelf, self = pcall(function()
		return TextChatService:CanUsersChatAsync(player.UserId, player.UserId)
	end)
	log("raw CanUsersChatAsync(you, you) ->", okSelf, tostring(self))
	local okOther, other = pcall(function()
		return TextChatService:CanUserChatAsync(1) -- a user who is not in this server
	end)
	-- The docs say this errors. Logged, not checked: ChatCheck never asks about players who aren't here.
	log("raw CanUserChatAsync(user not in server) ->", okOther, tostring(other))

	local t0 = os.clock()
	local canChat, reason = ChatCheck.canChat(player)
	log(string.format("ChatCheck.canChat(you) -> %s %s (%.2f s)", tostring(canChat), reason, os.clock() - t0))
	check("real canChat answers", reason == "ok" or reason == "chat_off", reason)

	if canChat then
		local result = PlayerText.submit(player, "DemoSign", "Hello from the test", 60)
		log("real filter + sign:", result.ok, result.reason or "", result.text and string.format("%q", result.text) or "")
		check("real filter returns text", result.ok == true and type(result.text) == "string", tostring(result.reason))
		player:SetAttribute("ChatCheckTestExpect", result.text)
		player:SetAttribute("ChatCheckTestPhase", "sign")
		local drawn = waitForReport("signText", 10)
		check("the client draws the filtered text on the sign", drawn == result.text, tostring(drawn))

		player:SetAttribute("ChatCheckTestPhase", "remote")
		local first = waitForReport("petReplyFirst", 15)
		local left = if type(first) == "string" then tonumber(first:match("^cooldown (%d+)$")) else nil
		check("demo remote: pet name right after the sign refused (one change per minute)",
			left ~= nil and left >= 55 and left <= 60, tostring(first))
		local badReply = waitForReport("badKeyReply", 5)
		check("demo remote: unknown key refused", badReply == "unknown_target", tostring(badReply))

		PlayerText._reset() -- ends the minute so the demo remote can rename the pet
		player:SetAttribute("ChatCheckTestPhase", "remote2")
		local petReply = waitForReport("petReply", 15)
		check("demo remote: pet renamed once the minute is over", petReply == "ok", tostring(petReply))
		local petText = waitForReport("petText", 5)
		check("the client draws the pet name", type(petText) == "string" and petText ~= "Pet", tostring(petText))
	else
		log("SKIP real sign test: CanUserChatAsync says this Studio account can't chat")
		player:SetAttribute("ChatCheckTestPhase", "remote-chat-off")
		local reply = waitForReport("petReply", 15)
		check("demo remote refuses an account that can't chat", reply == "chat_off", tostring(reply))
	end
	local clientOwn = waitForReport("clientCanUserChat", 5)
	log("client CanUserChatAsync(own UserId) ->", tostring(clientOwn))
	local clientPair = waitForReport("clientCanUsersChat", 5)
	log("client CanUsersChatAsync(you, you) ->", tostring(clientPair))
end

log(string.format("done: %d failure(s)", failures))
