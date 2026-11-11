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
