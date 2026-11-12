--[[
    src/visuals.lua
    ======================================================================

    Camada de visuais: ESP de jogador (box, nome, saude), ESP de NPC,
    marcadores de loot/caixa/extraccao, Fullbright, No Fog, brilho,
    campo de visao e a mira customizada.

    As features que ainda nao tem logica ficam a escrever na tabela
    Settings (ver src/main.lua).

    DEPENDENCIAS (partilhadas com os outros modulos do bundle):
      - Settings (variaveis do menu)
      - UI.Theme (cores)
      - Runtime (o loop de render)

    EXPORTA:
      - Visuals - o runtime dos visuais

    Este ficheiro NAO e um modulo Luau: e concatenado pelo
    build.sh num unico ficheiro (dist/nexus_bundle.lua), que e o
    que se cola no executor. Os nomes (Theme, Anim, Widgets, ...)
    sao partilhados com os outros ficheiros do bundle.
]]

-- --------------------------------------------------------------- visuais

local visualConfig = {
	esp = false,
	espBox = true,
	espNames = true,
	espHealth = true,
	fullbright = false,
	noFog = false,
	brightness = 1,
}

local drawings = {}
local tracked = {}
local visualConnection = nil
local lightingConnection = nil
local originalLighting = nil
local fogOriginal = nil
local espFrame = 0

local hasDrawing = type(API.Drawing) == "table" and type(API.Drawing.new) == "function"

local function newDrawing(kind)
	if not hasDrawing then
		return nil
	end
	local ok, drawing = pcall(function()
		return API.Drawing.new(kind)
	end)
	if ok and drawing then
		return drawing
	end
	return nil
end

local function removeDrawing(drawing)
	if drawing == nil then
		return
	end
	pcall(function()
		drawing:Remove()
	end)
end

local function hideRecord(record)
	if record == nil then
		return
	end
	if record.box then
		record.box.Visible = false
	end
	if record.name then
		record.name.Visible = false
	end
	if record.health then
		record.health.Visible = false
	end
end

local function drawingsFor(player)
	local record = drawings[player]
	if record then
		return record
	end

	local box = newDrawing("Rectangle")
	local name = newDrawing("Text")
	local health = newDrawing("Rectangle")

	if box then
		box.Visible = false
		box.Filled = false
		box.Thickness = 1
		box.Color = Color3.fromRGB(255, 255, 255)
		box.ZIndex = 1
	end
	if name then
		name.Visible = false
		name.Text = safeProp(player, "Name") or ""
		name.Size = Vector2.new(120, 16)
		name.Center = true
		name.Color = Color3.fromRGB(255, 255, 255)
		name.Outline = true
		name.ZIndex = 2
	end
	if health then
		health.Visible = false
		health.Filled = true
		health.Color = Color3.fromRGB(80, 220, 120)
		health.ZIndex = 2
	end

	record = {
		box = box,
		name = name,
		health = health,
		lastWidth = nil,
		lastHeight = nil,
		lastLeft = nil,
		lastTopY = nil,
		lastNameY = nil,
		lastName = nil,
		lastPercent = nil,
		seenFrame = nil,
	}
	drawings[player] = record
	return record
end

--- Desenha o ESP a partir da posicao do Head e do Root.
local function drawPlayer(state)
	local cam = camera()
	if not cam then
		return
	end
	local cf = safeProp(cam, "CFrame")
	if cf == nil then
		return
	end

	local record = drawingsFor(state.player)
	record.seenFrame = espFrame

	local headPoint = safeCall(function()
		return cam:WorldToViewportPoint(safeProp(state.head, "Position"))
	end)
	local rootPoint = safeCall(function()
		return cam:WorldToViewportPoint(safeProp(state.root, "Position"))
	end)
	if headPoint == nil or rootPoint == nil then
		hideRecord(record)
		return
	end
	if headPoint.Z <= 0 then
		hideRecord(record)
		return
	end

	local topY = math.min(headPoint.Y, rootPoint.Y)
	local bottomY = math.max(headPoint.Y, rootPoint.Y)
	local height = math.max(bottomY - topY, 8)
	local width = math.max(height * 0.55, 6)
	local left = headPoint.X - width / 2

	if record.box then
		if record.lastWidth ~= width or record.lastHeight ~= height then
			record.box.Size = Vector2.new(width, height)
			record.lastWidth = width
			record.lastHeight = height
		end
		if record.lastLeft ~= left or record.lastTopY ~= topY then
			record.box.Position = Vector2.new(left, topY)
			record.lastLeft = left
			record.lastTopY = topY
		end
		record.box.Visible = visualConfig.espBox
	end

	if record.name then
		local playerName = safeProp(state.player, "Name")
		if record.lastName ~= playerName then
			record.name.Text = playerName
			record.lastName = playerName
		end
		if record.lastNameY ~= topY then
			record.name.Position = Vector2.new(headPoint.X, topY - 14)
			record.lastNameY = topY
		end
		record.name.Visible = visualConfig.espNames
	end

	if record.health then
		local health = safeProp(state.humanoid, "Health") or 0
		local maxHealth = safeProp(state.humanoid, "MaxHealth") or 0
		local ratio = maxHealth > 0 and math.clamp(health / maxHealth, 0, 1) or 0
		local barHeight = height * ratio
		local percent = math.floor(ratio * 100)
		if record.lastPercent ~= percent then
			record.lastPercent = percent
			record.health.Color = Color3.fromRGB(
				math.floor(255 * (1 - ratio)),
				math.floor(90 + 165 * ratio),
				math.floor(60)
			)
			record.health.Size = Vector2.new(4, barHeight)
		end
		record.health.Position = Vector2.new(left - 7, bottomY - barHeight)
		record.health.Visible = visualConfig.espHealth
	end
end

--- Fallback sem Drawing API: Highlight + BillboardGui.
local function trackCharacter(character)
	if tracked[character] then
		return
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "NexusESP"
	highlight.Adornee = character
	highlight.FillColor = Theme.colors.accent
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Theme.colors.accentBright
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character

	local tag = Instance.new("BillboardGui")
	tag.Name = "NexusTag"
	tag.Adornee = character
	tag.Size = UDim2.fromOffset(140, 34)
	tag.StudsOffset = Vector3.new(0, 2.4, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 900
	tag.Parent = character

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, 0, 0, 16)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = safeProp(character, "Name") or ""
	nameLabel.TextSize = 12
	nameLabel.TextColor3 = Theme.colors.text
	nameLabel.TextStrokeTransparency = 0.55
	nameLabel.TextStrokeColor3 = Theme.colors.bgDeep
	nameLabel.TextXAlignment = Enum.TextXAlignment.Center
	nameLabel.Parent = tag

	local healthLabel = Instance.new("TextLabel")
	healthLabel.Size = UDim2.new(1, 0, 0, 14)
	healthLabel.Position = UDim2.fromOffset(0, 16)
	healthLabel.BackgroundTransparency = 1
	healthLabel.Text = "100%"
	healthLabel.TextSize = 10.5
	healthLabel.TextColor3 = Color3.fromRGB(80, 220, 120)
	healthLabel.TextStrokeTransparency = 0.55
	healthLabel.TextStrokeColor3 = Theme.colors.bgDeep
	healthLabel.TextXAlignment = Enum.TextXAlignment.Center
	healthLabel.Parent = tag

	Stealth.hide(highlight)
	Stealth.hide(tag)
	tracked[character] = { highlight = highlight, billboard = tag, health = healthLabel, lastPercent = nil }
end

local function clearTracked()
	for _, entry in pairs(tracked) do
		if entry.highlight and safeProp(entry.highlight, "Parent") then
			safeCall(function()
				entry.highlight:Destroy()
			end)
		end
		if entry.billboard and safeProp(entry.billboard, "Parent") then
			safeCall(function()
				entry.billboard:Destroy()
			end)
		end
	end
	tracked = {}
end

local espBuffer = {}
local espCount = 0
local espState = {}

local function espStates()
	espCount = 0
	local players = Players
	if players == nil then
		return espBuffer, 0
	end
	local list = safeCall(function()
		return players:GetPlayers()
	end)
	if type(list) ~= "table" then
		return espBuffer, 0
	end
	local localPlayer = safeProp(players, "LocalPlayer")
	for _, player in ipairs(list) do
		if player ~= localPlayer then
			local character = safeProp(player, "Character")
			if character then
				local cached = espState[character]
				if cached == nil then
					cached = {
						humanoid = safeCall(function()
							return character:FindFirstChildOfClass("Humanoid")
						end),
						head = safeCall(function()
							return character:FindFirstChild("Head")
						end),
						root = safeCall(function()
							return character:FindFirstChild("HumanoidRootPart")
						end),
					}
					espState[character] = cached
				end
				local health = safeProp(cached.humanoid, "Health")
				if cached.humanoid and cached.head and cached.root and type(health) == "number" and health > 0 then
					espCount = espCount + 1
					local entry = espBuffer[espCount]
					if entry == nil then
						entry = {}
						espBuffer[espCount] = entry
					end
					entry.player = player
					entry.character = character
					entry.humanoid = cached.humanoid
					entry.head = cached.head
					entry.root = cached.root
				end
			end
		end
	end
	return espBuffer, espCount
end

local function espStep()
	if not visualConfig.esp then
		return
	end
	espFrame = espFrame + 1

	local list, count = espStates()

	if hasDrawing then
		for index = 1, count do
			drawPlayer(list[index])
		end
		for _, record in pairs(drawings) do
			if record.seenFrame ~= espFrame then
				hideRecord(record)
			end
		end
		return
	end

	for index = 1, count do
		local state = list[index]
		trackCharacter(state.character)
		local entry = tracked[state.character]
		if entry and entry.health then
			local health = safeProp(state.humanoid, "Health") or 0
			local maxHealth = safeProp(state.humanoid, "MaxHealth") or 0
			local ratio = maxHealth > 0 and math.clamp(health / maxHealth, 0, 1) or 0
			local percent = math.floor(ratio * 100)
			if entry.lastPercent ~= percent then
				entry.lastPercent = percent
				entry.health.Text = string.format("%d%%", percent)
			end
		end
	end
end

local function captureLighting()
	if originalLighting or Lighting == nil then
		return
	end
	originalLighting = {
		clockTime = safeProp(Lighting, "ClockTime"),
		brightness = safeProp(Lighting, "Brightness"),
		ambient = safeProp(Lighting, "Ambient"),
		outdoorAmbient = safeProp(Lighting, "OutdoorAmbient"),
		globalShadows = safeProp(Lighting, "GlobalShadows"),
	}
end

local function restoreLighting()
	if not originalLighting or Lighting == nil then
		originalLighting = nil
		return
	end
	safeSet(Lighting, "ClockTime", originalLighting.clockTime)
	safeSet(Lighting, "Brightness", originalLighting.brightness)
	safeSet(Lighting, "Ambient", originalLighting.ambient)
	safeSet(Lighting, "OutdoorAmbient", originalLighting.outdoorAmbient)
	safeSet(Lighting, "GlobalShadows", originalLighting.globalShadows)
	originalLighting = nil
end

local function lightingStep()
	if Lighting == nil then
		return
	end
	if visualConfig.fullbright then
		safeSet(Lighting, "ClockTime", 14)
		safeSet(Lighting, "Brightness", 3)
		safeSet(Lighting, "Ambient", Color3.fromRGB(178, 178, 178))
		safeSet(Lighting, "OutdoorAmbient", Color3.fromRGB(178, 178, 178))
		safeSet(Lighting, "GlobalShadows", false)
	elseif visualConfig.brightness ~= nil then
		safeSet(Lighting, "Brightness", visualConfig.brightness)
	end

	if visualConfig.noFog then
		for _, name in ipairs({ "Atmosphere", "FogEffect", "Clouds" }) do
			local obj = safeCall(function()
				return Lighting:FindFirstChild(name)
			end)
			if obj and safeProp(obj, "Parent") then
				if fogOriginal == nil then
					fogOriginal = {}
				end
				if fogOriginal[name] == nil then
					fogOriginal[name] = obj
				end
				safeSet(obj, "Parent", nil)
			end
		end
	end
end

function Runtime.setESP(enabled)
	visualConfig.esp = enabled == true
	if not visualConfig.esp then
		for _, record in pairs(drawings) do
			removeDrawing(record.box)
			removeDrawing(record.name)
			removeDrawing(record.health)
		end
		drawings = {}
		clearTracked()
		return
	end
	if visualConnection == nil then
		visualConnection = RunService.RenderStepped:Connect(espStep)
	end
end

function Runtime.setESPBox(enabled)
	visualConfig.espBox = enabled == true
end

function Runtime.setESPNames(enabled)
	visualConfig.espNames = enabled == true
end

function Runtime.setESPHealth(enabled)
	visualConfig.espHealth = enabled == true
end

function Runtime.setFullbright(enabled)
	captureLighting()
	visualConfig.fullbright = enabled == true
	if visualConfig.fullbright then
		if lightingConnection == nil then
			lightingConnection = RunService.Heartbeat:Connect(lightingStep)
		end
	else
		restoreLighting()
	end
end

function Runtime.setNoFog(enabled)
	visualConfig.noFog = enabled == true
	if visualConfig.noFog then
		if lightingConnection == nil then
			lightingConnection = RunService.Heartbeat:Connect(lightingStep)
		end
		return
	end
	if fogOriginal then
		for _, obj in pairs(fogOriginal) do
			if obj and safeProp(obj, "Parent") == nil then
				safeSet(obj, "Parent", Lighting)
			end
		end
		fogOriginal = nil
	end
end

function Runtime.setBrightness(value)
	visualConfig.brightness = value
	captureLighting()
	if not visualConfig.fullbright and Lighting ~= nil then
		safeSet(Lighting, "Brightness", value)
	end
end

function Runtime.setFieldOfView(value)
	local cam = camera()
	if cam then
		safeSet(cam, "FieldOfView", value)
	end
end


-- ----------------------------------------------------------------------
-- API publica do modulo
-- ----------------------------------------------------------------------

Visuals = {
	runtime = Runtime,
}
