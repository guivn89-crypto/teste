--[[
    src/combat.lua
    ======================================================================

    Camada de combate: aimbot (smooth, FOV, team check, seleccao de
    alvo, prediction, auto shoot, sticky aim), silent aim, gun mods e
    o FOV Circle fixo no centro.

    A logica pesada do silent aim ainda nao esta feita - o sitio onde
    ela entra esta marcado com:

        -- [LOGICA SILENT AIM AQUI]

    DEPENDENCIAS (partilhadas com os outros modulos do bundle):
      - Settings (variaveis do menu)
      - UI.Theme (cores do FOV Circle)
      - Stealth (spoof de propriedades)
      - Runtime (o loop de render)

    EXPORTA:
      - Combat - o runtime de combate
      - Combat.createFovCircle(screenGui) - o circulo do FOV

    Este ficheiro NAO e um modulo Luau: e concatenado pelo
    build.sh num unico ficheiro (dist/nexus_bundle.lua), que e o
    que se cola no executor. Os nomes (Theme, Anim, Widgets, ...)
    sao partilhados com os outros ficheiros do bundle.
]]

-- O namespace do modulo: declarado aqui porque as funcoes abaixo o
-- usam (o bundle concatena tudo num so scope).
Combat = {}

-- =====================================================================
-- 9. RUNTIME: COMBATE, VISUAIS, DEFINICOES
-- =====================================================================
--
-- A tabela Runtime e partilhada (ver src/ui.lua, onde e declarada).

-- --------------------------------------------------------------- combate

local combatConfig = {
	silentAim = false,
	aimbot = false,
	hitbox = false,
	fov = 120,
	hitChance = 90,
	smooth = 8,
	jitter = 0.35,
	hitboxScale = 1.6,
}

local aimTarget = nil
local expanded = {}
local highlights = {}
local renderConnection = nil
local aimHandlerId = nil
local frameCounter = 0
local noiseSeed = 0
local noiseOffset = { x = 0, y = 0, z = 0 }
local ZERO_VELOCITY = Vector3.new(0, 0, 0)

local enemyBuffer = {}
local enemyCount = 0
local enemyState = {}


--- O valor e um Vector3?
---
--- No Roblox um Vector3 NAO e uma tabela: type() devolve "vector" ou
--- "userdata". Um teste `type(v) == "table"` passava nos testes (onde o
--- Vector3 e uma tabela) e falhava no executor.
local function isVector3(value)
	if value == nil then
		return false
	end
	local valueType = type(value)
	if valueType == "table" then
		return type(value.X) == "number" and type(value.Y) == "number" and type(value.Z) == "number"
	end
	if valueType == "vector" or valueType == "userdata" then
		local okX, x = pcall(function()
			return value.X
		end)
		local okY, y = pcall(function()
			return value.Y
		end)
		local okZ, z = pcall(function()
			return value.Z
		end)
		return okX and okY and okZ and type(x) == "number" and type(y) == "number" and type(z) == "number"
	end
	return false
end

--- O receiver e o Workspace?
function Runtime.isWorkspace(instance)
	if instance == nil then
		return false
	end
	if instance == WorkspaceRaw or instance == Workspace then
		return true
	end
	local className = safeProp(instance, "ClassName")
	if className == "Workspace" then
		return true
	end
	return type(safeProp(instance, "Raycast")) == "function"
end

--- Limpa o cache de personagens destruidos (respawn).
local pruneCounter = 0

local function pruneStates()
	pruneCounter = pruneCounter + 1
	if pruneCounter < 30 then
		return
	end
	pruneCounter = 0

	for character in pairs(enemyState) do
		if character == nil or safeProp(character, "Parent") == nil then
			enemyState[character] = nil

			local record = expanded[character]
			if record ~= nil then
				for index = 1, #record.parts do
					local part = record.parts[index]
					local size = record.baseSizes[part]
					if part and safeProp(part, "Parent") and size then
						safeSet(part, "Size", size)
					end
					if part and safeProp(part, "Parent") and record.collide[part] ~= nil then
						safeSet(part, "CanCollide", record.collide[part])
					end
				end
				expanded[character] = nil
			end

			local highlight = highlights[character]
			if highlight ~= nil then
				if safeProp(highlight, "Parent") then
					safeCall(function()
						highlight:Destroy()
					end)
				end
				highlights[character] = nil
			end
		end
	end
end

--- Inimigos vivos (buffer reutilizado: zero alocacoes por frame).
local function enemyStates()
	pruneStates()
	enemyCount = 0
	local players = Players
	if players == nil then
		return enemyBuffer, 0
	end
	local list = safeCall(function()
		return players:GetPlayers()
	end)
	if type(list) ~= "table" then
		return enemyBuffer, 0
	end
	local localPlayer = safeProp(players, "LocalPlayer")
	for _, player in ipairs(list) do
		if player ~= localPlayer then
			local character = safeProp(player, "Character")
			if character then
				local cached = enemyState[character]
				if cached == nil then
					cached = {
						humanoid = safeCall(function()
							return character:FindFirstChildOfClass("Humanoid")
						end),
						head = safeCall(function()
							return character:FindFirstChild("Head")
						end),
					}
					enemyState[character] = cached
				end
				local humanoid = cached.humanoid
				local head = cached.head
				local health = safeProp(humanoid, "Health")
				if humanoid and head and type(health) == "number" and health > 0 then
					enemyCount = enemyCount + 1
					local entry = enemyBuffer[enemyCount]
					if entry == nil then
						entry = { player = nil, character = nil, humanoid = nil, head = nil }
						enemyBuffer[enemyCount] = entry
					end
					entry.player = player
					entry.character = character
					entry.humanoid = humanoid
					entry.head = head
				end
			end
		end
	end
	return enemyBuffer, enemyCount
end

--- Angulo (graus) entre o olhar da camara e um ponto do mundo.
local function angleTo(point)
	local cam = camera()
	if not cam then
		return 180
	end
	local cf = safeProp(cam, "CFrame")
	if cf == nil then
		return 180
	end
	local origin = safeProp(cf, "Position")
	local look = safeProp(cf, "LookVector")
	if origin == nil or look == nil then
		return 180
	end
	local delta = point - origin
	local distance = safeProp(delta, "Magnitude")
	if type(distance) ~= "number" or distance < 0.001 then
		return 0
	end
	local unit = safeProp(delta, "Unit")
	if unit == nil then
		return 0
	end
	-- Dot e um METODO (look:Dot(unit)), nao uma propriedade
	local dot = safeCall(function()
		return look:Dot(unit)
	end)
	if type(dot) ~= "number" then
		return 0
	end
	if dot > 1 then
		dot = 1
	elseif dot < -1 then
		dot = -1
	end
	return math.deg(math.acos(dot))
end

--- Escolhe o inimigo mais alinhado com a mira dentro do FOV.
local function pickTarget()
	local best = nil
	local bestAngle = combatConfig.fov
	local list, count = enemyStates()
	for index = 1, count do
		local enemy = list[index]
		local angle = angleTo(safeProp(enemy.head, "Position"))
		if angle < bestAngle then
			best = enemy
			bestAngle = angle
		end
	end
	return best, bestAngle
end

--- Desvio lento e continuo (como um jogador a corrigir a mira).
local function updateNoise()
	frameCounter = frameCounter + 1
	if frameCounter % 7 ~= 0 then
		return
	end
	noiseSeed = (noiseSeed * 1103515245 + 12345) % 2147483648
	local r1 = (noiseSeed % 1000) / 1000 - 0.5
	noiseSeed = (noiseSeed * 1103515245 + 12345) % 2147483648
	local r2 = (noiseSeed % 1000) / 1000 - 0.5
	noiseSeed = (noiseSeed * 1103515245 + 12345) % 2147483648
	local r3 = (noiseSeed % 1000) / 1000 - 0.5
	noiseOffset.x = r1 * combatConfig.jitter
	noiseOffset.y = r2 * combatConfig.jitter
	noiseOffset.z = r3 * combatConfig.jitter
end

local function aimPoint(headPosition)
	if combatConfig.jitter <= 0 then
		return headPosition
	end
	return headPosition + Vector3.new(noiseOffset.x, noiseOffset.y, noiseOffset.z)
end

--- Reescreve os argumentos de um raycast para o Head do alvo.
local function rewriteAim(self, method, args)
	if not combatConfig.silentAim then
		return false
	end
	if not Runtime.isWorkspace(self) then
		return false
	end
	if method ~= "Raycast" and method ~= "FindPartOnRayWithIgnoreList" then
		return false
	end

	local current = aimTarget
	if current == nil then
		current = pickTarget()
		if current == nil then
			return false
		end
	end
	if math.random() * 100 > combatConfig.hitChance then
		return false
	end

	local headPosition = aimPoint(safeProp(current.head, "Position"))
	if headPosition == nil then
		return false
	end

	local newArgs = {}
	for index = 1, args.n do
		newArgs[index] = args[index]
	end
	newArgs.n = args.n

	if method == "Raycast" then
		local origin = args[1]
		local direction = args[2]
		if not isVector3(origin) or not isVector3(direction) then
			return false
		end
		local delta = headPosition - origin
		local magnitude = safeProp(delta, "Magnitude")
		if type(magnitude) ~= "number" or magnitude < 0.001 then
			return false
		end
		local unit = safeProp(delta, "Unit")
		newArgs[2] = unit * safeProp(direction, "Magnitude")
		return true, newArgs
	end

	local ray = args[1]
	local ignore = args[2]
	local rayOrigin = safeProp(ray, "Origin")
	local rayDirection = safeProp(ray, "Direction")
	if not isVector3(rayOrigin) or not isVector3(rayDirection) then
		return false
	end
	local delta = headPosition - rayOrigin
	local magnitude = safeProp(delta, "Magnitude")
	if type(magnitude) ~= "number" or magnitude < 0.001 then
		return false
	end
	newArgs[1] = Ray.new(rayOrigin, safeProp(delta, "Unit") * safeProp(rayDirection, "Magnitude"))

	if type(ignore) == "table" then
		local filtered = {}
		for _, item in ipairs(ignore) do
			if item ~= current.character then
				filtered[#filtered + 1] = item
			end
		end
		newArgs[2] = filtered
	end
	return true, newArgs
end

--- Partes que definem a hitbox.
local HITBOX_PARTS = { "HumanoidRootPart", "Head", "UpperTorso", "Torso" }

local function expandCharacter(character)
	local record = expanded[character]
	if record == nil then
		record = { parts = {}, baseSizes = {}, targetSizes = {}, collide = {}, scale = nil }
		expanded[character] = record
	end

	if #record.parts == 0 then
		for _, name in ipairs(HITBOX_PARTS) do
			local part = safeCall(function()
				return character:FindFirstChild(name)
			end)
			if part and safeProp(part, "ClassName") == "BasePart" then
				record.baseSizes[part] = safeProp(part, "Size")
				record.parts[#record.parts + 1] = part
				record.collide[part] = safeProp(part, "CanCollide")
			end
		end
	end

	local scale = combatConfig.hitboxScale
	if record.scale ~= scale then
		record.scale = scale
		record.targetSizes = {}
	end

	local parts = record.parts
	for index = 1, #parts do
		local part = parts[index]
		local size = record.baseSizes[part]
		if size ~= nil and safeProp(part, "Parent") ~= nil then
			local target = record.targetSizes[part]
			if target == nil then
				target = Vector3.new(size.X * scale, size.Y * scale, size.Z * scale)
				record.targetSizes[part] = target
			end
			local current = safeProp(part, "Size")
			if current == nil or current.X ~= target.X or current.Y ~= target.Y or current.Z ~= target.Z then
				safeSet(part, "Size", target)
			end
			if safeProp(part, "CanCollide") then
				safeSet(part, "CanCollide", false)
			end
		end
	end
end

--- Trava a velocidade: sem isto a fisica atira o alvo para o ar.
local function lockVelocity(character)
	local root = safeCall(function()
		return character:FindFirstChild("HumanoidRootPart")
	end)
	if not root then
		return
	end
	local velocity = safeProp(root, "AssemblyLinearVelocity")
	if velocity and safeProp(velocity, "Magnitude") and velocity.Magnitude > 0.01 then
		safeSet(root, "AssemblyLinearVelocity", ZERO_VELOCITY)
	end
	local angular = safeProp(root, "AssemblyAngularVelocity")
	if angular and safeProp(angular, "Magnitude") and angular.Magnitude > 0.01 then
		safeSet(root, "AssemblyAngularVelocity", ZERO_VELOCITY)
	end
end

--- Destaque vermelho a indicar a hitbox expandida.
local function markTarget(character)
	if highlights[character] then
		return
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "NexusHitbox"
	highlight.Adornee = character
	highlight.FillColor = Color3.fromRGB(255, 60, 60)
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Color3.fromRGB(255, 40, 40)
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character
	Stealth.hide(highlight)
	highlights[character] = highlight
end

local function hitboxStep()
	if not combatConfig.hitbox then
		return
	end
	local list, count = enemyStates()
	for index = 1, count do
		local enemy = list[index]
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
end

local function aimbotStep(dt)
	if not combatConfig.aimbot then
		return
	end
	local cam = camera()
	if not cam then
		return
	end
	local cf = safeProp(cam, "CFrame")
	if cf == nil then
		return
	end

	local current = aimTarget
	if current == nil then
		current = pickTarget()
		if current == nil then
			return
		end
		aimTarget = current
	end

	local headPosition = aimPoint(safeProp(current.head, "Position"))
	if headPosition == nil then
		return
	end
	local origin = safeProp(cf, "Position")
	local goal = CFrame.lookAt(origin, headPosition)
	local alpha = math.clamp(dt * combatConfig.smooth, 0, 1)
	safeSet(cam, "CFrame", cf:Lerp(goal, alpha))
end

function Runtime.ensureRenderLoop()
	if renderConnection ~= nil then
		return
	end
	renderConnection = RunService.RenderStepped:Connect(function(dt)
		updateNoise()
		frameCounter = frameCounter + 1
		if frameCounter % 3 == 0 then
			local picked = pickTarget()
			if picked ~= nil then
				aimTarget = picked
			end
		end
		aimbotStep(dt)
		hitboxStep()
	end)
end

function Runtime.setSilentAim(enabled)
	combatConfig.silentAim = enabled == true
	if combatConfig.silentAim then
		if aimHandlerId == nil then
			aimHandlerId = Stealth.onNameCall(rewriteAim)
		end
	else
		if aimHandlerId ~= nil then
			Stealth.offNameCall(aimHandlerId)
			aimHandlerId = nil
		end
	end
end

function Runtime.setAimbot(enabled)
	combatConfig.aimbot = enabled == true
	if combatConfig.aimbot then
		Runtime.ensureRenderLoop()
	else
		aimTarget = nil
	end
end

function Runtime.setHitbox(enabled)
	combatConfig.hitbox = enabled == true
	if not combatConfig.hitbox then
		for character, record in pairs(expanded) do
			for index = 1, #record.parts do
				local part = record.parts[index]
				local size = record.baseSizes[part]
				if part and safeProp(part, "Parent") and size then
					safeSet(part, "Size", size)
				end
				if part and safeProp(part, "Parent") and record.collide[part] ~= nil then
					safeSet(part, "CanCollide", record.collide[part])
				end
			end
		end
		expanded = {}
		for _, highlight in pairs(highlights) do
			if safeProp(highlight, "Parent") then
				safeCall(function()
					highlight:Destroy()
				end)
			end
		end
		highlights = {}
		return
	end

	local list, count = enemyStates()
	for index = 1, count do
		local enemy = list[index]
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
	Runtime.ensureRenderLoop()
end


-- ----------------------------------------------------------------------
-- FOV CIRCLE
--
-- O circulo do FOV, fixo no centro do ecra (telemóvel: e a unica forma
-- de saber onde a mira vai buscar, porque nao ha sliders de FOV nem
-- hotkeys).
--
-- A matematica (raio em pixels a partir dos graus do FOV) entra aqui:
-- ----------------------------------------------------------------------

--- Cria o circulo do FOV, fixo no centro do ecra.
--- @param screenGui Instance o ScreenGui do menu
--- @return Instance o circulo (nil se nao for possivel cria-lo)
function Combat.createFovCircle(screenGui)
	if screenGui == nil then
		return nil
	end

	local circle = Instance.new("Frame")
	circle.Name = "NexusFovCircle"
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.fromScale(0.5, 0.5)
	circle.Size = UDim2.fromOffset(220, 220)
	circle.BackgroundTransparency = 1
	circle.BorderSizePixel = 0
	circle.ZIndex = 5
	circle.Parent = screenGui
	round(circle, 110)

	stroke(circle, Theme.colors.accent, 1.5, 0.55)
	local gradient = Instance.new("UIGradient")
	gradient.Color = Theme.accentBar()
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 0.85),
	})
	gradient.Parent = circle

	Combat.fovCircle = circle
	return circle
end

-- ----------------------------------------------------------------------
-- API publica do modulo
-- ----------------------------------------------------------------------

Combat.fovCircle = nil
Combat.runtime = Runtime
