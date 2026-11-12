--[[
    tools/mock/roblox.lua
    Mock minimo da API Roblox para correr o Menu-hyzerlx headless.

    Cobre o suficiente para o boot completo do menu correr em Luau CLI:
    Instance, eventos, TweenService (execucao instantanea), servicos basicos,
    Color3/UDim2/Vector2/Vector3, Enum e task.

    O mock nao escreve em _G (readonly no Luau CLI). Expõe `Mock.env`, uma
    tabela de globals, e `Mock.install(env)` que a injeta num ambiente.

    Uso (via tools/test.lua):
        local Roblox = require("tools/mock/roblox")
        local env = Roblox.install()
]]

local Roblox = {}

-- ===================== Color3 =====================
local Color3 = {}
Color3.__index = Color3

-- O motor expoe R, G e B (0..1). O mock mantem tambem r, g, b em
-- minusculas (o codigo antigo do projecto usava-os).
function Color3.fromRGB(r, g, b)
	local rr = r / 255
	local gg = g / 255
	local bb = b / 255
	return setmetatable({
		R = rr, G = gg, B = bb,
		r = rr, g = gg, b = bb,
	}, Color3)
end

function Color3.new(r, g, b)
	return Color3.fromRGB(r * 255, g * 255, b * 255)
end

-- ===================== Vector2 / Vector3 =====================
local Vector2 = {}
Vector2.__index = Vector2
function Vector2.new(x, y)
	return setmetatable({ X = x or 0, Y = y or 0 }, Vector2)
end
Vector2.zero = Vector2.new(0, 0)

-- aritmetica de Vector2 (o motor suporta: e o que o drag da janela usa)
function Vector2.__sub(a, b)
	return Vector2.new(a.X - b.X, a.Y - b.Y)
end
function Vector2.__add(a, b)
	return Vector2.new(a.X + b.X, a.Y + b.Y)
end
function Vector2.__mul(a, b)
	if type(b) == "number" then
		return Vector2.new(a.X * b, a.Y * b)
	end
	return Vector2.new(a.X * b.X, a.Y * b.Y)
end
function Vector2.__tostring(self)
	return string.format("%g, %g", self.X, self.Y)
end

local Vector3 = {}
function Vector3.new(x, y, z)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3)
end
Vector3.zero = Vector3.new(0, 0, 0)

-- propriedades calculadas: Magnitude e Unit
Vector3.__index = function(self, key)
	if key == "Magnitude" then
		return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
	end
	if key == "Unit" then
		local magnitude = math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
		if magnitude == 0 then
			return Vector3.new(0, 0, 0)
		end
		return Vector3.new(self.X / magnitude, self.Y / magnitude, self.Z / magnitude)
	end
	return Vector3[key]
end

function Vector3.magnitude(self)
	return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
end

function Vector3:Dot(other)
	return self.X * other.X + self.Y * other.Y + self.Z * other.Z
end

function Vector3:Lerp(other, alpha)
	return Vector3.new(
		self.X + (other.X - self.X) * alpha,
		self.Y + (other.Y - self.Y) * alpha,
		self.Z + (other.Z - self.Z) * alpha
	)
end
function Vector3.__sub(a, b)
	return Vector3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
function Vector3.__add(a, b)
	return Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
function Vector3.__mul(a, b)
	if type(b) == "number" then
		return Vector3.new(a.X * b, a.Y * b, a.Z * b)
	end
	return Vector3.new(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
function Vector3.__tostring(self)
	return string.format("%g, %g, %g", self.X, self.Y, self.Z)
end

-- ===================== CFrame =====================
-- CFrame minimo: new/lookAt/Angles, Position, LookVector e Lerp.
local CFrame = {}
CFrame.__index = function(self, key)
	if key == "Position" then
		return rawget(self, "_position")
	end
	if key == "LookVector" then
		return rawget(self, "_look")
	end
	return CFrame[key]
end

function CFrame.new(x, y, z)
	local position
	if type(x) == "table" then
		position = x
	else
		position = Vector3.new(x or 0, y or 0, z or 0)
	end
	return setmetatable({ _position = position, _look = Vector3.new(0, 0, -1) }, CFrame)
end

function CFrame.lookAt(origin, target)
	local frame = CFrame.new(origin)
	local direction = target - origin
	local magnitude = direction.Magnitude
	if magnitude > 0 then
		rawset(frame, "_look", Vector3.new(direction.X / magnitude, direction.Y / magnitude, direction.Z / magnitude))
	end
	return frame
end

function CFrame.Angles(rx, ry, rz)
	local frame = CFrame.new(0, 0, 0)
	local pitch = math.cos(ry) * math.sin(rx)
	local yaw = math.sin(ry) * math.cos(rx)
	rawset(frame, "_look", Vector3.new(-math.sin(ry), pitch, -math.cos(ry) * math.cos(rx)))
	return frame
end

function CFrame:Lerp(other, alpha)
	local a = math.clamp(alpha, 0, 1)
	local from = rawget(self, "_position")
	local to = rawget(other, "_position")
	local fromLook = rawget(self, "_look")
	local toLook = rawget(other, "_look")
	local position = Vector3.new(
		from.X + (to.X - from.X) * a,
		from.Y + (to.Y - from.Y) * a,
		from.Z + (to.Z - from.Z) * a
	)
	local look = Vector3.new(
		fromLook.X + (toLook.X - fromLook.X) * a,
		fromLook.Y + (toLook.Y - fromLook.Y) * a,
		fromLook.Z + (toLook.Z - fromLook.Z) * a
	)
	return CFrame.lookAt(position, position + look)
end

function CFrame.ToObjectSpace(self)
	return self
end

-- ===================== Ray =====================
local Ray = {}
Ray.__index = Ray
function Ray.new(origin, direction)
	return setmetatable({ Origin = origin, Direction = direction }, Ray)
end

-- ===================== UDim / UDim2 =====================
local UDim = {}
UDim.__index = UDim
function UDim.new(scale, offset)
	return setmetatable({ Scale = scale or 0, Offset = offset or 0 }, UDim)
end

local UDim2 = {}
UDim2.__index = UDim2
function UDim2.new(xScale, xOffset, yScale, yOffset)
	return setmetatable({
		X = UDim.new(xScale, xOffset),
		Y = UDim.new(yScale, yOffset),
	}, UDim2)
end
function UDim2.fromScale(x, y)
	return UDim2.new(x, 0, y, 0)
end
function UDim2.fromOffset(x, y)
	return UDim2.new(0, x, 0, y)
end

-- ===================== sequencias =====================
local ColorSequence = {}
ColorSequence.__index = ColorSequence
function ColorSequence.new(a, b)
	local points
	if type(a) == "table" and a[1] then
		points = a
	else
		points = {
			{ time = 0, color = a },
			{ time = 1, color = b },
		}
	end
	return setmetatable({ Keypoints = points }, ColorSequence)
end

local NumberSequence = {}
NumberSequence.__index = NumberSequence
function NumberSequence.new(a, b)
	local points
	if type(a) == "table" and a[1] then
		points = a
	else
		points = {
			{ time = 0, value = a },
			{ time = 1, value = b },
		}
	end
	return setmetatable({ Keypoints = points }, NumberSequence)
end

local ColorSequenceKeypoint = {}
ColorSequenceKeypoint.__index = ColorSequenceKeypoint
function ColorSequenceKeypoint.new(time, color)
	return setmetatable({ Time = time, Value = color }, ColorSequenceKeypoint)
end

local NumberSequenceKeypoint = {}
NumberSequenceKeypoint.__index = NumberSequenceKeypoint
function NumberSequenceKeypoint.new(time, value)
	return setmetatable({ Time = time, Value = value }, NumberSequenceKeypoint)
end

-- ===================== Enum =====================
local function enumItem(name, value)
	return { Name = name, Value = value }
end

local Enum = {
	-- Nomes e valores do Roblox real. O mock tem de ser fiel: se tiver
	-- membros que o motor nao tem, o codigo passa nos testes e rebenta
	-- no executor.
	EasingStyle = {
		Linear = enumItem("Linear", 0),
		Sine = enumItem("Sine", 1),
		Back = enumItem("Back", 2),
		Quad = enumItem("Quad", 3),
		Quart = enumItem("Quart", 4),
		Quint = enumItem("Quint", 5),
		Bounce = enumItem("Bounce", 6),
		Elastic = enumItem("Elastic", 7),
		Exponential = enumItem("Exponential", 8),
		Circular = enumItem("Circular", 9),
		Cubic = enumItem("Cubic", 10),
		Bezier = enumItem("Bezier", 11),
		Spring = enumItem("Spring", 12),
	},
	EasingDirection = {
		In = enumItem("In", 0),
		Out = enumItem("Out", 1),
		InOut = enumItem("InOut", 2),
	},
	SortOrder = {
		LayoutOrder = enumItem("LayoutOrder", 0),
		Name = enumItem("Name", 1),
	},
	VerticalAlignment = {
		Top = enumItem("Top", 0),
		Center = enumItem("Center", 1),
		Bottom = enumItem("Bottom", 2),
	},
	HorizontalAlignment = {
		Left = enumItem("Left", 0),
		Center = enumItem("Center", 1),
		Right = enumItem("Right", 2),
	},
	ApplyStrokeMode = {
		Contextual = enumItem("Contextual", 0),
		Border = enumItem("Border", 1),
	},
	HighlightDepthMode = {
		Occluded = enumItem("Occluded", 0),
		AlwaysOnTop = enumItem("AlwaysOnTop", 1),
	},
	ZIndexBehavior = {
		Global = enumItem("Global", 0),
		Sibling = enumItem("Sibling", 1),
	},
	UserInputType = {
		MouseButton1 = enumItem("MouseButton1", 1),
		MouseButton2 = enumItem("MouseButton2", 2),
		MouseMovement = enumItem("MouseMovement", 3),
		Touch = enumItem("Touch", 4),
		Keyboard = enumItem("Keyboard", 5),
		Focus = enumItem("Focus", 6),
		None = enumItem("None", 7),
		Gamepad1 = enumItem("Gamepad1", 8),
		Gamepad2 = enumItem("Gamepad2", 9),
		Gamepad3 = enumItem("Gamepad3", 10),
		Gamepad4 = enumItem("Gamepad4", 11),
		MouseWheel = enumItem("MouseWheel", 12),
		Pan = enumItem("Pan", 13),
		Accelerometer = enumItem("Accelerometer", 14),
		Gyro = enumItem("Gyro", 15),
		Gesture = enumItem("Gesture", 16),
		MIDI = enumItem("MIDI", 17),
	},
	CoreGuiType = {
		All = enumItem("All", 0),
		Chat = enumItem("Chat", 1),
		PlayerList = enumItem("PlayerList", 2),
		Backpack = enumItem("Backpack", 3),
		EmotesMenu = enumItem("EmotesMenu", 4),
		Shop = enumItem("Shop", 5),
		PointerIcon = enumItem("PointerIcon", 6),
	},
	TextXAlignment = {
		Left = enumItem("Left", 0),
		Center = enumItem("Center", 1),
		Right = enumItem("Right", 2),
	},
	TextYAlignment = {
		Top = enumItem("Top", 0),
		Center = enumItem("Center", 1),
		Bottom = enumItem("Bottom", 2),
	},
	TextTruncate = {
		None = enumItem("None", 0),
		AtEnd = enumItem("AtEnd", 1),
		Word = enumItem("Word", 2),
	},
	AutomaticSize = {
		None = enumItem("None", 0),
		X = enumItem("X", 1),
		Y = enumItem("Y", 2),
		XY = enumItem("XY", 3),
	},
	ScaleType = {
		Stretch = enumItem("Stretch", 0),
		Crop = enumItem("Crop", 1),
		Fit = enumItem("Fit", 2),
	},
	FillDirection = {
		Horizontal = enumItem("Horizontal", 0),
		Vertical = enumItem("Vertical", 1),
	},
	Font = {
		Legacy = enumItem("Legacy", 0),
		Arial = enumItem("Arial", 1),
		ArialBold = enumItem("ArialBold", 2),
		SourceSans = enumItem("SourceSans", 3),
		SourceSansBold = enumItem("SourceSansBold", 4),
		SourceSansSemibold = enumItem("SourceSansSemibold", 5),
		SourceSansLight = enumItem("SourceSansLight", 6),
		SourceSansItalic = enumItem("SourceSansItalic", 7),
		Bodhi = enumItem("Bodhi", 8),
		Gotham = enumItem("Gotham", 9),
		GothamMedium = enumItem("GothamMedium", 10),
		GothamBold = enumItem("GothamBold", 11),
		GothamBlack = enumItem("GothamBlack", 12),
		AmaticSC = enumItem("AmaticSC", 14),
		Code = enumItem("Code", 15),
		CodeBold = enumItem("CodeBold", 16),
	},
	-- Roblox actual (2025+): a enum chama-se FontWeight
	FontWeight = {
		Thin = enumItem("Thin", 100),
		ExtraLight = enumItem("ExtraLight", 200),
		Light = enumItem("Light", 300),
		Regular = enumItem("Regular", 400),
		Medium = enumItem("Medium", 500),
		SemiBold = enumItem("SemiBold", 600),
		Bold = enumItem("Bold", 700),
		ExtraBold = enumItem("ExtraBold", 800),
		Heavy = enumItem("Heavy", 900),
	},
	-- Roblox anterior: a enum chamava-se FontFaceWeight
	FontFaceWeight = {
		Thin = enumItem("Thin", 1),
		ExtraLight = enumItem("ExtraLight", 2),
		Light = enumItem("Light", 3),
		Regular = enumItem("Regular", 4),
		Medium = enumItem("Medium", 5),
		SemiBold = enumItem("SemiBold", 6),
		Bold = enumItem("Bold", 7),
		ExtraBold = enumItem("ExtraBold", 8),
		Black = enumItem("Black", 9),
		Heavy = enumItem("Heavy", 10),
	},
	CameraType = {
		Fixed = enumItem("Fixed", 0),
		Attach = enumItem("Attach", 1),
		Custom = enumItem("Custom", 2),
		Scriptable = enumItem("Scriptable", 3),
	},
	FontStyle = {
		Normal = enumItem("Normal", 0),
		Italic = enumItem("Italic", 1),
	},
}

-- No Roblox, ler um membro inexistente de uma enum lanca erro:
--   "FontFaceWeight is not a valid member of Enum"
-- O mock reproduz esse comportamento, para que o codigo tenha de proteger
-- os acessos como no motor real.
setmetatable(Enum, {
	__index = function(_, key)
		error(string.format("%s is not a valid member of Enum", tostring(key)), 2)
	end,
})

-- ===================== Font =====================
local Font = {
	Gotham = enumItem("Gotham", 1),
	GothamMedium = enumItem("GothamMedium", 2),
	GothamSemibold = enumItem("GothamSemibold", 3),
	GothamBold = enumItem("GothamBold", 4),
	GothamBlack = enumItem("GothamBlack", 5),
	Code = enumItem("Code", 6),
	SourceSans = enumItem("SourceSans", 7),
}

local FontFaceWeight = {
	Thin = enumItem("Thin", 1),
	ExtraLight = enumItem("ExtraLight", 2),
	Light = enumItem("Light", 3),
	Regular = enumItem("Regular", 4),
	Medium = enumItem("Medium", 5),
	SemiBold = enumItem("SemiBold", 6),
	Bold = enumItem("Bold", 7),
	ExtraBold = enumItem("ExtraBold", 8),
	Black = enumItem("Black", 9),
	Heavy = enumItem("Heavy", 10),
}

local FontFace = {}
FontFace.__index = FontFace
function FontFace.new(family, weight)
	return setmetatable({ Family = family, Weight = weight }, FontFace)
end

-- Roblox actual (2025+): Font.new(family, weight, style)
local Font = {}
Font.__index = Font
function Font.new(family, weight, style)
	return setmetatable({ Family = family, Weight = weight, Style = style }, Font)
end

-- ===================== Instance =====================
local Instance = {}
Instance.__index = Instance

-- A metatable partilhada por todas as instances (como no Roblox): o
-- __namecall vive nela e e onde o hook manual e instalado.
-- Declarada aqui porque os validadores de baixo precisam dela.
local SharedMeta = {}

-- Propriedades validas por classe.
--
-- O motor real lanca "X is not a valid member of Frame" quando se
-- atribui uma propriedade que a classe nao tem (ex: GroupTransparency num
-- Frame - so existe no CanvasGroup). O mock tem de reproduzir isso,
-- senao o codigo passa nos testes e rebenta no executor.
local BASE_PROPERTIES = {
	ClassName = true,
	Name = true,
	Parent = true,
	Children = true,
	Attributes = true,
	Visible = true,
	ZIndex = true,
	LayoutOrder = true,
	Position = true,
	Size = true,
	AnchorPoint = true,
	Rotation = true,
	BackgroundColor3 = true,
	BackgroundTransparency = true,
	BorderSizePixel = true,
	ClipsDescendants = true,
	Active = true,
	Selectable = true,
	Interactable = true,
	AbsolutePosition = true,
	AbsoluteSize = true,
}

local TEXT_PROPERTIES = {
	Font = true,
	Text = true,
	TextSize = true,
	TextColor3 = true,
	TextTransparency = true,
	TextStrokeColor3 = true,
	TextStrokeTransparency = true,
	TextScaled = true,
	TextWrapped = true,
	RichText = true,
	TextXAlignment = true,
	TextYAlignment = true,
	TextTruncate = true,
	AutomaticSize = true,
}

local CLASS_PROPERTIES = {
	Frame = {},
	CanvasGroup = { GroupTransparency = true },
	ScrollingFrame = { GroupTransparency = true, ScrollPosition = true, CanvasSize = true },
	TextLabel = TEXT_PROPERTIES,
	TextButton = {
		Font = true,
		Text = true,
		TextSize = true,
		TextColor3 = true,
		TextTransparency = true,
		TextStrokeColor3 = true,
		TextStrokeTransparency = true,
		TextScaled = true,
		TextWrapped = true,
		RichText = true,
		TextXAlignment = true,
		TextYAlignment = true,
		TextTruncate = true,
		AutomaticSize = true,
		AutoButtonColor = true,
		Modal = true,
		Style = true,
	},
	ImageLabel = {
		Image = true,
		ImageColor3 = true,
		ImageTransparency = true,
		ScaleType = true,
		SliceCenter = true,
		SliceScale = true,
	},
	UICorner = { CornerRadius = true },
	UIStroke = { Color = true, Thickness = true, Transparency = true, ApplyStrokeMode = true },
	UIGradient = { Color = true, Transparency = true, Rotation = true, Offset = true },
	UIScale = { Scale = true },
	UIListLayout = {
		SortOrder = true,
		Padding = true,
		VerticalAlignment = true,
		HorizontalAlignment = true,
		FillDirection = true,
	},
	UIPadding = {
		PaddingLeft = true,
		PaddingRight = true,
		PaddingTop = true,
		PaddingBottom = true,
	},
	Highlight = {
		Adornee = true,
		FillColor = true,
		FillTransparency = true,
		OutlineColor = true,
		OutlineTransparency = true,
		DepthMode = true,
		Enabled = true,
	},
	BillboardGui = {
		Adornee = true,
		Size = true,
		StudsOffset = true,
		AlwaysOnTop = true,
		MaxDistance = true,
		Enabled = true,
		LightInfluence = true,
		Brightness = true,
	},
	ScreenGui = {
		ResetOnSpawn = true,
		IgnoreGuiInset = true,
		DisplayOrder = true,
		ZIndexBehavior = true,
		Enabled = true,
		DisplayDistance = true,
	},
	Humanoid = {
		Health = true,
		MaxHealth = true,
		WalkSpeed = true,
		JumpPower = true,
		JumpHeight = true,
		PlatformStand = true,
		AutoRotate = true,
		Sit = true,
	},
	BasePart = {
		Position = true,
		Size = true,
		Transparency = true,
		CanCollide = true,
		Anchored = true,
		CFrame = true,
		AssemblyLinearVelocity = true,
		AssemblyAngularVelocity = true,
		Color = true,
		Material = true,
		Mass = true,
		Velocity = true,
		Shape = true,
	},
}

--- A propriedade existe nesta classe?
--- (classes sem lista aceitao tudo: sao servicos e modelos)
local function propertyAllowed(className, key)
	local props = CLASS_PROPERTIES[className]
	if props == nil then
		return true
	end
	if BASE_PROPERTIES[key] then
		return true
	end
	return props[key] == true
end

-- Estado dos objectos: vive numa tabela separada, para que TODA escrita
-- passe pelo __newindex (e possa ser validada). No motor real o mesmo
-- acontece: a instancia e userdata e o motor valida cada atribuicao.
local STATE = setmetatable({}, { __mode = "k" })

local function stateOf(self)
	local state = STATE[self]
	if state == nil then
		state = {}
		STATE[self] = state
	end
	return state
end

--- Le um campo do objecto (equivalente a rawget no motor real).
local function field(self, key)
	local state = STATE[self]
	if state == nil then
		return nil
	end
	return state[key]
end

--- O objecto e uma instance do mock?
local function isInstance(value)
	if type(value) ~= "table" then
		return false
	end
	local meta = getmetatable(value)
	return meta == SharedMeta
end

--- O contentor serve para receber um ScreenGui?
---
--- No motor real, um ScreenGui criado em runtime so e desenhado se
--- estiver dentro de CoreGui, PlayerGui ou StarterGui (ou de um
--- descendente). Uma pasta solta na Camera deixaria o menu invisivel.
local GUI_HOSTS = {
	CoreGui = true,
	PlayerGui = true,
	StarterGui = true,
}

local function isGuiHost(value)
	local current = value
	local guard = 0
	while current ~= nil and guard < 16 do
		guard = guard + 1
		if isInstance(current) then
			local className = field(current, "ClassName")
			if GUI_HOSTS[className] then
				return true
			end
			current = field(current, "Parent")
		else
			return false
		end
	end
	return false
end

local created = 0

-- Metatable partilhada, como no Roblox: todas as instances usam a mesma e
-- o __namecall vive nela. E aqui que o hook manual (setreadonly + rawset)
-- e instalado, por isso o mock precisa de a expor.
--
-- O __namecall original despacha para o metodo real, respecting o
-- metodo em curso (currentNameCall).
-- A classe Instance e o indice de metodos (como o Roblox).
-- E declarado aqui porque o dispatcher de __namecall precisa dele.
local instanceIndex = Instance

-- Os metodos "crus" (sem passar pelo hook), para o hook nao recursar.
local RAW = {}

-- currentNameCall e o metodo em curso, o equivalente ao getnamecallmethod()
-- do executor.
local currentNameCall = { value = nil }

-- __index delega na classe (Instance). Instance.__index e uma funcao de
-- lookup, por isso a delegacao tem de a invocar (e nao usar a tabela).
SharedMeta.__index = function(self, key)
	return Instance.__index(self, key)
end

-- __newindex tambem: e o que move o objecto entre listas de filhos
SharedMeta.__newindex = function(self, key, value)
	return Instance.__newindex(self, key, value)
end

local function sharedNamecall(self, ...)
	local method = currentNameCall.value
	if method == nil then
		return nil
	end
	-- so a versao crua: chamar a versao hooked aqui seria recursao
	local fn = RAW[method]
	if type(fn) ~= "function" then
		return nil
	end
	return fn(self, ...)
end

SharedMeta.__namecall = sharedNamecall


function Instance.new(className, parent)
	local self = setmetatable({}, SharedMeta)
	local state = stateOf(self)
	state.ClassName = className
	state.Name = className
	state.Children = {}
	state.Attributes = {}
	state._listeners = {}

	if className == "TextLabel" or className == "TextButton" then
		state.Text = ""
		state.TextSize = 14
		state.TextColor3 = Color3.fromRGB(255, 255, 255)
		state.TextXAlignment = enumItem("Left", 0)
		state.TextYAlignment = enumItem("Center", 0)
		state.TextTruncate = enumItem("None", 0)
		state.TextTransparency = 0
		state.TextStrokeTransparency = 1
		state.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
		state.Font = Font.Gotham
		state.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		state.BackgroundTransparency = 1
		state.BorderSizePixel = 0
		state.Size = UDim2.fromScale(1, 1)
		state.Position = UDim2.fromScale(0, 0)
		state.AnchorPoint = Vector2.new(0, 0)
		state.ZIndex = 1
		state.LayoutOrder = 0
		state.TextWrapped = false
		state.RichText = false
		state.AutoButtonColor = true
	elseif className == "Frame" or className == "ScrollingFrame" then
		state.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		state.BackgroundTransparency = 0
		state.BorderSizePixel = 0
		state.Size = UDim2.fromScale(1, 1)
		state.Position = UDim2.fromScale(0, 0)
		state.AnchorPoint = Vector2.new(0, 0)
		state.ZIndex = 1
		state.ClipsDescendants = false
		state.LayoutOrder = 0
		state.Visible = true
	elseif className == "CanvasGroup" then
		state.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		state.BackgroundTransparency = 0
		state.BorderSizePixel = 0
		state.Size = UDim2.fromScale(1, 1)
		state.Position = UDim2.fromScale(0, 0)
		state.AnchorPoint = Vector2.new(0, 0)
		state.ZIndex = 1
		state.ClipsDescendants = false
		state.LayoutOrder = 0
		state.Visible = true
		-- GroupTransparency so existe no CanvasGroup
		state.GroupTransparency = 0
	elseif className == "ImageLabel" then
		state.Image = ""
		state.ImageTransparency = 0
		state.BackgroundTransparency = 1
		state.BorderSizePixel = 0
		state.Size = UDim2.fromScale(1, 1)
		state.Position = UDim2.fromScale(0, 0)
		state.ZIndex = 1
	elseif className == "UICorner" then
		state.CornerRadius = UDim.new(0, 0)
	elseif className == "UIStroke" then
		state.Color = Color3.fromRGB(255, 255, 255)
		state.Thickness = 1
		state.Transparency = 0
		state.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	elseif className == "UIGradient" then
		state.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(0, 0, 0))
		state.Transparency = NumberSequence.new(0, 1)
		state.Rotation = 0
		state.Offset = Vector2.new(0, 0)
	elseif className == "UIScale" then
		state.Scale = 1
	elseif className == "UIListLayout" then
		state.SortOrder = Enum.SortOrder.LayoutOrder
		state.Padding = UDim.new(0, 0)
		state.VerticalAlignment = Enum.VerticalAlignment.Top
		state.HorizontalAlignment = Enum.HorizontalAlignment.Left
	elseif className == "Highlight" then
		state.FillTransparency = 0.5
		state.OutlineTransparency = 0
		state.DepthMode = Enum.HighlightDepthMode.Occluded
		state.Enabled = true
	elseif className == "BillboardGui" then
		state.Size = UDim2.fromOffset(100, 100)
		state.StudsOffset = Vector3.new(0, 0, 0)
		state.AlwaysOnTop = false
		state.Enabled = true
		state.MaxDistance = 0
	elseif className == "BloomEffect" then
		state.Intensity = 0
		state.Size = 0
		state.Threshold = 0
	elseif className == "Humanoid" then
		state.Health = 100
		state.MaxHealth = 100
		state.WalkSpeed = 16
		state.JumpPower = 50
	elseif className == "BasePart" or className == "Part" then
		state.Position = Vector3.new(0, 0, 0)
		state.Size = Vector3.new(2, 2, 1)
		state.Transparency = 0
		state.CanCollide = true
		state.Anchored = false
		state.CFrame = CFrame.new(0, 0, 0)
		state.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
		state.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
	elseif className == "Folder" then
		state.Visible = true
	end

	created = created + 1
	if parent ~= nil then
		self.Parent = parent
	end
	return self
end

function Instance:Destroy()
	local parent = field(self, "Parent")
	if parent then
		self.Parent = nil
	end
	for _, child in ipairs(field(self, "Children") or {}) do
		child.Parent = nil
	end
	stateOf(self).Children = {}
end

-- Quando existe um hook de __namecall instalado, as chamadas de metodo
-- passam por ele, tal como no Roblox. E o que permite testar o bypass a
-- serio: o hook ve o metodo e o receiver.
--
-- O hook pode estar em dois sitios:
--   - na metatable partilhada (hook manual: setreadonly + rawset)
--   - em __namecall_hook na propria instancia (hookmetamethod)
--
-- Os metodos "crus" (sem passar pelo hook), para o hook nao recursar.

local function callNamecall(self, method, ...)
	local hook = field(self, "__namecall_hook")
	if hook == nil then
		-- hook manual: o __namecall vive na metatable partilhada
		local meta = getmetatable(self)
		if type(meta) == "table" then
			hook = rawget(meta, "__namecall")
		end
	end
	if hook == nil then
		return nil, false
	end
	local previous = currentNameCall.value
	currentNameCall.value = method
	local results = table.pack(hook(self, ...))
	currentNameCall.value = previous
	return table.unpack(results, 1, results.n), true
end

function RAW.GetChildren(self)
	-- o motor devolve uma COPIA: destruir um filho durante a iteracao
	-- nao pode saltar o seguinte
	local children = field(self, "Children")
	if children == nil then
		return {}
	end
	local out = {}
	for index, child in ipairs(children) do
		out[index] = child
	end
	return out
end

function RAW.GetDescendants(self)
	local out = {}
	local function walk(node)
		for _, child in ipairs(field(node, "Children") or {}) do
			table.insert(out, child)
			walk(child)
		end
	end
	walk(self)
	return out
end

function Instance:GetChildren()
	local result, handled = callNamecall(self, "GetChildren")
	if handled then
		return result
	end
	return RAW.GetChildren(self)
end

function Instance:GetDescendants()
	local result, handled = callNamecall(self, "GetDescendants")
	if handled then
		return result
	end
	return RAW.GetDescendants(self)
end

function RAW.FindFirstChildOfClass(self, className)
	for _, child in ipairs(field(self, "Children") or {}) do
		if field(child, "ClassName") == className then
			return child
		end
	end
	return nil
end

function RAW.FindFirstChild(self, name)
	for _, child in ipairs(field(self, "Children") or {}) do
		if field(child, "Name") == name then
			return child
		end
	end
	return nil
end

function Instance:FindFirstChildOfClass(className)
	local result, handled = callNamecall(self, "FindFirstChildOfClass", className)
	if handled then
		return result
	end
	return RAW.FindFirstChildOfClass(self, className)
end

function Instance:FindFirstChild(name)
	local result, handled = callNamecall(self, "FindFirstChild", name)
	if handled then
		return result
	end
	return RAW.FindFirstChild(self, name)
end

function Instance:GetAttribute(name)
	return self.Attributes[name]
end

function Instance:SetAttribute(name, value)
	self.Attributes[name] = value
end

function Instance:IsA(className)
	return self.ClassName == className
end

function Instance:WaitForChild(name)
	local child = self:FindFirstChild(name)
	if child then
		return child
	end
	return nil
end

-- remotes e Kick: existem no motor e sao usados pelos testes da camada de
-- proteccao (bloqueio de report, anti-kick). Cada chamada e contada, para
-- o teste poder distinguir "a chamada foi engolida" de "a chamada passou".
function RAW.FireServer(self, ...)
	local state = stateOf(self)
	state.fireCount = (state.fireCount or 0) + 1
	state.lastArgs = table.pack(...)
end

function RAW.InvokeServer(self, ...)
	local state = stateOf(self)
	state.invokeCount = (state.invokeCount or 0) + 1
end

function RAW.Kick(self, ...)
	local state = stateOf(self)
	state.kickCount = (state.kickCount or 0) + 1
end

function Instance:FireServer(...)
	return callNamecall(self, "FireServer", ...)
end

function Instance:InvokeServer(...)
	return callNamecall(self, "InvokeServer", ...)
end

function Instance:Kick(...)
	return callNamecall(self, "Kick", ...)
end

-- eventos: em Roblox sao sinais (obj.Connect), nao metodos
local EVENT_NAMES = {
	"ChildAdded",
	"ChildRemoved",
	"MouseButton1Click",
	"MouseButton1Down",
	"MouseButton1Up",
	"MouseEnter",
	"MouseLeave",
	"MouseMoved",
	"InputBegan",
	"InputEnded",
	"InputChanged",
	"Activated",
	"FocusLost",
	"GetFocus",
	"AncestryChanged",
}

local eventSet = {}
for _, name in ipairs(EVENT_NAMES) do
	eventSet[name] = true
end

local function makeEventSignal(instance, name)
	local signal = { _listeners = {} }
	function signal:Connect(callback)
		table.insert(self._listeners, callback)
		return {
			Connected = true,
			Disconnect = function() end,
		}
	end
	function signal:Once(callback)
		return self:Connect(callback)
	end
	function signal:fire(...)
		for _, callback in ipairs(self._listeners) do
			callback(...)
		end
	end
	signal._instance = instance
	signal._name = name
	return signal
end

-- indexacao: eventos devolvem o sinal do objecto, o resto vem da classe

local function detachFromParent(self)
	local parent = field(self, "Parent")
	if parent and isInstance(parent) then
		local children = field(parent, "Children")
		if children then
			for i, child in ipairs(children) do
				if child == self then
					table.remove(children, i)
					break
				end
			end
		end
	end
end

local function attachToParent(self, parent)
	if parent and isInstance(parent) then
		local children = field(parent, "Children")
		if children == nil then
			children = {}
			stateOf(parent).Children = children
		end
		table.insert(children, self)
	end
end

Instance.__index = function(self, key)
	-- os sinais vem primeiro: _signals e um campo interno
	if eventSet[key] then
		local signal = field(self, "_signals")
		if not signal then
			signal = {}
			stateOf(self)._signals = signal
		end
		if not signal[key] then
			signal[key] = makeEventSignal(self, key)
		end
		return signal[key]
	end
	-- campos proprios da instance (Children, Attributes, ClassName, ...)
	local own = field(self, key)
	if own ~= nil then
		return own
	end
	return instanceIndex[key]
end

--- Escrever .Parent move o objecto entre listas de filhos (como no Roblox).
Instance.__newindex = function(self, key, value)
	local className = field(self, "ClassName")

	-- o motor valida a propriedade: "X is not a valid member of Frame"
	if not propertyAllowed(className, key) then
		local instanceName = field(self, "Name")
		error(string.format(
			"%s is not a valid member of %s %q",
			tostring(key),
			tostring(className),
			tostring(instanceName)
		), 2)
	end

	if key == "Parent" then
		-- um ScreenGui so e desenhado dentro de CoreGui/PlayerGui/StarterGui
		if className == "ScreenGui" and value ~= nil and not isGuiHost(value) then
			error("ScreenGui.Parent must be a CoreGui, PlayerGui or StarterGui", 2)
		end
		local previous = field(self, "Parent")
		if previous ~= value then
			if previous ~= nil then
				detachFromParent(self)
			end
			stateOf(self).Parent = value
			if value ~= nil then
				attachToParent(self, value)
			end
		end
		return
	end
	stateOf(self)[key] = value
end

--- Dispara um evento no objecto (usado pelo mock de input).
---
--- No Roblox os callbacks recebem SO o InputObject (nao a instancia):
---     frame.InputBegan:Connect(function(input) ... end)
--- Passar a instancia como primeiro argumento mudava o codigo testado.
---
--- O InputBegan/InputEnded PROPAGAM para os ancestrais: no motor, um
--- clique num botao dentro de uma barra tambem chega a barra (e a
--- janela). Sem esta propagacao, o codigo que protege o arraste de um
--- botao dentro da barra nunca era exercido nos testes.
function Instance:fire(eventName, ...)
	local signal = field(self, "_signals")
	if signal and signal[eventName] then
		signal[eventName]:fire(...)
	end

	-- propagacao aos ancestrais (como o motor)
	if eventName ~= "InputBegan" and eventName ~= "InputEnded" then
		return
	end
	local current = field(self, "Parent")
	local guard = 0
	while current ~= nil and guard < 16 do
		guard = guard + 1
		local parentSignal = field(current, "_signals")
		if parentSignal and parentSignal[eventName] then
			parentSignal[eventName]:fire(...)
		end
		current = field(current, "Parent")
	end
end

-- ===================== TweenService =====================
local TweenInfo = {}
TweenInfo.__index = TweenInfo
function TweenInfo.new(time, easingStyle, easingDirection)
	return setmetatable({
		Time = time or 0.2,
		EasingStyle = easingStyle or Enum.EasingStyle.Sine,
		EasingDirection = easingDirection or Enum.EasingDirection.Out,
	}, TweenInfo)
end

local Tween = {}
Tween.__index = Tween
function Tween:Play()
	for key, value in pairs(self._targets) do
		pcall(function()
			self._instance[key] = value
		end)
	end
	return self
end
function Tween:Pause()
	return self
end
function Tween:Cancel()
	return self
end

-- TweenService e um servico: a mesma tabela devolvida por GetService.
-- A funcao Create e anexada na seccao de servicos (depois de a tabela existir).

-- ===================== servicos =====================
local function makeSignal()
	local signal = { _listeners = {} }
	function signal:Connect(callback)
		table.insert(self._listeners, callback)
		return {
			Connected = true,
			Disconnect = function() end,
		}
	end
	function signal:fire(...)
		for _, callback in ipairs(self._listeners) do
			callback(...)
		end
	end
	return signal
end

local function newService(name)
	-- servicos sao Instances no Roblox: precisam de FindFirstChild, Children, etc.
	local service = Instance.new(name)
	service.Name = name
	return service
end

local Players = newService("Players")
local Lighting = newService("Lighting")
local RunService = newService("RunService")
local UserInputService = newService("UserInputService")
local HttpService = newService("HttpService")
local TeleportService = newService("TeleportService")
local GuiService = newService("GuiService")
local StarterGui = newService("StarterGui")
local TweenService = newService("TweenService")
local CoreGui = newService("CoreGui")

function TweenService:Create(instance, info, targets)
	return setmetatable({
		_instance = instance,
		_info = info,
		_targets = targets or {},
	}, Tween)
end

-- ===================== Drawing API =====================
-- Subconjunto da Drawing API do executor: Rectangle, Circle e Text.
local Drawing = {}
Drawing.__index = Drawing

local drawingCount = 0
local createdDrawings = {}

local function newDrawing(kind)
	local drawing = setmetatable({
		Kind = kind,
		Visible = false,
		Transparency = 0,
		Thickness = 1,
		Color = Color3.fromRGB(255, 255, 255),
		Size = Vector2.new(0, 0),
		Position = Vector2.new(0, 0),
		Text = "",
		Font = 1,
		ZIndex = 1,
		Filled = false,
	}, Drawing)
	drawingCount = drawingCount + 1
	createdDrawings[drawingCount] = drawing
	return drawing
end

function Drawing.new(kind)
	return newDrawing(kind)
end

function Drawing.remove(object)
	if object then
		object.Visible = false
		object.Removed = true
	end
end

function Drawing:Remove()
	self.Visible = false
	self.Removed = true
end

-- ===================== players de teste =====================
local localPlayer = Instance.new("Player")
localPlayer.Name = "Player_7741"
Players.LocalPlayer = localPlayer

local playerGui = Instance.new("PlayerGui")
playerGui.Name = "PlayerGui"
playerGui.Parent = localPlayer

local localCharacter = Instance.new("Model")
localCharacter.Name = "Player_7741"
localCharacter.Parent = localPlayer

local localRoot = Instance.new("BasePart")
localRoot.Name = "HumanoidRootPart"
localRoot.Position = Vector3.new(0, 0, 0)
localRoot.Parent = localCharacter

local localHead = Instance.new("BasePart")
localHead.Name = "Head"
localHead.Position = Vector3.new(0, 3, 0)
localHead.Parent = localCharacter

local localHumanoid = Instance.new("Humanoid")
localHumanoid.Parent = localCharacter

localPlayer.Character = localCharacter

-- inimigo: personagem completo 10 studs a frente, para testar ESP e aim
local enemyPlayer = Instance.new("Player")
enemyPlayer.Name = "Enemy_9001"
Players.LocalPlayer = localPlayer

local enemyCharacter = Instance.new("Model")
enemyCharacter.Name = "Enemy_9001"

local enemyRoot = Instance.new("BasePart")
enemyRoot.Name = "HumanoidRootPart"
enemyRoot.Position = Vector3.new(0, 3, -10)
enemyRoot.Parent = enemyCharacter

local enemyHead = Instance.new("BasePart")
enemyHead.Name = "Head"
enemyHead.Position = Vector3.new(0, 6, -10)
enemyHead.Parent = enemyCharacter

local enemyHumanoid = Instance.new("Humanoid")
enemyHumanoid.Parent = enemyCharacter

enemyPlayer.Character = enemyCharacter

function Players:GetPlayers()
	return { localPlayer, enemyPlayer }
end
Players.PlayerAdded = makeSignal()
Players.PlayerRemoving = makeSignal()

Lighting.ClockTime = 12
Lighting.Brightness = 1
Lighting.Ambient = Color3.fromRGB(0, 0, 0)
Lighting.OutdoorAmbient = Color3.fromRGB(0, 0, 0)
Lighting.GlobalShadows = true

RunService.RenderStepped = makeSignal()
RunService.Heartbeat = makeSignal()
RunService.Stepped = makeSignal()

UserInputService.TouchEnabled = true
UserInputService.MouseEnabled = false
UserInputService.InputBegan = makeSignal()
UserInputService.InputChanged = makeSignal()
UserInputService.InputEnded = makeSignal()
UserInputService.JumpRequest = makeSignal()

HttpService.RequestAsync = function()
	return { Success = false, Body = "", StatusCode = 0 }
end
HttpService.SetClipboard = function() end
GuiService.SetClipboard = function() end

local camera = Instance.new("Camera")
camera.ViewportSize = Vector2.new(1920, 1080)
camera.FieldOfView = 70
camera.CFrame = CFrame.new(0, 5, 0)
camera.CameraType = Enum.CameraType.Custom

-- projecao simplificada: suficiente para validar o ESP
-- depth e a componente ao longo do olhar da camara (positivo a frente)
function camera:WorldToViewportPoint(worldPosition)
	local cf = self.CFrame
	local relative = worldPosition - cf.Position
	local look = cf.LookVector
	local depth = relative.X * look.X + relative.Y * look.Y + relative.Z * look.Z
	local right = Vector3.new(look.Z, 0, -look.X)
	local lateral = relative.X * right.X + relative.Z * right.Z
	local screenX = 960 + lateral * 20
	local screenY = 540 - relative.Y * 20
	return Vector3.new(screenX, screenY, depth), depth > 0
end

-- O Workspace e uma instance de verdade (para que os filhos sejam
-- registados como no motor). A camera continua a ser um objecto
-- especial, com o CFrame e o WorldToViewportPoint.
--
-- A CurrentCamera e posta com rawset porque o mock valida as
-- propriedades por classe (e "CurrentCamera" nao e um membro de Folder).
local workspaceMock = Instance.new("Folder")
workspaceMock.Name = "Workspace"
rawset(workspaceMock, "CurrentCamera", camera)

local gameMock = {
	Players = Players,
	Lighting = Lighting,
	RunService = RunService,
	UserInputService = UserInputService,
	HttpService = HttpService,
	TeleportService = TeleportService,
	GuiService = GuiService,
	StarterGui = StarterGui,
	TweenService = TweenService,
	CoreGui = CoreGui,
	JobId = "0123456789abcdef",
	PlaceId = 123456789,
	GetService = function(_, name)
		local map = {
			Players = Players,
			Lighting = Lighting,
			RunService = RunService,
			UserInputService = UserInputService,
			HttpService = HttpService,
			TeleportService = TeleportService,
			GuiService = GuiService,
			StarterGui = StarterGui,
			TweenService = TweenService,
			CoreGui = CoreGui,
			Workspace = workspaceMock,
		}
		return map[name]
	end,
}

-- o game usa a mesma metatable partilhada que as instances
setmetatable(gameMock, SharedMeta)
Roblox.sharedMeta = SharedMeta



-- ===================== task (com tempo virtual) =====================
-- O mock simula o event loop do Roblox: task.wait suspende a corrotina,
-- task.delay agenda callbacks e o teste avanca o tempo com pump().
local taskMock = {}

local clock = 0
local queue = {} -- {at, kind, fn, args, co}

local function schedule(at, entry)
	entry.at = at
	table.insert(queue, entry)
end

local function pumpTo(target)
	local guard = 0
	while true do
		guard = guard + 1
		if guard > 100000 then
			error("[mock] pump: loop de eventos nao termina")
		end
		local bestIndex, bestAt = nil, nil
		for index, entry in ipairs(queue) do
			if entry.at <= target and (bestAt == nil or entry.at < bestAt) then
				bestIndex, bestAt = index, entry.at
			end
		end
		if bestIndex == nil then
			clock = target
			return
		end
		local entry = table.remove(queue, bestIndex)
		clock = entry.at
		if entry.cancelled then
			continue
		end
		if entry.kind == "call" then
			entry.fn(unpack(entry.args or {}))
		elseif entry.kind == "resume" then
			if coroutine.status(entry.co) ~= "suspended" then
				continue
			end
			local ok, yielded = coroutine.resume(entry.co, unpack(entry.args or {}))
			if not ok then
				error("[mock] erro em corrotina: " .. tostring(yielded))
			end
			if coroutine.status(entry.co) == "suspended" then
				-- o codigo fez yield com task.wait(d): reagenda
				local waitFor = tonumber(yielded) or 0
				schedule(clock + waitFor, {
					kind = "resume",
					co = entry.co,
					args = entry.args or {},
				})
			end
		end
	end
end

taskMock.spawn = function(fn, ...)
	local co = coroutine.create(fn)
	schedule(clock, { kind = "resume", co = co, args = { ... } })
	return co
end

taskMock.defer = function(fn, ...)
	return taskMock.spawn(fn, ...)
end

taskMock.delay = function(delay, fn, ...)
	schedule(clock + (delay or 0), { kind = "call", fn = fn, args = { ... } })
end

taskMock.wait = function(seconds)
	return coroutine.yield(seconds or 0)
end

--- Cancela uma corrotina agendada: marca a entrada como cancelada para que
--- o scheduler a ignore (como task.cancel real, que termina a corrotina).
taskMock.cancel = function(co)
	for _, entry in ipairs(queue) do
		if entry.co == co then
			entry.cancelled = true
		end
	end
	if coroutine.status(co) == "suspended" then
		-- deixa a corrotina terminar no proximo resume; se nunca mais for
		-- retomada, fica descartada
		schedule(clock, { kind = "resume", co = co, args = {}, cancelled = true })
	end
end

taskMock.pump = function(delta)
	pumpTo(clock + (delta or 0))
end

taskMock.clock = function()
	return clock
end

-- ===================== instalacao =====================
--- Cria um ambiente com todos os globals do mock.
--- @return table env (usar como setfenv target)
function Roblox.install()
	local env = setmetatable({}, { __index = getfenv(0) })
	env.getmetatable = getmetatable

	env.Instance = Instance
	env.Color3 = Color3
	env.ColorSequence = ColorSequence
	env.ColorSequenceKeypoint = ColorSequenceKeypoint
	env.NumberSequence = NumberSequence
	env.NumberSequenceKeypoint = NumberSequenceKeypoint
	env.UDim = UDim
	env.UDim2 = UDim2
	env.Vector2 = Vector2
	env.Vector3 = Vector3
	env.Enum = Enum
	env.Font = Font
	env.FontFace = FontFace
	env.FontFaceWeight = FontFaceWeight
	env.Font = Font
	env.TweenInfo = TweenInfo
	env.TweenService = TweenService
	env.CFrame = CFrame
	env.Ray = Ray
	env.Drawing = Drawing
	env.game = gameMock
	env.workspace = workspaceMock
	env.task = taskMock
	-- APIs de executor simuladas: o codigo tem de correr com e sem elas.
	--
	-- hookmetamethod e funcional: guarda o handler por instancia e
	-- invoca-o com o metodo em curso, para que o bypass seja testado.
	-- Devolve o handler anterior (como o Synapse): quando nao ha hook
	-- anterior, devolve o __namecall original da metatable partilhada.
	env.hookmetamethod = function(target, metamethod, handler)
		local old = field(target, "__namecall_hook")
		stateOf(target).__namecall_hook = handler
		if type(old) == "function" then
			return old
		end
		return SharedMeta.__namecall
	end
	env.hookfunction = function(old)
		return old
	end
	-- checkcaller(): true quando a thread foi criada pelo executor.
	-- O mock simula as duas: checkcallerValue = false significa "chamada
	-- do jogo" (o anti-cheat), true significa "chamada do executor".
	env.checkcaller = function()
		return env.__mock.checkcallerValue == true
	end
	-- o estado e por env: cada install tem o seu
	env.getnamecallmethod = function()
		return currentNameCall.value
	end
	env.setreadonly = function(tbl, readonly)
		-- o mock nao bloqueia escritas, mas regista o estado para o teste
		rawset(tbl, "__readonly", readonly == true)
		return true
	end
	-- getfenv(): devolve o ambiente onde o codigo corre. O Luau CLI
	-- nao tem getfenv, por isso o mock expoe-o para que a proteccao
	-- contra inspeccao de ambiente possa ser testada.
	env.getfenv = function(level)
		if level == nil or level == 0 then
			return env
		end
		return env
	end
	-- loadstring(): nos executores, o chunk herda o ambiente de quem
	-- chama (e por isso que as APIs do executor ficam visiveis dentro
	-- do codigo compilado). O mock reproduz isso.
	env.loadstring = function(source, chunkName)
		local ok, chunk = pcall(loadstring, source, chunkName)
		if not ok or chunk == nil then
			return nil
		end
		pcall(setfenv, chunk, env)
		return chunk
	end
	env.cloneref = function(instance)
		return instance
	end
	-- gethui(): nos executores de PC (Synapse, Fluxus, Codex) devolve um
	-- container protegido, dentro do CoreGui. O mock reproduz isso: e o
	-- que permite testar o parenting real da ScreenGui.
	local hui = Instance.new("Folder")
	hui.Name = "ExecutorGui"
	hui.Parent = CoreGui
	env.gethui = function()
		return hui
	end

	-- type() fiel ao motor.
	--
	-- No Roblox uma Instance e userdata e um Vector3 e "vector" (motor
	-- novo) ou "userdata" (motor antigo) - NUNCA "table". Sem esta
	-- fidelity, `type(v) == "table"` passa nos testes e falha no
	-- executor (foi assim que o silent aim ficou desligado no Delta).
	local TYPE_MAP = {
		[Color3] = "userdata",
		[UDim] = "userdata",
		[UDim2] = "userdata",
		[Vector2] = "userdata",
		[Vector3] = "vector",
		[CFrame] = "userdata",
		[Ray] = "userdata",
	}
	env.type = function(value)
		if type(value) == "table" then
			local meta = getmetatable(value)
			if meta == SharedMeta then
				return "userdata"
			end
			local mapped = TYPE_MAP[meta]
			if mapped ~= nil then
				return mapped
			end
		end
		return type(value)
	end

	-- rawget sobre uma Instance lanca no motor:
	--   "rawget table expected, got instance"
	-- O mock lanca o mesmo erro, para que o codigo nunca dependa de
	-- rawget sobre objects do jogo.
	env.rawget = function(t, k)
		if isInstance(t) then
			error("rawget table expected, got instance", 2)
		end
		return rawget(t, k)
	end
	env.__mock = {
		pump = taskMock.pump,
		-- A plataforma pode ser mudada antes do boot: "mobile" (Delta, o
		-- alvo principal) ou "pc". O menu decide as abas a partir disso.
		setPlatform = function(platform)
			if platform == "pc" then
				UserInputService.TouchEnabled = false
				UserInputService.MouseEnabled = true
			else
				UserInputService.TouchEnabled = true
				UserInputService.MouseEnabled = false
			end
		end,
		clock = taskMock.clock,
		drawings = createdDrawings,
		checkcallerValue = false,
		currentNameCall = currentNameCall,
		-- o ambiente onde o codigo corre: o compat.lua precisa dele para
		-- localizar as APIs de executor (que aqui vivem no proprio env)
		env = env,
	}
	-- marcador no proprio env: o compat.lua le-o como global simples,
	-- que dentro do modulo resolve para este env (e nao para o do
	-- script de teste, que e o que getfenv(1) devolve no Luau CLI)
	env.__menu_mock = env.__mock
	-- As APIs de executor tambem ficam num canal que o protect.lua
	-- consegue ler sem getfenv: o proprio env (via __mock.executorApi).
	-- Num executor real elas vivem no ambiente do script.
	env.__mock.executorApi = {
		hookmetamethod = env.hookmetamethod,
		hookfunction = env.hookfunction,
		checkcaller = env.checkcaller,
		getnamecallmethod = env.getnamecallmethod,
		setreadonly = env.setreadonly,
		cloneref = env.cloneref,
		getfenv = env.getfenv,
		getmetatable = getmetatable,
		gethui = env.gethui,
	}

	-- syn.protect_gui (Synapse X): protege o alvo contra scans. O mock
	-- regista o alvo para o teste poder verificar que a proteccao foi
	-- pedida.
	env.syn = {
		protect_gui = function(target)
			env.__mock.protectedGui = target
			return true
		end,
	}

	-- newcclosure (Synapse/Delta): cria um closure sem upvalues, para
	-- esconder a origem da funcao. O Luau CLI nao sabe criar closures C,
	-- por isso o mock devolve a funcao tal e qual e REGISTA que a
	-- embrulhou - e isso que o teste verifica.
	env.__mock.newcclosureCalls = 0
	env.newcclosure = function(fn)
		env.__mock.newcclosureCalls = env.__mock.newcclosureCalls + 1
		env.__mock.newcclosureLast = fn
		return fn
	end

	-- Define um metodo como um jogo define os seus proprios metodos
	-- (o Roblox nao tem IsValid nem IsAlive). Serve para testar os
	-- hooks sobre metodos que so existem no jogo.
	--
	-- O metodo passa pelo dispatcher de __namecall (como no motor), para
	-- que o hook o veja.
	env.__mock.defineMethod = function(methodName, fn)
		RAW[methodName] = fn
		Instance[methodName] = function(self, ...)
			local result, handled = callNamecall(self, methodName, ...)
			if handled then
				return result
			end
			return fn(self, ...)
		end
	end

	-- IsValid / isValid: APIs de executor que alguns jogos usam para
	-- validar objectos. O mock expoe-as para o teste poder confirmar
	-- que sao reescritas.
	env.IsValid = function(value)
		return value ~= nil
	end
	env.isValid = env.IsValid

	env.__mock.protectedGui = nil

	Roblox.env = env
	Roblox.game = gameMock
	Roblox.workspace = workspaceMock
	Roblox.players = Players
	return env
end

function Roblox.createdCount()
	return created
end

return Roblox
