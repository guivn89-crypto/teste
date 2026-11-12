--[[
    legacy/ui/tabs.lua
    Constroi o conteudo de cada aba a partir do registry de features.

    Cada feature declara a sua `section`. A lista SECTIONS define a ordem
    das seccoes dentro de cada aba; as features sao buscadas no registry por
    `tab` + `section`, ordenadas pelo campo `order` do descriptor.
]]

local Theme = require("legacy/ui/theme")
local Widgets = require("legacy/ui/widgets")
local Features = require("legacy/features/registry")

local Tabs = {}

-- ordem das seccoes por aba
local SECTIONS = {
	main = {
		{ name = "Combat" },
	},
	visuals = {
		{ name = "Overlay" },
		{ name = "Lighting" },
	},
	settings = {
		{ name = "Interface" },
		{ name = "Performance" },
	},
	misc = {
		{ name = "Utilities" },
		{ name = "Session" },
		{ name = "Protection" },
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
		local features = Features.forSection(tab, section.name)
		if #features > 0 then
			order = order + 1
			local header = Widgets.section(body, section.name)
			header.LayoutOrder = order * 100

			for _, feature in ipairs(features) do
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
