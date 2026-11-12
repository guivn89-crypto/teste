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

-- 0) enums: os membros usados tem de existir no motor do Roblox.
-- O mock so e util se for fiel: um membro a mais (Expo, Circ,
-- GothamSemibold) deixa o codigo passar nos testes e rebentar no executor.
print("[0] enums")
local EnumCheck = require("./enum_check")
do
	local enumChecks, enumFailures = EnumCheck.run(sources, env.Enum, check)
	if #enumFailures > 0 then
		for _, failure in ipairs(enumFailures) do
			print("  - " .. tostring(failure))
		end
	end
end

-- 1) modulos
print("[1] modulos")
local modulePaths = {
	"legacy/util/anim",
	"legacy/util/state",
	"legacy/ui/theme",
	"legacy/ui/compat",
	"legacy/ui/icons",
	"legacy/ui/widgets",
	"legacy/ui/notify",
	"legacy/ui/window",
	"legacy/ui/intro",
	"legacy/ui/tabs",
	"legacy/features/registry",
	"legacy/features/visuals",
	"legacy/features/combat",
	"legacy/features/protect",
	"legacy/features/settings",
	"legacy/features/misc",
	"legacy/init",
}

local loaded = {}
for _, path in ipairs(modulePaths) do
	local ok, module = pcall(loadModule, path)
	check("require " .. path, ok and module ~= nil, module)
	if ok then
		loaded[path] = module
	end
end

-- cada modulo tem de carregar isoladamente, como o executor faz: um erro
-- no topo de um modulo (ex: uma enum lida ao construir uma tabela) so
-- aparece quando esse modulo e o primeiro a ser carregado.
print("[1b] modulos isolados")
do
	local isolatedCache = {}
	local function loadIsolated(path)
		if isolatedCache[path] ~= nil then
			return isolatedCache[path]
		end
		local file = path
		if not file:match("%.lua$") then
			file = file .. ".lua"
		end
		local chunk = loadstring("return function(require)\n" .. sources[file] .. "\nend", "@" .. file)
		setfenv(chunk, env)
		local factory = chunk()
		local module = factory(loadIsolated)
		isolatedCache[path] = module
		return module
	end

	local isolatedPaths = {}
	for path in pairs(sources) do
		isolatedPaths[#isolatedPaths + 1] = (path:gsub("%.lua$", ""))
	end
	table.sort(isolatedPaths)

	for _, path in ipairs(isolatedPaths) do
		local ok, err = pcall(loadIsolated, path)
		check("carrega isolado: " .. path, ok, err)
	end
end

-- 2) registry
print("[2] registry")
local registry = loaded["legacy/features/registry"]
if registry then
	check("aba main tem features", #registry.forTab("main") >= 2)
	check("aba visuals tem features", #registry.forTab("visuals") >= 2)
	check("aba settings tem features", #registry.forTab("settings") >= 2)
	check("aba misc tem features", #registry.forTab("misc") >= 2)
	check("ESP registado", registry.get("esp") ~= nil)
	check("Fullbright registado", registry.get("fullbright") ~= nil)
	check("Silent Aim registado", registry.get("silent_aim") ~= nil)
	check("Aimbot registado", registry.get("aimbot") ~= nil)
	check("Hitbox Expander registado", registry.get("hitbox_expander") ~= nil)
	check("Block Scans registado", registry.get("protect_scan") ~= nil)
	check("UI Scale registado", registry.get("ui_scale") ~= nil)
	check("NO FOG registado", registry.get("no_fog") ~= nil)
	check("seccao Combat tem features", #registry.forSection("main", "Combat") >= 3)
	check("seccao Overlay tem features", #registry.forSection("visuals", "Overlay") >= 3)
	check("seccao Protection tem features", #registry.forSection("misc", "Protection") >= 3)
end

-- 3) boot
print("[3] boot")
local ok, instance = pcall(function()
	local init = loaded["legacy/init"]
	return init.boot()
end)
check("boot sem erro", ok, instance)

if ok and instance then
	local gui = instance.gui
	check("ScreenGui criada", gui ~= nil)
	check("ScreenGui tem parent", gui ~= nil and gui.Parent ~= nil)

	-- a UI fica escondida a scans: container protegido e instancia marcada
	local protect = loaded["legacy/features/protect"]
	check("UI escondida", protect.hiddenInstances[gui] == true)
	check("container da UI protegido", protect.isProtected(gui.Parent) == true)
	check("container e opaco ao scan", protect.isGuiContainer(gui.Parent) == true)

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
	local visuals = loaded["legacy/features/visuals"]
	check("ESP liga/desliga sem erro", (pcall(function()
		visuals.setESP(true)
		visuals.setESP(false)
	end)))
	check("Fullbright liga/desliga sem erro", (pcall(function()
		visuals.setFullbright(true)
		visuals.setFullbright(false)
	end)))
	check("No Fog liga/desliga sem erro", (pcall(function()
		visuals.setNoFog(true)
		visuals.setNoFog(false)
	end)))

	-- ESP via Drawing API: box, nome e barra de vida
	local before = 0
	for _ in pairs(env.__mock.drawings) do
		before = before + 1
	end
	visuals.setESP(true)
	env.game:GetService("RunService").RenderStepped:fire(0.016)
	local after = 0
	local visibleCount = 0
	for _, drawing in pairs(env.__mock.drawings) do
		after = after + 1
		if drawing.Visible then
			visibleCount = visibleCount + 1
		end
	end
	check("ESP cria box, nome e barra de vida", after - before == 3, after - before)
	check("ESP desenha os objectos", visibleCount == 3, visibleCount)
	visuals.setESP(false)

	local combat = loaded["legacy/features/combat"]
	check("Silent Aim liga/desliga sem erro", (pcall(function()
		combat.setSilentAim(true)
		combat.setSilentAim(false)
	end)))
	check("Aimbot liga/desliga sem erro", (pcall(function()
		combat.setAimbot(true)
		combat.setAimbot(false)
	end)))
	check("Hitbox Expander liga/desliga sem erro", (pcall(function()
		combat.setHitboxExpander(true)
		combat.setHitboxExpander(false)
	end)))

	check("proteccao instala sem erro", (pcall(function()
		protect.install()
	end)))
	check("nome bloqueado reconhecido", protect.shouldHideName("ESP") == true)
	check("nome normal nao bloqueado", protect.shouldHideName("Workspace") == false)
	check("prefixo do menu bloqueado", protect.shouldHideName("Hxteste") == true)
	check("nome do jogo nao bloqueado", protect.shouldHideName("Head") == false)
	check("remote de report reconhecido", protect.isReportRemote({ Name = "ReportPlayer" }) == true)
	check("remote normal nao reconhecido", protect.isReportRemote({ Name = "GunFire" }) == false)

	-- o bypass: um scan do jogo pela UI devolve nil, mas o resto do
	-- container continua visivel e o nosso proprio codigo nao se bloqueia.
	-- Usa o protect ja carregado no env principal, porque o hook vive na
	-- metatable partilhada das instances (como no Roblox).
	local protectModule = loaded["legacy/features/protect"]
	protectModule.install()
	check("hook manual instalado", protectModule.hookMethod == "manual", protectModule.hookMethod)

	local coreGui = env.game:GetService("CoreGui")
	local fakeGui = env.Instance.new("Folder")
	fakeGui.Name = "MenuHyzerlx"
	fakeGui.Parent = coreGui
	local legitGui = env.Instance.new("Folder")
	legitGui.Name = "LegitGui"
	legitGui.Parent = coreGui

	env.__mock.checkcallerValue = false -- chamada do jogo (o anti-cheat)
	check("scan do jogo pela UI bloqueado", coreGui:FindFirstChild("MenuHyzerlx") == nil)
	check("scan do jogo por nome legitimo passa", coreGui:FindFirstChild("LegitGui") ~= nil)

	env.__mock.checkcallerValue = true -- chamada do executor
	check("scan do proprio menu passa", coreGui:FindFirstChild("MenuHyzerlx") ~= nil)

	-- proteccao de getfenv: o jogo ve um ambiente limpo (sem as APIs do
	-- executor), mas o nosso proprio codigo ve o ambiente real
	local guardInstalled = protect.installGetfenvGuard()
	check("guard de getfenv instalado", guardInstalled == true)
	if guardInstalled then
		env.__mock.checkcallerValue = false -- chamada do jogo
		local gameEnv = env.getfenv(0)
		check("jogo nao ve gethui", rawget(gameEnv, "gethui") == nil)
		check("jogo nao ve hookmetamethod", rawget(gameEnv, "hookmetamethod") == nil)
		check("jogo nao ve cloneref", rawget(gameEnv, "cloneref") == nil)

		env.__mock.checkcallerValue = true -- chamada do executor
		local ownEnv = env.getfenv(0)
		check("executor ve gethui", rawget(ownEnv, "gethui") ~= nil)
		check("executor ve hookmetamethod", rawget(ownEnv, "hookmetamethod") ~= nil)
	end

	-- silent aim: o raycast e reescrito para o Head do inimigo
	local handlerCount = #protect.handlers
	combat.setSilentAim(true)
	combat.setHitChance(100) -- determinismo: sem o rng no teste
	check("silent aim regista handler", #protect.handlers == handlerCount + 1)

	local enemy = env.game:GetService("Players"):GetPlayers()[2]
	local enemyHead = enemy.Character:FindFirstChild("Head")
	local origin = env.Vector3.new(0, 5, 0)
	local rayArgs = table.pack(origin, env.Vector3.new(0, 0, -1), nil)
	local handled, mode, newArgs = protect.handlers[#protect.handlers](env.workspace, "Raycast", rayArgs)
	check("raycast reescrito", handled == true)
	check("raycast reescreve os argumentos", mode == "args")
	if handled and type(newArgs) == "table" then
		local expected = (enemyHead.Position - origin).Unit
		check("raycast aponta ao Head do inimigo",
			tostring(newArgs[2]) == tostring(expected),
			tostring(newArgs[2]))
	end

	local ray = env.Ray.new(origin, env.Vector3.new(0, 0, -1))
	local rayHandled, rayMode, rayArgs = protect.handlers[#protect.handlers](
		env.workspace,
		"FindPartOnRayWithIgnoreList",
		table.pack(ray, {})
	)
	check("FindPartOnRayWithIgnoreList reescrito", rayHandled == true)
	check("FindPartOnRay reescreve os argumentos", rayMode == "args")
	if rayHandled and type(rayArgs) == "table" then
		check("ray aponta ao Head do inimigo",
			tostring(rayArgs[1].Direction) == tostring((enemyHead.Position - origin).Unit),
			tostring(rayArgs[1].Direction))
	end

	combat.setSilentAim(false)
	check("silent aim remove o handler", #protect.handlers == handlerCount)

	-- hitbox expander: a hitbox cresce e volta ao tamanho original
	local enemyRoot = enemy.Character:FindFirstChild("HumanoidRootPart")
	local originalSize = enemyRoot.Size
	local originalCollide = enemyRoot.CanCollide
	combat.setHitboxExpander(true)
	check("hitbox expandida", enemyRoot.Size.X > originalSize.X, tostring(enemyRoot.Size.X))
	check("colisao desligada na hitbox", enemyRoot.CanCollide == false)
	combat.setHitboxExpander(false)
	check("hitbox restaurada", enemyRoot.Size.X == originalSize.X, tostring(enemyRoot.Size.X))
	check("colisao restaurada", enemyRoot.CanCollide == originalCollide)

	local settings = loaded["legacy/features/settings"]
	check("Settings sem erro", (pcall(function()
		settings.setScale(0.8)
		settings.setOpacity(0.2)
		settings.setFps(true)
		settings.setFps(false)
	end)))

	local misc = loaded["legacy/features/misc"]
	check("Misc sem erro", (pcall(function()
		misc.copyDiscord()
		misc.copyServerId()
		misc.showInfo()
	end)))

	-- 6) compat
	print("[6] compat")
	local compat = loaded["legacy/ui/compat"]
	check("detecta executor", type(compat.detect()) == "table")
	check("detecta mobile", compat.isMobile() == true)
	check("hud parent resolve", compat.getHudParent() ~= nil)
	check("clipboard guard sem crash", compat.copyToClipboard("teste") ~= nil)
	check("mock simula um executor", compat.hasGetHui() == true)
	check("cloneref degrada para a referencia original", compat.cloneRef(env.game) == env.game)
	check("Drawing API presente", compat.hasDrawing() == true)

	-- 7) intro
	print("[7] intro")
	local intro = loaded["legacy/ui/intro"]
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
	local notify = loaded["legacy/ui/notify"]
	check("toast criado sem erro", (pcall(function()
		notify.show("teste", "ok")
	end)))
	local toastHost = findByName(gui, "Toasts")
	check("contentor de toasts existe", toastHost ~= nil)

	-- 9) regressoes: os erros que esta auditoria encontrou em producao
	print("[9] regressoes")

	-- 9.1 rawget sobre uma Instance
	-- No Roblox, rawget(instance, "Name") lanca "rawget table expected,
	-- got instance". O codigo nunca pode fazer rawget sobre uma instance.
	local rawgetOk = pcall(function()
		return env.rawget(coreGui, "Name")
	end)
	check("mock: rawget sobre instance lanca (como no motor)", rawgetOk == false)
	check("isReportRemote nao rebenta com instance real",
		pcall(protect.isReportRemote, coreGui) == true)
	check("isGuiContainer nao rebenta com instance real",
		pcall(protect.isGuiContainer, coreGui) == true)
	check("filterInstances nao rebenta com instances reais",
		pcall(protect.filterInstances, { coreGui, gui }) == true)
	check("remote real nao e de report", protect.isReportRemote(coreGui) == false)

	local fakeReport = env.Instance.new("RemoteEvent")
	fakeReport.Name = "ReportPlayer"
	fakeReport.Parent = coreGui
	check("remote de report real reconhecido", protect.isReportRemote(fakeReport) == true)

	-- 9.2 GroupTransparency so existe no CanvasGroup
	local groupOk = pcall(function()
		local frame = env.Instance.new("Frame")
		frame.GroupTransparency = 1
	end)
	check("mock: GroupTransparency num Frame lanca (como no motor)", groupOk == false)
	local toast = notify.show("regressao", "info")
	check("toast e um CanvasGroup (GroupTransparency valido)",
		toast ~= nil and toast.ClassName == "CanvasGroup", toast and toast.ClassName)

	-- 9.3 deteccao de Vector3 (no Roblox nunca e "table")
	check("isVector3 reconhece um Vector3 real", combat.isVector3(env.Vector3.new(1, 2, 3)) == true)
	check("isVector3 rejeita uma string", combat.isVector3("x") == false)
	check("isVector3 rejeita nil", combat.isVector3(nil) == false)

	-- 9.4 parenting da ScreenGui
	local guiParentOk = pcall(function()
		local orphan = env.Instance.new("ScreenGui")
		orphan.Parent = env.Instance.new("Folder")
	end)
	check("mock: ScreenGui fora de CoreGui/PlayerGui lanca (como no motor)", guiParentOk == false)

	local function insideGuiHost(instance)
		local current = instance
		local guard = 0
		while current ~= nil and guard < 32 do
			guard = guard + 1
			local className = current.ClassName
			if className == "CoreGui" or className == "PlayerGui" or className == "StarterGui" then
				return true
			end
			current = current.Parent
		end
		return false
	end
	check("ScreenGui do menu esta dentro de CoreGui/PlayerGui", insideGuiHost(gui) == true)

	-- 9.5 fontes: nenhum label pode ficar sem fonte
	local theme = loaded["legacy/ui/theme"]
	check("getFont nunca devolve nil", theme.getFont("bold") ~= nil)
	check("getFont com peso desconhecido nao rebenta",
		pcall(theme.getFont, "peso-inexistente") == true)
	local missingFont = 0
	local function walkFonts(node)
		for _, child in ipairs(node.Children) do
			if child.ClassName == "TextLabel" and child.Font == nil then
				missingFont = missingFont + 1
			end
			walkFonts(child)
		end
	end
	walkFonts(gui)
	check("todas as TextLabels tem fonte", missingFont == 0, missingFont)

	-- 9.6 slider: responde a touch (mobile)
	local function findByNameUnder(node, name)
		for _, child in ipairs(node.Children) do
			if child.Name == name then
				return child
			end
			local nested = findByNameUnder(child, name)
			if nested ~= nil then
				return nested
			end
		end
		return nil
	end

	local sliderTrack = findByNameUnder(gui, "Track")
	check("slider tem track", sliderTrack ~= nil)
	if sliderTrack ~= nil then
		sliderTrack.AbsoluteSize = env.Vector2.new(200, 6)
		sliderTrack.AbsolutePosition = env.Vector2.new(0, 0)
		local sliderFill = findByNameUnder(sliderTrack, "Fill")
		sliderTrack:fire("InputBegan", {
			UserInputType = env.Enum.UserInputType.Touch,
			Position = env.Vector2.new(100, 0),
		})
		local ratio = sliderFill and sliderFill.Size.X.Scale or -1
		check("slider responde a touch", math.abs(ratio - 0.5) < 0.02, ratio)
	end

	-- 9.7 drag da janela: move e respeita os limites do ecra
	local chrome = findByName(gui, "Chrome")
	local windowFrame = findByName(gui, "Window")
	local rootFrame = findByName(gui, "Root")
	check("chrome existe", chrome ~= nil)
	if chrome ~= nil and windowFrame ~= nil and rootFrame ~= nil then
		rootFrame.AbsoluteSize = env.Vector2.new(1000, 600)
		windowFrame.AbsoluteSize = env.Vector2.new(400, 300)
		local uis = env.game:GetService("UserInputService")

		chrome:fire("InputBegan", {
			UserInputType = env.Enum.UserInputType.MouseButton1,
			Position = env.Vector2.new(500, 100),
		})
		uis.InputChanged:fire({
			UserInputType = env.Enum.UserInputType.MouseMovement,
			Position = env.Vector2.new(100, 100),
		})
		local left = windowFrame.Position.X.Offset
		check("drag move a janela", left < 500, left)
		check("drag nao deixa a janela sair do ecra", left >= 200 - 0.01, left)

		uis.InputChanged:fire({
			UserInputType = env.Enum.UserInputType.MouseMovement,
			Position = env.Vector2.new(1400, 100),
		})
		local right = windowFrame.Position.X.Offset
		check("drag nao deixa a janela sair pela direita", right <= 800 + 0.01, right)
	end

	-- 9.8 ESP: esconde os desenhos quando o jogador morre
	visuals.setESP(true)
	env.game:GetService("RunService").RenderStepped:fire(0.016)
	local enemyHumanoid = enemy.Character:FindFirstChildOfClass("Humanoid")
	if enemyHumanoid ~= nil then
		enemyHumanoid.Health = 0
		env.game:GetService("RunService").RenderStepped:fire(0.016)
		local visible = 0
		for _, drawing in pairs(env.__mock.drawings) do
			if drawing.Visible then
				visible = visible + 1
			end
		end
		check("ESP esconde quando o jogador morre", visible == 0, visible)
		enemyHumanoid.Health = 100
	end
	visuals.setESP(false)

	-- 9.9 performance do hook: 20 mil chamadas nao podem arrastar
	local started = os.clock()
	for _ = 1, 20000 do
		coreGui:FindFirstChild("LegitGui")
	end
	local elapsed = os.clock() - started
	check("hook do namecall e barato (20k chamadas)", elapsed < 2.0, string.format("%.3fs", elapsed))

	-- 9.10 proteccao do container (syn.protect_gui)
	check("syn.protect_gui foi chamado com a ScreenGui",
		env.__mock.protectedGui == gui, env.__mock.protectedGui)

	-- 9.11 contrato do hookmetamethod: tem de devolver o handler anterior
	local originalHandler = env.hookmetamethod(env.game, "__namecall", function()
		return nil
	end)
	check("hookmetamethod devolve um handler original utilizavel",
		type(originalHandler) == "function")
	env.hookmetamethod(env.game, "__namecall", originalHandler)
	check("o jogo volta a responder depois de um hookmetamethod",
		coreGui:FindFirstChild("LegitGui") ~= nil)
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
