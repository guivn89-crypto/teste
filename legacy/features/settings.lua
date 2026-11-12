--[[
    legacy/features/settings.lua
    Preferencias do proprio menu: escala da UI, opacidade, animacoes, FPS.
]]

local RunService = game:GetService("RunService")

local Features = require("legacy/features/registry")
local Anim = require("legacy/util/anim")
local Notify = require("legacy/ui/notify")

local Settings = {}

local menuRef = nil
local fpsLabel = nil
local fpsConnection = nil

--- Liga o modulo ao shell para poder mudar escala e opacidade.
function Settings.bind(menu)
	menuRef = menu
end

--- Regista o label onde o contador de FPS e desenhado.
function Settings.setFpsLabel(label)
	fpsLabel = label
end

--- Liga/desliga o contador de FPS.
function Settings.setFps(enabled)
	if enabled then
		if fpsConnection then
			return
		end
		local frames = 0
		local last = os.clock()
		fpsConnection = RunService.RenderStepped:Connect(function()
			frames = frames + 1
			local now = os.clock()
			if now - last >= 0.5 then
				local fps = math.floor(frames / (now - last))
				if fpsLabel and fpsLabel.Parent then
					fpsLabel.Text = string.format("%d FPS", fps)
				end
				frames = 0
				last = now
			end
		end)
		if fpsLabel then
			fpsLabel.Visible = true
		end
		Notify.show("FPS counter on", "ok")
	else
		if fpsConnection then
			fpsConnection:Disconnect()
			fpsConnection = nil
		end
		if fpsLabel then
			fpsLabel.Visible = false
		end
		Notify.show("FPS counter off", "info")
	end
end

--- Aplica a escala da UI ao shell.
function Settings.setScale(value)
	if menuRef and menuRef.setScale then
		menuRef.setScale(value)
	end
end

--- Aplica a opacidade do painel ao shell.
function Settings.setOpacity(value)
	if menuRef and menuRef.setOpacity then
		menuRef.setOpacity(value)
	end
end

Features.register({
	id = "ui_scale",
	tab = "settings",
	section = "Interface",
	kind = "slider",
	order = 1,
	label = "UI Scale",
	description = "Escala global do menu",
	min = 50,
	max = 100,
	step = 5,
	default = 100,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		Settings.setScale(value / 100)
	end,
})

Features.register({
	id = "ui_opacity",
	tab = "settings",
	section = "Interface",
	kind = "slider",
	order = 2,
	label = "Background Opacity",
	description = "Transparencia do painel",
	min = 0,
	max = 60,
	step = 5,
	default = 12,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		Settings.setOpacity(value / 100)
	end,
})

Features.register({
	id = "ui_animations",
	tab = "settings",
	section = "Interface",
	kind = "toggle",
	order = 3,
	label = "Animations",
	description = "Transicoes entre abas e fades",
	default = true,
	onChange = function(value)
		Anim.setEnabled(value)
		Notify.show(value and "Animations on" or "Animations off", "info")
	end,
})

Features.register({
	id = "ui_speed",
	tab = "settings",
	section = "Performance",
	kind = "slider",
	order = 4,
	label = "Animation Speed",
	description = "Velocidade de todas as animacoes",
	min = 50,
	max = 200,
	step = 10,
	default = 100,
	format = function(v)
		return string.format("%.1fx", v / 100)
	end,
	onChange = function(value)
		Anim.setSpeed(value / 100)
	end,
})

Features.register({
	id = "ui_fps",
	tab = "settings",
	section = "Performance",
	kind = "toggle",
	order = 5,
	label = "FPS Counter",
	description = "Contador no canto do menu",
	default = false,
	onChange = function(value)
		Settings.setFps(value)
	end,
})

function Settings.cleanup()
	if fpsConnection then
		fpsConnection:Disconnect()
		fpsConnection = nil
	end
end

return Settings
