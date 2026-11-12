--[[
    legacy/ui/window.lua
    Shell do menu: janela flutuante, barra lateral com 4 abas, area de conteudo,
    transicao entre abas, drag universal (mouse + touch), UIScale dinamico e
    botao flutuante de toggle.

    Sem CSS: tudo com Frames, UICorner, UIStroke, UIGradient e CanvasGroup.
]]

local Theme = require("legacy/ui/theme")
local Anim = require("legacy/util/anim")
local Widgets = require("legacy/ui/widgets")
local Icons = require("legacy/ui/icons")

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

	stroke(window, Theme.colors.glassStroke, 1, 0.25)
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
	stroke(status, Theme.colors.violetBright, 1, 0.5)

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
		-- A janela tem AnchorPoint no centro (0.5, 0.5), portanto a
		-- posicao e o CENTRO da janela, nao o canto. Os limites tem de
		-- ter em conta metade do tamanho, senao a janela pode sair meio
		-- ecra e deixa de ser arrastavel para o lado.
		local halfW = size.X / 2
		local halfH = size.Y / 2
		local originX = dragOrigin.X.Scale * parentSize.X + dragOrigin.X.Offset
		local originY = dragOrigin.Y.Scale * parentSize.Y + dragOrigin.Y.Offset
		local minX = math.min(halfW, parentSize.X / 2)
		local minY = math.min(halfH, parentSize.Y / 2)
		local maxX = math.max(parentSize.X - halfW, minX)
		local maxY = math.max(parentSize.Y - halfH, minY)
		local x = math.clamp(originX + delta.X, minX, maxX)
		local y = math.clamp(originY + delta.Y, minY, maxY)
		window.Position = UDim2.fromOffset(x, y)
	end

	local function endDrag()
		dragging = false
	end

	-- O botao de fechar esta dentro da barra: sem esta guarda, clicar
	-- nele iniciava tambem o drag (o InputBegan do filho corre antes do
	-- do pai, por isso a flag e consumida aqui).
	local suppressDrag = false
	closeBtn.InputBegan:Connect(function()
		suppressDrag = true
	end)

	chrome.InputBegan:Connect(function(input)
		if suppressDrag then
			suppressDrag = false
			return
		end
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

	stroke(fab, Theme.colors.violetBright, 1.5, 0.15)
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
