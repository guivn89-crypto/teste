--[[
    nexus_final.lua
    ======================================================================
    NexusHub :: menu de executor para Roblox em Luau (ficheiro unico).

    Este ficheiro junta num so script o shell do menu e a camada de
    proteccao. Nao tem dependencias externas: nao usa require, nao le
    ficheiros, nao faz HTTP. Cola-se e executa-se.

    ---------------------------------------------------------------------
    PARTE 1 - INTERFACE (UI/UX)
      * janela principal ARRASTAVEL (mouse + touch, com clamp ao ecra)
      * botao flutuante "N" ARRASTAVEL (com threshold: arrasta ou clica)
      * abas construidas com UIListLayout + UIPadding (alinhadas e
        responsivas) e conteudo com lista automatica
      * UIScale dinamica: viewport + factor mobile + escala do utilizador

    ---------------------------------------------------------------------
    PARTE 2 - PROTECCAO (anti-deteccao)
      1. hook MANUAL de __namecall: setreadonly(mt,false) + rawset + setreadonly
         (sem hookmetamethod no caminho principal; o hookmetamethod fica
         apenas como fallback quando a metatable nao e writable)
      2. UI protegida: gethui() quando existe, senao CoreGui (com pcall),
         senao PlayerGui
      3. spoofing de propriedades: WalkSpeed / JumpPower / JumpHeight sao
         lidos pelo anti-cheat com o valor ORIGINAL
      4. bloqueio de remotes: FireServer / InvokeServer em remotes de
         report, log ou violacao devolvem nil
      5. desconexao das ligacoes do anti-cheat (getconnections + debug.info)
      6. proteccao de globais: getfenv / getgenv / identifyexecutor / ...
         devolvem nil (ou um ambiente limpo) ao jogo
      7. anti-kick: hookfunction sobre Kick + interceptacao no namecall

    ---------------------------------------------------------------------
    REGRAS DE OURO (cumpridas por este ficheiro)
      * NUNCA rawget sobre Instances. No Delta rebenta o cliente
        ("rawget table expected, got instance"): as propriedades sao lidas
        sempre com pcall.
      * Sem ofuscacao. O codigo e legivel e compila em qualquer executor.
      * Nenhuma API de executor e assumida: cada uma e testada antes de
        ser usada e existe sempre um fallback.
      * O hook de __namecall corre em TODAS as chamadas de metodo do jogo:
        o caminho rapido nao aloca nada (nem table.pack).

    NOTA HONESTA: evasion cliente-a-cliente nunca e "indetectavel".
    O servidor ve sempre o estado real (WalkSpeed, posicao, remotes). Isto
    protege apenas contra anti-cheats que rodam no CLIENTE. Qualquer
    validacao no servidor continua a ganhar.
]]

-- =====================================================================
-- 0. AMBIENTE E APIS DO EXECUTOR
-- =====================================================================

local Nexus = {}
Nexus.version = "1.0.0"
Nexus.brand = "NEXUSHUB"

-- O ambiente onde este script corre.
--
-- Nos executores, as APIs (gethui, hookfunction, cloneref, ...) sao
-- injectadas no AMBIENTE DO SCRIPT e nao na tabela partilhada _G. Por isso
-- rawget(_G, "hookfunction") devolve nil no Roblox. O _G e so o plano B
-- (Luau CLI, Studio).
local function discoverEnvironment()
	local ok, mock = pcall(function()
		return __menu_mock
	end)
	if ok and type(mock) == "table" and type(mock.env) == "table" then
		return mock.env
	end
	local getter = rawget(_G, "getfenv") or getfenv
	if type(getter) == "function" then
		local success, env = pcall(getter, 0)
		if success and type(env) == "table" then
			return env
		end
	end
	return _G
end

local ENV = discoverEnvironment()

--- Le um global do ambiente de execucao, com fallback para _G.
---
--- So e usado no arranque: depois, as APIs ficam em API (tabela local),
--- para que a proteccao de globais (que substitui os nomes no ambiente)
--- nao afecte o nosso proprio codigo.
local function execGlobal(name)
	if ENV ~= nil then
		local value = rawget(ENV, name)
		if value ~= nil then
			return value
		end
	end
	local getter = rawget(ENV, "getgenv") or rawget(_G, "getgenv")
	if type(getter) == "function" then
		local ok, genv = pcall(getter)
		if ok and type(genv) == "table" then
			local value = rawget(genv, name)
			if value ~= nil then
				return value
			end
		end
	end
	return rawget(_G, name)
end

--- As APIs do executor, capturadas uma vez no arranque.
local API = {
	hookfunction = execGlobal("hookfunction"),
	hookmetamethod = execGlobal("hookmetamethod"),
	setreadonly = execGlobal("setreadonly"),
	newcclosure = execGlobal("newcclosure"),
	getnamecallmethod = execGlobal("getnamecallmethod"),
	checkcaller = execGlobal("checkcaller"),
	getrawmetatable = execGlobal("getrawmetatable"),
	setrawmetatable = execGlobal("setrawmetatable"),
	getconnections = execGlobal("getconnections"),
	identifyexecutor = execGlobal("identifyexecutor"),
	getexecutorname = execGlobal("getexecutorname"),
	cloneref = execGlobal("cloneref"),
	gethui = execGlobal("gethui"),
	getgenv = execGlobal("getgenv"),
	getfenv = execGlobal("getfenv"),
	setclipboard = execGlobal("setclipboard"),
	Drawing = execGlobal("Drawing"),
	protectgui = execGlobal("protectgui"),
	-- "syn" e uma tabela com protect_gui / etc. E capturada aqui (e
	-- nao procurada em runtime) porque depois de protectGlobalEnvironment
	-- o nome "syn" no ambiente passa a devolver o guard, e sem checkcaller
	-- o guard devolveria nil - o syn.protect_gui ficava indisponivel.
	syn = execGlobal("syn"),
	-- APIs de validacao: quando existem, sao reescritas para devolver
	-- sempre true (o anti-cheat pergunta "este alvo e valido?").
	IsValid = execGlobal("IsValid"),
	isValid = execGlobal("isValid"),
}

--- Emvolve uma funcao em newcclosure, para esconder a origem.
---
--- Um newcclosure e um closure C: nao tem upvalues e o debug.info nao
--- mostra o codigo que o criou. E o que torna o hook invisivel a
--- ferramentas que procuram metatables modificadas.
---
--- Sem a API (executores mais antigos), a funcao e devolvida tal e qual.
local function wrapStealth(fn)
	if type(API.newcclosure) == "function" then
		local ok, wrapped = pcall(API.newcclosure, fn)
		if ok and type(wrapped) == "function" then
			return wrapped
		end
	end
	return fn
end

--- Chamada segura: qualquer erro e engolido.
local function safeCall(fn, ...)
	local ok, result = pcall(fn, ...)
	if ok then
		return result
	end
	return nil
end

--- Atribuicao segura de propriedade (motores antigos podem nao ter o
--- membro; o mock do projecto tambem recusa membros inexistentes).
local function safeSet(instance, key, value)
	if instance == nil then
		return false
	end
	local ok = pcall(function()
		instance[key] = value
	end)
	return ok == true
end

--- Le uma propriedade sem rebentar.
---
--- NUNCA usa rawget: uma Instance e userdata no Roblox e rawget lanca
--- ("rawget table expected, got instance"), o que travava o Delta.
local function safeProp(instance, key)
	if instance == nil then
		return nil
	end
	local ok, value = pcall(function()
		return instance[key]
	end)
	if ok then
		return value
	end
	return nil
end

--- Nome em minusculas, ou nil se o valor nao for uma string.
---
--- A funcao existe so para o analisador: um `type(x) == "string"` feito
--- no localizador nao refina o tipo do valor devolvido por safeProp.
local function lowerName(value)
	if type(value) ~= "string" then
		return nil
	end
	return string.lower(value)
end

--- Servico do jogo, com fallback para o global.
local function getService(name)
	local ok, service = pcall(function()
		return game:GetService(name)
	end)
	if ok and service ~= nil then
		return service
	end
	return rawget(_G, name)
end

--- Referencia clonada: protege o servico contra substituicao pelo jogo.
local function cloneRef(instance)
	if instance == nil then
		return nil
	end
	if type(API.cloneref) ~= "function" then
		return instance
	end
	local ok, cloned = pcall(API.cloneref, instance)
	if ok and cloned ~= nil then
		return cloned
	end
	return instance
end

local Players = cloneRef(getService("Players"))
local RunService = cloneRef(getService("RunService"))
local Lighting = cloneRef(getService("Lighting"))
local UIS = getService("UserInputService")
local TweenService = getService("TweenService")
local WorkspaceRaw = getService("Workspace")
local Workspace = cloneRef(WorkspaceRaw)

-- =====================================================================
-- 1. TEMA
-- =====================================================================

local Theme = {}

Theme.colors = {
	-- verde neon sobre preto profundo
	bg = Color3.fromRGB(4, 8, 6),
	bgDeep = Color3.fromRGB(2, 5, 4),
	panel = Color3.fromRGB(10, 22, 16),
	panelSoft = Color3.fromRGB(14, 30, 22),

	glass = Color3.fromRGB(12, 28, 20),
	glassLight = Color3.fromRGB(18, 44, 32),
	glassStroke = Color3.fromRGB(34, 197, 94),

	accent = Color3.fromRGB(34, 197, 94),
	accentBright = Color3.fromRGB(74, 222, 128),
	accentDeep = Color3.fromRGB(16, 94, 48),
	accent2 = Color3.fromRGB(163, 230, 53),
	accent2Bright = Color3.fromRGB(190, 242, 100),
	cyan = Color3.fromRGB(56, 189, 248),

	text = Color3.fromRGB(237, 235, 245),
	textDim = Color3.fromRGB(159, 151, 180),
	textFaint = Color3.fromRGB(110, 100, 128),

	ok = Color3.fromRGB(52, 211, 153),
	warn = Color3.fromRGB(251, 191, 36),
	danger = Color3.fromRGB(244, 63, 94),
}

Theme.metrics = {
	windowW = 920,
	windowH = 560,
	chromeH = 46,
	sidebarW = 200,
	contentPad = 20,
	rowH = 42,
	controlH = 42,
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

local FONT_WEIGHTS = {
	regular = { "Regular", "regular" },
	medium = { "Medium", "medium" },
	semibold = { "SemiBold", "semibold" },
	bold = { "Bold", "bold" },
}

local WEIGHT_ENUMS = { "FontWeight", "FontFaceWeight" }
local FONT_CONSTRUCTORS = { "Font", "FontFace" }

local FALLBACK_FONTS = {
	regular = { "Gotham", "SourceSans" },
	medium = { "GothamMedium", "SourceSans" },
	semibold = { "SourceSansSemibold", "GothamBold" },
	bold = { "GothamBold", "GothamBlack" },
}

local fontCache = {}

--- Le um membro de uma enum sem rebentar.
---
--- Ler um membro inexistente de uma enum LANCA erro no motor
--- ("X is not a valid member of Enum"), e o Delta expoe enums parciais.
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
function Theme.getFont(weight)
	local key = weight or "regular"
	if fontCache[key] ~= nil then
		return fontCache[key]
	end

	local face = nil
	local weights = resolveWeightEnum()
	if weights ~= nil and weights[key] ~= nil then
		for _, constructorName in ipairs(FONT_CONSTRUCTORS) do
			local constructor = execGlobal(constructorName)
			if type(constructor) == "table" and type(constructor.new) == "function" then
				local ok, made = pcall(function()
					return constructor.new(Theme.font.family, weights[key])
				end)
				if ok and made ~= nil then
					face = made
					break
				end
			end
		end
	end

	if face == nil then
		face = resolveFallbackFont(key)
	end
	if face == nil then
		face = resolveFallbackFont("regular")
	end

	fontCache[key] = face
	return face
end

--- Aplica uma fonte a um GuiObject (a atribuicao e protegida: o motor
--- recusa um Font de outra versao do Roblox).
function Theme.applyFont(guiObject, weight)
	if guiObject == nil then
		return nil
	end
	local font = Theme.getFont(weight)
	if font ~= nil then
		local ok = pcall(function()
			guiObject.Font = font
		end)
		if ok then
			return font
		end
	end
	local fallback = Theme.fallbackFont[weight] or Theme.fallbackFont.regular
	if fallback ~= nil then
		pcall(function()
			guiObject.Font = fallback
		end)
		return fallback
	end
	return nil
end

Theme.fallbackFont = {
	regular = resolveFallbackFont("regular"),
	medium = resolveFallbackFont("medium"),
	semibold = resolveFallbackFont("semibold"),
	bold = resolveFallbackFont("bold"),
}

function Theme.aurora()
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, Theme.colors.accentDeep),
		ColorSequenceKeypoint.new(0.45, Theme.colors.accent),
		ColorSequenceKeypoint.new(0.72, Theme.colors.accent2),
		ColorSequenceKeypoint.new(1, Theme.colors.accentDeep),
	})
end

function Theme.accentBar()
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, Theme.colors.accentBright),
		ColorSequenceKeypoint.new(0.55, Theme.colors.accent),
		ColorSequenceKeypoint.new(1, Theme.colors.accent2),
	})
end

-- =====================================================================
-- 2. ANIMACAO
-- =====================================================================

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

function Anim.setEnabled(enabled)
	Anim.enabled = enabled == true
end

function Anim.setSpeed(multiplier)
	local value = tonumber(multiplier) or 1
	if value < 0.25 then
		value = 0.25
	elseif value > 3 then
		value = 3
	end
	Anim.speed = value
end

function Anim.duration(seconds)
	return (tonumber(seconds) or 0.2) * Anim.speed
end

--- Cria e executa um tween.
function Anim.tween(instance, seconds, properties, style, direction)
	if instance == nil then
		return nil
	end
	if not Anim.enabled then
		for key, value in pairs(properties or {}) do
			safeSet(instance, key, value)
		end
		return nil
	end
	local easingStyle = EASE[style] or style or EASE.back
	local easingDirection = DIRECTION[direction] or direction or DIRECTION.out
	local info = TweenInfo.new(Anim.duration(seconds), easingStyle, easingDirection)
	local tween = safeCall(function()
		return TweenService:Create(instance, info, properties)
	end)
	if tween == nil then
		return nil
	end
	safeCall(function()
		tween:Play()
	end)
	return tween
end

--- Aplica propriedades imediatamente, sem animacao.
function Anim.snap(instance, properties)
	if instance == nil then
		return
	end
	for key, value in pairs(properties or {}) do
		safeSet(instance, key, value)
	end
end

-- =====================================================================
-- 3. ICONES (primitivas, sem assets)
-- =====================================================================

local Icons = {}

local ICON_SIZE = 18

local function iconRect(parent, x, y, w, h, color, rotation, radius)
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

local function iconCircle(parent, x, y, d, color)
	return iconRect(parent, x, y, d, d, color, 0, d / 2)
end

local function iconRing(parent, x, y, d, color, thickness)
	local frame = iconRect(parent, x, y, d, d, color, 0, d / 2)
	frame.BackgroundTransparency = 1
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness or 1.5
	stroke.Transparency = 0.1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	return frame
end

local function iconLine(parent, cx, cy, len, color, thickness, rotation)
	local t = thickness or 1.6
	return iconRect(parent, cx - len / 2, cy - t / 2, len, t, color, rotation or 0, t / 2)
end

--- Desenha um icone dentro de `parent`.
function Icons.draw(parent, name, color, size)
	size = size or ICON_SIZE
	local canvas = Instance.new("Frame")
	canvas.Name = "Icon"
	canvas.Size = UDim2.fromOffset(size, size)
	canvas.BackgroundTransparency = 1
	canvas.BorderSizePixel = 0
	canvas.Parent = parent

	local k = size / ICON_SIZE
	local c = color or Theme.colors.accentBright

	local function R(x, y, w, h, col, rot, rad)
		return iconRect(canvas, x * k, y * k, w * k, h * k, col or c, rot, rad and rad * k or nil)
	end

	local function C(x, y, d, col)
		return iconCircle(canvas, x * k, y * k, d * k, col or c)
	end

	local function RG(x, y, d, col, th)
		return iconRing(canvas, x * k, y * k, d * k, col or c, (th or 1.5) * k)
	end

	local function L(cx, cy, len, col, th, rot)
		return iconLine(canvas, cx * k, cy * k, len * k, col or c, (th or 1.6) * k, rot)
	end

	if name == "crosshair" then
		RG(4, 4, 10, c, 1.4)
		L(9, 0.5, 18, c, 1.5, 0)
		L(9, 0.5, 18, c, 1.5, 90)
	elseif name == "eye" then
		RG(0, 3.5, 18, c, 1.4)
		C(6.5, 6.5, 5, c)
	elseif name == "gear" then
		RG(2.5, 2.5, 13, c, 1.4)
		for i = 0, 5 do
			local angle = i * 60
			local rad = math.rad(angle)
			L(9 + math.cos(rad) * 8.2, 9 + math.sin(rad) * 8.2, 4.4, c, 1.8, angle)
		end
		C(7.4, 7.4, 3.2, c)
	elseif name == "shield" then
		RG(3, 2, 12, c, 1.4)
		L(9, 7.5, 6, c, 1.6, 90)
	elseif name == "bolt" then
		R(8.2, 0.5, 3.4, 8.5, c, 18, 1)
		R(6.6, 8.5, 3.4, 8.5, c, 18, 1)
	elseif name == "spark" then
		L(9, 9, 14, c, 1.6, 0)
		L(9, 9, 14, c, 1.6, 45)
		L(9, 9, 14, c, 1.6, 90)
		L(9, 9, 14, c, 1.6, 135)
	elseif name == "copy" then
		R(3, 3, 9, 9, c, 0, 2)
		R(7, 7, 9, 9, c, 0, 2)
	elseif name == "refresh" then
		RG(2, 2, 14, c, 1.6)
		R(12, 0.5, 6, 6, c, 45, 1)
	elseif name == "close" then
		L(9, 9, 12, c, 1.8, 45)
		L(9, 9, 12, c, 1.8, 135)
	elseif name == "sun" then
		RG(4, 4, 10, c, 1.4)
		L(9, 0.6, 18, c, 1.4, 0)
		L(9, 0.6, 18, c, 1.4, 45)
		L(9, 0.6, 18, c, 1.4, 90)
		L(9, 0.6, 18, c, 1.4, 135)
	elseif name == "globe" then
		RG(2.5, 2.5, 13, c, 1.4)
		RG(6.2, 2.5, 5.6, c, 1.2)
		L(9, 2.5, 13, c, 1.2, 0)
		L(9, 2.5, 13, c, 1.2, 90)
	else
		R(2, 2, 14, 14, c, 0, 3)
	end

	return canvas
end

-- =====================================================================
-- 4. TOASTS
-- =====================================================================

local Notify = {}

local toastHost = nil

function Notify.attach(parent)
	if toastHost then
		return toastHost
	end
	toastHost = Instance.new("Frame")
	toastHost.Name = "NexusToasts"
	toastHost.AnchorPoint = Vector2.new(1, 1)
	toastHost.Position = UDim2.new(1, -24, 1, -24)
	toastHost.Size = UDim2.fromOffset(320, 300)
	toastHost.BackgroundTransparency = 1
	toastHost.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.Padding = UDim.new(0, 10)
	layout.Parent = toastHost

	return toastHost
end

--- Mostra um toast. `kind` = "info" | "ok" | "warn" | "error".
function Notify.show(text, kind)
	if not toastHost then
		return nil
	end
	kind = kind or "info"

	local color = Theme.colors.accentBright
	if kind == "ok" then
		color = Theme.colors.ok
	elseif kind == "warn" then
		color = Theme.colors.warn
	elseif kind == "error" then
		color = Theme.colors.danger
	end

	-- CanvasGroup: GroupTransparency so existe nesta classe.
	local toast = Instance.new("CanvasGroup")
	toast.Name = "Toast"
	toast.Size = UDim2.new(1, 0, 0, 46)
	toast.BackgroundTransparency = 1
	toast.BorderSizePixel = 0
	toast.LayoutOrder = -os.clock()
	toast.Parent = toastHost

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = Theme.colors.glass
	panel.BackgroundTransparency = 0.25
	panel.BorderSizePixel = 0
	panel.Parent = toast
	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, Theme.metrics.radiusMd)
	panelCorner.Parent = panel

	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 1
	stroke.Transparency = 0.35
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = panel

	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromOffset(3, 22)
	bar.Position = UDim2.fromOffset(12, 12)
	bar.BackgroundColor3 = color
	bar.BorderSizePixel = 0
	bar.Parent = panel
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 2)
	barCorner.Parent = bar

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, -40, 1, 0)
	label.Position = UDim2.fromOffset(28, 0)
	label.Text = tostring(text)
	label.TextSize = 12.5
	label.TextColor3 = Theme.colors.text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = panel
	Theme.applyFont(label, "medium")

	toast.GroupTransparency = 1
	Anim.tween(toast, 0.26, { GroupTransparency = 0 }, "back")

	task.delay(2.6, function()
		Anim.tween(toast, 0.22, { GroupTransparency = 1 }, "sine")
		task.delay(0.25, function()
			if toast.Parent then
				toast:Destroy()
			end
		end)
	end)

	return toast
end

-- =====================================================================
-- 5. CAMADA DE PROTECCAO (anti-deteccao)
-- =====================================================================

local Stealth = {}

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
-- 6. COMPATIBILIDADE DE UI (gethui -> CoreGui -> PlayerGui)
-- =====================================================================

local Hud = {}

--- O contentor onde o ScreenGui vai ser parentizado.
---
--- Ordem:
---   1. gethui() (Synapse, Fluxus, Codex): container protegido
---   2. CoreGui (com protect_gui quando existe)
---   3. PlayerGui (Studio)
---
--- Um ScreenGui criado em runtime so e desenhado dentro de CoreGui,
--- PlayerGui ou StarterGui: uma pasta solta dentro da Camera deixa o
--- menu invisivel (era o que acontecia no Delta).
local function isGuiHost(instance)
	if instance == nil then
		return false
	end
	local current = instance
	local guard = 0
	while current ~= nil and guard < 16 do
		guard = guard + 1
		local className = safeProp(current, "ClassName")
		if className == "CoreGui" or className == "PlayerGui" or className == "StarterGui" then
			return true
		end
		current = safeProp(current, "Parent")
	end
	return false
end

--- Protege a instancia com protect_gui / syn.protect_gui, quando existem.
function Hud.protectGui(instance)
	if instance == nil then
		return false
	end
	local syn = API.syn
	if type(syn) == "table" and type(syn.protect_gui) == "function" then
		if safeCall(function()
			syn.protect_gui(instance)
			return true
		end) == true then
			return true
		end
	end
	local protect = API.protectgui or execGlobal("protectgui")
	if type(protect) == "function" then
		if safeCall(function()
			protect(instance)
			return true
		end) == true then
			return true
		end
	end
	return false
end

--- Cria a ScreenGui raiz.
--- @return ScreenGui, string origem ("gethui" | "CoreGui" | "PlayerGui" | "none")
function Hud.create(name)
	local gui = Instance.new("ScreenGui")
	gui.Name = name or "NexusHub"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 999
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- 1) gethui()
	local hui = nil
	if type(API.gethui) == "function" then
		hui = safeCall(function()
			return API.gethui()
		end)
	end

	if hui ~= nil then
		local className = safeProp(hui, "ClassName")
		if className == "ScreenGui" then
			-- nao se pode parentar um ScreenGui dentro de outro ScreenGui
			gui = hui
			gui.ResetOnSpawn = false
			gui.IgnoreGuiInset = true
			gui.DisplayOrder = 999
			gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
			return gui, "gethui-screengui"
		end
		if isGuiHost(hui) then
			local attached = safeCall(function()
				gui.Parent = hui
				return gui.Parent ~= nil
			end) == true
			if attached then
				Hud.protectGui(gui)
				return gui, "gethui"
			end
		end
	end

	-- 2) CoreGui
	local coreGui = getService("CoreGui")
	if coreGui ~= nil then
		Hud.protectGui(gui)
		local attached = safeCall(function()
			gui.Parent = coreGui
			return gui.Parent ~= nil
		end) == true
		if attached then
			return gui, "CoreGui"
		end
	end

	-- 3) PlayerGui (Studio)
	local localPlayer = Players and Players.LocalPlayer
	local playerGui = nil
	if localPlayer ~= nil then
		playerGui = safeProp(localPlayer, "PlayerGui")
	end
	if playerGui == nil then
		playerGui = getService("PlayerGui")
	end
	if playerGui ~= nil then
		local attached = safeCall(function()
			gui.Parent = playerGui
			return gui.Parent ~= nil
		end) == true
		if attached then
			return gui, "PlayerGui"
		end
	end

	return gui, "none"
end

-- =====================================================================
-- 7. WIDGETS
-- =====================================================================

local Widgets = {}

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

--- Cria um texto.
function Widgets.text(parent, text, size, color, weight, xAlign, yAlign)
	local t = Instance.new("TextLabel")
	t.Name = "Label"
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	Theme.applyFont(t, weight or "medium")
	t.Text = text
	t.TextSize = size or 13
	t.TextColor3 = color or Theme.colors.text
	t.TextXAlignment = xAlign or Enum.TextXAlignment.Left
	t.TextYAlignment = yAlign or Enum.TextYAlignment.Center
	t.TextTruncate = Enum.TextTruncate.AtEnd
	t.Parent = parent
	return t
end

--- Toggle (interruptor).
function Widgets.toggle(parent, opts)
	opts = opts or {}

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
	fill.BackgroundColor3 = Theme.colors.accent
	fill.BackgroundTransparency = 1
	fill.BorderSizePixel = 0
	fill.Parent = track
	round(fill, 12)

	local gradient = Instance.new("UIGradient")
	gradient.Color = Theme.accentBar()
	gradient.Parent = fill

	local value = opts.default == true

	local api = { frame = row, track = track, knob = knob }

	local function apply(v, instant)
		value = v == true
		if instant then
			Anim.snap(knob, { Position = UDim2.fromOffset(value and 22 or 3, 3) })
			Anim.snap(knob, { BackgroundColor3 = value and Theme.colors.text or Theme.colors.textDim })
			Anim.snap(fill, { BackgroundTransparency = value and 0 or 1 })
			Anim.snap(trackStroke, { Color = value and Theme.colors.accentBright or Theme.colors.glassStroke })
		else
			Anim.tween(knob, 0.24, {
				Position = UDim2.fromOffset(value and 22 or 3, 3),
				BackgroundColor3 = value and Theme.colors.text or Theme.colors.textDim,
			}, "back")
			Anim.tween(fill, 0.24, { BackgroundTransparency = value and 0 or 1 }, "sine")
			Anim.tween(trackStroke, 0.24, {
				Color = value and Theme.colors.accentBright or Theme.colors.glassStroke,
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

--- Slider horizontal (mouse + touch).
function Widgets.slider(parent, opts)
	opts = opts or {}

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

	local valueLabel = Widgets.text(row, "", 12, Theme.colors.accentBright, "semibold", Enum.TextXAlignment.Right)
	valueLabel.Size = UDim2.new(0.4, 0, 0, 18)
	valueLabel.Position = UDim2.fromScale(0, 0)

	local desc = Widgets.text(row, opts.description or "", 10.5, Theme.colors.textFaint, "regular")
	desc.Size = UDim2.new(1, 0, 0, 14)
	desc.Position = UDim2.fromOffset(0, 18)
	desc.Visible = opts.description ~= nil

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Size = UDim2.new(1, 0, 0, 6)
	track.Position = UDim2.fromOffset(0, opts.description and 38 or 28)
	track.BackgroundColor3 = Theme.colors.glassLight
	track.BackgroundTransparency = 0.25
	track.BorderSizePixel = 0
	track.Parent = row
	round(track, 3)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0.5, 1)
	fill.BackgroundColor3 = Theme.colors.accent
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
	stroke(thumb, Theme.colors.accentBright, 2, 0.25)

	local value = opts.default or min

	local function format(v)
		if opts.format then
			return tostring(opts.format(v))
		end
		return string.format("%d", v)
	end

	local function render(v, instant)
		local ratio = math.clamp((v - min) / (max - min), 0, 1)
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
	return { frame = row, setValue = commit }
end

--- Botao rectangular.
function Widgets.button(parent, opts)
	opts = opts or {}
	local variant = opts.variant or "ghost"

	local button = Instance.new("TextButton")
	button.Name = "Button"
	button.AutoButtonColor = false
	button.Text = ""
	button.Size = opts.size or UDim2.new(1, 0, 0, opts.height or Theme.metrics.controlH)
	button.BackgroundColor3 = variant == "primary" and Theme.colors.accentDeep
		or (variant == "danger" and Theme.colors.danger or Theme.colors.glassLight)
	button.BackgroundTransparency = variant == "primary" and 0.15 or 0.25
	button.BorderSizePixel = 0
	button.Parent = parent
	round(button, Theme.metrics.radiusMd)

	local btnStroke = stroke(button, variant == "primary" and Theme.colors.accentBright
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
	else
		local holder = Instance.new("Frame")
		holder.Size = UDim2.fromOffset(20, 20)
		holder.Position = UDim2.fromOffset(12, 0.5)
		holder.AnchorPoint = Vector2.new(0, 0.5)
		holder.BackgroundTransparency = 1
		holder.Parent = button
		Icons.draw(holder, opts.icon, Theme.colors.accentBright, 18)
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

-- --------------------------------------------------------------- dropdown
--
-- Lista suspensa simples: o botao abre um painel com as opcoes.
function Widgets.dropdown(parent, opts)
	opts = opts or {}
	local options = opts.options or {}
	local value = opts.default or options[1]

	local row = Instance.new("Frame")
	row.Name = "Dropdown"
	row.Size = UDim2.new(1, 0, 0, opts.height or Theme.metrics.rowH)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local title = Widgets.text(row, opts.label or "", 13.5, Theme.colors.text, "medium")
	title.Size = UDim2.new(1, -130, 0, 20)

	local desc = Widgets.text(row, opts.description or "", 11, Theme.colors.textDim, "regular")
	desc.Size = UDim2.new(1, -130, 0, 16)
	desc.Position = UDim2.fromOffset(0, 18)
	desc.Visible = opts.description ~= nil

	local field = Instance.new("TextButton")
	field.Name = "Field"
	field.AutoButtonColor = false
	field.Text = ""
	field.Size = UDim2.fromOffset(118, 26)
	field.Position = UDim2.new(1, -118, 0, 0)
	field.BackgroundColor3 = Theme.colors.glassLight
	field.BackgroundTransparency = 0.2
	field.BorderSizePixel = 0
	field.Parent = row
	round(field, Theme.metrics.radiusSm)
	stroke(field, Theme.colors.glassStroke, 1, 0.5)

	local valueLabel = Widgets.text(field, tostring(value), 12, Theme.colors.text, "medium",
		Enum.TextXAlignment.Center)
	valueLabel.Size = UDim2.new(1, -12, 1, 0)
	valueLabel.Position = UDim2.fromOffset(6, 0)

	local menu = Instance.new("Frame")
	menu.Name = "Menu"
	menu.Size = UDim2.fromOffset(118, 0)
	menu.BackgroundColor3 = Theme.colors.panel
	menu.BackgroundTransparency = 0.05
	menu.BorderSizePixel = 0
	menu.Visible = false
	menu.ZIndex = 20
	menu.Parent = row
	round(menu, Theme.metrics.radiusSm)
	stroke(menu, Theme.colors.accent, 1, 0.35)

	local menuLayout = Instance.new("UIListLayout")
	menuLayout.SortOrder = Enum.SortOrder.LayoutOrder
	menuLayout.Padding = UDim.new(0, 2)
	menuLayout.Parent = menu

	local menuPad = Instance.new("UIPadding")
	menuPad.PaddingTop = UDim.new(0, 4)
	menuPad.PaddingBottom = UDim.new(0, 4)
	menuPad.PaddingLeft = UDim.new(0, 4)
	menuPad.PaddingRight = UDim.new(0, 4)
	menuPad.Parent = menu

	local api = { frame = row, field = field }

	local function setValue(v, silent)
		value = v
		valueLabel.Text = tostring(v)
		if not silent and opts.onChange then
			opts.onChange(v)
		end
	end

	local function closeMenu()
		menu.Visible = false
	end

	for index, option in ipairs(options) do
		local item = Instance.new("TextButton")
		item.Name = tostring(option)
		item.AutoButtonColor = false
		item.Text = ""
		item.Size = UDim2.new(1, 0, 0, 26)
		item.LayoutOrder = index
		item.BackgroundColor3 = Theme.colors.glassLight
		item.BackgroundTransparency = 0.6
		item.BorderSizePixel = 0
		item.ZIndex = 21
		item.Parent = menu
		round(item, 4)

		local itemLabel = Widgets.text(item, tostring(option), 12, Theme.colors.textDim, "medium")
		itemLabel.Size = UDim2.new(1, -10, 1, 0)
		itemLabel.Position = UDim2.fromOffset(6, 0)
		itemLabel.ZIndex = 21

		item.MouseButton1Click:Connect(function()
			setValue(option)
			closeMenu()
		end)
	end

	field.MouseButton1Click:Connect(function()
		menu.Visible = not menu.Visible
		if menu.Visible then
			-- o menu cresce para baixo, dentro da janela
			local rows = #options
			menu.Size = UDim2.fromOffset(118, rows * 26 + 10)
			local below = row.Position.Y.Offset + (opts.height or Theme.metrics.rowH)
			local space = Theme.metrics.windowH - below
			if space < rows * 26 + 10 then
				menu.Position = UDim2.fromOffset(0, -((rows * 26 + 10) + 4))
			else
				menu.Position = UDim2.fromOffset(0, 0)
			end
		end
	end)

	api.setValue = setValue
	api.closeMenu = closeMenu
	setValue(value, true)
	return api
end

-- --------------------------------------------------------------- cor
--
-- Um quadrado com a cor actual; clicar abre uma paleta de cores
-- prontas (e nao um color picker completo: no telemóvel seria
--inutil).
local COLOR_PRESETS = {
	{ name = "Neon", color = Color3.fromRGB(34, 197, 94) },
	{ name = "Verde", color = Color3.fromRGB(74, 222, 128) },
	{ name = "Lima", color = Color3.fromRGB(163, 230, 53) },
	{ name = "Amarelo", color = Color3.fromRGB(250, 204, 21) },
	{ name = "Laranja", color = Color3.fromRGB(251, 146, 60) },
	{ name = "Vermelho", color = Color3.fromRGB(239, 68, 68) },
	{ name = "Rosa", color = Color3.fromRGB(236, 72, 153) },
	{ name = "Roxo", color = Color3.fromRGB(168, 85, 247) },
	{ name = "Azul", color = Color3.fromRGB(56, 189, 248) },
	{ name = "Branco", color = Color3.fromRGB(240, 245, 240) },
}

function Widgets.color(parent, opts)
	opts = opts or {}
	local value = opts.default or Theme.colors.accent

	local row = Instance.new("Frame")
	row.Name = "Color"
	row.Size = UDim2.new(1, 0, 0, opts.height or Theme.metrics.rowH)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local title = Widgets.text(row, opts.label or "", 13.5, Theme.colors.text, "medium")
	title.Size = UDim2.new(1, -120, 0, 20)

	local desc = Widgets.text(row, opts.description or "", 11, Theme.colors.textDim, "regular")
	desc.Size = UDim2.new(1, -120, 0, 16)
	desc.Position = UDim2.fromOffset(0, 18)
	desc.Visible = opts.description ~= nil

	local swatch = Instance.new("TextButton")
	swatch.Name = "Swatch"
	swatch.AutoButtonColor = false
	swatch.Text = ""
	swatch.Size = UDim2.fromOffset(44, 26)
	swatch.Position = UDim2.new(1, -44, 0, 0)
	swatch.BackgroundColor3 = value
	swatch.BackgroundTransparency = 0.1
	swatch.BorderSizePixel = 0
	swatch.Parent = row
	round(swatch, Theme.metrics.radiusSm)
	stroke(swatch, Theme.colors.glassStroke, 1, 0.5)

	local palette = Instance.new("Frame")
	palette.Name = "Palette"
	palette.Size = UDim2.fromOffset(120, 0)
	palette.BackgroundColor3 = Theme.colors.panel
	palette.BackgroundTransparency = 0.05
	palette.BorderSizePixel = 0
	palette.Visible = false
	palette.ZIndex = 20
	palette.Parent = row
	round(palette, Theme.metrics.radiusSm)
	stroke(palette, Theme.colors.accent, 1, 0.35)

	local paletteLayout = Instance.new("UIListLayout")
	paletteLayout.SortOrder = Enum.SortOrder.LayoutOrder
	paletteLayout.Padding = UDim.new(0, 3)
	paletteLayout.Parent = palette

	-- declarado antes do loop: os callbacks do palette usam-no
	local api = { frame = row, swatch = swatch }

	for index, preset in ipairs(COLOR_PRESETS) do
		local item = Instance.new("TextButton")
		item.Name = preset.name
		item.AutoButtonColor = false
		item.Text = ""
		item.Size = UDim2.new(1, 0, 0, 24)
		item.LayoutOrder = index
		item.BackgroundColor3 = preset.color
		item.BackgroundTransparency = 0.15
		item.BorderSizePixel = 0
		item.ZIndex = 21
		item.Parent = palette
		round(item, 5)

		local itemLabel = Widgets.text(item, preset.name, 11, Theme.colors.bgDeep, "semibold")
		itemLabel.Size = UDim2.new(1, -8, 1, 0)
		itemLabel.Position = UDim2.fromOffset(6, 0)
		itemLabel.ZIndex = 21

		item.MouseButton1Click:Connect(function()
			api.setValue(preset.color)
			palette.Visible = false
		end)
	end

	function api.setValue(v, silent)
		value = v
		swatch.BackgroundColor3 = v
		if not silent and opts.onChange then
			opts.onChange(v)
		end
	end

	swatch.MouseButton1Click:Connect(function()
		palette.Visible = not palette.Visible
		if palette.Visible then
			local rows = #COLOR_PRESETS
			palette.Size = UDim2.fromOffset(120, rows * 24 + 8)
			local below = row.Position.Y.Offset + (opts.height or Theme.metrics.rowH)
			local space = Theme.metrics.windowH - below
			if space < rows * 24 + 8 then
				palette.Position = UDim2.fromOffset(0, -((rows * 24 + 8) + 4))
			else
				palette.Position = UDim2.fromOffset(0, 0)
			end
		end
	end)

	api.setValue(value, true)
	return api
end

-- --------------------------------------------------------------- keybind
--
-- Botao que fica a espera da proxima tecla. So faz sentido no PC.
local KEY_NAMES = {
	MouseButton1 = "Mouse1",
	MouseButton2 = "Mouse2",
	MouseButton3 = "Mouse3",
	MouseButton4 = "Mouse4",
	MouseButton5 = "Mouse5",
	Backspace = "Backspace",
	Tab = "Tab",
	Enter = "Enter",
	Escape = "Esc",
	Space = "Space",
	Up = "Up",
	Down = "Down",
	Left = "Left",
	Right = "Right",
	Shift = "Shift",
	Control = "Ctrl",
	Alt = "Alt",
}

function Widgets.keybind(parent, opts)
	opts = opts or {}
	local value = opts.default or "None"
	local listening = false

	local row = Instance.new("Frame")
	row.Name = "Keybind"
	row.Size = UDim2.new(1, 0, 0, opts.height or Theme.metrics.rowH)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local title = Widgets.text(row, opts.label or "", 13.5, Theme.colors.text, "medium")
	title.Size = UDim2.new(1, -120, 0, 20)

	local desc = Widgets.text(row, opts.description or "", 11, Theme.colors.textDim, "regular")
	desc.Size = UDim2.new(1, -120, 0, 16)
	desc.Position = UDim2.fromOffset(0, 18)
	desc.Visible = opts.description ~= nil

	local field = Instance.new("TextButton")
	field.Name = "Field"
	field.AutoButtonColor = false
	field.Text = ""
	field.Size = UDim2.fromOffset(108, 26)
	field.Position = UDim2.new(1, -108, 0, 0)
	field.BackgroundColor3 = Theme.colors.glassLight
	field.BackgroundTransparency = 0.2
	field.BorderSizePixel = 0
	field.Parent = row
	round(field, Theme.metrics.radiusSm)
	stroke(field, Theme.colors.glassStroke, 1, 0.5)

	local valueLabel = Widgets.text(field, tostring(value), 11.5, Theme.colors.text, "medium",
		Enum.TextXAlignment.Center)
	valueLabel.Size = UDim2.new(1, -8, 1, 0)
	valueLabel.Position = UDim2.fromOffset(4, 0)

	local api = { frame = row, field = field }

	local function setValue(v, silent)
		value = v
		valueLabel.Text = tostring(v)
		if not silent and opts.onChange then
			opts.onChange(v)
		end
	end

	-- enquanto esta a escutar, a primeira tecla premida define o atalho
	local connection = nil
	local function stopListening()
		listening = false
		if connection ~= nil then
			pcall(function()
				connection:Disconnect()
			end)
			connection = nil
		end
		valueLabel.Text = tostring(value)
		stroke(field, Theme.colors.glassStroke, 1, 0.5)
	end

	field.MouseButton1Click:Connect(function()
		if listening then
			stopListening()
			return
		end
		listening = true
		valueLabel.Text = "..."
		stroke(field, Theme.colors.accentBright, 1, 0.2)

		connection = UIS.InputBegan:Connect(function(input)
			if not listening then
				return
			end
			local kind = safeProp(input, "UserInputType")
			local name = safeProp(input, "KeyCode")
			if type(kind) == "string" then
				name = kind
			elseif name == nil then
				name = kind
			end
			if name == nil then
				return
			end
			local label = KEY_NAMES[tostring(name)] or tostring(name)
			setValue(label)
			stopListening()
		end)
	end)

	api.setValue = setValue
	setValue(value, true)
	return api
end

-- =====================================================================
-- 8. REGISTO DE FEATURES
-- =====================================================================

local Features = {}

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

-- =====================================================================
-- 9. RUNTIME: COMBATE, VISUAIS, DEFINICOES
-- =====================================================================

local Runtime = {}

-- --------------------------------------------------------------- combate

local combatConfig = {
	silentAim = false,
	aimbot = false,
	hitbox = false,
	fov = 120,
	hitChance = 90,
	smooth = 8,
	jitter = 0.35,
	hitboxScale = 1.6,
}

local aimTarget = nil
local expanded = {}
local highlights = {}
local renderConnection = nil
local aimHandlerId = nil
local frameCounter = 0
local noiseSeed = 0
local noiseOffset = { x = 0, y = 0, z = 0 }
local ZERO_VELOCITY = Vector3.new(0, 0, 0)

local enemyBuffer = {}
local enemyCount = 0
local enemyState = {}

local function camera()
	if Workspace == nil then
		return nil
	end
	return safeProp(Workspace, "CurrentCamera")
end

--- O valor e um Vector3?
---
--- No Roblox um Vector3 NAO e uma tabela: type() devolve "vector" ou
--- "userdata". Um teste `type(v) == "table"` passava nos testes (onde o
--- Vector3 e uma tabela) e falhava no executor.
local function isVector3(value)
	if value == nil then
		return false
	end
	local valueType = type(value)
	if valueType == "table" then
		return type(value.X) == "number" and type(value.Y) == "number" and type(value.Z) == "number"
	end
	if valueType == "vector" or valueType == "userdata" then
		local okX, x = pcall(function()
			return value.X
		end)
		local okY, y = pcall(function()
			return value.Y
		end)
		local okZ, z = pcall(function()
			return value.Z
		end)
		return okX and okY and okZ and type(x) == "number" and type(y) == "number" and type(z) == "number"
	end
	return false
end

--- O receiver e o Workspace?
function Runtime.isWorkspace(instance)
	if instance == nil then
		return false
	end
	if instance == WorkspaceRaw or instance == Workspace then
		return true
	end
	local className = safeProp(instance, "ClassName")
	if className == "Workspace" then
		return true
	end
	return type(safeProp(instance, "Raycast")) == "function"
end

--- Limpa o cache de personagens destruidos (respawn).
local pruneCounter = 0

local function pruneStates()
	pruneCounter = pruneCounter + 1
	if pruneCounter < 30 then
		return
	end
	pruneCounter = 0

	for character in pairs(enemyState) do
		if character == nil or safeProp(character, "Parent") == nil then
			enemyState[character] = nil

			local record = expanded[character]
			if record ~= nil then
				for index = 1, #record.parts do
					local part = record.parts[index]
					local size = record.baseSizes[part]
					if part and safeProp(part, "Parent") and size then
						safeSet(part, "Size", size)
					end
					if part and safeProp(part, "Parent") and record.collide[part] ~= nil then
						safeSet(part, "CanCollide", record.collide[part])
					end
				end
				expanded[character] = nil
			end

			local highlight = highlights[character]
			if highlight ~= nil then
				if safeProp(highlight, "Parent") then
					safeCall(function()
						highlight:Destroy()
					end)
				end
				highlights[character] = nil
			end
		end
	end
end

--- Inimigos vivos (buffer reutilizado: zero alocacoes por frame).
local function enemyStates()
	pruneStates()
	enemyCount = 0
	local players = Players
	if players == nil then
		return enemyBuffer, 0
	end
	local list = safeCall(function()
		return players:GetPlayers()
	end)
	if type(list) ~= "table" then
		return enemyBuffer, 0
	end
	local localPlayer = safeProp(players, "LocalPlayer")
	for _, player in ipairs(list) do
		if player ~= localPlayer then
			local character = safeProp(player, "Character")
			if character then
				local cached = enemyState[character]
				if cached == nil then
					cached = {
						humanoid = safeCall(function()
							return character:FindFirstChildOfClass("Humanoid")
						end),
						head = safeCall(function()
							return character:FindFirstChild("Head")
						end),
					}
					enemyState[character] = cached
				end
				local humanoid = cached.humanoid
				local head = cached.head
				local health = safeProp(humanoid, "Health")
				if humanoid and head and type(health) == "number" and health > 0 then
					enemyCount = enemyCount + 1
					local entry = enemyBuffer[enemyCount]
					if entry == nil then
						entry = { player = nil, character = nil, humanoid = nil, head = nil }
						enemyBuffer[enemyCount] = entry
					end
					entry.player = player
					entry.character = character
					entry.humanoid = humanoid
					entry.head = head
				end
			end
		end
	end
	return enemyBuffer, enemyCount
end

--- Angulo (graus) entre o olhar da camara e um ponto do mundo.
local function angleTo(point)
	local cam = camera()
	if not cam then
		return 180
	end
	local cf = safeProp(cam, "CFrame")
	if cf == nil then
		return 180
	end
	local origin = safeProp(cf, "Position")
	local look = safeProp(cf, "LookVector")
	if origin == nil or look == nil then
		return 180
	end
	local delta = point - origin
	local distance = safeProp(delta, "Magnitude")
	if type(distance) ~= "number" or distance < 0.001 then
		return 0
	end
	local unit = safeProp(delta, "Unit")
	if unit == nil then
		return 0
	end
	-- Dot e um METODO (look:Dot(unit)), nao uma propriedade
	local dot = safeCall(function()
		return look:Dot(unit)
	end)
	if type(dot) ~= "number" then
		return 0
	end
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
	local bestAngle = combatConfig.fov
	local list, count = enemyStates()
	for index = 1, count do
		local enemy = list[index]
		local angle = angleTo(safeProp(enemy.head, "Position"))
		if angle < bestAngle then
			best = enemy
			bestAngle = angle
		end
	end
	return best, bestAngle
end

--- Desvio lento e continuo (como um jogador a corrigir a mira).
local function updateNoise()
	frameCounter = frameCounter + 1
	if frameCounter % 7 ~= 0 then
		return
	end
	noiseSeed = (noiseSeed * 1103515245 + 12345) % 2147483648
	local r1 = (noiseSeed % 1000) / 1000 - 0.5
	noiseSeed = (noiseSeed * 1103515245 + 12345) % 2147483648
	local r2 = (noiseSeed % 1000) / 1000 - 0.5
	noiseSeed = (noiseSeed * 1103515245 + 12345) % 2147483648
	local r3 = (noiseSeed % 1000) / 1000 - 0.5
	noiseOffset.x = r1 * combatConfig.jitter
	noiseOffset.y = r2 * combatConfig.jitter
	noiseOffset.z = r3 * combatConfig.jitter
end

local function aimPoint(headPosition)
	if combatConfig.jitter <= 0 then
		return headPosition
	end
	return headPosition + Vector3.new(noiseOffset.x, noiseOffset.y, noiseOffset.z)
end

--- Reescreve os argumentos de um raycast para o Head do alvo.
local function rewriteAim(self, method, args)
	if not combatConfig.silentAim then
		return false
	end
	if not Runtime.isWorkspace(self) then
		return false
	end
	if method ~= "Raycast" and method ~= "FindPartOnRayWithIgnoreList" then
		return false
	end

	local current = aimTarget
	if current == nil then
		current = pickTarget()
		if current == nil then
			return false
		end
	end
	if math.random() * 100 > combatConfig.hitChance then
		return false
	end

	local headPosition = aimPoint(safeProp(current.head, "Position"))
	if headPosition == nil then
		return false
	end

	local newArgs = {}
	for index = 1, args.n do
		newArgs[index] = args[index]
	end
	newArgs.n = args.n

	if method == "Raycast" then
		local origin = args[1]
		local direction = args[2]
		if not isVector3(origin) or not isVector3(direction) then
			return false
		end
		local delta = headPosition - origin
		local magnitude = safeProp(delta, "Magnitude")
		if type(magnitude) ~= "number" or magnitude < 0.001 then
			return false
		end
		local unit = safeProp(delta, "Unit")
		newArgs[2] = unit * safeProp(direction, "Magnitude")
		return true, newArgs
	end

	local ray = args[1]
	local ignore = args[2]
	local rayOrigin = safeProp(ray, "Origin")
	local rayDirection = safeProp(ray, "Direction")
	if not isVector3(rayOrigin) or not isVector3(rayDirection) then
		return false
	end
	local delta = headPosition - rayOrigin
	local magnitude = safeProp(delta, "Magnitude")
	if type(magnitude) ~= "number" or magnitude < 0.001 then
		return false
	end
	newArgs[1] = Ray.new(rayOrigin, safeProp(delta, "Unit") * safeProp(rayDirection, "Magnitude"))

	if type(ignore) == "table" then
		local filtered = {}
		for _, item in ipairs(ignore) do
			if item ~= current.character then
				filtered[#filtered + 1] = item
			end
		end
		newArgs[2] = filtered
	end
	return true, newArgs
end

--- Partes que definem a hitbox.
local HITBOX_PARTS = { "HumanoidRootPart", "Head", "UpperTorso", "Torso" }

local function expandCharacter(character)
	local record = expanded[character]
	if record == nil then
		record = { parts = {}, baseSizes = {}, targetSizes = {}, collide = {}, scale = nil }
		expanded[character] = record
	end

	if #record.parts == 0 then
		for _, name in ipairs(HITBOX_PARTS) do
			local part = safeCall(function()
				return character:FindFirstChild(name)
			end)
			if part and safeProp(part, "ClassName") == "BasePart" then
				record.baseSizes[part] = safeProp(part, "Size")
				record.parts[#record.parts + 1] = part
				record.collide[part] = safeProp(part, "CanCollide")
			end
		end
	end

	local scale = combatConfig.hitboxScale
	if record.scale ~= scale then
		record.scale = scale
		record.targetSizes = {}
	end

	local parts = record.parts
	for index = 1, #parts do
		local part = parts[index]
		local size = record.baseSizes[part]
		if size ~= nil and safeProp(part, "Parent") ~= nil then
			local target = record.targetSizes[part]
			if target == nil then
				target = Vector3.new(size.X * scale, size.Y * scale, size.Z * scale)
				record.targetSizes[part] = target
			end
			local current = safeProp(part, "Size")
			if current == nil or current.X ~= target.X or current.Y ~= target.Y or current.Z ~= target.Z then
				safeSet(part, "Size", target)
			end
			if safeProp(part, "CanCollide") then
				safeSet(part, "CanCollide", false)
			end
		end
	end
end

--- Trava a velocidade: sem isto a fisica atira o alvo para o ar.
local function lockVelocity(character)
	local root = safeCall(function()
		return character:FindFirstChild("HumanoidRootPart")
	end)
	if not root then
		return
	end
	local velocity = safeProp(root, "AssemblyLinearVelocity")
	if velocity and safeProp(velocity, "Magnitude") and velocity.Magnitude > 0.01 then
		safeSet(root, "AssemblyLinearVelocity", ZERO_VELOCITY)
	end
	local angular = safeProp(root, "AssemblyAngularVelocity")
	if angular and safeProp(angular, "Magnitude") and angular.Magnitude > 0.01 then
		safeSet(root, "AssemblyAngularVelocity", ZERO_VELOCITY)
	end
end

--- Destaque vermelho a indicar a hitbox expandida.
local function markTarget(character)
	if highlights[character] then
		return
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "NexusHitbox"
	highlight.Adornee = character
	highlight.FillColor = Color3.fromRGB(255, 60, 60)
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Color3.fromRGB(255, 40, 40)
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character
	Stealth.hide(highlight)
	highlights[character] = highlight
end

local function hitboxStep()
	if not combatConfig.hitbox then
		return
	end
	local list, count = enemyStates()
	for index = 1, count do
		local enemy = list[index]
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
end

local function aimbotStep(dt)
	if not combatConfig.aimbot then
		return
	end
	local cam = camera()
	if not cam then
		return
	end
	local cf = safeProp(cam, "CFrame")
	if cf == nil then
		return
	end

	local current = aimTarget
	if current == nil then
		current = pickTarget()
		if current == nil then
			return
		end
		aimTarget = current
	end

	local headPosition = aimPoint(safeProp(current.head, "Position"))
	if headPosition == nil then
		return
	end
	local origin = safeProp(cf, "Position")
	local goal = CFrame.lookAt(origin, headPosition)
	local alpha = math.clamp(dt * combatConfig.smooth, 0, 1)
	safeSet(cam, "CFrame", cf:Lerp(goal, alpha))
end

function Runtime.ensureRenderLoop()
	if renderConnection ~= nil then
		return
	end
	renderConnection = RunService.RenderStepped:Connect(function(dt)
		updateNoise()
		frameCounter = frameCounter + 1
		if frameCounter % 3 == 0 then
			local picked = pickTarget()
			if picked ~= nil then
				aimTarget = picked
			end
		end
		aimbotStep(dt)
		hitboxStep()
	end)
end

function Runtime.setSilentAim(enabled)
	combatConfig.silentAim = enabled == true
	if combatConfig.silentAim then
		if aimHandlerId == nil then
			aimHandlerId = Stealth.onNameCall(rewriteAim)
		end
	else
		if aimHandlerId ~= nil then
			Stealth.offNameCall(aimHandlerId)
			aimHandlerId = nil
		end
	end
end

function Runtime.setAimbot(enabled)
	combatConfig.aimbot = enabled == true
	if combatConfig.aimbot then
		Runtime.ensureRenderLoop()
	else
		aimTarget = nil
	end
end

function Runtime.setHitbox(enabled)
	combatConfig.hitbox = enabled == true
	if not combatConfig.hitbox then
		for character, record in pairs(expanded) do
			for index = 1, #record.parts do
				local part = record.parts[index]
				local size = record.baseSizes[part]
				if part and safeProp(part, "Parent") and size then
					safeSet(part, "Size", size)
				end
				if part and safeProp(part, "Parent") and record.collide[part] ~= nil then
					safeSet(part, "CanCollide", record.collide[part])
				end
			end
		end
		expanded = {}
		for _, highlight in pairs(highlights) do
			if safeProp(highlight, "Parent") then
				safeCall(function()
					highlight:Destroy()
				end)
			end
		end
		highlights = {}
		return
	end

	local list, count = enemyStates()
	for index = 1, count do
		local enemy = list[index]
		expandCharacter(enemy.character)
		lockVelocity(enemy.character)
		markTarget(enemy.character)
	end
	Runtime.ensureRenderLoop()
end

-- --------------------------------------------------------------- visuais

local visualConfig = {
	esp = false,
	espBox = true,
	espNames = true,
	espHealth = true,
	fullbright = false,
	noFog = false,
	brightness = 1,
}

local drawings = {}
local tracked = {}
local visualConnection = nil
local lightingConnection = nil
local originalLighting = nil
local fogOriginal = nil
local espFrame = 0

local hasDrawing = type(API.Drawing) == "table" and type(API.Drawing.new) == "function"

local function newDrawing(kind)
	if not hasDrawing then
		return nil
	end
	local ok, drawing = pcall(function()
		return API.Drawing.new(kind)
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

local function hideRecord(record)
	if record == nil then
		return
	end
	if record.box then
		record.box.Visible = false
	end
	if record.name then
		record.name.Visible = false
	end
	if record.health then
		record.health.Visible = false
	end
end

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
		name.Text = safeProp(player, "Name") or ""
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

	record = {
		box = box,
		name = name,
		health = health,
		lastWidth = nil,
		lastHeight = nil,
		lastLeft = nil,
		lastTopY = nil,
		lastNameY = nil,
		lastName = nil,
		lastPercent = nil,
		seenFrame = nil,
	}
	drawings[player] = record
	return record
end

--- Desenha o ESP a partir da posicao do Head e do Root.
local function drawPlayer(state)
	local cam = camera()
	if not cam then
		return
	end
	local cf = safeProp(cam, "CFrame")
	if cf == nil then
		return
	end

	local record = drawingsFor(state.player)
	record.seenFrame = espFrame

	local headPoint = safeCall(function()
		return cam:WorldToViewportPoint(safeProp(state.head, "Position"))
	end)
	local rootPoint = safeCall(function()
		return cam:WorldToViewportPoint(safeProp(state.root, "Position"))
	end)
	if headPoint == nil or rootPoint == nil then
		hideRecord(record)
		return
	end
	if headPoint.Z <= 0 then
		hideRecord(record)
		return
	end

	local topY = math.min(headPoint.Y, rootPoint.Y)
	local bottomY = math.max(headPoint.Y, rootPoint.Y)
	local height = math.max(bottomY - topY, 8)
	local width = math.max(height * 0.55, 6)
	local left = headPoint.X - width / 2

	if record.box then
		if record.lastWidth ~= width or record.lastHeight ~= height then
			record.box.Size = Vector2.new(width, height)
			record.lastWidth = width
			record.lastHeight = height
		end
		if record.lastLeft ~= left or record.lastTopY ~= topY then
			record.box.Position = Vector2.new(left, topY)
			record.lastLeft = left
			record.lastTopY = topY
		end
		record.box.Visible = visualConfig.espBox
	end

	if record.name then
		local playerName = safeProp(state.player, "Name")
		if record.lastName ~= playerName then
			record.name.Text = playerName
			record.lastName = playerName
		end
		if record.lastNameY ~= topY then
			record.name.Position = Vector2.new(headPoint.X, topY - 14)
			record.lastNameY = topY
		end
		record.name.Visible = visualConfig.espNames
	end

	if record.health then
		local health = safeProp(state.humanoid, "Health") or 0
		local maxHealth = safeProp(state.humanoid, "MaxHealth") or 0
		local ratio = maxHealth > 0 and math.clamp(health / maxHealth, 0, 1) or 0
		local barHeight = height * ratio
		local percent = math.floor(ratio * 100)
		if record.lastPercent ~= percent then
			record.lastPercent = percent
			record.health.Color = Color3.fromRGB(
				math.floor(255 * (1 - ratio)),
				math.floor(90 + 165 * ratio),
				math.floor(60)
			)
			record.health.Size = Vector2.new(4, barHeight)
		end
		record.health.Position = Vector2.new(left - 7, bottomY - barHeight)
		record.health.Visible = visualConfig.espHealth
	end
end

--- Fallback sem Drawing API: Highlight + BillboardGui.
local function trackCharacter(character)
	if tracked[character] then
		return
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "NexusESP"
	highlight.Adornee = character
	highlight.FillColor = Theme.colors.accent
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Theme.colors.accentBright
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character

	local tag = Instance.new("BillboardGui")
	tag.Name = "NexusTag"
	tag.Adornee = character
	tag.Size = UDim2.fromOffset(140, 34)
	tag.StudsOffset = Vector3.new(0, 2.4, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 900
	tag.Parent = character

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, 0, 0, 16)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = safeProp(character, "Name") or ""
	nameLabel.TextSize = 12
	nameLabel.TextColor3 = Theme.colors.text
	nameLabel.TextStrokeTransparency = 0.55
	nameLabel.TextStrokeColor3 = Theme.colors.bgDeep
	nameLabel.TextXAlignment = Enum.TextXAlignment.Center
	nameLabel.Parent = tag

	local healthLabel = Instance.new("TextLabel")
	healthLabel.Size = UDim2.new(1, 0, 0, 14)
	healthLabel.Position = UDim2.fromOffset(0, 16)
	healthLabel.BackgroundTransparency = 1
	healthLabel.Text = "100%"
	healthLabel.TextSize = 10.5
	healthLabel.TextColor3 = Color3.fromRGB(80, 220, 120)
	healthLabel.TextStrokeTransparency = 0.55
	healthLabel.TextStrokeColor3 = Theme.colors.bgDeep
	healthLabel.TextXAlignment = Enum.TextXAlignment.Center
	healthLabel.Parent = tag

	Stealth.hide(highlight)
	Stealth.hide(tag)
	tracked[character] = { highlight = highlight, billboard = tag, health = healthLabel, lastPercent = nil }
end

local function clearTracked()
	for _, entry in pairs(tracked) do
		if entry.highlight and safeProp(entry.highlight, "Parent") then
			safeCall(function()
				entry.highlight:Destroy()
			end)
		end
		if entry.billboard and safeProp(entry.billboard, "Parent") then
			safeCall(function()
				entry.billboard:Destroy()
			end)
		end
	end
	tracked = {}
end

local espBuffer = {}
local espCount = 0
local espState = {}

local function espStates()
	espCount = 0
	local players = Players
	if players == nil then
		return espBuffer, 0
	end
	local list = safeCall(function()
		return players:GetPlayers()
	end)
	if type(list) ~= "table" then
		return espBuffer, 0
	end
	local localPlayer = safeProp(players, "LocalPlayer")
	for _, player in ipairs(list) do
		if player ~= localPlayer then
			local character = safeProp(player, "Character")
			if character then
				local cached = espState[character]
				if cached == nil then
					cached = {
						humanoid = safeCall(function()
							return character:FindFirstChildOfClass("Humanoid")
						end),
						head = safeCall(function()
							return character:FindFirstChild("Head")
						end),
						root = safeCall(function()
							return character:FindFirstChild("HumanoidRootPart")
						end),
					}
					espState[character] = cached
				end
				local health = safeProp(cached.humanoid, "Health")
				if cached.humanoid and cached.head and cached.root and type(health) == "number" and health > 0 then
					espCount = espCount + 1
					local entry = espBuffer[espCount]
					if entry == nil then
						entry = {}
						espBuffer[espCount] = entry
					end
					entry.player = player
					entry.character = character
					entry.humanoid = cached.humanoid
					entry.head = cached.head
					entry.root = cached.root
				end
			end
		end
	end
	return espBuffer, espCount
end

local function espStep()
	if not visualConfig.esp then
		return
	end
	espFrame = espFrame + 1

	local list, count = espStates()

	if hasDrawing then
		for index = 1, count do
			drawPlayer(list[index])
		end
		for _, record in pairs(drawings) do
			if record.seenFrame ~= espFrame then
				hideRecord(record)
			end
		end
		return
	end

	for index = 1, count do
		local state = list[index]
		trackCharacter(state.character)
		local entry = tracked[state.character]
		if entry and entry.health then
			local health = safeProp(state.humanoid, "Health") or 0
			local maxHealth = safeProp(state.humanoid, "MaxHealth") or 0
			local ratio = maxHealth > 0 and math.clamp(health / maxHealth, 0, 1) or 0
			local percent = math.floor(ratio * 100)
			if entry.lastPercent ~= percent then
				entry.lastPercent = percent
				entry.health.Text = string.format("%d%%", percent)
			end
		end
	end
end

local function captureLighting()
	if originalLighting or Lighting == nil then
		return
	end
	originalLighting = {
		clockTime = safeProp(Lighting, "ClockTime"),
		brightness = safeProp(Lighting, "Brightness"),
		ambient = safeProp(Lighting, "Ambient"),
		outdoorAmbient = safeProp(Lighting, "OutdoorAmbient"),
		globalShadows = safeProp(Lighting, "GlobalShadows"),
	}
end

local function restoreLighting()
	if not originalLighting or Lighting == nil then
		originalLighting = nil
		return
	end
	safeSet(Lighting, "ClockTime", originalLighting.clockTime)
	safeSet(Lighting, "Brightness", originalLighting.brightness)
	safeSet(Lighting, "Ambient", originalLighting.ambient)
	safeSet(Lighting, "OutdoorAmbient", originalLighting.outdoorAmbient)
	safeSet(Lighting, "GlobalShadows", originalLighting.globalShadows)
	originalLighting = nil
end

local function lightingStep()
	if Lighting == nil then
		return
	end
	if visualConfig.fullbright then
		safeSet(Lighting, "ClockTime", 14)
		safeSet(Lighting, "Brightness", 3)
		safeSet(Lighting, "Ambient", Color3.fromRGB(178, 178, 178))
		safeSet(Lighting, "OutdoorAmbient", Color3.fromRGB(178, 178, 178))
		safeSet(Lighting, "GlobalShadows", false)
	elseif visualConfig.brightness ~= nil then
		safeSet(Lighting, "Brightness", visualConfig.brightness)
	end

	if visualConfig.noFog then
		for _, name in ipairs({ "Atmosphere", "FogEffect", "Clouds" }) do
			local obj = safeCall(function()
				return Lighting:FindFirstChild(name)
			end)
			if obj and safeProp(obj, "Parent") then
				if fogOriginal == nil then
					fogOriginal = {}
				end
				if fogOriginal[name] == nil then
					fogOriginal[name] = obj
				end
				safeSet(obj, "Parent", nil)
			end
		end
	end
end

function Runtime.setESP(enabled)
	visualConfig.esp = enabled == true
	if not visualConfig.esp then
		for _, record in pairs(drawings) do
			removeDrawing(record.box)
			removeDrawing(record.name)
			removeDrawing(record.health)
		end
		drawings = {}
		clearTracked()
		return
	end
	if visualConnection == nil then
		visualConnection = RunService.RenderStepped:Connect(espStep)
	end
end

function Runtime.setESPBox(enabled)
	visualConfig.espBox = enabled == true
end

function Runtime.setESPNames(enabled)
	visualConfig.espNames = enabled == true
end

function Runtime.setESPHealth(enabled)
	visualConfig.espHealth = enabled == true
end

function Runtime.setFullbright(enabled)
	captureLighting()
	visualConfig.fullbright = enabled == true
	if visualConfig.fullbright then
		if lightingConnection == nil then
			lightingConnection = RunService.Heartbeat:Connect(lightingStep)
		end
	else
		restoreLighting()
	end
end

function Runtime.setNoFog(enabled)
	visualConfig.noFog = enabled == true
	if visualConfig.noFog then
		if lightingConnection == nil then
			lightingConnection = RunService.Heartbeat:Connect(lightingStep)
		end
		return
	end
	if fogOriginal then
		for _, obj in pairs(fogOriginal) do
			if obj and safeProp(obj, "Parent") == nil then
				safeSet(obj, "Parent", Lighting)
			end
		end
		fogOriginal = nil
	end
end

function Runtime.setBrightness(value)
	visualConfig.brightness = value
	captureLighting()
	if not visualConfig.fullbright and Lighting ~= nil then
		safeSet(Lighting, "Brightness", value)
	end
end

function Runtime.setFieldOfView(value)
	local cam = camera()
	if cam then
		safeSet(cam, "FieldOfView", value)
	end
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
-- 10. JANELA (UI) - arraste, abas com UIListLayout, UIScale
-- =====================================================================

local Window = {}

Window.TABS = {
	{ id = "combat", label = "Combat", icon = "crosshair" },
	{ id = "visuals", label = "Visuals", icon = "eye" },
	{ id = "misc", label = "World", icon = "globe" },
}

-- As abas dependem da plataforma: no PC ha uma aba de keybinds, no
-- telemóvel o espaco e precious e o FOV Circle fica fixo no centro.
local IS_MOBILE = false
if UIS then
	IS_MOBILE = safeProp(UIS, "TouchEnabled") == true and safeProp(UIS, "MouseEnabled") ~= true
end

Window.IS_MOBILE = IS_MOBILE

if not IS_MOBILE then
	Window.TABS[#Window.TABS + 1] = { id = "keybinds", label = "Keys", icon = "gear" }
end

-- ordem das seccoes dentro de cada aba
Window.SECTIONS = {
	combat = {
		{ name = "Aimbot" },
		{ name = "Silent Aim" },
		{ name = "Gun Mods" },
	},
	visuals = {
		{ name = "Player ESP" },
		{ name = "NPC ESP" },
		{ name = "Object ESP" },
		{ name = "Environment" },
		{ name = "Custom Crosshair" },
	},
	misc = {
		{ name = "Player" },
		{ name = "Utility" },
		{ name = "Config" },
		{ name = "Protection" },
	},
	keybinds = {
		{ name = "Hotkeys" },
	},
}

--- ARRASTE reutilizavel (janela e botao flutuante).
---
--- - InputBegan no objecto (ou no handle) inicia o arraste
--- - InputChanged no UserInputService move o objecto
--- - InputEnded no UserInputService termina
---
--- Funciona com MouseButton1 (PC) e Touch (mobile). O clamp usa o
--- AnchorPoint: a posicao e o ponto de ancoragem, nao o canto.
---
--- @param gui Instance o objecto a mover
--- @param opts {handle, threshold, onTap, canStart}
local function makeDraggable(gui, opts)
	opts = opts or {}
	local handle = opts.handle or gui
	local threshold = opts.threshold or 0

	local state = {
		dragging = false,
		distance = 0,
		startPointer = Vector2.zero,
		startPosition = UDim2.fromScale(0, 0),
	}

	local function begin(input)
		state.dragging = true
		state.distance = 0
		state.startPointer = input.Position
		state.startPosition = gui.Position
	end

	local function move(input)
		if not state.dragging then
			return
		end
		local parent = safeProp(gui, "Parent")
		if parent == nil then
			return
		end

		local deltaX = input.Position.X - state.startPointer.X
		local deltaY = input.Position.Y - state.startPointer.Y
		state.distance = math.sqrt(deltaX * deltaX + deltaY * deltaY)

		local parentSize = safeProp(parent, "AbsoluteSize") or Vector2.new(1280, 720)
		local size = safeProp(gui, "AbsoluteSize") or Vector2.new(0, 0)
		local anchor = safeProp(gui, "AnchorPoint") or Vector2.new(0, 0)

		local baseX = state.startPosition.X.Scale * parentSize.X + state.startPosition.X.Offset
		local baseY = state.startPosition.Y.Scale * parentSize.Y + state.startPosition.Y.Offset

		local minX = anchor.X * size.X
		local maxX = parentSize.X - (1 - anchor.X) * size.X
		if maxX < minX then
			maxX = minX
		end
		local minY = anchor.Y * size.Y
		local maxY = parentSize.Y - (1 - anchor.Y) * size.Y
		if maxY < minY then
			maxY = minY
		end

		gui.Position = UDim2.fromOffset(
			math.clamp(baseX + deltaX, minX, maxX),
			math.clamp(baseY + deltaY, minY, maxY)
		)
	end

	local function finish()
		if not state.dragging then
			return
		end
		state.dragging = false
		if opts.onTap and state.distance <= threshold then
			opts.onTap()
		end
	end

	handle.InputBegan:Connect(function(input)
		if opts.canStart and not opts.canStart() then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			begin(input)
		end
	end)

	UIS.InputChanged:Connect(function(input)
		if not state.dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch then
			move(input)
		end
	end)

	UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			finish()
		end
	end)

	return state
end

--- Cria a janela completa.
function Window.create(screenGui, opts)
	opts = opts or {}

	local root = Instance.new("Frame")
	root.Name = "NexusRoot"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Parent = screenGui

	-- ------------------------------------------------------------ janela
	local window = Instance.new("Frame")
	window.Name = "NexusWindow"
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	window.Position = UDim2.fromScale(0.5, 0.5)
	window.Size = UDim2.fromOffset(Theme.metrics.windowW, Theme.metrics.windowH)
	window.BackgroundColor3 = Theme.colors.panel
	window.BackgroundTransparency = 0.12
	window.BorderSizePixel = 0
	window.Parent = root
	round(window, Theme.metrics.radiusLg)

	stroke(window, Theme.colors.glassStroke, 1, 0.25)
	local windowShadow = Instance.new("UIStroke")
	windowShadow.Color = Theme.colors.accentDeep
	windowShadow.Thickness = 6
	windowShadow.Transparency = 0.75
	windowShadow.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	windowShadow.Parent = window

	-- aurora de fundo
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
	aurora.BackgroundColor3 = Theme.colors.accent
	aurora.BackgroundTransparency = 0.94

	-- ------------------------------------------------- escala responsiva
	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 1
	uiScale.Parent = window

	local baseScale = 1
	local userScale = 1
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
		local cam = camera()
		local viewport = cam and safeProp(cam, "ViewportSize") or Vector2.new(1280, 720)
		local base = math.clamp(viewport.X / 1500, 0.62, 1)
		local mobile = false
		if UIS then
			mobile = safeProp(UIS, "TouchEnabled") == true and safeProp(UIS, "MouseEnabled") ~= true
		end
		if mobile then
			base = base * 0.78
		end
		baseScale = math.clamp(base, 0.5, 1)
		applyScale(false)
	end

	computeScale()

	local lastViewport = (camera() and safeProp(camera(), "ViewportSize")) or Vector2.new(1280, 720)
	if RunService then
		RunService.RenderStepped:Connect(function()
			local cam = camera()
			if cam == nil then
				return
			end
			local viewport = safeProp(cam, "ViewportSize")
			if viewport == nil then
				return
			end
			if viewport.X ~= lastViewport.X or viewport.Y ~= lastViewport.Y then
				lastViewport = viewport
				computeScale()
			end
		end)
	end

	-- ------------------------------------------------------ barra superior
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
	chromeLine.BackgroundColor3 = Theme.colors.accent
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

	local titleText = opts.title or "NEXUSHUB"
	local titleWidth = math.max(#titleText * 8, 40)

	local title = Widgets.text(chrome, titleText, 12, Theme.colors.text, "semibold")
	title.Size = UDim2.fromOffset(titleWidth, 0)
	title.Position = UDim2.fromOffset(64, 0)
	title.TextXAlignment = Enum.TextXAlignment.Left

	local subtitle = Widgets.text(chrome, opts.subtitle or "EXECUTOR", 9.5, Theme.colors.textFaint, "medium")
	subtitle.Size = UDim2.fromOffset(160, 0)
	subtitle.Position = UDim2.fromOffset(64 + titleWidth + 10, 0)
	subtitle.TextXAlignment = Enum.TextXAlignment.Left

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

	-- ---------------------------------------------------------- sidebar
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
	sideLine.BackgroundColor3 = Theme.colors.accent
	sideLine.BackgroundTransparency = 0.8
	sideLine.BorderSizePixel = 0
	sideLine.Parent = sidebar

	local sideTitle = Widgets.text(sidebar, "MENU", 9.5, Theme.colors.textFaint, "semibold")
	sideTitle.Size = UDim2.fromOffset(120, 0)
	sideTitle.Position = UDim2.fromOffset(20, 16)

	-- lista de abas: UIListLayout + UIPadding (alinhamento automatico)
	local tabList = Instance.new("Frame")
	tabList.Name = "TabList"
	tabList.Size = UDim2.new(1, 0, 1, -52)
	tabList.Position = UDim2.fromOffset(0, 40)
	tabList.BackgroundTransparency = 1
	tabList.Parent = sidebar

	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 6)
	listLayout.Parent = tabList

	local listPadding = Instance.new("UIPadding")
	listPadding.PaddingLeft = UDim.new(0, 10)
	listPadding.PaddingRight = UDim.new(0, 10)
	listPadding.PaddingTop = UDim.new(0, 4)
	listPadding.PaddingBottom = UDim.new(0, 8)
	listPadding.Parent = tabList

	local tabButtons = {}
	local indicator = Instance.new("Frame")
	indicator.Name = "Indicator"
	indicator.Size = UDim2.fromOffset(3, 22)
	indicator.Position = UDim2.fromOffset(6, 44)
	indicator.BackgroundColor3 = Theme.colors.accentBright
	indicator.BorderSizePixel = 0
	indicator.Parent = sidebar
	round(indicator, 2)
	local indicatorGrad = Instance.new("UIGradient")
	indicatorGrad.Color = Theme.accentBar()
	indicatorGrad.Parent = indicator

	for index, tab in ipairs(Window.TABS) do
		local button = Instance.new("TextButton")
		button.Name = tab.label
		button.AutoButtonColor = false
		button.Text = ""
		button.Size = UDim2.new(1, 0, 0, 38)
		button.LayoutOrder = index
		button.BackgroundColor3 = Theme.colors.glassLight
		button.BackgroundTransparency = 1
		button.BorderSizePixel = 0
		button.Parent = tabList
		round(button, Theme.metrics.radiusSm)

		local buttonStroke = stroke(button, Theme.colors.accentBright, 1, 1)

		local iconHolder = Instance.new("Frame")
		iconHolder.Size = UDim2.fromOffset(20, 20)
		iconHolder.Position = UDim2.fromOffset(10, 9)
		iconHolder.BackgroundTransparency = 1
		iconHolder.Parent = button

		local label = Widgets.text(button, tab.label, 13, Theme.colors.textDim, "medium")
		label.Size = UDim2.fromOffset(120, 0)
		label.Position = UDim2.fromOffset(40, 0)

		local key = Widgets.text(button, tostring(index), 9, Theme.colors.textFaint, "medium", Enum.TextXAlignment.Right)
		key.Size = UDim2.fromOffset(24, 0)
		key.Position = UDim2.new(1, -26, 0, 0)

		tabButtons[tab.id] = { button = button, icon = iconHolder, label = label, key = key, stroke = buttonStroke }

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
	end

	-- rodape da sidebar
	local sideFoot = Instance.new("Frame")
	sideFoot.Size = UDim2.new(1, -32, 0, 1)
	sideFoot.BackgroundColor3 = Theme.colors.accent
	sideFoot.BackgroundTransparency = 0.85
	sideFoot.BorderSizePixel = 0
	sideFoot.AnchorPoint = Vector2.new(0, 1)
	sideFoot.Position = UDim2.new(0, 16, 1, -52)
	sideFoot.Parent = sidebar

	local userAvatar = Instance.new("Frame")
	userAvatar.Size = UDim2.fromOffset(28, 28)
	userAvatar.BackgroundColor3 = Theme.colors.accentDeep
	userAvatar.BackgroundTransparency = 0.3
	userAvatar.BorderSizePixel = 0
	userAvatar.AnchorPoint = Vector2.new(0, 1)
	userAvatar.Position = UDim2.new(0, 16, 1, -14)
	userAvatar.Parent = sidebar
	round(userAvatar, 9)
	stroke(userAvatar, Theme.colors.accentBright, 1, 0.5)

	local avatarText = Widgets.text(userAvatar, "N", 10, Theme.colors.accentBright, "semibold", Enum.TextXAlignment.Center)
	avatarText.Size = UDim2.fromScale(1, 1)

	local userName = Widgets.text(sidebar, "Player", 11.5, Theme.colors.text, "medium")
	userName.Size = UDim2.fromOffset(140, 0)
	userName.AnchorPoint = Vector2.new(0, 1)
	userName.Position = UDim2.new(0, 52, 1, -20)

	-- ------------------------------------------------------ area de conteudo
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.Size = UDim2.new(1, -Theme.metrics.sidebarW, 1, -Theme.metrics.chromeH)
	content.Position = UDim2.fromOffset(Theme.metrics.sidebarW, Theme.metrics.chromeH)
	content.BackgroundTransparency = 1
	content.ClipsDescendants = true
	content.Parent = window

	local pages = {}
	local current = nil

	--- Cria (ou devolve) a pagina de uma aba.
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

		local scroll = Instance.new("ScrollingFrame")
		scroll.Name = "Scroll"
		scroll.Size = UDim2.fromScale(1, 1)
		scroll.BackgroundTransparency = 1
		scroll.BorderSizePixel = 0
		scroll.Parent = group
		safeSet(scroll, "ScrollBarThickness", 3)
		safeSet(scroll, "ScrollingDirection", Enum.FillDirection.Vertical)
		pcall(function()
			scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		end)

		local body = Instance.new("Frame")
		body.Name = "Body"
		body.Size = UDim2.new(1, 0, 0, 0)
		body.BackgroundTransparency = 1
		body.Parent = scroll
		pcall(function()
			body.AutomaticSize = Enum.AutomaticSize.Y
		end)

		local layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, Theme.spacing.sm)
		layout.Parent = body

		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, Theme.metrics.contentPad)
		pad.PaddingRight = UDim.new(0, Theme.metrics.contentPad)
		pad.PaddingTop = UDim.new(0, Theme.metrics.contentPad)
		pad.PaddingBottom = UDim.new(0, Theme.metrics.contentPad)
		pad.Parent = body

		pages[id] = { group = group, scroll = scroll, body = body }
		return pages[id]
	end

	--- Mede a altura do conteudo (fallback para motores sem
	--- AutomaticSize).
	---
	--- Nao se usa IsA("GuiObject"): em alguns motores (e no mock do
	--- projecto) IsA so aceita o nome exacto da classe.
	local LAYOUT_CLASSES = {
		UIListLayout = true,
		UIPadding = true,
		UIScale = true,
		UICorner = true,
		UIStroke = true,
		UIGradient = true,
	}

	local function measureBody(body)
		local total = 0
		local count = 0
		for _, child in ipairs(body:GetChildren()) do
			local className = safeProp(child, "ClassName")
			if type(className) == "string" and not LAYOUT_CLASSES[className] then
				local size = safeProp(child, "Size")
				local height = 0
				if size ~= nil then
					height = size.Y.Offset
				end
				if height <= 0 then
					local absolute = safeProp(child, "AbsoluteSize")
					height = absolute and absolute.Y or 0
				end
				total = total + height
				count = count + 1
			end
		end
		if count > 1 then
			total = total + Theme.spacing.sm * (count - 1)
		end
		return total + Theme.metrics.contentPad * 2
	end

	--- Constroi o conteudo de uma aba.
	local function buildPage(id)
		local page = pageFor(id)
		local body = page.body
		local order = 0

		for _, section in ipairs(Window.SECTIONS[id] or {}) do
			local features = Features.forSection(id, section.name)
			if #features > 0 then
				order = order + 1
				local header = Widgets.section(body, section.name)
				header.LayoutOrder = order * 100

				for _, feature in ipairs(features) do
					order = order + 1
					local layoutOrder = order * 100
					if feature.kind == "toggle" then
						local row = Widgets.toggle(body, {
							label = feature.label,
							description = feature.description,
							default = feature.default,
							key = feature.id,
							onChange = feature.onChange,
						})
						row.frame.LayoutOrder = layoutOrder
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
						row.frame.LayoutOrder = layoutOrder
					elseif feature.kind == "button" then
						local button = Widgets.button(body, {
							label = feature.label,
							icon = feature.icon,
							variant = feature.variant or "ghost",
							height = Theme.metrics.controlH,
							onClick = feature.onClick,
						})
						button.LayoutOrder = layoutOrder
					elseif feature.kind == "dropdown" then
						local row = Widgets.dropdown(body, {
							label = feature.label,
							description = feature.description,
							options = feature.options,
							default = feature.default,
							onChange = feature.onChange,
						})
						row.frame.LayoutOrder = layoutOrder
					elseif feature.kind == "color" then
						local row = Widgets.color(body, {
							label = feature.label,
							description = feature.description,
							default = feature.default,
							onChange = feature.onChange,
						})
						row.frame.LayoutOrder = layoutOrder
					elseif feature.kind == "keybind" then
						local row = Widgets.keybind(body, {
							label = feature.label,
							description = feature.description,
							default = feature.default,
							onChange = feature.onChange,
						})
						row.frame.LayoutOrder = layoutOrder
					end
				end
			end
		end

		local height = measureBody(body)
		safeSet(body, "Size", UDim2.new(1, 0, 0, height))
		safeSet(page.scroll, "CanvasSize", UDim2.new(0, 0, 0, height))
		return page
	end

	local function setActiveTab(id)
		for tabId, entry in pairs(tabButtons) do
			local active = tabId == id
			entry.button:SetAttribute("active", active)
			Anim.tween(entry.button, 0.22, {
				BackgroundTransparency = active and 0.68 or 1,
				BackgroundColor3 = active and Theme.colors.accent or Theme.colors.glassLight,
			}, "sine")
			Anim.tween(entry.stroke, 0.22, { Transparency = active and 0.25 or 1 }, "sine")
			Anim.tween(entry.label, 0.22, { TextColor3 = active and Theme.colors.text or Theme.colors.textDim }, "sine")
			Anim.tween(entry.key, 0.22, { TextColor3 = active and Theme.colors.accentBright or Theme.colors.textFaint }, "sine")
		end
	end

	--- Move o indicador para a aba activa.
	---
	--- A posicao vem do UIListLayout (o botao e o filho da lista), por
	--- isso o indicador acompanha qualquer mudanca de layout.
	local function syncIndicator(instant)
		local entry = tabButtons[current]
		if entry == nil then
			return
		end
		local button = entry.button
		local position = safeProp(button, "Position")
		local size = safeProp(button, "Size")
		if position == nil or size == nil then
			return
		end
		local y = tabList.Position.Y.Offset + position.Y.Offset + (size.Y.Offset - indicator.Size.Y.Offset) / 2
		if instant then
			Anim.snap(indicator, { Position = UDim2.fromOffset(6, y) })
		else
			Anim.tween(indicator, 0.28, { Position = UDim2.fromOffset(6, y) }, "back")
		end
	end

	--- Troca de aba com transicao (slide + fade).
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
					previous.group.Position = UDim2.fromOffset(0, 0)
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
		syncIndicator(false)
	end

	for _, tab in ipairs(Window.TABS) do
		buildPage(tab.id)
	end

	-- aba inicial
	switchTo(Window.TABS[1].id)

	-- --------------------------------------------------------- arrastar
	-- O botao de fechar esta dentro da barra: sem esta guarda, clicar
	-- nele iniciava tambem o arraste (o InputBegan do filho corre antes
	-- do do pai, por isso a flag e consumida no inicio do arraste).
	--
	-- A flag tem de voltar a false no fim do frame: se o utilizador
	-- carregar no botao e largar fora dele, o MouseButton1Click nunca
	-- dispara e a janela ficava (para sempre) sem poder ser arrastada.
	local suppressDrag = false
	closeBtn.InputBegan:Connect(function()
		suppressDrag = true
		task.defer(function()
			suppressDrag = false
		end)
	end)

	local windowDrag = makeDraggable(window, {
		handle = chrome,
		canStart = function()
			return not suppressDrag
		end,
	})

	-- ------------------------------------------------------- FOV Circle
	--
	-- No telemóvel nao ha FOV slider nem hotkeys: o circulo do FOV fica
	-- fixo no centro do ecra, para se saber onde a mira vai buscar.
	-- E apenas um elemento de interface (a matematica do FOV e do
	-- silent aim fica para depois).
	local fovCircle = nil
	if Window.IS_MOBILE then
		fovCircle = Instance.new("Frame")
		fovCircle.Name = "NexusFovCircle"
		fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
		fovCircle.Position = UDim2.fromScale(0.5, 0.5)
		fovCircle.Size = UDim2.fromOffset(220, 220)
		fovCircle.BackgroundTransparency = 1
		fovCircle.BorderSizePixel = 0
		fovCircle.ZIndex = 5
		fovCircle.Parent = screenGui
		round(fovCircle, 110)

		stroke(fovCircle, Theme.colors.accent, 1.5, 0.55)
		local fovGradient = Instance.new("UIGradient")
		fovGradient.Color = Theme.accentBar()
		fovGradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(1, 0.85),
		})
		fovGradient.Parent = fovCircle
	end

	-- --------------------------------------------------------- watermark
	--
	-- Texto discreto no canto superior: identifica o script sem tapar
	-- a visao (transparencia alta, tamanho pequeno).
	local watermark = Instance.new("TextLabel")
	watermark.Name = "NexusWatermark"
	watermark.BackgroundTransparency = 1
	watermark.Text = "NexusHub | Project Delta"
	watermark.TextSize = 12
	watermark.TextColor3 = Theme.colors.accentBright
	watermark.TextTransparency = 0.45
	watermark.Font = Theme.getFont("medium")
	watermark.TextXAlignment = Enum.TextXAlignment.Left
	watermark.TextYAlignment = Enum.TextYAlignment.Center
	watermark.Size = UDim2.fromOffset(210, 18)
	watermark.Position = UDim2.fromOffset(14, 10)
	watermark.ZIndex = 8
	watermark.Parent = screenGui

	-- ------------------------------------------------- botao flutuante
	local fab = Instance.new("TextButton")
	fab.Name = "NexusFab"
	fab.AutoButtonColor = false
	fab.Text = ""
	fab.AnchorPoint = Vector2.new(1, 1)
	fab.Position = UDim2.new(1, -28, 1, -28)
	fab.Size = UDim2.fromOffset(52, 52)
	fab.BackgroundColor3 = Theme.colors.accent
	fab.BackgroundTransparency = 0.12
	fab.BorderSizePixel = 0
	fab.ZIndex = 10
	fab.Parent = screenGui
	round(fab, 26)

	stroke(fab, Theme.colors.accentBright, 1.5, 0.15)
	local fabShadow = Instance.new("UIStroke")
	fabShadow.Color = Theme.colors.accent
	fabShadow.Thickness = 8
	fabShadow.Transparency = 0.8
	fabShadow.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	fabShadow.Parent = fab

	local fabGrad = Instance.new("UIGradient")
	fabGrad.Color = Theme.accentBar()
	fabGrad.Parent = fab

	local fabLabel = Widgets.text(fab, "N", 18, Theme.colors.text, "bold", Enum.TextXAlignment.Center)
	fabLabel.Size = UDim2.fromScale(1, 1)
	fabLabel.ZIndex = 11

	-- o FAB tem a sua propria escala (esta fora da janela)
	local fabScale = Instance.new("UIScale")
	fabScale.Scale = 1
	fabScale.Parent = fab

	-- -------------------------------------------------- abrir e fechar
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

	-- O FAB e arrastavel E clicavel: o threshold distingue as duas coisas
	-- (sem threshold, arrastar abria/fechava o menu).
	local fabDrag = makeDraggable(fab, {
		threshold = 8,
		onTap = function()
			setOpen(not open)
		end,
	})

	closeBtn.MouseButton1Click:Connect(function()
		suppressDrag = false
		setOpen(false)
		if opts.onClose then
			opts.onClose()
		end
	end)

	-- ------------------------------------------------ animacao de entrada
	Anim.snap(uiScale, { Scale = 0.88 })
	Anim.snap(window, { BackgroundTransparency = 0.6 })
	task.delay(0.05, function()
		Anim.tween(uiScale, 0.5, { Scale = scaleValue }, "back")
		Anim.tween(window, 0.4, { BackgroundTransparency = 0.12 }, "sine")
	end)

	-- o indicador e posicionado depois do primeiro layout
	task.defer(function()
		syncIndicator(true)
	end)

	Window.instance = {
		root = root,
		window = window,
		chrome = chrome,
		sidebar = sidebar,
		tabList = tabList,
		content = content,
		fab = fab,
		uiScale = uiScale,
		fabScale = fabScale,
		fovCircle = fovCircle,
		watermark = watermark,
		isMobile = Window.IS_MOBILE,
		tabButtons = tabButtons,
		indicator = indicator,
		windowDrag = windowDrag,
		fabDrag = fabDrag,
		setOpen = setOpen,
		isOpen = function()
			return open
		end,
		switchTo = switchTo,
		pageBody = function(id)
			return pageFor(id).body
		end,
		setScale = function(value)
			userScale = math.clamp(value, 0.45, 1.15)
			applyScale(false)
		end,
		getScale = function()
			return userScale
		end,
		setOpacity = function(value)
			Anim.snap(window, { BackgroundTransparency = math.clamp(value, 0, 0.7) })
		end,
		destroy = function()
			if fab then
				safeCall(function()
					fab:Destroy()
				end)
			end
			if root then
				safeCall(function()
					root:Destroy()
				end)
			end
		end,
	}

	return Window.instance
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
		local circle = Window.instance and Window.instance.fovCircle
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
