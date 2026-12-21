--[[
	Chat Check Starter: demo client.
	Part 1 (keep in your game): draws player text on every TextLabel tagged "ChatCheckLabel", from what the
	server sent for its ChatCheckKey, or the label's ChatCheckDefault attribute.
	Part 2 (demo only): a small window to write on the sign or rename the pet.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Reasons = require(ReplicatedStorage:WaitForChild("ChatCheck"):WaitForChild("Reasons"))
local player = Players.LocalPlayer

-- Part 1: labels -------------------------------------------------------------------------------------------
local latest: { [string]: string } = {} -- [key] = filtered text this client may see

local function draw(textLabel: Instance)
	if not textLabel:IsA("TextLabel") then
		return
	end
	local key = textLabel:GetAttribute("ChatCheckKey")
	if type(key) ~= "string" then
		return
	end
	textLabel.Text = latest[key] or textLabel:GetAttribute("ChatCheckDefault") or ""
end

local function redraw(key: string)
	for _, textLabel in CollectionService:GetTagged("ChatCheckLabel") do
		if textLabel:GetAttribute("ChatCheckKey") == key then
			draw(textLabel)
		end
	end
end

ReplicatedStorage:WaitForChild("ChatCheckText").OnClientEvent:Connect(function(key: string, text: string?)
	latest[key] = text
	redraw(key)
end)
CollectionService:GetInstanceAddedSignal("ChatCheckLabel"):Connect(draw)
for _, textLabel in CollectionService:GetTagged("ChatCheckLabel") do
	draw(textLabel)
end

-- Part 2: demo window --------------------------------------------------------------------------------------
local submit = ReplicatedStorage:WaitForChild("ChatCheckSubmit")

local gui = Instance.new("ScreenGui")
gui.Name = "ChatCheckDemo"
gui.ResetOnSpawn = false

local banner = Instance.new("TextLabel")
banner.Name = "Banner"
banner.Size = UDim2.new(0, 520, 0, 56)
banner.Position = UDim2.new(0.5, -260, 0, 12)
banner.BackgroundColor3 = Color3.fromRGB(60, 40, 40)
banner.TextColor3 = Color3.new(1, 1, 1)
banner.TextWrapped = true
banner.TextSize = 15
banner.Font = Enum.Font.Gotham
banner.Visible = false
banner.Parent = gui

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Size = UDim2.new(0, 360, 0, 170)
panel.Position = UDim2.new(0.5, -180, 1, -200)
panel.BackgroundColor3 = Color3.fromRGB(30, 32, 40)
panel.Visible = false
panel.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -20, 0, 24)
title.Position = UDim2.new(0, 10, 0, 8)
title.BackgroundTransparency = 1
title.TextColor3 = Color3.new(1, 1, 1)
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = panel

local box = Instance.new("TextBox")
box.Size = UDim2.new(1, -20, 0, 34)
box.Position = UDim2.new(0, 10, 0, 40)
box.ClearTextOnFocus = false
box.PlaceholderText = "Type here"
box.Text = ""
box.TextSize = 16
box.Font = Enum.Font.Gotham
box.Parent = panel

local save = Instance.new("TextButton")
save.Size = UDim2.new(0, 100, 0, 30)
save.Position = UDim2.new(0, 10, 0, 82)
save.Text = "Save"
save.Font = Enum.Font.GothamBold
save.TextSize = 16
save.Parent = panel

local close = Instance.new("TextButton")
close.Size = UDim2.new(0, 80, 0, 30)
close.Position = UDim2.new(0, 120, 0, 82)
close.Text = "Close"
close.Font = Enum.Font.Gotham
close.TextSize = 16
close.Parent = panel

local status = Instance.new("TextLabel")
status.Name = "Status"
status.Size = UDim2.new(1, -20, 0, 44)
status.Position = UDim2.new(0, 10, 0, 118)
status.BackgroundTransparency = 1
status.TextColor3 = Color3.fromRGB(220, 220, 220)
status.TextWrapped = true
status.TextSize = 14
status.Font = Enum.Font.Gotham
status.TextXAlignment = Enum.TextXAlignment.Left
status.Parent = panel

gui.Parent = player:WaitForChild("PlayerGui")

-- A LocalScript may ask CanUserChatAsync about its own player only. The server checks again on every save:
-- this is just to tell the player early.
task.spawn(function()
	local ok, canChat = pcall(function()
		return TextChatService:CanUserChatAsync(player.UserId)
	end)
	if ok and canChat == false then
		banner.Text = Reasons.describe("chat_off")
		banner.Visible = true
	end
end)

local openKey: string? = nil

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	local key = prompt:GetAttribute("ChatCheckKey")
	if type(key) ~= "string" then
		return
	end
	openKey = key
	title.Text = (prompt.ObjectText ~= "" and prompt.ObjectText or key) .. " (max " .. tostring(prompt:GetAttribute("ChatCheckMax")) .. ")"
	status.Text = ""
	panel.Visible = true
	box:CaptureFocus()
end)

close.Activated:Connect(function()
	panel.Visible = false
	openKey = nil
end)

local busy = false
save.Activated:Connect(function()
	if busy or not openKey then
		return
	end
	busy = true
	status.Text = "Checking..."
	local ok, result = pcall(function()
		return submit:InvokeServer(openKey, box.Text)
	end)
	if not ok or type(result) ~= "table" then
		status.Text = Reasons.describe("error")
	elseif result.ok then
		local total = (result.shownTo or 0) + (result.hiddenFrom or 0)
		status.Text = string.format("Saved. %d of %d players here can see it (you included).", result.shownTo or 0, total)
	else
		status.Text = Reasons.describe(result.reason, result.wait)
	end
	busy = false
end)
