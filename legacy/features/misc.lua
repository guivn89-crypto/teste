--[[
    legacy/features/misc.lua
    Utilitarios: copiar Discord, reiniciar sessao, info do executor, FPS.
]]

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local Features = require("legacy/features/registry")
local Compat = require("legacy/ui/compat")
local Notify = require("legacy/ui/notify")

local Misc = {}

local DISCORD = "https://discord.gg/ojailbreaks"

--- Copia o link do Discord para a area de transferencia.
function Misc.copyDiscord()
	local ok = Compat.copyToClipboard(DISCORD)
	Notify.show(ok and "Discord copiado" or "Clipboard indisponivel", ok and "ok" or "warn")
end

--- Copia o JobId da sessao actual.
function Misc.copyServerId()
	local ok = Compat.copyToClipboard(game.JobId)
	Notify.show(ok and "JobId copiado" or "Clipboard indisponivel", ok and "ok" or "warn")
end

--- Reconnecta no mesmo servidor.
function Misc.reconnect()
	Notify.show("A reconectar...", "info")
	task.delay(0.4, function()
		pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId)
		end)
	end)
end

--- Mostra um resumo do executor e da sessao.
function Misc.showInfo()
	local env = Compat.detect()
	local players = Players:GetPlayers()
	local message = string.format(
		"%s | %d jogadores | %s",
		env.name,
		#players,
		Compat.isMobile() and "mobile" or "desktop"
	)
	Notify.show(message, "info")
end

Features.register({
	id = "misc_discord",
	tab = "misc",
	section = "Utilities",
	kind = "button",
	order = 1,
	label = "Copy Discord",
	description = "Copia o convite para o clipboard",
	icon = "link",
	onClick = function()
		Misc.copyDiscord()
	end,
})

Features.register({
	id = "misc_jobid",
	tab = "misc",
	section = "Utilities",
	kind = "button",
	order = 2,
	label = "Copy Server ID",
	description = "Copia o JobId da sessao",
	icon = "copy",
	onClick = function()
		Misc.copyServerId()
	end,
})

Features.register({
	id = "misc_reconnect",
	tab = "misc",
	section = "Session",
	kind = "button",
	order = 3,
	label = "Reconnect",
	description = "Volta a entrar no mesmo servidor",
	icon = "refresh",
	onClick = function()
		Misc.reconnect()
	end,
})

Features.register({
	id = "misc_info",
	tab = "misc",
	section = "Session",
	kind = "button",
	order = 4,
	label = "Session Info",
	description = "Executor, jogadores e plataforma",
	icon = "users",
	onClick = function()
		Misc.showInfo()
	end,
})

return Misc
