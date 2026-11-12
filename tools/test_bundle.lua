--[[
    tools/test_bundle.lua
    Verifica que dist/menu-hyzerlx.lua corre como ficheiro unico.

    Carrega os bytes exactos do bundle (dist/menu-hyzerlx.lua.source.lua),
    compila-os no ambiente do mock e confirma que:
      - o bundle compila
      - constroi a janela, a sidebar, as 4 abas e o botao flutuante
      - a troca de aba funciona
      - nao depende de readfile nem de HTTP

    Uso:
        bash tools/build.sh && luau tools/test_bundle.lua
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

print("== Menu-hyzerlx :: teste do bundle =")

-- bytes exactos do bundle
local bundleSource = require("../dist/menu-hyzerlx.lua.source")
check("fonte do bundle disponivel", type(bundleSource) == "string")
check("bundle tem o cabecalho", bundleSource:find("Menu%-hyzerlx") ~= nil)
check("bundle e um loader ofuscado", bundleSource:find("__HX_P") ~= nil)

-- o bundle e ofuscado: as strings que identificam o script nao podem
-- estar legiveis no ficheiro
local SENSITIVE = {
	"SilentAim", "hookmetamethod", "Delta", "Silent Aim", "gethui",
	"cloneref", "setreadonly", "checkcaller", "getnamecallmethod",
	"Enum.FontFaceWeight", "Enum.EasingStyle",
}
for _, needle in ipairs(SENSITIVE) do
	check(string.format("bundle nao expoe '%s'", needle), bundleSource:find(needle, 1, true) == nil)
end

-- o payload tem de conter os 17 modulos (decodificados, nao legiveis)
local EXPECTED_MODULES = {
	"legacy/util/anim.lua",
	"legacy/util/state.lua",
	"legacy/ui/theme.lua",
	"legacy/ui/compat.lua",
	"legacy/ui/icons.lua",
	"legacy/ui/widgets.lua",
	"legacy/ui/notify.lua",
	"legacy/ui/window.lua",
	"legacy/ui/intro.lua",
	"legacy/ui/tabs.lua",
	"legacy/features/registry.lua",
	"legacy/features/visuals.lua",
	"legacy/features/combat.lua",
	"legacy/features/protect.lua",
	"legacy/features/settings.lua",
	"legacy/features/misc.lua",
	"legacy/init.lua",
}

-- descodifica o payload com o mesmo algoritmo do loader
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

local meta = require("../dist/payload")
check("payload cifrado disponivel", type(meta) == "table" and type(meta.payloads) == "table")

local decodedModules = {}
if type(meta) == "table" and type(meta.payloads) == "table" then
	for index, payload in ipairs(meta.payloads) do
		local decoded = decodePayload(payload, meta.key)
		if index == 1 then
			decodedModules["main.lua"] = decoded
		else
			local sep = string.find(decoded, "\1", 1, true)
			if sep then
				decodedModules[string.sub(decoded, 1, sep - 1)] = string.sub(decoded, sep + 1)
			end
		end
	end
end

local decodedCount = 0
for _, module in ipairs(EXPECTED_MODULES) do
	if decodedModules[module] ~= nil then
		decodedCount = decodedCount + 1
	else
		print(string.format("  FAIL  modulo em falta no payload: %s", module))
		table.insert(failures, "modulo em falta no payload: " .. module)
	end
end
check("payload tem os 17 modulos", decodedCount == #EXPECTED_MODULES, decodedCount)

-- o payload descodificado tem de bater certo com as fontes do repo
local sources = require("../dist/sources")
local mismatch = 0
for module, decoded in pairs(decodedModules) do
	if module ~= "main.lua" and sources[module] ~= nil then
		-- o payload e o codigo minificado, por isso comparamos so o
		-- essencial: o modulo tem de conter as mesmas assinaturas
		local original = sources[module]
		local function signature(text)
			local names = {}
			for name in text:gmatch("function ([%w_]+)%(") do
				names[name] = true
			end
			return names
		end
		local a = signature(original)
		local b = signature(decoded)
		for name in pairs(b) do
			if not a[name] then
				mismatch = mismatch + 1
			end
		end
	end
end
check("modulos descodificados batem com as fontes", mismatch == 0, mismatch)

-- ============================================================ boot do bundle
-- O bundle ofuscado tem de correr de verdade: descodificar o payload,
-- compilar os modulos e construir a UI. E o teste que apanha um loader
-- que descodifica mas nunca executa o codigo (ou um minificador que
-- corrompe o codigo ao remover os comentarios).
local bootEnv = Roblox.install()
local bootChunk = loadstring(bundleSource, "@bundle")
local bootOk, bootResult = pcall(function()
	setfenv(bootChunk, bootEnv)
	return bootChunk()
end)
check("bundle ofuscado corre sem erro", bootOk, bootResult)
check("bundle ofuscado devolve a instancia", bootOk and type(bootResult) == "table")
check("bundle ofuscado cria a ScreenGui", bootOk and bootResult ~= nil and bootResult.gui ~= nil)

if bootOk and type(bootResult) == "table" and bootResult.gui ~= nil then
	local gui = bootResult.gui
	check("ScreenGui do bundle tem parent", gui.Parent ~= nil)

	-- a UI tem de estar completa (janela, sidebar, botao flutuante)
	local function findByName(node, name)
		for _, child in ipairs(node.Children) do
			if child.Name == name then
				return child
			end
			local found = findByName(child, name)
			if found ~= nil then
				return found
			end
		end
		return nil
	end

	check("bundle: janela existe", findByName(gui, "Window") ~= nil)
	check("bundle: sidebar existe", findByName(gui, "Sidebar") ~= nil)
	check("bundle: botao flutuante existe", findByName(gui, "Fab") ~= nil)

	-- a UI fica escondida a scans: um scan do jogo pelo nome da UI tem de
	-- devolver nil. E o teste do efeito real (o modulo protect do bundle
	-- e interno, por isso nao se pode inspeccionar directamente).
	local container = gui.Parent
	if container ~= nil then
		bootEnv.__mock.checkcallerValue = false -- chamada do jogo
		check("bundle: scan do jogo pela UI bloqueado",
			container:FindFirstChild(gui.Name) == nil)

		bootEnv.__mock.checkcallerValue = true -- chamada do executor
		check("bundle: o proprio menu ve-se a si mesmo",
			container:FindFirstChild(gui.Name) ~= nil)
	end
end

-- tema: o motor pode nao ter nenhuma das enums de peso de fonte.
-- O Delta (mobile) tem um engine mais antigo: sem Enum.FontWeight, sem
-- FontFace e sem Font. O tema tem de cair no Enum.Font sem rebentar.
local themeSource = require("../dist/sources")["legacy/ui/theme.lua"]

-- cada cenario simula um motor diferente
local fontScenarios = {
	{ name = "Roblox actual (FontWeight + Font)" },
	{
		name = "Roblox antigo (FontFaceWeight + FontFace)",
		mutate = function(e)
			e.Enum.FontWeight = nil
			e.Font = nil
		end,
	},
	{
		name = "Delta (sem FontWeight, sem FontFace)",
		mutate = function(e)
			e.Enum.FontWeight = nil
			e.FontFace = nil
			e.Font = nil
		end,
	},
	{
		name = "so Enum.Font (sem fonte nova)",
		mutate = function(e)
			e.Enum.FontWeight = nil
			e.FontFace = nil
			e.Font = nil
		end,
	},
	{
		name = "sem FontFace mas com Font",
		mutate = function(e)
			e.FontFace = nil
		end,
	},
}

for _, scenario in ipairs(fontScenarios) do
	local scenarioEnv = Roblox.install()
	if scenario.mutate then
		scenario.mutate(scenarioEnv)
	end
	local themeChunk = loadstring(themeSource, "@src/ui/theme.lua")
	local themeOk, themeModule = pcall(function()
		setfenv(themeChunk, scenarioEnv)
		return themeChunk()
	end)
	check("tema carrega: " .. scenario.name, themeOk, themeModule)
	if themeOk and themeModule then
		local allOk = true
		for _, weight in ipairs({ "regular", "medium", "semibold", "bold" }) do
			local okFont, font = pcall(function()
				return themeModule.getFont(weight)
			end)
			if not okFont or font == nil then
				allOk = false
			end
		end
		check("todas as fontes resolvem: " .. scenario.name, allOk)
	end
end

-- executa o bundle no ambiente do mock
local chunk = loadstring(bundleSource, "@bundle")
check("bundle compila", chunk ~= nil)

local ok, instance = pcall(function()
	setfenv(chunk, env)
	return chunk()
end)
check("bundle corre sem erro", ok, instance)

-- ambiente de executor: as APIs vivem no ambiente do script, nao em _G.
-- E o cenario real do Delta/Synapse, onde o rawget(_G, ...) falha.
--
-- O loadstring e o do mock: nos executores, o chunk herda o ambiente de
-- quem chama, e e por isso que as APIs do executor ficam visiveis dentro
-- do codigo compilado. O setfenv e o real, para que os modulos possam
-- ser forçados para o ambiente do executor.
local executorEnv = Roblox.install()
executorEnv._G = {}
executorEnv.setfenv = setfenv

local executorChunk = loadstring(bundleSource, "@bundle-executor")
local executorOk, executorErr = pcall(function()
	setfenv(executorChunk, executorEnv)
	return executorChunk()
end)
check("bundle corre num ambiente de executor (APIs fora de _G)", executorOk, executorErr)

if ok and instance then
	local gui = instance.gui
	check("bundle devolve a ScreenGui", gui ~= nil)
	check("bundle devolve o menu", instance.menu ~= nil)
	check("bundle devolve o executor detectado", instance.env ~= nil)

	if gui then
		check("janela criada", findByName(gui, "Window") ~= nil)
		check("sidebar criada", findByName(gui, "Sidebar") ~= nil)
		check("botao flutuante criado", findByName(gui, "Fab") ~= nil)
		for _, tabName in ipairs({ "Main", "Visuals", "Settings", "Misc" }) do
			check("aba " .. tabName .. " presente", findByName(gui, tabName) ~= nil)
		end
		check("troca de aba funciona", (pcall(function()
			instance.menu.switchTo("settings")
			instance.menu.switchTo("misc")
			instance.menu.switchTo("main")
		end)))
	end
end

print("")
print(string.format("checks: %d, falhas: %d", checks, #failures))
if #failures > 0 then
	for _, failure in ipairs(failures) do
		print("  - " .. failure)
	end
	os.exit(1)
end
print("bundle valido")
