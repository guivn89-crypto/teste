--[[
    legacy/ui/compat.lua
    Camada de compatibilidade entre executores (PC e Mobile).

    Cobre:
      - Synapse X / Fluxus / Script-Ware  -> gethui(), readfile, loadstring
      - Delta / Arceus / Hydrogen (Mobile) -> game:GetService("CoreGui"), readfile
      - Codex / Solara /未知 executors      -> deteccao por probe
      - Roblox Studio                       -> sem gethui, usa PlayerGui

    Regra: nunca chamar executor API sem pcall. Qualquer probe que falhe
    devolve nil e o proximo caminho e testado.
]]

local Compat = {}

local function safeCall(fn, ...)
	local ok, result = pcall(fn, ...)
	if ok then
		return result
	end
	return nil
end

Compat.safeCall = safeCall

-- Ambiente onde este modulo corre.
--
-- Num executor, e aqui que as APIs do executor sao injectadas (gethui,
-- hookfunction, cloneref, setreadonly, ...). A tabela partilhada _G nao
-- serve: no Roblox esta praticamente vazia, e por isso que
-- rawget(_G, "hookfunction") devolve nil.
--
-- Este modulo e o primeiro a ser carregado, por isso e o melhor sitio
-- para capturar o ambiente e o expor aos restantes.
local EXECUTION_ENV = nil

-- Nos testes headless o mock marca-se com __menu_mock, lido como global
-- simples: dentro do modulo resolve para o env do mock, que e o ambiente
-- em que o codigo corre de facto (o Luau CLI nao tem getfenv, e o
-- getfenv(1) devolveria o env do script de teste).
local function discoverMockEnv()
	local ok, mock = pcall(function()
		return __menu_mock
	end)
	if ok and type(mock) == "table" and type(mock.env) == "table" then
		return mock.env
	end
	return nil
end

-- Ambientes onde procurar as APIs do executor, por ordem:
--   1. getgenv()      -> Synapse/Fluxus/Codex (o ambiente global do executor)
--   2. getfenv(0)    -> o ambiente do script onde o codigo corre
--   3. getfenv(1)    -> o ambiente de quem nos chamou
--   4. _G            -> fallback
local function candidateEnvs()
	local list = {}
	local getgenvFn = rawget(_G, "getgenv") or getgenv
	if type(getgenvFn) == "function" then
		local ok, value = pcall(getgenvFn)
		if ok and type(value) == "table" then
			list[#list + 1] = value
		end
	end
	local getfenvFn = rawget(_G, "getfenv") or getfenv
	if type(getfenvFn) == "function" then
		for _, level in ipairs({ 0, 1 }) do
			local ok, value = pcall(getfenvFn, level)
			if ok and type(value) == "table" then
				list[#list + 1] = value
			end
		end
	end
	list[#list + 1] = _G
	return list
end

do
	EXECUTION_ENV = discoverMockEnv()
	if EXECUTION_ENV == nil then
		local getfenvFn = rawget(_G, "getfenv") or getfenv
		if type(getfenvFn) == "function" then
			local ok, env = pcall(getfenvFn, 0)
			if ok and type(env) == "table" then
				EXECUTION_ENV = env
			end
		end
	end
end

--- Ambiente de execucao (ou nil se nao houver).
function Compat.executionEnv()
	return EXECUTION_ENV
end

--- Detecta nome/versao do executor em execucao.
--- @return table {name, version, source}
function Compat.detect()
	local identify = Compat.execGlobal("identifyexecutor")
	local name = safeCall(function()
		if type(identify) ~= "function" then
			return nil
		end
		return identify()
	end)
	if type(name) == "string" and #name > 0 then
		return { name = name, version = "executor", source = "identifyexecutor" }
	end

	-- probes por executores conhecidos
	for _, probe in ipairs({ "syn", "fluxus", "delta", "wrapy", "krnl", "codex", "solara", "hydrogen", "arceus" }) do
		if Compat.execGlobal(probe) ~= nil then
			return { name = probe, version = "unknown", source = probe }
		end
	end

	-- Roblox Studio: script existe e nao tem parent
	local scriptRef = Compat.execGlobal("script")
	if scriptRef ~= nil and safeCall(function()
		return scriptRef.Parent == nil
	end) then
		return { name = "Studio", version = "studio", source = "studio" }
	end

	return { name = "Unknown", version = "unknown", source = "none" }
end

--- Estamos em Roblox Studio (sem executor)?
function Compat.isStudio()
	return not Compat.hasGetHui()
		and not Compat.hasCloneRef()
		and not Compat.hasDrawing()
		and type(Compat.execGlobal("hookmetamethod")) ~= "function"
end

--- Cache das APIs do executor.
---
--- execGlobal e chamado no CAMINHO QUENTE do hook de __namecall (a cada
--- chamada de metodo do jogo). A versao anterior construia uma lista de
--- ambientes candidatos e fazia 3 pcall(getfenv) por chamada - alocacao
--- suficiente para causar lag no mobile. O ambiente nao muda durante a
--- sessao, por isso o resultado e memorizado.
local apiCache = {}

--- Le um global do ambiente de execucao, com fallback para _G.
--- E a funcao que todos os modulos devem usar para aceder a APIs de
--- executor: rawget(_G, ...) nao as encontra.
---
--- A procura e feita em varios ambientes (getgenv, ambiente do script,
--- _G), porque cada executor injecta as APIs num sitio diferente.
function Compat.execGlobal(name)
	local cached = apiCache[name]
	if cached ~= nil then
		return cached
	end

	local env = Compat.executionEnv()
	if env ~= nil then
		local value = rawget(env, name)
		if value ~= nil then
			apiCache[name] = value
			return value
		end
		local mock = rawget(env, "__mock")
		if type(mock) == "table" and type(mock.executorApi) == "table" then
			local api = mock.executorApi[name]
			if api ~= nil then
				apiCache[name] = api
				return api
			end
		end
	end

	-- os outros ambientes (getgenv, getfenv, _G)
	local candidates = candidateEnvs()
	for index = 1, #candidates do
		local candidate = candidates[index]
		if candidate ~= env then
			local value = rawget(candidate, name)
			if value ~= nil then
				apiCache[name] = value
				return value
			end
		end
	end

	local global = rawget(_G, name)
	if global ~= nil then
		apiCache[name] = global
	end
	return global
end

--- Devolve um servico do jogo. Workspace nao existe em todos os
--- ambientes de teste, por isso ha fallback para o global.
function Compat.getService(name)
	local service = safeCall(function()
		return game:GetService(name)
	end)
	if service ~= nil then
		return service
	end
	return safeCall(function()
		return rawget(_G, name)
	end)
end

--- O executor tem gethui()?
function Compat.hasGetHui()
	return type(Compat.execGlobal("gethui")) == "function"
end

--- O executor tem readfile()?
function Compat.hasReadFile()
	return type(Compat.execGlobal("readfile")) == "function"
end

--- O executor tem loadstring()?
function Compat.hasLoadString()
	return type(Compat.execGlobal("loadstring")) == "function"
end

--- O executor tem setclipboard()?
function Compat.hasSetClipboard()
	return type(Compat.execGlobal("setclipboard")) == "function"
end

--- O executor tem cloneref()?
function Compat.hasCloneRef()
	return type(Compat.execGlobal("cloneref")) == "function"
end

--- Devolve uma referencia clonada do servico. O cloneref protege a
--- referencia contra substituicao pelo jogo (o cliente deixa de controlar
--- o servico). Sem a API, devolve a referencia original.
function Compat.cloneRef(instance)
	if instance == nil then
		return nil
	end
	local cloneRef = Compat.execGlobal("cloneref")
	if type(cloneRef) ~= "function" then
		return instance
	end
	local ok, cloned = pcall(cloneRef, instance)
	if ok and cloned ~= nil then
		return cloned
	end
	return instance
end

--- setreadonly(): impede o jogo de ler ou alterar a tabela.
function Compat.setReadOnly(tbl, readonly)
	if type(tbl) ~= "table" then
		return false
	end
	local setReadOnly = Compat.execGlobal("setreadonly")
	if type(setReadOnly) ~= "function" then
		return false
	end
	local ok = safeCall(function()
		setReadOnly(tbl, readonly == true)
	end)
	return ok == true
end

--- O executor tem a Drawing API (ESP 2D)?
function Compat.hasDrawing()
	local drawing = Compat.execGlobal("Drawing")
	return type(drawing) == "table" and type(drawing.new) == "function"
end

--- Copia texto para a area de transferencia (com fallback).
function Compat.copyToClipboard(text)
	local setClipboard = Compat.execGlobal("setclipboard")
	local ok = false
	if type(setClipboard) == "function" then
		ok = safeCall(function()
			setClipboard(tostring(text))
		end)
	end
	if ok == true then
		return true
	end
	local guiService = safeCall(function()
		return game:GetService("GuiService")
	end)
	if guiService then
		safeCall(function()
			guiService:SetClipboard(tostring(text))
		end)
	end
	return false
end

--- Detecta dispositivo movel.
function Compat.isMobile()
	local uis = safeCall(function()
		return game:GetService("UserInputService")
	end)
	if not uis then
		return false
	end
	local touch = safeCall(function()
		return uis.TouchEnabled
	end)
	local mouse = safeCall(function()
		return uis.MouseEnabled
	end)
	return touch == true and mouse ~= true
end

--- O contentor onde um ScreenGui pode ser parentizado?
---
--- Um ScreenGui criado em runtime so e desenhado se estiver dentro de
--- CoreGui, PlayerGui ou StarterGui (ou de um descendente deles). Uma
--- pasta solta dentro da Camera - o truque classico do Delta - deixa o
--- ScreenGui invisivel: o menu nao aparecia no mobile.
local function isScreenGuiHost(instance)
	if instance == nil then
		return false
	end
	local current = instance
	local guard = 0
	while current ~= nil and guard < 16 do
		guard = guard + 1
		local className = safeCall(function()
			return current.ClassName
		end)
		if className == "CoreGui" or className == "PlayerGui" or className == "StarterGui" then
			return true
		end
		current = safeCall(function()
			return current.Parent
		end)
	end
	return false
end

--- Container onde a ScreenGui vai ser parentizada.
---
--- Ordem:
---   1. gethui() (Synapse, Fluxus, Codex): container protegido do executor.
---      Se o executor devolver um ScreenGui em vez de um container, esse
---      ScreenGui e usado directamente (nao se pode parentar um ScreenGui
---      dentro de outro ScreenGui).
---   2. nil: o fallback esta em createScreenGui (CoreGui -> PlayerGui).
---
--- PlayerGui e CoreGui nunca sao usados num executor sem gethui(): sao os
--- containers que o anti-cheat varre a procura da UI.
---
--- Em Studio (sem executor) nao ha anti-cheat, por isso o PlayerGui serve
--- e e o unico container onde a UI e desenhada.
function Compat.getHudParent()
	if Compat.hasGetHui() then
		local gui = safeCall(function()
			return Compat.execGlobal("gethui")()
		end)
		if gui ~= nil then
			local className = safeCall(function()
				return gui.ClassName
			end)
			if className == "ScreenGui" then
				return gui, "gethui-screengui"
			end
			return gui, "gethui"
		end
	end

	return nil, "none"
end

--- Protege uma instancia com syn.protect_gui (quando existe).
---
--- A API e deprecated no Synapse X, mas ainda redireciona o parenting
--- para o container protegido. Qualquer erro e ignorado.
function Compat.protectGui(instance)
	if instance == nil then
		return false
	end
	local syn = Compat.execGlobal("syn")
	if type(syn) == "table" and type(syn.protect_gui) == "function" then
		return safeCall(function()
			syn.protect_gui(instance)
			return true
		end) == true
	end
	local protectGui = Compat.execGlobal("protectgui")
	if type(protectGui) == "function" then
		return safeCall(function()
			protectGui(instance)
			return true
		end) == true
	end
	return false
end

--- Cria a ScreenGui raiz com ajustes que funcionam em PC e Mobile.
---
--- Devolve a ScreenGui e a origem do parent ("gethui", "CoreGui",
--- "PlayerGui" ou "none").
function Compat.createScreenGui(name)
	local parent, source = Compat.getHudParent()
	local gui = Instance.new("ScreenGui")
	gui.Name = name or "MenuHyzerlx"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 999
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- o executor devolveu um ScreenGui: usa-se esse (nao da para
	-- parentar um ScreenGui dentro de outro ScreenGui)
	if parent ~= nil and safeCall(function()
		return parent.ClassName
	end) == "ScreenGui" then
		gui = parent
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 999
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		return gui, source
	end

	local attached = false
	if parent ~= nil and isScreenGuiHost(parent) then
		attached = safeCall(function()
			gui.Parent = parent
			return gui.Parent ~= nil
		end) == true
	end

	if not attached then
		-- fallback 1: CoreGui (com protecção, se o executor tiver)
		local coreGui = safeCall(function()
			return game:GetService("CoreGui")
		end)
		if coreGui ~= nil then
			Compat.protectGui(gui)
			attached = safeCall(function()
				gui.Parent = coreGui
				return gui.Parent ~= nil
			end) == true
			if attached then
				source = "CoreGui"
			end
		end
	end

	if not attached then
		-- fallback 2: PlayerGui (Studio)
		local playerGui = safeCall(function()
			local player = game:GetService("Players").LocalPlayer
			return player and player:FindFirstChildOfClass("PlayerGui")
		end)
		if playerGui ~= nil then
			attached = safeCall(function()
				gui.Parent = playerGui
				return gui.Parent ~= nil
			end) == true
			if attached then
				source = "PlayerGui"
			end
		end
	end

	if not attached then
		return gui, "none"
	end
	return gui, source
end

return Compat
