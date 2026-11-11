--[[
    Menu-hyzerlx :: bundle auto-gerado (nao editar a mao)
    Build: bash tools/build.sh

    Conteudo: todos os modulos de src/ embutidos como fontes Luau.
    O main.lua compila cada modulo como fabrica e injeta o resolver local,
    por isso este ficheiro corre sem filesystem, sem HTTP e sem assets
    externos.

    Cola directamente num executor (Delta, Synapse, Fluxus, Codex) ou
    executa num Script do Roblox Studio.
]]

local __MENU_HYZERLX_SOURCES = {}
__MENU_HYZERLX_SOURCES["src/util/anim.lua"] = [==[
--[[
    src/util/anim.lua
    Camada de animação: TweenService com easings do tema e suporte a
    "reduce motion" (usado nas Settings).

    Modulo singleton (sem .new).
]]

local TweenService = game:GetService("TweenService")

local Anim = {}

Anim.enabled = true
Anim.speed = 1

local EASE = {
	back = Enum.EasingStyle.Back,
	sine = Enum.EasingStyle.Sine,
	quad = Enum.EasingStyle.Quad,
	quart = Enum.EasingStyle.Quart,
	expo = Enum.EasingStyle.Exponential,
	elastic = Enum.EasingStyle.Elastic,
}

local DIRECTION = {
	out = Enum.EasingDirection.Out,
	["in"] = Enum.EasingDirection.In,
	["inout"] = Enum.EasingDirection.InOut,
}

--- Define se as animações correm (Reduce Motion nas Settings).
function Anim.setEnabled(enabled)
	Anim.enabled = enabled == true
end

--- Multiplicador global de velocidade (0.5 .. 2).
function Anim.setSpeed(multiplier)
	local m = tonumber(multiplier) or 1
	if m < 0.25 then
		m = 0.25
	elseif m > 3 then
		m = 3
	end
	Anim.speed = m
end

--- Normaliza uma duração pela velocidade global.
function Anim.duration(seconds)
	return (tonumber(seconds) or 0.2) * Anim.speed
end

--- Cria e executa um tween.
--- @param instance Instance
--- @param seconds number
--- @param properties table
--- @param style string|Enum.EasingStyle opcional ("back", "sine", ...)
--- @param direction string|Enum.EasingDirection opcional ("out", "in", "inout")
function Anim.tween(instance, seconds, properties, style, direction)
	if not instance then
		return nil
	end
	if not Anim.enabled then
		for key, value in pairs(properties or {}) do
			pcall(function()
				instance[key] = value
			end)
		end
		return nil
	end
	local easingStyle = EASE[style] or style or EASE.back
	local easingDirection = DIRECTION[direction] or direction or DIRECTION.out
	local info = TweenInfo.new(Anim.duration(seconds), easingStyle, easingDirection)
	local tween = TweenService:Create(instance, info, properties)
	tween:Play()
	return tween
end

--- Tween com easing Back (entrada elástica).
function Anim.back(instance, seconds, properties, direction)
	return Anim.tween(instance, seconds, properties, EASE.back, direction or DIRECTION.out)
end

--- Tween com easing Sine (movimento suave, sem overshoot).
function Anim.sine(instance, seconds, properties, direction)
	return Anim.tween(instance, seconds, properties, EASE.sine, direction or DIRECTION.out)
end

--- Fade de opacidade de um GuiObject (BackgroundTransparency / TextTransparency).
function Anim.fade(instance, seconds, to, style, direction)
	if not instance then
		return nil
	end
	local properties = {}
	if instance:IsA("TextLabel") or instance:IsA("TextButton") then
		properties.TextTransparency = to
	end
	if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		properties.ImageTransparency = to
	end
	if instance:IsA("Frame") or instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("ImageLabel") then
		if instance.BackgroundTransparency ~= nil then
			properties.BackgroundTransparency = to
		end
	end
	return Anim.tween(instance, seconds, properties, style or EASE.sine, direction or DIRECTION.out)
end

--- Aplica propriedades imediatamente, sem animação.
function Anim.snap(instance, properties)
	if not instance then
		return
	end
	for key, value in pairs(properties or {}) do
		pcall(function()
			instance[key] = value
		end)
	end
end

--- Espera com task.wait (compatível com Mobile/PC).
function Anim.wait(seconds)
	task.wait(Anim.duration(seconds))
end

return Anim

]==]
__MENU_HYZERLX_SOURCES["src/util/state.lua"] = [==[
--[[
    src/util/state.lua
    Estado global do menu: valores de toggles/sliders + listeners.

    Modulo singleton (sem .new). Use:
        local State = require(...)
        State.set("esp", true)
        State.on("esp", function(value) ... end)
]]

local State = {}

State.values = {}
State.listeners = {}
State.order = {}

local function key(entry)
	return entry.key
end

--- Regista uma chave com valor inicial.
function State.register(k, defaultValue)
	if State.values[k] == nil then
		State.values[k] = defaultValue
		State.order[#State.order + 1] = k
	end
	return State.values[k]
end

--- Lê o valor de uma chave (nil se não registada).
function State.get(k)
	return State.values[k]
end

--- Escreve o valor e notifica os listeners da chave.
function State.set(k, value)
	if State.values[k] == value then
		return value
	end
	State.values[k] = value
	local listeners = State.listeners[k]
	if listeners then
		for i = 1, #listeners do
			listeners[i](value, k)
		end
	end
	return value
end

--- Alterna booleano e devolve o novo valor.
function State.toggle(k)
	local nextValue = not State.values[k]
	State.set(k, nextValue)
	return nextValue
end

--- Subscreve mudanças de uma chave. Devolve função de cancelamento.
function State.on(k, fn)
	if not State.listeners[k] then
		State.listeners[k] = {}
	end
	local listeners = State.listeners[k]
	listeners[#listeners + 1] = fn
	return function()
		for i = #listeners, 1, -1 do
			if listeners[i] == fn then
				table.remove(listeners, i)
				return
			end
		end
	end
end

--- Notifica todos os listeners de uma chave (após alteração externa).
function State.emit(k)
	local listeners = State.listeners[k]
	if listeners then
		local value = State.values[k]
		for i = 1, #listeners do
			listeners[i](value, k)
		end
	end
end

--- Snapshot de todos os valores (ordenado de registo).
function State.snapshot()
	local out = {}
	for i = 1, #State.order do
		local k = State.order[i]
		out[k] = State.values[k]
	end
	return out
end

--- Aplica um snapshot, notificando cada chave alterada.
function State.apply(snapshot)
	if type(snapshot) ~= "table" then
		return
	end
	for k, v in pairs(snapshot) do
		State.set(k, v)
	end
end

--- Limpa listeners (usado no unload).
function State.clear()
	State.listeners = {}
end

return State

]==]
__MENU_HYZERLX_SOURCES["src/ui/theme.lua"] = [==[
--[[
    src/ui/theme.lua
    Tokens visuais do Menu-hyzerlx: cor, tipografia, metricas, spacing.

    Em Roblox nao existe backdrop-filter. O glassmorphism aqui e construido
    com camadas nativas: Frame translucido + UICorner + UIStroke + UIGradient
    (sheen no topo) + aurora animada em UIGradient. Sem assets externos.
]]

local Theme = {}

Theme.colors = {
	-- fundos
	bg = Color3.fromRGB(6, 4, 10),
	bgDeep = Color3.fromRGB(3, 2, 6),
	panel = Color3.fromRGB(17, 12, 28),
	panelSoft = Color3.fromRGB(24, 18, 38),

	-- vidro
	glass = Color3.fromRGB(24, 17, 40),
	glassLight = Color3.fromRGB(38, 28, 60),
	glassStroke = Color3.fromRGB(120, 86, 190),

	-- acentos
	violet = Color3.fromRGB(168, 85, 247),
	violetBright = Color3.fromRGB(196, 132, 252),
	violetDeep = Color3.fromRGB(88, 28, 135),
	pink = Color3.fromRGB(236, 72, 153),
	pinkBright = Color3.fromRGB(244, 114, 182),
	cyan = Color3.fromRGB(56, 189, 248),

	-- texto
	text = Color3.fromRGB(237, 235, 245),
	textDim = Color3.fromRGB(159, 151, 180),
	textFaint = Color3.fromRGB(110, 100, 128),

	-- estado
	ok = Color3.fromRGB(52, 211, 153),
	warn = Color3.fromRGB(251, 191, 36),
	danger = Color3.fromRGB(244, 63, 94),
}

Theme.metrics = {
	windowW = 980,
	windowH = 600,
	chromeH = 46,
	sidebarW = 212,
	contentPad = 22,
	rowH = 42,
	controlH = 44,
	radiusLg = 16,
	radiusMd = 12,
	radiusSm = 8,
	stroke = 1,
}

Theme.spacing = {
	xs = 4,
	sm = 8,
	md = 14,
	lg = 22,
	xl = 34,
}

Theme.font = {
	family = "rbxasset://fonts/families/Inter.json",
}

-- Pesos da fonte, por nome de chave. A resolucao da enum e feita em runtime
-- porque o nome da enum mudou entre versoes do Roblox e os executors
-- mobile nem sempre expem a mesma:
--   - Roblox actual (2025+): Enum.FontWeight + Font.new(family, weight)
--   - Roblox anterior:        Enum.FontFaceWeight + FontFace.new(family, weight)
-- Nenhuma das duas e garantida, por isso tentamos ambas e caimos no
-- Enum.Font, que existe em todas as versoes.
local FONT_WEIGHTS = {
	regular = { "Regular", "regular" },
	medium = { "Medium", "medium" },
	semibold = { "SemiBold", "semibold" },
	bold = { "Bold", "bold" },
}

-- Ordem de tentativa das enums de peso.
local WEIGHT_ENUMS = { "FontWeight", "FontFaceWeight" }

-- Ordem de tentativa dos construtores de fonte.
local FONT_CONSTRUCTORS = { "Font", "FontFace" }

-- Fallback final: Enum.Font. GothamSemibold nao existe no Enum.Font do
-- Roblox (o membro similar e SourceSansSemibold), por isso ha varias
-- alternativas por peso.
local FALLBACK_FONTS = {
	regular = { "Gotham", "SourceSans" },
	medium = { "GothamMedium", "SourceSans" },
	semibold = { "SourceSansSemibold", "GothamBold" },
	bold = { "GothamBold", "GothamBlack" },
}

local fontCache = {}

--- Le um global do ambiente onde o modulo corre.
--- Os executors injectam Font/FontFace no ambiente do script, nao na tabela
--- partilhada _G, por isso _G e so o plano B.
local function scriptGlobal(name)
	local ok, env = pcall(function()
		local getfenvFn = rawget(_G, "getfenv") or getfenv
		if type(getfenvFn) ~= "function" then
			return nil
		end
		return getfenvFn(1)
	end)
	if ok and type(env) == "table" then
		local value = env[name]
		if value ~= nil then
			return value
		end
	end
	return rawget(_G, name)
end

--- Le um membro de uma tabela de enum sem rebentar.
--- Enums do Roblox lancam erro ao ler um membro inexistente, e executors
--- mobile podem expor enums parciais.
local function safeEnumMember(enumTable, member)
	if enumTable == nil then
		return nil
	end
	local ok, value = pcall(function()
		return enumTable[member]
	end)
	if ok then
		return value
	end
	return nil
end

--- Devolve a primeira enum de peso disponivel, com os seus membros.
local function resolveWeightEnum()
	for _, enumName in ipairs(WEIGHT_ENUMS) do
		local ok, enumTable = pcall(function()
			return Enum[enumName]
		end)
		if ok and enumTable ~= nil then
			local members = {}
			for key, names in pairs(FONT_WEIGHTS) do
				for _, name in ipairs(names) do
					local value = safeEnumMember(enumTable, name)
					if value ~= nil then
						members[key] = value
						break
					end
				end
			end
			if members.regular ~= nil then
				return members
			end
		end
	end
	return nil
end

--- Devolve o Enum.Font correspondente ao peso, ou nil.
local function resolveFallbackFont(weight)
	local members = FALLBACK_FONTS[weight] or FALLBACK_FONTS.regular
	local ok, fontEnum = pcall(function()
		return Enum.Font
	end)
	if not ok or fontEnum == nil then
		return nil
	end
	for _, member in ipairs(members) do
		local value = safeEnumMember(fontEnum, member)
		if value ~= nil then
			return value
		end
	end
	return nil
end

--- Devolve uma fonte (Inter) com fallback para Enum.Font.
---
--- Se o executor nao suportar FontFace/Font, ou a familia Inter nao existir,
--- devolve o Enum.Font correspondente. Nunca lanca: qualquer erro na
--- construcao da fonte e apanhado e cai no fallback.
function Theme.getFont(weight)
	local key = weight or "regular"
	if fontCache[key] ~= nil then
		return fontCache[key]
	end

	local face = nil
	local weights = resolveWeightEnum()
	if weights ~= nil and weights[key] ~= nil then
		for _, constructorName in ipairs(FONT_CONSTRUCTORS) do
			local ok, made = pcall(function()
				local constructor = scriptGlobal(constructorName)
				if constructor == nil then
					return nil
				end
				return constructor.new(Theme.font.family, weights[key])
			end)
			if ok and made ~= nil then
				face = made
				break
			end
		end
	end

	if face == nil then
		face = resolveFallbackFont(key)
	end

	fontCache[key] = face
	return face
end

--- Membros de Enum.Font por peso (util para compatibilidade).
Theme.fallbackFont = {
	regular = resolveFallbackFont("regular"),
	medium = resolveFallbackFont("medium"),
	semibold = resolveFallbackFont("semibold"),
	bold = resolveFallbackFont("bold"),
}

--- Sequencia de cor para aurora/gradientes do menu.
function Theme.aurora()
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, Theme.colors.violetDeep),
		ColorSequenceKeypoint.new(0.45, Theme.colors.violet),
		ColorSequenceKeypoint.new(0.72, Theme.colors.pink),
		ColorSequenceKeypoint.new(1, Theme.colors.violetDeep),
	})
end

--- Sequencia de cor para a barra de acento (violeta -> rosa).
function Theme.accentBar()
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, Theme.colors.violetBright),
		ColorSequenceKeypoint.new(0.55, Theme.colors.violet),
		ColorSequenceKeypoint.new(1, Theme.colors.pink),
	})
end

return Theme

]==]
__MENU_HYZERLX_SOURCES["src/ui/compat.lua"] = [==[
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

--- Detecta nome/versao do executor em execucao.
--- @return table {name, version, source}
function Compat.detect()
	local name = safeCall(function()
		return identifyexecutor()
	end)
	if type(name) == "string" and #name > 0 then
		return { name = name, version = "executor", source = "identifyexecutor" }
	end

	if safeCall(function()
		return getgenv ~= nil
	end) then
		-- getgenv existe em quase todos; refinar com outros probes
	end

	if safeCall(function()
		return syn ~= nil
	end) then
		return { name = "Synapse X", version = "unknown", source = "syn" }
	end
	if safeCall(function()
		return fluxus ~= nil
	end) then
		return { name = "Fluxus", version = "unknown", source = "fluxus" }
	end
	if safeCall(function()
		return delta ~= nil
	end) then
		return { name = "Delta", version = "unknown", source = "delta" }
	end
	if safeCall(function()
		return wrapy ~= nil
	end) then
		return { name = "Wrapy", version = "unknown", source = "wrapy" }
	end
	if safeCall(function()
		return krnl ~= nil
	end) then
		return { name = "KRNL", version = "unknown", source = "krnl" }
	end
	if safeCall(function()
		return codex ~= nil
	end) then
		return { name = "Codex", version = "unknown", source = "codex" }
	end
	if safeCall(function()
		return solara ~= nil
	end) then
		return { name = "Solara", version = "unknown", source = "solara" }
	end
	if safeCall(function()
		return hydrogen ~= nil
	end) then
		return { name = "Hydrogen", version = "unknown", source = "hydrogen" }
	end
	if safeCall(function()
		return arceus ~= nil
	end) then
		return { name = "Arceus", version = "unknown", source = "arceus" }
	end
	if safeCall(function()
		return script ~= nil and script.Parent == nil
	end) then
		return { name = "Studio", version = "studio", source = "studio" }
	end
	return { name = "Unknown", version = "unknown", source = "none" }
end

--- O executor tem gethui()?
function Compat.hasGetHui()
	return safeCall(function()
		return type(gethui) == "function"
	end) == true
end

--- O executor tem readfile()?
function Compat.hasReadFile()
	return safeCall(function()
		return type(readfile) == "function"
	end) == true
end

--- O executor tem loadstring()?
function Compat.hasLoadString()
	return safeCall(function()
		return type(loadstring) == "function"
	end) == true
end

--- O executor tem setclipboard()?
function Compat.hasSetClipboard()
	return safeCall(function()
		return type(setclipboard) == "function"
	end) == true
end

--- O executor tem cloneref()? Protege a referencia contra substituicao
--- feita pelo jogo (o cliente deixa de controlar o servico).
function Compat.hasCloneRef()
	return safeCall(function()
		return type(cloneref) == "function"
	end) == true
end

--- Devolve uma referencia clonada do servico. Sem cloneref (Studio, testes)
--- devolve a referencia original.
function Compat.cloneRef(instance)
	if instance == nil then
		return nil
	end
	if not Compat.hasCloneRef() then
		return instance
	end
	local ok, cloned = pcall(cloneref, instance)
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
	local ok = safeCall(function()
		setreadonly(tbl, readonly == true)
	end)
	return ok == true
end

--- O executor tem a Drawing API (ESP 2D)?
function Compat.hasDrawing()
	return safeCall(function()
		return type(Drawing) == "table" and type(Drawing.new) == "function"
	end) == true
end

--- Existe alguma API de executor? Usado para distinguir Studio de executor.
function Compat.isStudio()
	return not Compat.hasGetHui()
		and not Compat.hasCloneRef()
		and not Compat.hasDrawing()
		and not safeCall(function()
			return type(hookmetamethod) == "function"
		end)
end

--- Nome aleatorio opaco para containers (evita que um scan por nome acerte).
function Compat.randomName(prefix)
	local suffix = ""
	for _ = 1, 6 do
		suffix = suffix .. string.char(string.byte("abcdefghijklmnopqrstuvwxyz0123456789", math.random(1, 36)))
	end
	return (prefix or "Hx") .. suffix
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

--- Copia texto para a area de transferencia (com fallback).
function Compat.copyToClipboard(text)
	local ok = safeCall(function()
		setclipboard(tostring(text))
	end)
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
			return gethui()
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

]==]
__MENU_HYZERLX_SOURCES["src/ui/icons.lua"] = [==[
--[[
    src/ui/icons.lua
    Icones vetoriais desenhados com primitivas Roblox (Frame + UICorner + UIStroke).

    Por que nao SVG/PNG: executores nao carregam assets externos de forma
    confiavel, e Roblox nao tem SVG. Desenhar com primitivas funciona em
    qualquer executor, mobile ou PC, sem download e sem cache.

    Cada icone devolve um Frame com Size fixo e filhos centrados.
]]

local Theme = require("src/ui/theme")

local Icons = {}

local S = 18 -- tamanho base do canvas de cada icone

local function newCanvas(parent, size)
	local frame = Instance.new("Frame")
	frame.Name = "Icon"
	frame.Size = UDim2.fromOffset(size, size)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function rect(parent, x, y, w, h, color, rotation, radius)
	local frame = Instance.new("Frame")
	frame.Position = UDim2.fromOffset(x, y)
	frame.Size = UDim2.fromOffset(w, h)
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.Rotation = rotation or 0
	frame.AnchorPoint = Vector2.new(0, 0)
	frame.Parent = parent
	if radius then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, radius)
		corner.Parent = frame
	end
	return frame
end

local function circle(parent, x, y, d, color)
	local frame = rect(parent, x, y, d, d, color, 0, d / 2)
	return frame
end

local function ring(parent, x, y, d, color, thickness)
	local frame = rect(parent, x, y, d, d, color, 0, d / 2)
	frame.BackgroundTransparency = 1
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness or 1.5
	stroke.Transparency = 0.1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	return frame
end

local function line(parent, x, y, len, color, thickness, rotation)
	return rect(parent, x, y, len, thickness or 1.6, color, rotation or 0, (thickness or 1.6) / 2)
end

local function lineCentered(parent, cx, cy, len, color, thickness, rotation)
	local t = thickness or 1.6
	local x = cx - (len / 2)
	local y = cy - (t / 2)
	return rect(parent, x, y, len, t, color, rotation or 0, t / 2)
end

--- Desenha o icone pedido dentro de `parent`.
--- @param parent Instance
--- @param name string
--- @param color Color3
--- @param size number opcional, default 18
function Icons.draw(parent, name, color, size)
	size = size or S
	local canvas = newCanvas(parent, size)
	local k = size / S -- fator de escala
	local c = color or Theme.colors.violetBright

	local function R(x, y, w, h, col, rot, rad)
		return rect(canvas, x * k, y * k, w * k, h * k, col or c, rot, rad and rad * k or nil)
	end

	local function C(x, y, d, col)
		return circle(canvas, x * k, y * k, d * k, col or c)
	end

	local function RG(x, y, d, col, th)
		return ring(canvas, x * k, y * k, d * k, col or c, (th or 1.5) * k)
	end

	local function L(cx, cy, len, col, th, rot)
		return lineCentered(canvas, cx * k, cy * k, len * k, col or c, (th or 1.6) * k, rot)
	end

	if name == "grid" then
		R(1, 1, 7, 7, c, 0, 1.5)
		R(10, 1, 7, 7, c, 0, 1.5)
		R(1, 10, 7, 7, c, 0, 1.5)
		R(10, 10, 7, 7, c, 0, 1.5)
	elseif name == "eye" then
		RG(0, 3.5, 18, c, 1.4)
		C(6.5, 6.5, 5, c)
	elseif name == "gear" then
		RG(2.5, 2.5, 13, c, 1.4)
		for i = 0, 5 do
			local angle = i * 60
			local rad = math.rad(angle)
			local cx = 9 + math.cos(rad) * 8.2
			local cy = 9 + math.sin(rad) * 8.2
			L(cx, cy, 4.4, c, 1.8, angle)
		end
		C(7.4, 7.4, 3.2, c)
	elseif name == "spark" then
		L(9, 9, 14, c, 1.6, 0)
		L(9, 9, 14, c, 1.6, 45)
		L(9, 9, 14, c, 1.6, 90)
		L(9, 9, 14, c, 1.6, 135)
	elseif name == "bolt" then
		R(8.2, 0.5, 3.4, 8.5, c, 18, 1)
		R(6.6, 8.5, 3.4, 8.5, c, 18, 1)
	elseif name == "skull" then
		RG(2, 2, 14, c, 1.4)
		C(5.6, 7.2, 2.6, c)
		C(9.8, 7.2, 2.6, c)
		R(6.6, 12.4, 4.8, 3.2, c, 0, 1)
	elseif name == "crosshair" then
		RG(4, 4, 10, c, 1.4)
		L(9, 0.5, 18, c, 1.5, 0)
		L(9, 0.5, 18, c, 1.5, 90)
	elseif name == "sun" then
		RG(4, 4, 10, c, 1.4)
		L(9, 0.6, 18, c, 1.4, 0)
		L(9, 0.6, 18, c, 1.4, 45)
		L(9, 0.6, 18, c, 1.4, 90)
		L(9, 0.6, 18, c, 1.4, 135)
	elseif name == "power" then
		RG(2.5, 2.5, 13, c, 1.5)
		L(9, 2, 9, c, 1.8, 90)
	elseif name == "link" then
		RG(0, 5, 9, c, 1.5)
		RG(9, 5, 9, c, 1.5)
	elseif name == "chevron" then
		L(9, 9, 10, c, 1.7, 45)
		L(9, 9, 10, c, 1.7, 135)
	elseif name == "close" then
		L(9, 9, 12, c, 1.8, 45)
		L(9, 9, 12, c, 1.8, 135)
	elseif name == "copy" then
		R(3, 3, 9, 9, c, 0, 2)
		R(7, 7, 9, 9, c, 0, 2)
	elseif name == "refresh" then
		RG(2, 2, 14, c, 1.6)
		R(12, 0.5, 6, 6, c, 45, 1)
	elseif name == "users" then
		C(3, 4, 6, c)
		RG(1.5, 11, 9, c, 1.4)
		C(10, 5, 5, c)
		RG(9, 11.5, 7.5, c, 1.4)
	elseif name == "moon" then
		C(3, 3, 12, c)
		local mask = circle(canvas, 7 * k, 1 * k, 11 * k, Theme.colors.panel)
		mask.BackgroundTransparency = 1
		mask.BorderSizePixel = 0
	elseif name == "target" then
		RG(2, 2, 14, c, 1.5)
		C(7, 7, 4, c)
	elseif name == "layers" then
		L(9, 9, 13, c, 1.6, 0)
		L(9, 5, 13, c, 1.6, 60)
		L(9, 13, 13, c, 1.6, 120)
	else
		R(2, 2, 14, 14, c, 0, 3)
	end

	return canvas
end

return Icons

]==]
__MENU_HYZERLX_SOURCES["src/ui/widgets.lua"] = [==[
--[[
    src/ui/widgets.lua
    Componentes reutilizaveis: Toggle, Slider, Button, Tile, Section, Row.

    Todos funcionam com mouse e touch (Roblox translates touch em click nos
    GuiObjects quando Activate=true). Sliders e drag usam InputObject
    (MouseButton1 e Touch) para funcionar em mobile.
]]

local Theme = require("src/ui/theme")
local Anim = require("src/util/anim")
local Icons = require("src/ui/icons")
local State = require("src/util/state")

local Widgets = {}

local UIS = game:GetService("UserInputService")

local function round(parent, radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
	return corner
end

local function stroke(parent, color, thickness, transparency)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1
	s.Transparency = transparency == nil and 0.55 or transparency
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function label(parent, text, size, color, weight, xAlign)
	local t = Instance.new("TextLabel")
	t.Name = "Label"
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Font = Theme.getFont(weight or "medium")
	t.Text = text
	t.TextSize = size or 13
	t.TextColor3 = color or Theme.colors.text
	t.TextXAlignment = xAlign or Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Center
	t.TextTruncate = Enum.TextTruncate.AtEnd
	t.Parent = parent
	return t
end

--- Cria um texto com auto-wrap desactivado.
function Widgets.text(parent, text, size, color, weight, xAlign, yAlign)
	local t = label(parent, text, size, color, weight, xAlign)
	t.TextYAlignment = yAlign or Enum.TextYAlignment.Center
	return t
end

--- Painel de vidro: fundo translucido, cantos, bordo e sheen superior.
function Widgets.glass(parent, opts)
	opts = opts or {}
	local frame = Instance.new("Frame")
	frame.Name = opts.name or "Glass"
	frame.Size = opts.size or UDim2.fromScale(1, 0)
	frame.Position = opts.position or UDim2.fromScale(0, 0)
	frame.BackgroundColor3 = opts.color or Theme.colors.glass
	frame.BackgroundTransparency = opts.transparency or 0.45
	frame.BorderSizePixel = 0
	frame.Parent = parent
	round(frame, opts.radius or Theme.metrics.radiusMd)
	stroke(frame, opts.strokeColor or Theme.colors.glassStroke, opts.strokeThickness or Theme.metrics.stroke, opts.strokeTransparency or 0.35)

	if opts.sheen ~= false then
		local sheen = Instance.new("Frame")
		sheen.Name = "Sheen"
		sheen.Size = UDim2.new(1, 0, 0, 22)
		sheen.BackgroundTransparency = 0.9
		sheen.BorderSizePixel = 0
		sheen.Parent = frame
		round(sheen, opts.radius or Theme.metrics.radiusMd)
		local grad = Instance.new("UIGradient")
		grad.Color = ColorSequence.new(Theme.colors.violetBright, Theme.colors.pink)
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.78),
			NumberSequenceKeypoint.new(1, 1),
		})
		grad.Parent = sheen
	end

	return frame
end

--- Toggle (interruptor). Devolve a table com .setValue e .frame.
--- @param opts {label, description, default, onChange, key}
function Widgets.toggle(parent, opts)
	opts = opts or {}
	local key = opts.key or opts.label

	local row = Instance.new("Frame")
	row.Name = "Toggle"
	row.Size = UDim2.new(1, 0, 0, opts.height or Theme.metrics.rowH)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local textCol = Instance.new("Frame")
	textCol.Size = UDim2.new(1, -62, 1, 0)
	textCol.BackgroundTransparency = 1
	textCol.Parent = row

	local title = Widgets.text(textCol, opts.label or "", 13.5, Theme.colors.text, "medium")
	title.Size = UDim2.new(1, 0, 0, 20)
	title.Position = UDim2.fromScale(0, 0)

	local desc = Widgets.text(textCol, opts.description or "", 11, Theme.colors.textDim, "regular")
	desc.Size = UDim2.new(1, 0, 0, 16)
	desc.Position = UDim2.fromOffset(0, 18)
	desc.Visible = opts.description ~= nil

	-- switch
	local track = Instance.new("TextButton")
	track.Name = "Switch"
	track.AutoButtonColor = false
	track.Text = ""
	track.Size = UDim2.fromOffset(42, 23)
	track.Position = UDim2.new(1, -42, 0.5, -11.5)
	track.BackgroundColor3 = Theme.colors.glassLight
	track.BackgroundTransparency = 0.15
	track.BorderSizePixel = 0
	track.Parent = row
	round(track, 12)

	local trackStroke = stroke(track, Theme.colors.glassStroke, 1, 0.5)

	local knob = Instance.new("Frame")
	knob.Name = "Knob"
	knob.Size = UDim2.fromOffset(17, 17)
	knob.Position = UDim2.fromOffset(3, 3)
	knob.BackgroundColor3 = Theme.colors.textDim
	knob.BorderSizePixel = 0
	knob.Parent = track
	round(knob, 9)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Theme.colors.violet
	fill.BackgroundTransparency = 1
	fill.BorderSizePixel = 0
	fill.Parent = track
	round(fill, 12)

	local gradient = Instance.new("UIGradient")
	gradient.Color = Theme.accentBar()
	gradient.Parent = fill

	local value = false
	if opts.default ~= nil then
		value = opts.default
		State.register(key, value)
	elseif State.get(key) ~= nil then
		value = State.get(key)
	end

	local api = { frame = row, track = track, knob = knob }

	local function apply(v, instant)
		value = v and true or false
		State.set(key, value)
		if instant then
			Anim.snap(knob, { Position = UDim2.fromOffset(value and 22 or 3, 3) })
			Anim.snap(knob, { BackgroundColor3 = value and Theme.colors.text or Theme.colors.textDim })
			Anim.snap(fill, { BackgroundTransparency = value and 0 or 1 })
			Anim.snap(trackStroke, { Color = value and Theme.colors.violetBright or Theme.colors.glassStroke })
		else
			Anim.tween(knob, 0.24, {
				Position = UDim2.fromOffset(value and 22 or 3, 3),
				BackgroundColor3 = value and Theme.colors.text or Theme.colors.textDim,
			}, "back")
			Anim.tween(fill, 0.24, { BackgroundTransparency = value and 0 or 1 }, "sine")
			Anim.tween(trackStroke, 0.24, {
				Color = value and Theme.colors.violetBright or Theme.colors.glassStroke,
				Transparency = value and 0.2 or 0.5,
			}, "sine")
		end
	end

	api.setValue = apply

	track.MouseButton1Click:Connect(function()
		apply(not value)
		if opts.onChange then
			opts.onChange(value)
		end
	end)

	apply(value, true)
	return api
end

--- Slider horizontal.
--- @param opts {label, description, min, max, step, default, format, onChange, key}
function Widgets.slider(parent, opts)
	opts = opts or {}
	local key = opts.key or opts.label
	local min = opts.min or 0
	local max = opts.max or 100
	local step = opts.step or 1

	local row = Instance.new("Frame")
	row.Name = "Slider"
	row.Size = UDim2.new(1, 0, 0, opts.height or 56)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local title = Widgets.text(row, opts.label or "", 13, Theme.colors.text, "medium")
	title.Size = UDim2.new(0.6, 0, 0, 18)
	title.Position = UDim2.fromScale(0, 0)

	local valueLabel = Widgets.text(row, "", 12, Theme.colors.violetBright, "semibold", Enum.TextXAlignment.Right)
	valueLabel.Size = UDim2.new(0.4, 0, 0, 18)
	valueLabel.Position = UDim2.fromScale(0, 0)

	local desc = Widgets.text(row, opts.description or "", 10.5, Theme.colors.textFaint, "regular")
	desc.Size = UDim2.new(1, 0, 0, 14)
	desc.Position = UDim2.fromOffset(0, 18)
	desc.Visible = opts.description ~= nil

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Size = UDim2.new(1, 0, 0, 6)
	track.Position = UDim2.new(0, 0, 0, opts.description and 38 or 28)
	track.BackgroundColor3 = Theme.colors.glassLight
	track.BackgroundTransparency = 0.25
	track.BorderSizePixel = 0
	track.Parent = row
	round(track, 3)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0.5, 1)
	fill.BackgroundColor3 = Theme.colors.violet
	fill.BackgroundTransparency = 0
	fill.BorderSizePixel = 0
	fill.Parent = track
	round(fill, 3)

	local grad = Instance.new("UIGradient")
	grad.Color = Theme.accentBar()
	grad.Parent = fill

	local thumb = Instance.new("Frame")
	thumb.Name = "Thumb"
	thumb.Size = UDim2.fromOffset(15, 15)
	thumb.AnchorPoint = Vector2.new(0.5, 0.5)
	thumb.Position = UDim2.fromScale(0.5, 0.5)
	thumb.BackgroundColor3 = Theme.colors.text
	thumb.BorderSizePixel = 0
	thumb.Parent = track
	round(thumb, 8)

	local thumbStroke = stroke(thumb, Theme.colors.violetBright, 2, 0.25)

	local value = opts.default or min
	if State.get(key) ~= nil then
		value = State.get(key)
	end

	local function format(v)
		if opts.format then
			return tostring(opts.format(v))
		end
		if v >= 1000 then
			return string.format("%.1fk", v / 1000)
		end
		return string.format("%d", v)
	end

	local function render(v, instant)
		local ratio = (v - min) / (max - min)
		ratio = math.clamp(ratio, 0, 1)
		valueLabel.Text = format(v)
		if instant then
			Anim.snap(fill, { Size = UDim2.fromScale(ratio, 1) })
			Anim.snap(thumb, { Position = UDim2.fromScale(ratio, 0.5) })
		else
			Anim.tween(fill, 0.18, { Size = UDim2.fromScale(ratio, 1) }, "sine")
			Anim.tween(thumb, 0.18, { Position = UDim2.fromScale(ratio, 0.5) }, "back")
		end
	end

	local function commit(v)
		local stepped = min + math.floor((v - min) / step + 0.5) * step
		stepped = math.clamp(stepped, min, max)
		value = stepped
		State.set(key, value)
		render(value, false)
		if opts.onChange then
			opts.onChange(value)
		end
	end

	local dragging = false

	local function fromPointer(x)
		local left = track.AbsolutePosition.X
		local width = track.AbsoluteSize.X
		if width <= 0 then
			return value
		end
		local ratio = math.clamp((x - left) / width, 0, 1)
		return min + ratio * (max - min)
	end

	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			commit(fromPointer(input.Position.X))
		end
	end)

	UIS.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			commit(fromPointer(input.Position.X))
		end
	end)

	UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)

	render(value, true)
	return { frame = row, setValue = function(v)
		commit(v)
	end }
end

--- Botao rectangular com icon e texto.
--- @param opts {label, icon, variant ("primary"|"ghost"|"danger"), onClick}
function Widgets.button(parent, opts)
	opts = opts or {}
	local variant = opts.variant or "ghost"

	local button = Instance.new("TextButton")
	button.Name = "Button"
	button.AutoButtonColor = false
	button.Text = ""
	button.Size = opts.size or UDim2.new(1, 0, 0, opts.height or Theme.metrics.controlH)
	button.BackgroundColor3 = variant == "primary" and Theme.colors.violetDeep
		or (variant == "danger" and Theme.colors.danger or Theme.colors.glassLight)
	button.BackgroundTransparency = variant == "primary" and 0.15 or 0.25
	button.BorderSizePixel = 0
	button.Parent = parent
	round(button, Theme.metrics.radiusMd)

	local btnStroke = stroke(button, variant == "primary" and Theme.colors.violetBright
		or (variant == "danger" and Theme.colors.danger or Theme.colors.glassStroke),
		1, variant == "primary" and 0.2 or 0.5)

	if variant == "primary" then
		local grad = Instance.new("UIGradient")
		grad.Color = Theme.accentBar()
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1),
			NumberSequenceKeypoint.new(1, 0.45),
		})
		grad.Parent = button
	end

	local text = Widgets.text(button, opts.label or "", 13, Theme.colors.text, "semibold")
	text.Size = UDim2.new(1, -46, 1, 0)
	text.Position = UDim2.fromOffset(40, 0)
	if not opts.icon then
		text.Size = UDim2.new(1, 0, 1, 0)
		text.Position = UDim2.fromOffset(0, 0)
		text.TextXAlignment = Enum.TextXAlignment.Center
	end

	if opts.icon then
		local holder = Instance.new("Frame")
		holder.Size = UDim2.fromOffset(20, 20)
		holder.Position = UDim2.fromOffset(12, 0.5)
		holder.AnchorPoint = Vector2.new(0, 0.5)
		holder.BackgroundTransparency = 1
		holder.Parent = button
		Icons.draw(holder, opts.icon, Theme.colors.violetBright, 18)
	end

	button.MouseEnter:Connect(function()
		Anim.tween(button, 0.16, { BackgroundTransparency = variant == "primary" and 0.05 or 0.12 }, "sine")
		Anim.tween(btnStroke, 0.16, { Transparency = 0.15 }, "sine")
	end)
	button.MouseLeave:Connect(function()
		Anim.tween(button, 0.16, { BackgroundTransparency = variant == "primary" and 0.15 or 0.25 }, "sine")
		Anim.tween(btnStroke, 0.16, { Transparency = variant == "primary" and 0.2 or 0.5 }, "sine")
	end)

	button.MouseButton1Click:Connect(function()
		if opts.onClick then
			opts.onClick()
		end
	end)

	return button
end

--- Tile compacto com icone, titulo e subtitulo.
function Widgets.tile(parent, opts)
	opts = opts or {}
	local tile = Instance.new("TextButton")
	tile.Name = "Tile"
	tile.AutoButtonColor = false
	tile.Text = ""
	tile.Size = UDim2.new(1, 0, 0, opts.height or 58)
	tile.BackgroundColor3 = Theme.colors.glassLight
	tile.BackgroundTransparency = 0.35
	tile.BorderSizePixel = 0
	tile.Parent = parent
	round(tile, Theme.metrics.radiusMd)
	stroke(tile, Theme.colors.glassStroke, 1, 0.5)

	local iconHolder = Instance.new("Frame")
	iconHolder.Size = UDim2.fromOffset(32, 32)
	iconHolder.Position = UDim2.fromOffset(12, 0.5)
	iconHolder.AnchorPoint = Vector2.new(0, 0.5)
	iconHolder.BackgroundTransparency = 1
	iconHolder.Parent = tile
	Icons.draw(iconHolder, opts.icon or "spark", Theme.colors.violetBright, 18)

	local title = Widgets.text(tile, opts.label or "", 13, Theme.colors.text, "semibold")
	title.Size = UDim2.new(1, -58, 0, 20)
	title.Position = UDim2.fromOffset(52, 0)

	local sub = Widgets.text(tile, opts.sub or "", 9.5, Theme.colors.textFaint, "medium")
	sub.Size = UDim2.new(1, -58, 0, 16)
	sub.Position = UDim2.fromOffset(52, 0)
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.TextColor3 = opts.subColor or Theme.colors.textFaint

	if opts.onClick then
		tile.MouseButton1Click:Connect(function()
			opts.onClick()
		end)
	end

	return tile
end

--- Cabecalho de seccao.
function Widgets.section(parent, title, subtitle)
	local holder = Instance.new("Frame")
	holder.Size = UDim2.new(1, 0, 0, subtitle and 38 or 26)
	holder.BackgroundTransparency = 1
	holder.Parent = parent

	local t = Widgets.text(holder, string.upper(title or ""), 10.5, Theme.colors.textFaint, "semibold")
	t.Size = UDim2.new(1, 0, 0, 16)
	t.Position = UDim2.fromScale(0, 0)

	if subtitle then
		local s = Widgets.text(holder, subtitle, 11, Theme.colors.textDim, "regular")
		s.Size = UDim2.new(1, 0, 0, 18)
		s.Position = UDim2.fromScale(0, 0)
	end

	return holder
end

return Widgets

]==]
__MENU_HYZERLX_SOURCES["src/ui/notify.lua"] = [==[
--[[
    src/ui/notify.lua
    Toasts: mensagens temporárias no canto inferior do menu.
]]

local Theme = require("src/ui/theme")
local Anim = require("src/util/anim")

local Notify = {}

local host = nil

--- Cria o contentor de toasts (filho do ecrã, acima do menu).
function Notify.attach(parent)
	if host then
		return host
	end
	host = Instance.new("Frame")
	host.Name = "Toasts"
	host.AnchorPoint = Vector2.new(1, 1)
	host.Position = UDim2.new(1, -24, 1, -24)
	host.Size = UDim2.fromOffset(320, 300)
	host.BackgroundTransparency = 1
	host.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.Padding = UDim.new(0, 10)
	layout.Parent = host

	return host
end

--- Mostra um toast. `kind` = "info" | "ok" | "warn" | "error".
function Notify.show(text, kind)
	if not host then
		return
	end
	kind = kind or "info"

	local color = Theme.colors.violetBright
	if kind == "ok" then
		color = Theme.colors.ok
	elseif kind == "warn" then
		color = Theme.colors.warn
	elseif kind == "error" then
		color = Theme.colors.danger
	end

	local toast = Instance.new("Frame")
	toast.Name = "Toast"
	toast.Size = UDim2.new(1, 0, 0, 46)
	toast.BackgroundColor3 = Theme.colors.glass
	toast.BackgroundTransparency = 0.25
	toast.BorderSizePixel = 0
	toast.LayoutOrder = -os.clock()
	toast.Parent = host

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, Theme.metrics.radiusMd)
	corner.Parent = toast

	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 1
	stroke.Transparency = 0.35
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = toast

	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromOffset(3, 22)
	bar.Position = UDim2.fromOffset(12, 12)
	bar.BackgroundColor3 = color
	bar.BorderSizePixel = 0
	bar.Parent = toast
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 2)
	barCorner.Parent = bar

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, -40, 1, 0)
	label.Position = UDim2.fromOffset(28, 0)
	label.Font = Theme.getFont("medium")
	label.Text = tostring(text)
	label.TextSize = 12.5
	label.TextColor3 = Theme.colors.text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = toast

	toast.GroupTransparency = 1
	Anim.tween(toast, 0.26, { GroupTransparency = 0 }, "back")

	task.delay(2.6, function()
		Anim.tween(toast, 0.22, { GroupTransparency = 1 }, "sine")
		task.delay(0.25, function()
			toast:Destroy()
		end)
	end)

	return toast
end

--- Remove o contentor de toasts.
function Notify.detach()
	if host then
		host:Destroy()
		host = nil
	end
end

return Notify

]==]
__MENU_HYZERLX_SOURCES["src/ui/window.lua"] = [==[
--[[
    src/ui/window.lua
    Shell do menu: janela flutuante, barra lateral com 4 abas, area de conteudo,
    transicao entre abas, drag universal (mouse + touch), UIScale dinamico e
    botao flutuante de toggle.

    Sem CSS: tudo com Frames, UICorner, UIStroke, UIGradient e CanvasGroup.
]]

local Theme = require("src/ui/theme")
local Anim = require("src/util/anim")
local Widgets = require("src/ui/widgets")
local Icons = require("src/ui/icons")

local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local Window = {}

Window.TABS = {
	{ id = "main", label = "Main", icon = "grid" },
	{ id = "visuals", label = "Visuals", icon = "eye" },
	{ id = "settings", label = "Settings", icon = "gear" },
	{ id = "misc", label = "Misc", icon = "spark" },
}

local function round(parent, radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
	return corner
end

local function stroke(parent, color, thickness, transparency)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1
	s.Transparency = transparency == nil and 0.4 or transparency
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

--- Cria a estrutura completa da janela.
--- @param screenGui ScreenGui
--- @param opts {title, subtitle, onClose}
function Window.create(screenGui, opts)
	opts = opts or {}

	local root = Instance.new("Frame")
	root.Name = "Root"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Parent = screenGui

	-- ---------------- janela ----------------
	local window = Instance.new("Frame")
	window.Name = "Window"
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.Size = UDim2.fromOffset(Theme.metrics.windowW, Theme.metrics.windowH)
	window.BackgroundColor3 = Theme.colors.panel
	window.BackgroundTransparency = 0.12
	window.BorderSizePixel = 0
	window.Parent = root
	round(window, Theme.metrics.radiusLg)

	local windowStroke = stroke(window, Theme.colors.glassStroke, 1, 0.25)
	local windowShadow = Instance.new("UIStroke")
	windowShadow.Color = Theme.colors.violetDeep
	windowShadow.Thickness = 6
	windowShadow.Transparency = 0.75
	windowShadow.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	windowShadow.Parent = window

	-- aurora de fundo (gradiente animado)
	local aurora = Instance.new("Frame")
	aurora.Name = "Aurora"
	aurora.Size = UDim2.fromScale(1, 1)
	aurora.BackgroundTransparency = 1
	aurora.Parent = window
	round(aurora, Theme.metrics.radiusLg)
	local auroraGrad = Instance.new("UIGradient")
	auroraGrad.Color = Theme.aurora()
	auroraGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.93),
		NumberSequenceKeypoint.new(0.5, 0.97),
		NumberSequenceKeypoint.new(1, 0.93),
	})
	auroraGrad.Rotation = 35
	auroraGrad.Parent = aurora
	aurora.BackgroundColor3 = Theme.colors.violet
	aurora.BackgroundTransparency = 0.94

	-- brilho do topo
	local topGlow = Instance.new("Frame")
	topGlow.Size = UDim2.new(1, 0, 0, 90)
	topGlow.BackgroundColor3 = Theme.colors.violetBright
	topGlow.BackgroundTransparency = 0.94
	topGlow.BorderSizePixel = 0
	topGlow.Parent = window
	round(topGlow, Theme.metrics.radiusLg)
	local topGrad = Instance.new("UIGradient")
	topGrad.Color = ColorSequence.new(Theme.colors.violetBright, Theme.colors.pink)
	topGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.9),
		NumberSequenceKeypoint.new(1, 1),
	})
	topGrad.Parent = topGlow

	-- ---------------- UIScale responsivo ----------------
	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 1
	uiScale.Parent = window

	local baseScale = 1 -- escala automatica (viewport / mobile)
	local userScale = 1 -- multiplicador do utilizador (Settings)
	local scaleValue = 1

	local function effectiveScale()
		return math.clamp(baseScale * userScale, 0.45, 1.15)
	end

	local function applyScale(instant)
		local target = effectiveScale()
		if math.abs(target - scaleValue) < 0.005 then
			return
		end
		scaleValue = target
		if instant then
			Anim.snap(uiScale, { Scale = target })
		else
			Anim.tween(uiScale, 0.25, { Scale = target }, "sine")
		end
	end

	local function computeScale()
		local camera = workspace.CurrentCamera
		local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
		local base = math.clamp(viewport.X / 1500, 0.62, 1)
		local mobile = UIS.TouchEnabled and not UIS.MouseEnabled
		if mobile then
			base = base * 0.78
		end
		baseScale = math.clamp(base, 0.5, 1)
		applyScale(false)
	end

	computeScale()

	local lastViewport = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
	RunService.RenderStepped:Connect(function()
		-- reavalia escala quando o viewport muda (rotacao no mobile)
		local camera = workspace.CurrentCamera
		if camera then
			local viewport = camera.ViewportSize
			if viewport.X ~= lastViewport.X or viewport.Y ~= lastViewport.Y then
				lastViewport = viewport
				computeScale()
			end
		end
	end)

	-- ---------------- barra superior ----------------
	local chrome = Instance.new("Frame")
	chrome.Name = "Chrome"
	chrome.Size = UDim2.new(1, 0, 0, Theme.metrics.chromeH)
	chrome.BackgroundColor3 = Theme.colors.bgDeep
	chrome.BackgroundTransparency = 0.55
	chrome.BorderSizePixel = 0
	chrome.Parent = window

	local chromeLine = Instance.new("Frame")
	chromeLine.Size = UDim2.new(1, 0, 0, 1)
	chromeLine.Position = UDim2.fromScale(0, 1)
	chromeLine.BackgroundColor3 = Theme.colors.violet
	chromeLine.BackgroundTransparency = 0.7
	chromeLine.BorderSizePixel = 0
	chromeLine.Parent = chrome
	local chromeGrad = Instance.new("UIGradient")
	chromeGrad.Color = Theme.accentBar()
	chromeGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	chromeGrad.Parent = chromeLine

	for i = 0, 2 do
		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(8, 8)
		dot.Position = UDim2.fromOffset(16 + i * 13, (Theme.metrics.chromeH - 8) / 2)
		dot.BackgroundColor3 = Theme.colors.textFaint
		dot.BackgroundTransparency = 0.35
		dot.BorderSizePixel = 0
		dot.Parent = chrome
		round(dot, 4)
	end

	local titleText = opts.title or "MENU-HYZERLX"
	local titleWidth = math.max(#titleText * 8, 40)

	local title = Widgets.text(chrome, titleText, 12, Theme.colors.text, "semibold")
	title.Size = UDim2.fromOffset(titleWidth, 0)
	title.Position = UDim2.fromOffset(64, 0)
	title.TextXAlignment = Enum.TextXAlignment.Left

	local subtitle = Widgets.text(chrome, opts.subtitle or "EXECUTOR", 9.5, Theme.colors.textFaint, "medium")
	subtitle.Size = UDim2.fromOffset(160, 0)
	subtitle.Position = UDim2.fromOffset(64 + titleWidth + 10, 0)
	subtitle.TextXAlignment = Enum.TextXAlignment.Left

	local status = Instance.new("Frame")
	status.Size = UDim2.fromOffset(96, 22)
	status.Position = UDim2.new(1, -128, 0, (Theme.metrics.chromeH - 22) / 2)
	status.BackgroundColor3 = Theme.colors.violet
	status.BackgroundTransparency = 0.82
	status.BorderSizePixel = 0
	status.Parent = chrome
	round(status, 11)
	local statusStroke = stroke(status, Theme.colors.violetBright, 1, 0.5)

	local statusDot = Instance.new("Frame")
	statusDot.Size = UDim2.fromOffset(5, 5)
	statusDot.Position = UDim2.fromOffset(10, 8.5)
	statusDot.BackgroundColor3 = Theme.colors.ok
	statusDot.BorderSizePixel = 0
	statusDot.Parent = status
	round(statusDot, 3)

	local statusText = Widgets.text(status, "ATTACHED", 9, Theme.colors.violetBright, "semibold")
	statusText.Size = UDim2.new(1, -26, 1, 0)
	statusText.Position = UDim2.fromOffset(20, 0)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "Close"
	closeBtn.AutoButtonColor = false
	closeBtn.Text = ""
	closeBtn.Size = UDim2.fromOffset(24, 24)
	closeBtn.Position = UDim2.new(1, -34, 0, (Theme.metrics.chromeH - 24) / 2)
	closeBtn.BackgroundColor3 = Theme.colors.glassLight
	closeBtn.BackgroundTransparency = 0.4
	closeBtn.BorderSizePixel = 0
	closeBtn.Parent = chrome
	round(closeBtn, 8)
	local closeIconHolder = Instance.new("Frame")
	closeIconHolder.Size = UDim2.fromOffset(12, 12)
	closeIconHolder.Position = UDim2.fromScale(0.5, 0.5)
	closeIconHolder.AnchorPoint = Vector2.new(0.5, 0.5)
	closeIconHolder.BackgroundTransparency = 1
	closeIconHolder.Parent = closeBtn
	Icons.draw(closeIconHolder, "close", Theme.colors.textDim, 12)

	-- ---------------- barra lateral ----------------
	local sidebar = Instance.new("Frame")
	sidebar.Name = "Sidebar"
	sidebar.Size = UDim2.fromOffset(Theme.metrics.sidebarW, 1)
	sidebar.BackgroundColor3 = Theme.colors.bgDeep
	sidebar.BackgroundTransparency = 0.45
	sidebar.BorderSizePixel = 0
	sidebar.Parent = window

	local sideLine = Instance.new("Frame")
	sideLine.Size = UDim2.fromOffset(1, 1)
	sideLine.Position = UDim2.new(1, -1, 0, 0)
	sideLine.BackgroundColor3 = Theme.colors.violet
	sideLine.BackgroundTransparency = 0.8
	sideLine.BorderSizePixel = 0
	sideLine.Parent = sidebar

	local sideTitle = Widgets.text(sidebar, "MENU", 9.5, Theme.colors.textFaint, "semibold")
	sideTitle.Size = UDim2.fromOffset(120, 0)
	sideTitle.Position = UDim2.fromOffset(20, 18)

	local tabButtons = {}
	local indicator = Instance.new("Frame")
	indicator.Name = "Indicator"
	indicator.Size = UDim2.fromOffset(3, 22)
	indicator.Position = UDim2.fromOffset(8, 0)
	indicator.BackgroundColor3 = Theme.colors.violetBright
	indicator.BorderSizePixel = 0
	indicator.Parent = sidebar
	round(indicator, 2)
	local indicatorGrad = Instance.new("UIGradient")
	indicatorGrad.Color = Theme.accentBar()
	indicatorGrad.Parent = indicator

	local tabY = 44
	for index, tab in ipairs(Window.TABS) do
		local button = Instance.new("TextButton")
		button.Name = tab.label
		button.AutoButtonColor = false
		button.Text = ""
		button.Size = UDim2.new(1, -16, 0, 40)
		button.Position = UDim2.fromOffset(8, tabY)
		button.BackgroundColor3 = Theme.colors.glassLight
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.Parent = sidebar
		round(button, Theme.metrics.radiusSm)

		local buttonStroke = stroke(button, Theme.colors.violetBright, 1, 1)

		local iconHolder = Instance.new("Frame")
		iconHolder.Size = UDim2.fromOffset(20, 20)
		iconHolder.Position = UDim2.fromOffset(12, 10)
		iconHolder.BackgroundTransparency = 1
		iconHolder.Parent = button

		local label = Widgets.text(button, tab.label, 13, Theme.colors.textDim, "medium")
		label.Size = UDim2.fromOffset(120, 0)
		label.Position = UDim2.fromOffset(42, 0)

		local key = Widgets.text(button, tostring(index), 9, Theme.colors.textFaint, "medium", Enum.TextXAlignment.Right)
		key.Size = UDim2.fromOffset(24, 0)
		key.Position = UDim2.new(1, -26, 0, 0)

		tabButtons[tab.id] = { button = button, icon = iconHolder, label = label, key = key, stroke = buttonStroke, y = tabY }

		button.MouseEnter:Connect(function()
			if not button:GetAttribute("active") then
				Anim.tween(button, 0.16, { BackgroundTransparency = 0.7 }, "sine")
			end
		end)
		button.MouseLeave:Connect(function()
			if not button:GetAttribute("active") then
				Anim.tween(button, 0.16, { BackgroundTransparency = 1 }, "sine")
			end
		end)

		tabY = tabY + 46
	end

	local sideFoot = Instance.new("Frame")
	sideFoot.Size = UDim2.new(1, -32, 0, 1)
	sideFoot.Position = UDim2.fromOffset(16, 0)
	sideFoot.BackgroundColor3 = Theme.colors.violet
	sideFoot.BackgroundTransparency = 0.85
	sideFoot.BorderSizePixel = 0
	sideFoot.Parent = sidebar
	sideFoot.AnchorPoint = Vector2.new(0, 1)
	sideFoot.Position = UDim2.new(0, 16, 1, -56)

	local userAvatar = Instance.new("Frame")
	userAvatar.Size = UDim2.fromOffset(28, 28)
	userAvatar.Position = UDim2.fromOffset(16, 0)
	userAvatar.BackgroundColor3 = Theme.colors.violetDeep
	userAvatar.BackgroundTransparency = 0.3
	userAvatar.BorderSizePixel = 0
	userAvatar.Parent = sidebar
	userAvatar.AnchorPoint = Vector2.new(0, 1)
	userAvatar.Position = UDim2.new(0, 16, 1, -16)
	round(userAvatar, 9)
	stroke(userAvatar, Theme.colors.violetBright, 1, 0.5)

	local avatarText = Widgets.text(userAvatar, "HX", 10, Theme.colors.violetBright, "semibold", Enum.TextXAlignment.Center)
	avatarText.Size = UDim2.fromScale(1, 1)

	local userName = Widgets.text(sidebar, "Player", 11.5, Theme.colors.text, "medium")
	userName.Size = UDim2.fromOffset(140, 0)
	userName.Position = UDim2.fromOffset(52, 0)
	userName.AnchorPoint = Vector2.new(0, 1)
	userName.Position = UDim2.new(0, 52, 1, -22)

	local userInfo = Widgets.text(sidebar, "Server", 9.5, Theme.colors.textFaint, "regular")
	userInfo.Size = UDim2.fromOffset(140, 0)
	userInfo.AnchorPoint = Vector2.new(0, 1)
	userInfo.Position = UDim2.new(0, 52, 1, -6)

	-- ---------------- area de conteudo ----------------
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.Size = UDim2.new(1, -Theme.metrics.sidebarW, 1, -Theme.metrics.chromeH)
	content.Position = UDim2.fromOffset(Theme.metrics.sidebarW, Theme.metrics.chromeH)
	content.BackgroundTransparency = 1
	content.ClipsDescendants = true
	content.Parent = window

	local pages = {}
	local current = nil

	local function pageFor(id)
		if pages[id] then
			return pages[id]
		end
		local group = Instance.new("CanvasGroup")
		group.Name = id
		group.Size = UDim2.fromScale(1, 1)
		group.BackgroundTransparency = 1
		group.Visible = false
		group.Parent = content

		local frame = Instance.new("Frame")
		frame.Name = "Body"
		frame.Size = UDim2.fromScale(1, 1)
		frame.BackgroundTransparency = 1
		frame.Parent = group

		local layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, Theme.spacing.sm)
		layout.Parent = frame

		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, Theme.metrics.contentPad)
		pad.PaddingRight = UDim.new(0, Theme.metrics.contentPad)
		pad.PaddingTop = UDim.new(0, Theme.metrics.contentPad)
		pad.PaddingBottom = UDim.new(0, Theme.metrics.contentPad)
		pad.Parent = frame

		pages[id] = { group = group, frame = frame }
		return pages[id]
	end

	local function setActiveTab(id)
		for tabId, entry in pairs(tabButtons) do
			local active = tabId == id
			entry.button:SetAttribute("active", active)
			Anim.tween(entry.button, 0.22, {
				BackgroundTransparency = active and 0.68 or 1,
				BackgroundColor3 = active and Theme.colors.violet or Theme.colors.glassLight,
			}, "sine")
			Anim.tween(entry.stroke, 0.22, { Transparency = active and 0.25 or 1 }, "sine")
			Anim.tween(entry.label, 0.22, { TextColor3 = active and Theme.colors.text or Theme.colors.textDim }, "sine")
			Anim.tween(entry.key, 0.22, { TextColor3 = active and Theme.colors.violetBright or Theme.colors.textFaint }, "sine")
		end

		local entry = tabButtons[id]
		if entry then
			Anim.tween(indicator, 0.3, { Position = UDim2.fromOffset(8, entry.y + 9) }, "back")
		end
	end

	--- Troca de aba com a transicao premium: actual sai para a esquerda,
	--- novo entra pela direita.
	local function switchTo(id)
		if current == id then
			return
		end
		local target = pageFor(id)
		local previousId = current
		local previous = previousId and pages[previousId] or nil

		if previous then
			Anim.tween(previous.group, 0.24, {
				Position = UDim2.fromOffset(-Theme.metrics.windowW, 0),
				GroupTransparency = 1,
			}, "sine", "in")
			task.delay(0.24, function()
				if current ~= previousId and previous.group.Parent then
					previous.group.Visible = false
				end
			end)
		end

		target.group.Visible = true
		target.group.Position = UDim2.fromOffset(Theme.metrics.windowW, 0)
		target.group.GroupTransparency = 1
		Anim.tween(target.group, 0.34, {
			Position = UDim2.fromOffset(0, 0),
			GroupTransparency = 0,
		}, "back", "out")

		current = id
		setActiveTab(id)
	end

	--- Devolve o Frame de conteudo de uma aba, criando-o se preciso.
	local function pageBody(id)
		local page = pageFor(id)
		return page.frame
	end

	switchTo("main")

	-- ---------------- drag universal ----------------
	local dragging = false
	local dragStart = Vector2.zero
	local dragOrigin = UDim2.fromScale(0.5, 0.5)

	local function beginDrag(input)
		dragging = true
		dragStart = input.Position
		dragOrigin = window.Position
	end

	local function moveDrag(input)
		if not dragging then
			return
		end
		local delta = input.Position - dragStart
		local size = window.AbsoluteSize
		local parentSize = root.AbsoluteSize
		local originX = dragOrigin.X.Scale * parentSize.X + dragOrigin.X.Offset
		local originY = dragOrigin.Y.Scale * parentSize.Y + dragOrigin.Y.Offset
		local x = math.clamp(originX + delta.X, 0, math.max(parentSize.X - size.X, 0))
		local y = math.clamp(originY + delta.Y, 0, math.max(parentSize.Y - size.Y, 0))
		window.Position = UDim2.fromOffset(x, y)
	end

	local function endDrag()
		dragging = false
	end

	chrome.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			beginDrag(input)
		end
	end)

	UIS.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			moveDrag(input)
		end
	end)

	UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			endDrag()
		end
	end)

	-- ---------------- botao flutuante (toggle) ----------------
	local fab = Instance.new("TextButton")
	fab.Name = "Fab"
	fab.AutoButtonColor = false
	fab.Text = ""
	fab.AnchorPoint = Vector2.new(1, 1)
	fab.Position = UDim2.new(1, -28, 1, -28)
	fab.Size = UDim2.fromOffset(52, 52)
	fab.BackgroundColor3 = Theme.colors.violet
	fab.BackgroundTransparency = 0.12
	fab.BorderSizePixel = 0
	fab.ZIndex = 10
	fab.Parent = screenGui
	round(fab, 26)

	local fabStroke = stroke(fab, Theme.colors.violetBright, 1.5, 0.15)
	local fabShadow = Instance.new("UIStroke")
	fabShadow.Color = Theme.colors.violet
	fabShadow.Thickness = 8
	fabShadow.Transparency = 0.8
	fabShadow.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	fabShadow.Parent = fab

	local fabGrad = Instance.new("UIGradient")
	fabGrad.Color = Theme.accentBar()
	fabGrad.Parent = fab

	local fabIcon = Instance.new("Frame")
	fabIcon.Size = UDim2.fromOffset(18, 18)
	fabIcon.Position = UDim2.fromScale(0.5, 0.5)
	fabIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	fabIcon.BackgroundTransparency = 1
	fabIcon.Parent = fab
	Icons.draw(fabIcon, "bolt", Theme.colors.text, 18)

	-- pulso continuo do FAB
	task.spawn(function()
		while fab.Parent do
			Anim.tween(fab, 1.6, { BackgroundTransparency = 0.22 }, "sine")
			task.wait(1.6)
			Anim.tween(fab, 1.6, { BackgroundTransparency = 0.08 }, "sine")
			task.wait(1.6)
		end
	end)

	-- ---------------- abrir / fechar ----------------
	local open = true
	local function setOpen(value)
		if open == value then
			return
		end
		open = value
		if value then
			window.Visible = true
			Anim.snap(window, { BackgroundTransparency = 0.12 })
			Anim.snap(uiScale, { Scale = 0.9 })
			Anim.tween(uiScale, 0.36, { Scale = scaleValue }, "back")
			Anim.tween(window, 0.28, { BackgroundTransparency = 0.12 }, "sine")
		else
			Anim.tween(uiScale, 0.26, { Scale = 0.88 }, "sine", "in")
			Anim.tween(window, 0.24, { BackgroundTransparency = 0.5 }, "sine", "in")
			task.delay(0.26, function()
				if not open then
					window.Visible = false
				end
			end)
		end
	end

	fab.MouseButton1Click:Connect(function()
		setOpen(not open)
	end)

	closeBtn.MouseButton1Click:Connect(function()
		setOpen(false)
		if opts.onClose then
			opts.onClose()
		end
	end)

	-- ---------------- animacao de entrada ----------------
	Anim.snap(uiScale, { Scale = 0.88 })
	Anim.snap(window, { BackgroundTransparency = 0.6 })
	task.delay(0.05, function()
		Anim.tween(uiScale, 0.5, { Scale = scaleValue }, "back")
		Anim.tween(window, 0.4, { BackgroundTransparency = 0.12 }, "sine")
	end)

	Window.instance = {
		root = root,
		window = window,
		chrome = chrome,
		sidebar = sidebar,
		content = content,
		fab = fab,
		uiScale = uiScale,
		tabButtons = tabButtons,
		indicator = indicator,
		setOpen = setOpen,
		isOpen = function()
			return open
		end,
		switchTo = switchTo,
		pageBody = pageBody,
		setScale = function(value)
			userScale = math.clamp(value, 0.45, 1.15)
			applyScale(false)
		end,
		getScale = function()
			return userScale
		end,
		destroy = function()
			if fab then
				fab:Destroy()
			end
			if root then
				root:Destroy()
			end
		end,
	}

	return Window.instance
end

return Window

]==]
__MENU_HYZERLX_SOURCES["src/ui/intro.lua"] = [==[
--[[
    src/ui/intro.lua
    Sequencia de intro: loading screen com logo, barra de progresso, tipagem
    do subtitulo e fade final para o menu.

    Construida so com primitivas Roblox (Frame/TextLabel/UIStroke/UIGradient).
]]

local Theme = require("src/ui/theme")
local Anim = require("src/util/anim")
local Icons = require("src/ui/icons")
local Compat = require("src/ui/compat")

local Intro = {}

--- Cria e corre a intro. Nao bloqueia: a sequencia corre numa corrotina.
--- @param screenGui ScreenGui
--- @param opts {title, subtitle, onComplete}
function Intro.play(screenGui, opts)
	opts = opts or {}

	task.spawn(function()
		Intro.run(screenGui, opts)
	end)
end

--- Sequencia completa da intro (bloqueante dentro da corrotina).
function Intro.run(screenGui, opts)
	opts = opts or {}

	local group = Instance.new("CanvasGroup")
	group.Name = "Intro"
	group.Size = UDim2.fromScale(1, 1)
	group.BackgroundTransparency = 1
	group.GroupTransparency = 0
	group.ZIndex = 50
	group.Parent = screenGui

	-- fundo do intro
	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Theme.colors.bgDeep
	bg.BackgroundTransparency = 0
	bg.BorderSizePixel = 0
	bg.Parent = group

	local aurora = Instance.new("Frame")
	aurora.Size = UDim2.fromScale(1, 1)
	aurora.BackgroundColor3 = Theme.colors.violet
	aurora.BackgroundTransparency = 0.9
	aurora.BorderSizePixel = 0
	aurora.Parent = group
	local auroraGrad = Instance.new("UIGradient")
	auroraGrad.Color = Theme.aurora()
	auroraGrad.Rotation = 45
	auroraGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.86),
		NumberSequenceKeypoint.new(0.5, 0.93),
		NumberSequenceKeypoint.new(1, 0.86),
	})
	auroraGrad.Parent = aurora

	-- circulos concentricos (anel neon)
	for index = 1, 4 do
		local ring = Instance.new("Frame")
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.Position = UDim2.fromScale(0.5, 0.44)
		ring.Size = UDim2.fromOffset(160 + index * 70, 160 + index * 70)
		ring.BackgroundTransparency = 1
		ring.BorderSizePixel = 0
		ring.Parent = group
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = ring
		local ringStroke = Instance.new("UIStroke")
		ringStroke.Color = index % 2 == 0 and Theme.colors.pink or Theme.colors.violetBright
		ringStroke.Thickness = 1
		ringStroke.Transparency = 0.75 - index * 0.08
		ringStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		ringStroke.Parent = ring
	end

	-- logo
	local logo = Instance.new("Frame")
	logo.AnchorPoint = Vector2.new(0.5, 0.5)
	logo.Position = UDim2.fromScale(0.5, 0.44)
	logo.Size = UDim2.fromOffset(74, 74)
	logo.BackgroundColor3 = Theme.colors.violet
	logo.BackgroundTransparency = 0.1
	logo.BorderSizePixel = 0
	logo.Parent = group
	local logoCorner = Instance.new("UICorner")
	logoCorner.CornerRadius = UDim.new(0, 22)
	logoCorner.Parent = logo
	local logoStroke = Instance.new("UIStroke")
	logoStroke.Color = Theme.colors.violetBright
	logoStroke.Thickness = 1.5
	logoStroke.Transparency = 0.2
	logoStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	logoStroke.Parent = logo
	local logoGrad = Instance.new("UIGradient")
	logoGrad.Color = Theme.accentBar()
	logoGrad.Parent = logo
	local logoGlow = Instance.new("UIStroke")
	logoGlow.Color = Theme.colors.violet
	logoGlow.Thickness = 10
	logoGlow.Transparency = 0.82
	logoGlow.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	logoGlow.Parent = logo

	local logoIcon = Instance.new("Frame")
	logoIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	logoIcon.Position = UDim2.fromScale(0.5, 0.5)
	logoIcon.Size = UDim2.fromOffset(34, 34)
	logoIcon.BackgroundTransparency = 1
	logoIcon.Parent = logo
	Icons.draw(logoIcon, "bolt", Theme.colors.text, 34)

	local logoScale = Instance.new("UIScale")
	logoScale.Scale = 0.6
	logoScale.Parent = logo

	-- titulo
	local title = Instance.new("TextLabel")
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, 0.615)
	title.Size = UDim2.fromOffset(620, 44)
	title.BackgroundTransparency = 1
	title.Font = Theme.getFont("bold")
	title.Text = opts.title or "MENU-HYZERLX"
	title.TextSize = 34
	title.TextColor3 = Theme.colors.text
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.TextYAlignment = Enum.TextYAlignment.Center
	title.TextTransparency = 1
	title.Parent = group
	local titleStroke = Instance.new("UIStroke")
	titleStroke.Color = Theme.colors.pink
	titleStroke.Thickness = 1
	titleStroke.Transparency = 1
	titleStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	titleStroke.Parent = title

	local subtitle = Instance.new("TextLabel")
	subtitle.AnchorPoint = Vector2.new(0.5, 0.5)
	subtitle.Position = UDim2.fromScale(0.5, 0.665)
	subtitle.Size = UDim2.fromOffset(620, 20)
	subtitle.BackgroundTransparency = 1
	subtitle.Font = Theme.getFont("medium")
	subtitle.Text = ""
	subtitle.TextSize = 11
	subtitle.TextColor3 = Theme.colors.textDim
	subtitle.TextXAlignment = Enum.TextXAlignment.Center
	subtitle.TextYAlignment = Enum.TextYAlignment.Center
	subtitle.TextTransparency = 1
	subtitle.Parent = group

	-- barra de progresso
	local barBack = Instance.new("Frame")
	barBack.AnchorPoint = Vector2.new(0.5, 0)
	barBack.Position = UDim2.fromScale(0.5, 0.735)
	barBack.Size = UDim2.fromOffset(320, 4)
	barBack.BackgroundColor3 = Theme.colors.glassLight
	barBack.BackgroundTransparency = 0.35
	barBack.BorderSizePixel = 0
	barBack.Parent = group
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(1, 0)
	barCorner.Parent = barBack

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = Theme.colors.violetBright
	barFill.BackgroundTransparency = 0
	barFill.BorderSizePixel = 0
	barFill.Parent = barBack
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = barFill
	local fillGrad = Instance.new("UIGradient")
	fillGrad.Color = Theme.accentBar()
	fillGrad.Parent = barFill

	local status = Instance.new("TextLabel")
	status.AnchorPoint = Vector2.new(0.5, 0)
	status.Position = UDim2.fromScale(0.5, 0.765)
	status.Size = UDim2.fromOffset(420, 18)
	status.BackgroundTransparency = 1
	status.Font = Theme.getFont("medium")
	status.Text = "initialising"
	status.TextSize = 10
	status.TextColor3 = Theme.colors.textFaint
	status.TextXAlignment = Enum.TextXAlignment.Center
	status.TextTransparency = 1
	status.Parent = group

	-- executor + sessao
	local env = Compat.detect()
	local footer = Instance.new("TextLabel")
	footer.AnchorPoint = Vector2.new(0.5, 0)
	footer.Position = UDim2.fromScale(0.5, 0.93)
	footer.Size = UDim2.fromOffset(520, 18)
	footer.BackgroundTransparency = 1
	footer.Font = Theme.getFont("regular")
	footer.Text = string.format("%s  ·  %s", env.name, (Compat.isMobile() and "mobile" or "desktop"))
	footer.TextSize = 9.5
	footer.TextColor3 = Theme.colors.textFaint
	footer.TextXAlignment = Enum.TextXAlignment.Center
	footer.TextTransparency = 1
	footer.Parent = group

	-- ---------------- sequencia ----------------
	local STEPS = {
		{ label = "initialising", value = 0.18 },
		{ label = "loading modules", value = 0.42 },
		{ label = "building interface", value = 0.68 },
		{ label = "attaching", value = 0.88 },
		{ label = "ready", value = 1 },
	}

	Anim.tween(logoScale, 0.7, { Scale = 1 }, "back")
	Anim.tween(title, 0.6, { TextTransparency = 0 }, "sine")
	Anim.tween(titleStroke, 0.6, { Transparency = 0.6 }, "sine")
	Anim.tween(status, 0.4, { TextTransparency = 0 }, "sine")
	Anim.tween(footer, 0.4, { TextTransparency = 0 }, "sine")

	-- digitacao do subtitulo
	task.spawn(function()
		local text = opts.subtitle or "ROBLOX EXECUTOR SUITE"
		task.wait(0.35)
		for i = 1, #text do
			subtitle.Text = string.sub(text, 1, i)
			Anim.snap(subtitle, { TextTransparency = 0 })
			task.wait(0.022)
		end
	end)
	-- progresso
	for index, step in ipairs(STEPS) do
		status.Text = step.label
		Anim.tween(barFill, 0.42, { Size = UDim2.fromScale(step.value, 1) }, "sine")
		task.wait(index == 1 and 0.28 or 0.34)
	end

	-- fade final
	task.wait(0.25)
	Anim.tween(logoScale, 0.4, { Scale = 1.18 }, "sine", "in")
	Anim.tween(logo, 0.4, { BackgroundTransparency = 1 }, "sine", "in")
	Anim.tween(title, 0.4, { TextTransparency = 1 }, "sine", "in")
	Anim.tween(subtitle, 0.4, { TextTransparency = 1 }, "sine", "in")
	Anim.tween(status, 0.4, { TextTransparency = 1 }, "sine", "in")
	Anim.tween(footer, 0.4, { TextTransparency = 1 }, "sine", "in")
	Anim.tween(group, 0.55, { GroupTransparency = 1 }, "sine", "in")
	task.wait(0.6)

	group:Destroy()
	if opts.onComplete then
		opts.onComplete()
	end
end

return Intro

]==]
__MENU_HYZERLX_SOURCES["src/ui/tabs.lua"] = [==[
--[[
    src/ui/tabs.lua
    Constroi o conteudo de cada aba a partir do registry de features.

    Cada feature declara a sua `section`. A lista SECTIONS define a ordem
    das seccoes dentro de cada aba; as features sao buscadas no registry por
    `tab` + `section`, ordenadas pelo campo `order` do descriptor.
]]

local Theme = require("src/ui/theme")
local Widgets = require("src/ui/widgets")
local Features = require("src/features/registry")

local Tabs = {}

-- ordem das seccoes por aba
local SECTIONS = {
	main = {
		{ name = "Combat" },
	},
	visuals = {
		{ name = "Overlay" },
		{ name = "Lighting" },
	},
	settings = {
		{ name = "Interface" },
		{ name = "Performance" },
	},
	misc = {
		{ name = "Utilities" },
		{ name = "Session" },
		{ name = "Protection" },
	},
}

--- Preenche o body de uma aba.
--- @param body Frame frame de layout (com UIListLayout)
--- @param tab string id da aba
function Tabs.build(body, tab)
	local sections = SECTIONS[tab]
	if not sections then
		return
	end

	local order = 0

	for _, section in ipairs(sections) do
		local features = Features.forSection(tab, section.name)
		if #features > 0 then
			order = order + 1
			local header = Widgets.section(body, section.name)
			header.LayoutOrder = order * 100

			for _, feature in ipairs(features) do
				order = order + 1
				if feature.kind == "toggle" then
					local row = Widgets.toggle(body, {
						label = feature.label,
						description = feature.description,
						default = feature.default,
						key = feature.id,
						onChange = feature.onChange,
					})
					row.frame.LayoutOrder = order * 100
				elseif feature.kind == "slider" then
					local row = Widgets.slider(body, {
						label = feature.label,
						description = feature.description,
						min = feature.min,
						max = feature.max,
						step = feature.step,
						default = feature.default,
						key = feature.id,
						format = feature.format,
						onChange = feature.onChange,
					})
					row.frame.LayoutOrder = order * 100
				elseif feature.kind == "button" then
					local button = Widgets.button(body, {
						label = feature.label,
						icon = feature.icon,
						variant = feature.variant or "ghost",
						height = Theme.metrics.controlH,
						onClick = feature.onClick,
					})
					button.LayoutOrder = order * 100
				end
			end
		end
	end
end

return Tabs

]==]
__MENU_HYZERLX_SOURCES["src/features/registry.lua"] = [==[
--[[
    src/features/registry.lua
    Regista as features por aba. Cada feature e um descriptor consumed pela
    UI (Widgets) e pelo runtime.
]]

local Features = {}

Features.list = {}

--- Regista um descriptor de feature.
--- @param spec {id, tab, kind ("toggle"|"button"|"slider"), label, description, ...}
function Features.register(spec)
	spec.id = spec.id or spec.label
	Features.list[spec.id] = spec
	return spec
end

--- Devolve as features de uma aba, pela ordem de registo.
function Features.forTab(tab)
	local out = {}
	for _, spec in pairs(Features.list) do
		if spec.tab == tab then
			table.insert(out, spec)
		end
	end
	table.sort(out, function(a, b)
		return (a.order or 0) < (b.order or 0)
	end)
	return out
end

--- Devolve as features de uma seccao dentro de uma aba.
function Features.forSection(tab, section)
	local out = {}
	for _, spec in pairs(Features.list) do
		if spec.tab == tab and spec.section == section then
			table.insert(out, spec)
		end
	end
	table.sort(out, function(a, b)
		return (a.order or 0) < (b.order or 0)
	end)
	return out
end

function Features.get(id)
	return Features.list[id]
end

function Features.clear()
	Features.list = {}
end

return Features

]==]
__MENU_HYZERLX_SOURCES["src/features/visuals.lua"] = [==[
--[[
    src/features/visuals.lua
    ESP (Drawing API: Box, Name, Health) + Fullbright + No Fog.

    O ESP usa a Drawing API do executor, que e mais leve que instâncias
    Roblox e por isso e o caminho indicado para mobile. Quando a Drawing API
    nao existe (Studio), o modulo cai para Highlight + BillboardGui.

    Fullbright e No Fog mexem no Lighting e sao reaplicados a cada frame:
    o FSurv reescreve o Lighting quando muda de ciclo de dia, e sem o loop
    o efeito desaparece em segundos.
]]

local Compat = require("src/ui/compat")
local Features = require("src/features/registry")
local Notify = require("src/ui/notify")
local Protect = require("src/features/protect")

local Players = Compat.cloneRef(Compat.getService("Players"))
local RunService = Compat.cloneRef(Compat.getService("RunService"))
local Lighting = Compat.cloneRef(Compat.getService("Lighting"))
local Workspace = Compat.cloneRef(Compat.getService("Workspace"))

local VisualFeatures = {}

-- --------------------------------------------------------------- configuracao

local config = {
	esp = false,
	espBox = true,
	espNames = true,
	espHealth = true,
	fullbright = false,
	noFog = false,
	brightness = 1,
}

-- --------------------------------------------------------------- estado ESP

local drawings = {} -- player -> { box, name, health }
local tracked = {} -- character -> { highlight, billboard }
local renderConnection = nil
local lightingConnection = nil
local originalLighting = nil
local fogOriginal = nil

local function camera()
	return Workspace and Workspace.CurrentCamera
end

local function isEnemy(player)
	local localPlayer = Players.LocalPlayer
	return player ~= nil and player ~= localPlayer
end

--- Estados dos inimigos para desenho.
local function enemyStates()
	local list = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if isEnemy(player) and player.Character then
			local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
			local head = player.Character:FindFirstChild("Head")
			local root = player.Character:FindFirstChild("HumanoidRootPart")
			if humanoid and head and root and humanoid.Health > 0 then
				list[#list + 1] = {
					player = player,
					character = player.Character,
					humanoid = humanoid,
					head = head,
					root = root,
				}
			end
		end
	end
	return list
end

-- ------------------------------------------------------------ ESP (Drawing)

local hasDrawing = Compat.hasDrawing()

local function newDrawing(kind)
	if not hasDrawing then
		return nil
	end
	local ok, drawing = pcall(function()
		return Drawing.new(kind)
	end)
	if ok and drawing then
		return drawing
	end
	return nil
end

local function removeDrawing(drawing)
	if drawing == nil then
		return
	end
	pcall(function()
		drawing:Remove()
	end)
end

--- Prepara (ou reutiliza) os objects de desenho de um jogador.
local function drawingsFor(player)
	local record = drawings[player]
	if record then
		return record
	end

	local box = newDrawing("Rectangle")
	local name = newDrawing("Text")
	local health = newDrawing("Rectangle")

	if box then
		box.Visible = false
		box.Filled = false
		box.Thickness = 1
		box.Color = Color3.fromRGB(255, 255, 255)
		box.ZIndex = 1
	end
	if name then
		name.Visible = false
		name.Text = player.Name
		name.Size = Vector2.new(120, 16)
		name.Center = true
		name.Color = Color3.fromRGB(255, 255, 255)
		name.Outline = true
		name.ZIndex = 2
	end
	if health then
		health.Visible = false
		health.Filled = true
		health.Color = Color3.fromRGB(80, 220, 120)
		health.ZIndex = 2
	end

	record = { box = box, name = name, health = health }
	drawings[player] = record
	return record
end

--- Limpa os drawings de jogadores que ja nao estao no servidor.
local function pruneDrawings()
	for player, record in pairs(drawings) do
		local present = false
		for _, other in ipairs(Players:GetPlayers()) do
			if other == player then
				present = true
				break
			end
		end
		if not present then
			removeDrawing(record.box)
			removeDrawing(record.name)
			removeDrawing(record.health)
			drawings[player] = nil
		end
	end
end

--- Desenha o ESP de um jogador a partir da posicao do Head e do Root.
local function drawPlayer(state)
	local cam = camera()
	if not cam or not cam.CFrame then
		return
	end

	local record = drawingsFor(state.player)
	local headPoint = cam:WorldToViewportPoint(state.head.Position)
	local rootPoint = cam:WorldToViewportPoint(state.root.Position)

	if headPoint.Z <= 0 then
		if record.box then record.box.Visible = false end
		if record.name then record.name.Visible = false end
		if record.health then record.health.Visible = false end
		return
	end

	-- caixa: do Head ao Root, com uma margem lateral
	local topY = math.min(headPoint.Y, rootPoint.Y)
	local bottomY = math.max(headPoint.Y, rootPoint.Y)
	local height = math.max(bottomY - topY, 8)
	local width = math.max(height * 0.55, 6)
	local left = headPoint.X - width / 2

	if record.box then
		record.box.Size = Vector2.new(width, height)
		record.box.Position = Vector2.new(left, topY)
		record.box.Visible = config.espBox
	end

	if record.name then
		record.name.Text = state.player.Name
		record.name.Size = Vector2.new(120, 16)
		record.name.Position = Vector2.new(headPoint.X, topY - 14)
		record.name.Visible = config.espNames
	end

	if record.health then
		local ratio = state.humanoid.MaxHealth > 0
			and math.clamp(state.humanoid.Health / state.humanoid.MaxHealth, 0, 1)
			or 0
		local barHeight = height * ratio
		record.health.Size = Vector2.new(4, barHeight)
		record.health.Position = Vector2.new(left - 7, bottomY - barHeight)
		record.health.Color = Color3.fromRGB(
			math.floor(255 * (1 - ratio)),
			math.floor(90 + 165 * ratio),
			math.floor(60)
		)
		record.health.Visible = config.espHealth
	end
end

--- Fallback sem Drawing API: Highlight + BillboardGui (Studio, teste).
local function trackCharacter(character)
	if tracked[character] then
		return
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "HxESP"
	highlight.Adornee = character
	highlight.FillColor = Color3.fromRGB(168, 85, 247)
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Color3.fromRGB(196, 132, 252)
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character

	local tag = Instance.new("BillboardGui")
	tag.Name = "HxTag"
	tag.Adornee = character
	tag.Size = UDim2.fromOffset(140, 34)
	tag.StudsOffset = Vector3.new(0, 2.4, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 900
	tag.Parent = character

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "Name"
	nameLabel.Size = UDim2.new(1, 0, 0, 16)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = character.Name
	nameLabel.TextSize = 12
	nameLabel.TextColor3 = Color3.fromRGB(237, 235, 245)
	nameLabel.TextStrokeTransparency = 0.55
	nameLabel.TextStrokeColor3 = Color3.fromRGB(3, 2, 6)
	nameLabel.TextXAlignment = Enum.TextXAlignment.Center
	nameLabel.Parent = tag

	local healthLabel = Instance.new("TextLabel")
	healthLabel.Name = "Health"
	healthLabel.Size = UDim2.new(1, 0, 0, 14)
	healthLabel.Position = UDim2.fromOffset(0, 16)
	healthLabel.BackgroundTransparency = 1
	healthLabel.Text = "100%"
	healthLabel.TextSize = 10.5
	healthLabel.TextColor3 = Color3.fromRGB(80, 220, 120)
	healthLabel.TextStrokeTransparency = 0.55
	healthLabel.TextStrokeColor3 = Color3.fromRGB(3, 2, 6)
	healthLabel.TextXAlignment = Enum.TextXAlignment.Center
	healthLabel.Parent = tag

	Protect.hide(highlight)
	Protect.hide(tag)
	tracked[character] = { highlight = highlight, billboard = tag, health = healthLabel }
end

local function clearTracked()
	for character, entry in pairs(tracked) do
		if entry.highlight and entry.highlight.Parent then
			entry.highlight:Destroy()
		end
		if entry.billboard and entry.billboard.Parent then
			entry.billboard:Destroy()
		end
	end
	tracked = {}
end

--- Um frame de ESP.
local function espStep()
	if not config.esp then
		return
	end
	pruneDrawings()

	if hasDrawing then
		for _, state in ipairs(enemyStates()) do
			drawPlayer(state)
		end
		return
	end

	for _, state in ipairs(enemyStates()) do
		trackCharacter(state.character)
		local entry = tracked[state.character]
		if entry and entry.health then
			local ratio = state.humanoid.MaxHealth > 0
				and math.clamp(state.humanoid.Health / state.humanoid.MaxHealth, 0, 1)
				or 0
			entry.health.Text = string.format("%d%%", math.floor(ratio * 100))
			entry.health.TextColor3 = Color3.fromRGB(
				math.floor(255 * (1 - ratio)),
				math.floor(90 + 165 * ratio),
				math.floor(60)
			)
		end
	end
end

--- Liga/desliga o ESP.
function VisualFeatures.setESP(enabled)
	config.esp = enabled == true
	if not config.esp then
		for _, record in pairs(drawings) do
			removeDrawing(record.box)
			removeDrawing(record.name)
			removeDrawing(record.health)
		end
		drawings = {}
		clearTracked()
		Notify.show("ESP off", "info")
		return
	end

	if renderConnection == nil then
		renderConnection = RunService.RenderStepped:Connect(espStep)
	end
	Notify.show("ESP on", "ok")
end

--- Liga/desliga um elemento do ESP.
function VisualFeatures.setESPBox(enabled)
	config.espBox = enabled == true
end

function VisualFeatures.setESPNames(enabled)
	config.espNames = enabled == true
	for _, record in pairs(drawings) do
		if record.name then
			record.name.Visible = config.esp and enabled == true
		end
	end
	for _, entry in pairs(tracked) do
		if entry.billboard then
			entry.billboard.Enabled = config.esp and enabled == true
		end
	end
end

function VisualFeatures.setESPHealth(enabled)
	config.espHealth = enabled == true
	for _, record in pairs(drawings) do
		if record.health then
			record.health.Visible = config.esp and enabled == true
		end
	end
end

-- ------------------------------------------------------- fullbright / neblina

local function captureLighting()
	if originalLighting then
		return
	end
	originalLighting = {
		clockTime = Lighting.ClockTime,
		brightness = Lighting.Brightness,
		ambient = Lighting.Ambient,
		outdoorAmbient = Lighting.OutdoorAmbient,
		globalShadows = Lighting.GlobalShadows,
	}
end

local function restoreLighting()
	if not originalLighting then
		return
	end
	Lighting.ClockTime = originalLighting.clockTime
	Lighting.Brightness = originalLighting.brightness
	Lighting.Ambient = originalLighting.ambient
	Lighting.OutdoorAmbient = originalLighting.outdoorAmbient
	Lighting.GlobalShadows = originalLighting.globalShadows
	originalLighting = nil
end

--- Reaplica os valores: o FSurv reescreve o Lighting a cada ciclo de dia.
local function lightingStep()
	if config.fullbright then
		Lighting.ClockTime = 14
		Lighting.Brightness = 3
		Lighting.Ambient = Color3.fromRGB(178, 178, 178)
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
		Lighting.GlobalShadows = false
	elseif config.brightness ~= nil then
		Lighting.Brightness = config.brightness
	end

	if config.noFog then
		for _, name in ipairs({ "Atmosphere", "FogEffect", "Clouds" }) do
			local obj = Lighting:FindFirstChild(name)
			if obj and obj.Parent then
				if fogOriginal == nil then
					fogOriginal = {}
				end
				if fogOriginal[name] == nil then
					fogOriginal[name] = obj
				end
				obj.Parent = nil
			end
		end
	end
end

local function ensureLightingLoop()
	if lightingConnection ~= nil then
		return
	end
	lightingConnection = RunService.Heartbeat:Connect(lightingStep)
end

--- Fullbright: luz maxima, sem sombras.
function VisualFeatures.setFullbright(enabled)
	captureLighting()
	config.fullbright = enabled == true
	if config.fullbright then
		ensureLightingLoop()
		Notify.show("Fullbright on", "ok")
	else
		restoreLighting()
		Notify.show("Fullbright off", "info")
	end
end

--- No Fog: remove Atmosphere/FogEffect/Clouds.
function VisualFeatures.setNoFog(enabled)
	config.noFog = enabled == true
	if config.noFog then
		ensureLightingLoop()
		Notify.show("No Fog on", "ok")
		return
	end
	if fogOriginal then
		for name, obj in pairs(fogOriginal) do
			if obj and not obj.Parent then
				obj.Parent = Lighting
			end
		end
		fogOriginal = nil
	end
	Notify.show("No Fog off", "info")
end

--- Brilho global.
function VisualFeatures.setBrightness(value)
	config.brightness = value
	captureLighting()
	if not config.fullbright then
		Lighting.Brightness = value
	end
end

--- Limpa tudo (unload).
function VisualFeatures.cleanup()
	config.esp = false
	config.fullbright = false
	config.noFog = false

	for _, record in pairs(drawings) do
		removeDrawing(record.box)
		removeDrawing(record.name)
		removeDrawing(record.health)
	end
	drawings = {}
	clearTracked()

	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	if lightingConnection then
		lightingConnection:Disconnect()
		lightingConnection = nil
	end

	restoreLighting()
	if fogOriginal then
		for name, obj in pairs(fogOriginal) do
			if obj and not obj.Parent then
				obj.Parent = Lighting
			end
		end
		fogOriginal = nil
	end
end

-- ------------------------------------------------------------------- registo

Features.register({
	id = "esp",
	tab = "visuals",
	section = "Overlay",
	kind = "toggle",
	order = 1,
	label = "ESP",
	description = "Box, nome e vida dos inimigos",
	default = false,
	onChange = function(value)
		VisualFeatures.setESP(value)
	end,
})

Features.register({
	id = "esp_box",
	tab = "visuals",
	section = "Overlay",
	kind = "toggle",
	order = 2,
	label = "ESP Box",
	description = "Caixa a volta do corpo",
	default = true,
	onChange = function(value)
		VisualFeatures.setESPBox(value)
	end,
})

Features.register({
	id = "esp_names",
	tab = "visuals",
	section = "Overlay",
	kind = "toggle",
	order = 3,
	label = "ESP Names",
	description = "Nome do inimigo",
	default = true,
	onChange = function(value)
		VisualFeatures.setESPNames(value)
	end,
})

Features.register({
	id = "esp_health",
	tab = "visuals",
	section = "Overlay",
	kind = "toggle",
	order = 4,
	label = "ESP Health",
	description = "Barra de vida",
	default = true,
	onChange = function(value)
		VisualFeatures.setESPHealth(value)
	end,
})

Features.register({
	id = "fullbright",
	tab = "visuals",
	section = "Lighting",
	kind = "toggle",
	order = 5,
	label = "Fullbright",
	description = "Luz maxima no mapa",
	default = false,
	onChange = function(value)
		VisualFeatures.setFullbright(value)
	end,
})

Features.register({
	id = "no_fog",
	tab = "visuals",
	section = "Lighting",
	kind = "toggle",
	order = 6,
	label = "No Fog",
	description = "Remove Atmosphere e neblina",
	default = false,
	onChange = function(value)
		VisualFeatures.setNoFog(value)
	end,
})

Features.register({
	id = "fov",
	tab = "visuals",
	section = "Lighting",
	kind = "slider",
	order = 7,
	label = "Field of View",
	min = 30,
	max = 120,
	step = 1,
	default = 70,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		local cam = camera()
		if cam then
			cam.FieldOfView = value
		end
	end,
})

Features.register({
	id = "brightness",
	tab = "visuals",
	section = "Lighting",
	kind = "slider",
	order = 8,
	label = "Brightness",
	min = 0,
	max = 5,
	step = 0.1,
	default = 1,
	format = function(v)
		return string.format("%.1f", v)
	end,
	onChange = function(value)
		VisualFeatures.setBrightness(value)
	end,
})

return VisualFeatures

]==]
__MENU_HYZERLX_SOURCES["src/features/combat.lua"] = [==[
--[[
    src/features/combat.lua
    Combate PvP: Silent Aim, Aimbot suave e Hitbox Expander.

    Silent Aim: o hook de __namecall reescreve o argumento de mira dos
    raycasts do jogo (Raycast / FindPartOnRayWithIgnoreList) para o Head do
    alvo. O jogo continua a usar o seu proprio metodo de deteccao: apenas o
    ponto de mira e substituido.

    Aimbot: desloca a Camera com CFrame:Lerp, com suavizacao e FOV.

    Hitbox Expander: aumenta a hitbox do inimigo e trava a velocidade para
    nao o lancar no ar.
]]

local Compat = require("src/ui/compat")
local Features = require("src/features/registry")
local Notify = require("src/ui/notify")
local Protect = require("src/features/protect")

local Players = Compat.cloneRef(Compat.getService("Players"))
local RunService = Compat.cloneRef(Compat.getService("RunService"))
local UserInputService = Compat.cloneRef(Compat.getService("UserInputService"))
-- a referencia crua e a clonada: o `self` que chega ao hook e sempre a
-- instancia real, por isso a comparacao nao pode ser por identidade
local WorkspaceRaw = Compat.getService("Workspace")
local Workspace = Compat.cloneRef(WorkspaceRaw)

local Combat = {}

-- --------------------------------------------------------------- configuracao

local config = {
	silentAim = false,
	aimbot = false,
	hitbox = false,
	fov = 120,
	hitChance = 90,
	smooth = 8,
	hitboxScale = 1.6,
}

-- ------------------------------------------------------------- alvo e estado

local target = nil
local expanded = {} -- character -> { parts = {...}, sizes = {...} }
local highlights = {} -- character -> Highlight
local renderConnection = nil
local aimHandlerId = nil

-- forward declarations (as funcoes abaixo usam-se entre si)
local aimbotStep
local hitboxStep
local expandCharacter
local lockVelocity
local markTarget

local function camera()
	return WorkspaceRaw and WorkspaceRaw.CurrentCamera
end

--- O valor e um Vector3 (e nao uma table qualquer)?
local function isVector3(value)
	if type(value) ~= "table" then
		return false
	end
	return type(value.X) == "number" and type(value.Y) == "number" and type(value.Z) == "number"
end

--- O receiver do namecall e o Workspace?
--- Nao pode ser por identidade: cloneref devolve um proxy distinto.
local function isWorkspace(instance)
	if instance == nil then
		return false
	end
	if instance == WorkspaceRaw or instance == Workspace then
		return true
	end
	local className = instance.ClassName
	if className == "Workspace" then
		return true
	end
	-- fallback: o proprio objecto tem os metodos de raycast do Workspace
	return type(instance.Raycast) == "function" or type(instance.FindPartOnRayWithIgnoreList) == "function"
end

local function localCharacter()
	local player = Players.LocalPlayer
	return player and player.Character
end

local function isEnemy(player)
	local localPlayer = Players.LocalPlayer
	return player ~= nil and player ~= localPlayer
end

--- Caracteres dos outros jogadores (sem o local).
local function enemies()
	local list = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if isEnemy(player) and player.Character then
			local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
			local head = player.Character:FindFirstChild("Head")
			if humanoid and head and humanoid.Health > 0 then
				list[#list + 1] = {
					player = player,
					character = player.Character,
					humanoid = humanoid,
					head = head,
				}
			end
		end
	end
	return list
end

--- Angulo (graus) entre a direccao da camara e o ponto indicado.
local function angleTo(point)
	local cam = camera()
	if not cam or not cam.CFrame then
		return 180
	end
	local origin = cam.CFrame.Position
	local look = cam.CFrame.LookVector
	local delta = point - origin
	if delta.Magnitude < 0.001 then
		return 0
	end
	local dot = look:Dot(delta.Unit)
	if dot > 1 then
		dot = 1
	elseif dot < -1 then
		dot = -1
	end
	return math.deg(math.acos(dot))
end

--- Escolhe o inimigo mais alinhado com a mira dentro do FOV.
local function pickTarget()
	local best = nil
	local bestAngle = config.fov
	for _, enemy in ipairs(enemies()) do
		local angle = angleTo(enemy.head.Position)
		if angle < bestAngle then
			best = enemy
			bestAngle = angle
		end
	end
	return best
end

--- O tiro desta chamada deve acertar? (hit chance)
local function rollHit()
	return math.random() * 100 <= config.hitChance
end

-- --------------------------------------------------------------- tunaveis

--- Campo de visao da selecao de alvo (graus).
function Combat.setFov(value)
	config.fov = value
end

--- Probabilidade de o tiro acertar (0-100).
function Combat.setHitChance(value)
	config.hitChance = value
end

--- Velocidade de interpolacao da camara.
function Combat.setSmooth(value)
	config.smooth = value
end

--- Multiplicador da hitbox (1.0 = tamanho original).
function Combat.setHitboxScale(value)
	config.hitboxScale = value
end

-- --------------------------------------------------------------- silent aim

--- Reescreve os argumentos de um raycast para apontar ao Head do alvo.
--- @return boolean handled, table args
local function rewriteAim(self, method, args)
	if not config.silentAim then
		return false
	end
	if not isWorkspace(self) then
		return false
	end
	if method ~= "Raycast" and method ~= "FindPartOnRayWithIgnoreList" then
		return false
	end

	local current = target or pickTarget()
	if not current then
		return false
	end
	-- as chamadas do proprio menu nao sao reescritas
	if Protect.isSelfCaller() then
		return false
	end
	if not rollHit() then
		return false
	end

	local headPosition = current.head.Position
	local newArgs = {}
	for index = 1, args.n do
		newArgs[index] = args[index]
	end

	if method == "Raycast" then
		-- Raycast(origin, direction, params)
		local origin = args[1]
		local direction = args[2]
		if not isVector3(origin) or not isVector3(direction) then
			return false
		end
		local delta = headPosition - origin
		if delta.Magnitude < 0.001 then
			return false
		end
		newArgs[2] = delta.Unit * direction.Magnitude
		return true, newArgs
	end

	-- FindPartOnRayWithIgnoreList(ray, ignoreList)
	local ray = args[1]
	local ignore = args[2]
	if ray == nil or not isVector3(ray.Origin) or not isVector3(ray.Direction) then
		return false
	end
	local delta = headPosition - ray.Origin
	if delta.Magnitude < 0.001 then
		return false
	end
	newArgs[1] = Ray.new(ray.Origin, delta.Unit * ray.Direction.Magnitude)
	-- o alvo tem de sair da lista de ignorados
	local filtered = {}
	if type(ignore) == "table" then
		for _, item in ipairs(ignore) do
			if item ~= current.character then
				filtered[#filtered + 1] = item
			end
		end
	end
	newArgs[2] = filtered
	return true, newArgs
end

function Combat.setSilentAim(enabled)
	config.silentAim = enabled == true
	if config.silentAim then
		if aimHandlerId == nil then
			aimHandlerId = Protect.onNameCall(rewriteAim)
		end
		Notify.show("Silent Aim on", "ok")
	else
		target = nil
		if aimHandlerId ~= nil then
			Protect.offNameCall(aimHandlerId)
			aimHandlerId = nil
		end
		Notify.show("Silent Aim off", "info")
	end
end

-- ----------------------------------------------------------------- aimbot

--- Roda a cada frame: escolhe alvo e move a camara com suavizacao.
aimbotStep = function(dt)
	if not config.aimbot then
		return
	end
	local cam = camera()
	if not cam or not cam.CFrame then
		return
	end
	local current = pickTarget()
	if not current then
		return
	end
	target = current

	local origin = cam.CFrame.Position
	local goal = CFrame.lookAt(origin, current.head.Position)
	local alpha = math.clamp(dt * config.smooth, 0, 1)
	cam.CFrame = cam.CFrame:Lerp(goal, alpha)
end

function Combat.setAimbot(enabled)
	config.aimbot = enabled == true
	if config.aimbot then
		Combat.ensureRenderLoop()
		Notify.show("Aimbot on", "ok")
	else
		target = nil
		Notify.show("Aimbot off", "info")
	end
end

--- Liga o loop de render se ja nao estiver ligado.
function Combat.ensureRenderLoop()
	if renderConnection ~= nil then
		return
	end
	renderConnection = RunService.RenderStepped:Connect(function(dt)
		aimbotStep(dt)
		hitboxStep()
	end)
end

-- --------------------------------------------------------- hitbox expander

--- Partes que definem a hitbox de um character.
local HITBOX_PARTS = { "HumanoidRootPart", "Head", "UpperTorso", "Torso" }

expandCharacter = function(character)
	local record = expanded[character]
	if record == nil then
		record = { parts = {}, sizes = {}, canCollide = {} }
		expanded[character] = record
	end

	for _, name in ipairs(HITBOX_PARTS) do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			if record.sizes[part] == nil then
				record.sizes[part] = part.Size
				record.parts[#record.parts + 1] = part
				-- a colisao off evita que a fisica lance o alvo
				record.canCollide[part] = part.CanCollide
				part.CanCollide = false
			end
			local size = record.sizes[part]
			part.Size = Vector3.new(
				size.X * config.hitboxScale,
				size.Y * config.hitboxScale,
				size.Z * config.hitboxScale
			)
		end
	end
end

--- Trava a velocidade: sem isto o personagem e atirado para o ar quando a
--- hitbox cresce. A colisao e desligada nas partes expandidas para que a
--- fisica nao empurre o alvo.
lockVelocity = function(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local velocity = root.AssemblyLinearVelocity
	if velocity and velocity.Magnitude > 0.01 then
		root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
	end
	local angular = root.AssemblyAngularVelocity
	if angular and angular.Magnitude > 0.01 then
		root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
	end
end

function Combat.setHitboxExpander(enabled)
	config.hitbox = enabled == true
	if not config.hitbox then
		for character, record in pairs(expanded) do
			for index, part in ipairs(record.parts) do
				local size = record.sizes[part]
				if part.Parent and size then
					part.Size = size
				end
				if part.Parent and record.canCollide[part] ~= nil then
					part.CanCollide = record.canCollide[part]
				end
			end
		end
		expanded = {}
		for character, highlight in pairs(highlights) do
			if highlight.Parent then
				highlight:Destroy()
			end
			highlights[character] = nil
		end
		Notify.show("Hitbox Expander off", "info")
		return
	end

	for _, enemy in ipairs(enemies()) do
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
	Combat.ensureRenderLoop()
	Notify.show("Hitbox Expander on", "ok")
end

--- Destaque vermelho no alvo expandido (indica onde esta a hitbox grande).
markTarget = function(character)
	if highlights[character] then
		return
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "HxHitbox"
	highlight.Adornee = character
	highlight.FillColor = Color3.fromRGB(255, 60, 60)
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Color3.fromRGB(255, 40, 40)
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character
	Protect.hide(highlight)
	highlights[character] = highlight
end

--- Actualiza as hitboxes expandidas a cada frame (mantem o tamanho, trava a
--- velocidade e cobre inimigos que entram depois).
hitboxStep = function()
	if not config.hitbox then
		return
	end
	for _, enemy in ipairs(enemies()) do
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
end

function Combat.cleanup()
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	if aimHandlerId then
		Protect.offNameCall(aimHandlerId)
		aimHandlerId = nil
	end
	config.silentAim = false
	config.aimbot = false
	Combat.setHitboxExpander(false)
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
end

-- ------------------------------------------------------------------- registo

Features.register({
	id = "silent_aim",
	tab = "main",
	section = "Combat",
	kind = "toggle",
	order = 1,
	label = "Silent Aim",
	description = "Mira assistida no Head do inimigo",
	default = false,
	onChange = function(value)
		Combat.setSilentAim(value)
	end,
})

Features.register({
	id = "aim_fov",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 2,
	label = "Aim FOV",
	description = "Campo de visao da selecao de alvo",
	min = 30,
	max = 360,
	step = 5,
	default = 120,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		Combat.setFov(value)
	end,
})

Features.register({
	id = "hit_chance",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 3,
	label = "Hit Chance",
	description = "Probabilidade de o tiro acertar",
	min = 10,
	max = 100,
	step = 5,
	default = 90,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		Combat.setHitChance(value)
	end,
})

Features.register({
	id = "aimbot",
	tab = "main",
	section = "Combat",
	kind = "toggle",
	order = 4,
	label = "Aimbot",
	description = "Camera segue o alvo com suavizacao",
	default = false,
	onChange = function(value)
		Combat.setAimbot(value)
	end,
})

Features.register({
	id = "aim_smooth",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 5,
	label = "Aim Smooth",
	description = "Velocidade de interpolacao da camara",
	min = 1,
	max = 30,
	step = 1,
	default = 8,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		Combat.setSmooth(value)
	end,
})

Features.register({
	id = "hitbox_expander",
	tab = "main",
	section = "Combat",
	kind = "toggle",
	order = 6,
	label = "Hitbox Expander",
	description = "Aumenta a hitbox do inimigo",
	default = false,
	onChange = function(value)
		Combat.setHitboxExpander(value)
	end,
})

Features.register({
	id = "hitbox_scale",
	tab = "main",
	section = "Combat",
	kind = "slider",
	order = 7,
	label = "Hitbox Scale",
	description = "Multiplicador da hitbox",
	min = 100,
	max = 300,
	step = 10,
	default = 160,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		Combat.setHitboxScale(value / 100)
	end,
})

return Combat

]==]
__MENU_HYZERLX_SOURCES["src/features/protect.lua"] = [==[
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

]==]
__MENU_HYZERLX_SOURCES["src/features/settings.lua"] = [==[
--[[
    src/features/settings.lua
    Preferencias do proprio menu: escala da UI, opacidade, animacoes, FPS.
]]

local RunService = game:GetService("RunService")

local Features = require("src/features/registry")
local Anim = require("src/util/anim")
local Notify = require("src/ui/notify")

local Settings = {}

local menuRef = nil
local fpsLabel = nil
local fpsConnection = nil

--- Liga o modulo ao shell para poder mudar escala e opacidade.
function Settings.bind(menu)
	menuRef = menu
end

--- Regista o label onde o contador de FPS e desenhado.
function Settings.setFpsLabel(label)
	fpsLabel = label
end

--- Liga/desliga o contador de FPS.
function Settings.setFps(enabled)
	if enabled then
		if fpsConnection then
			return
		end
		local frames = 0
		local last = os.clock()
		fpsConnection = RunService.RenderStepped:Connect(function()
			frames = frames + 1
			local now = os.clock()
			if now - last >= 0.5 then
				local fps = math.floor(frames / (now - last))
				if fpsLabel and fpsLabel.Parent then
					fpsLabel.Text = string.format("%d FPS", fps)
				end
				frames = 0
				last = now
			end
		end)
		if fpsLabel then
			fpsLabel.Visible = true
		end
		Notify.show("FPS counter on", "ok")
	else
		if fpsConnection then
			fpsConnection:Disconnect()
			fpsConnection = nil
		end
		if fpsLabel then
			fpsLabel.Visible = false
		end
		Notify.show("FPS counter off", "info")
	end
end

--- Aplica a escala da UI ao shell.
function Settings.setScale(value)
	if menuRef and menuRef.setScale then
		menuRef.setScale(value)
	end
end

--- Aplica a opacidade do painel ao shell.
function Settings.setOpacity(value)
	if menuRef and menuRef.setOpacity then
		menuRef.setOpacity(value)
	end
end

Features.register({
	id = "ui_scale",
	tab = "settings",
	section = "Interface",
	kind = "slider",
	order = 1,
	label = "UI Scale",
	description = "Escala global do menu",
	min = 50,
	max = 100,
	step = 5,
	default = 100,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		Settings.setScale(value / 100)
	end,
})

Features.register({
	id = "ui_opacity",
	tab = "settings",
	section = "Interface",
	kind = "slider",
	order = 2,
	label = "Background Opacity",
	description = "Transparencia do painel",
	min = 0,
	max = 60,
	step = 5,
	default = 12,
	format = function(v)
		return string.format("%d%%", v)
	end,
	onChange = function(value)
		Settings.setOpacity(value / 100)
	end,
})

Features.register({
	id = "ui_animations",
	tab = "settings",
	section = "Interface",
	kind = "toggle",
	order = 3,
	label = "Animations",
	description = "Transicoes entre abas e fades",
	default = true,
	onChange = function(value)
		Anim.setEnabled(value)
		Notify.show(value and "Animations on" or "Animations off", "info")
	end,
})

Features.register({
	id = "ui_speed",
	tab = "settings",
	section = "Performance",
	kind = "slider",
	order = 4,
	label = "Animation Speed",
	description = "Velocidade de todas as animacoes",
	min = 50,
	max = 200,
	step = 10,
	default = 100,
	format = function(v)
		return string.format("%.1fx", v / 100)
	end,
	onChange = function(value)
		Anim.setSpeed(value / 100)
	end,
})

Features.register({
	id = "ui_fps",
	tab = "settings",
	section = "Performance",
	kind = "toggle",
	order = 5,
	label = "FPS Counter",
	description = "Contador no canto do menu",
	default = false,
	onChange = function(value)
		Settings.setFps(value)
	end,
})

function Settings.cleanup()
	if fpsConnection then
		fpsConnection:Disconnect()
		fpsConnection = nil
	end
end

return Settings

]==]
__MENU_HYZERLX_SOURCES["src/features/misc.lua"] = [==[
--[[
    src/features/misc.lua
    Utilitarios: copiar Discord, reiniciar sessao, info do executor, FPS.
]]

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local Features = require("src/features/registry")
local Compat = require("src/ui/compat")
local Notify = require("src/ui/notify")

local Misc = {}

local DISCORD = "https://discord.gg/ojailbreaks"

--- Copia o link do Discord para a area de transferencia.
function Misc.copyDiscord()
	local ok = Compat.copyToClipboard(DISCORD)
	Notify.show(ok and "Discord copiado" or "Clipboard indisponivel", ok and "ok" or "warn")
end

--- Copia o JobId da sessao actual.
function Misc.copyServerId()
	local ok = Compat.copyToClipboard(game.JobId)
	Notify.show(ok and "JobId copiado" or "Clipboard indisponivel", ok and "ok" or "warn")
end

--- Reconnecta no mesmo servidor.
function Misc.reconnect()
	Notify.show("A reconectar...", "info")
	task.delay(0.4, function()
		pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId)
		end)
	end)
end

--- Mostra um resumo do executor e da sessao.
function Misc.showInfo()
	local env = Compat.detect()
	local players = Players:GetPlayers()
	local message = string.format(
		"%s | %d jogadores | %s",
		env.name,
		#players,
		Compat.isMobile() and "mobile" or "desktop"
	)
	Notify.show(message, "info")
end

Features.register({
	id = "misc_discord",
	tab = "misc",
	section = "Utilities",
	kind = "button",
	order = 1,
	label = "Copy Discord",
	description = "Copia o convite para o clipboard",
	icon = "link",
	onClick = function()
		Misc.copyDiscord()
	end,
})

Features.register({
	id = "misc_jobid",
	tab = "misc",
	section = "Utilities",
	kind = "button",
	order = 2,
	label = "Copy Server ID",
	description = "Copia o JobId da sessao",
	icon = "copy",
	onClick = function()
		Misc.copyServerId()
	end,
})

Features.register({
	id = "misc_reconnect",
	tab = "misc",
	section = "Session",
	kind = "button",
	order = 3,
	label = "Reconnect",
	description = "Volta a entrar no mesmo servidor",
	icon = "refresh",
	onClick = function()
		Misc.reconnect()
	end,
})

Features.register({
	id = "misc_info",
	tab = "misc",
	section = "Session",
	kind = "button",
	order = 4,
	label = "Session Info",
	description = "Executor, jogadores e plataforma",
	icon = "users",
	onClick = function()
		Misc.showInfo()
	end,
})

return Misc

]==]
__MENU_HYZERLX_SOURCES["src/init.lua"] = [==[
--[[
    src/init.lua
    Bootstrap do Menu-hyzerlx: cria a ScreenGui, corre a intro e monta as abas.

    Este modulo Nao instala o require: essa responsabilidade e do entry point
    (main.lua), que resolve as fontes antes de qualquer require correr.
]]

local Init = {}

--- Arranca o menu.
--- @return table {gui, menu, env, hud}
function Init.boot()
	local Compat = require("src/ui/compat")
	local Intro = require("src/ui/intro")
	local Window = require("src/ui/window")
	local Tabs = require("src/ui/tabs")
	local Notify = require("src/ui/notify")
	local Theme = require("src/ui/theme")
	local Widgets = require("src/ui/widgets")

	-- a proteccao e a primeira coisa: o hook de __namecall e global e tem de
	-- estar activo antes de a UI existir, senao ha uma janela em que um
	-- scan consegue encontrar o nosso container
	local Protect = require("src/features/protect")
	Protect.install()

	-- importa os modulos de features para registarem os seus descriptors
	require("src/features/visuals")
	require("src/features/combat")
	require("src/features/settings")
	require("src/features/misc")

	local Settings = require("src/features/settings")

	local screenGui, hudSource = Compat.createScreenGui("MenuHyzerlx")
	local env = Compat.detect()

	-- a UI e o seu container ficam invisiveis a scans por nome
	Protect.hide(screenGui)
	if screenGui.Parent then
		Protect.protectContainer(screenGui.Parent)
	end

	Notify.attach(screenGui)

	local menu = Window.create(screenGui, {
		title = "MENU-HYZERLX",
		subtitle = "EXECUTOR",
	})

	-- opacidade do painel (controlada em Settings)
	menu.setOpacity = function(value)
		menu.window.BackgroundTransparency = math.clamp(value, 0, 0.7)
	end
	Settings.bind(menu)

	-- contador de FPS na barra superior
	local fpsLabel = Widgets.text(menu.chrome, "0 FPS", 9, Theme.colors.textFaint, "medium", Enum.TextXAlignment.Right)
	fpsLabel.Size = UDim2.fromOffset(70, 0)
	fpsLabel.Position = UDim2.new(1, -210, 0, 0)
	fpsLabel.Visible = false
	Settings.setFpsLabel(fpsLabel)

	-- conteudo das abas
	for _, tab in ipairs(Window.TABS) do
		local body = menu.pageBody(tab.id)
		Tabs.build(body, tab.id)
	end
	menu.switchTo("main")

	-- navegacao por clique na sidebar
	for id, entry in pairs(menu.tabButtons) do
		entry.button.MouseButton1Click:Connect(function()
			menu.switchTo(id)
		end)
	end

	-- intro
	Intro.play(screenGui, {
		title = "MENU-HYZERLX",
		subtitle = "ROBLOX EXECUTOR SUITE",
		onComplete = function()
			Notify.show(string.format("%s pronto", env.name), "ok")
		end,
	})

	return {
		gui = screenGui,
		menu = menu,
		env = env,
		hud = hudSource,
	}
end

return Init

]==]

-- ==== main.lua embebido ====
--[[
    main.lua
    Entry point do Menu-hyzerlx.

    Como os executores nao resolvem require("src/ui/theme") (o require nativo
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

local EMBEDDED_SOURCES = __MENU_HYZERLX_SOURCES

local MODULE_FILES = {
	["src/util/anim"] = "src/util/anim.lua",
	["src/util/state"] = "src/util/state.lua",
	["src/ui/theme"] = "src/ui/theme.lua",
	["src/ui/compat"] = "src/ui/compat.lua",
	["src/ui/icons"] = "src/ui/icons.lua",
	["src/ui/widgets"] = "src/ui/widgets.lua",
	["src/ui/notify"] = "src/ui/notify.lua",
	["src/ui/window"] = "src/ui/window.lua",
	["src/ui/intro"] = "src/ui/intro.lua",
	["src/ui/tabs"] = "src/ui/tabs.lua",
	["src/features/registry"] = "src/features/registry.lua",
	["src/features/visuals"] = "src/features/visuals.lua",
	["src/features/combat"] = "src/features/combat.lua",
	["src/features/protect"] = "src/features/protect.lua",
	["src/features/settings"] = "src/features/settings.lua",
	["src/features/misc"] = "src/features/misc.lua",
	["src/init"] = "src/init.lua",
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

--- Resolver de modulos. `path` e logico: "src/ui/theme".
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

local Init = resolve("src/init")
local instance = Init.boot()

return instance
