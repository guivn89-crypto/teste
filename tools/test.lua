--[[
    tools/test.lua
    Teste headless do Menu-hyzerlx.

    Carrega as fontes reais (dist/sources.lua, gerado por tools/build.sh) num
    ambiente com o mock da API Roblox e verifica que:
      - todos os modulos carregam
      - a ScreenGui e criada
      - a janela, sidebar, 4 abas e botao flutuante existem
      - os widgets (toggles/sliders/botoes) foram construidos
      - a troca de aba move o CanvasGroup
      - as features ligam/desligam sem erro

    Uso:
        bash tools/build.sh && luau tools/test.lua
--]]

local Roblox = require("./mock/roblox")
local env = Roblox.install()

local failures = {}
local checks = 0

local function check(label, condition, detail)
	checks = checks + 1
	if condition then
		print(string.format("  PASS  %s", label))
	else
		print(string.format("  FAIL  %s%s", label, detail and (" -> " .. tostring(detail)) or ""))
		table.insert(failures, label)
	end
end

-- ------------------------------------------------------------------
-- fontes reais do projecto
-- ------------------------------------------------------------------
local sources = require("../dist/sources")
if type(sources) ~= "table" then
	error("[test] dist/sources.lua invalido - corre `bash tools/build.sh` primeiro")
end

local cache = {}

--- Compila um modulo com o ambiente do mock e devolve a sua tabela.
local function loadModule(path)
	if cache[path] ~= nil then
		return cache[path]
	end
	local file = path
	if not file:match("%.lua$") then
		file = file .. ".lua"
	end
	local source = sources[file]
	if not source then
		error("[test] fonte em falta: " .. file)
	end
	local chunk = loadstring(source, "@" .. file)
	if not chunk then
		error("[test] falha ao compilar: " .. file)
	end
	setfenv(chunk, env)
	local ok, result = pcall(chunk)
	if not ok then
		error("[test] erro ao correr " .. file .. ": " .. tostring(result))
	end
	cache[path] = result
	return result
end

env.require = loadModule

local function findByName(root, name)
	for _, child in ipairs(root.Children) do
		if child.Name == name then
			return child
		end
		local nested = findByName(child, name)
		if nested then
			return nested
		end
	end
	return nil
end

local function findByClass(root, className)
	for _, child in ipairs(root.Children) do
		if child.ClassName == className then
			return child
		end
	end
	return nil
end

local function countByClass(root, className)
	local count = 0
	local function walk(node)
		for _, child in ipairs(node.Children) do
			if child.ClassName == className then
				count = count + 1
			end
			walk(child)
		end
	end
	walk(root)
	return count
end

print("== Menu-hyzerlx :: teste headless =")

-- 1) modulos
print("[1] modulos")
local modulePaths = {
	"src/util/anim",
	"src/util/state",
	"src/ui/theme",
	"src/ui/compat",
	"src/ui/icons",
	"src/ui/widgets",
	"src/ui/notify",
	"src/ui/window",
	"src/ui/intro",
	"src/ui/tabs",
	"src/features/registry",
	"src/features/visuals",
	"src/features/combat",
	"src/features/settings",
	"src/features/misc",
	"src/init",
}

local loaded = {}
for _, path in ipairs(modulePaths) do
	local ok, module = pcall(loadModule, path)
	check("require " .. path, ok and module ~= nil, module)
	if ok then
		loaded[path] = module
	end
end

-- 2) registry
print("[2] registry")
local registry = loaded["src/features/registry"]
if registry then
	check("aba main tem features", #registry.forTab("main") >= 2)
	check("aba visuals tem features", #registry.forTab("visuals") >= 2)
	check("aba settings tem features", #registry.forTab("settings") >= 2)
	check("aba misc tem features", #registry.forTab("misc") >= 2)
	check("ESP registado", registry.get("esp") ~= nil)
	check("Fullbright registado", registry.get("fullbright") ~= nil)
	check("Kill All registado", registry.get("kill_all") ~= nil)
	check("Auto Farm registado", registry.get("auto_farm") ~= nil)
	check("UI Scale registado", registry.get("ui_scale") ~= nil)
	check("NO FOG registado", registry.get("no_fog") ~= nil)
end

-- 3) boot
print("[3] boot")
local ok, instance = pcall(function()
	local init = loaded["src/init"]
	return init.boot()
end)
check("boot sem erro", ok, instance)

if ok and instance then
	local gui = instance.gui
	check("ScreenGui criada", gui ~= nil)
	check("ScreenGui tem parent", gui ~= nil and gui.Parent ~= nil)

	check("Root frame existe", findByName(gui, "Root") ~= nil)
	check("janela existe", findByName(gui, "Window") ~= nil)
	check("sidebar existe", findByName(gui, "Sidebar") ~= nil)
	check("botao flutuante existe", findByName(gui, "Fab") ~= nil)

	for _, tabName in ipairs({ "Main", "Visuals", "Settings", "Misc" }) do
		check("aba " .. tabName .. " na sidebar", findByName(gui, tabName) ~= nil)
	end

	local buttons = countByClass(gui, "TextButton")
	check("widgets TextButton criados", buttons >= 10, buttons)
	check("CanvasGroups de aba criados", countByClass(gui, "CanvasGroup") >= 4)
	check("UICorner aplicados", countByClass(gui, "UICorner") >= 20)
	check("UIStroke aplicados", countByClass(gui, "UIStroke") >= 8)
	check("UIGradient aplicados", countByClass(gui, "UIGradient") >= 3)
	check("UIScale responsivo presente", countByClass(gui, "UIScale") >= 1)
	check("UIListLayout presente", countByClass(gui, "UIListLayout") >= 1)

	-- 4) transicao de aba
	print("[4] transicao")
	local visualsGroup = findByName(gui, "visuals")
	local mainGroup = findByName(gui, "main")
	check("grupo da aba main criado", mainGroup ~= nil)
	check("grupo da aba visuals criado", visualsGroup ~= nil)

	if visualsGroup and mainGroup then
		check("main visivel no inicio", mainGroup.Visible == true)

		instance.menu.switchTo("visuals")
		check("apos switchTo, visuals visivel", visualsGroup.Visible == true)
		-- o mock aplica o tween instantaneamente: o destino final ja esta la
		check("apos switchTo, visuals fica no centro", visualsGroup.Position.X.Offset == 0,
			visualsGroup.Position.X.Offset)
		check("apos switchTo, visuals opaco", visualsGroup.GroupTransparency == 0,
			visualsGroup.GroupTransparency)
		check("apos switchTo, main sai para a esquerda", mainGroup.Position.X.Offset < 0,
			mainGroup.Position.X.Offset)
		check("apos switchTo, main transparente", mainGroup.GroupTransparency == 1,
			mainGroup.GroupTransparency)

		-- avanca o tempo virtual: o delay de 0.24s esconde o grupo anterior
		env.__mock.pump(0.5)
		check("apos o delay, main fica escondido", mainGroup.Visible == false)
		check("apos o delay, visuals continua visivel", visualsGroup.Visible == true)
	end

	-- 5) features
	print("[5] features")
	local visuals = loaded["src/features/visuals"]
	check("ESP liga/desliga sem erro", (pcall(function()
		visuals.setESP(true)
		visuals.setESP(false)
	end)))
	check("Fullbright liga/desliga sem erro", (pcall(function()
		visuals.setFullbright(true)
		visuals.setFullbright(false)
	end)))

	local combat = loaded["src/features/combat"]
	check("Auto Farm liga/desliga sem erro", (pcall(function()
		combat.setAutoFarm(true)
		combat.setAutoFarm(false)
	end)))
	check("Kill All sem erro", (pcall(function()
		combat.killAll()
	end)))

	local settings = loaded["src/features/settings"]
	check("Settings sem erro", (pcall(function()
		settings.setScale(0.8)
		settings.setOpacity(0.2)
		settings.setFps(true)
		settings.setFps(false)
	end)))

	local misc = loaded["src/features/misc"]
	check("Misc sem erro", (pcall(function()
		misc.copyDiscord()
		misc.copyServerId()
		misc.showInfo()
	end)))

	-- 6) compat
	print("[6] compat")
	local compat = loaded["src/ui/compat"]
	check("detecta executor", type(compat.detect()) == "table")
	check("detecta mobile", compat.isMobile() == true)
	check("hud parent resolve", compat.getHudParent() ~= nil)
	check("clipboard guard sem crash", compat.copyToClipboard("teste") ~= nil)
	check("sem APIs de executor = executa", compat.hasGetHui() == false)

	-- 7) intro
	print("[7] intro")
	local intro = loaded["src/ui/intro"]
	local introDone = false
	local introGroup = nil
	local okIntro = pcall(function()
		intro.play(gui, {
			title = "TESTE",
			subtitle = "SUITE",
			onComplete = function()
				introDone = true
			end,
		})
		-- a intro cria um CanvasGroup proprio
		for _, child in ipairs(gui.Children) do
			if child.Name == "Intro" then
				introGroup = child
			end
		end
	end)
	check("intro corre sem erro", okIntro)
	check("intro cria o seu CanvasGroup", introGroup ~= nil)

	if introGroup then
		-- avanca o tempo virtual ate a intro terminar
		env.__mock.pump(3.0)
		check("intro completa e chama onComplete", introDone == true)
		check("intro destroi o seu grupo", introGroup.Parent == nil)
	end

	-- 8) toasts
	print("[8] toasts")
	local notify = loaded["src/ui/notify"]
	check("toast criado sem erro", (pcall(function()
		notify.show("teste", "ok")
	end)))
	local toastHost = findByName(gui, "Toasts")
	check("contentor de toasts existe", toastHost ~= nil)
end

print("")
print(string.format("checks: %d, falhas: %d", checks, #failures))
if #failures > 0 then
	for _, failure in ipairs(failures) do
		print("  - " .. failure)
	end
	os.exit(1)
end
print("todos os checks passaram")
