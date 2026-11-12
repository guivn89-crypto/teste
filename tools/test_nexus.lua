--[[
    tools/test_nexus.lua
    Teste headless do nexus_final.lua.

    Corre o ficheiro real contra o mock da API Roblox (tools/mock/roblox.lua)
    e verifica:

      - a UI e criada (ScreenGui, janela, botao flutuante, 4 abas)
      - as abas usam UIListLayout + UIPadding e o conteudo tem widgets
      - o hook de __namecall foi instalado MANUALMENTE (sem hookmetamethod)
      - o hook bloqueia FireServer/InvokeServer em remotes de report
      - o hook esconde a UI a scans (FindFirstChild / GetChildren)
      - o hook anula o Kick do LocalPlayer
      - o spoof de propriedades devolve o valor ORIGINAL ao jogo
      - os globais do executor ficam ocultos para o jogo
      - o arraste da janela e do botao flutuante funciona (mouse e touch)
      - o UIScale existe e responde a escala do utilizador

    Uso:
        bash tools/build.sh && luau tools/test_nexus.lua
]]

local Roblox = require("./mock/roblox")
local env = Roblox.install()

local Instance = env.Instance
local Enum = env.Enum
local Vector2 = env.Vector2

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

print("== NexusHub :: teste headless (nexus_final.lua) =")

-- --------------------------------------------------------------------
-- 0) o ficheiro corre
-- --------------------------------------------------------------------

-- getconnections e uma API de executor: o mock nao a tem, por isso
-- injeta-se uma fake ANTES do script arrancar (o script captura as APIs
-- do executor no arranque).
local fakeConnections = {
	{
		Source = "AntiCheatService.ChildAdded",
		Function = function() end,
		Disconnect = function(self)
			self.disconnected = true
		end,
	},
	{
		Source = "PlayerGui.ChildAdded",
		Function = function() end,
		Disconnect = function(self)
			self.disconnected = true
		end,
	},
}
env.getconnections = function(signal)
	return fakeConnections
end
local rawGetconnections = env.getconnections

local source = require("../dist/nexus_sources")
local chunk = loadstring(source, "@nexus_final.lua")
setfenv(chunk, env)

local ok, instance = pcall(chunk)
check("o ficheiro corre sem erro", ok, instance)
if not ok then
	print("-- abortado: o script nao arrancou")
	return
end

local gui = instance.gui
local menu = instance.menu
local stealth = instance.stealth

-- --------------------------------------------------------------------
-- 1) UI
-- --------------------------------------------------------------------

check("ScreenGui criado", gui ~= nil)
check("ScreenGui parentizado", gui ~= nil and gui.Parent ~= nil, gui and gui.Parent)
check("janela criada", menu ~= nil and menu.window ~= nil)
check("botao flutuante criado", menu ~= nil and menu.fab ~= nil)
check("UIScale na janela", menu ~= nil and menu.uiScale ~= nil)

local function walk(root, visitor)
	for _, child in ipairs(root.Children) do
		visitor(child)
		walk(child, visitor)
	end
end

local function countByClass(root, className)
	local count = 0
	walk(root, function(child)
		if child.ClassName == className then
			count = count + 1
		end
	end)
	return count
end

local function countByName(root, name)
	local count = 0
	walk(root, function(child)
		if child.Name == name then
			count = count + 1
		end
	end)
	return count
end

local function findByClass(root, className)
	for _, child in ipairs(root.Children) do
		if child.ClassName == className then
			return child
		end
		local nested = findByClass(child, className)
		if nested then
			return nested
		end
	end
	return nil
end

check("4 botoes de aba", menu ~= nil and countByClass(menu.tabList, "TextButton") == 4,
	menu and countByClass(menu.tabList, "TextButton"))
check("abas usam UIListLayout", menu ~= nil and findByClass(menu.tabList, "UIListLayout") ~= nil)
check("abas usam UIPadding", menu ~= nil and findByClass(menu.tabList, "UIPadding") ~= nil)
check("conteudo usa UIListLayout (4 paginas)", menu ~= nil and countByClass(menu.content, "UIListLayout") >= 4,
	menu and countByClass(menu.content, "UIListLayout"))

local body = menu.pageBody("combat")
local widgetCount = countByName(body, "Toggle") + countByName(body, "Slider")
check("aba Combat tem widgets", widgetCount >= 8, widgetCount)

local miscBody = menu.pageBody("misc")
local protectionWidgets = countByName(miscBody, "Toggle")
check("aba Misc tem proteccao", protectionWidgets >= 6, protectionWidgets)

-- --------------------------------------------------------------------
-- 2) hook de __namecall
-- --------------------------------------------------------------------

check("hook instalado manualmente", stealth.hookMethod == "manual", stealth.hookMethod)
check("hook nao usa hookmetamethod", stealth.hookMethod ~= "hookmetamethod")

local reportRemote = Instance.new("RemoteEvent")
reportRemote.Name = "ReportCheat"
local normalRemote = Instance.new("RemoteEvent")
normalRemote.Name = "GameAction"

env.__mock.checkcallerValue = false -- chamada do jogo
reportRemote:FireServer("x")
normalRemote:FireServer("x")
normalRemote:InvokeServer("y")

check("FireServer em remote de report foi bloqueado", (reportRemote.fireCount or 0) == 0, reportRemote.fireCount)
check("FireServer em remote normal passou", (normalRemote.fireCount or 0) == 1, normalRemote.fireCount)
check("InvokeServer em remote normal passou", (normalRemote.invokeCount or 0) == 1, normalRemote.invokeCount)

-- --------------------------------------------------------------------
-- 3) scans
-- --------------------------------------------------------------------

local container = gui.Parent

env.__mock.checkcallerValue = false -- chamada do jogo
local found = container:FindFirstChild("NexusHub")
check("scan por nome nao encontra a UI", found == nil, found)

local children = container:GetChildren()
local leaked = false
for _, child in ipairs(children) do
	if child == gui then
		leaked = true
	end
end
check("GetChildren filtra a UI", not leaked)

-- o proprio menu continua a ver-se a si proprio
env.__mock.checkcallerValue = true
local selfFound = container:FindFirstChild("NexusHub")
check("o menu ve-se a si proprio", selfFound ~= nil)
env.__mock.checkcallerValue = false

-- --------------------------------------------------------------------
-- 4) anti-kick
-- --------------------------------------------------------------------

local localPlayer = env.game:GetService("Players").LocalPlayer
localPlayer:Kick()
check("Kick do LocalPlayer foi engolido", (localPlayer.kickCount or 0) == 0, localPlayer.kickCount)

-- --------------------------------------------------------------------
-- 5) spoofing de propriedades
-- --------------------------------------------------------------------

local humanoid = localPlayer.Character:FindFirstChildOfClass("Humanoid")
check("Humanoid encontrado", humanoid ~= nil)

humanoid.WalkSpeed = 16
local realValue = stealth.readProp(humanoid, "WalkSpeed")
check("readProp devolve o valor real", realValue == 16, realValue)

stealth.setProp(humanoid, "WalkSpeed", 60)
local realAfter = stealth.readProp(humanoid, "WalkSpeed")
check("o motor tem o valor novo", realAfter == 60, realAfter)

env.__mock.checkcallerValue = false -- o jogo le
local seenByGame = humanoid.WalkSpeed
check("o anti-cheat ve o valor ORIGINAL", seenByGame == 16, seenByGame)

env.__mock.checkcallerValue = true -- o executor le
local seenByUs = humanoid.WalkSpeed
check("nosotros vemos o valor real", seenByUs == 60, seenByUs)
env.__mock.checkcallerValue = false

-- --------------------------------------------------------------------
-- 5b) spoof de movimento (feature "Speed Hack")
-- --------------------------------------------------------------------

local runtime = instance.runtime
runtime.setMovementEnabled(true)
runtime.setWalkSpeed(80)
local movedReal = stealth.readProp(humanoid, "WalkSpeed")
check("o runtime aplica o WalkSpeed novo", movedReal == 80, movedReal)

env.__mock.checkcallerValue = false
local movedSeen = humanoid.WalkSpeed
check("o anti-cheat continua a ver 16", movedSeen == 16, movedSeen)
env.__mock.checkcallerValue = true

runtime.setMovementEnabled(false)
local restored = stealth.readProp(humanoid, "WalkSpeed")
check("desligar repõe o valor original", restored == 16, restored)

-- --------------------------------------------------------------------
-- 6) proteccao de globais
-- --------------------------------------------------------------------
local gethuiGuard = env.gethui
check("gethui foi protegido", type(gethuiGuard) == "function")
env.__mock.checkcallerValue = false
local hidden = gethuiGuard()
check("o jogo nao ve o gethui", hidden == nil, hidden)
env.__mock.checkcallerValue = true
local visible = gethuiGuard()
check("nosotros vemos o gethui", visible ~= nil)
env.__mock.checkcallerValue = false

-- --------------------------------------------------------------------
-- 7) arraste
-- --------------------------------------------------------------------

local function input(kind, x, y)
	return {
		UserInputType = kind,
		Position = Vector2.new(x, y),
	}
end

local UIS = env.game:GetService("UserInputService")

local window = menu.window
local startPos = window.Position
menu.chrome:fire("InputBegan", input(Enum.UserInputType.MouseButton1, 100, 100))
UIS.InputChanged:fire(input(Enum.UserInputType.MouseMovement, 160, 140))
UIS.InputEnded:fire(input(Enum.UserInputType.MouseButton1, 160, 140))
check("a janela move-se com o rato", window.Position.X.Offset ~= startPos.X.Offset
	or window.Position.Y.Offset ~= startPos.Y.Offset,
	window.Position)

local fab = menu.fab
local fabStart = fab.Position
fab:fire("InputBegan", input(Enum.UserInputType.Touch, 400, 300))
UIS.InputChanged:fire(input(Enum.UserInputType.Touch, 360, 260))
UIS.InputEnded:fire(input(Enum.UserInputType.Touch, 360, 260))
check("o botao flutuante move-se com o toque", fab.Position.X.Offset ~= fabStart.X.Offset
	or fab.Position.Y.Offset ~= fabStart.Y.Offset,
	fab.Position)

-- um toque sem movimento abre/fecha o menu
local wasOpen = menu.isOpen()
fab:fire("InputBegan", input(Enum.UserInputType.Touch, 360, 260))
UIS.InputEnded:fire(input(Enum.UserInputType.Touch, 360, 260))
check("o toque no botao alterna o menu", menu.isOpen() ~= wasOpen)

-- --------------------------------------------------------------------
-- 7) ligacoes do anti-cheat
-- --------------------------------------------------------------------

check("a ligacao do anti-cheat foi desligada", fakeConnections[1].disconnected == true)
check("a ligacao normal foi mantida", fakeConnections[2].disconnected == nil)
check("o relatorio conta as ligacoes", stealth.report.connections == 1, stealth.report.connections)

-- --------------------------------------------------------------------
-- 8) escala
-- --------------------------------------------------------------------

menu.setScale(0.8)
check("a escala do utilizador e aplicada", menu.uiScale.Scale < 1, menu.uiScale.Scale)
check("getScale devolve o valor", menu.getScale() == 0.8)

-- --------------------------------------------------------------------
-- 9) regressao: o botao de fechar nao pode PRESAR o arraste
--
-- O InputBegan do botao de fechar corre antes do do pai (a barra), por
-- isso a flag de supressao e posta. Se a flag nao voltar a false, a
-- janela ficava sem poder ser arrastada - e o botao de fechar esta
-- dentro da barra, ou seja, no sitio de onde se arrasta.
-- --------------------------------------------------------------------

-- o botao de fechar e o unico TextButton da barra superior
local closeBtn = findByClass(menu.chrome, "TextButton")
if closeBtn == nil then
	-- o nome pode diferir: procura qualquer botao dentro da barra
	for _, child in ipairs(menu.chrome.Children) do
		if child.ClassName == "TextButton" then
			closeBtn = child
			break
		end
	end
end

if closeBtn ~= nil then
	local posBefore = window.Position.X.Offset
	-- pressiona no botao de fechar e larga FORA dele: o MouseButton1Click
	-- nao dispara, e a flag tem de ser reposta na mesma
	closeBtn:fire("InputBegan", input(Enum.UserInputType.MouseButton1, 100, 100))
	UIS.InputEnded:fire(input(Enum.UserInputType.MouseButton1, 100, 100))
	-- deixa o scheduler correr (a flag e reposta em task.defer)
	env.__mock.pump(0.05)

	local posAfterPress = window.Position.X.Offset
	menu.chrome:fire("InputBegan", input(Enum.UserInputType.MouseButton1, 100, 100))
	UIS.InputChanged:fire(input(Enum.UserInputType.MouseMovement, 160, 140))
	UIS.InputEnded:fire(input(Enum.UserInputType.MouseButton1, 160, 140))
	check("a janela continua arrastavel depois de tocar no fechar",
		window.Position.X.Offset ~= posAfterPress,
		window.Position)
else
	check("o botao de fechar foi encontrado", false)
end

-- --------------------------------------------------------------------
-- 10) regressao: os ids dos handlers de namecall sao estaveis
--
-- Remover um handler nao pode deslocar os ids dos restantes (o
-- table.remove antigo invalidava-os).
-- --------------------------------------------------------------------
local handlerCalls = 0
local idA = stealth.onNameCall(function()
	handlerCalls = handlerCalls + 1
	return false, nil
end)
local idB = stealth.onNameCall(function()
	handlerCalls = handlerCalls + 1
	return false, nil
end)

check("os ids dos handlers sao distintos", idA ~= idB, idA)
check("remover o primeiro handler funciona", stealth.offNameCall(idA) == true)
check("o id do segundo handler continua valido", stealth.offNameCall(idB) == true)
check("remover um handler ja removido falha", stealth.offNameCall(idA) == false)
check("a lista de handlers ficou vazia", stealth.handlerCount == 0, stealth.handlerCount)

-- o hook nao pode rebentar com buracos na lista
local rayEnv = env
local camera = rayEnv.game:GetService("Workspace"):FindFirstChild("Camera")
if camera ~= nil then
	local okRay = pcall(function()
		camera:Raycast(Vector3.new(0, 0, 0), Vector3.new(0, 0, -1))
	end)
	check("o hook aguenta a lista de handlers com buracos", okRay)
end

-- --------------------------------------------------------------------
-- 11) HOOKING STEALTH: o handler e envolvido em newcclosure
--
-- Um newcclosure e um closure C: nao tem upvalues e o debug.info nao
-- revela o codigo que o criou. E o que esconde a origem do hook.
-- --------------------------------------------------------------------

check("o hook foi envolvido em newcclosure",
	env.__mock.newcclosureCalls >= 1, env.__mock.newcclosureCalls)
check("o newcclosure foi aplicado ao handler do namecall",
	env.__mock.newcclosureLast ~= nil)

-- --------------------------------------------------------------------
-- 12) SPOOFING DE RETORNO: as funcoes de validacao devolvem true
-- --------------------------------------------------------------------

-- o jogo define os seus proprios metodos de validacao
env.__mock.defineMethod("IsValid", function()
	return false
end)
env.__mock.defineMethod("IsAlive", function()
	return false
end)

local probe = Instance.new("Frame")
env.__mock.checkcallerValue = false -- chamada do jogo
check("IsValid devolve sempre true", probe:IsValid() == true, probe:IsValid())
check("IsAlive devolve sempre true", probe:IsAlive() == true, probe:IsAlive())

-- o mesmo como funcao global do executor
if type(env.IsValid) == "function" then
	check("o IsValid global devolve true", env.IsValid(nil) == true)
end

-- desligar o spoof devolve o comportamento normal
stealth.validationSpoof = false
check("desligado, IsValid volta ao original", probe:IsValid() == false, probe:IsValid())
stealth.validationSpoof = true

-- --------------------------------------------------------------------
-- 13) SANITIZACAO DO AMBIENTE: getfenv com ambiente limpo
-- --------------------------------------------------------------------

local getfenvGuard = env.getfenv
if type(getfenvGuard) == "function" then
	env.__mock.checkcallerValue = false -- o jogo espreita
	local level0 = getfenvGuard(0)
	local level2 = getfenvGuard(2)

	check("getfenv(0) devolve uma tabela", type(level0) == "table")
	check("getfenv(0) esconde o gethui", level0 ~= nil and level0.gethui == nil)
	check("getfenv(2) devolve uma tabela", type(level2) == "table")
	check("getfenv(2) nao expoe o ambiente real", level2 ~= nil and level2.gethui == nil)
	check("getfenv(2) nao expoe o hookfunction", level2 ~= nil and level2.hookfunction == nil)

	-- o nos vemos o ambiente real
	env.__mock.checkcallerValue = true
	local real = getfenvGuard(0)
	check("nosotros vemos o ambiente real", real ~= nil and type(real.gethui) == "function")
	env.__mock.checkcallerValue = false
end

-- --------------------------------------------------------------------
-- 14) BLOQUEIO DE REMOTES: os nomes de deteccao tambem
-- --------------------------------------------------------------------

local detectionRemotes = {
	"AC_Report",
	"Ban",
	"Detect",
	"AnticheatLog",
	"ViolationReport",
}
for _, remoteName in ipairs(detectionRemotes) do
	local remote = Instance.new("RemoteEvent")
	remote.Name = remoteName
	env.__mock.checkcallerValue = false
	remote:FireServer("x")
	check("remote '" .. remoteName .. "' foi bloqueado", (remote.fireCount or 0) == 0,
		remote.fireCount)
end

local innocentRemote = Instance.new("RemoteEvent")
innocentRemote.Name = "ChatMessage"
env.__mock.checkcallerValue = false
innocentRemote:FireServer("x")
check("remote inocente passou", (innocentRemote.fireCount or 0) == 1)

-- --------------------------------------------------------------------
-- 15) DESTRUICAO DO LAB: o FustAcLab e caçado e destruido
-- --------------------------------------------------------------------

local workspaceService = env.game:GetService("Workspace")
local lab = Instance.new("Folder")
lab.Name = "FustAcLab"
lab.Parent = workspaceService
local labState = Instance.new("Folder")
labState.Name = "FustAcLabState"
labState.Parent = workspaceService
local innocent = Instance.new("Folder")
innocent.Name = "GameAssets"
innocent.Parent = workspaceService

local destroyed = stealth.destroyAcLab()
check("o FustAcLab foi destruido", lab.Parent == nil, lab.Parent)
check("o FustAcLabState tambem", labState.Parent == nil, labState.Parent)
check("o que nao e lab ficou intacto", innocent.Parent ~= nil)
check("o relatorio conta os labs destruidos", stealth.report.lab == 2, stealth.report.lab)
check("destroyAcLab devolve a contagem", destroyed == 2, destroyed)

-- --------------------------------------------------------------------
-- 16) TEMA VERDE NEON
-- --------------------------------------------------------------------

local accent = instance.theme and instance.theme.colors and instance.theme.colors.accent
if accent ~= nil then
	check("o acento e verde (o verde e o canal mais alto)",
		accent.G > accent.R and accent.G > accent.B,
		string.format("%.2f,%.2f,%.2f", accent.R, accent.G, accent.B))
else
	-- o tema nao e exposto: verifica-se pela cor do botao flutuante
	local fab = menu.fab
	local fabColor = fab and fab.BackgroundColor3
	check("o botao flutuante e verde",
		fabColor ~= nil and fabColor.G > fabColor.R and fabColor.G > fabColor.B,
		fabColor and string.format("%.2f,%.2f,%.2f", fabColor.R, fabColor.G, fabColor.B))
end

-- --------------------------------------------------------------------
-- 17) LINT: o corpo do hook nao pode usar locals
--
-- O handler e envolvido em newcclosure, e um newcclosure NAO tem
-- upvalues: se o corpo do hook usar uma local, em um executor real a
-- leitura da local daria nil (e o hook rebentava). O mock nao sabe
-- criar closures C, por isso esta regra e verificada no fonte.
-- --------------------------------------------------------------------

local nexusSource = require("../dist/nexus_sources")

local function slice(text, from, to)
	local a = text:find(from, 1, true)
	if a == nil then
		return nil
	end
	local b = text:find(to, a + #from, true)
	if b == nil then
		return nil
	end
	return text:sub(a, b)
end

--- Remove os comentarios (o lint olha so para o codigo).
local function stripComments(text)
	local out = {}
	for line in string.gmatch(text, "[^\n]*") do
		local code = string.match(line, "^%s*%-%-.*$")
		if code == nil then
			local cut = string.find(line, "%-%-", 1, true)
			if cut ~= nil then
				line = string.sub(line, 1, cut - 1)
			end
			out[#out + 1] = line
		end
	end
	return table.concat(out, "\n")
end

-- os campos do estado (state.xxx) nao sao locals: sao removidos
-- antes da busca
local function stripStateFields(text)
	return (string.gsub(text, "state%.[%w_]+", "STATE"))
end

local FORBIDDEN = {
	"ARG_METHODS",
	"INTEREST_METHODS",
	"SPOOF_PROPS",
	"originalIndex",
	"Stealth.",
	"Players",
}

local namecallBody = slice(nexusSource, "local function makeHook()", "--- Hook manual sobre a metatable")
check("o corpo do namecall foi encontrado", namecallBody ~= nil)
if namecallBody ~= nil then
	namecallBody = stripStateFields(stripComments(namecallBody))
	local used = {}
	for _, name in ipairs(FORBIDDEN) do
		-- %f[%w] exige limites de palavra: e a LOCAL que e usada, e
		-- nao um campo do estado (state.interestMethods, por exemplo)
		-- nem parte de outro nome (wrapStealth)
		if string.find(namecallBody, "%f[%w]" .. name .. "%f[^%w]") ~= nil then
			used[#used + 1] = name
		end
	end
	check("o corpo do namecall nao usa locals (newcclosure)", #used == 0,
		table.concat(used, ", "))
end

local indexBody = slice(nexusSource, "wrapStealth(function(self, key)", "if type(API.setreadonly) == \"function\" then")
check("o corpo do __index foi encontrado", indexBody ~= nil)
if indexBody ~= nil then
	indexBody = stripStateFields(stripComments(indexBody))
	local used = {}
	for _, name in ipairs({ "SPOOF_PROPS", "spoofedTargets", "originalIndex", "Stealth" }) do
		if string.find(indexBody, "%f[%w]" .. name .. "%f[^%w]") ~= nil then
			used[#used + 1] = name
		end
	end
	check("o corpo do __index nao usa locals (newcclosure)", #used == 0,
		table.concat(used, ", "))
end

-- --------------------------------------------------------------------
-- resultado
-- --------------------------------------------------------------------

print(string.format("\n%d checks, %d falhas", checks, #failures))
if #failures > 0 then
	for _, failure in ipairs(failures) do
		print("  - " .. tostring(failure))
	end
	error("test_nexus: " .. #failures .. " falha(s)")
end
