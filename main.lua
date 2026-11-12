--[[
    main.lua
    Entry point do Menu-hyzerlx.

    Como os executores nao resolvem require("legacy/ui/theme") (o require nativo
    so encontra ModuleScripts do jogo), este ficheiro traz o proprio
    resolver de modulos. Cada modulo e compilado como fabrica:

        return function(require) ... return Modulo end

    e o `require` que recebe e o resolver local, o que evita tocar em
    _G.require e funciona em qualquer executor.

    Ordem de leitura das fontes:
      1. EMBEDDED_SOURCES (bundle dist/menu-hyzerlx.lua)
      2. readfile() no filesystem do executor (Delta, Code, AWP)
      3. game:HttpGet no raw.githubusercontent (repo publico)
      4. require nativo (Studio com ModuleScripts)

    Modos de execucao:
      - Studio / repo clonado: corre este main.lua como Script
      - Executor com os ficheiros presentes: cola este main.lua
      - Executor sem ficheiros: cola dist/menu-hyzerlx.lua (bundle)
]]

-- @@EMBEDDED_SOURCES@@
local EMBEDDED_SOURCES = nil

local MODULE_FILES = {
	["legacy/util/anim"] = "legacy/util/anim.lua",
	["legacy/util/state"] = "legacy/util/state.lua",
	["legacy/ui/theme"] = "legacy/ui/theme.lua",
	["legacy/ui/compat"] = "legacy/ui/compat.lua",
	["legacy/ui/icons"] = "legacy/ui/icons.lua",
	["legacy/ui/widgets"] = "legacy/ui/widgets.lua",
	["legacy/ui/notify"] = "legacy/ui/notify.lua",
	["legacy/ui/window"] = "legacy/ui/window.lua",
	["legacy/ui/intro"] = "legacy/ui/intro.lua",
	["legacy/ui/tabs"] = "legacy/ui/tabs.lua",
	["legacy/features/registry"] = "legacy/features/registry.lua",
	["legacy/features/visuals"] = "legacy/features/visuals.lua",
	["legacy/features/combat"] = "legacy/features/combat.lua",
	["legacy/features/protect"] = "legacy/features/protect.lua",
	["legacy/features/settings"] = "legacy/features/settings.lua",
	["legacy/features/misc"] = "legacy/features/misc.lua",
	["legacy/init"] = "legacy/init.lua",
}

local RAW_BASE = "https://raw.githubusercontent.com/guivn56/teste/main/"

local cache = {}

--- Ambiente onde este ficheiro corre.
---
--- Os executors injectam as suas APIs (loadstring, readfile, gethui, ...)
--- no ambiente do script, nao na tabela partilhada _G. Por isso procuramos
--- primeiro no ambiente (que e onde vivem) e so depois em _G, que e o
--- fallback para o Luau CLI e para o Studio.
---
--- getfenv(1) aqui dentro = o ambiente de quem chamou esta linha, ou seja o
--- ambiente do script. getfenv(0) seria o ambiente desta propria funcao.
local function scriptEnv()
	local getfenvFn = rawget(_G, "getfenv") or getfenv
	if type(getfenvFn) == "function" then
		local ok, env = pcall(getfenvFn, 1)
		if ok and type(env) == "table" then
			return env
		end
	end
	return _G
end

local ENV = scriptEnv()

--- Le um global do ambiente do script, com fallback para _G.
local function global(name)
	local value = ENV and ENV[name]
	if value ~= nil then
		return value
	end
	return rawget(_G, name)
end

local nativeRequire = global("require")

local function hasFunction(name)
	return type(global(name)) == "function"
end

local function fileFor(path)
	return MODULE_FILES[path] or (path .. ".lua")
end

-- 1) fontes embebidas (bundle)
local function fromEmbedded(path)
	if not EMBEDDED_SOURCES then
		return nil
	end
	return EMBEDDED_SOURCES[fileFor(path)]
end

-- 2) filesystem do executor
local function fromFile(path)
	if not hasFunction("readfile") then
		return nil
	end
	local ok, content = pcall(global("readfile"), fileFor(path))
	if ok and type(content) == "string" and #content > 0 then
		return content
	end
	return nil
end

-- 3) http (repo publico)
local function fromHttp(path)
	local ok, response = pcall(function()
		return game:GetService("HttpService"):RequestAsync({
			Url = RAW_BASE .. fileFor(path),
			Method = "GET",
		})
	end)
	if ok and response and response.Success and response.Body and #response.Body > 0 then
		return response.Body
	end
	return nil
end

local function findSource(path)
	return fromEmbedded(path) or fromFile(path) or fromHttp(path)
end

--- Ambiente onde os modulos compilados vao correr.
---
--- Em Roblox puro nao existe getfenv/setfenv e os chunks herdam o ambiente
--- global (onde vivem Color3, Instance, game) - o que ja e o que queremos.
--- Onde existem (Luau CLI, alguns executores), forçamos os chunks para o
--- ambiente do script, para poder injectar mocks nos testes e garantir que
--- as APIs do executor ficam visiveis dentro dos modulos.
local function detectHostEnv()
	local getfenvFn = global("getfenv")
	local setfenvFn = global("setfenv")
	if type(getfenvFn) ~= "function" or type(setfenvFn) ~= "function" then
		return nil
	end
	-- getfenv(1) = ambiente de quem chama; getfenv(0) = ambiente global
	for _, level in ipairs({ 1, 0 }) do
		local ok, env = pcall(function()
			return getfenvFn(level)
		end)
		if ok and type(env) == "table" then
			return env
		end
	end
	return nil
end

local hostEnv = detectHostEnv()

local function compileModule(source, chunkName)
	-- o loader vive no ambiente do script (ver global() acima)
	local loader = global("loadstring") or global("load")
	if not loader then
		return nil
	end
	local chunk
	local ok = pcall(function()
		chunk = loader("return function(require)\n" .. source .. "\nend", "@" .. chunkName)
	end)
	if not ok or not chunk then
		return nil
	end
	if hostEnv and type(global("setfenv")) == "function" then
		pcall(function()
			global("setfenv")(chunk, hostEnv)
		end)
	end
	return chunk
end

--- Resolver de modulos. `path` e logico: "legacy/ui/theme".
local function resolve(path)
	if cache[path] ~= nil then
		return cache[path]
	end

	local source = findSource(path)
	if source then
		local chunk = compileModule(source, fileFor(path))
		if chunk then
			local factory = chunk()
			if type(factory) == "function" then
				local ok, module = pcall(factory, resolve)
				if ok then
					if module ~= nil then
						cache[path] = module
						return module
					end
				else
					error(string.format("[Menu-hyzerlx] erro ao carregar '%s': %s", path, tostring(module)))
				end
			end
		end
	end

	-- fallback: require nativo (Studio com ModuleScripts convertidos)
	local ok, module = pcall(nativeRequire, path)
	if ok and module ~= nil then
		cache[path] = module
		return module
	end

	error(string.format("[Menu-hyzerlx] modulo '%s' nao encontrado", path))
end

local Init = resolve("legacy/init")
local instance = Init.boot()

return instance
