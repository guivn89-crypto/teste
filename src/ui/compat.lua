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

--- O executor tem cloneref()? Protege a referencia contra substituicao
--- feita pelo jogo (o cliente deixa de controlar o servico).
function Compat.hasCloneRef()
	return safeCall(function()
		return type(cloneref) == "function"
	end) == true
end

--- Devolve uma referencia clonada do servico. Sem cloneref (Studio, testes)
--- devolve a referencia original.
function Compat.cloneRef(instance)
	if instance == nil then
		return nil
	end
	if not Compat.hasCloneRef() then
		return instance
	end
	local ok, cloned = pcall(cloneref, instance)
	if ok and cloned ~= nil then
		return cloned
	end
	return instance
end

--- setreadonly(): impede o jogo de ler ou alterar a tabela.
function Compat.setReadOnly(tbl, readonly)
	if type(tbl) ~= "table" then
		return false
	end
	local ok = safeCall(function()
		setreadonly(tbl, readonly == true)
	end)
	return ok == true
end

--- O executor tem a Drawing API (ESP 2D)?
function Compat.hasDrawing()
	return safeCall(function()
		return type(Drawing) == "table" and type(Drawing.new) == "function"
	end) == true
end

--- Existe alguma API de executor? Usado para distinguir Studio de executor.
function Compat.isStudio()
	return not Compat.hasGetHui()
		and not Compat.hasCloneRef()
		and not Compat.hasDrawing()
		and not safeCall(function()
			return type(hookmetamethod) == "function"
		end)
end

--- Nome aleatorio opaco para containers (evita que um scan por nome acerte).
function Compat.randomName(prefix)
	local suffix = ""
	for _ = 1, 6 do
		suffix = suffix .. string.char(string.byte("abcdefghijklmnopqrstuvwxyz0123456789", math.random(1, 36)))
	end
	return (prefix or "Hx") .. suffix
end

--- Devolve um servico do jogo. Workspace nao existe em todos os
--- ambientes de teste, por isso ha fallback para o global.
function Compat.getService(name)
	local service = safeCall(function()
		return game:GetService(name)
	end)
	if service ~= nil then
		return service
	end
	return safeCall(function()
		return rawget(_G, name)
	end)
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
---
--- Em executor:
---   1. gethui() (Synapse, Fluxus, Codex)
---   2. pasta invisivel dentro de workspace.CurrentCamera (Delta, que nao
---      expoe gethui)
---   PlayerGui e CoreGui nunca sao usados num executor: sao os containers
---   que o anti-cheat varre a procura da UI.
---
--- Em Studio (sem executor) nao ha anti-cheat, por isso o PlayerGui serve
--- e e o unico container onde a UI e desenhada.
function Compat.getHudParent()
	if Compat.hasGetHui() then
		local gui = safeCall(function()
			return gethui()
		end)
		if gui then
			return gui, "gethui"
		end
	end

	if not Compat.isStudio() then
		-- Delta e executores sem gethui(): pasta oculta dentro da camara.
		local camera = safeCall(function()
			return workspace.CurrentCamera
		end)
		if camera then
			local holder = safeCall(function()
				local folder = Instance.new("Folder")
				folder.Name = Compat.randomName("Hx")
				folder.Parent = camera
				return folder
			end)
			if holder then
				return holder, "camera-folder"
			end
		end
	end

	-- Studio (sem executor): unico sitio onde a UI aparece sem anti-cheat.
	local playerGui = safeCall(function()
		local player = game:GetService("Players").LocalPlayer
		return player and player:FindFirstChildOfClass("PlayerGui")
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
