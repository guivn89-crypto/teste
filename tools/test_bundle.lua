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

-- executa o bundle no ambiente do mock
local chunk = loadstring(bundleSource, "@bundle")
check("bundle compila", chunk ~= nil)

local ok, instance = pcall(function()
	setfenv(chunk, env)
	return chunk()
end)
check("bundle corre sem erro", ok, instance)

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
