--[[
    legacy/features/registry.lua
    Regista as features por aba. Cada feature e um descriptor consumed pela
    UI (Widgets) e pelo runtime.
]]

local Features = {}

Features.list = {}

--- Regista um descriptor de feature.
--- @param spec {id, tab, kind ("toggle"|"button"|"slider"), label, description, ...}
function Features.register(spec)
	spec.id = spec.id or spec.label
	Features.list[spec.id] = spec
	return spec
end

--- Devolve as features de uma aba, pela ordem de registo.
function Features.forTab(tab)
	local out = {}
	for _, spec in pairs(Features.list) do
		if spec.tab == tab then
			table.insert(out, spec)
		end
	end
	table.sort(out, function(a, b)
		return (a.order or 0) < (b.order or 0)
	end)
	return out
end

--- Devolve as features de uma seccao dentro de uma aba.
function Features.forSection(tab, section)
	local out = {}
	for _, spec in pairs(Features.list) do
		if spec.tab == tab and spec.section == section then
			table.insert(out, spec)
		end
	end
	table.sort(out, function(a, b)
		return (a.order or 0) < (b.order or 0)
	end)
	return out
end

function Features.get(id)
	return Features.list[id]
end

function Features.clear()
	Features.list = {}
end

return Features
