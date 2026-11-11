--[[
    src/ui/compat.lua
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

--- Le um global do ambiente de execucao, com fallback para _G.
--- E a funcao que todos os modulos devem usar para aceder a APIs de
--- executor: rawget(_G, ...) nao as encontra.
---
--- A procura e feita em varios ambientes (getgenv, ambiente do script,
--- _G), porque cada executor injecta as APIs num sitio diferente.
function Compat.execGlobal(name)
	local env = Compat.executionEnv()
	if env ~= nil then
		local value = rawget(env, name)
		if value ~= nil then
			return value
		end
		local mock = rawget(env, "__mock")
		if type(mock) == "table" and type(mock.executorApi) == "table" then
			local api = mock.executorApi[name]
			if api ~= nil then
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
				return value
			end
		end
	end

	return rawget(_G, name)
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

--- Container onde a ScreenGui vai ser parentizada.
---
--- Em executor:
---   1. gethui() (Synapse, Fluxus, Codex)
---   2. pasta invisivel dentro de workspace.CurrentCamera (Delta, que nao
---      expoe gethui)
---   PlayerGui e CoreGui nunca sao usados num executor: sao os containers
---   que o anti-cheat varre a procura da UI.
---
--- Em Studio (sem executor) nao ha anti-cheat, por isso o PlayerGui serve
--- e e o unico container onde a UI e desenhada.
function Compat.getHudParent()
	if Compat.hasGetHui() then
		local gui = safeCall(function()
			return Compat.execGlobal("gethui")()
		end)
		if gui then
			return gui, "gethui"
		end
	end

	if not Compat.isStudio() then
		-- Delta e executores sem gethui(): pasta oculta dentro da camara.
		local camera = safeCall(function()
			return workspace.CurrentCamera
		end)
		if camera then
			local holder = safeCall(function()
				local folder = Instance.new("Folder")
				folder.Name = Compat.randomName("Hx")
				folder.Parent = camera
				return folder
			end)
			if holder then
				return holder, "camera-folder"
			end
		end
	end

	-- Studio (sem executor): unico sitio onde a UI aparece sem anti-cheat.
	local playerGui = safeCall(function()
		local player = game:GetService("Players").LocalPlayer
		return player and player:FindFirstChildOfClass("PlayerGui")
	end)
	if playerGui then
		return playerGui, "PlayerGui"
	end

	return nil, "none"
end

--- Cria a ScreenGui raiz com ajustes que funcionam em PC e Mobile.
function Compat.createScreenGui(name)
	local parent, source = Compat.getHudParent()
	local gui = Instance.new("ScreenGui")
	gui.Name = name or "MenuHyzerlx"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 999
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = parent
	return gui, source
end

return Compat
