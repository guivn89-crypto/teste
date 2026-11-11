--[[
    src/features/protect.lua
    Camada de bypass: hook global de __namecall, bloqueio de scans da UI,
    anti-kick e bloqueio de remotes de report/ban.

    O hook e instalado uma unica vez e serve todos os modulos: o combat
    regista um handler para Raycast/FindPartOnRayWithIgnoreList e a UI
    regista os seus containers para que um scan por nome nao os encontre.

    Convencao de checkcaller(): nao e igual em todos os executores. Uns
    devolvem true quando a chamada vem do jogo, outros devolvem false.
    GAME_CALLER_IS_TRUE fixa a convencao usada aqui; trocar o valor e uma
    linha se o executor usar a convencao oposta.
]]

local Compat = require("src/ui/compat")
local Features = require("src/features/registry")

local Protect = {}

Protect.enabled = true
Protect.blockScans = true
Protect.antiKick = true
Protect.blockReports = true

Protect.GAME_CALLER_IS_TRUE = false

Protect.hiddenInstances = setmetatable({}, { __mode = "k" })
Protect.protectedContainers = setmetatable({}, { __mode = "k" })
Protect.handlers = {}

Protect.hooked = false
Protect.old = nil

-- nomes que um anti-cheat procura dentro de containers de GUI
Protect.blockedNames = {
	ESP = true,
	Esp = true,
	ESPBox = true,
	Silent = true,
	SilentAim = true,
	MenuHyzerlx = true,
	Hyzerlx = true,
	Hx = true,
}

-- fragmentos: o anti-cheat procura por prefixo, nao por nome exacto
Protect.scanTokens = {
	"esp",
	"silent",
	"menu",
	"hyzerlx",
	"hitbox",
	"aimbot",
	"exploit",
	"drawing",
	"silentaim",
}

-- fragmentos de nome de remote que recebem report/ban do anti-cheat
Protect.reportNames = {
	"report",
	"anticheat",
	"anti_cheat",
	"ban",
	"flag",
	"cheat",
	"exploit",
}

-- a referencia crua e a clonada: o `self` que chega ao hook e sempre a
-- instancia real, por isso a comparacao nao pode ser por identidade
local PlayersRaw = Compat.getService("Players")
local Players = Compat.cloneRef(PlayersRaw)

-- ------------------------------------------------------------------ utils

local function lowerName(instance)
	if instance == nil then
		return ""
	end
	local name = rawget(instance, "Name")
	if type(name) ~= "string" then
		local ok, value = pcall(function()
			return instance.Name
		end)
		name = ok and value or nil
	end
	if type(name) ~= "string" then
		return ""
	end
	return string.lower(name)
end

--- A chamada actual vem do codigo do jogo (e nao do proprio exploit)?
--- nil quando o executor nao expoe checkcaller().
---
--- A polaridade nao e a mesma em todos os executores, por isso
--- GAME_CALLER_IS_TRUE a fixa. Em Synapse e Delta checkcaller() devolve
--- false quando quem chama e o jogo.
function Protect.isGameCaller()
	local ok, result = pcall(function()
		return checkcaller()
	end)
	if not ok or type(result) ~= "boolean" then
		return nil
	end
	if Protect.GAME_CALLER_IS_TRUE then
		return result
	end
	return not result
end

--- A chamada actual vem do proprio menu (e nao do jogo)?
--- Usado para isolar handlers: as chamadas internas do menu nao devem ser
--- reescritas pelo silent aim.
function Protect.isSelfCaller()
	local caller = Protect.isGameCaller()
	if caller == nil then
		return false
	end
	return not caller
end

--- Um scan so interessa quando o alvo e um dos nossos containers.
function Protect.isProtected(instance)
	if instance == nil then
		return false
	end
	return Protect.protectedContainers[instance] == true
end

--- O container e um dos sites onde o jogo procura GUIs?
function Protect.isGuiContainer(instance)
	if instance == nil then
		return false
	end
	if Protect.isProtected(instance) then
		return true
	end
	local name = lowerName(instance)
	return name == "coregui" or name == "playergui" or name == "corescriptgui"
end

--- O nome procurado esta na lista negra?
--- O scan do anti-cheat procura por prefixo ("ESP", "Silent", "Menu") e
--- nao por nome exacto, por isso a regra e por fragmento.
function Protect.shouldHideName(name)
	if type(name) ~= "string" or name == "" then
		return false
	end
	if Protect.blockedNames[name] then
		return true
	end
	-- prefixo nosso (pasta da camara, highlights, tags)
	if string.sub(name, 1, 2) == "Hx" then
		return true
	end
	local lower = string.lower(name)
	for _, token in ipairs(Protect.scanTokens) do
		if string.find(lower, token, 1, true) then
			return true
		end
	end
	return false
end

--- O remote e de report/ban?
function Protect.isReportRemote(instance)
	local name = lowerName(instance)
	if name == "" then
		return false
	end
	for _, token in ipairs(Protect.reportNames) do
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

--- Trava as tabelas estaticas contra leitura/escrita pelo jogo.
function Protect.lockState()
	Compat.setReadOnly(Protect.blockedNames, true)
	Compat.setReadOnly(Protect.scanTokens, true)
	Compat.setReadOnly(Protect.reportNames, true)
end

-- ------------------------------------------------------------------- hook

local function dispatchScan(self, method, args)
	if not Protect.blockScans then
		return false
	end

	-- FindFirstChild por nome: o bloqueio e incondicional. O nosso codigo
	-- nunca procura estes nomes (usa Head, HumanoidRootPart, Torso...), por
	-- isso nao ha colateral. E funciona em qualquer executor, porque nao
	-- depende da polaridade do checkcaller().
	if method == "FindFirstChild" or method == "FindFirstChildOfClass" then
		return Protect.shouldHideName(args[1])
	end

	-- GetChildren/GetDescendants: nao ha nome para filtrar, por isso
	-- decide-se pela natureza do container.
	if method == "GetChildren" or method == "GetDescendants" then
		-- container do proprio menu: esvaziamos, e o que o spec pede
		if Protect.isProtected(self) then
			return true
		end
		-- CoreGui/PlayerGui: devolvemos a lista sem os nossos objectos
		if Protect.isGuiContainer(self) then
			return "filter"
		end
		return false
	end

	return false
end

local function dispatchRemote(self, method)
	if not Protect.blockReports then
		return false
	end
	if method ~= "FireServer" and method ~= "InvokeServer" then
		return false
	end
	return Protect.isReportRemote(self)
end

local function dispatchKick(self, method)
	if not Protect.antiKick then
		return false
	end
	if method ~= "Kick" then
		return false
	end
	local localPlayer = PlayersRaw and PlayersRaw.LocalPlayer
	if localPlayer == nil then
		return false
	end
	return self == localPlayer or self == (Players and Players.LocalPlayer)
end

--- Instala o hook global de __namecall.
function Protect.install()
	if Protect.hooked then
		return true
	end

	-- setreadonly antes do hook
	Protect.lockState()

	local ok = pcall(function()
		local old
		old = hookmetamethod(game, "__namecall", function(self, ...)
			local method = getnamecallmethod()
			if method == nil then
				return old(self, ...)
			end

			local args = table.pack(...)

			-- handlers registados pelo combat (silent aim)
			for index = 1, #Protect.handlers do
				local handler = Protect.handlers[index]
				local handled, newArgs = handler(self, method, args)
				if handled then
					return old(self, table.unpack(newArgs, 1, args.n))
				end
			end

			if Protect.enabled then
				local scan = dispatchScan(self, method, args)
				if scan == true then
					-- container do menu: esvaziado, sem nada a devolver
					if method == "GetChildren" or method == "GetDescendants" then
						return {}
					end
					return nil
				end
				if scan == "filter" then
					-- CoreGui/PlayerGui: devolvemos a lista sem os nossos
					if method == "GetChildren" or method == "GetDescendants" then
						return Protect.filterInstances(old(self, ...))
					end
				end
				if dispatchRemote(self, method) then
					return nil
				end
				if dispatchKick(self, method) then
					return nil
				end
			end

			return old(self, ...)
		end)
		Protect.old = old
	end)

	if not ok then
		return false
	end

	-- setreadonly depois do hook
	Protect.lockState()

	Protect.hooked = true
	return true
end

--- Regista um handler de namecall. fn(self, method, args) -> handled, newArgs
--- Devolve um id que pode ser passado a Protect.offNameCall.
function Protect.onNameCall(handler)
	table.insert(Protect.handlers, handler)
	return #Protect.handlers
end

--- Remove um handler registado.
function Protect.offNameCall(id)
	local handler = Protect.handlers[id]
	if handler == nil then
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

--- Anula o Kick do LocalPlayer.
function Protect.installAntiKick()
	if oldKick ~= nil then
		return true
	end
	local ok = pcall(function()
		local kick = PlayersRaw.LocalPlayer.Kick
		oldKick = hookfunction(kick, function() end)
	end)
	return ok == true
end

--- Repoe o Kick original.
function Protect.restoreAntiKick()
	if oldKick == nil then
		return false
	end
	pcall(function()
		hookfunction(oldKick, oldKick)
	end)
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

return Protect
