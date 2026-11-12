--[[
    legacy/init.lua
    Bootstrap do Menu-hyzerlx: cria a ScreenGui, corre a intro e monta as abas.

    Este modulo Nao instala o require: essa responsabilidade e do entry point
    (main.lua), que resolve as fontes antes de qualquer require correr.
]]

local Init = {}

--- Arranca o menu.
--- @return table {gui, menu, env, hud}
function Init.boot()
	local Compat = require("legacy/ui/compat")
	local Intro = require("legacy/ui/intro")
	local Window = require("legacy/ui/window")
	local Tabs = require("legacy/ui/tabs")
	local Notify = require("legacy/ui/notify")
	local Theme = require("legacy/ui/theme")
	local Widgets = require("legacy/ui/widgets")

	-- a proteccao e a primeira coisa: o hook de __namecall e global e tem de
	-- estar activo antes de a UI existir, senao ha uma janela em que um
	-- scan consegue encontrar o nosso container
	local Protect = require("legacy/features/protect")
	-- o hook e global: tem de estar activo antes de a UI existir, senao ha
	-- uma janela em que um scan encontra o nosso container
	Protect.install()
	Protect.installAntiKick()
	Protect.installGetfenvGuard()

	-- importa os modulos de features para registarem os seus descriptors
	require("legacy/features/visuals")
	require("legacy/features/combat")
	require("legacy/features/settings")
	require("legacy/features/misc")

	local Settings = require("legacy/features/settings")

	local screenGui, hudSource = Compat.createScreenGui("MenuHyzerlx")
	local env = Compat.detect()

	-- protecao extra do container (syn.protect_gui), quando o executor
	-- a tem: o menu fica opaco a scans que percorram o CoreGui
	Compat.protectGui(screenGui)

	-- a UI e o seu container ficam invisiveis a scans por nome
	Protect.hide(screenGui)
	if screenGui.Parent then
		Protect.protectContainer(screenGui.Parent)
	end

	Notify.attach(screenGui)

	local menu = Window.create(screenGui, {
		title = "MENU-HYZERLX",
		subtitle = "EXECUTOR",
	})

	-- opacidade do painel (controlada em Settings)
	menu.setOpacity = function(value)
		menu.window.BackgroundTransparency = math.clamp(value, 0, 0.7)
	end
	Settings.bind(menu)

	-- contador de FPS na barra superior
	local fpsLabel = Widgets.text(menu.chrome, "0 FPS", 9, Theme.colors.textFaint, "medium", Enum.TextXAlignment.Right)
	fpsLabel.Size = UDim2.fromOffset(70, 0)
	fpsLabel.Position = UDim2.new(1, -210, 0, 0)
	fpsLabel.Visible = false
	Settings.setFpsLabel(fpsLabel)

	-- conteudo das abas
	for _, tab in ipairs(Window.TABS) do
		local body = menu.pageBody(tab.id)
		Tabs.build(body, tab.id)
	end
	menu.switchTo("main")

	-- navegacao por clique na sidebar
	for id, entry in pairs(menu.tabButtons) do
		entry.button.MouseButton1Click:Connect(function()
			menu.switchTo(id)
		end)
	end

	-- intro
	Intro.play(screenGui, {
		title = "MENU-HYZERLX",
		subtitle = "ROBLOX EXECUTOR SUITE",
		onComplete = function()
			Notify.show(string.format("%s pronto", env.name), "ok")
		end,
	})

	return {
		gui = screenGui,
		menu = menu,
		env = env,
		hud = hudSource,
	}
end

return Init
