--[[
    src/ui/tabs.lua
    Constroi o conteudo de cada aba a partir do registry de features.

    Cada aba e dividida em seccoes com ordem fixa. As features de cada
    seccao viram widgets (toggle / slider / botao) ordenados pelo campo
    `order` do descriptor.
]]

local Theme = require("src/ui/theme")
local Widgets = require("src/ui/widgets")
local Features = require("src/features/registry")

local Tabs = {}

-- seccoes por aba, na ordem em que aparecem no menu
local SECTIONS = {
	main = {
		{ name = "Combat", features = { "auto_farm", "kill_all" } },
		{ name = "Automation", features = { "anti_aim" } },
	},
	visuals = {
		{ name = "Overlay", features = { "esp", "esp_names", "fov" } },
		{ name = "Lighting", features = { "fullbright", "no_fog", "bloom", "brightness" } },
	},
	settings = {
		{ name = "Interface", features = { "ui_scale", "ui_opacity", "ui_animations" } },
		{ name = "Performance", features = { "ui_speed", "ui_fps" } },
	},
	misc = {
		{ name = "Utilities", features = { "misc_discord", "misc_jobid" } },
		{ name = "Session", features = { "misc_reconnect", "misc_info" } },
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
		order = order + 1
		local header = Widgets.section(body, section.name)
		header.LayoutOrder = order * 100

		for _, featureId in ipairs(section.features) do
			local feature = Features.get(featureId)
			if feature then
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
