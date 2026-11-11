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
