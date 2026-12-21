--[[
	Chat Check Starter: demo world. A sign anyone can write on and a pet you can rename.
	In your game, delete this script and keep ServerScriptService.ChatCheck, ReplicatedStorage.ChatCheck and the
	label part of StarterPlayerScripts.ChatCheckDemo.

	How a label works: the server never writes player text into a TextLabel (that would show it to everyone).
	It tags the label "ChatCheckLabel" with the attributes ChatCheckKey and ChatCheckDefault; each client draws
	the text it was sent for that key, or the default.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local PlayerText = require(ServerScriptService:WaitForChild("ChatCheck"):WaitForChild("PlayerText"))

-- The keys clients may write to, and their max length. Never let a client pick any key it likes.
local TARGETS = {
	DemoSign = { MaxLength = 60 },
	DemoPet = { MaxLength = 20 },
}

local function part(name: string, size: Vector3, cframe: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

local function label(parent: Instance, key: string, default: string): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = "Text"
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.TextScaled = true
	l.Font = Enum.Font.GothamBold
	l.Text = default
	l:SetAttribute("ChatCheckKey", key)
	l:SetAttribute("ChatCheckDefault", default)
	CollectionService:AddTag(l, "ChatCheckLabel")
	l.Parent = parent
	return l
end

local function prompt(parent: Instance, action: string, objectText: string, key: string)
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = action
	pp.ObjectText = objectText
	pp.HoldDuration = 0
	pp.MaxActivationDistance = 12
	pp.RequiresLineOfSight = false
	pp:SetAttribute("ChatCheckKey", key)
	pp:SetAttribute("ChatCheckMax", TARGETS[key].MaxLength)
	pp.Parent = parent
end

local world = Instance.new("Model")
world.Name = "ChatCheckDemo"

-- Sign
local sign = part("Sign", Vector3.new(10, 5, 0.6), CFrame.new(-8, 4.5, -14), Color3.fromRGB(120, 86, 56))
part("SignPost", Vector3.new(0.8, 4, 0.8), CFrame.new(-8, 1, -14), Color3.fromRGB(90, 64, 42)).Parent = world
local surfaceGui = Instance.new("SurfaceGui")
surfaceGui.Face = Enum.NormalId.Back
surfaceGui.PixelsPerStud = 40
surfaceGui.Parent = sign
label(surfaceGui, "DemoSign", "Write on me").TextColor3 = Color3.fromRGB(255, 244, 214)
prompt(sign, "Write", "Sign", "DemoSign")
sign.Parent = world

-- Pet
local pet = part("Pet", Vector3.new(2.5, 2.5, 2.5), CFrame.new(8, 1.25, -14), Color3.fromRGB(255, 170, 60))
pet.Shape = Enum.PartType.Ball
local billboard = Instance.new("BillboardGui")
billboard.Size = UDim2.new(0, 200, 0, 40)
billboard.StudsOffset = Vector3.new(0, 2.6, 0)
billboard.AlwaysOnTop = true
billboard.Parent = pet
local petLabel = label(billboard, "DemoPet", "Pet")
petLabel.TextColor3 = Color3.new(1, 1, 1)
petLabel.TextStrokeTransparency = 0.4
prompt(pet, "Rename", "Pet", "DemoPet")
pet.Parent = world

world.Parent = workspace

-- The one way a client can put text where others see it.
local submit = Instance.new("RemoteFunction")
submit.Name = "ChatCheckSubmit"
submit.OnServerInvoke = function(player: Player, key: any, text: any)
	local target = type(key) == "string" and TARGETS[key]
	if not target then
		return { ok = false, reason = "unknown_target" }
	end
	return PlayerText.submit(player, key, text, target.MaxLength)
end
submit.Parent = ReplicatedStorage
