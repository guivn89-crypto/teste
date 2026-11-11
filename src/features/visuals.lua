--[[
    src/features/visuals.lua
    ESP (highlight + nametag), Fullbright, No Shadows, No Fog, Bloom, FOV.
]]

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")

local Features = require("src/features/registry")
local Theme = require("src/ui/theme")
local Notify = require("src/ui/notify")

local VisualFeatures = {}

local espActive = false
local tracked = {}
local connections = {}
local originalLighting = nil

local function clearTracked()
	for _, obj in pairs(tracked) do
		if obj and obj.Parent then
			obj:Destroy()
		end
	end
	tracked = {}
end

local function isLocalPlayer(model)
	local player = Players:GetPlayerFromCharacter(model)
	return player == Players.LocalPlayer
end

local function trackCharacter(character)
	if espActive == false then
		return
	end
	if isLocalPlayer(character) then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "HxESP"
	highlight.Adornee = character
	highlight.FillColor = Theme.colors.violet
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Theme.colors.violetBright
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character

	local tag = Instance.new("BillboardGui")
	tag.Name = "HxTag"
	tag.Adornee = character:FindFirstChild("Head") or character
	tag.Size = UDim2.fromOffset(140, 34)
	tag.StudsOffset = Vector3.new(0, 2.4, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 900
	tag.Parent = character

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "Name"
	nameLabel.Size = UDim2.new(1, 0, 0, 16)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Theme.getFont("semibold")
	nameLabel.Text = character.Name
	nameLabel.TextSize = 12
	nameLabel.TextColor3 = Theme.colors.text
	nameLabel.TextStrokeTransparency = 0.55
	nameLabel.TextStrokeColor3 = Theme.colors.bgDeep
	nameLabel.TextXAlignment = Enum.TextXAlignment.Center
	nameLabel.Parent = tag

	local distLabel = Instance.new("TextLabel")
	distLabel.Name = "Distance"
	distLabel.Size = UDim2.new(1, 0, 0, 14)
	distLabel.Position = UDim2.fromOffset(0, 16)
	distLabel.BackgroundTransparency = 1
	distLabel.Font = Theme.getFont("regular")
	distLabel.Text = "0m"
	distLabel.TextSize = 10.5
	distLabel.TextColor3 = Theme.colors.pinkBright
	distLabel.TextStrokeTransparency = 0.55
	distLabel.TextStrokeColor3 = Theme.colors.bgDeep
	distLabel.TextXAlignment = Enum.TextXAlignment.Center
	distLabel.Parent = tag

	tracked[character] = { highlight = highlight, tag = tag, dist = distLabel }

	table.insert(connections, RunService.RenderStepped:Connect(function()
		local localChar = Players.LocalPlayer and Players.LocalPlayer.Character
		local localRoot = localChar and localChar:FindFirstChild("HumanoidRootPart")
		local head = character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart")
		if not localRoot or not head or not head:IsA("BasePart") then
			return
		end
		local dist = (head.Position - localRoot.Position).Magnitude
		if distLabel and distLabel.Parent then
			distLabel.Text = string.format("%.0fm", dist)
		end
	end))
end

--- Liga/desliga o ESP.
function VisualFeatures.setESP(enabled)
	espActive = enabled and true or false
	if espActive == false then
		clearTracked()
		for i = #connections, 1, -1 do
			connections[i]:Disconnect()
			table.remove(connections, i)
		end
		Notify.show("ESP disabled", "info")
		return
	end

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= Players.LocalPlayer and player.Character then
			trackCharacter(player.Character)
		end
	end
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and obj:FindFirstChildOfClass("Humanoid") and not isLocalPlayer(obj) then
			trackCharacter(obj)
		end
	end

	table.insert(connections, Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function(character)
			task.wait(0.2)
			trackCharacter(character)
		end)
	end))

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= Players.LocalPlayer and player.Character then
			task.spawn(function()
				player.CharacterAdded:Connect(function(character)
					task.wait(0.2)
					trackCharacter(character)
				end)
			end)
		end
	end

	Notify.show("ESP enabled", "ok")
end

--- Guarda e restaura os valores de Lighting.
local function captureLighting()
	if originalLighting then
		return
	end
	originalLighting = {
		clockTime = Lighting.ClockTime,
		brightness = Lighting.Brightness,
		ambient = Lighting.Ambient,
		outdoorAmbient = Lighting.OutdoorAmbient,
		globalShadows = Lighting.GlobalShadows,
	}
end

local function restoreLighting()
	if not originalLighting then
		return
	end
	Lighting.ClockTime = originalLighting.clockTime
	Lighting.Brightness = originalLighting.brightness
	Lighting.Ambient = originalLighting.ambient
	Lighting.OutdoorAmbient = originalLighting.outdoorAmbient
	Lighting.GlobalShadows = originalLighting.globalShadows
	originalLighting = nil
end

--- Fullbright: luz maxima, sem sombras, sem neblina.
function VisualFeatures.setFullbright(enabled)
	captureLighting()
	if enabled then
		Lighting.ClockTime = 14
		Lighting.Brightness = 3
		Lighting.Ambient = Color3.fromRGB(178, 178, 178)
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
		Lighting.GlobalShadows = false
		VisualFeatures.setNoFog(true)
		VisualFeatures.setBloom(true)
		Notify.show("Fullbright enabled", "ok")
	else
		restoreLighting()
		VisualFeatures.setNoFog(false)
		VisualFeatures.setBloom(false)
		Notify.show("Fullbright disabled", "info")
	end
end

--- Remove Atmosphere/Fog/Clouds (guarda os originais).
local fogOriginal = nil
function VisualFeatures.setNoFog(enabled)
	if enabled then
		if not fogOriginal then
			fogOriginal = {}
			for _, name in ipairs({ "Atmosphere", "FogEffect", "Clouds" }) do
				local obj = Lighting:FindFirstChild(name)
				if obj then
					fogOriginal[name] = obj
					obj.Parent = nil
				end
			end
		end
		Notify.show("Fog removed", "ok")
	else
		if fogOriginal then
			for name, obj in pairs(fogOriginal) do
				if obj and not obj.Parent then
					obj.Parent = Lighting
				end
			end
			fogOriginal = nil
		end
	end
end

local bloomOriginal = nil
function VisualFeatures.setBloom(enabled)
	if enabled then
		if not bloomOriginal then
			bloomOriginal = Lighting:FindFirstChildOfClass("BloomEffect")
		end
		local bloom = Lighting:FindFirstChild("HxBloom")
		if not bloom then
			bloom = Instance.new("BloomEffect")
			bloom.Name = "HxBloom"
			bloom.Intensity = 0.6
			bloom.Size = 24
			bloom.Threshold = 0.9
			bloom.Parent = Lighting
		end
		Notify.show("Bloom enabled", "ok")
	else
		local bloom = Lighting:FindFirstChild("HxBloom")
		if bloom then
			bloom:Destroy()
		end
	end
end

--- Campo de visao da camara.
function VisualFeatures.setFOV(value)
	local camera = workspace.CurrentCamera
	if camera then
		camera.FieldOfView = value
	end
end

--- Brilho global.
function VisualFeatures.setBrightness(value)
	captureLighting()
	Lighting.Brightness = value
end

--- Limpa tudo (unload).
function VisualFeatures.cleanup()
	espActive = false
	clearTracked()
	for i = #connections, 1, -1 do
		connections[i]:Disconnect()
		table.remove(connections, i)
	end
	restoreLighting()
	local bloom = Lighting:FindFirstChild("HxBloom")
	if bloom then
		bloom:Destroy()
	end
	if fogOriginal then
		for name, obj in pairs(fogOriginal) do
			if obj and not obj.Parent then
				obj.Parent = Lighting
			end
		end
		fogOriginal = nil
	end
end

Features.register({
	id = "esp",
	tab = "visuals",
	kind = "toggle",
	order = 1,
	label = "ESP Box",
	description = "Highlight + nametag",
	default = false,
	onChange = function(value)
		VisualFeatures.setESP(value)
	end,
})

Features.register({
	id = "esp_names",
	tab = "visuals",
	kind = "toggle",
	order = 2,
	label = "ESP Names",
	description = "Nome e distancia",
	default = true,
	onChange = function(value)
		for character, entry in pairs(tracked) do
			if entry.tag then
				entry.tag.Enabled = value
			end
		end
	end,
})

Features.register({
	id = "fullbright",
	tab = "visuals",
	kind = "toggle",
	order = 3,
	label = "Fullbright",
	description = "Luz maxima no mapa",
	default = false,
	onChange = function(value)
		VisualFeatures.setFullbright(value)
	end,
})

Features.register({
	id = "no_fog",
	tab = "visuals",
	kind = "toggle",
	order = 4,
	label = "No Fog",
	description = "Remove Atmosphere e Clouds",
	default = false,
	onChange = function(value)
		VisualFeatures.setNoFog(value)
	end,
})

Features.register({
	id = "bloom",
	tab = "visuals",
	kind = "toggle",
	order = 5,
	label = "Bloom",
	description = "Bloom suave nas luzes",
	default = false,
	onChange = function(value)
		VisualFeatures.setBloom(value)
	end,
})

Features.register({
	id = "fov",
	tab = "visuals",
	kind = "slider",
	order = 6,
	label = "Field of View",
	min = 30,
	max = 120,
	step = 1,
	default = 70,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		VisualFeatures.setFOV(value)
	end,
})

Features.register({
	id = "brightness",
	tab = "visuals",
	kind = "slider",
	order = 7,
	label = "Brightness",
	min = 0,
	max = 5,
	step = 0.1,
	default = 1,
	format = function(v)
		return string.format("%.1f", v)
	end,
	onChange = function(value)
		VisualFeatures.setBrightness(value)
	end,
})

return VisualFeatures
