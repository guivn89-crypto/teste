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
