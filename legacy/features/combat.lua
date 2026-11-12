--[[
    legacy/features/combat.lua
    Combate PvP: Silent Aim, Aimbot suave e Hitbox Expander.

    Humanizacao (para nao parecer um bot):
      - Hit Chance: cada disparo e reescrito apenas com a probabilidade
        configurada, e o ponto de mira recebe um desvio aleatorio.
      - Smooth: a camara persegue o alvo com interpolacao, nunca salta.
      - Jitter: um desvio lento e continuo, como um jogador a corrigir.

    Performance: o loop de RenderStepped nao aloca nada por frame (as
    tabelas de inimigos sao reutilizadas) e a selecao de alvo corre a
    cada N frames, com o alvo guardado entre frames.
]]

local Compat = require("legacy/ui/compat")
local Features = require("legacy/features/registry")
local Notify = require("legacy/ui/notify")
local Protect = require("legacy/features/protect")

local Players = Compat.cloneRef(Compat.getService("Players"))
local RunService = Compat.cloneRef(Compat.getService("RunService"))
-- a referencia crua e a clonada: o `self` que chega ao hook e sempre a
-- instancia real, por isso a comparacao nao pode ser por identidade
local WorkspaceRaw = Compat.getService("Workspace")
local Workspace = Compat.cloneRef(WorkspaceRaw)

local Combat = {}

-- forward declarations (as funcoes abaixo usam-se entre si)
local aimbotStep
local hitboxStep
local expandCharacter
local lockVelocity
local markTarget

-- --------------------------------------------------------------- configuracao

local config = {
	silentAim = false,
	aimbot = false,
	hitbox = false,
	fov = 120,
	hitChance = 90,
	smooth = 8,
	jitter = 0.35,
	hitboxScale = 1.6,
	maxDistance = 500,
}

-- alvo actual (reutilizado, sem alocacoes por frame)
local target = nil
local expanded = {} -- character -> { parts = {...}, sizes = {...} }
local highlights = {} -- character -> Highlight
local renderConnection = nil
local aimHandlerId = nil
local frameCounter = 0
local noiseSeed = 0
local noiseOffset = { x = 0, y = 0, z = 0 }

-- ------------------------------------------------------------------- alvo

local function camera()
	if Workspace == nil then
		return nil
	end
	return Workspace.CurrentCamera
end

--- Inimigos vivos.
---
--- Performance: o buffer e reutilizado entre frames (sem alocar por
--- frame) e o estado de cada inimigo e cacheado por character, para nao
--- repetir FindFirstChild a cada frame.
local enemyBuffer = {}
local enemyCount = 0
local enemyState = {} -- character -> { humanoid, head }

--- Limpa o cache de personagens destruidos (respawn).
---
--- Sem isto, `enemyState`, `expanded` e `highlights` crescem a cada morte:
--- o personagem novo e outra chave, e o antigo nunca sai. Em partidas
--- longas isso e uma fuga de memoria real.
---
--- Ao limpar, o tamanho e a colisao das partes sao restaurados (o
--- personagem ja morreu, mas o rigor nao e deixar o modelo com a
--- hitbox expandida).
local pruneCounter = 0

local function pruneStates()
	pruneCounter = pruneCounter + 1
	if pruneCounter < 30 then
		return
	end
	pruneCounter = 0

	for character in pairs(enemyState) do
		if character == nil or character.Parent == nil then
			enemyState[character] = nil

			local record = expanded[character]
			if record ~= nil then
				for index = 1, #record.parts do
					local part = record.parts[index]
					local size = record.baseSizes[part]
					if part.Parent and size then
						part.Size = size
					end
					if part.Parent and record.collide[part] ~= nil then
						part.CanCollide = record.collide[part]
					end
				end
				expanded[character] = nil
			end

			local highlight = highlights[character]
			if highlight ~= nil then
				if highlight.Parent then
					highlight:Destroy()
				end
				highlights[character] = nil
			end
		end
	end
end

local function enemyStates()
	pruneStates()
	enemyCount = 0
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= Players.LocalPlayer then
			local character = player.Character
			if character then
				local cached = enemyState[character]
				if cached == nil then
					cached = {
						humanoid = character:FindFirstChildOfClass("Humanoid"),
						head = character:FindFirstChild("Head"),
					}
					enemyState[character] = cached
				end
				local humanoid = cached.humanoid
				local head = cached.head
				if humanoid and head and humanoid.Health > 0 then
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
	if not cam or not cam.CFrame then
		return 180
	end
	local origin = cam.CFrame.Position
	local look = cam.CFrame.LookVector
	local delta = point - origin
	local distance = delta.Magnitude
	if distance < 0.001 then
		return 0
	end
	-- normaliza sem depender de operadores: Unit existe em todas as versoes
	local unit = delta.Unit
	local dot = look:Dot(unit)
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
	local bestAngle = config.fov
	local list, count = enemyStates()
	for index = 1, count do
		local enemy = list[index]
		local angle = angleTo(enemy.head.Position)
		if angle < bestAngle then
			best = enemy
			bestAngle = angle
		end
	end
	return best, bestAngle
end

--- Desvio lento e continuo: muda de valor a cada alguns frames, como um
--- jogador a ajustar a mira a mao.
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
	noiseOffset.x = r1 * config.jitter
	noiseOffset.y = r2 * config.jitter
	noiseOffset.z = r3 * config.jitter
end

--- Ponto de mira com o desvio humano aplicado.
local function aimPoint(headPosition)
	if config.jitter <= 0 then
		return headPosition
	end
	return headPosition + Vector3.new(noiseOffset.x, noiseOffset.y, noiseOffset.z)
end

--- O tiro desta chamada deve ser reescrito?
local function rollHit()
	return math.random() * 100 <= config.hitChance
end

-- --------------------------------------------------------------- silent aim

--- Reescreve os argumentos de um raycast para o Head do alvo.
---
--- O handler devolve (true, "args", newArgs): o hook executa entao a
--- chamada original com os argumentos novos. (Devolver os argumentos
--- como se fossem o resultado da chamada devolvia um Vector3 ao jogo
--- onde ele esperava um RaycastResult.)
--- @return boolean handled, string mode, table args
local function rewriteAim(self, method, args)
	if not config.silentAim then
		return false
	end
	if not Combat.isWorkspace(self) then
		return false
	end
	if method ~= "Raycast" and method ~= "FindPartOnRayWithIgnoreList" then
		return false
	end

	local current = target
	if current == nil then
		current = pickTarget()
		if current == nil then
			return false
		end
	end
	if not rollHit() then
		return false
	end

	local headPosition = aimPoint(current.head.Position)
	local newArgs = {}
	for index = 1, args.n do
		newArgs[index] = args[index]
	end
	newArgs.n = args.n

	if method == "Raycast" then
		-- Raycast(origin, direction, params)
		local origin = args[1]
		local direction = args[2]
		if not Combat.isVector3(origin) or not Combat.isVector3(direction) then
			return false
		end
		local delta = headPosition - origin
		if delta.Magnitude < 0.001 then
			return false
		end
		newArgs[2] = delta.Unit * direction.Magnitude
		return true, "args", newArgs
	end

	-- FindPartOnRayWithIgnoreList(ray, ignoreList)
	local ray = args[1]
	local ignore = args[2]
	if ray == nil or not Combat.isVector3(ray.Origin) or not Combat.isVector3(ray.Direction) then
		return false
	end
	local delta = headPosition - ray.Origin
	if delta.Magnitude < 0.001 then
		return false
	end
	newArgs[1] = Ray.new(ray.Origin, delta.Unit * ray.Direction.Magnitude)

	-- o alvo tem de sair da lista de ignorados
	local filtered = {}
	if type(ignore) == "table" then
		for _, item in ipairs(ignore) do
			if item ~= current.character then
				filtered[#filtered + 1] = item
			end
		end
	end
	newArgs[2] = filtered
	return true, "args", newArgs
end

function Combat.setSilentAim(enabled)
	config.silentAim = enabled == true
	if config.silentAim then
		if aimHandlerId == nil then
			aimHandlerId = Protect.onNameCall(rewriteAim)
		end
		Notify.show("Silent Aim on", "ok")
	else
		if aimHandlerId ~= nil then
			Protect.offNameCall(aimHandlerId)
			aimHandlerId = nil
		end
		Notify.show("Silent Aim off", "info")
	end
end

-- ------------------------------------------------------------------ aimbot

--- Move a camara para o alvo com interpolacao.
aimbotStep = function(dt)
	if not config.aimbot then
		return
	end
	local cam = camera()
	if not cam or not cam.CFrame then
		return
	end

	local current = target
	if current == nil then
		current = pickTarget()
		if current == nil then
			return
		end
		target = current
	end

	local origin = cam.CFrame.Position
	local goal = CFrame.lookAt(origin, aimPoint(current.head.Position))
	local alpha = math.clamp(dt * config.smooth, 0, 1)
	cam.CFrame = cam.CFrame:Lerp(goal, alpha)
end

function Combat.setAimbot(enabled)
	config.aimbot = enabled == true
	if config.aimbot then
		Combat.ensureRenderLoop()
		Notify.show("Aimbot on", "ok")
	else
		target = nil
		Notify.show("Aimbot off", "info")
	end
end

-- --------------------------------------------------------- hitbox expander

--- Partes que definem a hitbox de um character.
local HITBOX_PARTS = { "HumanoidRootPart", "Head", "UpperTorso", "Torso" }

-- Performance: o Vector3 do tamanho expandido e calculado uma vez por
-- escala (e nao a cada frame), e as partes sao procuradas uma unica vez
-- por character. Sem isto, o loop de render alocava varios Vector3 por
-- inimigo e por frame.
local ZERO_VELOCITY = Vector3.new(0, 0, 0)

expandCharacter = function(character)
	local record = expanded[character]
	if record == nil then
		-- baseSizes guarda o tamanho ORIGINAL da parte: e a partir dele
		-- que o tamanho expandido e calculado, senao a escala ia
		-- multiplicar-se a cada mudanca de slider
		-- targetSizes guarda o tamanho JA EXPANDIDO: evita alocar um
		-- Vector3 novo por parte e por frame (60 alocacoes/s por inimigo
		-- no mobile)
		record = { parts = {}, baseSizes = {}, targetSizes = {}, collide = {}, scale = nil }
		expanded[character] = record
	end

	-- as partes so sao procuradas uma vez por character
	if #record.parts == 0 then
		for _, name in ipairs(HITBOX_PARTS) do
			local part = character:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				record.baseSizes[part] = part.Size
				record.parts[#record.parts + 1] = part
				record.collide[part] = part.CanCollide
			end
		end
	end

	-- a escala mudou? entao recalcula os tamanhos a partir do original
	local scale = config.hitboxScale
	if record.scale ~= scale then
		record.scale = scale
		record.targetSizes = {}
	end

	local parts = record.parts
	for index = 1, #parts do
		local part = parts[index]
		local size = record.baseSizes[part]
		if size ~= nil and part.Parent ~= nil then
			local target = record.targetSizes[part]
			if target == nil then
				target = Vector3.new(size.X * scale, size.Y * scale, size.Z * scale)
				record.targetSizes[part] = target
			end
			-- so escreve se o tamanho mudou: o jogo pode repor o tamanho
			-- original, mas nao vale a pena escrever quando ja esta certo
			local current = part.Size
			if current.X ~= target.X or current.Y ~= target.Y or current.Z ~= target.Z then
				part.Size = target
			end
			-- a colisao e desligada: uma hitbox maior empurraria o
			-- personagem pela fisica (e e o que o "voar" no ar)
			if part.CanCollide then
				part.CanCollide = false
			end
		end
	end
end

--- Trava a velocidade: sem isto o personagem e atirado para o ar
--- quando a hitbox cresce. A colisao e desligada nas partes
--- expandidas para que a fisica nao empurre o alvo.
lockVelocity = function(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local velocity = root.AssemblyLinearVelocity
	if velocity and velocity.Magnitude > 0.01 then
		root.AssemblyLinearVelocity = ZERO_VELOCITY
	end
	local angular = root.AssemblyAngularVelocity
	if angular and angular.Magnitude > 0.01 then
		root.AssemblyAngularVelocity = ZERO_VELOCITY
	end
end

--- Destaque vermelho no alvo expandido (indica onde esta a hitbox grande).
markTarget = function(character)
	if highlights[character] then
		return
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "HxHitbox"
	highlight.Adornee = character
	highlight.FillColor = Color3.fromRGB(255, 60, 60)
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Color3.fromRGB(255, 40, 40)
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character
	Protect.hide(highlight)
	highlights[character] = highlight
end

function Combat.setHitboxExpander(enabled)
	config.hitbox = enabled == true
	if not config.hitbox then
		for character, record in pairs(expanded) do
			for index = 1, #record.parts do
				local part = record.parts[index]
				local size = record.baseSizes[part]
				if part.Parent and size then
					part.Size = size
				end
				if part.Parent and record.collide[part] ~= nil then
					part.CanCollide = record.collide[part]
				end
			end
		end
		expanded = {}
		for character, highlight in pairs(highlights) do
			if highlight.Parent then
				highlight:Destroy()
			end
			highlights[character] = nil
		end
		Notify.show("Hitbox Expander off", "info")
		return
	end

	local list, count = enemyStates()
	for index = 1, count do
		local enemy = list[index]
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
	Combat.ensureRenderLoop()
	Notify.show("Hitbox Expander on", "ok")
end

--- Actualiza as hitboxes expandidas a cada frame (mantem o tamanho, trava
--- a velocidade e cobre inimigos que entram depois).
hitboxStep = function()
	if not config.hitbox then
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

-- ------------------------------------------------------------ loop de render

--- Liga o loop de render se ja nao estiver ligado.
function Combat.ensureRenderLoop()
	if renderConnection ~= nil then
		return
	end
	renderConnection = RunService.RenderStepped:Connect(function(dt)
		updateNoise()

		-- a selecao de alvo e cara: refaz de 3 em 3 frames
		frameCounter = frameCounter + 1
		if frameCounter % 3 == 0 then
			local picked = pickTarget()
			if picked ~= nil then
				target = picked
			elseif target ~= nil then
				-- o alvo pode ter morrido ou saído do FOV
				if angleTo(target.head.Position) > config.fov then
					target = nil
				end
			end
		end

		aimbotStep(dt)
		hitboxStep()
	end)
end

-- -------------------------------------------------------------------- utils

--- Campo de visao da selecao de alvo (graus).
function Combat.setFov(value)
	config.fov = value
end

--- Probabilidade de o tiro acertar (0-100).
function Combat.setHitChance(value)
	config.hitChance = value
end

--- Desvio aleatorio da mira (0-1).
function Combat.setJitter(value)
	config.jitter = value
end

--- Velocidade de interpolacao da camara.
function Combat.setSmooth(value)
	config.smooth = value
end

--- Multiplicador da hitbox (1.0 = tamanho original).
function Combat.setHitboxScale(value)
	config.hitboxScale = value
end

--- O receiver e o Workspace?
--- Nao pode ser por identidade: cloneref devolve um proxy distinto.
function Combat.isWorkspace(instance)
	if instance == nil then
		return false
	end
	if instance == WorkspaceRaw or instance == Workspace then
		return true
	end
	local className = instance.ClassName
	if className == "Workspace" then
		return true
	end
	return type(instance.Raycast) == "function"
		or type(instance.FindPartOnRayWithIgnoreList) == "function"
end

--- O valor e um Vector3?
---
--- Atencao: no Roblox um Vector3 NAO e uma tabela. `type(Vector3.new())`
--- devolve "vector" (as versoes mais recentes do motor) ou "userdata" (as
--- mais antigas) - nunca "table". Um teste `type(v) == "table"` passava
--- nos testes (onde o Vector3 e uma tabela) e falhava no executor, com o
--- silent aim silenciosamente desligado.
function Combat.isVector3(value)
	if value == nil then
		return false
	end
	local valueType = type(value)
	if valueType == "table" then
		return type(value.X) == "number"
			and type(value.Y) == "number"
			and type(value.Z) == "number"
	end
	if valueType == "vector" or valueType == "userdata" then
		-- leitura defensiva: o valor pode ser outro userdata
		local okX, x = pcall(function()
			return value.X
		end)
		if not okX or type(x) ~= "number" then
			return false
		end
		local okY, y = pcall(function()
			return value.Y
		end)
		if not okY or type(y) ~= "number" then
			return false
		end
		local okZ, z = pcall(function()
			return value.Z
		end)
		return okZ and type(z) == "number"
	end
	return false
end

-- ------------------------------------------------------------------- cleanup

function Combat.cleanup()
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	if aimHandlerId then
		Protect.offNameCall(aimHandlerId)
		aimHandlerId = nil
	end
	config.silentAim = false
	config.aimbot = false
	Combat.setHitboxExpander(false)
end

-- ------------------------------------------------------------------- registo

Features.register({
	id = "silent_aim",
	tab = "main",
	section = "Combat",
	kind = "toggle",
	order = 1,
	label = "Silent Aim",
	description = "Mira assistida no Head do inimigo",
	default = false,
	onChange = function(value)
		Combat.setSilentAim(value)
	end,
})

Features.register({
	id = "aim_fov",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 2,
	label = "Aim FOV",
	description = "Campo de visao da selecao de alvo",
	min = 30,
	max = 360,
	step = 5,
	default = 120,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		config.fov = value
	end,
})

Features.register({
	id = "hit_chance",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 3,
	label = "Hit Chance",
	description = "Probabilidade de o tiro acertar",
	min = 10,
	max = 100,
	step = 5,
	default = 90,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		config.hitChance = value
	end,
})

Features.register({
	id = "aim_jitter",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 4,
	label = "Aim Jitter",
	description = "Desvio aleatorio da mira",
	min = 0,
	max = 100,
	step = 5,
	default = 35,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		config.jitter = value / 100
	end,
})

Features.register({
	id = "aimbot",
	tab = "main",
	section = "Combat",
	kind = "toggle",
	order = 5,
	label = "Aimbot",
	description = "Camera segue o alvo com suavizacao",
	default = false,
	onChange = function(value)
		Combat.setAimbot(value)
	end,
})

Features.register({
	id = "aim_smooth",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 6,
	label = "Aim Smooth",
	description = "Velocidade de interpolacao da camara",
	min = 1,
	max = 30,
	step = 1,
	default = 8,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		config.smooth = value
	end,
})

Features.register({
	id = "hitbox_expander",
	tab = "main",
	section = "Combat",
	kind = "toggle",
	order = 7,
	label = "Hitbox Expander",
	description = "Aumenta a hitbox do inimigo",
	default = false,
	onChange = function(value)
		Combat.setHitboxExpander(value)
	end,
})

Features.register({
	id = "hitbox_scale",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 8,
	label = "Hitbox Scale",
	description = "Multiplicador da hitbox",
	min = 100,
	max = 300,
	step = 10,
	default = 160,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		config.hitboxScale = value / 100
	end,
})

return Combat
