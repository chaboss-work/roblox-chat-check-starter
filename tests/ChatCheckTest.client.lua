-- Chat Check Starter self-test (client part). Follows the server test through its phases and reports back.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local CollectionService = game:GetService("CollectionService")

local player = Players.LocalPlayer
local report = ReplicatedStorage:WaitForChild("ChatCheckTestReport", 60)

local function short(value)
	local s = tostring(value)
	return #s > 160 and s:sub(1, 160) .. "..." or s
end

-- What the API does when a LocalScript calls it (docs: CanUserChatAsync for your own UserId only,
-- CanUsersChatAsync only in server Scripts).
task.spawn(function()
	local ok, value = pcall(function()
		return TextChatService:CanUserChatAsync(player.UserId)
	end)
	report:FireServer("clientCanUserChat", (ok and "" or "error: ") .. short(value))
	local ok2, value2 = pcall(function()
		return TextChatService:CanUsersChatAsync(player.UserId, player.UserId)
	end)
	report:FireServer("clientCanUsersChat", (ok2 and "" or "error: ") .. short(value2))
end)

local function waitPhase(names, seconds)
	local deadline = os.clock() + seconds
	while os.clock() < deadline do
		local phase = player:GetAttribute("ChatCheckTestPhase")
		if table.find(names, phase) then
			return phase
		end
		task.wait(0.1)
	end
	return nil
end

local function labelFor(key)
	for _, textLabel in CollectionService:GetTagged("ChatCheckLabel") do
		if textLabel:GetAttribute("ChatCheckKey") == key then
			return textLabel
		end
	end
	return nil
end

local function waitText(key, wanted, seconds)
	local deadline = os.clock() + seconds
	local textLabel
	while os.clock() < deadline do
		textLabel = labelFor(key)
		if textLabel and (wanted == nil and textLabel.Text ~= textLabel:GetAttribute("ChatCheckDefault")
			or textLabel.Text == wanted) then
			break
		end
		task.wait(0.1)
	end
	return textLabel and textLabel.Text or "(no label)"
end

if waitPhase({ "invoke" }, 30) then
	local ok, n = pcall(function()
		return ReplicatedStorage:WaitForChild("ChatCheckTestInvoke"):InvokeServer()
	end)
	report:FireServer("invokeResult", ok and n or ("error: " .. short(n)))
end

local submit = ReplicatedStorage:WaitForChild("ChatCheckSubmit", 30)

-- "ok", "cooldown 59", "chat_off", ...
local function send(key, text)
	local ok, result = pcall(function()
		return submit:InvokeServer(key, text)
	end)
	if not ok or type(result) ~= "table" then
		return "error: " .. short(result)
	end
	if result.ok then
		return "ok"
	end
	return tostring(result.reason) .. (result.wait and (" " .. tostring(result.wait)) or "")
end

local phase = waitPhase({ "sign", "remote-chat-off" }, 60)
if phase == "sign" then
	report:FireServer("signText", waitText("DemoSign", player:GetAttribute("ChatCheckTestExpect"), 8))
	phase = waitPhase({ "remote" }, 30)
end
if phase == "remote" then
	report:FireServer("petReplyFirst", send("DemoPet", "Rex")) -- right after the sign: one change per minute
	report:FireServer("badKeyReply", send("AdminBroadcast", "hi"))
	phase = waitPhase({ "remote2" }, 30)
end
if phase == "remote2" or phase == "remote-chat-off" then
	report:FireServer("petReply", send("DemoPet", "Rex"))
	if phase == "remote2" then
		report:FireServer("petText", waitText("DemoPet", nil, 8))
	end
end
