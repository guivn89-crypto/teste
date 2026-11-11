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
	expo = Enum.EasingStyle.Expo,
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
	regular = Enum.FontFaceWeight.Regular,
	medium = Enum.FontFaceWeight.Medium,
	semibold = Enum.FontFaceWeight.SemiBold,
	bold = Enum.FontFaceWeight.Bold,
}

Theme.fallbackFont = {
	regular = Enum.Font.Gotham,
	medium = Enum.Font.GothamMedium,
	semibold = Enum.Font.GothamSemibold,
	bold = Enum.Font.GothamBold,
}

local fontCache = {}

--- Devolve um FontFace (Inter) com fallback para Enum.Font.
--- Roblox distribuicao antiga nao tem FontFace: nesse caso devolve Enum.Font.
function Theme.getFont(weight)
	local key = weight or "regular"
	if fontCache[key] ~= nil then
		return fontCache[key]
	end
	local face = nil
	if FontFace ~= nil then
		local ok, made = pcall(function()
			return FontFace.new(Theme.font.family, Theme.font[key] or Theme.font.regular)
		end)
		if ok and made then
			face = made
		end
	end
	if face == nil then
		face = Theme.fallbackFont[key] or Theme.fallbackFont.regular
	end
	fontCache[key] = face
	return face
end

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
--- Ordem: gethui() -> CoreGui -> PlayerGui -> CoreScriptGui.
function Compat.getHudParent()
	if Compat.hasGetHui() then
		local gui = safeCall(function()
			return gethui()
		end)
		if gui then
			return gui, "gethui"
		end
	end

	local coreGui = safeCall(function()
		return game:GetService("CoreGui")
	end)
	if coreGui then
		return coreGui, "CoreGui"
	end

	local playerGui = safeCall(function()
		local player = game:GetService("Players").LocalPlayer
		return player:FindFirstChildOfClass("PlayerGui")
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
	desc.Position = UDim2.fromScale(0, 0)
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
	desc.Position = UDim2.fromScale(0, 0)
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
	button.Size = opts.size or UDim2.fromScale(1, 0)
	button.Height = opts.height or Theme.metrics.controlH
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

    Cada aba e dividida em seccoes com ordem fixa. As features de cada
    seccao viram widgets (toggle / slider / botao) ordenados pelo campo
    `order` do descriptor.
]]

local Theme = require("src/ui/theme")
local Widgets = require("src/ui/widgets")
local Features = require("src/features/registry")

local Tabs = {}

-- seccoes por aba, na ordem em que aparecem no menu
local SECTIONS = {
	main = {
		{ name = "Combat", features = { "auto_farm", "kill_all" } },
		{ name = "Automation", features = { "anti_aim" } },
	},
	visuals = {
		{ name = "Overlay", features = { "esp", "esp_names", "fov" } },
		{ name = "Lighting", features = { "fullbright", "no_fog", "bloom", "brightness" } },
	},
	settings = {
		{ name = "Interface", features = { "ui_scale", "ui_opacity", "ui_animations" } },
		{ name = "Performance", features = { "ui_speed", "ui_fps" } },
	},
	misc = {
		{ name = "Utilities", features = { "misc_discord", "misc_jobid" } },
		{ name = "Session", features = { "misc_reconnect", "misc_info" } },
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
		order = order + 1
		local header = Widgets.section(body, section.name)
		header.LayoutOrder = order * 100

		for _, featureId in ipairs(section.features) do
			local feature = Features.get(featureId)
			if feature then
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
    ESP (highlight + nametag), Fullbright, No Shadows, No Fog, Bloom, FOV.
]]

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")

local Features = require("src/features/registry")
local Theme = require("src/ui/theme")
local Notify = require("src/ui/notify")

local VisualFeatures = {}

local espActive = false
local tracked = {}
local connections = {}
local originalLighting = nil

local function clearTracked()
	for _, obj in pairs(tracked) do
		if obj and obj.Parent then
			obj:Destroy()
		end
	end
	tracked = {}
end

local function isLocalPlayer(model)
	local player = Players:GetPlayerFromCharacter(model)
	return player == Players.LocalPlayer
end

local function trackCharacter(character)
	if espActive == false then
		return
	end
	if isLocalPlayer(character) then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "HxESP"
	highlight.Adornee = character
	highlight.FillColor = Theme.colors.violet
	highlight.FillTransparency = 0.75
	highlight.OutlineColor = Theme.colors.violetBright
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = character

	local tag = Instance.new("BillboardGui")
	tag.Name = "HxTag"
	tag.Adornee = character:FindFirstChild("Head") or character
	tag.Size = UDim2.fromOffset(140, 34)
	tag.StudsOffset = Vector3.new(0, 2.4, 0)
	tag.AlwaysOnTop = true
	tag.MaxDistance = 900
	tag.Parent = character

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "Name"
	nameLabel.Size = UDim2.new(1, 0, 0, 16)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Theme.getFont("semibold")
	nameLabel.Text = character.Name
	nameLabel.TextSize = 12
	nameLabel.TextColor3 = Theme.colors.text
	nameLabel.TextStrokeTransparency = 0.55
	nameLabel.TextStrokeColor3 = Theme.colors.bgDeep
	nameLabel.TextXAlignment = Enum.TextXAlignment.Center
	nameLabel.Parent = tag

	local distLabel = Instance.new("TextLabel")
	distLabel.Name = "Distance"
	distLabel.Size = UDim2.new(1, 0, 0, 14)
	distLabel.Position = UDim2.fromOffset(0, 16)
	distLabel.BackgroundTransparency = 1
	distLabel.Font = Theme.getFont("regular")
	distLabel.Text = "0m"
	distLabel.TextSize = 10.5
	distLabel.TextColor3 = Theme.colors.pinkBright
	distLabel.TextStrokeTransparency = 0.55
	distLabel.TextStrokeColor3 = Theme.colors.bgDeep
	distLabel.TextXAlignment = Enum.TextXAlignment.Center
	distLabel.Parent = tag

	tracked[character] = { highlight = highlight, tag = tag, dist = distLabel }

	table.insert(connections, RunService.RenderStepped:Connect(function()
		local localChar = Players.LocalPlayer and Players.LocalPlayer.Character
		local localRoot = localChar and localChar:FindFirstChild("HumanoidRootPart")
		local head = character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart")
		if not localRoot or not head or not head:IsA("BasePart") then
			return
		end
		local dist = (head.Position - localRoot.Position).Magnitude
		if distLabel and distLabel.Parent then
			distLabel.Text = string.format("%.0fm", dist)
		end
	end))
end

--- Liga/desliga o ESP.
function VisualFeatures.setESP(enabled)
	espActive = enabled and true or false
	if espActive == false then
		clearTracked()
		for i = #connections, 1, -1 do
			connections[i]:Disconnect()
			table.remove(connections, i)
		end
		Notify.show("ESP disabled", "info")
		return
	end

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= Players.LocalPlayer and player.Character then
			trackCharacter(player.Character)
		end
	end
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and obj:FindFirstChildOfClass("Humanoid") and not isLocalPlayer(obj) then
			trackCharacter(obj)
		end
	end

	table.insert(connections, Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function(character)
			task.wait(0.2)
			trackCharacter(character)
		end)
	end))

	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= Players.LocalPlayer and player.Character then
			task.spawn(function()
				player.CharacterAdded:Connect(function(character)
					task.wait(0.2)
					trackCharacter(character)
				end)
			end)
		end
	end

	Notify.show("ESP enabled", "ok")
end

--- Guarda e restaura os valores de Lighting.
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

--- Fullbright: luz maxima, sem sombras, sem neblina.
function VisualFeatures.setFullbright(enabled)
	captureLighting()
	if enabled then
		Lighting.ClockTime = 14
		Lighting.Brightness = 3
		Lighting.Ambient = Color3.fromRGB(178, 178, 178)
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
		Lighting.GlobalShadows = false
		VisualFeatures.setNoFog(true)
		VisualFeatures.setBloom(true)
		Notify.show("Fullbright enabled", "ok")
	else
		restoreLighting()
		VisualFeatures.setNoFog(false)
		VisualFeatures.setBloom(false)
		Notify.show("Fullbright disabled", "info")
	end
end

--- Remove Atmosphere/Fog/Clouds (guarda os originais).
local fogOriginal = nil
function VisualFeatures.setNoFog(enabled)
	if enabled then
		if not fogOriginal then
			fogOriginal = {}
			for _, name in ipairs({ "Atmosphere", "FogEffect", "Clouds" }) do
				local obj = Lighting:FindFirstChild(name)
				if obj then
					fogOriginal[name] = obj
					obj.Parent = nil
				end
			end
		end
		Notify.show("Fog removed", "ok")
	else
		if fogOriginal then
			for name, obj in pairs(fogOriginal) do
				if obj and not obj.Parent then
					obj.Parent = Lighting
				end
			end
			fogOriginal = nil
		end
	end
end

local bloomOriginal = nil
function VisualFeatures.setBloom(enabled)
	if enabled then
		if not bloomOriginal then
			bloomOriginal = Lighting:FindFirstChildOfClass("BloomEffect")
		end
		local bloom = Lighting:FindFirstChild("HxBloom")
		if not bloom then
			bloom = Instance.new("BloomEffect")
			bloom.Name = "HxBloom"
			bloom.Intensity = 0.6
			bloom.Size = 24
			bloom.Threshold = 0.9
			bloom.Parent = Lighting
		end
		Notify.show("Bloom enabled", "ok")
	else
		local bloom = Lighting:FindFirstChild("HxBloom")
		if bloom then
			bloom:Destroy()
		end
	end
end

--- Campo de visao da camara.
function VisualFeatures.setFOV(value)
	local camera = workspace.CurrentCamera
	if camera then
		camera.FieldOfView = value
	end
end

--- Brilho global.
function VisualFeatures.setBrightness(value)
	captureLighting()
	Lighting.Brightness = value
end

--- Limpa tudo (unload).
function VisualFeatures.cleanup()
	espActive = false
	clearTracked()
	for i = #connections, 1, -1 do
		connections[i]:Disconnect()
		table.remove(connections, i)
	end
	restoreLighting()
	local bloom = Lighting:FindFirstChild("HxBloom")
	if bloom then
		bloom:Destroy()
	end
	if fogOriginal then
		for name, obj in pairs(fogOriginal) do
			if obj and not obj.Parent then
				obj.Parent = Lighting
			end
		end
		fogOriginal = nil
	end
end

Features.register({
	id = "esp",
	tab = "visuals",
	kind = "toggle",
	order = 1,
	label = "ESP Box",
	description = "Highlight + nametag",
	default = false,
	onChange = function(value)
		VisualFeatures.setESP(value)
	end,
})

Features.register({
	id = "esp_names",
	tab = "visuals",
	kind = "toggle",
	order = 2,
	label = "ESP Names",
	description = "Nome e distancia",
	default = true,
	onChange = function(value)
		for character, entry in pairs(tracked) do
			if entry.tag then
				entry.tag.Enabled = value
			end
		end
	end,
})

Features.register({
	id = "fullbright",
	tab = "visuals",
	kind = "toggle",
	order = 3,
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
	kind = "toggle",
	order = 4,
	label = "No Fog",
	description = "Remove Atmosphere e Clouds",
	default = false,
	onChange = function(value)
		VisualFeatures.setNoFog(value)
	end,
})

Features.register({
	id = "bloom",
	tab = "visuals",
	kind = "toggle",
	order = 5,
	label = "Bloom",
	description = "Bloom suave nas luzes",
	default = false,
	onChange = function(value)
		VisualFeatures.setBloom(value)
	end,
})

Features.register({
	id = "fov",
	tab = "visuals",
	kind = "slider",
	order = 6,
	label = "Field of View",
	min = 30,
	max = 120,
	step = 1,
	default = 70,
	format = function(v)
		return string.format("%d", v)
	end,
	onChange = function(value)
		VisualFeatures.setFOV(value)
	end,
})

Features.register({
	id = "brightness",
	tab = "visuals",
	kind = "slider",
	order = 7,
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
    Kill All (NPCs do workspace) e Auto Farm (mira no NPC mais proximo).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Features = require("src/features/registry")
local Notify = require("src/ui/notify")

local Combat = {}

local farmRunning = false
local farmThread = nil

--- Elimina todos os NPCs com Humanoid no workspace.
function Combat.killAll()
	local killed = 0
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") then
			local humanoid = obj:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				local player = Players:GetPlayerFromCharacter(obj)
				if not player then
					humanoid.Health = 0
					killed = killed + 1
				end
			end
		end
	end
	Notify.show(string.format("Kill All: %d NPC eliminados", killed), killed > 0 and "ok" or "info")
end

--- Procura o NPC com Humanoid mais proximo do jogador.
local function nearestNPC()
	local player = Players.LocalPlayer
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	local best, bestDist = nil, math.huge
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") then
			local humanoid = obj:FindFirstChildOfClass("Humanoid")
			local hrp = obj:FindFirstChild("HumanoidRootPart")
			if humanoid and hrp and humanoid.Health > 0 then
				if not Players:GetPlayerFromCharacter(obj) then
					local dist = (hrp.Position - root.Position).Magnitude
					if dist < bestDist then
						best, bestDist = obj, dist
					end
				end
			end
		end
	end
	return best
end

--- Auto Farm: teleporte para o NPC mais proximo e ataca com a ferramenta equipada.
function Combat.setAutoFarm(enabled)
	farmRunning = enabled and true or false
	if farmRunning == false then
		if farmThread then
			task.cancel(farmThread)
			farmThread = nil
		end
		Notify.show("Auto Farm off", "info")
		return
	end

	Notify.show("Auto Farm on", "ok")

	farmThread = task.spawn(function()
		while farmRunning do
			local ok, err = pcall(function()
				local player = Players.LocalPlayer
				local character = player and player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if not root then
					return
				end
				local target = nearestNPC()
				if not target then
					return
				end
				local targetRoot = target:FindFirstChild("HumanoidRootPart")
				if not targetRoot then
					return
				end
				local humanoid = target:FindFirstChildOfClass("Humanoid")
				if humanoid and humanoid.Health <= 0 then
					return
				end
				-- posiciona atras do alvo
				root.CFrame = targetRoot.CFrame * CFrame.new(0, 0, -3.2)
				-- ataca com a ferramenta equipada
				local tool = character:FindFirstChildOfClass("Tool")
				if tool then
					tool:Activate()
				end
			end)
			if not ok then
				-- ignora erros de frame e continua
			end
			task.wait(0.12)
		end
	end)
end

Features.register({
	id = "auto_farm",
	tab = "main",
	kind = "toggle",
	order = 1,
	label = "Auto Farm",
	description = "Perseguicao e ataque automatico",
	default = false,
	onChange = function(value)
		Combat.setAutoFarm(value)
	end,
})

Features.register({
	id = "kill_all",
	tab = "main",
	kind = "button",
	order = 2,
	label = "Kill All",
	description = "Elimina todos os NPCs do mapa",
	icon = "skull",
	onClick = function()
		Combat.killAll()
	end,
})

Features.register({
	id = "anti_aim",
	tab = "main",
	kind = "toggle",
	order = 3,
	label = "Anti-Aim",
	description = "Rotacao continua do character",
	default = false,
	onChange = function(value)
		Combat.setAntiAim(value)
	end,
})

--- Anti-Aim: roda o HumanoidRootPart continuamente.
local antiAimConnection = nil
function Combat.setAntiAim(enabled)
	if enabled then
		if antiAimConnection then
			return
		end
		local angle = 0
		antiAimConnection = RunService.RenderStepped:Connect(function(dt)
			local player = Players.LocalPlayer
			local character = player and player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not root then
				return
			end
			angle = angle + dt * 540
			local cf = root.CFrame
			root.CFrame = CFrame.new(cf.Position) * CFrame.Angles(0, math.rad(angle), 0) * cf.Rotation
		end)
		Notify.show("Anti-Aim on", "ok")
	else
		if antiAimConnection then
			antiAimConnection:Disconnect()
			antiAimConnection = nil
		end
		Notify.show("Anti-Aim off", "info")
	end
end

function Combat.cleanup()
	farmRunning = false
	if farmThread then
		task.cancel(farmThread)
		farmThread = nil
	end
	if antiAimConnection then
		antiAimConnection:Disconnect()
		antiAimConnection = nil
	end
end

return Combat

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

	-- importa os modulos de features para registarem os seus descriptors
	require("src/features/visuals")
	require("src/features/combat")
	require("src/features/settings")
	require("src/features/misc")

	local Settings = require("src/features/settings")

	local screenGui, hudSource = Compat.createScreenGui("MenuHyzerlx")
	local env = Compat.detect()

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
	["src/features/settings"] = "src/features/settings.lua",
	["src/features/misc"] = "src/features/misc.lua",
	["src/init"] = "src/init.lua",
}

local RAW_BASE = "https://raw.githubusercontent.com/pablaogabriel2-arch/Menu-hyzerlx/main/"

local nativeRequire = rawget(_G, "require")
local cache = {}

local function hasFunction(name)
	return type(rawget(_G, name)) == "function"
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
	local ok, content = pcall(rawget(_G, "readfile"), fileFor(path))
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

--- Ambiente onde o loader corre. Em Roblox puro nao existe getfenv/setfenv
--- e os chunks herdam o ambiente global (onde vivem Color3, Instance, game).
--- Onde existem (Luau CLI, alguns executores), os chunks herdam este
--- ambiente para poder injectar mocks nos testes.
local function detectHostEnv()
	local getfenvFn = rawget(_G, "getfenv")
	local setfenvFn = rawget(_G, "setfenv")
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
	local loader = rawget(_G, "loadstring") or rawget(_G, "load")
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
	if hostEnv and type(rawget(_G, "setfenv")) == "function" then
		pcall(function()
			rawget(_G, "setfenv")(chunk, hostEnv)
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
