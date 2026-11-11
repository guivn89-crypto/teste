#!/usr/bin/env bash
# tools/build.sh - gera o bundle do Menu-hyzerlx
#
# Artefactos:
#   dist/menu-hyzerlx.lua          ficheiro unico, auto-contido (colar no executor)
#   dist/sources.lua               mapa path -> codigo Luau (usado pelos testes)
#   dist/menu-hyzerlx.lua.map.json manifest com sha256 por modulo
#
# O bundle embebe cada modulo como string e injecta-as em EMBEDDED_SOURCES.
# O main.lua do bundle compila cada modulo como fabrica
# (return function(require) ... end) e injeta o resolver local, por isso o
# ficheiro corre sem filesystem, sem HTTP e sem assets externos.
#
# Uso: bash tools/build.sh [--out ficheiro]

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/dist/menu-hyzerlx.lua"
SOURCES="$ROOT/dist/sources.lua"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    *) echo "opcao desconhecida: $1" >&2; exit 1 ;;
  esac
done

MODULES=(
  "src/util/anim.lua"
  "src/util/state.lua"
  "src/ui/theme.lua"
  "src/ui/compat.lua"
  "src/ui/icons.lua"
  "src/ui/widgets.lua"
  "src/ui/notify.lua"
  "src/ui/window.lua"
  "src/ui/intro.lua"
  "src/ui/tabs.lua"
  "src/features/registry.lua"
  "src/features/visuals.lua"
  "src/features/combat.lua"
  "src/features/protect.lua"
  "src/features/settings.lua"
  "src/features/misc.lua"
  "src/init.lua"
)

for module in "${MODULES[@]}"; do
  if [[ ! -f "$ROOT/$module" ]]; then
    echo "modulo em falta: $module" >&2
    exit 1
  fi
done

if [[ ! -f "$ROOT/main.lua" ]]; then
  echo "main.lua em falta" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT")" "$(dirname "$SOURCES")"

# ---------------------------------------------------------------- sources.lua
{
  printf -- '--[[ gerado por tools/build.sh -- nao editar a mao ]]\n'
  printf 'return {\n'
  first=1
  for module in "${MODULES[@]}"; do
    if [[ $first -eq 0 ]]; then printf ',\n'; fi
    first=0
    printf '  ["%s"] = [==[\n' "$module"
    cat "$ROOT/$module"
    printf ']==]'
  done
  printf '\n}\n'
} > "$SOURCES"

# --------------------------------------------------------------- bundle final
{
  cat <<'HEADER'
--[[
    Menu-hyzerlx :: bundle auto-gerado (nao editar a mao)
    Build: bash tools/build.sh

    Conteudo: todos os modulos de src/ embutidos como fontes Luau.
    O main.lua compila cada modulo como fabrica e injeta o resolver local,
    por isso este ficheiro corre sem filesystem, sem HTTP e sem assets
    externos.

    Cola directamente num executor (Delta, Synapse, Fluxus, Codex) ou
    executa num Script do Roblox Studio.
]]

local __MENU_HYZERLX_SOURCES = {}
HEADER

  for module in "${MODULES[@]}"; do
    printf '__MENU_HYZERLX_SOURCES["%s"] = [==[\n' "$module"
    cat "$ROOT/$module"
    printf '\n]==]\n'
  done

  cat <<'RUNTIME'

-- ==== main.lua embebido ====
RUNTIME

  # substitui o marcador pela tabela de fontes embebidas
  awk '
    /^\-\- @@EMBEDDED_SOURCES@@$/ {
      print "local EMBEDDED_SOURCES = __MENU_HYZERLX_SOURCES"
      getline
      if ($0 ~ /^local EMBEDDED_SOURCES = nil$/) next
      print
      next
    }
    { print }
  ' "$ROOT/main.lua"
} > "$OUT"

# o bundle como string: permite correr exactamente os mesmos bytes nos testes
{
  printf -- '--[[ gerado por tools/build.sh -- nao editar a mao ]]\n'
  printf 'return [====[\n'
  cat "$OUT"
  printf ']====]\n'
} > "$OUT.source.lua"

# manifest
{
  printf '{\n'
  printf '  "bundle_version": "1.0.0",\n'
  printf '  "modules": {\n'
  first=1
  for module in "${MODULES[@]}"; do
    hash="$(sha256sum "$ROOT/$module" | cut -d' ' -f1)"
    if [[ $first -eq 0 ]]; then printf ',\n'; fi
    first=0
    printf '    "%s": "%s"' "$module" "$hash"
  done
  printf '\n  }\n}\n'
} > "$OUT.map.json"

echo "bundle:   $OUT"
echo "sources:  $SOURCES"
echo "tamanho:  $(wc -c < "$OUT") bytes"
echo "modulos:  ${#MODULES[@]}"
