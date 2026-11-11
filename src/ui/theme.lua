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
