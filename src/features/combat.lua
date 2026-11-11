--[[
    src/features/combat.lua
    Kill All (NPCs do workspace) e Auto Farm (mira no NPC mais proximo).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Features = require("src/features/registry")
local Notify = require("src/ui/notify")

local Combat = {}

local farmRunning = false
local farmThread = nil

--- Elimina todos os NPCs com Humanoid no workspace.
function Combat.killAll()
	local killed = 0
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") then
			local humanoid = obj:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				local player = Players:GetPlayerFromCharacter(obj)
				if not player then
					humanoid.Health = 0
					killed = killed + 1
				end
			end
		end
	end
	Notify.show(string.format("Kill All: %d NPC eliminados", killed), killed > 0 and "ok" or "info")
end

--- Procura o NPC com Humanoid mais proximo do jogador.
local function nearestNPC()
	local player = Players.LocalPlayer
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	local best, bestDist = nil, math.huge
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") then
			local humanoid = obj:FindFirstChildOfClass("Humanoid")
			local hrp = obj:FindFirstChild("HumanoidRootPart")
			if humanoid and hrp and humanoid.Health > 0 then
				if not Players:GetPlayerFromCharacter(obj) then
					local dist = (hrp.Position - root.Position).Magnitude
					if dist < bestDist then
						best, bestDist = obj, dist
					end
				end
			end
		end
	end
	return best
end

--- Auto Farm: teleporte para o NPC mais proximo e ataca com a ferramenta equipada.
function Combat.setAutoFarm(enabled)
	farmRunning = enabled and true or false
	if farmRunning == false then
		if farmThread then
			task.cancel(farmThread)
			farmThread = nil
		end
		Notify.show("Auto Farm off", "info")
		return
	end

	Notify.show("Auto Farm on", "ok")

	farmThread = task.spawn(function()
		while farmRunning do
			local ok, err = pcall(function()
				local player = Players.LocalPlayer
				local character = player and player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if not root then
					return
				end
				local target = nearestNPC()
				if not target then
					return
				end
				local targetRoot = target:FindFirstChild("HumanoidRootPart")
				if not targetRoot then
					return
				end
				local humanoid = target:FindFirstChildOfClass("Humanoid")
				if humanoid and humanoid.Health <= 0 then
					return
				end
				-- posiciona atras do alvo
				root.CFrame = targetRoot.CFrame * CFrame.new(0, 0, -3.2)
				-- ataca com a ferramenta equipada
				local tool = character:FindFirstChildOfClass("Tool")
				if tool then
					tool:Activate()
				end
			end)
			if not ok then
				-- ignora erros de frame e continua
			end
			task.wait(0.12)
		end
	end)
end

Features.register({
	id = "auto_farm",
	tab = "main",
	kind = "toggle",
	order = 1,
	label = "Auto Farm",
	description = "Perseguicao e ataque automatico",
	default = false,
	onChange = function(value)
		Combat.setAutoFarm(value)
	end,
})

Features.register({
	id = "kill_all",
	tab = "main",
	kind = "button",
	order = 2,
	label = "Kill All",
	description = "Elimina todos os NPCs do mapa",
	icon = "skull",
	onClick = function()
		Combat.killAll()
	end,
})

Features.register({
	id = "anti_aim",
	tab = "main",
	kind = "toggle",
	order = 3,
	label = "Anti-Aim",
	description = "Rotacao continua do character",
	default = false,
	onChange = function(value)
		Combat.setAntiAim(value)
	end,
})

--- Anti-Aim: roda o HumanoidRootPart continuamente.
local antiAimConnection = nil
function Combat.setAntiAim(enabled)
	if enabled then
		if antiAimConnection then
			return
		end
		local angle = 0
		antiAimConnection = RunService.RenderStepped:Connect(function(dt)
			local player = Players.LocalPlayer
			local character = player and player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not root then
				return
			end
			angle = angle + dt * 540
			local cf = root.CFrame
			root.CFrame = CFrame.new(cf.Position) * CFrame.Angles(0, math.rad(angle), 0) * cf.Rotation
		end)
		Notify.show("Anti-Aim on", "ok")
	else
		if antiAimConnection then
			antiAimConnection:Disconnect()
			antiAimConnection = nil
		end
		Notify.show("Anti-Aim off", "info")
	end
end

function Combat.cleanup()
	farmRunning = false
	if farmThread then
		task.cancel(farmThread)
		farmThread = nil
	end
	if antiAimConnection then
		antiAimConnection:Disconnect()
		antiAimConnection = nil
	end
end

return Combat
