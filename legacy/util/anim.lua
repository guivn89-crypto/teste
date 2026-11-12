--[[
    legacy/util/anim.lua
    Camada de animação: TweenService com easings do tema e suporte a
    "reduce motion" (usado nas Settings).

    Modulo singleton (sem .new).
]]

local TweenService = game:GetService("TweenService")

local Anim = {}

Anim.enabled = true
Anim.speed = 1

local EASE = {
	back = Enum.EasingStyle.Back,
	sine = Enum.EasingStyle.Sine,
	quad = Enum.EasingStyle.Quad,
	quart = Enum.EasingStyle.Quart,
	expo = Enum.EasingStyle.Exponential,
	elastic = Enum.EasingStyle.Elastic,
}

local DIRECTION = {
	out = Enum.EasingDirection.Out,
	["in"] = Enum.EasingDirection.In,
	["inout"] = Enum.EasingDirection.InOut,
}

--- Define se as animações correm (Reduce Motion nas Settings).
function Anim.setEnabled(enabled)
	Anim.enabled = enabled == true
end

--- Multiplicador global de velocidade (0.5 .. 2).
function Anim.setSpeed(multiplier)
	local m = tonumber(multiplier) or 1
	if m < 0.25 then
		m = 0.25
	elseif m > 3 then
		m = 3
	end
	Anim.speed = m
end

--- Normaliza uma duração pela velocidade global.
function Anim.duration(seconds)
	return (tonumber(seconds) or 0.2) * Anim.speed
end

--- Cria e executa um tween.
--- @param instance Instance
--- @param seconds number
--- @param properties table
--- @param style string|Enum.EasingStyle opcional ("back", "sine", ...)
--- @param direction string|Enum.EasingDirection opcional ("out", "in", "inout")
function Anim.tween(instance, seconds, properties, style, direction)
	if not instance then
		return nil
	end
	if not Anim.enabled then
		for key, value in pairs(properties or {}) do
			pcall(function()
				instance[key] = value
			end)
		end
		return nil
	end
	local easingStyle = EASE[style] or style or EASE.back
	local easingDirection = DIRECTION[direction] or direction or DIRECTION.out
	local info = TweenInfo.new(Anim.duration(seconds), easingStyle, easingDirection)
	local tween = TweenService:Create(instance, info, properties)
	tween:Play()
	return tween
end

--- Tween com easing Back (entrada elástica).
function Anim.back(instance, seconds, properties, direction)
	return Anim.tween(instance, seconds, properties, EASE.back, direction or DIRECTION.out)
end

--- Tween com easing Sine (movimento suave, sem overshoot).
function Anim.sine(instance, seconds, properties, direction)
	return Anim.tween(instance, seconds, properties, EASE.sine, direction or DIRECTION.out)
end

--- Fade de opacidade de um GuiObject (BackgroundTransparency / TextTransparency).
function Anim.fade(instance, seconds, to, style, direction)
	if not instance then
		return nil
	end
	local properties = {}
	if instance:IsA("TextLabel") or instance:IsA("TextButton") then
		properties.TextTransparency = to
	end
	if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		properties.ImageTransparency = to
	end
	if instance:IsA("Frame") or instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("ImageLabel") then
		if instance.BackgroundTransparency ~= nil then
			properties.BackgroundTransparency = to
		end
	end
	return Anim.tween(instance, seconds, properties, style or EASE.sine, direction or DIRECTION.out)
end

--- Aplica propriedades imediatamente, sem animação.
function Anim.snap(instance, properties)
	if not instance then
		return
	end
	for key, value in pairs(properties or {}) do
		pcall(function()
			instance[key] = value
		end)
	end
end

--- Espera com task.wait (compatível com Mobile/PC).
function Anim.wait(seconds)
	task.wait(Anim.duration(seconds))
end

return Anim
