--[[
    src/features/combat.lua
    Combate PvP: Silent Aim, Aimbot suave e Hitbox Expander.

    Silent Aim: o hook de __namecall reescreve o argumento de mira dos
    raycasts do jogo (Raycast / FindPartOnRayWithIgnoreList) para o Head do
    alvo. O jogo continua a usar o seu proprio metodo de deteccao: apenas o
    ponto de mira e substituido.

    Aimbot: desloca a Camera com CFrame:Lerp, com suavizacao e FOV.

    Hitbox Expander: aumenta a hitbox do inimigo e trava a velocidade para
    nao o lancar no ar.
]]

local Compat = require("src/ui/compat")
local Features = require("src/features/registry")
local Notify = require("src/ui/notify")
local Protect = require("src/features/protect")

local Players = Compat.cloneRef(Compat.getService("Players"))
local RunService = Compat.cloneRef(Compat.getService("RunService"))
local UserInputService = Compat.cloneRef(Compat.getService("UserInputService"))
-- a referencia crua e a clonada: o `self` que chega ao hook e sempre a
-- instancia real, por isso a comparacao nao pode ser por identidade
local WorkspaceRaw = Compat.getService("Workspace")
local Workspace = Compat.cloneRef(WorkspaceRaw)

local Combat = {}

-- --------------------------------------------------------------- configuracao

local config = {
	silentAim = false,
	aimbot = false,
	hitbox = false,
	fov = 120,
	hitChance = 90,
	smooth = 8,
	hitboxScale = 1.6,
}

-- ------------------------------------------------------------- alvo e estado

local target = nil
local expanded = {} -- character -> { parts = {...}, sizes = {...} }
local highlights = {} -- character -> Highlight
local renderConnection = nil
local aimHandlerId = nil

-- forward declarations (as funcoes abaixo usam-se entre si)
local aimbotStep
local hitboxStep
local expandCharacter
local lockVelocity
local markTarget

local function camera()
	return WorkspaceRaw and WorkspaceRaw.CurrentCamera
end

--- O valor e um Vector3 (e nao uma table qualquer)?
local function isVector3(value)
	if type(value) ~= "table" then
		return false
	end
	return type(value.X) == "number" and type(value.Y) == "number" and type(value.Z) == "number"
end

--- O receiver do namecall e o Workspace?
--- Nao pode ser por identidade: cloneref devolve um proxy distinto.
local function isWorkspace(instance)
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
	-- fallback: o proprio objecto tem os metodos de raycast do Workspace
	return type(instance.Raycast) == "function" or type(instance.FindPartOnRayWithIgnoreList) == "function"
end

local function localCharacter()
	local player = Players.LocalPlayer
	return player and player.Character
end

local function isEnemy(player)
	local localPlayer = Players.LocalPlayer
	return player ~= nil and player ~= localPlayer
end

--- Caracteres dos outros jogadores (sem o local).
local function enemies()
	local list = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if isEnemy(player) and player.Character then
			local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
			local head = player.Character:FindFirstChild("Head")
			if humanoid and head and humanoid.Health > 0 then
				list[#list + 1] = {
					player = player,
					character = player.Character,
					humanoid = humanoid,
					head = head,
				}
			end
		end
	end
	return list
end

--- Angulo (graus) entre a direccao da camara e o ponto indicado.
local function angleTo(point)
	local cam = camera()
	if not cam or not cam.CFrame then
		return 180
	end
	local origin = cam.CFrame.Position
	local look = cam.CFrame.LookVector
	local delta = point - origin
	if delta.Magnitude < 0.001 then
		return 0
	end
	local dot = look:Dot(delta.Unit)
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
	for _, enemy in ipairs(enemies()) do
		local angle = angleTo(enemy.head.Position)
		if angle < bestAngle then
			best = enemy
			bestAngle = angle
		end
	end
	return best
end

--- O tiro desta chamada deve acertar? (hit chance)
local function rollHit()
	return math.random() * 100 <= config.hitChance
end

-- --------------------------------------------------------------- tunaveis

--- Campo de visao da selecao de alvo (graus).
function Combat.setFov(value)
	config.fov = value
end

--- Probabilidade de o tiro acertar (0-100).
function Combat.setHitChance(value)
	config.hitChance = value
end

--- Velocidade de interpolacao da camara.
function Combat.setSmooth(value)
	config.smooth = value
end

--- Multiplicador da hitbox (1.0 = tamanho original).
function Combat.setHitboxScale(value)
	config.hitboxScale = value
end

-- --------------------------------------------------------------- silent aim

--- Reescreve os argumentos de um raycast para apontar ao Head do alvo.
--- @return boolean handled, table args
local function rewriteAim(self, method, args)
	if not config.silentAim then
		return false
	end
	if not isWorkspace(self) then
		return false
	end
	if method ~= "Raycast" and method ~= "FindPartOnRayWithIgnoreList" then
		return false
	end

	local current = target or pickTarget()
	if not current then
		return false
	end
	-- as chamadas do proprio menu nao sao reescritas
	if Protect.isSelfCaller() then
		return false
	end
	if not rollHit() then
		return false
	end

	local headPosition = current.head.Position
	local newArgs = {}
	for index = 1, args.n do
		newArgs[index] = args[index]
	end

	if method == "Raycast" then
		-- Raycast(origin, direction, params)
		local origin = args[1]
		local direction = args[2]
		if not isVector3(origin) or not isVector3(direction) then
			return false
		end
		local delta = headPosition - origin
		if delta.Magnitude < 0.001 then
			return false
		end
		newArgs[2] = delta.Unit * direction.Magnitude
		return true, newArgs
	end

	-- FindPartOnRayWithIgnoreList(ray, ignoreList)
	local ray = args[1]
	local ignore = args[2]
	if ray == nil or not isVector3(ray.Origin) or not isVector3(ray.Direction) then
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
	return true, newArgs
end

function Combat.setSilentAim(enabled)
	config.silentAim = enabled == true
	if config.silentAim then
		if aimHandlerId == nil then
			aimHandlerId = Protect.onNameCall(rewriteAim)
		end
		Notify.show("Silent Aim on", "ok")
	else
		target = nil
		if aimHandlerId ~= nil then
			Protect.offNameCall(aimHandlerId)
			aimHandlerId = nil
		end
		Notify.show("Silent Aim off", "info")
	end
end

-- ----------------------------------------------------------------- aimbot

--- Roda a cada frame: escolhe alvo e move a camara com suavizacao.
aimbotStep = function(dt)
	if not config.aimbot then
		return
	end
	local cam = camera()
	if not cam or not cam.CFrame then
		return
	end
	local current = pickTarget()
	if not current then
		return
	end
	target = current

	local origin = cam.CFrame.Position
	local goal = CFrame.lookAt(origin, current.head.Position)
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

--- Liga o loop de render se ja nao estiver ligado.
function Combat.ensureRenderLoop()
	if renderConnection ~= nil then
		return
	end
	renderConnection = RunService.RenderStepped:Connect(function(dt)
		aimbotStep(dt)
		hitboxStep()
	end)
end

-- --------------------------------------------------------- hitbox expander

--- Partes que definem a hitbox de um character.
local HITBOX_PARTS = { "HumanoidRootPart", "Head", "UpperTorso", "Torso" }

expandCharacter = function(character)
	local record = expanded[character]
	if record == nil then
		record = { parts = {}, sizes = {}, canCollide = {} }
		expanded[character] = record
	end

	for _, name in ipairs(HITBOX_PARTS) do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			if record.sizes[part] == nil then
				record.sizes[part] = part.Size
				record.parts[#record.parts + 1] = part
				-- a colisao off evita que a fisica lance o alvo
				record.canCollide[part] = part.CanCollide
				part.CanCollide = false
			end
			local size = record.sizes[part]
			part.Size = Vector3.new(
				size.X * config.hitboxScale,
				size.Y * config.hitboxScale,
				size.Z * config.hitboxScale
			)
		end
	end
end

--- Trava a velocidade: sem isto o personagem e atirado para o ar quando a
--- hitbox cresce. A colisao e desligada nas partes expandidas para que a
--- fisica nao empurre o alvo.
lockVelocity = function(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local velocity = root.AssemblyLinearVelocity
	if velocity and velocity.Magnitude > 0.01 then
		root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
	end
	local angular = root.AssemblyAngularVelocity
	if angular and angular.Magnitude > 0.01 then
		root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
	end
end

function Combat.setHitboxExpander(enabled)
	config.hitbox = enabled == true
	if not config.hitbox then
		for character, record in pairs(expanded) do
			for index, part in ipairs(record.parts) do
				local size = record.sizes[part]
				if part.Parent and size then
					part.Size = size
				end
				if part.Parent and record.canCollide[part] ~= nil then
					part.CanCollide = record.canCollide[part]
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

	for _, enemy in ipairs(enemies()) do
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
	Combat.ensureRenderLoop()
	Notify.show("Hitbox Expander on", "ok")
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

--- Actualiza as hitboxes expandidas a cada frame (mantem o tamanho, trava a
--- velocidade e cobre inimigos que entram depois).
hitboxStep = function()
	if not config.hitbox then
		return
	end
	for _, enemy in ipairs(enemies()) do
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
end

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
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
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
		Combat.setFov(value)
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
		Combat.setHitChance(value)
	end,
})

Features.register({
	id = "aimbot",
	tab = "main",
	section = "Combat",
	kind = "toggle",
	order = 4,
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
	order = 5,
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
		Combat.setSmooth(value)
	end,
})

Features.register({
	id = "hitbox_expander",
	tab = "main",
	section = "Combat",
	kind = "toggle",
	order = 6,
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
	order = 7,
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
		Combat.setHitboxScale(value / 100)
	end,
})

return Combat
