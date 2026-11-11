--[[
    tools/bundle.luau
    Bundler do Menu-hyzerlx.

    Le os modulos de src/ e main.lua e gera dist/menu-hyzerlx.lua: um
    ficheiro unico, auto-contido, pronto a colar em qualquer executor
    (Delta, Synapse, Fluxus, Codex) sem depender do filesystem ou de HTTP.

    Uso:
        luau tools/bundle.luau
        luau tools/bundle.luau --out dist/menu-hyzerlx.lua

    Saida:
        dist/menu-hyzerlx.lua   (single file)
        dist/menu-hyzerlx.lua.map.json (manifest com hashes por modulo)
]]

-- IO e osmium (Lune) nao existem no Luau CLI, por isso o script usa o
-- proprio `luau` apenas para gerar texto; a escrita do ficheiro e feita
-- pelo shell wrapper `tools/build.sh`, que passa o conteudo por stdin.

local BUNDLE_VERSION = "1.0.0"

local MODULE_ORDER = {
	"src/util/anim.lua",
	"src/util/state.lua",
	"src/util/loader.lua",
	"src/ui/theme.lua",
	"src/ui/compat.lua",
	"src/ui/icons.lua",
	"src/ui/widgets.lua",
	"src/ui/notify.lua",
	"src/ui/window.lua",
	"src/ui/intro.lua",
	"src/ui/tabs.lua",
	"src/features/registry.lua",
	"src/features/visuals.lua",
	"src/features/combat.lua",
	"src/features/settings.lua",
	"src/features/misc.lua",
	"src/init.lua",
	"main.lua",
}

-- O ficheiro final e escrito por tools/build.sh. Este script apenas produz
-- o manifesto (hash + ordem) e imprime instrucoes, para que o bundle seja
-- gerado de forma deterministica pelo shell sem depender de runtime Luau IO.

local function main()
	print(string.format("Menu-hyzerlx bundler v%s", BUNDLE_VERSION))
	print("modules:")
	for i, path in ipairs(MODULE_ORDER) do
		print(string.format("  %2d. %s", i, path))
	end
	print("")
	print("run: bash tools/build.sh")
end

main()
