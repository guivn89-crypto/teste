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
check("bundle embebe os modulos", bundleSource:find("__MENU_HYZERLX_SOURCES") ~= nil)

-- os 17 modulos tem de estar dentro da tabela __MENU_HYZERLX_SOURCES
local expectedModules = {
	"src/util/anim.lua",
	"src/util/state.lua",
	"src/ui/theme.lua",
	"src/ui/compat.lua",
	"src/ui/icons.lua",
	"src/ui/widgets.lua",
	"src/ui/notify.lua",
	"src/ui/window.lua",
	"src/ui/intro.lua",
	"src/ui/tabs.lua",
	"src/features/registry.lua",
	"src/features/visuals.lua",
	"src/features/combat.lua",
	"src/features/protect.lua",
	"src/features/settings.lua",
	"src/features/misc.lua",
	"src/init.lua",
}
local embeddedCount = 0
for _, module in ipairs(expectedModules) do
	local key = '__MENU_HYZERLX_SOURCES["' .. module .. '"]'
	if bundleSource:find(key, 1, true) then
		embeddedCount = embeddedCount + 1
	else
		print(string.format("  FAIL  modulo embebido em falta: %s", module))
		table.insert(failures, "modulo embebido em falta: " .. module)
	end
end
check("todos os 17 modulos embebidos", embeddedCount == #expectedModules, embeddedCount)

-- tema: o motor pode nao ter nenhuma das enums de peso de fonte.
-- O Delta (mobile) tem um engine mais antigo: sem Enum.FontWeight, sem
-- FontFace e sem Font. O tema tem de cair no Enum.Font sem rebentar.
local themeSource = require("../dist/sources")["src/ui/theme.lua"]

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
local executorEnv = Roblox.install()
executorEnv._G = {}
executorEnv.loadstring = loadstring
executorEnv.getfenv = getfenv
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
