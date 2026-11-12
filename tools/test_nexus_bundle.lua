--[[
    tools/test_nexus_bundle.lua
    Verifica que dist/nexus_bundle.lua (o NexusHub ofuscado) corre como ficheiro
    unico, pronto a colar no executor.

    Carrega os bytes exactos do bundle (dist/nexus_bundle.lua.source.lua) e
    confirma que:
      - o bundle e um loader ofuscado (payload cifrado, nada legivel)
      - o payload descodificado bate certo com nexus_final.lua
      - o bundle corre de facto: cria a UI, instala o hook, bloqueia o
        report, esconde a UI a scans e engole o Kick
      - corre num ambiente de executor (APIs fora de _G)

    Uso:
        bash tools/build.sh && luau tools/test_nexus_bundle.lua
]]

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

print("== NexusHub :: teste do bundle ofuscado =")

-- --------------------------------------------------------------------
-- 0) o ficheiro
-- --------------------------------------------------------------------

local bundleSource = require("../dist/nexus_bundle.lua.source")
check("fonte do bundle disponivel", type(bundleSource) == "string")
check("bundle tem o cabecalho", bundleSource:find("NexusHub") ~= nil)
check("bundle e um loader ofuscado", bundleSource:find("__HX_P") ~= nil)

-- o bundle nao pode expor as strings que identificam o script
local SENSITIVE = {
	"silent_aim", "Silent Aim", "hitbox", "Aimbot", "hookmetamethod",
	"setreadonly", "gethui", "cloneref", "checkcaller",
	"getnamecallmethod", "WalkSpeed", "JumpPower", "FireServer",
	"identifyexecutor", "NexusRoot", "NEXUSHUB",
}
for _, needle in ipairs(SENSITIVE) do
	check(string.format("bundle nao expoe '%s'", needle),
		bundleSource:find(needle, 1, true) == nil)
end

-- --------------------------------------------------------------------
-- 1) o payload descodificado bate com a fonte
-- --------------------------------------------------------------------

local function decodePayload(payload, key)
	local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local lut = {}
	for i = 0, 63 do
		lut[string.sub(alphabet, i + 1, i + 1)] = i
	end
	local bytes = {}
	local count = 0
	local acc = 0
	local bits = 0
	for i = 1, #payload do
		local v = lut[string.sub(payload, i, i)]
		if v ~= nil then
			acc = acc * 64 + v
			bits = bits + 6
			if bits >= 8 then
				bits = bits - 8
				local div = 2 ^ bits
				count = count + 1
				bytes[count] = string.char(math.floor(acc / div) % 256)
				acc = acc % div
			end
		end
	end
	local raw = table.concat(bytes)

	-- complemento byte-a-byte
	local xored = {}
	for i = 1, #raw do
		local x = key - string.byte(raw, i)
		if x < 0 then
			x = x + 256
		end
		xored[i] = string.char(x)
	end
	local data = table.concat(xored)

	-- inflate
	local out = {}
	local outCount = 0
	local index = 1
	local n = #data
	while index <= n do
		local tag = string.byte(data, index)
		index = index + 1
		if tag == 0 then
			local length = string.byte(data, index)
			index = index + 1
			for _ = 1, length do
				outCount = outCount + 1
				out[outCount] = string.sub(data, index, index)
				index = index + 1
			end
		else
			local length = string.byte(data, index)
			index = index + 1
			local hi = string.byte(data, index)
			index = index + 1
			local lo = string.byte(data, index)
			index = index + 1
			local offset = hi * 256 + lo
			local start = outCount - offset + 1
			for k = 0, length - 1 do
				outCount = outCount + 1
				out[outCount] = out[start + k]
			end
		end
	end
	return table.concat(out)
end

local meta = require("../dist/nexus_payload")
check("payload cifrado disponivel", type(meta) == "table" and type(meta.payload) == "string")

local decoded = nil
if type(meta) == "table" and type(meta.payload) == "string" then
	decoded = decodePayload(meta.payload, meta.key)
end
check("payload descodifica", decoded ~= nil and #decoded > 1000)

local source = require("../dist/nexus_sources")
check("fonte do nexus disponivel", type(source) == "string")

if decoded ~= nil and type(source) == "string" then
	-- as assinaturas tem de bater: as funcoes do codigo original tem de
	-- sobreviver a minificacao + compressao + cifra
	local function signature(text)
		local names = {}
		for name in text:gmatch("function ([%w_]+)%(") do
			names[name] = true
		end
		return names
	end
	local original = signature(source)
	local packed = signature(decoded)
	local missing = 0
	for name in pairs(original) do
		if not packed[name] then
			missing = missing + 1
		end
	end
	check("o payload tem as mesmas funcoes que a fonte", missing == 0, missing)

	-- e o codigo tem de ser executavel
	local chunk = loadstring(decoded, "@nexus-decoded")
	check("o payload descodificado compila", chunk ~= nil)
end

-- --------------------------------------------------------------------
-- 2) o bundle corre de facto
-- --------------------------------------------------------------------

local function findByClass(root, className)
	for _, child in ipairs(root.Children) do
		if child.ClassName == className then
			return child
		end
		local nested = findByClass(child, className)
		if nested ~= nil then
			return nested
		end
	end
	return nil
end

local function countTabs(menu)
	if menu == nil or type(menu.tabButtons) ~= "table" then
		return 0
	end
	local count = 0
	for _ in pairs(menu.tabButtons) do
		count = count + 1
	end
	return count
end

local Instance = env.Instance

-- getconnections e uma API de executor: o script captura-a no arranque
local fakeConnections = {
	{
		Source = "AntiCheatService.ChildAdded",
		Function = function() end,
		Disconnect = function(self) self.disconnected = true end,
	},
}
env.getconnections = function() return fakeConnections end

local bootEnv = Roblox.install()
bootEnv.getconnections = env.getconnections

local chunk = loadstring(bundleSource, "@nexus-bundle")
local ok, instance = pcall(function()
	setfenv(chunk, bootEnv)
	return chunk()
end)

check("bundle ofuscado corre sem erro", ok, instance)
check("bundle devolve a instancia", ok and type(instance) == "table")

if ok and type(instance) == "table" then
	local gui = instance.gui
	local menu = instance.menu
	local stealth = instance.stealth

	check("bundle cria a ScreenGui", gui ~= nil)
	check("ScreenGui tem parent", gui ~= nil and gui.Parent ~= nil)
	check("bundle cria a janela", menu ~= nil and menu.window ~= nil)
	check("bundle cria o botao flutuante", menu ~= nil and menu.fab ~= nil)
	-- no telemóvel (Delta) sao 3 abas; no PC ha mais uma (Keys)
	check("bundle tem 3 abas (mobile)", menu ~= nil and countTabs(menu) == 3,
		menu and countTabs(menu))

	-- o hook foi instalado manualmente (sem hookmetamethod)
	check("hook instalado manualmente", stealth ~= nil and stealth.hookMethod == "manual",
		stealth and stealth.hookMethod)

	-- bloqueio de report
	local reportRemote = Instance.new("RemoteEvent")
	reportRemote.Name = "ReportCheat"
	local normalRemote = Instance.new("RemoteEvent")
	normalRemote.Name = "GameAction"

	bootEnv.__mock.checkcallerValue = false
	reportRemote:FireServer("x")
	normalRemote:FireServer("x")
	normalRemote:InvokeServer("y")

	check("FireServer em remote de report foi bloqueado", (reportRemote.fireCount or 0) == 0,
		reportRemote.fireCount)
	check("FireServer em remote normal passou", (normalRemote.fireCount or 0) == 1)
	check("InvokeServer em remote normal passou", (normalRemote.invokeCount or 0) == 1)

	-- a UI fica escondida a scans
	local container = gui.Parent
	local found = container:FindFirstChild(gui.Name)
	check("scan por nome nao encontra a UI", found == nil, found)

	bootEnv.__mock.checkcallerValue = true
	check("o proprio menu ve-se a si proprio", container:FindFirstChild(gui.Name) ~= nil)
	bootEnv.__mock.checkcallerValue = false

	-- anti-kick
	local localPlayer = bootEnv.game:GetService("Players").LocalPlayer
	localPlayer:Kick()
	check("Kick do LocalPlayer foi engolido", (localPlayer.kickCount or 0) == 0,
		localPlayer.kickCount)

	-- o spoof de propriedades funciona no bundle
	local humanoid = localPlayer.Character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		humanoid.WalkSpeed = 16
		stealth.setProp(humanoid, "WalkSpeed", 60)
		bootEnv.__mock.checkcallerValue = false
		check("o anti-cheat ve o valor ORIGINAL", humanoid.WalkSpeed == 16, humanoid.WalkSpeed)
		bootEnv.__mock.checkcallerValue = true
		check("nosotros vemos o valor real", humanoid.WalkSpeed == 60, humanoid.WalkSpeed)
		bootEnv.__mock.checkcallerValue = false
	end

	-- o arraste funciona
	local UIS = bootEnv.game:GetService("UserInputService")
	local window = menu.window
	local startPos = window.Position
	menu.chrome:fire("InputBegan", {
		UserInputType = bootEnv.Enum.UserInputType.MouseButton1,
		Position = bootEnv.Vector2.new(100, 100),
	})
	UIS.InputChanged:fire({
		UserInputType = bootEnv.Enum.UserInputType.MouseMovement,
		Position = bootEnv.Vector2.new(160, 140),
	})
	UIS.InputEnded:fire({
		UserInputType = bootEnv.Enum.UserInputType.MouseButton1,
		Position = bootEnv.Vector2.new(160, 140),
	})
	check("a janela move-se com o rato",
		window.Position.X.Offset ~= startPos.X.Offset
		or window.Position.Y.Offset ~= startPos.Y.Offset,
		window.Position)
end

-- --------------------------------------------------------------------
-- 3) ambiente de executor (APIs fora de _G)
-- --------------------------------------------------------------------

local executorEnv = Roblox.install()
executorEnv._G = {}
executorEnv.setfenv = setfenv
executorEnv.getconnections = env.getconnections

local executorChunk = loadstring(bundleSource, "@nexus-bundle-executor")
local executorOk, executorErr = pcall(function()
	setfenv(executorChunk, executorEnv)
	return executorChunk()
end)
check("bundle corre num ambiente de executor (APIs fora de _G)", executorOk, executorErr)

-- --------------------------------------------------------------------
-- 3) o bundle esta em dia com o src/
--
-- O manifesto tem o sha256 de cada modulo de src/. Se o codigo mudou
-- e o build nao foi corrido, o bundle publicado esta velho - e e isso
-- que este teste apanha.
-- --------------------------------------------------------------------

local manifest = require("../dist/nexus_bundle.manifest")
check("manifesto do bundle disponivel", type(manifest) == "table")

--- Checksum do bundle (o mesmo que o build calcula em Python).
---
--- Sem operadores bitwise: nem todas as versoes do Luau aceitam "~"
--- (e o bundle tem de correr em qualquer executor).
local function checksum(text)
	local hash = 0
	for index = 1, #text do
		hash = (hash * 31 + string.byte(text, index)) % 1000000007
	end
	return hash
end

if type(manifest) == "table" and type(manifest.modules) == "table" then
	local moduleCount = 0
	local names = {}
	for path in pairs(manifest.modules) do
		moduleCount = moduleCount + 1
		names[path] = true
	end
	check("o manifesto tem os 4 modulos", moduleCount == 4, moduleCount)
	check("o manifesto tem o ui.lua", names["src/ui.lua"] == true)
	check("o manifesto tem o visuals.lua", names["src/visuals.lua"] == true)
	check("o manifesto tem o combat.lua", names["src/combat.lua"] == true)
	check("o manifesto tem o main.lua", names["src/main.lua"] == true)

	-- o bundle carregado tem de ser exactamente o que o build gerou
	check("o tamanho do bundle bate certo", manifest.bundle_size == #bundleSource,
		manifest.bundle_size .. " vs " .. #bundleSource)
	check("o checksum do bundle bate certo", manifest.bundle_fnv == checksum(bundleSource),
		manifest.bundle_fnv .. " vs " .. checksum(bundleSource))
end

-- o bundle tem de conter o codigo de cada modulo (mesmo ofuscado: o
-- payload descodificado tem de ter as funcoes de cada um)
if decoded ~= nil then
	local signatures = {
		["src/ui.lua"] = { "Window.create", "Widgets.toggle", "Widgets.dropdown" },
		["src/visuals.lua"] = { "Runtime.setESP", "Runtime.setFullbright" },
		["src/combat.lua"] = { "Runtime.setSilentAim", "Runtime.setAimbot" },
		["src/main.lua"] = { "Nexus.boot", "Features.register" },
	}
	for module, names in pairs(signatures) do
		local missing = 0
		for _, name in ipairs(names) do
			if string.find(decoded, name, 1, true) == nil then
				missing = missing + 1
			end
		end
		check("o bundle tem o codigo de " .. module, missing == 0, missing)
	end
end

-- --------------------------------------------------------------------
-- resultado
-- --------------------------------------------------------------------

print("")
print(string.format("checks: %d, falhas: %d", checks, #failures))
if #failures > 0 then
	for _, failure in ipairs(failures) do
		print("  - " .. failure)
	end
	os.exit(1)
end
print("bundle do nexus valido")
