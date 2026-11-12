--[[
    legacy/features/visuals.lua
    ESP (Drawing API: Box, Name, Health) + Fullbright + No Fog.

    O ESP usa a Drawing API do executor, que e mais leve que instâncias
    Roblox e por isso e o caminho indicado para mobile. Quando a Drawing API
    nao existe (Studio), o modulo cai para Highlight + BillboardGui.

    Fullbright e No Fog mexem no Lighting e sao reaplicados a cada frame:
    o FSurv reescreve o Lighting quando muda de ciclo de dia, e sem o loop
    o efeito desaparece em segundos.
]]

local Compat = require("legacy/ui/compat")
local Features = require("legacy/features/registry")
local Notify = require("legacy/ui/notify")
local Protect = require("legacy/features/protect")

local Players = Compat.cloneRef(Compat.getService("Players"))
local RunService = Compat.cloneRef(Compat.getService("RunService"))
local Lighting = Compat.cloneRef(Compat.getService("Lighting"))
local Workspace = Compat.cloneRef(Compat.getService("Workspace"))

local VisualFeatures = {}

-- --------------------------------------------------------------- configuracao

local config = {
	esp = false,
	espBox = true,
	espNames = true,
	espHealth = true,
	fullbright = false,
	noFog = false,
	brightness = 1,
}

-- --------------------------------------------------------------- estado ESP

local drawings = {} -- player -> { box, name, health }
local tracked = {} -- character -> { highlight, billboard }
local renderConnection = nil
local lightingConnection = nil
local originalLighting = nil
local fogOriginal = nil

-- contador de frames do ESP: serve para saber que drawings foram
-- desenhados neste frame (e esconder os que ficaram para tras, quando o
-- jogador morre ou sai de cena)
local espFrame = 0

local function camera()
	if Workspace == nil then
		return nil
	end
	return Workspace.CurrentCamera
end

local function isEnemy(player)
	if Players == nil then
		return false
	end
	local localPlayer = Players.LocalPlayer
	return player ~= nil and player ~= localPlayer
end

--- Estados dos inimigos para desenho.
---
--- Performance: o buffer e reutilizado entre frames (sem alocar por
--- frame) e o estado de cada character e cacheado, para nao repetir
--- FindFirstChild a cada frame.
local enemyBuffer = {}
local enemyCount = 0
local stateCache = {} -- character -> { humanoid, head, root }

-- Cache da lista de jogadores: Players:GetPlayers() aloca uma tabela nova
-- em cada chamada, e o loop do ESP corre a cada frame. A lista e
-- refrescada de tempos em tempos (250 ms) em vez de 60 vezes por segundo.
local playerCache = {}
local playerCacheTime = 0
local PLAYER_CACHE_TTL = 0.25

local function playerList()
	local now = os.clock()
	if now - playerCacheTime >= PLAYER_CACHE_TTL then
		playerCacheTime = now
		local ok, list = pcall(function()
			return Players:GetPlayers()
		end)
		if ok and type(list) == "table" then
			playerCache = list
		end
	end
	return playerCache
end

local function enemyStates()
	enemyCount = 0
	for _, player in ipairs(playerList()) do
		if isEnemy(player) and player.Character then
			local character = player.Character
			local cached = stateCache[character]
			if cached == nil then
				cached = {
					humanoid = character:FindFirstChildOfClass("Humanoid"),
					head = character:FindFirstChild("Head"),
					root = character:FindFirstChild("HumanoidRootPart"),
				}
				stateCache[character] = cached
			end
			local humanoid = cached.humanoid
			local head = cached.head
			local root = cached.root
			if humanoid and head and root and humanoid.Health > 0 then
				enemyCount = enemyCount + 1
				local entry = enemyBuffer[enemyCount]
				if entry == nil then
					entry = { player = nil, character = nil, humanoid = nil, head = nil, root = nil }
					enemyBuffer[enemyCount] = entry
				end
				entry.player = player
				entry.character = character
				entry.humanoid = humanoid
				entry.head = head
				entry.root = root
			end
		end
	end
	return enemyBuffer, enemyCount
end

-- ------------------------------------------------------------ ESP (Drawing)

local hasDrawing = Compat.hasDrawing()

local function newDrawing(kind)
	if not hasDrawing then
		return nil
	end
	local ok, drawing = pcall(function()
		return Drawing.new(kind)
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

--- Prepara (ou reutiliza) os objects de desenho de um jogador.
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
		name.Text = player.Name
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

	-- os campos last* sao o cache de valores ja escritos na Drawing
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

--- Limpa os drawings de jogadores que ja nao estao no servidor.
--- So corre de tempos em tempos: um scan por frame e desperdicio (e o
--- GetPlayers() aloca uma tabela nova de cada vez).
local pruneCounter = 0

local function pruneDrawings()
	pruneCounter = pruneCounter + 1
	if pruneCounter < 60 then
		return
	end
	pruneCounter = 0

	local present = {}
	for _, player in ipairs(Players:GetPlayers()) do
		present[player] = true
	end
	for player, record in pairs(drawings) do
		if not present[player] then
			removeDrawing(record.box)
			removeDrawing(record.name)
			removeDrawing(record.health)
			drawings[player] = nil
		end
	end
end

--- Esconde todos os elementos de desenho de um jogador.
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

--- Desenha o ESP de um jogador a partir da posicao do Head e do Root.
local function drawPlayer(state)
	local cam = camera()
	if not cam or not cam.CFrame then
		return
	end

	local record = drawingsFor(state.player)
	record.seenFrame = espFrame
	local headPoint = cam:WorldToViewportPoint(state.head.Position)
	local rootPoint = cam:WorldToViewportPoint(state.root.Position)

	if headPoint.Z <= 0 then
		hideRecord(record)
		return
	end

	-- caixa: do Head ao Root, com uma margem lateral
	local topY = math.min(headPoint.Y, rootPoint.Y)
	local bottomY = math.max(headPoint.Y, rootPoint.Y)
	local height = math.max(bottomY - topY, 8)
	local width = math.max(height * 0.55, 6)
	local left = headPoint.X - width / 2

	if record.box then
		-- so escrevemos quando o valor muda: a Drawing API nao precisa de
		-- reassignar as mesmas coordenadas a cada frame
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
		record.box.Visible = config.espBox
	end

	if record.name then
		if record.lastName ~= state.player.Name then
			record.name.Text = state.player.Name
			record.lastName = state.player.Name
		end
		if record.lastNameY ~= topY then
			record.name.Position = Vector2.new(headPoint.X, topY - 14)
			record.lastNameY = topY
		end
		record.name.Visible = config.espNames
	end

	if record.health then
		local ratio = state.humanoid.MaxHealth > 0
			and math.clamp(state.humanoid.Health / state.humanoid.MaxHealth, 0, 1)
			or 0
		local barHeight = height * ratio
		-- a cor so muda quando a percentagem muda: evita alocar um
		-- Color3 por frame e por jogador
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
		record.health.Visible = config.espHealth
	end
end

--- Fallback sem Drawing API: Highlight + BillboardGui (Studio, teste).
local function trackCharacter(character)
	if tracked[character] then
		return
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "HxESP"
	highlight.Adornee = character
	highlight.FillColor = Color3.fromRGB(168, 85, 247)
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Color3.fromRGB(196, 132, 252)
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character

	local tag = Instance.new("BillboardGui")
	tag.Name = "HxTag"
	tag.Adornee = character
	tag.Size = UDim2.fromOffset(140, 34)
	tag.StudsOffset = Vector3.new(0, 2.4, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 900
	tag.Parent = character

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "Name"
	nameLabel.Size = UDim2.new(1, 0, 0, 16)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = character.Name
	nameLabel.TextSize = 12
	nameLabel.TextColor3 = Color3.fromRGB(237, 235, 245)
	nameLabel.TextStrokeTransparency = 0.55
	nameLabel.TextStrokeColor3 = Color3.fromRGB(3, 2, 6)
	nameLabel.TextXAlignment = Enum.TextXAlignment.Center
	nameLabel.Parent = tag

	local healthLabel = Instance.new("TextLabel")
	healthLabel.Name = "Health"
	healthLabel.Size = UDim2.new(1, 0, 0, 14)
	healthLabel.Position = UDim2.fromOffset(0, 16)
	healthLabel.BackgroundTransparency = 1
	healthLabel.Text = "100%"
	healthLabel.TextSize = 10.5
	healthLabel.TextColor3 = Color3.fromRGB(80, 220, 120)
	healthLabel.TextStrokeTransparency = 0.55
	healthLabel.TextStrokeColor3 = Color3.fromRGB(3, 2, 6)
	healthLabel.TextXAlignment = Enum.TextXAlignment.Center
	healthLabel.Parent = tag

	Protect.hide(highlight)
	Protect.hide(tag)
	tracked[character] = {
		highlight = highlight,
		billboard = tag,
		health = healthLabel,
		lastPercent = nil,
	}
end

local function clearTracked()
	for character, entry in pairs(tracked) do
		if entry.highlight and entry.highlight.Parent then
			entry.highlight:Destroy()
		end
		if entry.billboard and entry.billboard.Parent then
			entry.billboard:Destroy()
		end
	end
	tracked = {}
end

--- Limpa as entradas de personagens que ja foram destruidos (respawn).
--- Sem isto a tabela `tracked` cresce a cada morte e os highlights
--- antigos ficam no mundo ate ao proximo cleanup.
local function pruneTracked()
	for character, entry in pairs(tracked) do
		if character == nil or character.Parent == nil then
			if entry.highlight and entry.highlight.Parent then
				entry.highlight:Destroy()
			end
			if entry.billboard and entry.billboard.Parent then
				entry.billboard:Destroy()
			end
			tracked[character] = nil
		end
	end
end

--- Um frame de ESP.
local function espStep()
	if not config.esp then
		return
	end
	espFrame = espFrame + 1
	pruneDrawings()
	pruneTracked()

	local list, count = enemyStates()

	if hasDrawing then
		for index = 1, count do
			drawPlayer(list[index])
		end
		-- os drawings que nao foram desenhados neste frame (o jogador
		-- morreu ou deixou de estar visivel) sao escondidos: sem isto
		-- a caixa ficava parada no ar, no sitio onde o jogador morreu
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
			local ratio = state.humanoid.MaxHealth > 0
				and math.clamp(state.humanoid.Health / state.humanoid.MaxHealth, 0, 1)
				or 0
			-- o texto so muda quando a percentagem muda (evita formatar
			-- uma string e alocar um Color3 por frame)
			local percent = math.floor(ratio * 100)
			if entry.lastPercent ~= percent then
				entry.lastPercent = percent
				entry.health.Text = string.format("%d%%", percent)
				entry.health.TextColor3 = Color3.fromRGB(
					math.floor(255 * (1 - ratio)),
					math.floor(90 + 165 * ratio),
					math.floor(60)
				)
			end
		end
	end
end

--- Liga/desliga o ESP.
function VisualFeatures.setESP(enabled)
	config.esp = enabled == true
	if not config.esp then
		for _, record in pairs(drawings) do
			removeDrawing(record.box)
			removeDrawing(record.name)
			removeDrawing(record.health)
		end
		drawings = {}
		clearTracked()
		Notify.show("ESP off", "info")
		return
	end

	if renderConnection == nil then
		renderConnection = RunService.RenderStepped:Connect(espStep)
	end
	Notify.show("ESP on", "ok")
end

--- Liga/desliga um elemento do ESP.
function VisualFeatures.setESPBox(enabled)
	config.espBox = enabled == true
end

function VisualFeatures.setESPNames(enabled)
	config.espNames = enabled == true
	for _, record in pairs(drawings) do
		if record.name then
			record.name.Visible = config.esp and enabled == true
		end
	end
	for _, entry in pairs(tracked) do
		if entry.billboard then
			entry.billboard.Enabled = config.esp and enabled == true
		end
	end
end

function VisualFeatures.setESPHealth(enabled)
	config.espHealth = enabled == true
	for _, record in pairs(drawings) do
		if record.health then
			record.health.Visible = config.esp and enabled == true
		end
	end
end

-- ------------------------------------------------------- fullbright / neblina

local function captureLighting()
	if originalLighting then
		return
	end
	if Lighting == nil then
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
	if Lighting == nil then
		originalLighting = nil
		return
	end
	Lighting.ClockTime = originalLighting.clockTime
	Lighting.Brightness = originalLighting.brightness
	Lighting.Ambient = originalLighting.ambient
	Lighting.OutdoorAmbient = originalLighting.outdoorAmbient
	Lighting.GlobalShadows = originalLighting.globalShadows
	originalLighting = nil
end

--- Reaplica os valores: o FSurv reescreve o Lighting a cada ciclo de dia.
local function lightingStep()
	if Lighting == nil then
		return
	end
	if config.fullbright then
		Lighting.ClockTime = 14
		Lighting.Brightness = 3
		Lighting.Ambient = Color3.fromRGB(178, 178, 178)
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
		Lighting.GlobalShadows = false
	elseif config.brightness ~= nil then
		Lighting.Brightness = config.brightness
	end

	if config.noFog then
		for _, name in ipairs({ "Atmosphere", "FogEffect", "Clouds" }) do
			local obj = Lighting:FindFirstChild(name)
			if obj and obj.Parent then
				if fogOriginal == nil then
					fogOriginal = {}
				end
				if fogOriginal[name] == nil then
					fogOriginal[name] = obj
				end
				obj.Parent = nil
			end
		end
	end
end

local function ensureLightingLoop()
	if lightingConnection ~= nil then
		return
	end
	lightingConnection = RunService.Heartbeat:Connect(lightingStep)
end

--- Fullbright: luz maxima, sem sombras.
function VisualFeatures.setFullbright(enabled)
	captureLighting()
	config.fullbright = enabled == true
	if config.fullbright then
		ensureLightingLoop()
		Notify.show("Fullbright on", "ok")
	else
		restoreLighting()
		Notify.show("Fullbright off", "info")
	end
end

--- No Fog: remove Atmosphere/FogEffect/Clouds.
function VisualFeatures.setNoFog(enabled)
	config.noFog = enabled == true
	if config.noFog then
		ensureLightingLoop()
		Notify.show("No Fog on", "ok")
		return
	end
	if fogOriginal then
		for name, obj in pairs(fogOriginal) do
			if obj and not obj.Parent then
				obj.Parent = Lighting
			end
		end
		fogOriginal = nil
	end
	Notify.show("No Fog off", "info")
end

--- Brilho global.
function VisualFeatures.setBrightness(value)
	config.brightness = value
	captureLighting()
	if not config.fullbright and Lighting ~= nil then
		Lighting.Brightness = value
	end
end

--- Limpa tudo (unload).
function VisualFeatures.cleanup()
	config.esp = false
	config.fullbright = false
	config.noFog = false

	for _, record in pairs(drawings) do
		removeDrawing(record.box)
		removeDrawing(record.name)
		removeDrawing(record.health)
	end
	drawings = {}
	clearTracked()

	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	if lightingConnection then
		lightingConnection:Disconnect()
		lightingConnection = nil
	end

	restoreLighting()
	if fogOriginal then
		for name, obj in pairs(fogOriginal) do
			if obj and not obj.Parent then
				obj.Parent = Lighting
			end
		end
		fogOriginal = nil
	end
end

-- ------------------------------------------------------------------- registo

Features.register({
	id = "esp",
	tab = "visuals",
	section = "Overlay",
	kind = "toggle",
	order = 1,
	label = "ESP",
	description = "Box, nome e vida dos inimigos",
	default = false,
	onChange = function(value)
		VisualFeatures.setESP(value)
	end,
})

Features.register({
	id = "esp_box",
	tab = "visuals",
	section = "Overlay",
	kind = "toggle",
	order = 2,
	label = "ESP Box",
	description = "Caixa a volta do corpo",
	default = true,
	onChange = function(value)
		VisualFeatures.setESPBox(value)
	end,
})

Features.register({
	id = "esp_names",
	tab = "visuals",
	section = "Overlay",
	kind = "toggle",
	order = 3,
	label = "ESP Names",
	description = "Nome do inimigo",
	default = true,
	onChange = function(value)
		VisualFeatures.setESPNames(value)
	end,
})

Features.register({
	id = "esp_health",
	tab = "visuals",
	section = "Overlay",
	kind = "toggle",
	order = 4,
	label = "ESP Health",
	description = "Barra de vida",
	default = true,
	onChange = function(value)
		VisualFeatures.setESPHealth(value)
	end,
})

Features.register({
	id = "fullbright",
	tab = "visuals",
	section = "Lighting",
	kind = "toggle",
	order = 5,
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
	section = "Lighting",
	kind = "toggle",
	order = 6,
	label = "No Fog",
	description = "Remove Atmosphere e neblina",
	default = false,
	onChange = function(value)
		VisualFeatures.setNoFog(value)
	end,
})

Features.register({
	id = "fov",
	tab = "visuals",
	section = "Lighting",
	kind = "slider",
	order = 7,
	label = "Field of View",
	min = 30,
	max = 120,
	step = 1,
	default = 70,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		local cam = camera()
		if cam then
			cam.FieldOfView = value
		end
	end,
})

Features.register({
	id = "brightness",
	tab = "visuals",
	section = "Lighting",
	kind = "slider",
	order = 8,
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
