--[[
    src/main.lua
    ======================================================================

    O nucleo do menu: a camada de proteccao (anti-kick, bloqueio de
    remotes, hook do __namecall), a tabela Settings, o registo de
    features (toggles, sliders, dropdowns) e o arranque.

    E este ficheiro que liga tudo: cria a UI, liga as features e
    arranca os loops.

    DEPENDENCIAS (partilhadas com os outros modulos do bundle):
      - UI (a interface)
      - Visuals (os visuais)
      - Combat (o combate)

    EXPORTA:
      - Nexus - o menu arranca com Nexus.boot()
      - Settings - todas as preferencias
      - Features - o registo das features
      - Stealth - a camada de proteccao

    Este ficheiro NAO e um modulo Luau: e concatenado pelo
    build.sh num unico ficheiro (dist/nexus_bundle.lua), que e o
    que se cola no executor. Os nomes (Theme, Anim, Widgets, ...)
    sao partilhados com os outros ficheiros do bundle.
]]

-- =====================================================================
-- 5. CAMADA DE PROTECCAO (anti-deteccao)
-- =====================================================================

-- (global: e partilhado com os modulos de combate e visuais)
Stealth = {}

Stealth.enabled = true
Stealth.blockScans = true
Stealth.blockReports = true
Stealth.spoofEnabled = true
Stealth.protectGlobals = true
Stealth.antiKick = true
Stealth.disableConnections = true
Stealth.validationSpoof = true

Stealth.hookMethod = "none" -- "manual" | "hookmetamethod" | "none"
Stealth.hooked = false
Stealth.report = {
	hook = "none",
	globals = false,
	spoof = false,
	antiKick = false,
	connections = 0,
	validation = false,
}

-- tabelas fracas: as entradas desaparecem quando a instance morre
local hiddenInstances = setmetatable({}, { __mode = "k" })
local protectedContainers = setmetatable({}, { __mode = "k" })
local guiContainerCache = setmetatable({}, { __mode = "k" })
local reportRemoteCache = setmetatable({}, { __mode = "k" })
local spoofedTargets = setmetatable({}, { __mode = "k" })

-- handlers de namecall (o silent aim reescreve argumentos)
--
-- A lista pode ter BURACOS (nil): remover um handler nao pode deslocar
-- os ids dos restantes, porque esses ids ja foram dados a quem os
-- registou. O hook salta os buracos (ver makeHook).
Stealth.handlers = {}
Stealth.handlerCount = 0
Stealth.handlerMax = 0
local handlerSeq = 0

-- --------------------------------------------------------------- estado
--
-- O estado do hook vive num GLOBAL do ambiente do script, e nao num
-- upvalue: o hook e envolvido em newcclosure e um newcclosure nao tem
-- upvalues (perde-se tudo o que a funcao capturasse).
--
-- Por isso o corpo do hook nao pode usar NENHUMA local: le tudo daqui.
--
-- O jogo nao alcanca este global: cada script tem o seu ambiente. E o
-- nome e suficientemente invisivel para que uma enumeracao de globals
-- nao o encontre (nao e uma API de executor, nao aparece no getfenv
-- limpo que o jogo ve).
__NX_HOOK_STATE = {
	namecall = nil, -- o __namecall original
	index = nil, -- o __index original
	getNameCallMethod = nil,
	stealth = Stealth,
	players = nil,
	validation = {},
	-- metodos que o hook interessa (no estado, e nao como locals: o
	-- handler e envolvido em newcclosure e perde os upvalues)
	interestMethods = {},
	argMethods = {},
}

-- Funcoes de validacao: quando o anti-cheat pergunta se um alvo e
-- valido, a resposta e sempre a que esta aqui. O valor e o que a
-- funcao devolve (true = "e valido").
--
-- Nao se inclui "IsA": interceptar o IsA partia o jogo inteiro.
local VALIDATION_METHODS = {
	IsValid = true,
	IsAlive = true,
	IsConnected = true,
	IsGuest = false,
	IsBanned = false,
	IsNaked = false,
}

-- As mesmas funcoes, mas como globais do executor (quando existem).
local VALIDATION_GLOBALS = {
	"IsValid",
	"isValid",
}

for name, value in pairs(VALIDATION_METHODS) do
	__NX_HOOK_STATE.validation[name] = value
end

-- --------------------------------------------------------------- globais

-- Nomes que o anti-cheat procura no ambiente. Nao se escondem "Menu",
-- "ESP" ou afins: sao nomes demasiado genericos e podem existir no jogo
-- (um GUI chamado "Menu" deixaria de aparecer para o proprio jogo).
local HIDDEN_GLOBALS = {
	"gethui",
	"hookfunction",
	"hookmetamethod",
	"newcclosure",
	"cloneref",
	"setreadonly",
	"checkcaller",
	"getnamecallmethod",
	"getrawmetatable",
	"setrawmetatable",
	"identifyexecutor",
	"getexecutorname",
	"getconnections",
	"getgenv",
	"getfenv",
	"setclipboard",
	"loadstring",
	"newproxy",
	"Drawing",
	"syn",
	"delta",
	"fluxus",
	"krnl",
	"codex",
	"solara",
	"hydrogen",
	"arceus",
	"wrapy",
	"protect_gui",
	"protectgui",
}

-- Fragmentos de nome de remote associados a report / log / violacao.
local REPORT_TOKENS = {
	"report",
	"anticheat",
	"anti_cheat",
	"anti-cheat",
	"cheat",
	"exploit",
	"violation",
	"blacklist",
	"punish",
	"moderation",
	"flag",
	"telemetry",
	"audit",
	"ban",
	"kick",
	"logger",
	"logging",
	"errorlog",
	-- nomes tipicos de remotes de deteccao
	"detect",
	"detection",
	"detector",
	"ac_report",
	"ac_log",
	"aclog",
	"acreport",
	"antiviolation",
	"proof",
	"evidence",
	"screenshot",
}

-- Fragmentos que identificam um script de anti-cheat (para getconnections).
local ANTICHEAT_TOKENS = {
	"anticheat",
	"anti_cheat",
	"anti-cheat",
	"cheatdetect",
	"cheatguard",
	"exploitdetect",
	"violation",
}

-- --------------------------------------------------------------- metatable

--- A metatable partilhada por todas as instances do Roblox.
local function sharedMetatable()
	local getter = API.getrawmetatable or execGlobal("getmetatable")
	if type(getter) ~= "function" then
		return nil
	end
	local ok, mt = pcall(getter, game)
	if ok and type(mt) == "table" then
		return mt
	end
	return nil
end

--- A chamada actual vem do codigo do JOGO (e nao do executor)?
---
--- checkcaller() devolve true quando a thread foi criada pelo executor
--- (Synapse: "Returns true if the current thread was made by Synapse").
--- Logo, false significa que a chamada vem do jogo - que e o anti-cheat.
--- nil quando o executor nao expoe checkcaller(): nesse caso tratamos a
--- chamada como do jogo (e o mais seguro para a proteccao).
function Stealth.isGameCaller()
	if type(API.checkcaller) ~= "function" then
		return nil
	end
	local ok, result = pcall(API.checkcaller)
	if not ok or type(result) ~= "boolean" then
		return nil
	end
	return not result
end

-- --------------------------------------------------------------- ocultacao

--- Regista uma instancia para que nao apareca num scan.
function Stealth.hide(instance)
	if instance == nil then
		return false
	end
	hiddenInstances[instance] = true
	return true
end

--- Regista um container: os filhos dele ficam opacos a scans.
function Stealth.protectContainer(instance)
	if instance == nil then
		return false
	end
	protectedContainers[instance] = true
	return true
end

function Stealth.isProtected(instance)
	if instance == nil then
		return false
	end
	return protectedContainers[instance] == true
end

--- O container e um dos sitios onde o jogo procura GUIs?
---
--- O resultado e cacheado por instancia: o hook passa por aqui em todas
--- as chamadas de metodo do jogo, e um string.lower() por chamada era
--- alocacao suficiente para causar lag no mobile.
function Stealth.isGuiContainer(instance)
	if instance == nil then
		return false
	end
	if Stealth.isProtected(instance) then
		return true
	end
	local cached = guiContainerCache[instance]
	if cached ~= nil then
		return cached
	end
	local lowered = lowerName(safeProp(instance, "Name"))
	local result = false
	if lowered ~= nil then
		result = lowered == "coregui" or lowered == "playergui" or lowered == "corescriptgui"
	end
	guiContainerCache[instance] = result
	return result
end

--- Um nome procurado por um scan esta na lista negra?
---
--- So o namespace do menu e objectos nossos: filtrar nomes genericos
--- ("Menu", "ESP") parte o proprio jogo.
function Stealth.shouldHideName(name)
	local lowered = lowerName(name)
	if lowered == nil then
		return false
	end
	if string.sub(lowered, 1, 5) == "nexus" then
		return true
	end
	if string.sub(lowered, 1, 2) == "nx" then
		return true
	end
	return lowered == "espbox" or lowered == "espname" or lowered == "esphealth" or lowered == "silentaim"
end

--- Uma instancia esta dentro de outra que escondemos?
local function isUnderHidden(instance)
	local current = instance
	local guard = 0
	while current ~= nil and guard < 32 do
		guard = guard + 1
		if hiddenInstances[current] then
			return true
		end
		current = safeProp(current, "Parent")
	end
	return false
end

--- Remove do resultado tudo o que o menu criou.
function Stealth.filterInstances(list)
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

--- O remote e de report / log / ban?
function Stealth.isReportRemote(instance)
	if instance == nil then
		return false
	end
	local cached = reportRemoteCache[instance]
	if cached ~= nil then
		return cached
	end
	local lowered = lowerName(safeProp(instance, "Name"))
	local result = false
	if lowered ~= nil then
		for _, token in ipairs(REPORT_TOKENS) do
			if string.find(lowered, token, 1, true) then
				result = true
				break
			end
		end
	end
	reportRemoteCache[instance] = result
	return result
end

-- --------------------------------------------------------------- spoofing

-- Propriedades que o anti-cheat costuma ler para saber se o jogador
-- esta a andar depressa ou a saltar mais alto do que devia.
local SPOOF_PROPS = {
	WalkSpeed = true,
	JumpPower = true,
	JumpHeight = true,
	UseJumpPower = true,
}

local originalIndex = nil
local indexHooked = false

--- Instala o hook de __index na metatable partilhada.
---
--- E o mecanismo de spoofing de propriedades: todas as leituras de
--- propriedades passam por aqui, por isso o custo e de UMA tabela por
--- leitura - e so nos casos listados em SPOOF_PROPS.
---
--- Como a metatable e partilhada, o hook e global: e por isso que o
--- caminho quente nao aloca nada e so chama checkcaller() quando existe
--- um alvo registado.
local function installIndexHook()
	if indexHooked then
		return true
	end
	local mt = sharedMetatable()
	if mt == nil then
		return false
	end
	local ok, old = pcall(rawget, mt, "__index")
	if not ok or type(old) ~= "function" then
		return false
	end
	originalIndex = old

	-- o estado do hook de leitura vive no mesmo global (o handler e
	-- tambem envolvido em newcclosure)
	__NX_HOOK_STATE.index = old
	__NX_HOOK_STATE.spoofProps = SPOOF_PROPS
	__NX_HOOK_STATE.spoofedTargets = spoofedTargets

	local applied = pcall(function()
		if type(API.setreadonly) == "function" then
			API.setreadonly(mt, false)
		end
		rawset(mt, "__index", wrapStealth(function(self, key)
			-- Sem upvalues: tudo vem do estado global.
			local state = __NX_HOOK_STATE
			if state == nil then
				return nil
			end
			local stealth = state.stealth
			if stealth.spoofEnabled and state.spoofProps[key] then
				local record = state.spoofedTargets[self]
				if record ~= nil then
					local spoofed = record[key]
					if spoofed ~= nil then
						-- A variavel chama-se "spoofed" mas guarda o valor
						-- ORIGINAL (o que o anti-cheat deve ver). O valor
						-- real esta no Humanoid.
						--
						-- isGameCaller():
						--   false -> somos nos (o executor): devolve-se o
						--             valor REAL (originalIndex)
						--   true  -> e o jogo a ler: devolve-se o ORIGINAL
						--   nil   -> nao ha checkcaller, nao se sabe quem
						--             le: assume-se o jogo (e o nosso codigo
						--             usa Stealth.readProp para o valor real)
						if stealth.isGameCaller() ~= false then
							return spoofed
						end
					end
				end
			end
			local index = state.index
			if type(index) == "function" then
				return index(self, key)
			end
			return nil
		end))
		if type(API.setreadonly) == "function" then
			API.setreadonly(mt, true)
		end
	end)

	indexHooked = applied == true
	return indexHooked
end

--- Le o valor REAL de uma propriedade (ignora o spoof).
function Stealth.readProp(target, key)
	if target == nil then
		return nil
	end
	if originalIndex ~= nil then
		local ok, value = pcall(originalIndex, target, key)
		if ok then
			return value
		end
	end
	return safeProp(target, key)
end

--- Escreve uma propriedade e regista o valor original para o anti-cheat.
---
--- O anti-cheat continua a ver o valor original; o motor usa o novo.
function Stealth.setProp(target, key, value)
	if target == nil then
		return false
	end
	local record = spoofedTargets[target]
	if record == nil then
		record = {}
		spoofedTargets[target] = record
		installIndexHook()
	end
	if record[key] == nil then
		record[key] = Stealth.readProp(target, key)
	end
	local ok = pcall(function()
		target[key] = value
	end)
	return ok == true
end

--- Tira o spoof a um alvo (o anti-cheat volta a ver o valor real).
function Stealth.clearSpoof(target)
	if target == nil then
		return false
	end
	spoofedTargets[target] = nil
	return true
end

--- O valor ORIGINAL de uma propriedade (o que o anti-cheat ve).
function Stealth.getOriginalProp(target, key)
	local record = spoofedTargets[target]
	if record == nil then
		return nil
	end
	return record[key]
end

--- Repoe o valor original e limpa o spoof dessa propriedade.
function Stealth.restoreProp(target, key)
	local record = spoofedTargets[target]
	if record == nil then
		return false
	end
	local original = record[key]
	if original == nil then
		return false
	end
	local ok = pcall(function()
		target[key] = original
	end)
	record[key] = nil
	return ok == true
end

-- --------------------------------------------------------------- remotes

--- Bloqueia o envio num remote de report/log.
---
--- Devolve true se a chamada foi engolida.
function Stealth.blockRemoteCall(instance)
	if not Stealth.blockReports then
		return false
	end
	return Stealth.isReportRemote(instance)
end

-- --------------------------------------------------------------- namecall

-- Metodos em que o hook precisa de fazer alguma coisa. O resto passa
-- direto, sem alocar nada.
local INTEREST_METHODS = {
	FireServer = true,
	InvokeServer = true,
	Kick = true,
	FindFirstChild = true,
	FindFirstChildOfClass = true,
	GetChildren = true,
	GetDescendants = true,
}

-- Metodos em que um handler pode reescrever os ARGUMENTOS (silent aim).
-- So estes constam uma tabela de argumentos (table.pack) - e o que
-- mantem o hook barato no caminho quente.
local ARG_METHODS = {
	Raycast = true,
	FindPartOnRayWithIgnoreList = true,
}

-- as duas tabelas tambem vao para o estado do hook (ver __NX_HOOK_STATE)
for name in pairs(INTEREST_METHODS) do
	__NX_HOOK_STATE.interestMethods[name] = true
end
for name in pairs(ARG_METHODS) do
	__NX_HOOK_STATE.argMethods[name] = true
end

--- O corpo do hook, partilhado pelos dois metodos de instalacao.
---
--- Regras:
---   - a decisao dos handlers e tomada ANTES da chamada original (para
---     que a reescrita de argumentos chegue a ser executada)
---   - a chamada original acontece uma unica vez
---   - o caminho rapido nao aloca nada
local function makeHook()
	return function(self, ...)
		local state = __NX_HOOK_STATE
		if state == nil then
			return nil
		end
		local old = state.namecall
		if type(old) ~= "function" then
			return nil
		end
		local stealth = state.stealth

		local method = nil
		local getNameCallMethod = state.getNameCallMethod
		if type(getNameCallMethod) == "function" then
			method = getNameCallMethod()
		end
		if method == nil then
			return old(self, ...)
		end

		-- funcoes de validacao: o anti-cheat pergunta se o alvo e
		-- valido e a resposta e sempre a mesma
		if stealth.validationSpoof then
			local forced = state.validation[method]
			if forced ~= nil then
				return forced
			end
		end

		-- handlers que reescrevem argumentos (silent aim)
		--
		-- A lista pode ter buracos (um handler removido fica em nil), por
		-- isso itera-se ate ao id maximo e saltam-se os vazios.
		if stealth.handlerCount > 0 and state.argMethods[method] then
			local args = table.pack(...)
			for index = 1, stealth.handlerMax do
				local handler = stealth.handlers[index]
				if handler ~= nil then
					local handled, newArgs = handler(self, method, args)
					if handled and type(newArgs) == "table" then
						local count = newArgs.n or #newArgs
						return old(self, table.unpack(newArgs, 1, count))
					end
				end
			end
		end

		if not state.interestMethods[method] then
			return old(self, ...)
		end

		if not stealth.enabled then
			return old(self, ...)
		end

		-- bloqueio de remotes de report / log
		if method == "FireServer" or method == "InvokeServer" then
			if stealth.blockRemoteCall(self) then
				return nil
			end
			return old(self, ...)
		end

		-- anti-kick (o jogo a expulsar o LocalPlayer)
		if method == "Kick" and stealth.antiKick then
			local players = state.players
			local localPlayer = players and players.LocalPlayer
			if localPlayer ~= nil and self == localPlayer then
				return nil
			end
			return old(self, ...)
		end

		-- bloqueio de scans: quando o jogo procura a UI, nao a encontra
		if stealth.blockScans then
			local relevant = stealth.isProtected(self) or stealth.isGuiContainer(self)
			if relevant then
				local caller = stealth.isGameCaller()
				if caller == true or caller == nil then
					if method == "FindFirstChild" or method == "FindFirstChildOfClass" then
						local name = select(1, ...)
						if stealth.shouldHideName(name) then
							return nil
						end
					elseif method == "GetChildren" or method == "GetDescendants" then
						return stealth.filterInstances(old(self))
					end
				end
			end
		end

		return old(self, ...)
	end
end

--- Hook manual sobre a metatable partilhada das instances.
---
--- setreadonly(mt,false) -> rawset(mt, "__namecall", ...) -> setreadonly(mt,true)
---
--- A vantagem sobre hookmetamethod: nao existe nenhum wrapper visivel
--- para ferramentas que inspecionam a metatable, e o setreadonly impede
--- que o jogo reponha o handler.
local function installManualHook()
	local mt = sharedMetatable()
	if mt == nil then
		return false
	end

	local ok, old = pcall(rawget, mt, "__namecall")
	if not ok or type(old) ~= "function" then
		return false
	end

	-- o estado do hook vive num global (ver __NX_HOOK_STATE): e o que
	-- permite envolver o handler em newcclosure
	__NX_HOOK_STATE.namecall = old
	__NX_HOOK_STATE.getNameCallMethod = API.getnamecallmethod
	__NX_HOOK_STATE.players = Players

	local applied = pcall(function()
		if type(API.setreadonly) == "function" then
			API.setreadonly(mt, false)
		end
		rawset(mt, "__namecall", wrapStealth(makeHook()))
		if type(API.setreadonly) == "function" then
			API.setreadonly(mt, true)
		end
	end)

	return applied == true
end

--- Hook via hookmetamethod (fallback para metatables nao writable).
local function installHookmetamethod()
	if type(API.hookmetamethod) ~= "function" then
		return false
	end
	-- o handler anterior so e conhecido DEPOIS de instalar, por isso e
	-- procurado de forma preguicosa
	local previous = nil
	local applied = pcall(function()
		previous = API.hookmetamethod(game, "__namecall", wrapStealth(makeHook()))
	end)
	if not applied then
		return false
	end
	if type(previous) ~= "function" then
		local mt = sharedMetatable()
		if mt ~= nil then
			local ok, value = pcall(rawget, mt, "__namecall")
			if ok and type(value) == "function" then
				previous = value
			end
		end
	end

	__NX_HOOK_STATE.namecall = previous
	__NX_HOOK_STATE.getNameCallMethod = API.getnamecallmethod
	__NX_HOOK_STATE.players = Players

	return type(previous) == "function"
end

--- Instala o hook de __namecall (manual primeiro, hookmetamethod depois).
function Stealth.install()
	if Stealth.hooked then
		return Stealth.hookMethod ~= "none"
	end
	Stealth.hooked = true

	if installManualHook() then
		Stealth.hookMethod = "manual"
	elseif installHookmetamethod() then
		Stealth.hookMethod = "hookmetamethod"
	else
		Stealth.hookMethod = "none"
		return false
	end

	Stealth.report.hook = Stealth.hookMethod
	return true
end

--- Regista um handler de namecall (devolve um id para remover).
---
--- O id e estavel: remover um handler nao altera os ids dos outros.
function Stealth.onNameCall(handler)
	if type(handler) ~= "function" then
		return nil
	end
	handlerSeq = handlerSeq + 1
	Stealth.handlers[handlerSeq] = handler
	Stealth.handlerCount = Stealth.handlerCount + 1
	Stealth.handlerMax = handlerSeq
	return handlerSeq
end

function Stealth.offNameCall(id)
	if type(id) ~= "number" or Stealth.handlers[id] == nil then
		return false
	end
	Stealth.handlers[id] = nil
	Stealth.handlerCount = Stealth.handlerCount - 1
	return true
end

-- --------------------------------------------------------------- validacao

--- Reescreve as funcoes de validacao para devolverem sempre true.
---
--- "IsValid" e uma API de executor que alguns jogos usam para validar
--- objectos ("este jogador e valido?"). Devolvendo sempre true, o
--- anti-cheat deixa de nos tratar como um alvo invalido.
---
--- As MESMAS funcoes como metodo de instance (IsValid, IsAlive, ...)
--- sao interceptadas pelo hook de __namecall (ver state.validation).
function Stealth.installValidationSpoof()
	if not Stealth.validationSpoof then
		return false
	end

	local applied = false
	for _, name in ipairs(VALIDATION_GLOBALS) do
		local real = API[name]
		if real == nil then
			real = execGlobal(name)
		end
		if type(real) == "function" then
			local wrapper = function(...)
				return true
			end
			pcall(function()
				ENV[name] = wrapper
			end)
			pcall(function()
				rawset(_G, name, wrapper)
			end)
			applied = true
		end
	end

	Stealth.report.validation = applied
	return applied
end

-- --------------------------------------------------------------- anti-kick

--- Anula o Kick do LocalPlayer com hookfunction.
function Stealth.installAntiKick()
	if type(API.hookfunction) ~= "function" then
		return false
	end
	local localPlayer = Players and Players.LocalPlayer
	if localPlayer == nil then
		return false
	end
	local kick = safeProp(localPlayer, "Kick")
	if type(kick) ~= "function" then
		return false
	end
	local ok = pcall(function()
		API.hookfunction(kick, function() end)
	end)
	if ok then
		Stealth.report.antiKick = true
	end
	return ok == true
end

-- --------------------------------------------------------------- globais

--- Um ambiente limpo: delega no ambiente real, mas esconde os nomes
--- das APIs do executor.
local function cleanEnvironment(source, deep)
	if type(source) ~= "table" then
		return source
	end
	if deep then
		-- nivel 2: um ambiente novo, sem nada do ambiente real
		return setmetatable({}, {
			__index = function()
				return nil
			end,
			__newindex = function() end,
			__iter = function()
				return nil
			end,
		})
	end
	return setmetatable({}, {
		__index = function(_, key)
			for _, name in ipairs(HIDDEN_GLOBALS) do
				if name == key then
					return nil
				end
			end
			return source[key]
		end,
		__newindex = function(_, key, value)
			source[key] = value
		end,
		__iter = function(state)
			local key, value = next(source, state)
			while key ~= nil do
				local hidden = false
				for _, name in ipairs(HIDDEN_GLOBALS) do
					if name == key then
						hidden = true
						break
					end
				end
				if not hidden then
					return key, value
				end
				key, value = next(source, key)
			end
			return key, value
		end,
	})
end

--- Protege os globais do executor: o jogo recebe nil (ou um ambiente
--- limpo no caso do getfenv) e o nosso codigo continua a usar API.
function Stealth.protectGlobalEnvironment()
	if not Stealth.protectGlobals then
		return false
	end

	local applied = false

	for _, name in ipairs(HIDDEN_GLOBALS) do
		local real = API[name]
		if real == nil then
			real = execGlobal(name)
		end
		if real ~= nil then
			local guard
			if name == "getfenv" then
				-- O jogo recebe sempre um ambiente limpo. No nivel 2 (e
				-- acima) o ambiente e ainda mais fechado: nao delega
				-- no ambiente real, para que uma enumeracao de globals
				-- nao revele nada.
				guard = function(level)
					if Stealth.isGameCaller() == false then
						return real(level)
					end
					local source = real(level)
					local deep = type(level) == "number" and level >= 2
					return cleanEnvironment(source, deep)
				end
			else
				guard = function(...)
					if Stealth.isGameCaller() == false then
						if type(real) == "function" then
							return real(...)
						end
						return real
					end
					return nil
				end
			end
			pcall(function()
				ENV[name] = guard
			end)
			pcall(function()
				rawset(_G, name, guard)
			end)
			applied = true
		end
	end

	Stealth.report.globals = applied
	return applied
end

-- --------------------------------------------------------------- ligacoes

--- As ligacoes a auditar: onde um anti-cheat cliente costuma|escutar.
local function auditSignals()
	local signals = {}
	local localPlayer = Players and Players.LocalPlayer
	local playerGui = nil
	if localPlayer ~= nil then
		playerGui = safeProp(localPlayer, "PlayerGui")
	end

	local function add(signal)
		if signal ~= nil then
			signals[#signals + 1] = signal
		end
	end

	if playerGui ~= nil then
		add(safeProp(playerGui, "ChildAdded"))
		add(safeProp(playerGui, "ChildRemoved"))
	end
	local coreGui = getService("CoreGui")
	if coreGui ~= nil then
		add(safeProp(coreGui, "ChildAdded"))
	end
	if localPlayer ~= nil then
		add(safeProp(localPlayer, "ChildAdded"))
		add(safeProp(localPlayer, "CharacterAdded"))
	end
	if WorkspaceRaw ~= nil then
		add(safeProp(WorkspaceRaw, "ChildAdded"))
		add(safeProp(WorkspaceRaw, "DescendantAdded"))
	end
	if RunService ~= nil then
		add(safeProp(RunService, "RenderStepped"))
		add(safeProp(RunService, "Heartbeat"))
	end

	return signals
end

--- A ligacao pertence a um script de anti-cheat?
---
--- O nome vem de debug.info(fn, "s") (o chunk de origem) ou do Source da
--- ligacao. As ligacoes do proprio menu nunca sao desligadas.
function Stealth.isAntiCheatConnection(connection)
	if connection == nil then
		return false
	end

	local candidates = {}

	local source = safeProp(connection, "Source")
	if type(source) == "string" then
		candidates[#candidates + 1] = source
	end

	local fn = safeProp(connection, "Function")
	if type(fn) == "function" and type(debug) == "table" and type(debug.info) == "function" then
		local ok, chunkName = pcall(debug.info, fn, "s")
		if ok and type(chunkName) == "string" then
			candidates[#candidates + 1] = chunkName
		end
		local okName, fnName = pcall(debug.info, fn, "n")
		if okName and type(fnName) == "string" then
			candidates[#candidates + 1] = fnName
		end
	end

	for _, text in ipairs(candidates) do
		local lowered = lowerName(text)
		if lowered == nil then
			continue
		end
		-- nunca desligar as ligacoes do proprio menu
		if string.find(lowered, "nexus", 1, true) then
			return false
		end
		for _, token in ipairs(ANTICHEAT_TOKENS) do
			if string.find(lowered, token, 1, true) then
				return true
			end
		end
	end

	return false
end

--- Desliga as ligacoes de evento do anti-cheat.
---
--- Depende de getconnections(): nem todos os executores a tem. Sem ela,
--- a proteccao e apenas a de scans/report.
function Stealth.disableAntiCheatConnections()
	if not Stealth.disableConnections then
		return 0
	end
	if type(API.getconnections) ~= "function" then
		return 0
	end

	local disconnected = 0
	-- a mesma ligacao pode aparecer em mais do que um sinal: so e
	-- contada (e desligada) uma vez
	local seen = {}
	for _, signal in ipairs(auditSignals()) do
		local ok, list = pcall(API.getconnections, signal)
		if ok and type(list) == "table" then
			for _, connection in ipairs(list) do
				if seen[connection] == nil and Stealth.isAntiCheatConnection(connection) then
					seen[connection] = true
					local done = pcall(function()
						connection:Disconnect()
					end)
					if done then
						disconnected = disconnected + 1
					end
				end
			end
		end
	end

	Stealth.report.connections = disconnected
	return disconnected
end

-- =====================================================================
-- 8. REGISTO DE FEATURES
-- =====================================================================

-- (global: a interface (src/ui.lua) le-o para construir as abas)
Features = {}

Features.list = {}

function Features.register(spec)
	spec.id = spec.id or spec.label
	Features.list[spec.id] = spec
	return spec
end

--- Features de uma seccao, ordenadas.
function Features.forSection(tab, section)
	local out = {}
	for _, spec in pairs(Features.list) do
		if spec.tab == tab and spec.section == section then
			out[#out + 1] = spec
		end
	end
	table.sort(out, function(a, b)
		return (a.order or 0) < (b.order or 0)
	end)
	return out
end

-- --------------------------------------------------------------- movimento

--- Spoof de WalkSpeed / JumpPower: o anti-cheat le o valor ORIGINAL.
---
--- O valor real e escrito no Humanoid; o spoof so existe na leitura.
local movementConfig = {
	enabled = false,
	walkSpeed = 16,
	jumpPower = 50,
}

local humanoidState = nil
local humanoidCharacter = nil

--- Liga uma funcao a um sinal, sem rebentar se o sinal nao existir.
local function connectSignal(signal, callback)
	if signal == nil then
		return nil
	end
	local ok, connection = pcall(function()
		return signal:Connect(callback)
	end)
	if ok then
		return connection
	end
	return nil
end

--- O Humanoid do LocalPlayer (recalculado em cada respawn).
local function localHumanoid()
	local localPlayer = Players and Players.LocalPlayer
	if localPlayer == nil then
		return nil
	end
	local character = safeProp(localPlayer, "Character")
	if character == nil then
		humanoidState = nil
		humanoidCharacter = nil
		return nil
	end
	if character ~= humanoidCharacter then
		humanoidCharacter = character
		humanoidState = nil
	end
	if humanoidState == nil then
		humanoidState = safeCall(function()
			return character:FindFirstChildOfClass("Humanoid")
		end)
	end
	return humanoidState
end

--- Aplica os valores de movimento no Humanoid (com spoof).
local function applyMovement()
	if not movementConfig.enabled then
		return false
	end
	local humanoid = localHumanoid()
	if humanoid == nil then
		return false
	end
	Stealth.setProp(humanoid, "WalkSpeed", movementConfig.walkSpeed)
	Stealth.setProp(humanoid, "JumpPower", movementConfig.jumpPower)
	return true
end

function Runtime.setMovementEnabled(enabled)
	movementConfig.enabled = enabled == true
	local humanoid = localHumanoid()
	if humanoid == nil then
		return false
	end
	if movementConfig.enabled then
		applyMovement()
	else
		-- repoe os valores originais: o anti-cheat volta a ver o que
		-- via, e o motor volta ao normal
		Stealth.restoreProp(humanoid, "WalkSpeed")
		Stealth.restoreProp(humanoid, "JumpPower")
		Stealth.clearSpoof(humanoid)
	end
	return true
end

function Runtime.setWalkSpeed(value)
	movementConfig.walkSpeed = value
	if movementConfig.enabled then
		applyMovement()
	end
end

function Runtime.setJumpPower(value)
	movementConfig.jumpPower = value
	if movementConfig.enabled then
		applyMovement()
	end
end

function Runtime.getHumanoid()
	return localHumanoid()
end

-- =====================================================================
-- 10b. SETTINGS
--
-- Todas as preferencias do menu vivem aqui. Os toggles e os sliders
-- escrevem nesta tabela; a logica pesada (matematica de mira, ESP,
-- bullet drop) fica para depois, nos lugares marcados.
--
-- E um global do ambiente do script: o jogo nao o alcanca (cada script
-- tem o seu ambiente), e da para mexer nele a partir do executor.
-- =====================================================================

Settings = {
	-- ------------------------------------------------ COMBAT / Aimbot
	aimbot_smooth = true,
	aimbot_smoothness = 8,
	aimbot_fov = 120,
	aimbot_team_check = false,
	aimbot_target = "Nearest", -- "Nearest" | "Lowest Health"
	aimbot_prediction = false,
	aimbot_auto_shoot = false,
	aimbot_sticky = false,

	-- ----------------------------------------------- COMBAT / Silent Aim
	silent_aim = false,
	silent_aim_fov = 120,
	silent_aim_color = Color3.fromRGB(34, 197, 94),

	-- ------------------------------------------------ COMBAT / Gun Mods
	no_recoil = false,
	no_spread = false,
	no_bullet_drop = false,
	no_drag = false,
	instant_ads = false,
	zoom = 1,

	-- --------------------------------------------- VISUALS / Player ESP
	esp_box = false,
	esp_name = false,
	esp_distance = false,
	esp_health = false,
	esp_skeleton = false,
	esp_chams = false,
	esp_tracer = false,
	esp_viewline = false,
	esp_weapon = false,

	-- ----------------------------------------------- VISUALS / NPC ESP
	esp_npc = false,

	-- --------------------------------------------- VISUALS / Object ESP
	esp_loot = false,
	esp_crate = false,
	esp_extraction = false,

	-- ------------------------------------------ VISUALS / Environment
	fullbright = false,
	no_fog = false,
	no_grass = false,
	time_changer = 12,

	-- -------------------------------------- VISUALS / Custom Crosshair
	custom_crosshair = false,
	crosshair_rainbow = true,

	-- ------------------------------------------------- MISC / Player
	walk_speed = 16,
	jump_power = 50,
	anti_afk = false,

	-- ------------------------------------------------ MISC / Utility
	mod_detector = false,
	boss_info = false,
	off_screen_arrows = false,

	-- ------------------------------------------------ KEYBINDS (PC)
	key_aimbot = "Mouse2",
	key_esp = "E",
	key_silent_aim = "Q",
	key_menu = "End",
}

-- =====================================================================
-- 11. FEATURES (descricoes + ligacoes ao runtime)
-- =====================================================================

-- ---------------------------------------------------------------- COMBAT
--
-- As features sao declarativas: cada toggle/slider escreve na tabela
-- Settings. A logica pesada (matematica de mira, ESP, bullet drop)
-- fica para depois, nos pontos marcados.

-- Seccao Aimbot ------------------------------------------------------
Features.register({
	id = "aimbot_smooth",
	tab = "combat",
	section = "Aimbot",
	kind = "toggle",
	order = 1,
	label = "Aimbot Smooth",
	description = "Suaviza a movimento da mira",
	default = Settings.aimbot_smooth,
	onChange = function(value)
		Settings.aimbot_smooth = value
		-- [LOGICA AIMBOT AQUI]
	end,
})

Features.register({
	id = "aimbot_smoothness",
	tab = "combat",
	section = "Aimbot",
	kind = "slider",
	order = 2,
	label = "Smoothness",
	description = "Velocidade da interpolacao (maior = mais lento)",
	min = 1,
	max = 30,
	step = 1,
	default = Settings.aimbot_smoothness,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		Settings.aimbot_smoothness = value
		-- [LOGICA AIMBOT AQUI]
	end,
})

Features.register({
	id = "aimbot_fov",
	tab = "combat",
	section = "Aimbot",
	kind = "slider",
	order = 3,
	label = "FOV",
	description = "Raio de selecao de alvo (graus)",
	min = 30,
	max = 360,
	step = 5,
	default = Settings.aimbot_fov,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		Settings.aimbot_fov = value
		-- [LOGICA AIMBOT AQUI]
	end,
})

Features.register({
	id = "aimbot_team_check",
	tab = "combat",
	section = "Aimbot",
	kind = "toggle",
	order = 4,
	label = "Team Check",
	description = "Ignora quem e da mesma equipa",
	default = Settings.aimbot_team_check,
	onChange = function(value)
		Settings.aimbot_team_check = value
		-- [LOGICA AIMBOT AQUI]
	end,
})

Features.register({
	id = "aimbot_target",
	tab = "combat",
	section = "Aimbot",
	kind = "dropdown",
	order = 5,
	label = "Target Selection",
	description = "Como o alvo e escolhido",
	options = { "Nearest", "Lowest Health" },
	default = Settings.aimbot_target,
	onChange = function(value)
		Settings.aimbot_target = value
		-- [LOGICA AIMBOT AQUI]
	end,
})

Features.register({
	id = "aimbot_prediction",
	tab = "combat",
	section = "Aimbot",
	kind = "toggle",
	order = 6,
	label = "Prediction",
	description = "Antecipa o movimento do alvo (lead)",
	default = Settings.aimbot_prediction,
	onChange = function(value)
		Settings.aimbot_prediction = value
		-- [LOGICA AIMBOT AQUI]
	end,
})

Features.register({
	id = "aimbot_auto_shoot",
	tab = "combat",
	section = "Aimbot",
	kind = "toggle",
	order = 7,
	label = "Auto Shoot",
	description = "Dispara sozinho quando o alvo esta na mira",
	default = Settings.aimbot_auto_shoot,
	onChange = function(value)
		Settings.aimbot_auto_shoot = value
		-- [LOGICA AIMBOT AQUI]
	end,
})

Features.register({
	id = "aimbot_sticky",
	tab = "combat",
	section = "Aimbot",
	kind = "toggle",
	order = 8,
	label = "Sticky Aim",
	description = "Mantem o mesmo alvo ate ele sair do FOV",
	default = Settings.aimbot_sticky,
	onChange = function(value)
		Settings.aimbot_sticky = value
		-- [LOGICA AIMBOT AQUI]
	end,
})

-- Seccao Silent Aim --------------------------------------------------
Features.register({
	id = "silent_aim",
	tab = "combat",
	section = "Silent Aim",
	kind = "toggle",
	order = 1,
	label = "Silent Aim",
	description = "Mira assistida no Head do inimigo",
	default = Settings.silent_aim,
	onChange = function(value)
		Settings.silent_aim = value
		-- o runtime que ja existe continua a funcionar (reescreve o
		-- raycast para o Head do alvo); a logica nova entra aqui:
		Runtime.setSilentAim(value)
		-- [LOGICA SILENT AIM AQUI]
	end,
})

Features.register({
	id = "silent_aim_fov",
	tab = "combat",
	section = "Silent Aim",
	kind = "slider",
	order = 2,
	label = "Silent FOV",
	description = "Raio do silent aim (graus)",
	min = 30,
	max = 360,
	step = 5,
	default = Settings.silent_aim_fov,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		Settings.silent_aim_fov = value
		-- [LOGICA SILENT AIM AQUI]
	end,
})

Features.register({
	id = "silent_aim_color",
	tab = "combat",
	section = "Silent Aim",
	kind = "color",
	order = 3,
	label = "FOV Color",
	description = "Cor do circulo do FOV",
	default = Settings.silent_aim_color,
	onChange = function(value)
		Settings.silent_aim_color = value
		-- o circulo do FOV (fixo no centro, no telemóvel) segue a cor
		local circle = Combat.fovCircle
		if circle ~= nil then
			local stroke = circle:FindFirstChildOfClass("UIStroke")
			if stroke ~= nil then
				safeSet(stroke, "Color", value)
			end
		end
		-- [LOGICA SILENT AIM AQUI]
	end,
})

-- Seccao Gun Mods ----------------------------------------------------
Features.register({
	id = "no_recoil",
	tab = "combat",
	section = "Gun Mods",
	kind = "toggle",
	order = 1,
	label = "No Recoil",
	description = "Anula o recoio da arma",
	default = Settings.no_recoil,
	onChange = function(value)
		Settings.no_recoil = value
		-- [LOGICA GUN MODS AQUI]
	end,
})

Features.register({
	id = "no_spread",
	tab = "combat",
	section = "Gun Mods",
	kind = "toggle",
	order = 2,
	label = "No Spread",
	description = "Anula a dispersao do tiro",
	default = Settings.no_spread,
	onChange = function(value)
		Settings.no_spread = value
		-- [LOGICA GUN MODS AQUI]
	end,
})

Features.register({
	id = "no_bullet_drop",
	tab = "combat",
	section = "Gun Mods",
	kind = "toggle",
	order = 3,
	label = "No Bullet Drop",
	description = "A bala nao perde velocidade",
	default = Settings.no_bullet_drop,
	onChange = function(value)
		Settings.no_bullet_drop = value
		-- [LOGICA GUN MODS AQUI]
	end,
})

Features.register({
	id = "no_drag",
	tab = "combat",
	section = "Gun Mods",
	kind = "toggle",
	order = 4,
	label = "No Drag",
	description = "A bala nao e affected pela resistencia",
	default = Settings.no_drag,
	onChange = function(value)
		Settings.no_drag = value
		-- [LOGICA GUN MODS AQUI]
	end,
})

Features.register({
	id = "instant_ads",
	tab = "combat",
	section = "Gun Mods",
	kind = "toggle",
	order = 5,
	label = "Instant ADS",
	description = "Mira rapida ao olhar",
	default = Settings.instant_ads,
	onChange = function(value)
		Settings.instant_ads = value
		-- [LOGICA GUN MODS AQUI]
	end,
})

Features.register({
	id = "zoom",
	tab = "combat",
	section = "Gun Mods",
	kind = "slider",
	order = 6,
	label = "Zoom",
	description = "Multiplicador da mira",
	min = 1,
	max = 5,
	step = 0.5,
	default = Settings.zoom,
	format = function(v)
		return string.format("%.1fx", v)
	end,
	onChange = function(value)
		Settings.zoom = value
		-- [LOGICA GUN MODS AQUI]
	end,
})

-- ---------------------------------------------------------------- VISUALS

-- Seccao Player ESP --------------------------------------------------
Features.register({
	id = "esp_box",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 1,
	label = "Box",
	description = "Caixa a volta do inimigo",
	default = Settings.esp_box,
	onChange = function(value)
		Settings.esp_box = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_name",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 2,
	label = "Name",
	description = "Nome do jogador",
	default = Settings.esp_name,
	onChange = function(value)
		Settings.esp_name = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_distance",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 3,
	label = "Distance",
	description = "Distancia ao alvo",
	default = Settings.esp_distance,
	onChange = function(value)
		Settings.esp_distance = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_health",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 4,
	label = "Health",
	description = "Barra de vida",
	default = Settings.esp_health,
	onChange = function(value)
		Settings.esp_health = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_skeleton",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 5,
	label = "Skeleton",
	description = "Esqueleto do jogador",
	default = Settings.esp_skeleton,
	onChange = function(value)
		Settings.esp_skeleton = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_chams",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 6,
	label = "Chams",
	description = "Highlight no inimigo",
	default = Settings.esp_chams,
	onChange = function(value)
		Settings.esp_chams = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_tracer",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 7,
	label = "Tracer",
	description = "Linha ate ao inimigo",
	default = Settings.esp_tracer,
	onChange = function(value)
		Settings.esp_tracer = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_viewline",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 8,
	label = "Viewline",
	description = "Linha de visao do inimigo",
	default = Settings.esp_viewline,
	onChange = function(value)
		Settings.esp_viewline = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_weapon",
	tab = "visuals",
	section = "Player ESP",
	kind = "toggle",
	order = 9,
	label = "Weapon ESP",
	description = "Nome da arma do inimigo",
	default = Settings.esp_weapon,
	onChange = function(value)
		Settings.esp_weapon = value
		-- [LOGICA ESP AQUI]
	end,
})

-- Seccao NPC ESP -----------------------------------------------------
Features.register({
	id = "esp_npc",
	tab = "visuals",
	section = "NPC ESP",
	kind = "toggle",
	order = 1,
	label = "NPC ESP",
	description = "Marca NPCs e inimigos controlados por IA",
	default = Settings.esp_npc,
	onChange = function(value)
		Settings.esp_npc = value
		-- [LOGICA ESP AQUI]
	end,
})

-- Seccao Object ESP --------------------------------------------------
Features.register({
	id = "esp_loot",
	tab = "visuals",
	section = "Object ESP",
	kind = "toggle",
	order = 1,
	label = "Loot",
	description = "Marca o loot no chao",
	default = Settings.esp_loot,
	onChange = function(value)
		Settings.esp_loot = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_crate",
	tab = "visuals",
	section = "Object ESP",
	kind = "toggle",
	order = 2,
	label = "Crate",
	description = "Marca as caixas",
	default = Settings.esp_crate,
	onChange = function(value)
		Settings.esp_crate = value
		-- [LOGICA ESP AQUI]
	end,
})

Features.register({
	id = "esp_extraction",
	tab = "visuals",
	section = "Object ESP",
	kind = "toggle",
	order = 3,
	label = "Extraction",
	description = "Marca os pontos de extracao",
	default = Settings.esp_extraction,
	onChange = function(value)
		Settings.esp_extraction = value
		-- [LOGICA ESP AQUI]
	end,
})

-- Seccao Environment -------------------------------------------------
Features.register({
	id = "fullbright",
	tab = "visuals",
	section = "Environment",
	kind = "toggle",
	order = 1,
	label = "Fullbright",
	description = "Remove as sombras",
	default = Settings.fullbright,
	onChange = function(value)
		Settings.fullbright = value
		-- [LOGICA ENVIRONMENT AQUI]
	end,
})

Features.register({
	id = "no_fog",
	tab = "visuals",
	section = "Environment",
	kind = "toggle",
	order = 2,
	label = "No Fog",
	description = "Remove o nevoeiro",
	default = Settings.no_fog,
	onChange = function(value)
		Settings.no_fog = value
		-- [LOGICA ENVIRONMENT AQUI]
	end,
})

Features.register({
	id = "time_changer",
	tab = "visuals",
	section = "Environment",
	kind = "slider",
	order = 3,
	label = "Time Changer",
	description = "Hora do dia (0-24)",
	min = 0,
	max = 24,
	step = 1,
	default = Settings.time_changer,
	format = function(v)
		return string.format("%02d:00", v)
	end,
	onChange = function(value)
		Settings.time_changer = value
		-- [LOGICA ENVIRONMENT AQUI]
	end,
})

Features.register({
	id = "no_grass",
	tab = "visuals",
	section = "Environment",
	kind = "toggle",
	order = 4,
	label = "No Grass",
	description = "Remove a vegetacao",
	default = Settings.no_grass,
	onChange = function(value)
		Settings.no_grass = value
		-- [LOGICA ENVIRONMENT AQUI]
	end,
})

-- Seccao Custom Crosshair --------------------------------------------
Features.register({
	id = "custom_crosshair",
	tab = "visuals",
	section = "Custom Crosshair",
	kind = "toggle",
	order = 1,
	label = "Custom Crosshair",
	description = "Mira customizada (arco-iris)",
	default = Settings.custom_crosshair,
	onChange = function(value)
		Settings.custom_crosshair = value
		-- [LOGICA CROSSHAIR AQUI]
	end,
})

-- ---------------------------------------------------------------- MISC

-- Seccao Player ------------------------------------------------------
Features.register({
	id = "walk_speed",
	tab = "misc",
	section = "Player",
	kind = "slider",
	order = 1,
	label = "WalkSpeed",
	description = "Velocidade de caminhada",
	min = 16,
	max = 150,
	step = 1,
	default = Settings.walk_speed,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		Settings.walk_speed = value
		-- com o spoof ligado, o anti-cheat ve o valor original
		Runtime.setWalkSpeed(value)
		Runtime.setMovementEnabled(value ~= 16)
		-- [LOGICA MOVIMENTO AQUI]
	end,
})

Features.register({
	id = "jump_power",
	tab = "misc",
	section = "Player",
	kind = "slider",
	order = 2,
	label = "JumpPower",
	description = "Altura do salto",
	min = 50,
	max = 200,
	step = 5,
	default = Settings.jump_power,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		Settings.jump_power = value
		Runtime.setJumpPower(value)
		Runtime.setMovementEnabled(value ~= 50)
		-- [LOGICA MOVIMENTO AQUI]
	end,
})

Features.register({
	id = "anti_afk",
	tab = "misc",
	section = "Player",
	kind = "toggle",
	order = 3,
	label = "Anti-AFK",
	description = "Evita ser kicked por inatividade",
	default = Settings.anti_afk,
	onChange = function(value)
		Settings.anti_afk = value
		-- [LOGICA ANTI-AFK AQUI]
	end,
})

-- Seccao Utility -----------------------------------------------------
Features.register({
	id = "mod_detector",
	tab = "misc",
	section = "Utility",
	kind = "toggle",
	order = 1,
	label = "Cheater/Mod Detector",
	description = "Procura outros menus no jogo",
	default = Settings.mod_detector,
	onChange = function(value)
		Settings.mod_detector = value
		-- [LOGICA DETECTOR AQUI]
	end,
})

Features.register({
	id = "boss_info",
	tab = "misc",
	section = "Utility",
	kind = "toggle",
	order = 2,
	label = "Boss Info",
	description = "Painel flutuante com a vida do boss",
	default = Settings.boss_info,
	onChange = function(value)
		Settings.boss_info = value
		-- [LOGICA BOSS INFO AQUI]
	end,
})

Features.register({
	id = "off_screen_arrows",
	tab = "misc",
	section = "Utility",
	kind = "toggle",
	order = 3,
	label = "Off-screen Arrows",
	description = "Setas para os inimigos fora do ecra",
	default = Settings.off_screen_arrows,
	onChange = function(value)
		Settings.off_screen_arrows = value
		-- [LOGICA OOF AQUI]
	end,
})

-- Seccao Config ------------------------------------------------------
Features.register({
	id = "config_save",
	tab = "misc",
	section = "Config",
	kind = "button",
	order = 1,
	label = "Save Config",
	icon = "copy",
	onClick = function()
		-- [LOGICA SAVE CONFIG AQUI]
		Notify.show("Config guardada", "ok")
	end,
})

Features.register({
	id = "config_load",
	tab = "misc",
	section = "Config",
	kind = "button",
	order = 2,
	label = "Load Config",
	icon = "refresh",
	onClick = function()
		-- [LOGICA LOAD CONFIG AQUI]
		Notify.show("Config carregada", "ok")
	end,
})

Features.register({
	id = "config_unload",
	tab = "misc",
	section = "Config",
	kind = "button",
	order = 3,
	label = "Unload",
	icon = "close",
	variant = "danger",
	onClick = function()
		-- descarrega a interface: destroi a ScreenGui (e o hook deixa
		-- de ver a UI, porque o container ja nao existe)
		local gui = Window.instance and Window.instance.root
		if gui ~= nil and safeProp(gui, "Parent") ~= nil then
			safeCall(function()
				gui:Destroy()
			end)
		end
		-- [LOGICA UNLOAD AQUI]
	end,
})

-- Seccao Protection --------------------------------------------------
-- O nucleo seguro: anti-kick e bloqueio de remotes.
Features.register({
	id = "protect_kick",
	tab = "misc",
	section = "Protection",
	kind = "toggle",
	order = 1,
	label = "Anti-Kick",
	description = "Anula o Kick do LocalPlayer",
	default = true,
	onChange = function(value)
		Stealth.antiKick = value == true
		if value then
			Stealth.installAntiKick()
		end
	end,
})

Features.register({
	id = "protect_report",
	tab = "misc",
	section = "Protection",
	kind = "toggle",
	order = 2,
	label = "Block Report",
	description = "Bloqueia remotes de report/log",
	default = true,
	onChange = function(value)
		Stealth.blockReports = value == true
	end,
})

Features.register({
	id = "ui_scale",
	tab = "misc",
	section = "Config",
	kind = "slider",
	order = 4,
	label = "UI Scale",
	description = "Escala da interface",
	min = 0.6,
	max = 1.15,
	step = 0.05,
	default = 1,
	format = function(v)
		return string.format("%.2fx", v)
	end,
	onChange = function(value)
		local menu = Window.instance
		if menu ~= nil then
			menu.setScale(value)
		end
	end,
})

-- ---------------------------------------------------------------- KEYBINDS
--
-- So no PC: no telemóvel nao ha teclado.
Features.register({
	id = "key_aimbot",
	tab = "keybinds",
	section = "Hotkeys",
	kind = "keybind",
	order = 1,
	label = "Aimbot Key",
	description = "Tecla do aimbot",
	default = Settings.key_aimbot,
	onChange = function(value)
		Settings.key_aimbot = value
		-- [LOGICA KEYBINDS AQUI]
	end,
})

Features.register({
	id = "key_esp",
	tab = "keybinds",
	section = "Hotkeys",
	kind = "keybind",
	order = 2,
	label = "ESP Key",
	description = "Tecla do ESP",
	default = Settings.key_esp,
	onChange = function(value)
		Settings.key_esp = value
		-- [LOGICA KEYBINDS AQUI]
	end,
})

Features.register({
	id = "key_silent_aim",
	tab = "keybinds",
	section = "Hotkeys",
	kind = "keybind",
	order = 3,
	label = "Silent Aim Key",
	description = "Tecla do silent aim",
	default = Settings.key_silent_aim,
	onChange = function(value)
		Settings.key_silent_aim = value
		-- [LOGICA KEYBINDS AQUI]
	end,
})

Features.register({
	id = "key_menu",
	tab = "keybinds",
	section = "Hotkeys",
	kind = "keybind",
	order = 4,
	label = "Menu Key",
	description = "Tecla que abre e fecha o menu",
	default = Settings.key_menu,
	onChange = function(value)
		Settings.key_menu = value
		-- [LOGICA KEYBINDS AQUI]
	end,
})

-- =====================================================================
-- 12. BOOT
-- =====================================================================

--- Arranca o NexusHub.
--- @return table {gui, menu, hud, stealth}
function Nexus.boot()
	-- 1) a proteccao primeiro: enquanto a UI nao existe, o anti-cheat
	-- nao encontra nada para procurar
	Stealth.install()
	Stealth.installAntiKick()
	Stealth.installValidationSpoof()
	Stealth.protectGlobalEnvironment()

	-- 2) a UI num container protegido
	local screenGui, hudSource = Hud.create("NexusHub")
	Stealth.hide(screenGui)
	if safeProp(screenGui, "Parent") then
		Stealth.protectContainer(safeProp(screenGui, "Parent"))
	end

	Notify.attach(screenGui)

	local menu = Window.create(screenGui, {
		title = "NEXUSHUB",
		subtitle = "EXECUTOR",
	})

	-- 2b) o FOV Circle (so no telemóvel): e desenhado pelo modulo de
	-- combate e fica fixo no centro do ecra
	if Window.IS_MOBILE then
		menu.fovCircle = Combat.createFovCircle(screenGui)
	end

	-- 3) ligacoes das abas
	for id, entry in pairs(menu.tabButtons) do
		entry.button.MouseButton1Click:Connect(function()
			menu.switchTo(id)
		end)
	end

	-- 4) features que precisam do runtime pronto
	Runtime.setSilentAim(false)
	Runtime.setAimbot(false)
	Runtime.setHitbox(false)
	Runtime.setESP(false)
	Runtime.setFullbright(false)
	Runtime.setNoFog(false)

	-- 5) ao respawnar, o Humanoid e novo: os valores com spoof tem de
	-- ser aplicados de novo
	local localPlayer = Players and safeProp(Players, "LocalPlayer")
	if localPlayer ~= nil then
		connectSignal(safeProp(localPlayer, "CharacterAdded"), function()
			applyMovement()
		end)
	end

	-- 6) limpeza das ligacoes do anti-cheat (depois da UI existir)
	Stealth.disableAntiCheatConnections()

	return {
		gui = screenGui,
		menu = menu,
		hud = hudSource,
		stealth = Stealth,
		features = Features,
		runtime = Runtime,
	}
end

-- arranque automatico: quando o script e colado no executor, o menu
-- aparece sem ninguem ter de chamar nada.
Nexus.instance = Nexus.boot()

return Nexus.instance
