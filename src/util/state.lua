--[[
    src/util/state.lua
    Estado global do menu: valores de toggles/sliders + listeners.

    Modulo singleton (sem .new). Use:
        local State = require(...)
        State.set("esp", true)
        State.on("esp", function(value) ... end)
]]

local State = {}

State.values = {}
State.listeners = {}
State.order = {}

local function key(entry)
	return entry.key
end

--- Regista uma chave com valor inicial.
function State.register(k, defaultValue)
	if State.values[k] == nil then
		State.values[k] = defaultValue
		State.order[#State.order + 1] = k
	end
	return State.values[k]
end

--- Lê o valor de uma chave (nil se não registada).
function State.get(k)
	return State.values[k]
end

--- Escreve o valor e notifica os listeners da chave.
function State.set(k, value)
	if State.values[k] == value then
		return value
	end
	State.values[k] = value
	local listeners = State.listeners[k]
	if listeners then
		for i = 1, #listeners do
			listeners[i](value, k)
		end
	end
	return value
end

--- Alterna booleano e devolve o novo valor.
function State.toggle(k)
	local nextValue = not State.values[k]
	State.set(k, nextValue)
	return nextValue
end

--- Subscreve mudanças de uma chave. Devolve função de cancelamento.
function State.on(k, fn)
	if not State.listeners[k] then
		State.listeners[k] = {}
	end
	local listeners = State.listeners[k]
	listeners[#listeners + 1] = fn
	return function()
		for i = #listeners, 1, -1 do
			if listeners[i] == fn then
				table.remove(listeners, i)
				return
			end
		end
	end
end

--- Notifica todos os listeners de uma chave (após alteração externa).
function State.emit(k)
	local listeners = State.listeners[k]
	if listeners then
		local value = State.values[k]
		for i = 1, #listeners do
			listeners[i](value, k)
		end
	end
end

--- Snapshot de todos os valores (ordenado de registo).
function State.snapshot()
	local out = {}
	for i = 1, #State.order do
		local k = State.order[i]
		out[k] = State.values[k]
	end
	return out
end

--- Aplica um snapshot, notificando cada chave alterada.
function State.apply(snapshot)
	if type(snapshot) ~= "table" then
		return
	end
	for k, v in pairs(snapshot) do
		State.set(k, v)
	end
end

--- Limpa listeners (usado no unload).
function State.clear()
	State.listeners = {}
end

return State
