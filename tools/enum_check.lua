--[[
    tools/enum_check.lua
    Verifica que todos os membros de Enum usados em src/ existem no
    motor do Roblox.

    O mock da API tem de ser fiel ao motor: se aceitar um membro que o
    Roblox nao tem (Expo, Circ, GothamSemibold, ...), o codigo passa nos
    testes e rebenta no executor. Este modulo fecha essa porta, com um
    catalogo explicito que e conferido contra o mock.

    Uso:
        local EnumCheck = require("./enum_check")
        EnumCheck.run(sources, env.Enum)
]]

local EnumCheck = {}

-- Catalogo: membros que existem no Roblox, por enum.
local CATALOG = {
	EasingStyle = {
		"Linear", "Sine", "Back", "Quad", "Quart", "Quint", "Bounce",
		"Elastic", "Exponential", "Circular", "Cubic", "Bezier", "Spring",
	},
	EasingDirection = { "In", "Out", "InOut" },
	SortOrder = { "LayoutOrder", "Name" },
	VerticalAlignment = { "Top", "Center", "Bottom" },
	HorizontalAlignment = { "Left", "Center", "Right" },
	ApplyStrokeMode = { "Contextual", "Border" },
	HighlightDepthMode = { "Occluded", "AlwaysOnTop" },
	ZIndexBehavior = { "Global", "Sibling" },
	UserInputType = {
		"MouseButton1", "MouseButton2", "MouseMovement", "Touch", "Keyboard",
		"Focus", "None", "Gamepad1", "Gamepad2", "Gamepad3", "Gamepad4",
		"MouseWheel", "Pan", "Accelerometer", "Gyro", "Gesture", "MIDI",
	},
	CoreGuiType = {
		"All", "Chat", "PlayerList", "Backpack", "EmotesMenu", "Shop",
		"PointerIcon",
	},
	TextXAlignment = { "Left", "Center", "Right" },
	TextYAlignment = { "Top", "Center", "Bottom" },
	TextTruncate = { "None", "AtEnd", "Word" },
	AutomaticSize = { "None", "X", "Y", "XY" },
	ScaleType = { "Stretch", "Crop", "Fit" },
	FillDirection = { "Horizontal", "Vertical" },
	Font = {
		"Legacy", "Arial", "ArialBold", "SourceSans", "SourceSansBold",
		"SourceSansSemibold", "SourceSansLight", "SourceSansItalic",
		"Bodhi", "Gotham", "GothamMedium", "GothamBold", "GothamBlack",
		"AmaticSC", "Code", "CodeBold",
	},
	FontWeight = {
		"Thin", "ExtraLight", "Light", "Regular", "Medium", "SemiBold",
		"Bold", "ExtraBold", "Heavy",
	},
	FontFaceWeight = {
		"Thin", "ExtraLight", "Light", "Regular", "Medium", "SemiBold",
		"Bold", "ExtraBold", "Heavy", "Black",
	},
	FontStyle = { "Normal", "Italic" },
	CameraType = { "Fixed", "Attach", "Custom", "Scriptable" },
}

local function contains(list, value)
	for _, item in ipairs(list) do
		if item == value then
			return true
		end
	end
	return false
end

--- Um membro da enum existe?
--- Se a enum nao existe no motor, o acesso lanca erro: devolvemos false.
local function enumHas(enumTable, member)
	if enumTable == nil then
		return false
	end
	local ok, value = pcall(function()
		return enumTable[member]
	end)
	return ok and value ~= nil
end

--- Corre a verificacao.
--- @param sources table map path -> codigo Luau
--- @param enumTable table o Enum do mock
--- @param check function(label, condition, detail) usado para reportar
--- @return number checks, table failures
function EnumCheck.run(sources, enumTable, check)
	local failures = {}
	local checks = 0

	-- 1. membros usados em src/ tem de existir no catalogo
	local used = {}
	local paths = {}
	for path in pairs(sources) do
		paths[#paths + 1] = path
	end
	table.sort(paths)

	for _, path in ipairs(paths) do
		local content = sources[path]
		if type(content) == "string" then
			-- o membro pode acabar em digito (MouseButton1, FontWeight.Thin)
			for enumName, member in content:gmatch("Enum%.([%a_]+)%.([%a_][%w_]*)") do
				local key = enumName .. "." .. member
				if used[key] == nil then
					used[key] = path
				end
			end
		end
	end

	local keys = {}
	for key in pairs(used) do
		keys[#keys + 1] = key
	end
	table.sort(keys)

	for _, key in ipairs(keys) do
		local enumName, member = key:match("([^.]+)%.(.+)")
		local members = CATALOG[enumName]
		checks = checks + 1
		if members == nil then
			check(string.format("enum desconhecida Enum.%s (%s)", enumName, used[key]), false, key)
			table.insert(failures, key)
		elseif not contains(members, member) then
			check(string.format("Enum.%s nao existe no Roblox (%s)", key, used[key]), false, key)
			table.insert(failures, key)
		else
			check("Enum." .. key, true)
		end
	end

	-- 2. o mock tem de ter os mesmos membros que o catalogo
	for enumName, members in pairs(CATALOG) do
		-- a enum pode nao existir no motor (versoes antigas)
		local mockEnum = nil
		pcall(function()
			mockEnum = enumTable[enumName]
		end)
		if mockEnum ~= nil then
			for _, member in ipairs(members) do
				checks = checks + 1
				if not enumHas(mockEnum, member) then
					check(string.format("mock: Enum.%s.%s em falta", enumName, member), false)
					table.insert(failures, "mock:" .. enumName .. "." .. member)
				end
			end
			-- membros a mais no mock (Expo, Circ, GothamSemibold, ...)
			for member in pairs(mockEnum) do
				checks = checks + 1
				if not contains(members, member) then
					check(string.format("mock: Enum.%s.%s nao existe no Roblox", enumName, member), false)
					table.insert(failures, "mock-extra:" .. enumName .. "." .. member)
				end
			end
		end
	end

	return checks, failures
end

return EnumCheck
