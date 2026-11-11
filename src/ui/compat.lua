--[[
    src/ui/compat.lua
    Camada de compatibilidade entre executores (PC e Mobile).

    Cobre:
      - Synapse X / Fluxus / Script-Ware  -> gethui(), readfile, loadstring
      - Delta / Arceus / Hydrogen (Mobile) -> game:GetService("CoreGui"), readfile
      - Codex / Solara /未知 executors      -> deteccao por probe
      - Roblox Studio                       -> sem gethui, usa PlayerGui

    Regra: nunca chamar executor API sem pcall. Qualquer probe que falhe
    devolve nil e o proximo caminho e testado.
]]

local Compat = {}

local function safeCall(fn, ...)
	local ok, result = pcall(fn, ...)
	if ok then
		return result
	end
	return nil
end

Compat.safeCall = safeCall

--- Detecta nome/versao do executor em execucao.
--- @return table {name, version, source}
function Compat.detect()
	local name = safeCall(function()
		return identifyexecutor()
	end)
	if type(name) == "string" and #name > 0 then
		return { name = name, version = "executor", source = "identifyexecutor" }
	end

	if safeCall(function()
		return getgenv ~= nil
	end) then
		-- getgenv existe em quase todos; refinar com outros probes
	end

	if safeCall(function()
		return syn ~= nil
	end) then
		return { name = "Synapse X", version = "unknown", source = "syn" }
	end
	if safeCall(function()
		return fluxus ~= nil
	end) then
		return { name = "Fluxus", version = "unknown", source = "fluxus" }
	end
	if safeCall(function()
		return delta ~= nil
	end) then
		return { name = "Delta", version = "unknown", source = "delta" }
	end
	if safeCall(function()
		return wrapy ~= nil
	end) then
		return { name = "Wrapy", version = "unknown", source = "wrapy" }
	end
	if safeCall(function()
		return krnl ~= nil
	end) then
		return { name = "KRNL", version = "unknown", source = "krnl" }
	end
	if safeCall(function()
		return codex ~= nil
	end) then
		return { name = "Codex", version = "unknown", source = "codex" }
	end
	if safeCall(function()
		return solara ~= nil
	end) then
		return { name = "Solara", version = "unknown", source = "solara" }
	end
	if safeCall(function()
		return hydrogen ~= nil
	end) then
		return { name = "Hydrogen", version = "unknown", source = "hydrogen" }
	end
	if safeCall(function()
		return arceus ~= nil
	end) then
		return { name = "Arceus", version = "unknown", source = "arceus" }
	end
	if safeCall(function()
		return script ~= nil and script.Parent == nil
	end) then
		return { name = "Studio", version = "studio", source = "studio" }
	end
	return { name = "Unknown", version = "unknown", source = "none" }
end

--- O executor tem gethui()?
function Compat.hasGetHui()
	return safeCall(function()
		return type(gethui) == "function"
	end) == true
end

--- O executor tem readfile()?
function Compat.hasReadFile()
	return safeCall(function()
		return type(readfile) == "function"
	end) == true
end

--- O executor tem loadstring()?
function Compat.hasLoadString()
	return safeCall(function()
		return type(loadstring) == "function"
	end) == true
end

--- O executor tem setclipboard()?
function Compat.hasSetClipboard()
	return safeCall(function()
		return type(setclipboard) == "function"
	end) == true
end

--- Copia texto para a area de transferencia (com fallback).
function Compat.copyToClipboard(text)
	local ok = safeCall(function()
		setclipboard(tostring(text))
	end)
	if ok == true then
		return true
	end
	local guiService = safeCall(function()
		return game:GetService("GuiService")
	end)
	if guiService then
		safeCall(function()
			guiService:SetClipboard(tostring(text))
		end)
	end
	return false
end

--- Detecta dispositivo movel.
function Compat.isMobile()
	local uis = safeCall(function()
		return game:GetService("UserInputService")
	end)
	if not uis then
		return false
	end
	local touch = safeCall(function()
		return uis.TouchEnabled
	end)
	local mouse = safeCall(function()
		return uis.MouseEnabled
	end)
	return touch == true and mouse ~= true
end

--- Container onde a ScreenGui vai ser parentizada.
--- Ordem: gethui() -> CoreGui -> PlayerGui -> CoreScriptGui.
function Compat.getHudParent()
	if Compat.hasGetHui() then
		local gui = safeCall(function()
			return gethui()
		end)
		if gui then
			return gui, "gethui"
		end
	end

	local coreGui = safeCall(function()
		return game:GetService("CoreGui")
	end)
	if coreGui then
		return coreGui, "CoreGui"
	end

	local playerGui = safeCall(function()
		local player = game:GetService("Players").LocalPlayer
		return player:FindFirstChildOfClass("PlayerGui")
	end)
	if playerGui then
		return playerGui, "PlayerGui"
	end

	return nil, "none"
end

--- Cria a ScreenGui raiz com ajustes que funcionam em PC e Mobile.
function Compat.createScreenGui(name)
	local parent, source = Compat.getHudParent()
	local gui = Instance.new("ScreenGui")
	gui.Name = name or "MenuHyzerlx"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 999
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = parent
	return gui, source
end

return Compat
