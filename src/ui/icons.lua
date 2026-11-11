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
