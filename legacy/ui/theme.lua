--[[
    legacy/ui/theme.lua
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

	if face == nil then
		-- ultimo recurso: qualquer membro de Enum.Font serve
		face = resolveFallbackFont("regular")
	end

	fontCache[key] = face
	return face
end

--- Aplica uma fonte a um GuiObject.
---
--- A atribuicao de `.Font` e a unica que pode rebentar: um Font/FontFace
--- construido numa versao do Roblox diferente da do executor da erro ao
--- ser atribuido ("Unable to assign property Font"). Por isso a
--- atribuicao e feita em pcall, com fallback para um membro de Enum.Font.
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
