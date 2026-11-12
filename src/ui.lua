--[[
    src/ui.lua
    ======================================================================

    Camada de interface: tema verde neon, animacoes, icones, toasts,
    widgets (toggle, slider, dropdown, cor, keybind), compatibilidade
    de HUD e a janela (abas, arrastar, UIScale).

    Nao tem logica de jogo: so desenha e devolve os objectos.

    DEPENDENCIAS (partilhadas com os outros modulos do bundle):
      - nenhuma (e a camada de base do bundle)

    EXPORTA:
      - UI.Theme    - paleta, metricas, tipografia
      - UI.Anim     - tweens e easings
      - UI.Icons    - icones vetoriais (primitivas)
      - UI.Notify   - toasts
      - UI.Hud      - contentor do ScreenGui (gethui -> CoreGui -> PlayerGui)
      - UI.Widgets  - os widgets
      - UI.Window   - janela, sidebar, abas, drag, UIScale

    Este ficheiro NAO e um modulo Luau: e concatenado pelo
    build.sh num unico ficheiro (dist/nexus_bundle.lua), que e o
    que se cola no executor. Os nomes (Theme, Anim, Widgets, ...)
    sao partilhados com os outros ficheiros do bundle.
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

-- ----------------------------------------------------------------------
-- CAMERA
--
-- A camara activa (usada pela escala da interface, pelo ESP e pela
-- mira). Vive na camada de base porque e usada por todos os modulos.
-- ----------------------------------------------------------------------

local function camera()
	if Workspace == nil then
		return nil
	end
	return safeProp(Workspace, "CurrentCamera")
end

-- ----------------------------------------------------------------------
-- TABELA PARTILHADA "Runtime"
--
-- O runtime e preenchido pelo modulo de combate (src/combat.lua) e pelo
-- modulo de visuais (src/visuals.lua). E declarado aqui, na camada de
-- base, porque e a primeira coisa a correr no bundle: assim a ordem de
-- concatenacao dos modulos nao importa.
--
-- (Antes isto vivia em src/combat.lua, e o modulo de visuais tinha de
-- vir DEPOIS do de combate - fragil, e quebrava se a ordem mudasse.)
-- ----------------------------------------------------------------------

local Runtime = {}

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


-- ----------------------------------------------------------------------
-- API publica do modulo
-- ----------------------------------------------------------------------

UI = {
	Theme = Theme,
	Anim = Anim,
	Icons = Icons,
	Notify = Notify,
	Hud = Hud,
	Widgets = Widgets,
	Window = Window,
}
