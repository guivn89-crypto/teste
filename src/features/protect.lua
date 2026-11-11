--[[
    src/features/protect.lua
    Camada de proteccao do executor: hook manual de __namecall, bloqueio de
    scans, proteccao de getfenv, anti-kick e bloqueio de report.

    O hook e instalado manualmente sobre a metatable partilhada das
    instances (setreadonly(false) -> rawset -> setreadonly(true)), em vez
    de hookmetamethod. A diferenca:

      - hookmetamethod e um wrapper visivel para ferramentas que
        inspecionam a metatable; o rawset deixa menos rasto
      - setreadonly impede que o proprio jogo reponha o __namecall
      - mantem o comportamento de checkcaller: as chamadas do jogo passam
        intocadas, as do executor sao processadas

    O fallback para hookmetamethod existe para executors onde a metatable
    nao e writable.
]]

local Compat = require("src/ui/compat")
local Features = require("src/features/registry")

local Protect = {}

-- O ambiente onde este modulo corre: e onde o executor injecta as suas
-- APIs (gethui, hookfunction, cloneref, ...). O compat.lua expoe-o porque
-- e o primeiro modulo a ser carregado e o unico com acesso garantido ao
-- ambiente de execucao.
Protect.env = Compat.executionEnv()

Protect.enabled = true
Protect.blockScans = true
Protect.antiKick = true
Protect.blockReports = true
Protect.protectGetfenv = true

-- nomenclatura preferida pelos anti-cheats quando procuram GUIs do executor
local SCAN_NAMES = {
	ESP = true,
	Esp = true,
	ESPBox = true,
	Silent = true,
	SilentAim = true,
	Menu = true,
	MenuHyzerlx = true,
	Hyzerlx = true,
	Hx = true,
}

-- fragmentos de nome de remote associados a report/banimento
local REPORT_NAMES = {
	"report",
	"anticheat",
	"anti_cheat",
	"ban",
	"flag",
	"cheat",
	"exploit",
}

-- nomes de globais do executor que nao devem aparecer no ambiente
local EXEC_GLOBALS = {
	gethui = true,
	hookfunction = true,
	hookmetamethod = true,
	cloneref = true,
	setreadonly = true,
	checkcaller = true,
	getnamecallmethod = true,
	getrawmetatable = true,
	setrawmetatable = true,
	identifyexecutor = true,
	getexecutorname = true,
	syn = true,
	delta = true,
	fluxus = true,
	krnl = true,
	codex = true,
	solara = true,
	hydrogen = true,
	arceus = true,
	wrapy = true,
	protect_gui = true,
	Drawing = true,
}

Protect.hiddenInstances = setmetatable({}, { __mode = "k" })
Protect.protectedContainers = setmetatable({}, { __mode = "k" })
Protect.handlers = {}

Protect.hooked = false
Protect.old = nil
Protect.hookMethod = "none" -- "manual" | "hookmetamethod" | "none"
Protect.realGetfenv = nil
Protect.getfenvOverride = nil

local Players = Compat.cloneRef(Compat.getService("Players"))

-- ------------------------------------------------------------------ utils

--- Uma API do executor.
---
--- O compat.lua expoe execGlobal(), que procura no ambiente de execucao
--- (e onde os executors injectam as APIs) e so depois em _G. E o que
--- evita o erro classico: rawget(_G, "hookfunction") devolve nil no
--- Roblox, porque o _G nao e o ambiente do script.
local function executorApi(name)
	-- o getfenv tem de ser sempre o original: o guard de Protect substitui-o
	-- no ambiente, mas as nossas chamadas precisam do comportamento real
	if name == "getfenv" and Protect.getfenvOverride ~= nil then
		return Protect.getfenvOverride
	end
	return Compat.execGlobal(name)
end

--- A chamada actual vem do codigo do jogo (e nao do proprio executor)?
---
--- checkcaller() devolve true quando a thread foi criada pelo executor
--- (Synapse: "Returns true if the current thread was made by Synapse").
--- Logo, false significa que a chamada vem do jogo - que e o anti-cheat.
--- nil quando o executor nao expoe checkcaller(): nesse caso tratamos
--- a chamada como do jogo (bloqueamos, que e o mais seguro).
function Protect.isGameCaller()
	local checkCaller = executorApi("checkcaller")
	if type(checkCaller) ~= "function" then
		return nil
	end
	local ok, result = pcall(checkCaller)
	if not ok or type(result) ~= "boolean" then
		return nil
	end
	-- inverte: checkcaller() true = executor, logo false = jogo
	return not result
end

--- Um nome procurado por um scan esta na lista negra?
function Protect.shouldHideName(name)
	if type(name) ~= "string" then
		return false
	end
	if SCAN_NAMES[name] then
		return true
	end
	-- prefixo nosso (pasta da camara, highlights, tags)
	if string.sub(name, 1, 2) == "Hx" then
		return true
	end
	return false
end

--- O remote e de report/banimento?
function Protect.isReportRemote(instance)
	if instance == nil then
		return false
	end
	local name = rawget(instance, "Name")
	if type(name) ~= "string" then
		local ok, value = pcall(function()
			return instance.Name
		end)
		name = ok and value or nil
	end
	if type(name) ~= "string" then
		return false
	end
	name = string.lower(name)
	for _, token in ipairs(REPORT_NAMES) do
		if string.find(name, token, 1, true) then
			return true
		end
	end
	return false
end

--- Regista um container para que os filhos dele nao aparecam num scan.
function Protect.protectContainer(instance)
	if instance == nil then
		return false
	end
	Protect.protectedContainers[instance] = true
	return true
end

--- O container esta registado (e por isso opaco a scans)?
function Protect.isProtected(instance)
	if instance == nil then
		return false
	end
	return Protect.protectedContainers[instance] == true
end

--- O container e um dos sitios onde o jogo procura GUIs?
--- CoreGui e PlayerGui tambem contam: e ai que a UI costuma estar.
function Protect.isGuiContainer(instance)
	if instance == nil then
		return false
	end
	if Protect.isProtected(instance) then
		return true
	end
	local name = rawget(instance, "Name")
	if type(name) ~= "string" then
		local ok, value = pcall(function()
			return instance.Name
		end)
		name = ok and value or nil
	end
	if type(name) ~= "string" then
		return false
	end
	name = string.lower(name)
	return name == "coregui" or name == "playergui" or name == "corescriptgui"
end

--- Esconde uma instancia (a UI e os highlights criados pelo menu).
function Protect.hide(instance)
	if instance == nil then
		return false
	end
	Protect.hiddenInstances[instance] = true
	return true
end

--- Uma instancia esta dentro de outra que escondemos?
local function isUnderHidden(instance)
	local current = instance
	local guard = 0
	while current ~= nil and guard < 32 do
		guard = guard + 1
		if Protect.hiddenInstances[current] then
			return true
		end
		local parent = rawget(current, "Parent")
		if parent == nil then
			local ok, value = pcall(function()
				return current.Parent
			end)
			parent = ok and value or nil
		end
		current = parent
	end
	return false
end

--- Remove do resultado tudo o que o menu criou.
function Protect.filterInstances(list)
	if type(list) ~= "table" then
		return {}
	end
	local out = {}
	for _, item in ipairs(list) do
		if not isUnderHidden(item) then
			out[#out + 1] = item
		end
	end
	return out
end

--- Um ambiente limpo: sem os globais do executor.
---
--- Nao e uma copia: e uma tabela nova que delega no ambiente original
--- (para o jogo continuar a ver game, workspace, script, ...) mas que
--- esconde os nomes das APIs do executor. Os nomes escondidos devolvem
--- nil em vez de erro, para nao dar azo a um scan que os procure.
local function cleanEnvironment(source)
	if type(source) ~= "table" then
		return source
	end
	local clean = setmetatable({}, {
		__index = function(_, key)
			if EXEC_GLOBALS[key] then
				return nil
			end
			return source[key]
		end,
		__newindex = function(_, key, value)
			source[key] = value
		end,
	})
	-- os valores ja presentes sao copiados (e os do executor, nao)
	for key, value in pairs(source) do
		if not EXEC_GLOBALS[key] then
			clean[key] = value
		end
	end
	return clean
end

-- ------------------------------------------------------------------- hook

--- Processa uma chamada namecall.
--- @param self o receiver da chamada
--- @param method o nome do metodo chamado
--- @param args os argumentos
--- @param results os resultados da chamada original
--- @return table {handled: boolean, results: table}
local function handleNamecall(self, method, args, results)
	-- handlers das features (silent aim)
	for index = 1, #Protect.handlers do
		local handler = Protect.handlers[index]
		local handled, newArgs = handler(self, method, args)
		if handled then
			return { handled = true, results = newArgs }
		end
	end

	if not Protect.enabled then
		return { handled = false }
	end

	-- bloqueio de scans
	if Protect.blockScans then
		-- so interessa em containers onde a UI possa estar: os nossos
		-- containers, ou os containers que o jogo usa para GUIs
		local relevant = Protect.isProtected(self) or Protect.isGuiContainer(self)
		if relevant then
			local caller = Protect.isGameCaller()
			-- checkcaller() == true significa que a chamada vem do jogo:
			-- e essa que o anti-cheat faz e que temos de bloquear
			if caller == true or caller == nil then
				if method == "FindFirstChild" or method == "FindFirstChildOfClass" then
					if Protect.shouldHideName(args[1]) then
						return { handled = true, results = { nil } }
					end
				elseif method == "GetChildren" or method == "GetDescendants" then
					return { handled = true, results = { Protect.filterInstances(results[1]) } }
				end
			end
		end
	end

	-- bloqueio de remotes de report/ban
	if Protect.blockReports then
		if method == "FireServer" or method == "InvokeServer" then
			if Protect.isReportRemote(self) then
				return { handled = true, results = { nil } }
			end
		end
	end

	-- anti-kick via namecall (o jogo a chamar Kick no LocalPlayer)
	if Protect.antiKick and method == "Kick" then
		local localPlayer = Players and Players.LocalPlayer
		if localPlayer ~= nil and self == localPlayer then
			return { handled = true, results = { nil } }
		end
	end

	return { handled = false }
end

--- A metatable partilhada por todas as instances.
--- No Roblox, getmetatable(game) devolve essa metatable; num
--- executor, `__namecall` vive nela.
local function sharedMetatable()
	local getmetatableFn = executorApi("getmetatable")
	if type(getmetatableFn) ~= "function" then
		return nil
	end
	local ok, mt = pcall(getmetatableFn, game)
	if ok and type(mt) == "table" then
		return mt
	end
	return nil
end

--- Hook manual sobre a metatable partilhada das instances.
--- @return boolean sucesso
local function installManualHook()
	local mt = sharedMetatable()
	if mt == nil then
		return false
	end

	local ok, old = pcall(function()
		return rawget(mt, "__namecall")
	end)
	if not ok or type(old) ~= "function" then
		return false
	end

	local setReadonly = executorApi("setreadonly")
	local getNameCallMethod = executorApi("getnamecallmethod")

	-- setreadonly(false) -> rawset -> setreadonly(true)
	local applied = pcall(function()
		if type(setReadonly) == "function" then
			setReadonly(mt, false)
		end
		rawset(mt, "__namecall", function(self, ...)
			local method = nil
			if type(getNameCallMethod) == "function" then
				method = getNameCallMethod()
			end
			if method == nil then
				return old(self, ...)
			end
			local args = table.pack(...)
			local results = table.pack(old(self, ...))
			local decision = handleNamecall(self, method, args, results)
			if decision.handled then
				return table.unpack(decision.results, 1, decision.results.n)
			end
			return table.unpack(results, 1, results.n)
		end)
		if type(setReadonly) == "function" then
			setReadonly(mt, true)
		end
	end)

	return applied == true
end

--- Hook via hookmetamethod (fallback).
local function installHookmetamethod()
	local hookMetaMethod = executorApi("hookmetamethod")
	if type(hookMetaMethod) ~= "function" then
		return false
	end
	local getNameCallMethod = executorApi("getnamecallmethod")
	local applied, old = pcall(function()
		return hookMetaMethod(game, "__namecall", function(self, ...)
			local method = nil
			if type(getNameCallMethod) == "function" then
				method = getNameCallMethod()
			end
			if method == nil then
				return old(self, ...)
			end
			local args = table.pack(...)
			local results = table.pack(old(self, ...))
			local decision = handleNamecall(self, method, args, results)
			if decision.handled then
				return table.unpack(decision.results, 1, decision.results.n)
			end
			return table.unpack(results, 1, results.n)
		end)
	end)
	return applied == true
end

--- Instala o hook de __namecall, preferindo o metodo manual.
function Protect.install()
	if Protect.hooked then
		return true
	end

	if installManualHook() then
		Protect.hookMethod = "manual"
	elseif installHookmetamethod() then
		Protect.hookMethod = "hookmetamethod"
	else
		Protect.hookMethod = "none"
		Protect.hooked = true
		return false
	end

	Protect.hooked = true
	Protect.installGetfenvGuard()
	return true
end

--- Proteccao de getfenv: quando o jogo chama getfenv(2) para inspecionar
--- o ambiente, devolve um ambiente limpo sem os globais do executor.
--- O wrapper e transparente para o nosso proprio codigo.
function Protect.installGetfenvGuard()
	if not Protect.protectGetfenv then
		return false
	end
	if Protect.realGetfenv ~= nil then
		return true
	end

	local env = Protect.env
	if env == nil then
		return false
	end

	-- o getfenv original: procuramos no ambiente do script (e onde o
	-- executor o injecta) e so depois em _G
	local real = executorApi("getfenv")
	if type(real) ~= "function" then
		return false
	end
	Protect.realGetfenv = real

	-- so o codigo do jogo e filtrado: as nossas chamadas veem o ambiente
	-- real, senao os modulos deixavam de encontrar as APIs do executor.
	local wrapper = function(level)
		local realEnv = real(level)
		local caller = Protect.isGameCaller()
		if caller == true then
			return cleanEnvironment(realEnv)
		end
		return realEnv
	end

	local applied = pcall(function()
		env.getfenv = wrapper
	end)

	-- no Roblox, o jogo chama o getfenv da tabela global partilhada
	-- (_G). So mexer no nosso ambiente nao protegeria nada, por isso
	-- o _G tambem e sobrescrito (com pcall: pode ser read-only).
	local globalApplied = pcall(function()
		rawset(_G, "getfenv", wrapper)
	end)

	-- o executorApi passa a devolver sempre o getfenv original
	Protect.getfenvOverride = real

	return applied == true or globalApplied == true
end

--- Regista um handler de namecall.
--- fn(self, method, args) -> handled, args
--- Devolve um id que pode ser passado a Protect.offNameCall.
function Protect.onNameCall(handler)
	table.insert(Protect.handlers, handler)
	return #Protect.handlers
end

--- Remove um handler registado.
function Protect.offNameCall(id)
	if Protect.handlers[id] == nil then
		return false
	end
	table.remove(Protect.handlers, id)
	return true
end

--- Liga/desliga a proteccao sem perder o hook.
function Protect.setEnabled(enabled)
	Protect.enabled = enabled == true
end

-- --------------------------------------------------------------- anti-kick

local oldKick = nil

--- Anula o Kick do LocalPlayer com hookfunction.
function Protect.installAntiKick()
	if oldKick ~= nil then
		return true
	end
	local hookFunction = executorApi("hookfunction")
	if type(hookFunction) ~= "function" then
		return false
	end
	local ok = pcall(function()
		local kick = Players.LocalPlayer.Kick
		oldKick = hookFunction(kick, function() end)
	end)
	return ok == true
end

--- Repoe o Kick original.
function Protect.restoreAntiKick()
	if oldKick == nil then
		return false
	end
	local hookFunction = executorApi("hookfunction")
	if type(hookFunction) == "function" then
		pcall(function()
			hookFunction(oldKick, oldKick)
		end)
	end
	oldKick = nil
	return true
end

Features.register({
	id = "protect_scan",
	tab = "misc",
	section = "Protection",
	kind = "toggle",
	order = 1,
	label = "Block Scans",
	description = "Oculta a UI a scans por nome",
	default = true,
	onChange = function(value)
		Protect.blockScans = value == true
	end,
})

Features.register({
	id = "protect_kick",
	tab = "misc",
	section = "Protection",
	kind = "toggle",
	order = 2,
	label = "Anti-Kick",
	description = "Anula o Kick do LocalPlayer",
	default = true,
	onChange = function(value)
		Protect.antiKick = value == true
		if value then
			Protect.installAntiKick()
		else
			Protect.restoreAntiKick()
		end
	end,
})

Features.register({
	id = "protect_report",
	tab = "misc",
	section = "Protection",
	kind = "toggle",
	order = 3,
	label = "Block Report",
	description = "Bloqueia remotes de report/ban",
	default = true,
	onChange = function(value)
		Protect.blockReports = value == true
	end,
})

Features.register({
	id = "protect_getfenv",
	tab = "misc",
	section = "Protection",
	kind = "toggle",
	order = 4,
	label = "Clean getfenv",
	description = "Esconde os globais do executor",
	default = true,
	onChange = function(value)
		Protect.protectGetfenv = value == true
		if value then
			Protect.installGetfenvGuard()
		end
	end,
})

return Protect
